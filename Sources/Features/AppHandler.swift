import Foundation

private struct AppHelloReply: Codable {
    let appName: String
    let version: String
    let hostKind: String
    let dataDir: String
    let schemaVersion: Int
}

@MainActor
public final class AppHandler: BridgeHandler {
    private let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var handledActions: [String] { ["app.hello"] }

    public func handle(_ message: BridgeMessage) async throws -> Any? {
        switch message.action {
        case "app.hello":
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
            let reply = AppHelloReply(
                appName: "Amswams",
                version: version,
                hostKind: model.hostKind,
                dataDir: model.paths.dataDir.path,
                schemaVersion: BridgeDispatcher.schemaVersion
            )
            return try JSONCoding.object(reply)
        default:
            throw BridgeError("Unknown action \(message.action)")
        }
    }
}
