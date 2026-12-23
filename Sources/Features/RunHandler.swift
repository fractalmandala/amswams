import Foundation

@MainActor
public final class RunHandler: BridgeHandler {
    private let model: AppModel

    public init(model: AppModel) { self.model = model }

    public var handledActions: [String] {
        ["run.send", "run.regenerate", "run.stop", "run.previewPrompt"]
    }

    public func handle(_ message: BridgeMessage) async throws -> Any? {
        switch message.action {
        case "run.send":
            let chatId = try message.string("chatId")
            let content = try BridgeHandlerSupport.trimmedNonEmpty(
                try message.string("content"),
                "Message content"
            )
            let result = try await run { try await model.runner.send(chatId: chatId, content: content) }
            return [
                "chat": try JSONCoding.object(result.chat),
                "ticket": try JSONCoding.object(result.ticket)
            ]
        case "run.regenerate":
            let chatId = try message.string("chatId")
            let messageId = message.optionalString("messageId")
            let result = try await run {
                try await model.runner.regenerate(chatId: chatId, messageId: messageId)
            }
            return [
                "chat": try JSONCoding.object(result.chat),
                "ticket": try JSONCoding.object(result.ticket)
            ]
        case "run.stop":
            let chatId = try message.string("chatId")
            guard try model.store.chat(id: chatId) != nil else {
                throw BridgeError("No chat with id '\(chatId)'")
            }
            model.runner.stop(chatId: chatId)
            return ["ok": true]
        case "run.previewPrompt":
            let chatId = try message.string("chatId")
            let preview = try await run { try model.runner.previewPrompt(chatId: chatId) }
            return ["preview": try JSONCoding.object(preview)]
        default:
            throw BridgeError("Unknown action \(message.action)")
        }
    }

    /// Keeps `BridgeError` messages intact and turns anything else into something a user can act on.
    private func run<T>(_ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch let error as BridgeError {
            throw error
        } catch {
            let described = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
            throw BridgeError(described)
        }
    }
}
