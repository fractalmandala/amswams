import Foundation

@MainActor
public final class ChatsHandler: BridgeHandler {
    private let model: AppModel

    public init(model: AppModel) { self.model = model }

    public var handledActions: [String] {
        [
            "chats.list",
            "chats.open",
            "chats.create",
            "chats.delete",
            "chats.rename",
            "chats.branch",
            "chats.setBindings"
        ]
    }

    public func handle(_ message: BridgeMessage) async throws -> Any? {
        switch message.action {
        case "chats.list":
            let characterId = message.optionalString("characterId")
            return ["chats": try JSONCoding.object(model.store.listChats(characterId: characterId))]
        case "chats.open":
            return ["chat": try JSONCoding.object(try requireChat(message))]
        case "chats.create":
            return ["chat": try JSONCoding.object(try create(message))]
        case "chats.delete":
            let id = try message.string("id")
            _ = try requireChat(id: id)
            model.runner.stop(chatId: id)
            try model.store.deleteChat(id: id)
            return ["ok": true]
        case "chats.rename":
            return ["chat": try JSONCoding.object(try rename(message))]
        case "chats.branch":
            return ["chat": try JSONCoding.object(try branch(message))]
        case "chats.setBindings":
            return ["chat": try JSONCoding.object(try setBindings(message))]
        default:
            throw BridgeError("Unknown action \(message.action)")
        }
    }

    // MARK: - Reads

    private func requireChat(id: String) throws -> Chat {
        guard let chat = try model.store.chat(id: id) else {
            throw BridgeError("No chat with id '\(id)'")
        }
        return chat
    }

    private func requireChat(_ message: BridgeMessage) throws -> Chat {
        try requireChat(id: try message.string("id"))
    }

    // MARK: - Create

    private func create(_ message: BridgeMessage) throws -> Chat {
        let characterId = try message.string("characterId")
        guard let character = try model.store.character(id: characterId) else {
            throw BridgeError("No character with id '\(characterId)'")
        }

        var chat = try model.store.createChat(characterId: characterId, title: message.optionalString("title"))

        // A new chat opens on the character's opening line.
        let opening = character.firstMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        if !opening.isEmpty {
            chat.messages = [
                Message(
                    id: AmswamsID.make("msg"),
                    role: .assistant,
                    swipes: [character.firstMessage],
                    createdAt: AmswamsClock.now()
                )
            ]
            chat = try model.store.saveChat(chat)
        }

        BridgeHandlerSupport.emitChatUpdated(model: model, chat)
        return chat
    }

    // MARK: - Mutate

    private func rename(_ message: BridgeMessage) throws -> Chat {
        var chat = try requireChat(message)
        chat.title = try BridgeHandlerSupport.trimmedNonEmpty(try message.string("title"), "Chat title")
        let saved = try model.store.saveChat(chat)
        BridgeHandlerSupport.emitChatUpdated(model: model, saved)
        return saved
    }

    private func branch(_ message: BridgeMessage) throws -> Chat {
        let source = try requireChat(message)
        let index = try message.int("messageIndex")

        guard !source.messages.isEmpty else {
            throw BridgeError("This chat has no messages to branch from.")
        }
        guard index >= 0, index < source.messages.count else {
            throw BridgeError(
                "messageIndex \(index) is outside this chat's range of 0 to \(source.messages.count - 1)."
            )
        }

        let now = AmswamsClock.now()
        let suffix = " (branch)"
        let title = source.title.hasSuffix(suffix) ? source.title : source.title + suffix
        let branched = Chat(
            id: AmswamsID.make("chat"),
            characterId: source.characterId,
            title: title,
            personaId: source.personaId,
            presetId: source.presetId,
            connectionId: source.connectionId,
            messages: Array(source.messages[0...index]),
            createdAt: now,
            updatedAt: now
        )

        let saved = try model.store.saveChat(branched)
        BridgeHandlerSupport.emitChatUpdated(model: model, saved)
        return saved
    }

    private func setBindings(_ message: BridgeMessage) throws -> Chat {
        var chat = try requireChat(message)

        chat.personaId = try binding(message, "personaId", current: chat.personaId, kind: "persona") {
            try model.store.persona(id: $0) != nil
        }
        chat.presetId = try binding(message, "presetId", current: chat.presetId, kind: "preset") {
            try model.store.preset(id: $0) != nil
        }
        chat.connectionId = try binding(message, "connectionId", current: chat.connectionId, kind: "connection profile") {
            try model.store.connection(id: $0) != nil
        }

        let saved = try model.store.saveChat(chat)
        BridgeHandlerSupport.emitChatUpdated(model: model, saved)
        return saved
    }

    /// Absent key keeps the binding, explicit `null` clears it, a value must resolve to a real record.
    private func binding(
        _ message: BridgeMessage,
        _ key: String,
        current: String?,
        kind: String,
        exists: (String) throws -> Bool
    ) throws -> String? {
        guard BridgeHandlerSupport.has(message, key) else { return current }
        if BridgeHandlerSupport.isExplicitNull(message, key) { return nil }
        guard let id = message.payload[key] as? String else {
            throw BridgeError("'\(key)' must be a string or null")
        }
        if id.isEmpty { return nil }
        guard try exists(id) else { throw BridgeError("No \(kind) with id '\(id)'") }
        return id
    }
}
