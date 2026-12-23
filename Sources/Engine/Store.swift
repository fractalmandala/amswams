import Foundation

private protocol StoredRecord: Codable, Identifiable {
    var id: String { get set }
    var createdAt: Double { get set }
    var updatedAt: Double { get set }
}

extension Character: StoredRecord {}
extension Persona: StoredRecord {}
extension Preset: StoredRecord {}
extension Chat: StoredRecord {}

@MainActor
public final class Store {
    private static let avatarExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "gif"]

    private let paths: AmswamsPaths
    private var directoriesReady = false

    public init(paths: AmswamsPaths) {
        self.paths = paths
    }

    // MARK: - Characters

    public func listCharacters() throws -> [Character] {
        readAll(Character.self, in: paths.charactersDir).sorted(by: creationOrder)
    }

    public func character(id: String) throws -> Character? {
        try readOne(Character.self, at: try recordURL(paths.charactersDir, "characters", id), label: "character")
    }

    public func saveCharacter(_ character: Character) throws -> Character {
        var record = character
        if record.id.isEmpty { record.id = AmswamsID.make("char") }
        let url = try recordURL(paths.charactersDir, "characters", record.id)
        stamp(&record, at: url)
        try write(record, to: url)
        return record
    }

    public func deleteCharacter(id: String) throws {
        let url = try recordURL(paths.charactersDir, "characters", id)
        if let existing = readQuietly(Character.self, at: url) {
            discardAvatarFile(existing.avatar)
        }
        try remove(url)
        for chat in readAll(Chat.self, in: paths.chatsDir) where chat.characterId == id {
            try remove(try recordURL(paths.chatsDir, "chats", chat.id))
        }
    }

    public func setCharacterAvatar(id: String, source: URL) throws -> Character {
        guard var record = try character(id: id) else { throw BridgeError("No character with id '\(id)'") }
        let previous = record.avatar
        let relative = try installAvatar(id: id, source: source, in: paths.characterAvatarsDir)
        record.avatar = relative
        record.updatedAt = AmswamsClock.now()
        try write(record, to: try recordURL(paths.charactersDir, "characters", id))
        if previous != relative { discardAvatarFile(previous) }
        return record
    }

    // MARK: - Personas

    public func listPersonas() throws -> [Persona] {
        readAll(Persona.self, in: paths.personasDir).sorted(by: creationOrder)
    }

    public func persona(id: String) throws -> Persona? {
        try readOne(Persona.self, at: try recordURL(paths.personasDir, "personas", id), label: "persona")
    }

    public func savePersona(_ persona: Persona) throws -> Persona {
        var record = persona
        if record.id.isEmpty { record.id = AmswamsID.make("persona") }
        let url = try recordURL(paths.personasDir, "personas", record.id)
        stamp(&record, at: url)
        try write(record, to: url)
        if record.isDefault {
            for other in try listPersonas() where other.id != record.id && other.isDefault {
                var cleared = other
                cleared.isDefault = false
                try write(cleared, to: try recordURL(paths.personasDir, "personas", cleared.id))
            }
        }
        return record
    }

    public func deletePersona(id: String) throws {
        try remove(try recordURL(paths.personasDir, "personas", id))
        try clearActive(\.activePersonaId, matching: id)
        try clearChatBinding(id) { chat in
            guard chat.personaId == id else { return false }
            chat.personaId = nil
            return true
        }
    }

    public func setDefaultPersona(id: String?) throws {
        let all = try listPersonas()
        if let id, !all.contains(where: { $0.id == id }) {
            throw BridgeError("No persona with id '\(id)'")
        }
        for persona in all {
            let shouldBeDefault = persona.id == id
            guard persona.isDefault != shouldBeDefault else { continue }
            var updated = persona
            updated.isDefault = shouldBeDefault
            try write(updated, to: try recordURL(paths.personasDir, "personas", updated.id))
        }
    }

    public func setPersonaAvatar(id: String, source: URL) throws -> Persona {
        guard var record = try persona(id: id) else { throw BridgeError("No persona with id '\(id)'") }
        let previous = record.avatar
        let relative = try installAvatar(id: id, source: source, in: paths.personaAvatarsDir)
        record.avatar = relative
        record.updatedAt = AmswamsClock.now()
        try write(record, to: try recordURL(paths.personasDir, "personas", id))
        if previous != relative { discardAvatarFile(previous) }
        return record
    }

    // MARK: - Presets

    public func listPresets() throws -> [Preset] {
        readAll(Preset.self, in: paths.presetsDir).sorted(by: creationOrder)
    }

    public func preset(id: String) throws -> Preset? {
        try readOne(Preset.self, at: try recordURL(paths.presetsDir, "presets", id), label: "preset")
    }

    public func savePreset(_ preset: Preset) throws -> Preset {
        var record = preset
        if record.id.isEmpty { record.id = AmswamsID.make("preset") }
        let url = try recordURL(paths.presetsDir, "presets", record.id)
        stamp(&record, at: url)
        try write(record, to: url)
        return record
    }

    public func deletePreset(id: String) throws {
        try remove(try recordURL(paths.presetsDir, "presets", id))
        try clearActive(\.activePresetId, matching: id)
        try clearChatBinding(id) { chat in
            guard chat.presetId == id else { return false }
            chat.presetId = nil
            return true
        }
    }

    // MARK: - Connections

    public func listConnections() throws -> [ConnectionProfile] {
        guard FileManager.default.fileExists(atPath: paths.connectionsFile.path) else { return [] }
        do {
            return try JSONCoding.decodeFromFile([ConnectionProfile].self, at: paths.connectionsFile)
        } catch {
            throw BridgeError("Could not read connections.json: \(error.localizedDescription)")
        }
    }

    public func connection(id: String) throws -> ConnectionProfile? {
        try listConnections().first { $0.id == id }
    }

    public func saveConnection(_ profile: ConnectionProfile) throws -> ConnectionProfile {
        var record = profile
        if record.id.isEmpty { record.id = AmswamsID.make("conn") }
        var all = try listConnections()
        let index = all.firstIndex(where: { $0.id == record.id })
        if let index {
            record.createdAt = all[index].createdAt
        } else if record.createdAt <= 0 {
            record.createdAt = AmswamsClock.now()
        }
        if record.updatedAt <= 0 { record.updatedAt = AmswamsClock.now() }
        if let index {
            all[index] = record
        } else {
            all.append(record)
        }
        try write(all, to: paths.connectionsFile)
        return record
    }

    public func deleteConnection(id: String) throws {
        let all = try listConnections()
        let remaining = all.filter { $0.id != id }
        if remaining.count != all.count {
            try write(remaining, to: paths.connectionsFile)
        }
        try clearActive(\.activeConnectionId, matching: id)
        try clearChatBinding(id) { chat in
            guard chat.connectionId == id else { return false }
            chat.connectionId = nil
            return true
        }
    }

    // MARK: - Chats

    public func listChats(characterId: String?) throws -> [ChatSummary] {
        readAll(Chat.self, in: paths.chatsDir)
            .filter { characterId == nil || $0.characterId == characterId }
            .sorted { $0.updatedAt > $1.updatedAt }
            .map(ChatSummary.init)
    }

    public func chat(id: String) throws -> Chat? {
        try readOne(Chat.self, at: try recordURL(paths.chatsDir, "chats", id), label: "chat")
    }

    public func saveChat(_ chat: Chat) throws -> Chat {
        var record = chat
        if record.id.isEmpty { record.id = AmswamsID.make("chat") }
        let url = try recordURL(paths.chatsDir, "chats", record.id)
        stamp(&record, at: url)
        record.messages = record.messages.map { message in
            var normalized = message
            if normalized.id.isEmpty { normalized.id = AmswamsID.make("msg") }
            if normalized.createdAt <= 0 { normalized.createdAt = AmswamsClock.now() }
            return normalized
        }
        try write(record, to: url)
        return record
    }

    public func createChat(characterId: String, title: String?) throws -> Chat {
        guard let character = try character(id: characterId) else {
            throw BridgeError("No character with id '\(characterId)'")
        }
        let now = AmswamsClock.now()
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let chat = Chat(
            id: AmswamsID.make("chat"),
            characterId: characterId,
            title: trimmed.isEmpty ? character.name : trimmed,
            createdAt: now,
            updatedAt: now
        )
        try write(chat, to: try recordURL(paths.chatsDir, "chats", chat.id))
        return chat
    }

    public func deleteChat(id: String) throws {
        try remove(try recordURL(paths.chatsDir, "chats", id))
    }

    // MARK: - Settings

    public func loadSettings() throws -> Settings {
        guard FileManager.default.fileExists(atPath: paths.settingsFile.path) else { return Settings() }
        do {
            return try JSONCoding.decodeFromFile(Settings.self, at: paths.settingsFile)
        } catch {
            NSLog("[amswams] settings.json unreadable, using defaults: %@", String(describing: error))
            return Settings()
        }
    }

    public func saveSettings(_ settings: Settings) throws -> Settings {
        try write(settings, to: paths.settingsFile)
        return settings
    }

    // MARK: - Files

    private func recordURL(_ dir: URL, _ dirName: String, _ id: String) throws -> URL {
        guard !id.isEmpty, !id.contains("/"), !id.contains("\\"), !id.hasPrefix("."),
              let url = paths.url("\(dirName)/\(id).json"),
              url.deletingLastPathComponent().standardizedFileURL == dir.standardizedFileURL
        else {
            throw BridgeError("Invalid record id '\(id)'")
        }
        return url
    }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        do {
            try ensureDirectories()
            try JSONCoding.encodeToFile(value, at: url)
        } catch let error as BridgeError {
            throw error
        } catch {
            throw BridgeError("Could not write \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    private func remove(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw BridgeError("Could not delete \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    private func ensureDirectories() throws {
        guard !directoriesReady else { return }
        try paths.ensureDirectories()
        directoriesReady = true
    }

    private func readAll<T: Decodable>(_ type: T.Type, in dir: URL) -> [T] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [] }
        var records: [T] = []
        for name in names.sorted() where (name as NSString).pathExtension == "json" {
            let url = dir.appendingPathComponent(name)
            do {
                records.append(try JSONCoding.decodeFromFile(type, at: url))
            } catch {
                NSLog("[amswams] skipped unreadable file %@: %@", name, String(describing: error))
            }
        }
        return records
    }

    private func readQuietly<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try JSONCoding.decodeFromFile(type, at: url)
        } catch {
            NSLog("[amswams] skipped unreadable file %@: %@", url.lastPathComponent, String(describing: error))
            return nil
        }
    }

    private func readOne<T: Decodable>(_ type: T.Type, at url: URL, label: String) throws -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try JSONCoding.decodeFromFile(type, at: url)
        } catch {
            throw BridgeError("Could not read \(label) \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    private func stamp<T: StoredRecord>(_ record: inout T, at url: URL) {
        if let existing = readQuietly(T.self, at: url) {
            record.createdAt = existing.createdAt
        } else if record.createdAt <= 0 {
            record.createdAt = AmswamsClock.now()
        }
        if record.updatedAt <= 0 { record.updatedAt = AmswamsClock.now() }
    }

    // MARK: - Helpers

    private func creationOrder<T: StoredRecord>(_ lhs: T, _ rhs: T) -> Bool {
        lhs.createdAt == rhs.createdAt ? lhs.id < rhs.id : lhs.createdAt < rhs.createdAt
    }

    private func clearActive(_ keyPath: WritableKeyPath<Settings, String?>, matching id: String) throws {
        var settings = try loadSettings()
        guard settings[keyPath: keyPath] == id else { return }
        settings[keyPath: keyPath] = nil
        _ = try saveSettings(settings)
    }

    private func clearChatBinding(_ id: String, _ clear: (inout Chat) -> Bool) throws {
        for chat in readAll(Chat.self, in: paths.chatsDir) {
            var updated = chat
            guard clear(&updated) else { continue }
            try write(updated, to: try recordURL(paths.chatsDir, "chats", updated.id))
        }
    }

    private func installAvatar(id: String, source: URL, in dir: URL) throws -> String {
        let ext = source.pathExtension.lowercased()
        guard Self.avatarExtensions.contains(ext) else {
            throw BridgeError("Unsupported image type '.\(ext)'. Use png, jpg, jpeg, webp or gif.")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw BridgeError("No image file named \(source.lastPathComponent)")
        }
        let destination = dir.appendingPathComponent("\(id).\(ext)")
        do {
            try ensureDirectories()
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: source, to: destination)
        } catch let error as BridgeError {
            throw error
        } catch {
            throw BridgeError("Could not copy avatar: \(error.localizedDescription)")
        }
        guard let relative = paths.relative(destination) else {
            throw BridgeError("Avatar landed outside the data directory")
        }
        return relative
    }

    private func discardAvatarFile(_ relative: String?) {
        guard let relative, let url = paths.url(relative) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            NSLog("[amswams] could not remove stale avatar %@: %@", relative, String(describing: error))
        }
    }
}
