import Foundation
import UniformTypeIdentifiers
import WebKit

/// Serves the compiled Svelte bundle from `Resources/ui` at `amswams://app/...`.
public final class AppSchemeHandler: NSObject, WKURLSchemeHandler {
    public static let scheme = "amswams"

    public func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let root = Bundle.main.resourceURL?.appendingPathComponent("ui").standardizedFileURL else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }

        var path = url.path
        if path.isEmpty || path == "/" { path = "/index.html" }
        let relPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        var file = root.appendingPathComponent(relPath).standardizedFileURL

        // SPA fallback if path has no extension
        if !FileManager.default.fileExists(atPath: file.path) && file.pathExtension.isEmpty {
            file = root.appendingPathComponent("index.html").standardizedFileURL
        }

        let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard file.path.hasPrefix(rootPrefix),
              let data = try? Data(contentsOf: file) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }

        let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        let headers = [
            "Content-Type": mime,
            "Content-Length": "\(data.count)",
            "Cache-Control": "no-cache"
        ]
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    public func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}
}
