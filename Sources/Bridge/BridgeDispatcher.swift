import Foundation

@MainActor
public final class BridgeDispatcher {
    public static let schemaVersion = 3

    private var handlers: [String: any BridgeHandler] = [:]

    public init() {}

    public func register(_ handler: any BridgeHandler) {
        for action in handler.handledActions {
            precondition(handlers[action] == nil, "Action \(action) registered twice")
            handlers[action] = handler
        }
    }

    public var registeredActions: Set<String> {
        Set(handlers.keys)
    }

    public func dispatch(_ rawBody: Any) async -> (reply: Any?, error: String?) {
        guard let dict = rawBody as? [String: Any],
              let message = BridgeMessage(dictionary: dict) else {
            return (nil, "Invalid bridge message")
        }
        guard message.version == Self.schemaVersion else {
            return (nil, "Bridge schema mismatch: UI v\(message.version), native v\(Self.schemaVersion)")
        }
        guard let handler = handlers[message.action] else {
            return (nil, "Unknown action: \(message.action)")
        }
        do {
            let reply = try await handler.handle(message)
            return (reply ?? NSNull(), nil)
        } catch {
            return (nil, (error as? LocalizedError)?.errorDescription ?? String(describing: error))
        }
    }

    /// DEBUG-only drift check: every action in the frozen contract must have a handler.
    public func verifyAgainstBundledSchema() {
        #if DEBUG
        guard let url = Bundle.main.url(forResource: "bridge-schema", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let actions = json["actions"] as? [String] else { return }
        let missing = Set(actions).subtracting(registeredActions)
        if !missing.isEmpty {
            NSLog("[amswams] BridgeDispatcher missing schema actions: %@", missing.sorted().joined(separator: ", "))
        }
        let extra = registeredActions.subtracting(Set(actions))
        if !extra.isEmpty {
            NSLog("[amswams] BridgeDispatcher has actions absent from the schema: %@", extra.sorted().joined(separator: ", "))
        }
        #endif
    }
}
