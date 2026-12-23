import Foundation

@MainActor
public final class CharactersHandler: BridgeHandler {
    private let model: AppModel

    public init(model: AppModel) { self.model = model }

    public var handledActions: [String] {
        [
            "characters.list",
            "characters.get",
            "characters.save",
            "characters.delete",
            "characters.setAvatar",
            "characters.import",
            "characters.export"
        ]
    }

    public func handle(_ message: BridgeMessage) async throws -> Any? {
        switch message.action {
        case "characters.list":
            return ["characters": try JSONCoding.object(model.store.listCharacters())]
        case "characters.get":
            return ["character": try JSONCoding.object(try requireCharacter(message))]
        case "characters.save":
            return ["character": try JSONCoding.object(try save(message))]
        case "characters.delete":
            let id = try message.string("id")
            _ = try requireCharacter(id: id)
            try model.store.deleteCharacter(id: id)
            return ["ok": true]
        case "characters.setAvatar":
            return ["character": try JSONCoding.object(try await setAvatar(message))]
        case "characters.import":
            return ["characters": try JSONCoding.object(try await importCards(message))]
        case "characters.export":
            return ["path": try await exportCard(message)]
        default:
            throw BridgeError("Unknown action \(message.action)")
        }
    }

    // MARK: - Reads

    private func requireCharacter(id: String) throws -> Character {
        guard let character = try model.store.character(id: id) else {
            throw BridgeError("No character with id '\(id)'")
        }
        return character
    }

    private func requireCharacter(_ message: BridgeMessage) throws -> Character {
        try requireCharacter(id: try message.string("id"))
    }

    // MARK: - Save

    private func save(_ message: BridgeMessage) throws -> Character {
        let input = try decodeInput(message)
        let name = try BridgeHandlerSupport.trimmedNonEmpty(input.name, "Character name")

        var record: Character
        if let id = input.id, !id.isEmpty, let existing = try model.store.character(id: id) {
            record = existing
        } else {
            record = Character(id: input.id ?? "", name: name, createdAt: 0, updatedAt: 0)
        }

        record.name = name
        record.tagline = input.tagline
        record.description = input.description
        record.personality = input.personality
        record.scenario = input.scenario
        record.firstMessage = input.firstMessage
        record.exampleDialogue = input.exampleDialogue
        record.tags = input.tags
        record.favorite = input.favorite

        // The avatar is owned by `characters.setAvatar`; an input that omits it keeps the current one.
        if let avatar = input.avatar, !avatar.isEmpty {
            guard model.paths.url(avatar) != nil else {
                throw BridgeError("The avatar path must stay inside the data directory")
            }
            record.avatar = avatar
        }

        return try model.store.saveCharacter(record)
    }

    private func decodeInput(_ message: BridgeMessage) throws -> CharacterInput {
        do {
            return try message.decode(CharacterInput.self, "character")
        } catch let error as BridgeError {
            throw error
        } catch {
            throw BridgeError("The 'character' payload is not a valid character: \(String(describing: error))")
        }
    }

    // MARK: - Avatar

    private func setAvatar(_ message: BridgeMessage) async throws -> Character {
        let id = try message.string("id")
        _ = try requireCharacter(id: id)

        let source: URL
        if let provided = BridgeHandlerSupport.pathURL(message) {
            source = provided
        } else {
            source = try await BridgeHandlerSupport.pickFile(
                model: model,
                title: "Choose a character avatar",
                extensions: BridgeHandlerSupport.imageExtensions
            )
        }
        try BridgeHandlerSupport.validateImageFile(source)
        return try model.store.setCharacterAvatar(id: id, source: source)
    }

    // MARK: - Import

    private func importCards(_ message: BridgeMessage) async throws -> [Character] {
        let sources: [URL]
        if let provided = BridgeHandlerSupport.pathURL(message) {
            sources = try cardURLs(at: provided)
        } else {
            let picked = try await BridgeHandlerSupport.pickFile(
                model: model,
                title: "Choose a character card",
                extensions: BridgeHandlerSupport.cardExtensions
            )
            sources = try cardURLs(at: picked)
        }

        var imported: [Character] = []
        var failures: [String] = []

        for url in sources {
            do {
                let card = try CardCodec.readCharacter(from: url)
                var saved = try model.store.saveCharacter(card)
                if let embedded = CardCodec.extractAvatar(from: url) {
                    saved = try installEmbeddedAvatar(embedded, for: saved.id)
                }
                imported.append(saved)
            } catch let error as BridgeError {
                failures.append("\(url.lastPathComponent): \(error.message)")
            } catch {
                failures.append("\(url.lastPathComponent): could not be read")
            }
        }

        if !failures.isEmpty {
            BridgeHandlerSupport.notice(
                model: model,
                level: "warning",
                "Some character cards were skipped — " + failures.joined(separator: "; ")
            )
        }
        guard !imported.isEmpty else {
            throw BridgeError("No character card could be imported. " + failures.joined(separator: "; "))
        }
        return imported
    }

    /// A path may point at one card or at a folder of cards; every file in it is attempted.
    private func cardURLs(at url: URL) throws -> [URL] {
        guard BridgeHandlerSupport.exists(url) else {
            throw BridgeError("No character card at \(url.lastPathComponent).")
        }
        if BridgeHandlerSupport.isDirectory(url) {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
            let files = names.sorted()
                .map { url.appendingPathComponent($0) }
                .filter {
                    BridgeHandlerSupport.cardExtensions.contains($0.pathExtension.lowercased())
                        && !BridgeHandlerSupport.isDirectory($0)
                }
            guard !files.isEmpty else {
                throw BridgeError("\(url.lastPathComponent) holds no .json or .png character cards.")
            }
            return files
        }
        return [url]
    }

    private func installEmbeddedAvatar(_ data: Data, for id: String) throws -> Character {
        let staged = FileManager.default.temporaryDirectory
            .appendingPathComponent("amswams-card-avatar-\(UUID().uuidString).png")
        do {
            try data.write(to: staged, options: .atomic)
        } catch {
            throw BridgeError("Could not stage the card's embedded avatar.")
        }
        defer { try? FileManager.default.removeItem(at: staged) }
        return try model.store.setCharacterAvatar(id: id, source: staged)
    }

    // MARK: - Export

    private func exportCard(_ message: BridgeMessage) async throws -> String {
        let character = try requireCharacter(message)
        let rawFormat = try message.string("format")
        guard let format = CardFormat(rawValue: rawFormat.lowercased()) else {
            throw BridgeError("Unknown card format '\(rawFormat)'. Use json or png.")
        }
        let ext = format.rawValue

        let destination: URL
        if let provided = BridgeHandlerSupport.pathURL(message) {
            destination = provided.pathExtension.isEmpty ? provided.appendingPathExtension(ext) : provided
        } else {
            destination = try await BridgeHandlerSupport.pickSaveURL(
                model: model,
                title: "Export character card",
                suggestedName: "\(fileName(for: character.name)).\(ext)",
                extensions: [ext]
            )
        }
        try BridgeHandlerSupport.requireParentDirectory(destination)

        let avatar = BridgeHandlerSupport.avatarData(model: model, relative: character.avatar)
        try CardCodec.write(character, format: format, avatarData: avatar, to: destination)
        return destination.path
    }

    private func fileName(for name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "character" : cleaned
    }
}
