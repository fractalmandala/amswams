import Foundation

/// The text (and optional usage) a completion endpoint produced.
public struct OpenAICompletion: Sendable {
    public var text: String
    public var usage: Usage?
    public var model: String?

    public init(text: String, usage: Usage? = nil, model: String? = nil) {
        self.text = text
        self.usage = usage
        self.model = model
    }
}

/// Builds request bodies for an OpenAI-compatible endpoint: the profile's `extraBody` is raw JSON
/// merged over the computed fields, minus the keys that must stay under native control.
public enum OpenAIRequestBuilder {
    public static let protectedKeys: Set<String> = ["stream", "messages"]

    /// Merges `extraBody` (a raw JSON object string) into `base`. Throws when it is not an object.
    public static func merged(_ base: [String: Any], extraBody: String) throws -> [String: Any] {
        let trimmed = extraBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        guard let data = trimmed.data(using: .utf8) else {
            throw BridgeError("The extra request body is not valid UTF-8")
        }
        let parsed: Any
        do {
            parsed = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw BridgeError("The extra request body is not valid JSON: \(error.localizedDescription)")
        }
        guard let object = parsed as? [String: Any] else {
            throw BridgeError("The extra request body must be a JSON object, for example {\"top_k\": 40}")
        }
        var out = base
        for (key, value) in object where !protectedKeys.contains(key) {
            out[key] = value
        }
        return out
    }

    /// Joins the OpenAI-compatible root with a path, tolerating trailing slashes on the base.
    public static func endpoint(base: String, path: String) throws -> URL {
        var root = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while root.hasSuffix("/") { root.removeLast() }
        guard !root.isEmpty else { throw BridgeError("The connection has no base URL") }
        guard let url = URL(string: root + path), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil else {
            throw BridgeError("'\(base)' is not a valid http(s) base URL")
        }
        return url
    }
}

/// URLSession transport for OpenAI-compatible servers. No third-party dependencies; tolerant of the
/// many dialects in the wild (SSE or plain JSON, `data:` with or without a space, `[DONE]` or not).
public final class OpenAIClient {
    private let session: URLSession

    public init(configuration: URLSessionConfiguration = OpenAIClient.defaultConfiguration()) {
        session = URLSession(configuration: configuration)
    }

    public init(session: URLSession) {
        self.session = session
    }

    public static func defaultConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 120
        configuration.timeoutIntervalForResource = 3600
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        return configuration
    }

    // MARK: - Models

    public func listModels(baseURL: String, apiKey: String?, timeout: TimeInterval = 30) async throws -> [String] {
        let url = try OpenAIRequestBuilder.endpoint(base: baseURL, path: "/models")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        Self.authorize(&request, apiKey: apiKey)

        let data = try await perform(request)
        guard let json = try? JSONSerialization.jsonObject(with: data) else {
            throw BridgeError("The models endpoint did not return JSON")
        }
        let entries: [Any]
        if let object = json as? [String: Any], let data = object["data"] as? [Any] {
            entries = data
        } else if let array = json as? [Any] {
            entries = array
        } else {
            throw BridgeError("The models endpoint returned an unexpected shape")
        }
        var ids: [String] = []
        for entry in entries {
            if let object = entry as? [String: Any], let id = object["id"] as? String, !id.isEmpty {
                ids.append(id)
            } else if let id = entry as? String, !id.isEmpty {
                ids.append(id)
            }
        }
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }.sorted()
    }

    // MARK: - Non-streaming completion

    public func complete(
        baseURL: String,
        apiKey: String?,
        body: [String: Any],
        timeout: TimeInterval = 60
    ) async throws -> OpenAICompletion {
        let url = try OpenAIRequestBuilder.endpoint(base: baseURL, path: "/chat/completions")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        Self.authorize(&request, apiKey: apiKey)
        request.httpBody = try Self.encode(body)

        let data = try await perform(request)
        return try Self.completion(fromJSON: data)
    }

    // MARK: - Streaming completion

    /// Streams `choices[0].delta.content` chunks into `onDelta` as they arrive and returns the full
    /// text. Every character of the returned text was also delivered through `onDelta`. A server that
    /// ignores `stream: true` and answers with a plain JSON body still works: the body is detected
    /// and read from `choices[0].message.content`.
    ///
    /// `onDelta` is main-actor isolated, so a caller living on the main actor can touch its own state
    /// and the event emitter without a data race.
    public func stream(
        baseURL: String,
        apiKey: String?,
        body: [String: Any],
        timeout: TimeInterval = 600,
        onDelta: @MainActor (String) -> Void
    ) async throws -> OpenAICompletion {
        let url = try OpenAIRequestBuilder.endpoint(base: baseURL, path: "/chat/completions")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        Self.authorize(&request, apiKey: apiKey)
        request.httpBody = try Self.encode(body)

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request)
        } catch {
            throw Self.transportError(error, url)
        }
        try checkCancellation()
        if let http = response as? HTTPURLResponse, http.statusCode < 200 || http.statusCode >= 300 {
            var raw = Data()
            do {
                for try await byte in bytes { raw.append(byte) }
            } catch {
                throw Self.transportError(error, url)
            }
            throw Self.httpError(status: http.statusCode, body: raw, url: url)
        }

        var sawEventStream = false
        var plainLines: [String] = []
        var text = ""
        var usage: Usage?
        var model: String?

        func handle(_ payload: String) async {
            let trimmed = payload.trimmingCharacters(in: .whitespaces)
            guard trimmed != "[DONE]", !trimmed.isEmpty else { return }
            guard let data = trimmed.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            if let id = json["model"] as? String { model = id }
            if let reported = Self.usage(from: json["usage"]) { usage = reported }
            guard let choices = json["choices"] as? [Any], let first = choices.first as? [String: Any] else { return }
            var content: String?
            if let delta = first["delta"] as? [String: Any] {
                content = delta["content"] as? String
            } else if let message = first["message"] as? [String: Any] {
                // Some servers answer a streaming request with a complete message object.
                content = message["content"] as? String
            }
            guard let content, !content.isEmpty else { return }
            text += content
            await onDelta(content)
        }

        do {
            for try await line in bytes.lines {
                try checkCancellation()
                guard line.hasPrefix("data:") else {
                    if !sawEventStream { plainLines.append(line) }
                    continue
                }
                if !sawEventStream {
                    sawEventStream = true
                    plainLines.removeAll(keepingCapacity: true)
                }
                await handle(String(line.dropFirst(5)))
            }
        } catch {
            throw Self.transportError(error, url)
        }

        guard sawEventStream else {
            // Not SSE at all: the server ignored `stream: true` and sent one JSON body.
            let completion = try Self.completion(fromJSON: Data(plainLines.joined(separator: "\n").utf8))
            if !completion.text.isEmpty { await onDelta(completion.text) }
            return completion
        }
        return OpenAICompletion(text: text, usage: usage, model: model)
    }

    // MARK: - Helpers

    private func perform(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw Self.transportError(error, request.url)
        }
        try checkCancellation()
        if let http = response as? HTTPURLResponse, http.statusCode < 200 || http.statusCode >= 300 {
            throw Self.httpError(status: http.statusCode, body: data, url: request.url)
        }
        return data
    }

    private func checkCancellation() throws {
        try Task.checkCancellation()
    }

    private static func authorize(_ request: inout URLRequest, apiKey: String?) {
        guard let apiKey, !apiKey.isEmpty else { return }
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
    }

    private static func encode(_ body: [String: Any]) throws -> Data {
        guard JSONSerialization.isValidJSONObject(body) else {
            throw BridgeError("The request body could not be encoded as JSON")
        }
        do {
            return try JSONSerialization.data(withJSONObject: body)
        } catch {
            throw BridgeError("The request body could not be encoded as JSON: \(error.localizedDescription)")
        }
    }

    private static func completion(fromJSON data: Data) throws -> OpenAICompletion {
        guard !data.isEmpty else { throw BridgeError("The server returned an empty response") }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BridgeError("The server returned a response that is not JSON: \(Self.excerpt(data))")
        }
        if let error = json["error"] {
            let text = (error as? [String: Any])?["message"] as? String ?? String(describing: error)
            throw BridgeError("The server reported an error: \(text)")
        }
        let model = json["model"] as? String
        let usage = Self.usage(from: json["usage"])
        guard let choices = json["choices"] as? [Any], let first = choices.first as? [String: Any] else {
            throw BridgeError("The server response contained no choices")
        }
        if let message = first["message"] as? [String: Any], let content = message["content"] as? String {
            return OpenAICompletion(text: content, usage: usage, model: model)
        }
        if let text = first["text"] as? String {
            return OpenAICompletion(text: text, usage: usage, model: model)
        }
        if let delta = first["delta"] as? [String: Any], let content = delta["content"] as? String {
            return OpenAICompletion(text: content, usage: usage, model: model)
        }
        throw BridgeError("The server response contained no message content")
    }

    private static func usage(from any: Any?) -> Usage? {
        guard let object = any as? [String: Any] else { return nil }
        func int(_ key: String) -> Int? {
            if let value = object[key] as? Int { return value }
            if let value = object[key] as? Double { return Int(value) }
            return nil
        }
        let prompt = int("prompt_tokens")
        let completion = int("completion_tokens")
        let total = int("total_tokens")
        guard prompt != nil || completion != nil || total != nil else { return nil }
        return Usage(promptTokens: prompt, completionTokens: completion, totalTokens: total, estimated: false)
    }

    private static func transportError(_ error: Error, _ url: URL?) -> Error {
        if error is CancellationError || Task.isCancelled { return CancellationError() }
        if let urlError = error as? URLError, urlError.code == .cancelled { return CancellationError() }
        let host = url?.host ?? "the server"
        if let bridge = error as? BridgeError { return bridge }
        return BridgeError("Could not reach \(host): \((error as NSError).localizedDescription)")
    }

    private static func httpError(status: Int, body: Data, url: URL?) -> BridgeError {
        let host = url?.host ?? "the server"
        let excerpt = Self.excerpt(body)
        return BridgeError(excerpt.isEmpty
            ? "The server at \(host) answered HTTP \(status)"
            : "The server at \(host) answered HTTP \(status): \(excerpt)")
    }

    private static func excerpt(_ data: Data, limit: Int = 400) -> String {
        let text = String(decoding: data.prefix(limit * 4), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        return text.count > limit ? String(text.prefix(limit)) + "…" : text
    }
}
