import Foundation

/// Drives generation: turns a chat into an OpenAI request, streams the reply into an assistant
/// message and fans the progress out as `run.*` events. One run per chat at a time.
@MainActor
public final class ChatRunner {
    private struct ActiveRun {
        let runId: String
        let messageId: String
        let task: Task<Void, Never>
    }

    /// Everything a run needs, captured before the task starts so that every configuration problem
    /// surfaces as a thrown `BridgeError` from `send` / `regenerate` rather than as a late failure.
    private struct PreparedRun {
        let chatId: String
        let runId: String
        let messageId: String
        let baseURL: String
        let apiKey: String?
        let model: String
        let body: [String: Any]
        let prompt: [PromptMessage]
    }

    private let store: Store
    private let session: ConnectionSession
    private let emitter: EventEmitter
    private let client: OpenAIClient
    private var runs: [String: ActiveRun] = [:]

    public init(store: Store, session: ConnectionSession, emitter: EventEmitter) {
        self.store = store
        self.session = session
        self.emitter = emitter
        self.client = OpenAIClient()
    }

    /// Test/host seam: the same runner against a stubbed transport.
    public init(store: Store, session: ConnectionSession, emitter: EventEmitter, client: OpenAIClient) {
        self.store = store
        self.session = session
        self.emitter = emitter
        self.client = client
    }

    // MARK: - Public API

    /// Appends the user message, creates an empty assistant message and starts streaming into it.
    public func send(chatId: String, content: String) async throws -> (chat: Chat, ticket: RunTicket) {
        try start(chatId: chatId, messageId: nil) { chat in
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                chat.messages.append(Message(
                    id: AmswamsID.make("msg"),
                    role: .user,
                    swipes: [content],
                    createdAt: AmswamsClock.now()
                ))
            }
            let assistant = Message(
                id: AmswamsID.make("msg"),
                role: .assistant,
                swipes: [""],
                createdAt: AmswamsClock.now()
            )
            chat.messages.append(assistant)
            return assistant.id
        }
    }

    /// Adds a new take to an existing assistant message (the last one when `messageId` is nil).
    public func regenerate(chatId: String, messageId: String?) async throws -> (chat: Chat, ticket: RunTicket) {
        try start(chatId: chatId, messageId: messageId) { chat in
            var index: Int?
            if let messageId, let found = chat.messages.firstIndex(where: { $0.id == messageId }) {
                if chat.messages[found].role == .assistant {
                    index = found
                } else {
                    // A user turn was targeted: regenerate the assistant reply that follows it.
                    index = chat.messages[(found + 1)...].firstIndex(where: { $0.role == .assistant })
                }
            } else if messageId == nil {
                index = chat.messages.lastIndex(where: { $0.role == .assistant })
            } else {
                throw BridgeError("No message with id '\(messageId ?? "")' in this chat")
            }

            if let index {
                chat.messages[index].swipes.append("")
                chat.messages[index].activeSwipe = chat.messages[index].swipes.count - 1
                return chat.messages[index].id
            }
            // Nothing to regenerate into: behave like `send` with empty content.
            let assistant = Message(
                id: AmswamsID.make("msg"),
                role: .assistant,
                swipes: [""],
                createdAt: AmswamsClock.now()
            )
            chat.messages.append(assistant)
            return assistant.id
        }
    }

    public func stop(chatId: String) {
        runs[chatId]?.task.cancel()
    }

    public func stopAll() {
        for run in runs.values { run.task.cancel() }
    }

    public func isRunning(chatId: String) -> Bool {
        runs[chatId] != nil
    }

    public func previewPrompt(chatId: String) throws -> PromptPreview {
        let chat = try requireChat(chatId)
        let settings = try store.loadSettings()
        let character = try requireCharacter(chat)
        let persona = try resolvePersona(chat: chat, settings: settings)
        let preset = try resolvePreset(chat: chat, settings: settings)
        let messages = PromptBuilder.build(
            character: character,
            persona: persona,
            preset: preset,
            messages: chat.messages
        )
        return PromptPreview(
            messages: messages,
            estimatedTokens: PromptBuilder.estimateTokens(messages),
            contextLimit: settings.contextLimit
        )
    }

    // MARK: - Starting a run

    private func start(
        chatId: String,
        messageId: String?,
        mutate: (inout Chat) throws -> String
    ) throws -> (chat: Chat, ticket: RunTicket) {
        guard runs[chatId] == nil else {
            throw BridgeError("A reply is already being generated for this chat. Stop it first.")
        }
        var chat = try requireChat(chatId)
        let settings = try store.loadSettings()
        let character = try requireCharacter(chat)
        let persona = try resolvePersona(chat: chat, settings: settings)
        let preset = try resolvePreset(chat: chat, settings: settings)
        let profile = try resolveConnection(chat: chat, settings: settings)
        let apiKey = try session.apiKey(for: profile.id)

        let targetId = try mutate(&chat)
        guard let targetIndex = chat.messages.firstIndex(where: { $0.id == targetId }) else {
            throw BridgeError("The reply message could not be created")
        }
        let history = Array(chat.messages.prefix(targetIndex))
        let prompt = PromptBuilder.build(character: character, persona: persona, preset: preset, messages: history)
        let body = try requestBody(profile: profile, preset: preset, prompt: prompt, stream: true)

        chat.messages[targetIndex].model = profile.model
        chat.updatedAt = AmswamsClock.now()
        let saved = try store.saveChat(chat)
        guard let savedMessage = saved.messages.first(where: { $0.id == targetId }) else {
            throw BridgeError("The reply message could not be saved")
        }

        let runId = AmswamsID.make("run")
        let prepared = PreparedRun(
            chatId: chatId,
            runId: runId,
            messageId: savedMessage.id,
            baseURL: profile.baseUrl,
            apiKey: apiKey,
            model: profile.model,
            body: body,
            prompt: prompt
        )
        let task = Task { [self] in
            await perform(prepared)
        }
        runs[chatId] = ActiveRun(runId: runId, messageId: savedMessage.id, task: task)

        return (saved, RunTicket(chatId: chatId, runId: runId, messageId: savedMessage.id))
    }

    private func requestBody(
        profile: ConnectionProfile,
        preset: Preset,
        prompt: [PromptMessage],
        stream: Bool
    ) throws -> [String: Any] {
        var body: [String: Any] = [
            "model": profile.model,
            "messages": prompt.map { ["role": $0.role.rawValue, "content": $0.content] },
            "temperature": preset.temperature,
            "top_p": preset.topP,
            "stream": stream
        ]
        if let maxTokens = preset.maxTokens, maxTokens > 0 { body["max_tokens"] = maxTokens }
        if !preset.stop.isEmpty { body["stop"] = preset.stop }
        return try OpenAIRequestBuilder.merged(body, extraBody: profile.extraBody)
    }

    // MARK: - Running

    private func perform(_ run: PreparedRun) async {
        defer {
            if runs[run.chatId]?.runId == run.runId {
                runs[run.chatId] = nil
            }
        }

        let emitter = self.emitter
        var text = ""
        let onDelta: @MainActor (String) -> Void = { [emitter] delta in
            text += delta
            emitter.emit("run.delta", [
                "chatId": run.chatId,
                "runId": run.runId,
                "messageId": run.messageId,
                "delta": delta
            ], coalesce: true)
        }

        do {
            let completion = try await client.stream(
                baseURL: run.baseURL,
                apiKey: run.apiKey,
                body: run.body,
                onDelta: onDelta
            )
            if Task.isCancelled {
                try finishStopped(run, text: text)
                return
            }
            let usage = completion.usage ?? estimatedUsage(prompt: run.prompt, text: text)
            let message = try finalize(run, text: text, usage: usage)
            emitter.emit("run.finished", [
                "chatId": run.chatId,
                "runId": run.runId,
                "messageId": run.messageId,
                "message": try JSONCoding.object(message),
                "usage": try JSONCoding.object(usage)
            ])
        } catch is CancellationError {
            emitStopped(run, text: text)
        } catch {
            emitFailed(run, text: text, error: error)
        }
    }

    /// Writes whatever arrived into the message and persists it, so a partial reply is never lost.
    private func finalize(_ run: PreparedRun, text: String, usage: Usage?) throws -> Message {
        var chat = try requireChat(run.chatId)
        guard let index = chat.messages.firstIndex(where: { $0.id == run.messageId }) else {
            throw BridgeError("The reply message disappeared while generating")
        }
        let swipe = max(0, chat.messages[index].activeSwipe)
        while chat.messages[index].swipes.count <= swipe { chat.messages[index].swipes.append("") }
        chat.messages[index].swipes[swipe] = text
        chat.messages[index].model = run.model
        if let usage { chat.messages[index].usage = usage }
        chat.updatedAt = AmswamsClock.now()
        let saved = try store.saveChat(chat)
        guard let message = saved.messages.first(where: { $0.id == run.messageId }) else {
            throw BridgeError("The reply message disappeared while saving")
        }
        return message
    }

    private func finishStopped(_ run: PreparedRun, text: String) throws {
        let message = try finalize(run, text: text, usage: nil)
        emitter.emit("run.stopped", [
            "chatId": run.chatId,
            "runId": run.runId,
            "messageId": run.messageId,
            "message": try JSONCoding.object(message)
        ])
    }

    private func emitStopped(_ run: PreparedRun, text: String) {
        do {
            try finishStopped(run, text: text)
        } catch {
            emitFailed(run, text: text, error: error)
        }
    }

    private func emitFailed(_ run: PreparedRun, text: String, error: Error) {
        let message = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
        // Keep whatever text arrived, even though the run did not complete.
        _ = try? finalize(run, text: text, usage: nil)
        emitter.emit("run.failed", [
            "chatId": run.chatId,
            "runId": run.runId,
            "messageId": run.messageId,
            "error": message
        ])
    }

    private func estimatedUsage(prompt: [PromptMessage], text: String) -> Usage {
        let promptTokens = PromptBuilder.estimateTokens(prompt)
        let completionTokens = PromptBuilder.estimateTokens(text)
        return Usage(
            promptTokens: promptTokens,
            completionTokens: completionTokens,
            totalTokens: promptTokens + completionTokens,
            estimated: true
        )
    }

    // MARK: - Resolution

    private func requireChat(_ chatId: String) throws -> Chat {
        guard let chat = try store.chat(id: chatId) else {
            throw BridgeError("No chat with id '\(chatId)'")
        }
        return chat
    }

    private func requireCharacter(_ chat: Chat) throws -> Character {
        guard let character = try store.character(id: chat.characterId) else {
            throw BridgeError("This chat's character no longer exists.")
        }
        return character
    }

    private func resolvePersona(chat: Chat, settings: Settings) throws -> Persona? {
        guard let id = chat.personaId ?? settings.activePersonaId else { return nil }
        return try store.persona(id: id)
    }

    private func resolvePreset(chat: Chat, settings: Settings) throws -> Preset {
        if let id = chat.presetId ?? settings.activePresetId, let preset = try store.preset(id: id) {
            return preset
        }
        // No preset resolves: a neutral default rather than a failure.
        return Preset(
            id: "",
            name: "Default",
            systemPrompt: "",
            temperature: 0.8,
            topP: 0.95,
            maxTokens: nil,
            stop: [],
            createdAt: 0,
            updatedAt: 0
        )
    }

    private func resolveConnection(chat: Chat, settings: Settings) throws -> ConnectionProfile {
        let id = chat.connectionId ?? settings.activeConnectionId
        guard let id, !id.isEmpty else {
            throw BridgeError("No connection profile selected. Open Settings → Connections and choose an endpoint, or pick one for this chat.")
        }
        guard let profile = try store.connection(id: id) else {
            throw BridgeError("The connection profile for this chat no longer exists. Pick another one in Settings → Connections.")
        }
        guard !profile.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BridgeError("The connection '\(profile.name)' has no model id. Open Settings → Connections and pick a model.")
        }
        return profile
    }
}
