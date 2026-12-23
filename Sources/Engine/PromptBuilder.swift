import Foundation

public enum PromptBuilder {
    // A context meter, not a tokenizer: ~3.7 scalars per token tracks English prose closely enough
    // to draw a bar, and costs nothing compared with running a real vocabulary over every preview.
    private static let scalarsPerToken = 3.7
    private static let perMessageOverhead = 4

    /// Assembles the message array sent to the model: preset system prompt, character and persona
    /// context, example dialogue, then the chat history.
    public static func build(
        character: Character,
        persona: Persona?,
        preset: Preset,
        messages: [Message]
    ) -> [PromptMessage] {
        var out: [PromptMessage] = []
        appendSystem(preset.systemPrompt, to: &out)
        appendSystem(characterBlock(character), to: &out)
        if let persona {
            appendSystem(personaBlock(persona), to: &out)
        }
        appendSystem(character.exampleDialogue, to: &out)
        for message in messages {
            let content = message.content
            guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            if message.role == .system {
                appendSystem(content, to: &out)
            } else {
                out.append(PromptMessage(role: message.role, content: content))
            }
        }
        return out
    }

    public static func estimateTokens(_ text: String) -> Int {
        let count = text.unicodeScalars.count
        guard count > 0 else { return 0 }
        return max(1, Int(Double(count) / scalarsPerToken))
    }

    public static func estimateTokens(_ messages: [PromptMessage]) -> Int {
        messages.reduce(0) { $0 + estimateTokens($1.content) + perMessageOverhead }
    }

    // MARK: - Blocks

    private static func appendSystem(_ text: String, to out: inout [PromptMessage]) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if var last = out.last, last.role == .system {
            out.removeLast()
            last.content += "\n\n" + trimmed
            out.append(last)
        } else {
            out.append(PromptMessage(role: .system, content: trimmed))
        }
    }

    private static func characterBlock(_ character: Character) -> String {
        var lines: [String] = []
        line("Name", character.name, into: &lines)
        line("Tagline", character.tagline, into: &lines)
        line("Description", character.description, into: &lines)
        line("Personality", character.personality, into: &lines)
        line("Scenario", character.scenario, into: &lines)
        return lines.joined(separator: "\n")
    }

    private static func personaBlock(_ persona: Persona) -> String {
        var lines: [String] = []
        line("User persona name", persona.name, into: &lines)
        line("User persona description", persona.description, into: &lines)
        return lines.joined(separator: "\n")
    }

    private static func line(_ label: String, _ value: String, into lines: inout [String]) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lines.append("\(label): \(trimmed)")
    }
}
