import Foundation

public enum CardCodec {
    private static let pngSignature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

    /// Reads a character card from a `.json` file or a PNG carrying an embedded card payload.
    public static func readCharacter(from url: URL) throws -> Character {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw BridgeError("Could not read \(url.lastPathComponent): \(error.localizedDescription)")
        }
        if data.starts(with: pngSignature) {
            return try parse(cardJSON(fromPNG: data), source: url.lastPathComponent)
        }
        return try parse(data, source: url.lastPathComponent)
    }

    public static func extractAvatar(from url: URL) -> Data? {
        guard let data = try? Data(contentsOf: url), data.starts(with: pngSignature) else { return nil }
        return data
    }

    public static func write(_ character: Character, format: CardFormat, avatarData: Data? = nil, to url: URL) throws {
        let json = try cardJSON(character)
        switch format {
        case .json:
            do {
                try json.write(to: url, options: .atomic)
            } catch {
                throw BridgeError("Could not write \(url.lastPathComponent): \(error.localizedDescription)")
            }
        case .png:
            let image: Data
            if let avatarData {
                guard avatarData.starts(with: pngSignature) else {
                    throw BridgeError("The avatar is not a PNG file")
                }
                image = avatarData
            } else {
                image = placeholderPNG()
            }
            let png = try embedding(json: json, in: image)
            do {
                try png.write(to: url, options: .atomic)
            } catch {
                throw BridgeError("Could not write \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Card JSON

    private static func cardJSON(_ character: Character) throws -> Data {
        let encoded: Data
        do {
            encoded = try JSONCoding.encoder.encode(character)
        } catch {
            throw BridgeError("Could not encode the character: \(error.localizedDescription)")
        }
        guard var object = try? JSONSerialization.jsonObject(with: encoded) as? [String: Any] else {
            throw BridgeError("Could not encode the character as a JSON object")
        }
        object["spec"] = "amswams-card"
        object["spec_version"] = 1
        do {
            return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        } catch {
            throw BridgeError("Could not encode the character card: \(error.localizedDescription)")
        }
    }

    private static func parse(_ data: Data, source: String) throws -> Character {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BridgeError("\(source) is neither a JSON character card nor a PNG carrying one")
        }
        let fields: [String: Any]
        if let wrapped = root["data"] as? [String: Any] {
            fields = wrapped.merging(root) { inner, _ in inner }
        } else {
            fields = root
        }

        func text(_ keys: String...) -> String {
            for key in keys {
                if let value = fields[key] as? String { return value }
            }
            return ""
        }

        let name = text("name").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw BridgeError("\(source) is a character card without a name")
        }
        let tags = (fields["tags"] as? [Any])?.compactMap { $0 as? String } ?? []
        let now = AmswamsClock.now()
        return Character(
            id: AmswamsID.make("char"),
            name: name,
            tagline: text("tagline"),
            description: text("description"),
            personality: text("personality"),
            scenario: text("scenario"),
            firstMessage: text("first_mes", "firstMessage"),
            exampleDialogue: text("mes_example", "exampleDialogue"),
            tags: tags,
            createdAt: now,
            updatedAt: now
        )
    }

    // MARK: - PNG

    private struct Chunk {
        let type: String
        let data: Data
        let raw: Data
    }

    private static func chunks(of png: Data) throws -> [Chunk] {
        let png = Data(png)
        guard png.count > pngSignature.count, png.starts(with: pngSignature) else {
            throw BridgeError("Not a PNG file")
        }
        var result: [Chunk] = []
        var offset = pngSignature.count
        while offset + 8 <= png.count {
            let length = Int(readUInt32BE(png, offset))
            let typeStart = offset + 4
            let dataStart = offset + 8
            guard length >= 0, dataStart + length + 4 <= png.count else {
                throw BridgeError("Malformed PNG chunk")
            }
            let type = String(decoding: png.subdata(in: typeStart..<dataStart), as: UTF8.self)
            let data = png.subdata(in: dataStart..<(dataStart + length))
            let raw = png.subdata(in: offset..<(dataStart + length + 4))
            result.append(Chunk(type: type, data: data, raw: raw))
            offset = dataStart + length + 4
            if type == "IEND" { break }
        }
        return result
    }

    private static func cardJSON(fromPNG png: Data) throws -> Data {
        let parsed = try chunks(of: png)
        func text(_ keyword: String) -> Data? {
            for chunk in parsed where chunk.type == "tEXt" {
                let parts = chunk.data.split(separator: 0, maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2, String(decoding: parts[0], as: UTF8.self) == keyword else { continue }
                return parts[1]
            }
            return nil
        }
        guard let encoded = text("ccv3") ?? text("chara") else {
            throw BridgeError("This PNG carries no character card (no 'chara' tEXt chunk)")
        }
        guard let json = Data(base64Encoded: encoded, options: [.ignoreUnknownCharacters]) else {
            throw BridgeError("The character card chunk is not valid base64")
        }
        return json
    }

    private static func embedding(json: Data, in png: Data) throws -> Data {
        let parsed = try chunks(of: png)
        guard parsed.contains(where: { $0.type == "IEND" }) else {
            throw BridgeError("Malformed PNG: no IEND chunk")
        }
        let payload = textChunk(keyword: "chara", text: json.base64EncodedString())
        var out = Data(pngSignature)
        for chunk in parsed {
            if isCardChunk(chunk) { continue }
            if chunk.type == "IEND" { out.append(payload) }
            out.append(chunk.raw)
        }
        return out
    }

    private static func isCardChunk(_ chunk: Chunk) -> Bool {
        guard chunk.type == "tEXt" else { return false }
        let keyword = chunk.data.prefix(while: { $0 != 0 })
        return keyword == Data("chara".utf8) || keyword == Data("ccv3".utf8)
    }

    private static func textChunk(keyword: String, text: String) -> Data {
        var payload = Data(keyword.utf8)
        payload.append(0)
        payload.append(Data(text.utf8))
        var chunk = Data()
        chunk.appendBE(UInt32(payload.count))
        let typeAndData = Data("tEXt".utf8) + payload
        chunk.append(typeAndData)
        chunk.appendBE(crc32(typeAndData))
        return chunk
    }

    private static func placeholderPNG() -> Data {
        var ihdr = Data()
        ihdr.appendBE(UInt32(1))
        ihdr.appendBE(UInt32(1))
        ihdr.append(contentsOf: [8, 6, 0, 0, 0])

        let raw = Data([0, 0, 0, 0, 0])
        var zlib = Data([0x78, 0x01, 0x01])
        zlib.append(UInt8(raw.count & 0xFF))
        zlib.append(UInt8((raw.count >> 8) & 0xFF))
        let inverted = ~UInt16(raw.count)
        zlib.append(UInt8(inverted & 0xFF))
        zlib.append(UInt8((inverted >> 8) & 0xFF))
        zlib.append(raw)
        zlib.appendBE(adler32(raw))

        var png = Data(pngSignature)
        png.append(chunk(type: "IHDR", data: ihdr))
        png.append(chunk(type: "IDAT", data: zlib))
        png.append(chunk(type: "IEND", data: Data()))
        return png
    }

    private static func chunk(type: String, data: Data) -> Data {
        var out = Data()
        out.appendBE(UInt32(data.count))
        let typeAndData = Data(type.utf8) + data
        out.append(typeAndData)
        out.appendBE(crc32(typeAndData))
        return out
    }

    // MARK: - Bytes

    private static func readUInt32BE(_ data: Data, _ offset: Int) -> UInt32 {
        var value: UInt32 = 0
        for index in offset..<(offset + 4) {
            value = (value << 8) | UInt32(data[data.startIndex + index])
        }
        return value
    }

    private static func adler32(_ data: Data) -> UInt32 {
        var a: UInt32 = 1
        var b: UInt32 = 0
        for byte in data {
            a = (a + UInt32(byte)) % 65521
            b = (b + a) % 65521
        }
        return (b << 16) | a
    }

    private static let crcTable: [UInt32] = {
        (0..<256).map { index -> UInt32 in
            var c = UInt32(index)
            for _ in 0..<8 {
                c = (c & 1) == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1
            }
            return c
        }
    }()

    private static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in data {
            c = crcTable[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8)
        }
        return c ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func appendBE(_ value: UInt32) {
        append(UInt8((value >> 24) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8(value & 0xFF))
    }
}
