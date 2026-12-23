import Foundation

@MainActor
public final class PersonasHandler: BridgeHandler {
    private let model: AppModel

    public init(model: AppModel) { self.model = model }

    public var handledActions: [String] {
        [
            "personas.list",
            "personas.save",
            "personas.delete",
            "personas.setDefault",
            "personas.setAvatar"
        ]
    }

    public func handle(_ message: BridgeMessage) async throws -> Any? {
        switch message.action {
        case "personas.list":
            return ["personas": try JSONCoding.object(model.store.listPersonas())]
        case "personas.save":
            return ["persona": try JSONCoding.object(try save(message))]
        case "personas.delete":
            let id = try message.string("id")
            guard try model.store.persona(id: id) != nil else {
                throw BridgeError("No persona with id '\(id)'")
            }
            try model.store.deletePersona(id: id)
            return ["ok": true]
        case "personas.setDefault":
            let id: String?
            if BridgeHandlerSupport.isExplicitNull(message, "id") {
                id = nil
            } else {
                id = try message.string("id")
            }
            try model.store.setDefaultPersona(id: id)
            return ["personas": try JSONCoding.object(model.store.listPersonas())]
        case "personas.setAvatar":
            return ["persona": try JSONCoding.object(try await setAvatar(message))]
        default:
            throw BridgeError("Unknown action \(message.action)")
        }
    }

    // MARK: - Save

    private func save(_ message: BridgeMessage) throws -> Persona {
        let input: PersonaInput
        do {
            input = try message.decode(PersonaInput.self, "persona")
        } catch let error as BridgeError {
            throw error
        } catch {
            throw BridgeError("The 'persona' payload is not a valid persona: \(String(describing: error))")
        }

        let name = try BridgeHandlerSupport.trimmedNonEmpty(input.name, "Persona name")

        var record: Persona
        if let id = input.id, !id.isEmpty, let existing = try model.store.persona(id: id) {
            record = existing
        } else {
            record = Persona(id: input.id ?? "", name: name, createdAt: 0, updatedAt: 0)
        }

        record.name = name
        record.description = input.description
        record.isDefault = input.isDefault

        // The avatar is owned by `personas.setAvatar`; an input that omits it keeps the current one.
        if let avatar = input.avatar, !avatar.isEmpty {
            guard model.paths.url(avatar) != nil else {
                throw BridgeError("The avatar path must stay inside the data directory")
            }
            record.avatar = avatar
        }

        return try model.store.savePersona(record)
    }

    // MARK: - Avatar

    private func setAvatar(_ message: BridgeMessage) async throws -> Persona {
        let id = try message.string("id")
        guard try model.store.persona(id: id) != nil else {
            throw BridgeError("No persona with id '\(id)'")
        }

        let source: URL
        if let provided = BridgeHandlerSupport.pathURL(message) {
            source = provided
        } else {
            source = try await BridgeHandlerSupport.pickFile(
                model: model,
                title: "Choose a persona avatar",
                extensions: BridgeHandlerSupport.imageExtensions
            )
        }
        try BridgeHandlerSupport.validateImageFile(source)
        return try model.store.setPersonaAvatar(id: id, source: source)
    }
}
