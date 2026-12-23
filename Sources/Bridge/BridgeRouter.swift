import Foundation
import OSLog
import WebKit

@MainActor
public final class BridgeRouter: NSObject, WKScriptMessageHandlerWithReply, EventSink {
    private static let logger = Logger(subsystem: "dev.fractaldesign.amswams", category: "bridge")

    private let dispatcher: BridgeDispatcher
    public weak var chromeWebView: WKWebView?
    private let batcher = EventBatcher()

    public init(dispatcher: BridgeDispatcher, chromeWebView: WKWebView? = nil) {
        self.dispatcher = dispatcher
        self.chromeWebView = chromeWebView
        super.init()
        self.batcher.deliverBatch = { [weak self] batch, completion in
            self?.deliver(batch: batch, completion: completion)
        }
    }

    public static func isTrustedChromeMessage(isMainFrame: Bool, originScheme: String, originHost: String) -> Bool {
        guard isMainFrame else { return false }
        let scheme = originScheme.lowercased()
        if scheme == AppSchemeHandler.scheme { return true }
        #if DEBUG
        let host = originHost.lowercased()
        return (scheme == "http" || scheme == "https") && (host == "localhost" || host == "127.0.0.1" || host == "::1")
        #else
        return false
        #endif
    }

    public func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping (Any?, String?) -> Void
    ) {
        let frame = message.frameInfo
        guard Self.isTrustedChromeMessage(
            isMainFrame: frame.isMainFrame,
            originScheme: frame.securityOrigin.protocol,
            originHost: frame.securityOrigin.host
        ) else {
            Self.logger.warning("Rejected untrusted bridge message")
            replyHandler(["ok": false, "error": "Untrusted origin"], nil)
            return
        }

        let body = message.body
        Task { @MainActor in
            let (reply, error) = await self.dispatcher.dispatch(body)
            if let error {
                replyHandler(["ok": false, "error": error], nil)
            } else {
                replyHandler(["ok": true, "reply": reply ?? NSNull()], nil)
            }
        }
    }

    public func send(_ event: String, data: [String: Any], coalesce: Bool) {
        batcher.send(event: event, data: data, coalesce: coalesce)
    }

    public func resetInFlight() {
        batcher.resetInFlight()
    }

    private func deliver(batch: [[String: Any]], completion: @escaping @MainActor () -> Void) {
        guard let chromeWebView else {
            completion()
            return
        }
        guard JSONSerialization.isValidJSONObject(batch),
              let data = try? JSONSerialization.data(withJSONObject: batch),
              let json = String(data: data, encoding: .utf8) else {
            completion()
            return
        }
        let script = """
        const messages = JSON.parse(payload);
        if (window.__amswams && window.__amswams.receiveBatch) {
            window.__amswams.receiveBatch(messages);
        } else {
            const q = window.__amswamsBootstrapEvents || (window.__amswamsBootstrapEvents = []);
            q.push(...messages);
        }
        """
        chromeWebView.callAsyncJavaScript(
            script,
            arguments: ["payload": json],
            in: nil,
            in: .page
        ) { _ in
            Task { @MainActor in
                completion()
            }
        }
    }
}
