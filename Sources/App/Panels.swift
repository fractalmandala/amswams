import AppKit
import UniformTypeIdentifiers

/// Native open/save panels. The DevHost has no window, so handlers must treat a nil picker as
/// "no dialog available" rather than assuming one.
@MainActor
public final class Panels: FilePicking {
    private weak var window: NSWindow?

    public init(window: NSWindow?) {
        self.window = window
    }

    public func pickFile(title: String, extensions: [String]) async -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) }
        return await present(panel)
    }

    public func pickSaveURL(title: String, suggestedName: String, extensions: [String]) async -> URL? {
        let panel = NSSavePanel()
        panel.title = title
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) }
        return await present(panel)
    }

    private func present(_ panel: NSSavePanel) async -> URL? {
        if let window {
            let response = await panel.beginSheetModal(for: window)
            return response == .OK ? panel.url : nil
        }
        return panel.runModal() == .OK ? panel.url : nil
    }
}
