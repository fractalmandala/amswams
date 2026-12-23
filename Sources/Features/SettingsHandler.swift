import Foundation

/// Shared plumbing for the bridge handlers: payload questions the accessors cannot answer
/// (absent key vs explicit `null`), file dialogs that may not exist in a headless host, and
/// errors that never carry a path outside the data dir or a secret.
@MainActor
enum BridgeHandlerSupport {
    static let imageExtensions = ["png", "jpg", "jpeg", "webp", "gif"]
    static let cardExtensions = ["json", "png"]

    // MARK: - Payload shapes

    /// True when the key was sent at all — an absent key means "leave unchanged" for patch actions.
    static func has(_ message: BridgeMessage, _ key: String) -> Bool {
        message.payload.keys.contains(key)
    }

    /// True when the key was sent as an explicit `null`, which means "clear it".
    static func isExplicitNull(_ message: BridgeMessage, _ key: String) -> Bool {
        message.payload.keys.contains(key) && message.payload[key] is NSNull
    }

    /// Strict JSON boolean: a JSON `0`/`1` is a number here, not a flag.
    static func boolean(_ any: Any?) -> Bool? {
        guard let number = any as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    /// Strict JSON integer: booleans and fractional numbers are rejected.
    static func integer(_ any: Any?) -> Int? {
        guard let number = any as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let value = number.doubleValue
        guard value == value.rounded(), abs(value) < 9_000_000_000_000_000 else { return nil }
        return Int(value)
    }

    static func trimmedNonEmpty(_ value: String, _ label: String) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw BridgeError("\(label) cannot be empty.") }
        return trimmed
    }

    static func role(_ raw: String) throws -> Role {
        guard let role = Role(rawValue: raw) else {
            throw BridgeError("Unknown message role '\(raw)'. Use system, user or assistant.")
        }
        return role
    }

    // MARK: - Files

    /// A user-supplied path from the payload, or nil when the key was absent, null or empty.
    static func pathURL(_ message: BridgeMessage, _ key: String = "path") -> URL? {
        guard let raw = message.optionalString(key) else { return nil }
        return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
    }

    static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// Only the file name ever reaches an error string, so a path outside the data dir stays private.
    static func requireFile(_ url: URL, _ kind: String) throws {
        guard exists(url), !isDirectory(url) else {
            throw BridgeError("No \(kind) file named \(url.lastPathComponent).")
        }
    }

    static func requireParentDirectory(_ url: URL) throws {
        guard isDirectory(url.deletingLastPathComponent()) else {
            throw BridgeError("The folder for \(url.lastPathComponent) does not exist.")
        }
    }

    static func validateImageFile(_ url: URL) throws {
        let ext = url.pathExtension.lowercased()
        guard imageExtensions.contains(ext) else {
            throw BridgeError("Unsupported image type '.\(ext)'. Use png, jpg, jpeg, webp or gif.")
        }
        try requireFile(url, "image")
    }

    static func pickFile(model: AppModel, title: String, extensions: [String]) async throws -> URL {
        guard let picker = model.filePicker else {
            throw BridgeError("This host cannot open a file dialog. Pass a 'path' instead.")
        }
        guard let url = await picker.pickFile(title: title, extensions: extensions) else {
            throw BridgeError("No file was chosen.")
        }
        return url
    }

    static func pickSaveURL(
        model: AppModel,
        title: String,
        suggestedName: String,
        extensions: [String]
    ) async throws -> URL {
        guard let picker = model.filePicker else {
            throw BridgeError("This host cannot open a save dialog. Pass a 'path' instead.")
        }
        guard let url = await picker.pickSaveURL(title: title, suggestedName: suggestedName, extensions: extensions) else {
            throw BridgeError("No destination was chosen.")
        }
        return url
    }

    static func avatarData(model: AppModel, relative: String?) -> Data? {
        guard let relative, let url = model.paths.url(relative) else { return nil }
        return try? Data(contentsOf: url)
    }

    // MARK: - Events

    static func notice(model: AppModel, level: String, _ text: String) {
        model.emit("app.notice", ["level": level, "message": text])
    }

    static func emitChatUpdated(model: AppModel, _ chat: Chat) {
        guard let object = try? JSONCoding.object(chat) else { return }
        model.emit("chat.updated", ["chat": object])
    }
}

@MainActor
public final class SettingsHandler: BridgeHandler {
    private let model: AppModel

    public init(model: AppModel) { self.model = model }

    public var handledActions: [String] { ["settings.get", "settings.set"] }

    private static let themes = [
        "fractalsvelte", "aurora", "ocean", "ember", "rose", "lime", "amber", "mono"
    ]
    private static let modes = ["light", "dark"]

    public func handle(_ message: BridgeMessage) async throws -> Any? {
        switch message.action {
        case "settings.get":
            return ["settings": try JSONCoding.object(model.store.loadSettings())]
        case "settings.set":
            return ["settings": try JSONCoding.object(try apply(message))]
        default:
            throw BridgeError("Unknown action \(message.action)")
        }
    }

    /// Merges only the keys the UI actually sent; unknown keys are ignored, unknown enum values rejected.
    private func apply(_ message: BridgeMessage) throws -> Settings {
        guard let patch = message.dict("settings") else {
            throw BridgeError("Missing object payload field 'settings'")
        }
        var settings = try model.store.loadSettings()

        if patch.keys.contains("theme") {
            guard let theme = patch["theme"] as? String, Self.themes.contains(theme) else {
                throw BridgeError(
                    "Unknown theme. Choose one of: \(Self.themes.joined(separator: ", "))."
                )
            }
            settings.theme = theme
        }

        if patch.keys.contains("mode") {
            guard let mode = patch["mode"] as? String, Self.modes.contains(mode) else {
                throw BridgeError("Unknown mode. Choose light or dark.")
            }
            settings.mode = mode
        }

        if patch.keys.contains("autoConnect") {
            guard let flag = BridgeHandlerSupport.boolean(patch["autoConnect"]) else {
                throw BridgeError("'autoConnect' must be true or false")
            }
            settings.autoConnect = flag
        }

        if patch.keys.contains("sendOnEnter") {
            guard let flag = BridgeHandlerSupport.boolean(patch["sendOnEnter"]) else {
                throw BridgeError("'sendOnEnter' must be true or false")
            }
            settings.sendOnEnter = flag
        }

        if patch.keys.contains("contextLimit") {
            if patch["contextLimit"] is NSNull {
                settings.contextLimit = nil
            } else {
                guard let limit = BridgeHandlerSupport.integer(patch["contextLimit"]), limit > 0 else {
                    throw BridgeError("'contextLimit' must be a whole number greater than zero, or null")
                }
                settings.contextLimit = limit
            }
        }

        settings.activePersonaId = try reference(
            patch, "activePersonaId", current: settings.activePersonaId, kind: "persona"
        ) { try model.store.persona(id: $0) != nil }

        settings.activePresetId = try reference(
            patch, "activePresetId", current: settings.activePresetId, kind: "preset"
        ) { try model.store.preset(id: $0) != nil }

        settings.activeConnectionId = try reference(
            patch, "activeConnectionId", current: settings.activeConnectionId, kind: "connection profile"
        ) { try model.store.connection(id: $0) != nil }

        let saved = try model.store.saveSettings(settings)
        model.onSettingsChanged?(saved)
        return saved
    }

    /// Absent key keeps the current value, explicit `null` clears it, anything else must resolve.
    private func reference(
        _ patch: [String: Any],
        _ key: String,
        current: String?,
        kind: String,
        exists: (String) throws -> Bool
    ) throws -> String? {
        guard patch.keys.contains(key) else { return current }
        let raw = patch[key]
        if raw is NSNull { return nil }
        guard let id = raw as? String else {
            throw BridgeError("'\(key)' must be a string or null")
        }
        if id.isEmpty { return nil }
        guard try exists(id) else { throw BridgeError("No \(kind) with id '\(id)'") }
        return id
    }
}
