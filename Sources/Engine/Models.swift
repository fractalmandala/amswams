import Foundation

/// Wire and storage types for amswams. Field names and shapes mirror `bridge-schema/index.ts`
/// exactly — the TS contract is the source of truth, this file is its Swift twin.

public enum Role: String, Codable, Equatable, Sendable {
    case system
    case user
    case assistant
}

public enum CardFormat: String, Codable, Equatable, Sendable {
    case json
    case png
}

// MARK: - Characters

public struct Character: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var tagline: String
    public var description: String
    public var personality: String
    public var scenario: String
    public var firstMessage: String
    public var exampleDialogue: String
    public var tags: [String]
    public var favorite: Bool
    public var avatar: String?
    public var createdAt: Double
    public var updatedAt: Double

    public init(
        id: String,
        name: String,
        tagline: String = "",
        description: String = "",
        personality: String = "",
        scenario: String = "",
        firstMessage: String = "",
        exampleDialogue: String = "",
        tags: [String] = [],
        favorite: Bool = false,
        avatar: String? = nil,
        createdAt: Double,
        updatedAt: Double
    ) {
        self.id = id
        self.name = name
        self.tagline = tagline
        self.description = description
        self.personality = personality
        self.scenario = scenario
        self.firstMessage = firstMessage
        self.exampleDialogue = exampleDialogue
        self.tags = tags
        self.favorite = favorite
        self.avatar = avatar
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct CharacterInput: Codable, Equatable, Sendable {
    public var id: String?
    public var name: String
    public var tagline: String
    public var description: String
    public var personality: String
    public var scenario: String
    public var firstMessage: String
    public var exampleDialogue: String
    public var tags: [String]
    public var favorite: Bool
    public var avatar: String?
}

// MARK: - Personas

public struct Persona: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var description: String
    public var avatar: String?
    public var isDefault: Bool
    public var createdAt: Double
    public var updatedAt: Double

    public init(
        id: String,
        name: String,
        description: String = "",
        avatar: String? = nil,
        isDefault: Bool = false,
        createdAt: Double,
        updatedAt: Double
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.avatar = avatar
        self.isDefault = isDefault
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct PersonaInput: Codable, Equatable, Sendable {
    public var id: String?
    public var name: String
    public var description: String
    public var avatar: String?
    public var isDefault: Bool
}

// MARK: - Presets

public struct Preset: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var systemPrompt: String
    public var temperature: Double
    public var topP: Double
    public var maxTokens: Int?
    public var stop: [String]
    public var createdAt: Double
    public var updatedAt: Double

    public init(
        id: String,
        name: String,
        systemPrompt: String = "",
        temperature: Double = 0.8,
        topP: Double = 0.95,
        maxTokens: Int? = nil,
        stop: [String] = [],
        createdAt: Double,
        updatedAt: Double
    ) {
        self.id = id
        self.name = name
        self.systemPrompt = systemPrompt
        self.temperature = temperature
        self.topP = topP
        self.maxTokens = maxTokens
        self.stop = stop
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct PresetInput: Codable, Equatable, Sendable {
    public var id: String?
    public var name: String
    public var systemPrompt: String
    public var temperature: Double
    public var topP: Double
    public var maxTokens: Int?
    public var stop: [String]
}

// MARK: - Connections

/// Stored shape. The API key lives in the keychain and is never part of this record.
public struct ConnectionProfile: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var baseUrl: String
    public var model: String
    public var autoConnect: Bool
    public var extraBody: String
    public var createdAt: Double
    public var updatedAt: Double

    public init(
        id: String,
        name: String,
        baseUrl: String,
        model: String,
        autoConnect: Bool = false,
        extraBody: String = "",
        createdAt: Double,
        updatedAt: Double
    ) {
        self.id = id
        self.name = name
        self.baseUrl = baseUrl
        self.model = model
        self.autoConnect = autoConnect
        self.extraBody = extraBody
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct ConnectionProfileInput: Codable, Equatable, Sendable {
    public var id: String?
    public var name: String
    public var baseUrl: String
    public var model: String
    public var autoConnect: Bool
    public var extraBody: String
}

/// What the bridge actually returns: the stored profile plus keychain facts.
public struct ConnectionProfileView: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var baseUrl: String
    public var model: String
    public var autoConnect: Bool
    public var extraBody: String
    public var hasKey: Bool
    public var keyHint: String?
    public var createdAt: Double
    public var updatedAt: Double

    public init(profile: ConnectionProfile, hasKey: Bool, keyHint: String?) {
        self.id = profile.id
        self.name = profile.name
        self.baseUrl = profile.baseUrl
        self.model = profile.model
        self.autoConnect = profile.autoConnect
        self.extraBody = profile.extraBody
        self.hasKey = hasKey
        self.keyHint = keyHint
        self.createdAt = profile.createdAt
        self.updatedAt = profile.updatedAt
    }
}

public struct ConnectionStatus: Codable, Equatable, Sendable {
    public var profileId: String?
    public var state: String
    public var message: String
    public var models: [String]
    public var latencyMs: Double?
    public var checkedAt: Double?

    public init(
        profileId: String? = nil,
        state: String = "idle",
        message: String = "No connection",
        models: [String] = [],
        latencyMs: Double? = nil,
        checkedAt: Double? = nil
    ) {
        self.profileId = profileId
        self.state = state
        self.message = message
        self.models = models
        self.latencyMs = latencyMs
        self.checkedAt = checkedAt
    }
}

public struct TestMessageResult: Codable, Equatable, Sendable {
    public var ok: Bool
    public var reply: String
    public var latencyMs: Double
    public var error: String?

    public init(ok: Bool, reply: String, latencyMs: Double, error: String?) {
        self.ok = ok
        self.reply = reply
        self.latencyMs = latencyMs
        self.error = error
    }
}

// MARK: - Messages and chats

public struct Usage: Codable, Equatable, Sendable {
    public var promptTokens: Int?
    public var completionTokens: Int?
    public var totalTokens: Int?
    public var estimated: Bool

    public init(promptTokens: Int?, completionTokens: Int?, totalTokens: Int?, estimated: Bool) {
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.totalTokens = totalTokens
        self.estimated = estimated
    }
}

public struct Message: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var role: Role
    public var swipes: [String]
    public var activeSwipe: Int
    public var createdAt: Double
    public var model: String?
    public var usage: Usage?

    public init(
        id: String,
        role: Role,
        swipes: [String],
        activeSwipe: Int = 0,
        createdAt: Double,
        model: String? = nil,
        usage: Usage? = nil
    ) {
        self.id = id
        self.role = role
        self.swipes = swipes
        self.activeSwipe = activeSwipe
        self.createdAt = createdAt
        self.model = model
        self.usage = usage
    }

    /// The visible take. Not encoded — the UI reads `swipes[activeSwipe]` the same way.
    public var content: String {
        swipes.indices.contains(activeSwipe) ? swipes[activeSwipe] : ""
    }
}

public struct Chat: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var characterId: String
    public var title: String
    public var personaId: String?
    public var presetId: String?
    public var connectionId: String?
    public var messages: [Message]
    public var createdAt: Double
    public var updatedAt: Double

    public init(
        id: String,
        characterId: String,
        title: String,
        personaId: String? = nil,
        presetId: String? = nil,
        connectionId: String? = nil,
        messages: [Message] = [],
        createdAt: Double,
        updatedAt: Double
    ) {
        self.id = id
        self.characterId = characterId
        self.title = title
        self.personaId = personaId
        self.presetId = presetId
        self.connectionId = connectionId
        self.messages = messages
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct ChatSummary: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var characterId: String
    public var title: String
    public var personaId: String?
    public var presetId: String?
    public var connectionId: String?
    public var messageCount: Int
    public var lastMessagePreview: String
    public var createdAt: Double
    public var updatedAt: Double

    public init(_ chat: Chat) {
        self.id = chat.id
        self.characterId = chat.characterId
        self.title = chat.title
        self.personaId = chat.personaId
        self.presetId = chat.presetId
        self.connectionId = chat.connectionId
        self.messageCount = chat.messages.count
        let last = chat.messages.last?.content ?? ""
        self.lastMessagePreview = last.count > 160 ? String(last.prefix(160)) : last
        self.createdAt = chat.createdAt
        self.updatedAt = chat.updatedAt
    }
}

// MARK: - Settings

public struct Settings: Codable, Equatable, Sendable {
    public var activePersonaId: String?
    public var activeConnectionId: String?
    public var activePresetId: String?
    public var theme: String
    public var mode: String
    public var autoConnect: Bool
    public var sendOnEnter: Bool
    public var contextLimit: Int?

    public init(
        activePersonaId: String? = nil,
        activeConnectionId: String? = nil,
        activePresetId: String? = nil,
        theme: String = "ocean",
        mode: String = "dark",
        autoConnect: Bool = false,
        sendOnEnter: Bool = true,
        contextLimit: Int? = nil
    ) {
        self.activePersonaId = activePersonaId
        self.activeConnectionId = activeConnectionId
        self.activePresetId = activePresetId
        self.theme = theme
        self.mode = mode
        self.autoConnect = autoConnect
        self.sendOnEnter = sendOnEnter
        self.contextLimit = contextLimit
    }
}

// MARK: - Prompt assembly

public struct PromptMessage: Codable, Equatable, Sendable {
    public var role: Role
    public var content: String

    public init(role: Role, content: String) {
        self.role = role
        self.content = content
    }
}

public struct PromptPreview: Codable, Equatable, Sendable {
    public var messages: [PromptMessage]
    public var estimatedTokens: Int
    public var contextLimit: Int?

    public init(messages: [PromptMessage], estimatedTokens: Int, contextLimit: Int?) {
        self.messages = messages
        self.estimatedTokens = estimatedTokens
        self.contextLimit = contextLimit
    }
}

public struct RunTicket: Codable, Equatable, Sendable {
    public var chatId: String
    public var runId: String
    public var messageId: String

    public init(chatId: String, runId: String, messageId: String) {
        self.chatId = chatId
        self.runId = runId
        self.messageId = messageId
    }
}
