import Foundation

var failures = 0

func fail(_ name: String, _ detail: String) {
    failures += 1
    print("FAIL \(name): \(detail)")
}

func check(_ name: String, _ condition: Bool, _ detail: @autoclosure () -> String = "") {
    if !condition { fail(name, detail()) }
}

func expectEqual<T: Equatable>(_ name: String, _ actual: T, _ expected: T) {
    if actual != expected { fail(name, "expected \(expected), got \(actual)") }
}

@MainActor
func expectThrows(_ name: String, _ body: () throws -> Void) {
    do {
        try body()
        fail(name, "expected an error, none was thrown")
    } catch let error as BridgeError {
        check(name, !error.message.isEmpty, "empty error message")
    } catch {
        fail(name, "expected a BridgeError, got \(error)")
    }
}

@MainActor
func withStore(_ name: String, _ body: (Store, AmswamsPaths) throws -> Void) {
    let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("amswams-tests-\(UUID().uuidString)", isDirectory: true)
    let paths = AmswamsPaths(override: root.path)
    let store = Store(paths: paths)
    do {
        try body(store, paths)
    } catch {
        fail(name, "unexpected error: \(error)")
    }
    try? FileManager.default.removeItem(at: root)
}

func scratchFile(_ name: String, _ contents: Data) throws -> URL {
    let url = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("amswams-scratch-\(UUID().uuidString)")
        .appendingPathComponent(name)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try contents.write(to: url)
    return url
}

let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52])

// MARK: - Store

@MainActor
func testRoundTrip() {
    withStore("round-trip") { store, _ in
        let character = try store.saveCharacter(Character(id: "", name: "Ada", description: "An analyst", tags: ["a"], createdAt: 0, updatedAt: 0))
        let persona = try store.savePersona(Persona(id: "", name: "Rae", description: "The user", createdAt: 0, updatedAt: 0))
        let preset = try store.savePreset(Preset(id: "", name: "Default", systemPrompt: "Be brief", createdAt: 0, updatedAt: 0))
        let connection = try store.saveConnection(
            ConnectionProfile(id: "", name: "Local", baseUrl: "http://127.0.0.1:8888/v1", model: "m", createdAt: 0, updatedAt: 0)
        )
        let chat = try store.saveChat(
            Chat(
                id: "",
                characterId: character.id,
                title: "First",
                messages: [Message(id: "", role: .user, swipes: ["hello"], createdAt: 0)],
                createdAt: 0,
                updatedAt: 0
            )
        )

        expectEqual("round-trip character", try store.character(id: character.id), character)
        expectEqual("round-trip persona", try store.persona(id: persona.id), persona)
        expectEqual("round-trip preset", try store.preset(id: preset.id), preset)
        expectEqual("round-trip connection", try store.connection(id: connection.id), connection)
        expectEqual("round-trip chat", try store.chat(id: chat.id), chat)
        expectEqual("list characters", try store.listCharacters().count, 1)
        expectEqual("list personas", try store.listPersonas().count, 1)
        expectEqual("list presets", try store.listPresets().count, 1)
        expectEqual("list connections", try store.listConnections().count, 1)
        check("missing character is nil", try store.character(id: "char_missing") == nil)
    }
}

@MainActor
func testIdAndTimestampAssignment() {
    withStore("ids") { store, _ in
        let character = try store.saveCharacter(Character(id: "", name: "Ada", createdAt: 0, updatedAt: 0))
        check("character id prefix", character.id.hasPrefix("char_"), character.id)
        check("character createdAt", character.createdAt > 0)
        check("character updatedAt", character.updatedAt > 0)

        check("persona id prefix", try store.savePersona(Persona(id: "", name: "P", createdAt: 0, updatedAt: 0)).id.hasPrefix("persona_"))
        check("preset id prefix", try store.savePreset(Preset(id: "", name: "P", createdAt: 0, updatedAt: 0)).id.hasPrefix("preset_"))
        let connection = try store.saveConnection(
            ConnectionProfile(id: "", name: "C", baseUrl: "u", model: "m", createdAt: 0, updatedAt: 0)
        )
        check("connection id prefix", connection.id.hasPrefix("conn_"), connection.id)
        check("connection createdAt", connection.createdAt > 0)

        let chat = try store.saveChat(
            Chat(
                id: "",
                characterId: character.id,
                title: "T",
                messages: [Message(id: "", role: .assistant, swipes: ["hi"], createdAt: 0)],
                createdAt: 0,
                updatedAt: 0
            )
        )
        check("chat id prefix", chat.id.hasPrefix("chat_"), chat.id)
        check("message id prefix", chat.messages[0].id.hasPrefix("msg_"), chat.messages[0].id)
        check("message createdAt", chat.messages[0].createdAt > 0)
    }
}

@MainActor
func testCreatedAtPreserved() {
    withStore("created-at") { store, _ in
        let first = try store.saveCharacter(Character(id: "char_fixed", name: "Ada", createdAt: 1000, updatedAt: 2000))
        expectEqual("createdAt stored", first.createdAt, 1000)
        let second = try store.saveCharacter(Character(id: "char_fixed", name: "Ada II", createdAt: 9999, updatedAt: 3000))
        expectEqual("createdAt preserved on update", second.createdAt, 1000)
        expectEqual("updatedAt taken from input", second.updatedAt, 3000)
        expectEqual("name updated", try store.character(id: "char_fixed")?.name, "Ada II")
    }
}

@MainActor
func testChatListing() {
    withStore("chat-listing") { store, _ in
        let a = try store.saveCharacter(Character(id: "", name: "A", createdAt: 1, updatedAt: 1))
        let b = try store.saveCharacter(Character(id: "", name: "B", createdAt: 1, updatedAt: 1))
        _ = try store.saveChat(Chat(id: "chat_old", characterId: a.id, title: "old", createdAt: 1, updatedAt: 100))
        _ = try store.saveChat(Chat(id: "chat_new", characterId: a.id, title: "new", createdAt: 1, updatedAt: 300))
        _ = try store.saveChat(Chat(id: "chat_other", characterId: b.id, title: "other", createdAt: 1, updatedAt: 200))

        let all = try store.listChats(characterId: nil)
        expectEqual("all chats", all.map(\.id), ["chat_new", "chat_other", "chat_old"])
        let filtered = try store.listChats(characterId: a.id)
        expectEqual("filtered chats", filtered.map(\.id), ["chat_new", "chat_old"])
        expectEqual("orphan chat still listed", try store.listChats(characterId: "char_gone").count, 0)
        expectEqual("summary message count", try store.listChats(characterId: a.id)[0].messageCount, 0)
    }
}

@MainActor
func testCascadeDeleteCharacter() {
    withStore("cascade") { store, paths in
        let character = try store.saveCharacter(Character(id: "", name: "Ada", createdAt: 1, updatedAt: 1))
        let other = try store.saveCharacter(Character(id: "", name: "Bo", createdAt: 1, updatedAt: 1))
        _ = try store.saveChat(Chat(id: "chat_a", characterId: character.id, title: "a", createdAt: 1, updatedAt: 1))
        _ = try store.saveChat(Chat(id: "chat_b", characterId: other.id, title: "b", createdAt: 1, updatedAt: 1))
        let source = try scratchFile("avatar.png", pngBytes)
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        let avatar = try store.setCharacterAvatar(id: character.id, source: source)
        let avatarURL = paths.url(avatar.avatar ?? "")
        check("avatar file exists", avatarURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)

        try store.deleteCharacter(id: character.id)
        check("character gone", try store.character(id: character.id) == nil)
        check("character chat gone", try store.chat(id: "chat_a") == nil)
        check("other chat kept", try store.chat(id: "chat_b") != nil)
        check("avatar file gone", avatarURL.map { !FileManager.default.fileExists(atPath: $0.path) } ?? false)
    }
}

@MainActor
func testDefaultPersonaExclusivity() {
    withStore("default-persona") { store, _ in
        let first = try store.savePersona(Persona(id: "", name: "One", isDefault: true, createdAt: 1, updatedAt: 1))
        let second = try store.savePersona(Persona(id: "", name: "Two", isDefault: true, createdAt: 2, updatedAt: 2))
        let defaults = try store.listPersonas().filter(\.isDefault)
        expectEqual("exactly one default", defaults.map(\.id), [second.id])

        try store.setDefaultPersona(id: first.id)
        expectEqual("default moved", try store.listPersonas().filter(\.isDefault).map(\.id), [first.id])

        try store.setDefaultPersona(id: nil)
        expectEqual("default cleared", try store.listPersonas().filter(\.isDefault).count, 0)

        expectThrows("unknown default persona") { try store.setDefaultPersona(id: "persona_nope") }
    }
}

@MainActor
func testSettingsFallback() {
    withStore("settings") { store, paths in
        expectEqual("defaults when missing", try store.loadSettings(), Settings())
        try paths.ensureDirectories()
        try Data("{ not json".utf8).write(to: paths.settingsFile)
        expectEqual("defaults when corrupt", try store.loadSettings(), Settings())

        var settings = Settings()
        settings.theme = "aurora"
        settings.activePresetId = "preset_x"
        expectEqual("settings round-trip", try store.saveSettings(settings), settings)
        expectEqual("settings reloaded", try store.loadSettings(), settings)
    }
}

@MainActor
func testBindingsClearedOnDelete() {
    withStore("bindings") { store, _ in
        let character = try store.saveCharacter(Character(id: "", name: "Ada", createdAt: 1, updatedAt: 1))
        let persona = try store.savePersona(Persona(id: "", name: "P", createdAt: 1, updatedAt: 1))
        let preset = try store.savePreset(Preset(id: "", name: "PR", createdAt: 1, updatedAt: 1))
        let connection = try store.saveConnection(
            ConnectionProfile(id: "", name: "C", baseUrl: "u", model: "m", createdAt: 1, updatedAt: 1)
        )
        _ = try store.saveChat(
            Chat(
                id: "chat_bound",
                characterId: character.id,
                title: "t",
                personaId: persona.id,
                presetId: preset.id,
                connectionId: connection.id,
                createdAt: 1,
                updatedAt: 1
            )
        )
        var settings = Settings()
        settings.activePersonaId = persona.id
        settings.activePresetId = preset.id
        settings.activeConnectionId = connection.id
        _ = try store.saveSettings(settings)

        try store.deletePersona(id: persona.id)
        try store.deletePreset(id: preset.id)
        try store.deleteConnection(id: connection.id)

        let chat = try store.chat(id: "chat_bound")
        check("persona binding cleared", chat?.personaId == nil)
        check("preset binding cleared", chat?.presetId == nil)
        check("connection binding cleared", chat?.connectionId == nil)
        let reloaded = try store.loadSettings()
        check("active persona cleared", reloaded.activePersonaId == nil)
        check("active preset cleared", reloaded.activePresetId == nil)
        check("active connection cleared", reloaded.activeConnectionId == nil)
    }
}

@MainActor
func testAvatars() {
    withStore("avatars") { store, paths in
        let character = try store.saveCharacter(Character(id: "", name: "Ada", createdAt: 1, updatedAt: 1))
        let source = try scratchFile("avatar.png", pngBytes)
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }

        let updated = try store.setCharacterAvatar(id: character.id, source: source)
        expectEqual("avatar relative path", updated.avatar, "characters/avatars/\(character.id).png")
        let destination = paths.url(updated.avatar ?? "")
        check("avatar copied", destination.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
        check("avatar bytes", destination.flatMap { try? Data(contentsOf: $0) } == pngBytes)

        let jpg = try scratchFile("avatar.jpg", Data([0xFF, 0xD8, 0xFF]))
        defer { try? FileManager.default.removeItem(at: jpg.deletingLastPathComponent()) }
        let swapped = try store.setCharacterAvatar(id: character.id, source: jpg)
        expectEqual("avatar extension swapped", swapped.avatar, "characters/avatars/\(character.id).jpg")
        check("old extension removed", !FileManager.default.fileExists(atPath: paths.characterAvatarsDir.appendingPathComponent("\(character.id).png").path))

        let rejected = try scratchFile("notes.txt", Data("hi".utf8))
        defer { try? FileManager.default.removeItem(at: rejected.deletingLastPathComponent()) }
        expectThrows("rejects unsupported extension") { _ = try store.setCharacterAvatar(id: character.id, source: rejected) }
        expectThrows("rejects unknown id") { _ = try store.setCharacterAvatar(id: "char_nope", source: source) }

        let persona = try store.savePersona(Persona(id: "", name: "P", createdAt: 1, updatedAt: 1))
        let personaAvatar = try store.setPersonaAvatar(id: persona.id, source: source)
        expectEqual("persona avatar path", personaAvatar.avatar, "personas/avatars/\(persona.id).png")
    }
}

@MainActor
func testTraversal() {
    withStore("traversal") { store, paths in
        check("rejects parent traversal", paths.url("../escape.json") == nil)
        check("rejects absolute path", paths.url("/etc/passwd") == nil)
        check("rejects empty", paths.url("") == nil)
        check("accepts inside", paths.url("characters/avatars/a.png") != nil)

        expectThrows("save rejects traversal id") {
            _ = try store.saveCharacter(Character(id: "../escape", name: "Ada", createdAt: 1, updatedAt: 1))
        }
        expectThrows("save rejects slash id") {
            _ = try store.saveCharacter(Character(id: "a/b", name: "Ada", createdAt: 1, updatedAt: 1))
        }
    }
}

@MainActor
func testUnreadableFileSkipped() {
    withStore("skip-unreadable") { store, paths in
        _ = try store.saveCharacter(Character(id: "char_ok", name: "Ada", createdAt: 1, updatedAt: 1))
        try Data("garbage".utf8).write(to: paths.charactersDir.appendingPathComponent("char_bad.json"))
        expectEqual("listing skips corrupt file", try store.listCharacters().map(\.id), ["char_ok"])
        expectEqual("empty listing for missing dir", try store.listPresets().count, 0)
    }
}

// MARK: - CardCodec

@MainActor
func testCardJSONImport() throws {
    let flat = """
    {"name":"Ada","description":"An analyst","personality":"calm","scenario":"a lab","first_mes":"Hello.","mes_example":"<START>","tags":["a","b"],"unknown":1}
    """
    let flatURL = try scratchFile("flat.json", Data(flat.utf8))
    defer { try? FileManager.default.removeItem(at: flatURL.deletingLastPathComponent()) }
    let fromFlat = try CardCodec.readCharacter(from: flatURL)
    expectEqual("flat name", fromFlat.name, "Ada")
    expectEqual("flat description", fromFlat.description, "An analyst")
    expectEqual("flat personality", fromFlat.personality, "calm")
    expectEqual("flat scenario", fromFlat.scenario, "a lab")
    expectEqual("flat first message", fromFlat.firstMessage, "Hello.")
    expectEqual("flat example dialogue", fromFlat.exampleDialogue, "<START>")
    expectEqual("flat tags", fromFlat.tags, ["a", "b"])
    check("flat id prefix", fromFlat.id.hasPrefix("char_"), fromFlat.id)
    check("flat timestamps", fromFlat.createdAt > 0 && fromFlat.updatedAt > 0)

    let wrapped = """
    {"spec":"chara_card_v2","spec_version":"2.0","data":{"name":"Bo","description":"A pilot","first_mes":"Hi.","tags":["x"]}}
    """
    let wrappedURL = try scratchFile("wrapped.json", Data(wrapped.utf8))
    defer { try? FileManager.default.removeItem(at: wrappedURL.deletingLastPathComponent()) }
    let fromWrapped = try CardCodec.readCharacter(from: wrappedURL)
    expectEqual("v2 name", fromWrapped.name, "Bo")
    expectEqual("v2 description", fromWrapped.description, "A pilot")
    expectEqual("v2 first message", fromWrapped.firstMessage, "Hi.")
    expectEqual("v2 missing field defaults", fromWrapped.scenario, "")

    let noDescription = try scratchFile("nodesc.json", Data(#"{"name":"Cy"}"#.utf8))
    defer { try? FileManager.default.removeItem(at: noDescription.deletingLastPathComponent()) }
    expectEqual("no description is fine", try CardCodec.readCharacter(from: noDescription).description, "")

    let nameless = try scratchFile("nameless.json", Data(#"{"description":"x"}"#.utf8))
    defer { try? FileManager.default.removeItem(at: nameless.deletingLastPathComponent()) }
    expectThrows("nameless card rejected") { _ = try CardCodec.readCharacter(from: nameless) }

    let garbage = try scratchFile("garbage.bin", Data([0x01, 0x02, 0x03]))
    defer { try? FileManager.default.removeItem(at: garbage.deletingLastPathComponent()) }
    expectThrows("neither json nor png rejected") { _ = try CardCodec.readCharacter(from: garbage) }
}

@MainActor
func testCardPNGRoundTrip() throws {
    let character = Character(
        id: "char_x",
        name: "Ada",
        tagline: "tag",
        description: "An analyst",
        personality: "calm",
        scenario: "a lab",
        firstMessage: "Hello.",
        exampleDialogue: "<START>",
        tags: ["a"],
        favorite: true,
        createdAt: 5,
        updatedAt: 6
    )
    let dir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("amswams-card-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let pngURL = dir.appendingPathComponent("card.png")
    try CardCodec.write(character, format: .png, to: pngURL)
    check("png signature", try Data(contentsOf: pngURL).starts(with: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])))
    let read = try CardCodec.readCharacter(from: pngURL)
    expectEqual("png name", read.name, "Ada")
    expectEqual("png description", read.description, "An analyst")
    expectEqual("png first message", read.firstMessage, "Hello.")
    expectEqual("png example dialogue", read.exampleDialogue, "<START>")
    expectEqual("png tags", read.tags, ["a"])
    check("png gets a fresh id", read.id != character.id)
    check("extractAvatar returns png bytes", CardCodec.extractAvatar(from: pngURL) != nil)

    let jsonURL = dir.appendingPathComponent("card.json")
    try CardCodec.write(character, format: .json, to: jsonURL)
    let object = try JSONSerialization.jsonObject(with: Data(contentsOf: jsonURL)) as? [String: Any]
    expectEqual("json spec marker", object?["spec"] as? String, "amswams-card")
    expectEqual("json spec version", object?["spec_version"] as? Int, 1)
    expectEqual("json name", object?["name"] as? String, "Ada")
    expectEqual("json reimport", try CardCodec.readCharacter(from: jsonURL).firstMessage, "Hello.")

    let jsonOnly = try scratchFile("plain.json", Data(#"{"name":"Zed"}"#.utf8))
    defer { try? FileManager.default.removeItem(at: jsonOnly.deletingLastPathComponent()) }
    check("extractAvatar nil for json", CardCodec.extractAvatar(from: jsonOnly) == nil)

    expectThrows("png export rejects non-png avatar") {
        try CardCodec.write(character, format: .png, avatarData: Data("nope".utf8), to: dir.appendingPathComponent("bad.png"))
    }
}

// MARK: - PromptBuilder

@MainActor
func testPromptBuilder() {
    let character = Character(
        id: "char_x",
        name: "Ada",
        tagline: "",
        description: "An analyst",
        personality: "calm",
        scenario: "",
        firstMessage: "Hello.",
        exampleDialogue: "Example prose",
        createdAt: 1,
        updatedAt: 1
    )
    let preset = Preset(id: "preset_x", name: "P", systemPrompt: "Be brief", createdAt: 1, updatedAt: 1)
    let persona = Persona(id: "persona_x", name: "Rae", description: "The user", createdAt: 1, updatedAt: 1)
    let messages = [
        Message(id: "msg_1", role: .user, swipes: ["first take", "second take"], activeSwipe: 1, createdAt: 1),
        Message(id: "msg_2", role: .assistant, swipes: ["reply"], createdAt: 2),
        Message(id: "msg_3", role: .user, swipes: ["   "], createdAt: 3)
    ]

    let built = PromptBuilder.build(character: character, persona: persona, preset: preset, messages: messages)
    expectEqual("block count", built.count, 3)
    expectEqual("first role", built[0].role, .system)
    check("no consecutive system messages", !zip(built, built.dropFirst()).contains { $0.role == .system && $1.role == .system })
    let system = built[0].content
    check("preset first", system.hasPrefix("Be brief\n\n"), system)
    check("character name line", system.contains("Name: Ada"))
    check("character description line", system.contains("Description: An analyst"))
    check("character personality line", system.contains("Personality: calm"))
    check("empty tagline skipped", !system.contains("Tagline:"))
    check("empty scenario skipped", !system.contains("Scenario:"))
    check("persona block", system.contains("User persona name: Rae") && system.contains("User persona description: The user"))
    check("example dialogue last", system.hasSuffix("\n\nExample prose"), system)
    expectEqual("visible swipe", built[1].content, "second take")
    expectEqual("user role", built[1].role, .user)
    expectEqual("assistant role", built[2].content, "reply")
    check("blank message skipped", !built.contains { $0.content.trimmingCharacters(in: .whitespaces).isEmpty })

    let bare = PromptBuilder.build(
        character: Character(id: "c", name: "", createdAt: 1, updatedAt: 1),
        persona: Persona(id: "p", name: "", description: "", createdAt: 1, updatedAt: 1),
        preset: Preset(id: "pr", name: "", createdAt: 1, updatedAt: 1),
        messages: []
    )
    expectEqual("all empty blocks skipped", bare.count, 0)

    let systemTurn = PromptBuilder.build(
        character: Character(id: "c", name: "", createdAt: 1, updatedAt: 1),
        persona: nil,
        preset: Preset(id: "pr", name: "", systemPrompt: "Top", createdAt: 1, updatedAt: 1),
        messages: [Message(id: "m", role: .system, swipes: ["Injected"], createdAt: 1)]
    )
    expectEqual("system turn merged", systemTurn.count, 1)
    expectEqual("merged content", systemTurn[0].content, "Top\n\nInjected")

    expectEqual("empty text tokens", PromptBuilder.estimateTokens(""), 0)
    expectEqual("short text tokens", PromptBuilder.estimateTokens("abcd"), 1)
    expectEqual("message overhead", PromptBuilder.estimateTokens([PromptMessage(role: .user, content: "abcd")]), 5)
    expectEqual("empty message list", PromptBuilder.estimateTokens([PromptMessage]()), 0)
}

@MainActor
func runStorageTests() {
    testRoundTrip()
    testIdAndTimestampAssignment()
    testCreatedAtPreserved()
    testChatListing()
    testCascadeDeleteCharacter()
    testDefaultPersonaExclusivity()
    testSettingsFallback()
    testBindingsClearedOnDelete()
    testAvatars()
    testTraversal()
    testUnreadableFileSkipped()
    do {
        try testCardJSONImport()
        try testCardPNGRoundTrip()
    } catch {
        fail("card codec", "unexpected error: \(error)")
    }
    testPromptBuilder()
}

runStorageTests()

// MARK: - Provider lane

/// A URLProtocol that answers from a script instead of the network, so the transport, the session
/// and the runner are all exercised end to end without opening a socket.
final class StubURLProtocol: URLProtocol {
    struct Response {
        var status: Int = 200
        var headers: [String: String] = ["Content-Type": "text/event-stream"]
        var chunks: [Data] = []
        var chunkDelay: TimeInterval = 0
    }

    private static let lock = NSLock()
    private static var responder: ((URLRequest) -> Response)?
    private static var recorded: [URLRequest] = []

    static func respond(_ responder: @escaping (URLRequest) -> Response) {
        lock.lock()
        self.responder = responder
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        responder = nil
        recorded = []
        lock.unlock()
    }

    static var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    static func lastBody() -> [String: Any]? {
        guard let request = requests.last else { return nil }
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            var collected = Data()
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                collected.append(contentsOf: buffer[0..<read])
            }
            stream.close()
            data = collected
        }
        guard let data else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.recorded.append(request)
        let responder = Self.responder
        Self.lock.unlock()

        let response = responder?(request) ?? Response(status: 500, headers: [:], chunks: [Data("no stub responder".utf8)])
        guard let url = request.url,
              let http = HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1", headerFields: response.headers) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)

        let client = self.client
        DispatchQueue.global().async { [weak self] in
            for chunk in response.chunks {
                if response.chunkDelay > 0 { Thread.sleep(forTimeInterval: response.chunkDelay) }
                guard let self, !self.isStopped else { return }
                client?.urlProtocol(self, didLoad: chunk)
            }
            guard let self, !self.isStopped else { return }
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {
        Self.lock.lock()
        stopped = true
        Self.lock.unlock()
    }

    private var isStopped: Bool {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        return stopped
    }
}

@MainActor
final class RecordingSink: EventSink {
    var events: [(event: String, data: [String: Any])] = []

    func send(_ event: String, data: [String: Any], coalesce: Bool) {
        events.append((event, data))
    }

    func first(_ event: String) -> [String: Any]? { events.first { $0.event == event }?.data }
    func all(_ event: String) -> [[String: Any]] { events.filter { $0.event == event }.map(\.data) }
    func deltas() -> String { all("run.delta").compactMap { $0["delta"] as? String }.joined() }
}

func stubSession() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubURLProtocol.self]
    configuration.urlCache = nil
    return URLSession(configuration: configuration)
}

func sseData(_ chunks: [String], usage: String? = nil) -> Data {
    var text = chunks.map { "data: {\"choices\":[{\"delta\":{\"content\":\"\($0)\"}}]}\n\n" }.joined()
    if let usage { text += "data: {\"choices\":[],\"usage\":\(usage)}\n\n" }
    text += "data: [DONE]\n\n"
    return Data(text.utf8)
}

@MainActor
func waitUntil(_ timeout: TimeInterval = 5, _ condition: () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        try? await Task.sleep(nanoseconds: 5_000_000)
    }
    return condition()
}

@MainActor
func withAsyncStore(_ name: String, _ body: (Store, AmswamsPaths) async -> Void) async {
    let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("amswams-provider-\(UUID().uuidString)", isDirectory: true)
    let paths = AmswamsPaths(override: root.path)
    let store = Store(paths: paths)
    await body(store, paths)
    try? FileManager.default.removeItem(at: root)
}

@MainActor
func testKeychainStore() {
    let keychain = KeychainStore(service: "dev.fractaldesign.amswams.tests", backend: InMemoryKeychainBackend())
    check("no secret before set", try! keychain.secret(for: "conn_a") == nil)
    check("has is false before set", !keychain.has(account: "conn_a"))
    check("hint is nil before set", keychain.hint(for: "conn_a") == nil)

    try! keychain.set("sk-abcdef1234567f3a", for: "conn_a")
    expectEqual("secret round-trip", try! keychain.secret(for: "conn_a"), "sk-abcdef1234567f3a")
    check("has is true after set", keychain.has(account: "conn_a"))
    expectEqual("hint is a masked tail", keychain.hint(for: "conn_a"), "…7f3a")
    check("hint never contains the whole secret", keychain.hint(for: "conn_a") != "sk-abcdef1234567f3a")

    try! keychain.set("sk-second", for: "conn_a")
    expectEqual("set overwrites", try! keychain.secret(for: "conn_a"), "sk-second")

    try! keychain.set("  sk-padded\n", for: "conn_a")
    expectEqual("secret is trimmed", try! keychain.secret(for: "conn_a"), "sk-padded")

    try! keychain.set("tiny", for: "conn_b")
    expectEqual("short secret fully masked", keychain.hint(for: "conn_b"), "…••••")

    try! keychain.set("", for: "conn_a")
    check("empty secret clears the entry", !keychain.has(account: "conn_a"))

    try! keychain.set("sk-keep", for: "conn_c")
    try! keychain.delete(account: "conn_c")
    check("delete removes", !keychain.has(account: "conn_c"))
    try! keychain.delete(account: "conn_c")
    check("delete is idempotent", !keychain.has(account: "conn_c"))
    check("accounts are isolated", !keychain.has(account: "conn_b") == false)
}

@MainActor
func testRequestBuilder() {
    check("trailing slash tolerated", (try? OpenAIRequestBuilder.endpoint(base: "http://127.0.0.1:8888/v1/", path: "/models"))?.absoluteString == "http://127.0.0.1:8888/v1/models")
    check("no trailing slash", (try? OpenAIRequestBuilder.endpoint(base: "http://127.0.0.1:8888/v1", path: "/models"))?.absoluteString == "http://127.0.0.1:8888/v1/models")
    expectThrows("rejects a non-http base") { _ = try OpenAIRequestBuilder.endpoint(base: "ftp://example.test", path: "/models") }
    expectThrows("rejects an empty base") { _ = try OpenAIRequestBuilder.endpoint(base: "  ", path: "/models") }

    let base: [String: Any] = ["model": "m", "messages": [["role": "user"]], "stream": true]
    let merged = try! OpenAIRequestBuilder.merged(base, extraBody: #"{"top_k": 40, "stream": false, "messages": []}"#)
    expectEqual("extraBody adds a field", merged["top_k"] as? Int, 40)
    expectEqual("extraBody cannot override stream", merged["stream"] as? Bool, true)
    expectEqual("extraBody cannot override messages", (merged["messages"] as? [Any])?.count, 1)
    expectEqual("empty extraBody is a no-op", try! OpenAIRequestBuilder.merged(base, extraBody: "  ").count, base.count)
    expectThrows("unparsable extraBody rejected") { _ = try OpenAIRequestBuilder.merged(base, extraBody: "{nope") }
    expectThrows("non-object extraBody rejected") { _ = try OpenAIRequestBuilder.merged(base, extraBody: "[1,2]") }
}

@MainActor
func testClientModelsAndCompletion() async {
    StubURLProtocol.reset()
    StubURLProtocol.respond { request in
        if request.url?.path.hasSuffix("/models") == true {
            return StubURLProtocol.Response(
                status: 200,
                headers: ["Content-Type": "application/json"],
                chunks: [Data(#"{"data":[{"id":"zeta"},{"id":"alpha"},{"id":"alpha"}]}"#.utf8)]
            )
        }
        return StubURLProtocol.Response(
            status: 200,
            headers: ["Content-Type": "application/json"],
            chunks: [Data(#"{"model":"m","choices":[{"message":{"content":"pong"}}],"usage":{"prompt_tokens":7,"completion_tokens":2,"total_tokens":9}}"#.utf8)]
        )
    }
    let client = OpenAIClient(session: stubSession())

    let models = try! await client.listModels(baseURL: "http://stub.test/v1/", apiKey: "sk-secret")
    expectEqual("models sorted and de-duplicated", models, ["alpha", "zeta"])
    expectEqual("models request path", StubURLProtocol.requests.last?.url?.path, "/v1/models")
    expectEqual("models request method", StubURLProtocol.requests.last?.httpMethod, "GET")
    expectEqual("auth header sent when a key exists", StubURLProtocol.requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer sk-secret")

    _ = try! await client.listModels(baseURL: "http://stub.test/v1", apiKey: nil)
    check("no auth header without a key", StubURLProtocol.requests.last?.value(forHTTPHeaderField: "Authorization") == nil)

    let completion = try! await client.complete(baseURL: "http://stub.test/v1", apiKey: nil, body: ["model": "m"])
    expectEqual("non-streaming reply", completion.text, "pong")
    expectEqual("non-streaming usage total", completion.usage?.totalTokens, 9)
    expectEqual("non-streaming usage is not estimated", completion.usage?.estimated, false)
}

@MainActor
func testClientStreaming() async {
    StubURLProtocol.reset()
    StubURLProtocol.respond { _ in
        StubURLProtocol.Response(chunks: [sseData(["Hel", "lo ", "world"], usage: #"{"prompt_tokens":3,"completion_tokens":2,"total_tokens":5}"#)])
    }
    let client = OpenAIClient(session: stubSession())
    var seen: [String] = []
    let completion = try! await client.stream(baseURL: "http://stub.test/v1", apiKey: nil, body: ["stream": true]) { delta in
        seen.append(delta)
    }
    expectEqual("deltas delivered in order", seen, ["Hel", "lo ", "world"])
    expectEqual("streamed text", completion.text, "Hello world")
    expectEqual("server usage preferred", completion.usage?.promptTokens, 3)

    // A server that ignores `stream: true` and answers with one JSON body.
    StubURLProtocol.respond { _ in
        StubURLProtocol.Response(
            status: 200,
            headers: ["Content-Type": "application/json"],
            chunks: [Data(#"{"choices":[{"message":{"content":"whole body"}}]}"#.utf8)]
        )
    }
    var fallback: [String] = []
    let plain = try! await client.stream(baseURL: "http://stub.test/v1", apiKey: nil, body: ["stream": true]) { delta in
        fallback.append(delta)
    }
    expectEqual("non-SSE body is read as a message", plain.text, "whole body")
    expectEqual("non-SSE body still reaches the delta sink", fallback, ["whole body"])

    // reasoning_content is tolerated and ignored.
    StubURLProtocol.respond { _ in
        StubURLProtocol.Response(chunks: [Data("data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"thinking\",\"content\":\"ok\"}}]}\n\ndata: [DONE]\n\n".utf8)])
    }
    let reasoned = try! await client.stream(baseURL: "http://stub.test/v1", apiKey: nil, body: [:]) { _ in }
    expectEqual("reasoning content ignored", reasoned.text, "ok")
}

@MainActor
func testClientHTTPError() async {
    StubURLProtocol.reset()
    StubURLProtocol.respond { _ in
        StubURLProtocol.Response(status: 401, headers: ["Content-Type": "application/json"], chunks: [Data(String(repeating: "x", count: 2000).utf8)])
    }
    let client = OpenAIClient(session: stubSession())
    do {
        _ = try await client.listModels(baseURL: "http://stub.test/v1", apiKey: "sk-secret")
        fail("http error", "expected a failure")
    } catch let error as BridgeError {
        check("status code in message", error.message.contains("401"), error.message)
        check("body excerpt in message", error.message.contains("xxxx"), error.message)
        check("body truncated", error.message.count < 600, "\(error.message.count) characters")
        check("no key in the message", !error.message.contains("sk-secret"), error.message)
    } catch {
        fail("http error", "expected a BridgeError, got \(error)")
    }
}

// MARK: - ConnectionSession

@MainActor
func testConnectionSession() async {
    await withAsyncStore("session") { store, _ in
        let keychain = KeychainStore(service: "amswams.tests", backend: InMemoryKeychainBackend())
        let emitter = EventEmitter()
        let sink = RecordingSink()
        emitter.sink = sink
        let session = ConnectionSession(store: store, keychain: keychain, emitter: emitter, client: OpenAIClient(session: stubSession()))
        let profile = try! store.saveConnection(
            ConnectionProfile(id: "", name: "Stub", baseUrl: "http://stub.test/v1/", model: "m", createdAt: 0, updatedAt: 0)
        )
        try! keychain.set("sk-1234567890ab", for: profile.id)

        expectEqual("profile reads through the store", try! session.profile(for: profile.id)?.id, profile.id)
        check("unknown profile is nil", try! session.profile(for: "conn_nope") == nil)
        expectEqual("api key from keychain", try! session.apiKey(for: profile.id), "sk-1234567890ab")
        let view = session.view(profile)
        check("view reports the key", view.hasKey)
        expectEqual("view masks the key", view.keyHint, "…90ab")

        StubURLProtocol.reset()
        StubURLProtocol.respond { _ in
            StubURLProtocol.Response(headers: ["Content-Type": "application/json"], chunks: [Data(#"{"data":[{"id":"b"},{"id":"a"}]}"#.utf8)])
        }
        expectEqual("models sorted", try! await session.models(for: profile.id), ["a", "b"])

        let connected = await session.connect(profileId: profile.id)
        expectEqual("connect reports connected", connected.state, "connected")
        expectEqual("connect lists models", connected.models, ["a", "b"])
        check("connect measures latency", (connected.latencyMs ?? -1) >= 0)
        check("connect stamps checkedAt", (connected.checkedAt ?? 0) > 0)
        expectEqual("status published", session.status.state, "connected")
        let statuses = sink.all("connection.status")
        check("connecting published first", statuses.first?["status"].flatMap { ($0 as? [String: Any])?["state"] as? String } == "connecting")
        check("connected published last", statuses.last?["status"].flatMap { ($0 as? [String: Any])?["state"] as? String } == "connected")

        let idle = session.disconnect()
        expectEqual("disconnect is idle", idle.state, "idle")
        expectEqual("disconnect published", session.status.state, "idle")

        StubURLProtocol.respond { _ in
            StubURLProtocol.Response(status: 500, headers: [:], chunks: [Data("boom".utf8)])
        }
        let failed = await session.connect(profileId: profile.id)
        expectEqual("connect reports error", failed.state, "error")
        check("error message is readable", failed.message.contains("500"), failed.message)
        check("no key in the status", !failed.message.contains("sk-1234567890ab"))

        let missing = await session.connect(profileId: "conn_nope")
        expectEqual("unknown profile is an error state", missing.state, "error")

        StubURLProtocol.respond { _ in
            StubURLProtocol.Response(
                status: 200,
                headers: ["Content-Type": "application/json"],
                chunks: [Data(#"{"choices":[{"message":{"content":"hi there"}}]}"#.utf8)]
            )
        }
        let tested = await session.testMessage(profileId: profile.id, prompt: "ping")
        check("test message ok", tested.ok)
        expectEqual("test message reply", tested.reply, "hi there")
        check("test message latency", tested.latencyMs >= 0)
        let body = StubURLProtocol.lastBody()
        expectEqual("test message is not streaming", body?["stream"] as? Bool, false)
        check("test message caps max_tokens", (body?["max_tokens"] as? Int ?? 0) > 0)
        check("test message sends the prompt", (body?["messages"] as? [[String: Any]])?.first?["content"] as? String == "ping")

        StubURLProtocol.respond { _ in
            StubURLProtocol.Response(status: 404, headers: [:], chunks: [Data("nope".utf8)])
        }
        let broken = await session.testMessage(profileId: profile.id, prompt: "ping")
        check("test message failure is reported, not thrown", !broken.ok)
        check("test message failure carries the reason", (broken.error ?? "").contains("404"))
    }
}

// MARK: - ChatRunner

@MainActor
struct RunnerFixture {
    let store: Store
    let sink: RecordingSink
    let runner: ChatRunner
    let profile: ConnectionProfile
    let character: Character
    let chat: Chat
}

@MainActor
func makeFixture(_ store: Store, extraBody: String = "") -> RunnerFixture {
    let keychain = KeychainStore(service: "amswams.tests", backend: InMemoryKeychainBackend())
    let emitter = EventEmitter()
    let sink = RecordingSink()
    emitter.sink = sink
    let client = OpenAIClient(session: stubSession())
    let session = ConnectionSession(store: store, keychain: keychain, emitter: emitter, client: client)
    let runner = ChatRunner(store: store, session: session, emitter: emitter, client: client)
    let character = try! store.saveCharacter(
        Character(id: "", name: "Ada", description: "An analyst", firstMessage: "Hello.", createdAt: 0, updatedAt: 0)
    )
    let profile = try! store.saveConnection(
        ConnectionProfile(id: "", name: "Stub", baseUrl: "http://stub.test/v1", model: "stub-model", extraBody: extraBody, createdAt: 0, updatedAt: 0)
    )
    let chat = try! store.saveChat(Chat(id: "", characterId: character.id, title: "T", connectionId: profile.id, createdAt: 0, updatedAt: 0))
    return RunnerFixture(store: store, sink: sink, runner: runner, profile: profile, character: character, chat: chat)
}

@MainActor
func testRunnerSend() async {
    await withAsyncStore("runner-send") { store, _ in
        StubURLProtocol.reset()
        StubURLProtocol.respond { _ in
            StubURLProtocol.Response(chunks: [sseData(["Hel", "lo"])])
        }
        let fixture = makeFixture(store)
        let (chat, ticket) = try! await fixture.runner.send(chatId: fixture.chat.id, content: "hi")

        expectEqual("ticket chat", ticket.chatId, fixture.chat.id)
        expectEqual("ticket message", ticket.messageId, chat.messages.last?.id)
        check("ticket run id", ticket.runId.hasPrefix("run_"))
        expectEqual("user message appended", chat.messages.first?.role, .user)
        expectEqual("user message content", chat.messages.first?.content, "hi")
        expectEqual("assistant message appended", chat.messages.last?.role, .assistant)
        expectEqual("assistant starts empty", chat.messages.last?.content, "")
        check("run is in flight", fixture.runner.isRunning(chatId: fixture.chat.id))

        let done = await waitUntil { fixture.sink.first("run.finished") != nil }
        check("run finished", done)
        check("run no longer in flight", !fixture.runner.isRunning(chatId: fixture.chat.id))
        expectEqual("deltas streamed", fixture.sink.deltas(), "Hello")

        let finished = fixture.sink.first("run.finished")
        expectEqual("finished run id", finished?["runId"] as? String, ticket.runId)
        expectEqual("finished message id", finished?["messageId"] as? String, ticket.messageId)
        let message = finished?["message"] as? [String: Any]
        expectEqual("finished message text", (message?["swipes"] as? [String])?.first, "Hello")
        expectEqual("finished message model", message?["model"] as? String, "stub-model")
        let usage = finished?["usage"] as? [String: Any]
        expectEqual("usage falls back to an estimate", usage?["estimated"] as? Bool, true)
        check("usage has a prompt count", (usage?["promptTokens"] as? Int ?? 0) > 0)

        let persisted = try! store.chat(id: fixture.chat.id)
        expectEqual("reply persisted", persisted?.messages.last?.content, "Hello")
        expectEqual("persisted usage", persisted?.messages.last?.usage?.estimated, true)

        let body = StubURLProtocol.lastBody()
        expectEqual("request streams", body?["stream"] as? Bool, true)
        expectEqual("request model", body?["model"] as? String, "stub-model")
        let sent = body?["messages"] as? [[String: Any]] ?? []
        check("request carries the history", sent.contains { $0["content"] as? String == "hi" })
        check("request omits the empty reply", !sent.contains { ($0["content"] as? String ?? "").isEmpty })
        expectEqual("default temperature", body?["temperature"] as? Double, 0.8)
        expectEqual("default top_p", body?["top_p"] as? Double, 0.95)
    }
}

@MainActor
func testRunnerServerUsage() async {
    await withAsyncStore("runner-usage") { store, _ in
        StubURLProtocol.reset()
        StubURLProtocol.respond { _ in
            StubURLProtocol.Response(chunks: [sseData(["ok"], usage: #"{"prompt_tokens":11,"completion_tokens":4,"total_tokens":15}"#)])
        }
        let fixture = makeFixture(store)
        _ = try! await fixture.runner.send(chatId: fixture.chat.id, content: "hi")
        let done = await waitUntil { fixture.sink.first("run.finished") != nil }
        check("run finished with server usage", done)
        let usage = fixture.sink.first("run.finished")?["usage"] as? [String: Any]
        expectEqual("server usage is not estimated", usage?["estimated"] as? Bool, false)
        expectEqual("server usage total", usage?["totalTokens"] as? Int, 15)
    }
}

@MainActor
func testRunnerStop() async {
    await withAsyncStore("runner-stop") { store, _ in
        StubURLProtocol.reset()
        StubURLProtocol.respond { _ in
            StubURLProtocol.Response(chunks: [sseData(["one"]), sseData([" two"]), sseData([" three"])], chunkDelay: 0.2)
        }
        let fixture = makeFixture(store)
        _ = try! await fixture.runner.send(chatId: fixture.chat.id, content: "hi")
        let started = await waitUntil { !fixture.sink.all("run.delta").isEmpty }
        check("first delta arrived", started)
        fixture.runner.stop(chatId: fixture.chat.id)
        let stopped = await waitUntil { fixture.sink.first("run.stopped") != nil }
        check("run stopped", stopped)
        check("no finished event after a stop", fixture.sink.first("run.finished") == nil)
        check("run cleared", !fixture.runner.isRunning(chatId: fixture.chat.id))
        let message = fixture.sink.first("run.stopped")?["message"] as? [String: Any]
        let partial = (message?["swipes"] as? [String])?.first ?? ""
        check("partial reply kept", partial.hasPrefix("one"), partial)
        let persisted = try! store.chat(id: fixture.chat.id)
        expectEqual("partial reply persisted", persisted?.messages.last?.content, partial)

        fixture.runner.stopAll()
    }
}

@MainActor
func testRunnerFailure() async {
    await withAsyncStore("runner-failure") { store, _ in
        StubURLProtocol.reset()
        StubURLProtocol.respond { _ in
            StubURLProtocol.Response(status: 500, headers: [:], chunks: [Data("upstream exploded".utf8)])
        }
        let fixture = makeFixture(store)
        _ = try! await fixture.runner.send(chatId: fixture.chat.id, content: "hi")
        let failed = await waitUntil { fixture.sink.first("run.failed") != nil }
        check("run failed", failed)
        let payload = fixture.sink.first("run.failed")
        expectEqual("failure names the run", payload?["runId"] as? String != nil, true)
        check("failure carries the reason", (payload?["error"] as? String ?? "").contains("500"))
        let persisted = try! store.chat(id: fixture.chat.id)
        expectEqual("message survives a failure", persisted?.messages.last?.content, "")
        check("run cleared after failure", !fixture.runner.isRunning(chatId: fixture.chat.id))
    }
}

@MainActor
func testRunnerRegenerate() async {
    await withAsyncStore("runner-regenerate") { store, _ in
        StubURLProtocol.reset()
        StubURLProtocol.respond { _ in StubURLProtocol.Response(chunks: [sseData(["first"])])
        }
        let fixture = makeFixture(store)
        let (chat, _) = try! await fixture.runner.send(chatId: fixture.chat.id, content: "hi")
        _ = await waitUntil { fixture.sink.first("run.finished") != nil }
        let assistantId = chat.messages.last!.id

        StubURLProtocol.respond { _ in StubURLProtocol.Response(chunks: [sseData(["second"])]) }
        let (regenerated, ticket) = try! await fixture.runner.regenerate(chatId: fixture.chat.id, messageId: assistantId)
        expectEqual("regenerate targets the same message", ticket.messageId, assistantId)
        expectEqual("new swipe appended", regenerated.messages.last?.swipes, ["first", ""])
        expectEqual("new swipe is active", regenerated.messages.last?.activeSwipe, 1)
        _ = await waitUntil { fixture.sink.all("run.finished").count == 2 }
        let persisted = try! store.chat(id: fixture.chat.id)
        expectEqual("second take streamed", persisted?.messages.last?.swipes, ["first", "second"])

        // A user message that already has a reply regenerates that reply.
        StubURLProtocol.respond { _ in StubURLProtocol.Response(chunks: [sseData(["third"])]) }
        let userId = regenerated.messages.first!.id
        let (swiped, swipedTicket) = try! await fixture.runner.regenerate(chatId: fixture.chat.id, messageId: userId)
        expectEqual("a user turn regenerates the reply that follows it", swipedTicket.messageId, assistantId)
        expectEqual("no extra message appended", swiped.messages.count, regenerated.messages.count)
        _ = await waitUntil { fixture.sink.all("run.finished").count == 3 }

        // Regenerating with no id targets the last assistant message.
        StubURLProtocol.respond { _ in StubURLProtocol.Response(chunks: [sseData(["fourth"])]) }
        let last = try! store.chat(id: fixture.chat.id)!.messages.last!.id
        let (_, lastTicket) = try! await fixture.runner.regenerate(chatId: fixture.chat.id, messageId: nil)
        expectEqual("nil messageId targets the last assistant turn", lastTicket.messageId, last)
        _ = await waitUntil { fixture.sink.all("run.finished").count == 4 }

        // A user turn with nothing after it behaves like `send` with empty content.
        let trailing = try! store.saveChat(
            Chat(
                id: "",
                characterId: fixture.character.id,
                title: "trailing",
                connectionId: fixture.profile.id,
                messages: [Message(id: "", role: .user, swipes: ["ask"], createdAt: 0)],
                createdAt: 0,
                updatedAt: 0
            )
        )
        StubURLProtocol.respond { _ in StubURLProtocol.Response(chunks: [sseData(["fresh"])]) }
        let (appended, appendedTicket) = try! await fixture.runner.regenerate(chatId: trailing.id, messageId: trailing.messages[0].id)
        expectEqual("an unanswered user turn appends a reply", appended.messages.count, 2)
        expectEqual("appended reply is an assistant turn", appended.messages.last?.role, .assistant)
        expectEqual("appended reply is empty", appended.messages.last?.content, "")
        check("ticket points at the new reply", appendedTicket.messageId == appended.messages.last?.id)
        _ = await waitUntil { fixture.sink.all("run.finished").count == 5 }
        expectEqual("appended reply streamed", try! store.chat(id: trailing.id)?.messages.last?.content, "fresh")
    }
}

@MainActor
func testRunnerGuards() async {
    await withAsyncStore("runner-guards") { store, _ in
        StubURLProtocol.reset()
        StubURLProtocol.respond { _ in
            StubURLProtocol.Response(chunks: [sseData(["slow"])], chunkDelay: 0.4)
        }
        let fixture = makeFixture(store)
        _ = try! await fixture.runner.send(chatId: fixture.chat.id, content: "one")
        check("run in flight", fixture.runner.isRunning(chatId: fixture.chat.id))
        do {
            _ = try await fixture.runner.send(chatId: fixture.chat.id, content: "two")
            fail("second send", "expected a BridgeError")
        } catch let error as BridgeError {
            check("second send is refused", error.message.contains("already"), error.message)
        } catch {
            fail("second send", "expected a BridgeError, got \(error)")
        }
        fixture.runner.stopAll()
        _ = await waitUntil { !fixture.runner.isRunning(chatId: fixture.chat.id) }

        let orphan = try! store.saveChat(
            Chat(id: "", characterId: fixture.character.id, title: "orphan", createdAt: 0, updatedAt: 0)
        )
        do {
            _ = try await fixture.runner.send(chatId: orphan.id, content: "hi")
            fail("no connection", "expected a BridgeError")
        } catch let error as BridgeError {
            check("actionable message without a connection", error.message.contains("No connection profile selected"), error.message)
        } catch {
            fail("no connection", "expected a BridgeError, got \(error)")
        }

        do {
            _ = try await fixture.runner.send(chatId: "chat_nope", content: "hi")
            fail("unknown chat", "expected a BridgeError")
        } catch {
            check("unknown chat refused", error is BridgeError)
        }

        let broken = makeFixture(store, extraBody: "{ not json")
        do {
            _ = try await broken.runner.send(chatId: broken.chat.id, content: "hi")
            fail("bad extraBody", "expected a BridgeError")
        } catch let error as BridgeError {
            check("unparsable extraBody is refused", error.message.contains("not valid JSON"), error.message)
        } catch {
            fail("bad extraBody", "expected a BridgeError, got \(error)")
        }
    }
}

@MainActor
func testRunnerExtraBodyAndPreset() async {
    await withAsyncStore("runner-extra") { store, _ in
        StubURLProtocol.reset()
        StubURLProtocol.respond { _ in StubURLProtocol.Response(chunks: [sseData(["ok"])]) }
        let fixture = makeFixture(store, extraBody: #"{"top_k": 40, "stream": false}"#)
        let preset = try! store.savePreset(
            Preset(id: "", name: "P", systemPrompt: "Be brief", temperature: 0.2, topP: 0.5, maxTokens: 128, stop: ["END"], createdAt: 0, updatedAt: 0)
        )
        var settings = try! store.loadSettings()
        settings.activePresetId = preset.id
        _ = try! store.saveSettings(settings)

        _ = try! await fixture.runner.send(chatId: fixture.chat.id, content: "hi")
        _ = await waitUntil { fixture.sink.first("run.finished") != nil }
        let body = StubURLProtocol.lastBody()
        expectEqual("preset temperature", body?["temperature"] as? Double, 0.2)
        expectEqual("preset top_p", body?["top_p"] as? Double, 0.5)
        expectEqual("preset max_tokens", body?["max_tokens"] as? Int, 128)
        expectEqual("preset stop", body?["stop"] as? [String], ["END"])
        expectEqual("extraBody merged", body?["top_k"] as? Int, 40)
        expectEqual("extraBody cannot un-stream", body?["stream"] as? Bool, true)
        let sent = body?["messages"] as? [[String: Any]] ?? []
        check("preset system prompt sent", sent.first?["content"] as? String == "Be brief\n\nName: Ada\nDescription: An analyst", "\(sent.first?["content"] ?? "")")
    }
}

@MainActor
func testPreviewPrompt() async {
    await withAsyncStore("runner-preview") { store, _ in
        let fixture = makeFixture(store)
        var settings = try! store.loadSettings()
        settings.contextLimit = 4096
        _ = try! store.saveSettings(settings)
        _ = try! store.saveChat(
            Chat(
                id: fixture.chat.id,
                characterId: fixture.character.id,
                title: "T",
                connectionId: fixture.profile.id,
                messages: [Message(id: "", role: .user, swipes: ["hello"], createdAt: 0)],
                createdAt: 0,
                updatedAt: 0
            )
        )
        let preview = try! fixture.runner.previewPrompt(chatId: fixture.chat.id)
        expectEqual("preview context limit", preview.contextLimit, 4096)
        check("preview has messages", preview.messages.count >= 2)
        check("preview includes the user turn", preview.messages.contains { $0.content == "hello" })
        check("preview counts tokens", preview.estimatedTokens > 0)

        let orphan = try! store.saveChat(
            Chat(id: "", characterId: fixture.character.id, title: "orphan", createdAt: 0, updatedAt: 0)
        )
        check("preview works without a connection", (try? fixture.runner.previewPrompt(chatId: orphan.id)) != nil)
    }
}

await runProviderTests()

@MainActor
func runProviderTests() async {
    testKeychainStore()
    testRequestBuilder()
    await testClientModelsAndCompletion()
    await testClientStreaming()
    await testClientHTTPError()
    await testConnectionSession()
    await testRunnerSend()
    await testRunnerServerUsage()
    await testRunnerStop()
    await testRunnerFailure()
    await testRunnerRegenerate()
    await testRunnerGuards()
    await testRunnerExtraBodyAndPreset()
    await testPreviewPrompt()
    StubURLProtocol.reset()
}

print(failures == 0 ? "engine tests passed" : "\(failures) failure(s)")
exit(failures == 0 ? 0 : 1)
