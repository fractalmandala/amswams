// The amswams bridge contract. Versioned like an API: both sides typecheck against this file.
// Native owns authority (files, keychain, networking, window); the web UI owns presentation and intent.

export const SCHEMA_VERSION = 3 as const;

export type Role = 'system' | 'user' | 'assistant';

export type ThemeName =
	| 'fractalsvelte'
	| 'aurora'
	| 'ocean'
	| 'ember'
	| 'rose'
	| 'lime'
	| 'amber'
	| 'mono';

export type CardFormat = 'json' | 'png';

// ---------------------------------------------------------------- storage models
//
// Nullable fields are declared optional as well as nullable: the Swift twin encodes them with
// `encodeIfPresent`, so an absent key and an explicit `null` both mean "no value" on the wire.

export interface Character {
	id: string;
	name: string;
	tagline: string;
	description: string;
	personality: string;
	scenario: string;
	firstMessage: string;
	exampleDialogue: string;
	tags: string[];
	favorite: boolean;
	/** Relative path under the data dir, e.g. `characters/avatars/<id>.png`. */
	avatar?: string | null;
	createdAt: number;
	updatedAt: number;
}

export interface Persona {
	id: string;
	name: string;
	description: string;
	avatar?: string | null;
	isDefault: boolean;
	createdAt: number;
	updatedAt: number;
}

export interface Preset {
	id: string;
	name: string;
	systemPrompt: string;
	temperature: number;
	topP: number;
	maxTokens?: number | null;
	stop: string[];
	createdAt: number;
	updatedAt: number;
}

export interface ConnectionProfile {
	id: string;
	name: string;
	/** Base URL of an OpenAI-compatible server, e.g. `http://127.0.0.1:8888/v1`. */
	baseUrl: string;
	/** Model id sent with every request. */
	model: string;
	autoConnect: boolean;
	/** Raw JSON object merged into every request body. Empty string means none. */
	extraBody: string;
	/** The key itself never crosses the bridge. */
	hasKey: boolean;
	keyHint?: string | null;
	createdAt: number;
	updatedAt: number;
}

export interface Usage {
	promptTokens?: number | null;
	completionTokens?: number | null;
	totalTokens?: number | null;
	/** True when the numbers are a local estimate rather than reported by the server. */
	estimated: boolean;
}

export interface Message {
	id: string;
	role: Role;
	/** Alternate takes of this message. The visible one is `swipes[activeSwipe]`. */
	swipes: string[];
	activeSwipe: number;
	createdAt: number;
	model?: string | null;
	usage?: Usage | null;
}

export interface Chat {
	id: string;
	characterId: string;
	title: string;
	personaId?: string | null;
	presetId?: string | null;
	connectionId?: string | null;
	messages: Message[];
	createdAt: number;
	updatedAt: number;
}

export interface ChatSummary {
	id: string;
	characterId: string;
	title: string;
	personaId?: string | null;
	presetId?: string | null;
	connectionId?: string | null;
	messageCount: number;
	lastMessagePreview: string;
	createdAt: number;
	updatedAt: number;
}

export interface Settings {
	activePersonaId?: string | null;
	activeConnectionId?: string | null;
	activePresetId?: string | null;
	theme: ThemeName;
	mode: 'light' | 'dark';
	autoConnect: boolean;
	sendOnEnter: boolean;
	/** Manual context window for the meter, when the server does not report one. */
	contextLimit?: number | null;
}

// ---------------------------------------------------------------- wire-only shapes

export interface CharacterInput {
	id?: string;
	name: string;
	tagline: string;
	description: string;
	personality: string;
	scenario: string;
	firstMessage: string;
	exampleDialogue: string;
	tags: string[];
	favorite: boolean;
	avatar?: string | null;
}

export interface PersonaInput {
	id?: string;
	name: string;
	description: string;
	avatar?: string | null;
	isDefault: boolean;
}

export interface PresetInput {
	id?: string;
	name: string;
	systemPrompt: string;
	temperature: number;
	topP: number;
	maxTokens?: number | null;
	stop: string[];
}

export interface ConnectionProfileInput {
	id?: string;
	name: string;
	baseUrl: string;
	model: string;
	autoConnect: boolean;
	extraBody: string;
}

export type ConnectionState = 'idle' | 'connecting' | 'connected' | 'error';

export interface ConnectionStatus {
	profileId?: string | null;
	state: ConnectionState;
	message: string;
	models: string[];
	latencyMs?: number | null;
	checkedAt?: number | null;
}

export interface PromptMessage {
	role: Role;
	content: string;
}

export interface PromptPreview {
	messages: PromptMessage[];
	estimatedTokens: number;
	contextLimit?: number | null;
}

export interface TestMessageResult {
	ok: boolean;
	reply: string;
	latencyMs: number;
	error?: string | null;
}

export interface RunTicket {
	chatId: string;
	runId: string;
	messageId: string;
}

export interface AppHelloReply {
	appName: string;
	version: string;
	hostKind: 'native' | 'devhost';
	dataDir: string;
	schemaVersion: number;
}

export type MenuAction =
	| 'newChat'
	| 'importCard'
	| 'reload'
	| 'toggleLeftSidebar'
	| 'toggleRightSidebar'
	| 'nextTheme'
	| 'toggleMode'
	| 'openSettings'
	| 'openPalette';

// ---------------------------------------------------------------- actions

export interface ActionPayloads {
	'app.hello': Record<string, never>;

	'settings.get': Record<string, never>;
	'settings.set': { settings: Partial<Settings> };

	'characters.list': Record<string, never>;
	'characters.get': { id: string };
	'characters.save': { character: CharacterInput };
	'characters.delete': { id: string };
	'characters.setAvatar': { id: string; path?: string };
	'characters.import': { path?: string };
	'characters.export': { id: string; format: CardFormat; path?: string };

	'personas.list': Record<string, never>;
	'personas.save': { persona: PersonaInput };
	'personas.delete': { id: string };
	'personas.setDefault': { id: string | null };
	'personas.setAvatar': { id: string; path?: string };

	'presets.list': Record<string, never>;
	'presets.save': { preset: PresetInput };
	'presets.delete': { id: string };

	'connections.list': Record<string, never>;
	'connections.save': { profile: ConnectionProfileInput };
	'connections.delete': { id: string };
	'connections.setKey': { id: string; key: string };
	'connections.clearKey': { id: string };
	'connections.connect': { id: string };
	'connections.disconnect': Record<string, never>;
	'connections.models': { id: string };
	'connections.testMessage': { id: string; prompt?: string };
	'connections.status': Record<string, never>;

	'chats.list': { characterId?: string };
	'chats.open': { id: string };
	'chats.create': { characterId: string; title?: string };
	'chats.delete': { id: string };
	'chats.rename': { id: string; title: string };
	'chats.branch': { id: string; messageIndex: number };
	'chats.setBindings': {
		id: string;
		personaId?: string | null;
		presetId?: string | null;
		connectionId?: string | null;
	};

	'messages.append': { chatId: string; role: Role; content: string };
	'messages.edit': { chatId: string; messageId: string; content: string };
	'messages.delete': { chatId: string; messageId: string };
	'messages.swipe': { chatId: string; messageId: string; direction: 'prev' | 'next' };

	'run.send': { chatId: string; content: string };
	'run.regenerate': { chatId: string; messageId?: string };
	'run.stop': { chatId: string };
	'run.previewPrompt': { chatId: string };
}

export interface ActionReplies {
	'app.hello': AppHelloReply;

	'settings.get': { settings: Settings };
	'settings.set': { settings: Settings };

	'characters.list': { characters: Character[] };
	'characters.get': { character: Character };
	'characters.save': { character: Character };
	'characters.delete': { ok: boolean };
	'characters.setAvatar': { character: Character };
	'characters.import': { characters: Character[] };
	'characters.export': { path: string };

	'personas.list': { personas: Persona[] };
	'personas.save': { persona: Persona };
	'personas.delete': { ok: boolean };
	'personas.setDefault': { personas: Persona[] };
	'personas.setAvatar': { persona: Persona };

	'presets.list': { presets: Preset[] };
	'presets.save': { preset: Preset };
	'presets.delete': { ok: boolean };

	'connections.list': { profiles: ConnectionProfile[] };
	'connections.save': { profile: ConnectionProfile };
	'connections.delete': { ok: boolean };
	'connections.setKey': { profile: ConnectionProfile };
	'connections.clearKey': { profile: ConnectionProfile };
	'connections.connect': { status: ConnectionStatus };
	'connections.disconnect': { status: ConnectionStatus };
	'connections.models': { models: string[] };
	'connections.testMessage': { result: TestMessageResult };
	'connections.status': { status: ConnectionStatus };

	'chats.list': { chats: ChatSummary[] };
	'chats.open': { chat: Chat };
	'chats.create': { chat: Chat };
	'chats.delete': { ok: boolean };
	'chats.rename': { chat: Chat };
	'chats.branch': { chat: Chat };
	'chats.setBindings': { chat: Chat };

	'messages.append': { chat: Chat };
	'messages.edit': { chat: Chat };
	'messages.delete': { chat: Chat };
	'messages.swipe': { chat: Chat };

	'run.send': { chat: Chat; ticket: RunTicket };
	'run.regenerate': { chat: Chat; ticket: RunTicket };
	'run.stop': { ok: boolean };
	'run.previewPrompt': { preview: PromptPreview };
}

export type Action = keyof ActionPayloads;

// ---------------------------------------------------------------- events (native -> web)

export interface EventPayloads {
	'run.delta': { chatId: string; runId: string; messageId: string; delta: string };
	'run.finished': {
		chatId: string;
		runId: string;
		messageId: string;
		message: Message;
		usage?: Usage | null;
	};
	'run.failed': { chatId: string; runId: string; messageId: string; error: string };
	'run.stopped': { chatId: string; runId: string; messageId: string; message: Message };
	'connection.status': { status: ConnectionStatus };
	'chat.updated': { chat: Chat };
	'app.menuAction': { action: MenuAction };
	'app.notice': { level: 'info' | 'warning' | 'error'; message: string };
}

export type BridgeEvent = keyof EventPayloads;

/** Events the native batcher may merge within its 16 ms window. Everything else keeps strict order. */
export const COALESCED_EVENTS: BridgeEvent[] = ['run.delta'];
