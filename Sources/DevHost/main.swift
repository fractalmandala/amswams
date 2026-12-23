import AppKit
import Foundation

let port = UInt16(ProcessInfo.processInfo.environment["AMSWAMS_DEVHOST_PORT"] ?? "") ?? 5200
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

var shutdownHook: (@MainActor () -> Void)?
let sigIntSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
let sigTermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
signal(SIGINT, SIG_IGN)
signal(SIGTERM, SIG_IGN)
sigIntSource.setEventHandler {
    MainActor.assumeIsolated { shutdownHook?() }
    exit(0)
}
sigTermSource.setEventHandler {
    MainActor.assumeIsolated { shutdownHook?() }
    exit(0)
}
sigIntSource.resume()
sigTermSource.resume()

let host: DevHostServer = MainActor.assumeIsolated {
    let model = AppModel(hostKind: "devhost")
    let dispatcher = BridgeDispatcher()
    HandlerRegistry.registerAll(dispatcher: dispatcher, model: model)
    let server = DevHostServer(port: port, dispatcher: dispatcher, paths: model.paths)
    model.eventSink = server
    shutdownHook = { model.shutdown() }
    server.start()
    return server
}

withExtendedLifetime(host) {
    app.run()
}
