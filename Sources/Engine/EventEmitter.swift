import Foundation

/// Native file dialogs live behind a protocol so handlers stay usable from the headless DevHost,
/// where there is no window and therefore no picker.
@MainActor
public protocol FilePicking: AnyObject {
    func pickFile(title: String, extensions: [String]) async -> URL?
    func pickSaveURL(title: String, suggestedName: String, extensions: [String]) async -> URL?
}

/// The single fan-out point for native -> web events. The WKWebView router and the DevHost each
/// adopt `EventSink`; the services only ever see this object.
@MainActor
public final class EventEmitter {
    public weak var sink: EventSink?

    public init() {}

    public func emit(_ event: String, _ data: [String: Any], coalesce: Bool = false) {
        sink?.send(event, data: data, coalesce: coalesce)
    }
}
