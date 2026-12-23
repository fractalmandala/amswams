import Foundation

/// Owns everything about "which endpoint are we talking to and is it alive": profile lookups, the
/// keychain-backed API key, model listing, connect/disconnect and the one-shot test message.
/// API keys never leave this file — only `hasKey` and a masked hint reach the bridge.
@MainActor
public final class ConnectionSession {
    public private(set) var status = ConnectionStatus()

    private let store: Store
    private let keychain: KeychainStore
    private let emitter: EventEmitter
    private let client: OpenAIClient

    public init(store: Store, keychain: KeychainStore, emitter: EventEmitter) {
        self.store = store
        self.keychain = keychain
        self.emitter = emitter
        self.client = OpenAIClient()
    }

    /// Test/host seam: the same session against a stubbed transport.
    public init(store: Store, keychain: KeychainStore, emitter: EventEmitter, client: OpenAIClient) {
        self.store = store
        self.keychain = keychain
        self.emitter = emitter
        self.client = client
    }

    // MARK: - Profiles and keys

    public func profile(for profileId: String) throws -> ConnectionProfile? {
        try store.connection(id: profileId)
    }

    public func view(_ profile: ConnectionProfile) -> ConnectionProfileView {
        ConnectionProfileView(
            profile: profile,
            hasKey: keychain.has(account: profile.id),
            keyHint: keychain.hint(for: profile.id)
        )
    }

    public func apiKey(for profileId: String) throws -> String? {
        try keychain.secret(for: profileId)
    }

    // MARK: - Endpoints

    /// `GET {baseUrl}/models`, sorted. Sends `Authorization: Bearer …` only when a key is stored.
    public func models(for profileId: String) async throws -> [String] {
        let profile = try require(profileId)
        let key = try keychain.secret(for: profileId)
        return try await client.listModels(baseURL: profile.baseUrl, apiKey: key)
    }

    /// Probes the endpoint and publishes `connecting` → `connected` / `error`. Never throws.
    @discardableResult
    public func connect(profileId: String) async -> ConnectionStatus {
        publish(ConnectionStatus(
            profileId: profileId,
            state: "connecting",
            message: "Connecting…",
            models: [],
            latencyMs: nil,
            checkedAt: AmswamsClock.now()
        ))

        let started = Date()
        do {
            let models = try await models(for: profileId)
            let latency = Date().timeIntervalSince(started) * 1000
            let next = ConnectionStatus(
                profileId: profileId,
                state: "connected",
                message: models.isEmpty
                    ? "Connected, but the server listed no models."
                    : "Connected — \(models.count) model\(models.count == 1 ? "" : "s") available.",
                models: models,
                latencyMs: latency,
                checkedAt: AmswamsClock.now()
            )
            publish(next)
            return next
        } catch let error as BridgeError {
            return publishFailure(profileId: profileId, message: error.message, started: started)
        } catch {
            return publishFailure(
                profileId: profileId,
                message: (error as? LocalizedError)?.errorDescription ?? String(describing: error),
                started: started
            )
        }
    }

    @discardableResult
    public func disconnect() -> ConnectionStatus {
        let next = ConnectionStatus(
            profileId: status.profileId,
            state: "idle",
            message: "Disconnected",
            models: [],
            latencyMs: nil,
            checkedAt: AmswamsClock.now()
        )
        publish(next)
        return next
    }

    /// One non-streaming round trip, so the user can see the endpoint actually answers.
    public func testMessage(profileId: String, prompt: String) async -> TestMessageResult {
        let started = Date()
        do {
            let profile = try require(profileId)
            try requireModel(profile)
            let key = try keychain.secret(for: profileId)
            let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            var body: [String: Any] = [
                "model": profile.model,
                "messages": [["role": "user", "content": trimmed.isEmpty ? "Say hello in one short sentence." : trimmed]],
                "max_tokens": 32,
                "temperature": 0.7,
                "stream": false
            ]
            body = try OpenAIRequestBuilder.merged(body, extraBody: profile.extraBody)
            let completion = try await client.complete(baseURL: profile.baseUrl, apiKey: key, body: body)
            return TestMessageResult(
                ok: true,
                reply: completion.text,
                latencyMs: Date().timeIntervalSince(started) * 1000,
                error: nil
            )
        } catch let error as BridgeError {
            return TestMessageResult(
                ok: false,
                reply: "",
                latencyMs: Date().timeIntervalSince(started) * 1000,
                error: error.message
            )
        } catch {
            return TestMessageResult(
                ok: false,
                reply: "",
                latencyMs: Date().timeIntervalSince(started) * 1000,
                error: (error as? LocalizedError)?.errorDescription ?? String(describing: error)
            )
        }
    }

    /// Publishes a new status to the UI as a `connection.status` event.
    public func publish(_ status: ConnectionStatus) {
        self.status = status
        let payload: [String: Any]
        if let object = (try? JSONCoding.object(status)) as? [String: Any] {
            payload = ["status": object]
        } else {
            payload = ["status": ["state": status.state, "message": status.message, "models": status.models]]
        }
        emitter.emit("connection.status", payload)
    }

    // MARK: - Helpers

    private func require(_ profileId: String) throws -> ConnectionProfile {
        guard let profile = try store.connection(id: profileId) else {
            throw BridgeError("No connection profile with id '\(profileId)'")
        }
        return profile
    }

    private func requireModel(_ profile: ConnectionProfile) throws {
        guard !profile.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BridgeError("The connection '\(profile.name)' has no model id. Open Connections and pick a model.")
        }
    }

    private func publishFailure(profileId: String, message: String, started: Date) -> ConnectionStatus {
        let next = ConnectionStatus(
            profileId: profileId,
            state: "error",
            message: message,
            models: [],
            latencyMs: Date().timeIntervalSince(started) * 1000,
            checkedAt: AmswamsClock.now()
        )
        publish(next)
        return next
    }
}
