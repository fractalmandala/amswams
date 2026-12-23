import { connect, disconnect, on, request } from '$lib/bridge/client';
import type {
	AppHelloReply,
	CardFormat,
	Character,
	CharacterInput,
	Chat,
	ChatSummary,
	ConnectionProfile,
	ConnectionProfileInput,
	ConnectionStatus,
	MenuAction,
	Message,
	Persona,
	PersonaInput,
	Preset,
	PresetInput,
	PromptPreview,
	Role,
	Settings,
	TestMessageResult,
	ThemeName,
	Usage
} from '$schema';

export type View = 'chat' | 'characters' | 'personas' | 'presets' | 'connections' | 'settings';
export type NoticeLevel = 'info' | 'warning' | 'error';

export interface Notice {
	id: number;
	level: NoticeLevel;
	message: string;
}

export const THEME_NAMES: ThemeName[] = [
	'fractalsvelte',
	'aurora',
	'ocean',
	'ember',
	'rose',
	'lime',
	'amber',
	'mono'
];

const THEME_TITLES: Record<ThemeName, string> = {
	fractalsvelte: 'Fractal Gold',
	aurora: 'Aurora',
	ocean: 'Ocean',
	ember: 'Ember',
	rose: 'Rose',
	lime: 'Lime',
	amber: 'Amber',
	mono: 'Mono'
};

export function themeTitle(name: ThemeName): string {
	return THEME_TITLES[name] ?? name;
}

// The rails are persistent sidebars above these widths and drawers below them.
const ROSTER_BREAKPOINT = '(width >= 1025px)';
const INSPECTOR_BREAKPOINT = '(width >= 1281px)';

function matches(query: string): boolean {
	return typeof window !== 'undefined' && window.matchMedia(query).matches;
}

const DEFAULT_SETTINGS: Settings = {
	activePersonaId: null,
	activeConnectionId: null,
	activePresetId: null,
	theme: 'ocean',
	mode: 'dark',
	autoConnect: false,
	sendOnEnter: true,
	contextLimit: null
};

let noticeSeq = 0;

class AppState {
	ready = $state(false);
	bootError = $state<string | null>(null);
	appName = $state('Amswams');
	version = $state('');
	hostKind = $state<AppHelloReply['hostKind'] | 'none'>('none');
	dataDir = $state('');

	settings = $state<Settings>(DEFAULT_SETTINGS);
	characters = $state<Character[]>([]);
	personas = $state<Persona[]>([]);
	presets = $state<Preset[]>([]);
	connections = $state<ConnectionProfile[]>([]);
	chats = $state<ChatSummary[]>([]);
	chat = $state<Chat | null>(null);
	connectionStatus = $state<ConnectionStatus | null>(null);
	promptPreview = $state<PromptPreview | null>(null);

	view = $state<View>('chat');
	leftOpen = $state(false);
	rightOpen = $state(false);
	notices = $state<Notice[]>([]);

	/** chatId -> the run writing into that chat right now. */
	running = $state<Record<string, { runId: string; messageId: string }>>({});

	/** Ids of messages that arrived while this chat was open; they play the entry motion once. */
	fresh = $state<string[]>([]);

	/** Whether the command palette is showing. It opens from the menu's one keyboard shortcut. */
	paletteOpen = $state(false);

	private teardown: (() => void) | null = null;
	private railQueries: MediaQueryList[] = [];
	private started = false;

	get activeCharacter(): Character | null {
		const id = this.chat?.characterId;
		if (!id) return null;
		return this.characters.find((c) => c.id === id) ?? null;
	}

	get activePersona(): Persona | null {
		const id = this.chat?.personaId ?? this.settings.activePersonaId;
		return id ? (this.personas.find((p) => p.id === id) ?? null) : null;
	}

	get activePreset(): Preset | null {
		const id = this.chat?.presetId ?? this.settings.activePresetId;
		return id ? (this.presets.find((p) => p.id === id) ?? null) : null;
	}

	get activeConnection(): ConnectionProfile | null {
		const id = this.chat?.connectionId ?? this.settings.activeConnectionId;
		return id ? (this.connections.find((c) => c.id === id) ?? null) : null;
	}

	get defaultPersona(): Persona | null {
		return this.personas.find((p) => p.isDefault) ?? null;
	}

	isRunning(chatId: string | null | undefined): boolean {
		return !!chatId && chatId in this.running;
	}

	isStreaming(messageId: string): boolean {
		for (const run of Object.values(this.running)) {
			if (run.messageId === messageId) return true;
		}
		return false;
	}

	/** Records the ids a chat gained since the UI last saw it, so their rows can animate in. */
	private markFresh(next: Chat | null): void {
		if (!next) return;
		const known = new Set(this.chat?.messages.map((message) => message.id) ?? []);
		const added = next.messages.filter((message) => !known.has(message.id)).map((m) => m.id);
		if (added.length) this.fresh = [...this.fresh, ...added];
	}

	// ------------------------------------------------------------ lifecycle

	async init(): Promise<void> {
		if (this.started) return;
		this.started = true;
		this.teardown = connect();
		this.subscribe();
		this.watchRails();

		try {
			const hello = await request('app.hello');
			this.appName = hello.appName;
			this.version = hello.version;
			this.hostKind = hello.hostKind;
			this.dataDir = hello.dataDir;

			await this.refreshAll();
			this.applyTheme();
			this.ready = true;

			if (this.settings.autoConnect && this.settings.activeConnectionId) {
				void this.connect(this.settings.activeConnectionId);
			}
		} catch (err) {
			this.bootError = err instanceof Error ? err.message : String(err);
			this.notify('error', `Startup failed: ${this.bootError}`);
		}
	}

	destroy(): void {
		this.teardown?.();
		this.teardown = null;
		for (const query of this.railQueries) query.onchange = null;
		this.railQueries = [];
		this.started = false;
	}

	// The web view has no size while the bundle is evaluating, so the breakpoints are read once
	// the app is running, and again whenever the window crosses one.
	private watchRails(): void {
		const roster = window.matchMedia(ROSTER_BREAKPOINT);
		const inspector = window.matchMedia(INSPECTOR_BREAKPOINT);
		this.leftOpen = roster.matches;
		this.rightOpen = inspector.matches;
		roster.onchange = (event) => {
			this.leftOpen = event.matches;
		};
		inspector.onchange = (event) => {
			this.rightOpen = event.matches;
		};
		this.railQueries = [roster, inspector];
	}

	private subscribe(): void {
		on('run.delta', (data) => {
			const chat = this.chat;
			if (!chat || chat.id !== data.chatId) return;
			const message = chat.messages.find((m) => m.id === data.messageId);
			if (!message) return;
			const index = message.activeSwipe;
			if (index < 0 || index >= message.swipes.length) return;
			message.swipes[index] += data.delta;
		});

		on('run.finished', (data) => {
			this.replaceMessage(data.chatId, data.message, data.usage ?? null);
			delete this.running[data.chatId];
			void this.refreshChats();
			void this.refreshPromptPreview();
		});

		on('run.stopped', (data) => {
			this.replaceMessage(data.chatId, data.message, null);
			delete this.running[data.chatId];
			void this.refreshChats();
			void this.refreshPromptPreview();
		});

		on('run.failed', (data) => {
			delete this.running[data.chatId];
			this.notify('error', data.error);
			void this.openChat(data.chatId);
		});

		on('connection.status', (data) => {
			this.connectionStatus = data.status;
		});

		on('chat.updated', (data) => {
			if (this.chat?.id === data.chat.id) this.chat = data.chat;
			void this.refreshChats();
		});

		on('app.notice', (data) => {
			this.notify(data.level, data.message);
		});

		on('app.menuAction', (data) => {
			void this.handleMenu(data.action);
		});
	}

	private replaceMessage(chatId: string, message: Message, usage: Usage | null): void {
		const chat = this.chat;
		if (!chat || chat.id !== chatId) return;
		const index = chat.messages.findIndex((m) => m.id === message.id);
		if (index === -1) {
			chat.messages.push(message);
			this.fresh = [...this.fresh, message.id];
			return;
		}
		if (usage) message.usage = usage;
		chat.messages[index] = message;
	}

	// ------------------------------------------------------------ notices

	notify(level: NoticeLevel, message: string): void {
		const id = ++noticeSeq;
		this.notices.push({ id, level, message });
		setTimeout(() => this.dismissNotice(id), 6000);
	}

	dismissNotice(id: number): void {
		const index = this.notices.findIndex((n) => n.id === id);
		if (index !== -1) this.notices.splice(index, 1);
	}

	// ------------------------------------------------------------ loading

	async refreshAll(): Promise<void> {
		await Promise.all([
			this.refreshSettings(),
			this.refreshCharacters(),
			this.refreshPersonas(),
			this.refreshPresets(),
			this.refreshConnections(),
			this.refreshChats()
		]);
		const status = await request('connections.status');
		this.connectionStatus = status.status;
	}

	async refreshSettings(): Promise<void> {
		this.settings = (await request('settings.get')).settings;
	}

	async refreshCharacters(): Promise<void> {
		this.characters = (await request('characters.list')).characters;
	}

	async refreshPersonas(): Promise<void> {
		this.personas = (await request('personas.list')).personas;
	}

	async refreshPresets(): Promise<void> {
		this.presets = (await request('presets.list')).presets;
	}

	async refreshConnections(): Promise<void> {
		this.connections = (await request('connections.list')).profiles;
	}

	async refreshChats(): Promise<void> {
		this.chats = (await request('chats.list')).chats;
	}

	// ------------------------------------------------------------ settings and theme

	async patchSettings(patch: Partial<Settings>): Promise<void> {
		this.settings = (await request('settings.set', { settings: patch })).settings;
		this.applyTheme();
	}

	applyTheme(): void {
		const root = document.documentElement;
		root.dataset.mode = this.settings.mode;
		root.dataset.theme = this.settings.theme;
	}

	async nextTheme(): Promise<void> {
		const index = THEME_NAMES.indexOf(this.settings.theme);
		const next = THEME_NAMES[(index + 1) % THEME_NAMES.length];
		await this.patchSettings({ theme: next });
		this.notify('info', `Theme: ${themeTitle(next)}`);
	}

	async toggleMode(): Promise<void> {
		await this.patchSettings({ mode: this.settings.mode === 'dark' ? 'light' : 'dark' });
	}

	setView(view: View): void {
		if (view === this.view) return;
		const apply = (): void => {
			this.view = view;
			if (!matches(ROSTER_BREAKPOINT)) this.leftOpen = false;
		};

		// The whole window cross-fades through Fractalstyler's view-transition recipe; the design
		// system scales every duration to zero under prefers-reduced-motion.
		const doc = document as Document & {
			startViewTransition?: (update: () => void) => { finished: Promise<void> };
		};
		if (!doc.startViewTransition) {
			apply();
			return;
		}
		const root = document.documentElement;
		root.classList.add('vt-fade');
		const transition = doc.startViewTransition(apply);
		void transition.finished.finally(() => root.classList.remove('vt-fade'));
	}

	// ------------------------------------------------------------ chats

	async openChat(id: string): Promise<void> {
		this.chat = (await request('chats.open', { id })).chat;
		this.fresh = [];
		this.setView('chat');
		void this.refreshPromptPreview();
	}

	async newChat(characterId?: string): Promise<void> {
		const target = characterId ?? this.activeCharacter?.id ?? this.characters[0]?.id;
		if (!target) {
			this.notify('warning', 'Create a character first.');
			this.setView('characters');
			return;
		}
		const { chat } = await request('chats.create', { characterId: target });
		this.chat = chat;
		this.fresh = [];
		this.setView('chat');
		await this.refreshChats();
		void this.refreshPromptPreview();
	}

	async deleteChat(id: string): Promise<void> {
		await request('chats.delete', { id });
		if (this.chat?.id === id) this.chat = null;
		await this.refreshChats();
	}

	async renameChat(id: string, title: string): Promise<void> {
		const { chat } = await request('chats.rename', { id, title });
		if (this.chat?.id === id) this.chat = chat;
		await this.refreshChats();
	}

	async branchChat(messageIndex: number): Promise<void> {
		const chat = this.chat;
		if (!chat) return;
		const { chat: branched } = await request('chats.branch', { id: chat.id, messageIndex });
		this.chat = branched;
		this.fresh = [];
		await this.refreshChats();
	}

	async setBindings(patch: {
		personaId?: string | null;
		presetId?: string | null;
		connectionId?: string | null;
	}): Promise<void> {
		const chat = this.chat;
		if (!chat) return;
		this.chat = (await request('chats.setBindings', { id: chat.id, ...patch })).chat;
		void this.refreshPromptPreview();
	}

	// ------------------------------------------------------------ messages

	async appendMessage(role: Role, content: string): Promise<void> {
		const chat = this.chat;
		if (!chat) return;
		const next = (await request('messages.append', { chatId: chat.id, role, content })).chat;
		this.markFresh(next);
		this.chat = next;
	}

	async editMessage(messageId: string, content: string): Promise<void> {
		const chat = this.chat;
		if (!chat) return;
		this.chat = (await request('messages.edit', { chatId: chat.id, messageId, content })).chat;
	}

	async deleteMessage(messageId: string): Promise<void> {
		const chat = this.chat;
		if (!chat) return;
		this.chat = (await request('messages.delete', { chatId: chat.id, messageId })).chat;
	}

	async swipe(messageId: string, direction: 'prev' | 'next'): Promise<void> {
		const chat = this.chat;
		if (!chat) return;
		this.chat = (await request('messages.swipe', { chatId: chat.id, messageId, direction })).chat;
	}

	// ------------------------------------------------------------ runs

	async send(content: string): Promise<void> {
		const chat = this.chat;
		const text = content.trim();
		if (!chat || !text || this.isRunning(chat.id)) return;
		const result = await request('run.send', { chatId: chat.id, content: text });
		this.markFresh(result.chat);
		this.chat = result.chat;
		this.running[chat.id] = { runId: result.ticket.runId, messageId: result.ticket.messageId };
		await this.refreshChats();
	}

	async regenerate(messageId?: string): Promise<void> {
		const chat = this.chat;
		if (!chat || this.isRunning(chat.id)) return;
		const result = await request('run.regenerate', { chatId: chat.id, messageId });
		this.markFresh(result.chat);
		this.chat = result.chat;
		this.running[chat.id] = { runId: result.ticket.runId, messageId: result.ticket.messageId };
	}

	async stop(): Promise<void> {
		const chat = this.chat;
		if (!chat) return;
		await request('run.stop', { chatId: chat.id });
	}

	async refreshPromptPreview(): Promise<void> {
		const chat = this.chat;
		if (!chat) {
			this.promptPreview = null;
			return;
		}
		try {
			this.promptPreview = (await request('run.previewPrompt', { chatId: chat.id })).preview;
		} catch {
			this.promptPreview = null;
		}
	}

	// ------------------------------------------------------------ characters

	async saveCharacter(input: CharacterInput): Promise<Character> {
		const { character } = await request('characters.save', { character: input });
		await this.refreshCharacters();
		return character;
	}

	async deleteCharacter(id: string): Promise<void> {
		await request('characters.delete', { id });
		if (this.chat?.characterId === id) this.chat = null;
		await Promise.all([this.refreshCharacters(), this.refreshChats()]);
	}

	async setCharacterAvatar(id: string): Promise<void> {
		await request('characters.setAvatar', { id });
		await this.refreshCharacters();
	}

	async importCharacters(): Promise<Character[]> {
		const { characters } = await request('characters.import');
		await this.refreshCharacters();
		if (characters.length) this.notify('info', `Imported ${characters.length} character(s).`);
		return characters;
	}

	async exportCharacter(id: string, format: CardFormat): Promise<string> {
		const { path } = await request('characters.export', { id, format });
		this.notify('info', `Exported to ${path}`);
		return path;
	}

	// ------------------------------------------------------------ personas

	async savePersona(input: PersonaInput): Promise<Persona> {
		const { persona } = await request('personas.save', { persona: input });
		await this.refreshPersonas();
		return persona;
	}

	async deletePersona(id: string): Promise<void> {
		await request('personas.delete', { id });
		await this.refreshPersonas();
	}

	async setDefaultPersona(id: string | null): Promise<void> {
		this.personas = (await request('personas.setDefault', { id })).personas;
	}

	async setPersonaAvatar(id: string): Promise<void> {
		await request('personas.setAvatar', { id });
		await this.refreshPersonas();
	}

	// ------------------------------------------------------------ presets

	async savePreset(input: PresetInput): Promise<Preset> {
		const { preset } = await request('presets.save', { preset: input });
		await this.refreshPresets();
		return preset;
	}

	async deletePreset(id: string): Promise<void> {
		await request('presets.delete', { id });
		await this.refreshPresets();
	}

	// ------------------------------------------------------------ connections

	async saveConnection(input: ConnectionProfileInput): Promise<ConnectionProfile> {
		const { profile } = await request('connections.save', { profile: input });
		await this.refreshConnections();
		return profile;
	}

	async deleteConnection(id: string): Promise<void> {
		await request('connections.delete', { id });
		await this.refreshConnections();
	}

	async setConnectionKey(id: string, key: string): Promise<void> {
		await request('connections.setKey', { id, key });
		await this.refreshConnections();
	}

	async clearConnectionKey(id: string): Promise<void> {
		await request('connections.clearKey', { id });
		await this.refreshConnections();
	}

	async connect(id: string): Promise<ConnectionStatus> {
		const { status } = await request('connections.connect', { id });
		this.connectionStatus = status;
		return status;
	}

	async disconnect(): Promise<void> {
		this.connectionStatus = (await request('connections.disconnect')).status;
	}

	async listModels(id: string): Promise<string[]> {
		return (await request('connections.models', { id })).models;
	}

	async testMessage(id: string, prompt?: string): Promise<TestMessageResult> {
		return (await request('connections.testMessage', { id, prompt })).result;
	}

	// ------------------------------------------------------------ menu

	private async handleMenu(action: MenuAction): Promise<void> {
		switch (action) {
			case 'newChat':
				await this.newChat();
				break;
			case 'importCard':
				await this.importCharacters();
				break;
			case 'reload':
				window.location.reload();
				break;
			case 'toggleLeftSidebar':
				this.leftOpen = !this.leftOpen;
				break;
			case 'toggleRightSidebar':
				this.rightOpen = !this.rightOpen;
				break;
			case 'nextTheme':
				await this.nextTheme();
				break;
			case 'toggleMode':
				await this.toggleMode();
				break;
			case 'openSettings':
				this.setView('settings');
				break;
			case 'openPalette':
				this.paletteOpen = true;
				break;
		}
	}
}

export const app = new AppState();
