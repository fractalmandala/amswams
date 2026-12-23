import Foundation

public struct BridgeError: Error, LocalizedError {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

public struct BridgeMessage {
    public let version: Int
    public let action: String
    public let payload: [String: Any]

    public init?(dictionary: [String: Any]) {
        guard let version = dictionary["v"] as? Int,
              let action = dictionary["action"] as? String else {
            return nil
        }
        self.version = version
        self.action = action
        self.payload = dictionary["payload"] as? [String: Any] ?? [:]
    }

    public func string(_ key: String) throws -> String {
        guard let v = payload[key] as? String, !v.isEmpty else {
            throw BridgeError("Missing string payload field '\(key)'")
        }
        return v
    }

    public func optionalString(_ key: String) -> String? {
        guard let v = payload[key] as? String else { return nil }
        return v.isEmpty ? nil : v
    }

    public func bool(_ key: String, default fallback: Bool = false) -> Bool {
        if let v = payload[key] as? Bool { return v }
        return fallback
    }

    public func int(_ key: String) throws -> Int {
        if let v = payload[key] as? Int { return v }
        if let v = payload[key] as? Double { return Int(v) }
        throw BridgeError("Missing numeric payload field '\(key)'")
    }

    public func optionalInt(_ key: String) -> Int? {
        if let v = payload[key] as? Int { return v }
        if let v = payload[key] as? Double { return Int(v) }
        return nil
    }

    public func double(_ key: String) throws -> Double {
        if let v = payload[key] as? Double { return v }
        if let v = payload[key] as? Int { return Double(v) }
        throw BridgeError("Missing numeric payload field '\(key)'")
    }

    public func dict(_ key: String) -> [String: Any]? {
        payload[key] as? [String: Any]
    }

    public func array(_ key: String) -> [Any]? {
        payload[key] as? [Any]
    }

    /// Decodes a payload field into a contract type.
    public func decode<T: Decodable>(_ type: T.Type, _ key: String) throws -> T {
        guard let value = payload[key] else {
            throw BridgeError("Missing payload field '\(key)'")
        }
        return try JSONCoding.decode(type, from: value)
    }

    public func decodeIfPresent<T: Decodable>(_ type: T.Type, _ key: String) throws -> T? {
        guard let value = payload[key], !(value is NSNull) else { return nil }
        return try JSONCoding.decode(type, from: value)
    }
}

@MainActor
public protocol BridgeHandler: AnyObject {
    var handledActions: [String] { get }
    func handle(_ message: BridgeMessage) async throws -> Any?
}

@MainActor
public protocol EventSink: AnyObject {
    func send(_ event: String, data: [String: Any], coalesce: Bool)
}

public extension EventSink {
    func send(_ event: String, data: [String: Any] = [:]) {
        send(event, data: data, coalesce: false)
    }
}
