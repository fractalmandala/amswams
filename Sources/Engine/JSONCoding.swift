import Foundation

/// One encoder/decoder pair for the whole app, so the bridge, the store and the DevHost
/// cannot drift into three different JSON dialects.
public enum JSONCoding {
    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    public static let decoder = JSONDecoder()

    /// Encodes to a JSON object suitable for a bridge reply.
    public static func object<T: Encodable>(_ value: T) throws -> Any {
        let data = try encoder.encode(value)
        return try JSONSerialization.jsonObject(with: data)
    }

    /// Decodes a bridge payload field that arrived as a loose JSON object.
    public static func decode<T: Decodable>(_ type: T.Type, from any: Any) throws -> T {
        guard JSONSerialization.isValidJSONObject(any) else {
            throw BridgeError("Payload is not a JSON object")
        }
        let data = try JSONSerialization.data(withJSONObject: any)
        return try decoder.decode(type, from: data)
    }

    public static func decode<T: Decodable>(_ type: T.Type, fromData data: Data) throws -> T {
        try decoder.decode(type, from: data)
    }

    public static func encodeToFile<T: Encodable>(_ value: T, at url: URL) throws {
        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)
    }

    public static func decodeFromFile<T: Decodable>(_ type: T.Type, at url: URL) throws -> T {
        try decoder.decode(type, from: Data(contentsOf: url))
    }
}
