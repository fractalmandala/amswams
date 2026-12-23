import Foundation

@MainActor
public final class PresetsHandler: BridgeHandler {
    private let model: AppModel

    public init(model: AppModel) { self.model = model }

    public var handledActions: [String] { ["presets.list", "presets.save", "presets.delete"] }

    public func handle(_ message: BridgeMessage) async throws -> Any? {
        switch message.action {
        case "presets.list":
            return ["presets": try JSONCoding.object(model.store.listPresets())]
        case "presets.save":
            return ["preset": try JSONCoding.object(try save(message))]
        case "presets.delete":
            let id = try message.string("id")
            guard try model.store.preset(id: id) != nil else {
                throw BridgeError("No preset with id '\(id)'")
            }
            try model.store.deletePreset(id: id)
            return ["ok": true]
        default:
            throw BridgeError("Unknown action \(message.action)")
        }
    }

    private func save(_ message: BridgeMessage) throws -> Preset {
        let input: PresetInput
        do {
            input = try message.decode(PresetInput.self, "preset")
        } catch let error as BridgeError {
            throw error
        } catch {
            throw BridgeError("The 'preset' payload is not a valid preset: \(String(describing: error))")
        }

        let name = try BridgeHandlerSupport.trimmedNonEmpty(input.name, "Preset name")
        guard input.temperature.isFinite, input.temperature >= 0 else {
            throw BridgeError("'temperature' must be a number of zero or more")
        }
        guard input.topP.isFinite, input.topP > 0, input.topP <= 1 else {
            throw BridgeError("'topP' must be a number greater than zero and at most one")
        }
        if let maxTokens = input.maxTokens, maxTokens <= 0 {
            throw BridgeError("'maxTokens' must be greater than zero, or null")
        }

        var record: Preset
        if let id = input.id, !id.isEmpty, let existing = try model.store.preset(id: id) {
            record = existing
        } else {
            record = Preset(id: input.id ?? "", name: name, createdAt: 0, updatedAt: 0)
        }

        record.name = name
        record.systemPrompt = input.systemPrompt
        record.temperature = input.temperature
        record.topP = input.topP
        record.maxTokens = input.maxTokens
        record.stop = input.stop

        return try model.store.savePreset(record)
    }
}
