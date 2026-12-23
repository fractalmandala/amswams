import Foundation
import UniformTypeIdentifiers
import WebKit

/// Serves user assets (avatars) from the app data dir at `amswamsdata://local/<relative path>`.
///
/// Read-only and confined: the path must resolve inside one of `allowedPrefixes`, so the web view can
/// never reach an arbitrary file on disk through this scheme.
public final class DataSchemeHandler: NSObject, WKURLSchemeHandler {
    public static let scheme = "amswamsdata"
    public static let host = "local"
    public static let allowedPrefixes = ["characters/avatars/", "personas/avatars/"]

    private let paths: AmswamsPaths

    public init(paths: AmswamsPaths = .fromEnvironment()) {
        self.paths = paths
    }

    public func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              url.host?.lowercased() == Self.host else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }

        var rel = url.path
        if rel.hasPrefix("/") { rel = String(rel.dropFirst()) }
        guard Self.allowedPrefixes.contains(where: { rel.hasPrefix($0) }),
              let file = paths.url(rel),
              let data = try? Data(contentsOf: file) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }

        let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        let headers = [
            "Content-Type": mime,
            "Content-Length": "\(data.count)",
            "Cache-Control": "no-cache",
            "Access-Control-Allow-Origin": "*"
        ]
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    public func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}
}
