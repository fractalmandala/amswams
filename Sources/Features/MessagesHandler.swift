import Foundation

@MainActor
public final class MessagesHandler: BridgeHandler {
    private let model: AppModel

    public init(model: AppModel) { self.model = model }

    public var handledActions: [String] {
        ["messages.append", "messages.edit", "messages.delete", "messages.swipe"]
    }

    public func handle(_ message: BridgeMessage) async throws -> Any? {
        switch message.action {
        case "messages.append":
            return ["chat": try JSONCoding.object(try append(message))]
        case "messages.edit":
            return ["chat": try JSONCoding.object(try edit(message))]
        case "messages.delete":
            return ["chat": try JSONCoding.object(try delete(message))]
        case "messages.swipe":
            return ["chat": try JSONCoding.object(try swipe(message))]
        default:
            throw BridgeError("Unknown action \(message.action)")
        }
    }

    // MARK: - Mutations

    private func append(_ message: BridgeMessage) throws -> Chat {
        var chat = try requireEditableChat(message)
        let role = try BridgeHandlerSupport.role(try message.string("role"))
        let content = try BridgeHandlerSupport.trimmedNonEmpty(
            try message.string("content"),
            "Message content"
        )

        chat.messages.append(
            Message(
                id: AmswamsID.make("msg"),
                role: role,
                swipes: [content],
                createdAt: AmswamsClock.now()
            )
        )
        return try commit(chat)
    }

    private func edit(_ message: BridgeMessage) throws -> Chat {
        var chat = try requireEditableChat(message)
        let id = try message.string("messageId")
        let index = try requireIndex(of: id, in: chat)

        guard message.payload.keys.contains("content"), let content = message.payload["content"] as? String else {
            throw BridgeError("Missing string payload field 'content'")
        }

        var target = chat.messages[index]
        let swipe = target.swipes.indices.contains(target.activeSwipe) ? target.activeSwipe : 0
        if target.swipes.isEmpty {
            target.swipes = [content]
            target.activeSwipe = 0
        } else {
            target.swipes[swipe] = content
            target.activeSwipe = swipe
        }
        chat.messages[index] = target
        return try commit(chat)
    }

    private func delete(_ message: BridgeMessage) throws -> Chat {
        var chat = try requireEditableChat(message)
        let id = try message.string("messageId")
        let index = try requireIndex(of: id, in: chat)
        chat.messages.remove(at: index)
        return try commit(chat)
    }

    private func swipe(_ message: BridgeMessage) throws -> Chat {
        var chat = try requireEditableChat(message)
        let id = try message.string("messageId")
        let index = try requireIndex(of: id, in: chat)
        let direction = try message.string("direction")
        guard direction == "prev" || direction == "next" else {
            throw BridgeError("Unknown swipe direction '\(direction)'. Use prev or next.")
        }

        var target = chat.messages[index]
        guard target.swipes.count > 1 else { return chat }
        let proposed = target.activeSwipe + (direction == "next" ? 1 : -1)
        // At either end a swipe is a no-op, not an error.
        guard proposed >= 0, proposed < target.swipes.count else { return chat }
        target.activeSwipe = proposed
        chat.messages[index] = target
        return try commit(chat)
    }

    // MARK: - Helpers

    private func requireEditableChat(_ message: BridgeMessage) throws -> Chat {
        let chatId = try message.string("chatId")
        guard let chat = try model.store.chat(id: chatId) else {
            throw BridgeError("No chat with id '\(chatId)'")
        }
        guard !model.runner.isRunning(chatId: chatId) else {
            throw BridgeError("A reply is still streaming into this chat. Stop it before editing messages.")
        }
        return chat
    }

    private func requireIndex(of messageId: String, in chat: Chat) throws -> Int {
        guard let index = chat.messages.firstIndex(where: { $0.id == messageId }) else {
            throw BridgeError("No message with id '\(messageId)' in this chat")
        }
        return index
    }

    private func commit(_ chat: Chat) throws -> Chat {
        let saved = try model.store.saveChat(chat)
        BridgeHandlerSupport.emitChatUpdated(model: model, saved)
        return saved
    }
}
