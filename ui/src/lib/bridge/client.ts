import {
	SCHEMA_VERSION,
	type Action,
	type ActionPayloads,
	type ActionReplies,
	type BridgeEvent,
	type EventPayloads
} from '$schema';

interface BatchEntry {
	seq: number;
	event: string;
	data: unknown;
}

interface NativeBridge {
	postMessage(message: unknown): Promise<unknown>;
}

declare global {
	interface Window {
		webkit?: { messageHandlers?: { bridge?: NativeBridge } };
		__amswams?: { receiveBatch: (messages: BatchEntry[]) => void };
		__amswamsBootstrapEvents?: BatchEntry[];
	}
}

type Envelope = { v: number; action: string; payload: unknown };
type Reply = { ok: true; reply: unknown } | { ok: false; error: string };
type EventHandler<E extends BridgeEvent> = (data: EventPayloads[E]) => void;

const handlers = new Map<string, Set<(data: unknown) => void>>();
let source: EventSource | null = null;
let connected = false;

function nativeBridge(): NativeBridge | null {
	return window.webkit?.messageHandlers?.bridge ?? null;
}

export function isNativeHost(): boolean {
	return nativeBridge() !== null;
}

function dispatch(entry: BatchEntry): void {
	const set = handlers.get(entry.event);
	if (!set) return;
	for (const fn of set) fn(entry.data);
}

function receiveBatch(messages: BatchEntry[]): void {
	for (const entry of messages) dispatch(entry);
}

/**
 * Sends one action to the native host and resolves with its typed reply.
 * Native runs through the WKWebView script-message handler; in the browser dev loop the same
 * envelope goes to the Swift DevHost over HTTP.
 */
export async function request<A extends Action>(
	action: A,
	...args: ActionPayloads[A] extends Record<string, never>
		? [payload?: ActionPayloads[A]]
		: {} extends ActionPayloads[A]
			? [payload?: ActionPayloads[A]]
			: [payload: ActionPayloads[A]]
): Promise<ActionReplies[A]> {
	const envelope: Envelope = { v: SCHEMA_VERSION, action, payload: args[0] ?? {} };
	const native = nativeBridge();

	let reply: Reply;
	if (native) {
		reply = (await native.postMessage(envelope)) as Reply;
	} else {
		const res = await fetch('/__host/bridge', {
			method: 'POST',
			headers: { 'content-type': 'application/json' },
			body: JSON.stringify(envelope)
		});
		if (!res.ok) throw new Error(`${action} failed: HTTP ${res.status}`);
		reply = (await res.json()) as Reply;
	}

	if (!reply || typeof reply !== 'object' || !('ok' in reply)) {
		throw new Error(`${action} failed: malformed reply`);
	}
	if (!reply.ok) throw new Error(reply.error || `${action} failed`);
	return reply.reply as ActionReplies[A];
}

export function on<E extends BridgeEvent>(event: E, handler: EventHandler<E>): () => void {
	let set = handlers.get(event);
	if (!set) {
		set = new Set();
		handlers.set(event, set);
	}
	const fn = handler as (data: unknown) => void;
	set.add(fn);
	return () => set.delete(fn);
}

/** Opens the event channel. Safe to call twice. Returns a teardown function. */
export function connect(): () => void {
	if (connected) return disconnect;
	connected = true;

	if (isNativeHost()) {
		window.__amswams = { receiveBatch };
		const queued = window.__amswamsBootstrapEvents;
		if (queued?.length) {
			receiveBatch(queued);
			window.__amswamsBootstrapEvents = [];
		}
		return disconnect;
	}

	source = new EventSource('/__host/events');
	source.onmessage = (e: MessageEvent<string>) => {
		try {
			receiveBatch(JSON.parse(e.data) as BatchEntry[]);
		} catch {
			// A frame the UI cannot parse is dropped; the next one re-syncs state.
		}
	};
	return disconnect;
}

export function disconnect(): void {
	connected = false;
	source?.close();
	source = null;
	if (isNativeHost()) delete window.__amswams;
}

/** Resolves a data-dir-relative asset path to a URL the current host can serve. */
export function assetUrl(relative: string | null | undefined): string | null {
	if (!relative) return null;
	if (isNativeHost()) return `amswamsdata://local/${relative}`;
	return `/__host/file?path=${encodeURIComponent(relative)}`;
}
