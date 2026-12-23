import AppKit
import Foundation
import WebKit

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    private var window: NSWindow!
    private var chromeWebView: WKWebView?
    private var bridgeRouter: BridgeRouter?
    private var model: AppModel!
    private var triedBundleFallback = false

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel(hostKind: "native")
        self.model = model

        let dispatcher = BridgeDispatcher()
        HandlerRegistry.registerAll(dispatcher: dispatcher, model: model)
        dispatcher.verifyAgainstBundledSchema()

        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1440, height: 920),
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        win.title = (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String) ?? "Amswams"
        win.backgroundColor = windowBackground(dark: true)
        win.minSize = NSSize(width: 980, height: 640)
        win.setFrameAutosaveName("AmswamsMainWindow")
        if !win.setFrameUsingName("AmswamsMainWindow") {
            win.center()
        }
        self.window = win
        model.window = win
        model.filePicker = Panels(window: win)

        syncWindowAppearance(to: (try? model.store.loadSettings())?.mode)
        model.onSettingsChanged = { [weak self, weak win] settings in
            self?.syncWindowAppearance(to: settings.mode, window: win)
        }

        let contentView = win.contentView!

        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(AppSchemeHandler(), forURLScheme: AppSchemeHandler.scheme)
        config.setURLSchemeHandler(DataSchemeHandler(), forURLScheme: DataSchemeHandler.scheme)
        #if DEBUG
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        #endif

        let router = BridgeRouter(dispatcher: dispatcher)
        // WebKit copies the configuration on init, so the handler must be registered first.
        config.userContentController.addScriptMessageHandler(router, contentWorld: .page, name: "bridge")

        let chrome = WKWebView(frame: contentView.bounds, configuration: config)
        chrome.autoresizingMask = [.width, .height]
        chrome.navigationDelegate = self
        chrome.uiDelegate = self
        chrome.setValue(false, forKey: "drawsBackground")
        #if DEBUG
        chrome.isInspectable = true
        #endif
        contentView.addSubview(chrome)
        self.chromeWebView = chrome
        router.chromeWebView = chrome
        self.bridgeRouter = router
        model.eventSink = router

        win.delegate = self
        buildMenus()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        loadChrome()
    }

    private func loadChrome() {
        #if DEBUG
        let dev = ProcessInfo.processInfo.environment["AMSWAMS_UI_DEV_SERVER"] ?? "http://localhost:5199"
        if dev != "off", let url = URL(string: dev) {
            chromeWebView?.load(URLRequest(url: url))
            return
        }
        #endif
        loadBundle()
    }

    private func loadBundle() {
        chromeWebView?.load(URLRequest(url: URL(string: "\(AppSchemeHandler.scheme)://app/index.html")!))
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    public func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
    }

    // MARK: - WKNavigationDelegate

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        guard !triedBundleFallback else { return }
        triedBundleFallback = true
        loadBundle()
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        bridgeRouter?.resetInFlight()
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        triedBundleFallback = false
        loadChrome()
    }

    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            return decisionHandler(.cancel)
        }
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == AppSchemeHandler.scheme || scheme == DataSchemeHandler.scheme || scheme == "about" || scheme == "blob" || scheme == "data" {
            return decisionHandler(.allow)
        }
        #if DEBUG
        let host = url.host?.lowercased() ?? ""
        if (scheme == "http" || scheme == "https") && (host == "localhost" || host == "127.0.0.1" || host == "::1") {
            return decisionHandler(.allow)
        }
        #endif
        NSWorkspace.shared.open(url)
        decisionHandler(.cancel)
    }

    // MARK: - Window appearance

    private static let darkWindowBackground = NSColor(calibratedRed: 0.07, green: 0.07, blue: 0.08, alpha: 1.0)
    private static let lightWindowBackground = NSColor.windowBackgroundColor

    private func windowBackground(dark: Bool) -> NSColor {
        dark ? Self.darkWindowBackground : Self.lightWindowBackground
    }

    /// The web view paints the content, but the title bar, the proxy icon and the frame between a
    /// window resize and the next web paint follow the window's own appearance.
    private func syncWindowAppearance(to mode: String?, window: NSWindow? = nil) {
        let target = window ?? self.window
        guard let target else { return }
        let dark = mode != "light"
        target.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        target.backgroundColor = windowBackground(dark: dark)
    }

    // MARK: - Menus

    private func buildMenus() {
        let bar = NSMenu()
        let appName = window.title

        let appMenu = NSMenu(title: appName)
        appMenu.addItem(withTitle: "About \(appName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settings = appMenu.addItem(withTitle: "Settings…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Services", action: nil, keyEquivalent: "")
        NSApp.servicesMenu = appMenu.items.last?.submenu
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileMenu = NSMenu(title: "File")
        let newChat = fileMenu.addItem(withTitle: "New Chat", action: #selector(menuNewChat), keyEquivalent: "n")
        newChat.target = self
        let importCard = fileMenu.addItem(withTitle: "Import Character Card…", action: #selector(menuImportCard), keyEquivalent: "i")
        importCard.target = self
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let viewMenu = NSMenu(title: "View")
        let reload = viewMenu.addItem(withTitle: "Reload Interface", action: #selector(menuReload), keyEquivalent: "r")
        reload.target = self
        let left = viewMenu.addItem(withTitle: "Toggle Roster", action: #selector(menuToggleLeft), keyEquivalent: "")
        left.target = self
        let right = viewMenu.addItem(withTitle: "Toggle Inspector", action: #selector(menuToggleRight), keyEquivalent: "")
        right.target = self
        viewMenu.addItem(.separator())
        let theme = viewMenu.addItem(withTitle: "Next Theme", action: #selector(menuNextTheme), keyEquivalent: "t")
        theme.keyEquivalentModifierMask = [.command, .shift]
        theme.target = self
        let mode = viewMenu.addItem(withTitle: "Toggle Light / Dark", action: #selector(menuToggleMode), keyEquivalent: "l")
        mode.keyEquivalentModifierMask = [.command, .shift]
        mode.target = self
        let palette = viewMenu.addItem(withTitle: "Command Palette…", action: #selector(menuOpenPalette), keyEquivalent: "k")
        palette.target = self
        viewMenu.addItem(.separator())
        let fullScreen = viewMenu.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windowMenu

        let helpMenu = NSMenu(title: "Help")
        let helpItem = helpMenu.addItem(withTitle: "Amswams Help", action: #selector(menuOpenHelp), keyEquivalent: "?")
        helpItem.target = self
        NSApp.helpMenu = helpMenu

        for menu in [appMenu, fileMenu, editMenu, viewMenu, windowMenu, helpMenu] {
            let root = NSMenuItem()
            root.submenu = menu
            bar.addItem(root)
        }
        NSApp.mainMenu = bar
    }

    private func sendMenu(_ action: String) {
        bridgeRouter?.send("app.menuAction", data: ["action": action])
    }

    @objc private func menuNewChat() { sendMenu("newChat") }
    @objc private func menuImportCard() { sendMenu("importCard") }
    @objc private func menuReload() { sendMenu("reload") }
    @objc private func menuToggleLeft() { sendMenu("toggleLeftSidebar") }
    @objc private func menuToggleRight() { sendMenu("toggleRightSidebar") }
    @objc private func menuNextTheme() { sendMenu("nextTheme") }
    @objc private func menuToggleMode() { sendMenu("toggleMode") }
    @objc private func menuOpenSettings() { sendMenu("openSettings") }
    @objc private func menuOpenPalette() { sendMenu("openPalette") }
    @objc private func menuOpenHelp() {
        if let url = URL(string: "https://fractalsvelte.dev/fractalstyler") {
            NSWorkspace.shared.open(url)
        }
    }
}
