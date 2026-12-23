import Foundation
import Network
import UniformTypeIdentifiers

@MainActor
public final class DevHostServer: EventSink {
    private let port: UInt16
    private let dispatcher: BridgeDispatcher
    private let paths: AmswamsPaths
    private let batcher = EventBatcher()
    private var listener: NWListener?
    private var streams: [ObjectIdentifier: NWConnection] = [:]

    public init(port: UInt16, dispatcher: BridgeDispatcher, paths: AmswamsPaths) {
        self.port = port
        self.dispatcher = dispatcher
        self.paths = paths
        self.batcher.deliverBatch = { [weak self] batch, completion in
            self?.broadcast(batch: batch, completion: completion)
        }
    }

    public func start() {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        params.allowLocalEndpointReuse = true
        do {
            listener = try NWListener(using: params)
        } catch {
            FileHandle.standardError.write(Data("[amswams-devhost] cannot listen on 127.0.0.1:\(port): \(error)\n".utf8))
            exit(1)
        }
        listener?.newConnectionHandler = { [weak self] conn in
            Task { @MainActor in
                self?.accept(conn)
            }
        }
        listener?.start(queue: .main)
        FileHandle.standardError.write(Data("[amswams-devhost] listening on http://127.0.0.1:\(port)\n".utf8))
    }

    public func send(_ event: String, data: [String: Any], coalesce: Bool) {
        batcher.send(event: event, data: data, coalesce: coalesce)
    }

    private func accept(_ conn: NWConnection) {
        conn.stateUpdateHandler = { [weak self, weak conn] state in
            guard let conn else { return }
            if case .failed = state {
                Task { @MainActor in self?.streams.removeValue(forKey: ObjectIdentifier(conn)) }
            } else if case .cancelled = state {
                Task { @MainActor in self?.streams.removeValue(forKey: ObjectIdentifier(conn)) }
            }
        }
        conn.start(queue: .main)
        receiveRequest(conn: conn, buffer: Data())
    }

    private func receiveRequest(conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            Task { @MainActor in
                guard let self else { return }
                var buf = buffer
                if let data { buf.append(data) }
                if let req = Request.parse(from: buf) {
                    self.handle(req, on: conn)
                    return
                }
                if isComplete || error != nil {
                    conn.cancel()
                    return
                }
                self.receiveRequest(conn: conn, buffer: buf)
            }
        }
    }

    private func handle(_ req: Request, on conn: NWConnection) {
        guard req.isLocal else {
            return respondJSON(conn, status: 403, body: ["ok": false, "error": "Local pages only"])
        }
        switch (req.method, req.path) {
        case ("GET", "/__host/ping"):
            respondJSON(conn, status: 200, body: [
                "schema": BridgeDispatcher.schemaVersion,
                "host": "devhost",
                "app": "amswams"
            ])

        case ("POST", "/__host/bridge"):
            guard req.header("content-type")?.lowercased().contains("application/json") == true,
                  let body = try? JSONSerialization.jsonObject(with: req.body) else {
                return respondJSON(conn, status: 400, body: ["ok": false, "error": "Invalid JSON message"])
            }
            Task { @MainActor in
                let (reply, error) = await self.dispatcher.dispatch(body)
                if let error {
                    self.respondJSON(conn, status: 200, body: ["ok": false, "error": error])
                } else {
                    self.respondJSON(conn, status: 200, body: ["ok": true, "reply": reply ?? NSNull()])
                }
            }

        case ("GET", "/__host/events"):
            let head = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nConnection: keep-alive\r\n\r\n: connected\n\n"
            conn.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
            streams[ObjectIdentifier(conn)] = conn
            batcher.resetInFlight()

        case ("GET", "/__host/file"):
            guard let rel = req.query["path"],
                  DataSchemeHandler.allowedPrefixes.contains(where: { rel.hasPrefix($0) }),
                  let file = paths.url(rel),
                  let data = try? Data(contentsOf: file) else {
                return respondJSON(conn, status: 404, body: ["ok": false, "error": "Not found"])
            }
            let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            respond(conn, status: 200, contentType: mime, body: data)

        default:
            respondJSON(conn, status: 404, body: ["ok": false, "error": "Not found"])
        }
    }

    private func broadcast(batch: [[String: Any]], completion: @escaping @MainActor () -> Void) {
        guard JSONSerialization.isValidJSONObject(batch),
              let data = try? JSONSerialization.data(withJSONObject: batch),
              let json = String(data: data, encoding: .utf8) else {
            completion()
            return
        }
        let frame = Data("data: \(json)\n\n".utf8)
        let active = Array(streams.values)
        for conn in active {
            conn.send(content: frame, completion: .contentProcessed { [weak self, weak conn] error in
                if error != nil, let conn {
                    Task { @MainActor in self?.streams.removeValue(forKey: ObjectIdentifier(conn)) }
                }
            })
        }
        completion()
    }

    private func respondJSON(_ conn: NWConnection, status: Int, body: Any) {
        let jsonData = (try? JSONSerialization.data(withJSONObject: body)) ?? Data("{\"ok\":false}".utf8)
        respond(conn, status: status, contentType: "application/json", body: jsonData)
    }

    private func respond(_ conn: NWConnection, status: Int, contentType: String, body: Data) {
        let statusText = status == 200 ? "OK" : status == 400 ? "Bad Request" : status == 403 ? "Forbidden" : "Not Found"
        let head = "HTTP/1.1 \(status) \(statusText)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(body)
        conn.send(content: payload, completion: .contentProcessed { _ in conn.cancel() })
    }

    private struct Request {
        let method: String
        let path: String
        let query: [String: String]
        let headers: [String: String]
        let body: Data

        func header(_ name: String) -> String? {
            headers[name.lowercased()]
        }

        var isLocal: Bool {
            func isLocalHost(_ hostPort: String) -> Bool {
                var h = hostPort.trimmingCharacters(in: .whitespaces)
                if h.hasPrefix("[") {
                    h = String(h.prefix { $0 != "]" }) + "]"
                } else if let colon = h.lastIndex(of: ":") {
                    h = String(h[..<colon])
                }
                return ["localhost", "127.0.0.1", "[::1]"].contains(h.lowercased())
            }
            guard let host = headers["host"], isLocalHost(host) else { return false }
            if let origin = headers["origin"] {
                guard let u = URL(string: origin), u.scheme == "http",
                      let oh = u.host?.lowercased(),
                      ["localhost", "127.0.0.1", "::1"].contains(oh) else { return false }
            }
            if headers["sec-fetch-site"] == "cross-site" { return false }
            return true
        }

        static func parse(from buffer: Data) -> Request? {
            let separator = Data("\r\n\r\n".utf8)
            guard let sepRange = buffer.range(of: separator) else { return nil }
            let headerData = buffer[..<sepRange.lowerBound]
            guard let headerStr = String(data: headerData, encoding: .utf8) else { return nil }
            let lines = headerStr.components(separatedBy: "\r\n")
            guard let reqLine = lines.first else { return nil }
            let parts = reqLine.split(separator: " ", maxSplits: 2)
            guard parts.count >= 2 else { return nil }
            let method = String(parts[0]).uppercased()
            let rawTarget = String(parts[1])
            let targetParts = rawTarget.components(separatedBy: "?")
            let path = targetParts.first ?? rawTarget

            var query: [String: String] = [:]
            if targetParts.count > 1 {
                for pair in targetParts.dropFirst().joined(separator: "?").components(separatedBy: "&") {
                    let kv = pair.components(separatedBy: "=")
                    guard kv.count == 2 else { continue }
                    query[kv[0]] = kv[1].removingPercentEncoding ?? kv[1]
                }
            }

            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                if let colon = line.firstIndex(of: ":") {
                    let k = String(line[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
                    let v = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    headers[k] = v
                }
            }

            let contentLength = Int(headers["content-length"] ?? "0") ?? 0
            let bodyStart = sepRange.upperBound
            guard buffer.count - bodyStart >= contentLength else { return nil }
            let body = buffer.subdata(in: bodyStart..<(bodyStart + contentLength))
            return Request(method: method, path: path, query: query, headers: headers, body: body)
        }
    }
}
