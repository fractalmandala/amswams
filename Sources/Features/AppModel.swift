import AppKit
import Foundation

/// The one object every handler reaches through. It owns the services; the services never reach back
/// into it, which is what keeps the WKWebView router and the DevHost sharing one code path.
@MainActor
public final class AppModel {
    public let hostKind: String
    public let paths: AmswamsPaths
    public let store: Store
    public let keychain: KeychainStore
    public let session: ConnectionSession
    public let runner: ChatRunner
    public let emitter = EventEmitter()

    public weak var window: NSWindow?
    public var filePicker: FilePicking?
    /// Called after settings are saved, so the host can follow a mode change into the window chrome.
    public var onSettingsChanged: ((Settings) -> Void)?

    public var eventSink: EventSink? {
        get { emitter.sink }
        set { emitter.sink = newValue }
    }

    public init(hostKind: String) {
        self.hostKind = hostKind
        let paths = AmswamsPaths.fromEnvironment()
        self.paths = paths
        try? paths.ensureDirectories()
        let store = Store(paths: paths)
        self.store = store
        let keychain = KeychainStore(service: "dev.fractaldesign.amswams")
        self.keychain = keychain
        let session = ConnectionSession(store: store, keychain: keychain, emitter: emitter)
        self.session = session
        self.runner = ChatRunner(store: store, session: session, emitter: emitter)
    }

    public func emit(_ event: String, _ data: [String: Any], coalesce: Bool = false) {
        emitter.emit(event, data, coalesce: coalesce)
    }

    public func shutdown() {
        runner.stopAll()
    }
}
