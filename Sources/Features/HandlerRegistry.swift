import Foundation

/// The single registration point for bridge handlers, shared by the WKWebView router and the DevHost.
/// Handler class names and initialisers are part of the contract: add new handlers here, never in the
/// app shell or the DevHost entry point.
@MainActor
public enum HandlerRegistry {
    public static func registerAll(dispatcher: BridgeDispatcher, model: AppModel) {
        dispatcher.register(AppHandler(model: model))
        dispatcher.register(SettingsHandler(model: model))
        dispatcher.register(CharactersHandler(model: model))
        dispatcher.register(PersonasHandler(model: model))
        dispatcher.register(PresetsHandler(model: model))
        dispatcher.register(ChatsHandler(model: model))
        dispatcher.register(MessagesHandler(model: model))
        dispatcher.register(ConnectionsHandler(model: model))
        dispatcher.register(RunHandler(model: model))
    }
}
