import Foundation

/// Every path the app reads or writes lives under one data dir, so a user can back it up,
/// move it, or point the app somewhere else with `AMSWAMS_DATA_DIR`.
public struct AmswamsPaths: Sendable {
    public let dataDir: URL

    public init(override: String? = nil) {
        if let override, !override.isEmpty {
            dataDir = URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        } else if let env = ProcessInfo.processInfo.environment["AMSWAMS_DATA_DIR"], !env.isEmpty {
            dataDir = URL(fileURLWithPath: (env as NSString).expandingTildeInPath, isDirectory: true)
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            dataDir = base.appendingPathComponent("Amswams", isDirectory: true)
        }
    }

    public static func fromEnvironment() -> AmswamsPaths {
        AmswamsPaths()
    }

    public var charactersDir: URL { dataDir.appendingPathComponent("characters", isDirectory: true) }
    public var characterAvatarsDir: URL { charactersDir.appendingPathComponent("avatars", isDirectory: true) }
    public var personasDir: URL { dataDir.appendingPathComponent("personas", isDirectory: true) }
    public var personaAvatarsDir: URL { personasDir.appendingPathComponent("avatars", isDirectory: true) }
    public var presetsDir: URL { dataDir.appendingPathComponent("presets", isDirectory: true) }
    public var chatsDir: URL { dataDir.appendingPathComponent("chats", isDirectory: true) }
    public var connectionsFile: URL { dataDir.appendingPathComponent("connections.json") }
    public var settingsFile: URL { dataDir.appendingPathComponent("settings.json") }

    public var allDirectories: [URL] {
        [dataDir, charactersDir, characterAvatarsDir, personasDir, personaAvatarsDir, presetsDir, chatsDir]
    }

    public func ensureDirectories() throws {
        for dir in allDirectories {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    /// Resolves a data-dir-relative path, refusing anything that escapes the data dir.
    public func url(_ relative: String) -> URL? {
        guard !relative.isEmpty, !relative.hasPrefix("/") else { return nil }
        let root = dataDir.standardizedFileURL
        let candidate = root.appendingPathComponent(relative).standardizedFileURL
        let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard candidate.path.hasPrefix(rootPrefix) else { return nil }
        return candidate
    }

    /// The relative form of a file that is already inside the data dir, for storing on a model.
    public func relative(_ url: URL) -> String? {
        let root = dataDir.standardizedFileURL
        let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPrefix) else { return nil }
        return String(path.dropFirst(rootPrefix.count))
    }
}

public enum AmswamsClock {
    /// Epoch milliseconds, the wire format for every timestamp in the contract.
    public static func now() -> Double {
        Date().timeIntervalSince1970 * 1000
    }
}

public enum AmswamsID {
    public static func make(_ prefix: String) -> String {
        "\(prefix)_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased())"
    }
}
