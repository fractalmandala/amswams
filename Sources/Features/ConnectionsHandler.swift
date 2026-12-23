import Foundation

@MainActor
public final class ConnectionsHandler: BridgeHandler {
    private let model: AppModel

    public init(model: AppModel) { self.model = model }

    public var handledActions: [String] {
        [
            "connections.list",
            "connections.save",
            "connections.delete",
            "connections.setKey",
            "connections.clearKey",
            "connections.connect",
            "connections.disconnect",
            "connections.models",
            "connections.testMessage",
            "connections.status"
        ]
    }

    public func handle(_ message: BridgeMessage) async throws -> Any? {
        switch message.action {
        case "connections.list":
            let profiles = try model.store.listConnections()
            return ["profiles": try JSONCoding.object(profiles.map(model.session.view))]
        case "connections.save":
            return ["profile": try JSONCoding.object(model.session.view(try save(message)))]
        case "connections.delete":
            return try delete(message)
        case "connections.setKey":
            return ["profile": try JSONCoding.object(try setKey(message))]
        case "connections.clearKey":
            return ["profile": try JSONCoding.object(try clearKey(message))]
        case "connections.connect":
            let id = try message.string("id")
            _ = try requireProfile(id)
            var status = await model.session.connect(profileId: id)
            status.message = scrubbed(status.message, profileId: id)
            return ["status": try JSONCoding.object(status)]
        case "connections.disconnect":
            let status = model.session.disconnect()
            return ["status": try JSONCoding.object(status)]
        case "connections.models":
            return ["models": try JSONCoding.object(try await models(message))]
        case "connections.testMessage":
            return ["result": try JSONCoding.object(try await testMessage(message))]
        case "connections.status":
            return ["status": try JSONCoding.object(model.session.status)]
        default:
            throw BridgeError("Unknown action \(message.action)")
        }
    }

    // MARK: - Profiles

    private func requireProfile(_ id: String) throws -> ConnectionProfile {
        guard let profile = try model.session.profile(for: id) else {
            throw BridgeError("No connection profile with id '\(id)'")
        }
        return profile
    }

    private func save(_ message: BridgeMessage) throws -> ConnectionProfile {
        let input: ConnectionProfileInput
        do {
            input = try message.decode(ConnectionProfileInput.self, "profile")
        } catch let error as BridgeError {
            throw error
        } catch {
            throw BridgeError("The 'profile' payload is not a valid connection profile: \(String(describing: error))")
        }

        let name = try BridgeHandlerSupport.trimmedNonEmpty(input.name, "Connection name")
        let baseUrl = try validatedBaseURL(input.baseUrl)
        try validateExtraBody(input.extraBody)

        var record: ConnectionProfile
        if let id = input.id, !id.isEmpty, let existing = try model.session.profile(for: id) {
            record = existing
        } else {
            record = ConnectionProfile(
                id: input.id ?? "",
                name: name,
                baseUrl: baseUrl,
                model: input.model,
                createdAt: 0,
                updatedAt: 0
            )
        }

        record.name = name
        record.baseUrl = baseUrl
        record.model = input.model.trimmingCharacters(in: .whitespacesAndNewlines)
        record.autoConnect = input.autoConnect
        record.extraBody = input.extraBody

        return try model.store.saveConnection(record)
    }

    private func validatedBaseURL(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            throw BridgeError("The base URL must be an http or https address, for example http://127.0.0.1:8888/v1")
        }
        return trimmed
    }

    private func validateExtraBody(_ raw: String) throws {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              object is [String: Any] else {
            throw BridgeError("The extra request body must be a JSON object, or left empty")
        }
    }

    private func delete(_ message: BridgeMessage) throws -> [String: Any] {
        let id = try message.string("id")
        _ = try requireProfile(id)
        if model.session.status.profileId == id {
            model.session.disconnect()
        }
        try model.store.deleteConnection(id: id)
        // The stored secret goes with the profile.
        try? model.keychain.delete(account: id)
        return ["ok": true]
    }

    // MARK: - Keys

    /// The keychain account for a profile is its id — the same account `ConnectionSession` reads.
    private func setKey(_ message: BridgeMessage) throws -> ConnectionProfileView {
        let id = try message.string("id")
        let profile = try requireProfile(id)
        let key = try message.string("key").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw BridgeError("The API key is empty.") }

        do {
            try model.keychain.set(key, for: id)
        } catch let error as BridgeError {
            throw BridgeError(scrubbed(error.message, profileId: id))
        } catch {
            throw BridgeError(scrubbed("Could not store the API key: \(error.localizedDescription)", profileId: id))
        }
        return model.session.view(profile)
    }

    private func clearKey(_ message: BridgeMessage) throws -> ConnectionProfileView {
        let id = try message.string("id")
        let profile = try requireProfile(id)
        do {
            try model.keychain.delete(account: id)
        } catch let error as BridgeError {
            throw BridgeError(scrubbed(error.message, profileId: id))
        } catch {
            throw BridgeError(scrubbed("Could not remove the API key: \(error.localizedDescription)", profileId: id))
        }
        return model.session.view(profile)
    }

    // MARK: - Endpoints

    private func models(_ message: BridgeMessage) async throws -> [String] {
        let id = try message.string("id")
        _ = try requireProfile(id)
        do {
            return try await model.session.models(for: id)
        } catch let error as BridgeError {
            throw BridgeError(scrubbed(error.message, profileId: id))
        } catch {
            let described = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
            throw BridgeError(scrubbed("Could not list the models: \(described)", profileId: id))
        }
    }

    private func testMessage(_ message: BridgeMessage) async throws -> TestMessageResult {
        let id = try message.string("id")
        _ = try requireProfile(id)
        let prompt = message.optionalString("prompt") ?? ""
        var result = await model.session.testMessage(profileId: id, prompt: prompt)
        if let error = result.error {
            result.error = scrubbed(error, profileId: id)
        }
        return result
    }

    // MARK: - Secrets

    /// Belt and braces: nothing that may carry a stored key reaches a reply or an error string.
    private func scrubbed(_ text: String, profileId: String) -> String {
        guard let key = try? model.session.apiKey(for: profileId), !key.isEmpty else { return text }
        return text.replacingOccurrences(of: key, with: "«redacted»")
    }
}
