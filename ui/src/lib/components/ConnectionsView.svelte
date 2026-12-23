<script lang="ts">
	import { Icon } from '@fractaldesign/icons';
	import {
		luCheck,
		luKeyRound,
		luList,
		luPencil,
		luPlug,
		luPlugZap,
		luPlus,
		luRefreshCw,
		luTrash2
	} from '@fractaldesign/icons/lucide';
	import { app } from '$lib/state/app.svelte';
	import { plainPreview } from '$lib/utils/markdown';
	import Field from '$lib/components/form/Field.svelte';
	import TextArea from '$lib/components/form/TextArea.svelte';
	import type { ConnectionProfile, ConnectionProfileInput } from '$schema';

	let editing = $state<ConnectionProfileInput | null>(null);
	let keyDraft = $state('');
	let models = $state<string[]>([]);
	let error = $state<string | null>(null);
	let saving = $state(false);
	let busy = $state<string | null>(null);
	let confirmId = $state<string | null>(null);

	const status = $derived(app.connectionStatus);
	const editingId = $derived(editing?.id ?? null);
	const saved = $derived(
		editingId ? (app.connections.find((c) => c.id === editingId) ?? null) : null
	);

	function message(err: unknown): string {
		return err instanceof Error ? err.message : String(err);
	}

	function begin(profile?: ConnectionProfile): void {
		editing = profile
			? {
					id: profile.id,
					name: profile.name,
					baseUrl: profile.baseUrl,
					model: profile.model,
					autoConnect: profile.autoConnect,
					extraBody: profile.extraBody
				}
			: {
					name: '',
					baseUrl: 'http://127.0.0.1:8888/v1',
					model: '',
					autoConnect: false,
					extraBody: ''
				};
		keyDraft = '';
		models = [];
		error = null;
		confirmId = null;
	}

	/** Saves the draft and keeps the editor open, so key and model actions have an id to work with. */
	async function persist(): Promise<ConnectionProfile | null> {
		if (!editing) return null;
		const name = editing.name.trim();
		const baseUrl = editing.baseUrl.trim();
		const model = editing.model.trim();
		if (!name) {
			error = 'A profile needs a name.';
			return null;
		}
		if (!baseUrl) {
			error = 'A profile needs a base URL.';
			return null;
		}
		if (!model) {
			error = 'A profile needs a model id.';
			return null;
		}
		saving = true;
		error = null;
		try {
			const profile = await app.saveConnection({ ...editing, name, baseUrl, model });
			editing = { ...editing, name, baseUrl, model, id: profile.id };
			return profile;
		} catch (err) {
			error = message(err);
			return null;
		} finally {
			saving = false;
		}
	}

	async function save(): Promise<void> {
		const profile = await persist();
		if (profile) editing = null;
	}

	async function fetchModels(): Promise<void> {
		const profile = await persist();
		if (!profile) return;
		busy = 'models';
		error = null;
		try {
			models = await app.listModels(profile.id);
			if (models.length === 0) error = 'The server listed no models.';
		} catch (err) {
			models = [];
			error = message(err);
		} finally {
			busy = null;
		}
	}

	async function setKey(): Promise<void> {
		if (!editing?.id) return;
		const key = keyDraft.trim();
		if (!key) {
			error = 'Paste an API key first.';
			return;
		}
		busy = 'key';
		error = null;
		try {
			await app.setConnectionKey(editing.id, key);
			keyDraft = '';
		} catch (err) {
			error = message(err);
		} finally {
			busy = null;
		}
	}

	async function clearKey(): Promise<void> {
		if (!editing?.id) return;
		busy = 'key';
		error = null;
		try {
			await app.clearConnectionKey(editing.id);
			keyDraft = '';
		} catch (err) {
			error = message(err);
		} finally {
			busy = null;
		}
	}

	async function remove(id: string): Promise<void> {
		confirmId = null;
		await app.deleteConnection(id);
	}

	async function connect(profile: ConnectionProfile): Promise<void> {
		busy = profile.id;
		try {
			const next = await app.connect(profile.id);
			if (next.state === 'error') app.notify('error', next.message);
		} catch (err) {
			app.notify('error', message(err));
		} finally {
			busy = null;
		}
	}

	async function test(profile: ConnectionProfile): Promise<void> {
		busy = profile.id;
		try {
			const result = await app.testMessage(profile.id);
			if (result.ok) {
				app.notify(
					'info',
					`${profile.name} replied in ${Math.round(result.latencyMs)} ms: ${plainPreview(result.reply, 80)}`
				);
			} else {
				app.notify('error', result.error ?? `${profile.name} failed the test.`);
			}
		} catch (err) {
			app.notify('error', message(err));
		} finally {
			busy = null;
		}
	}

	async function toggleDefault(profile: ConnectionProfile): Promise<void> {
		const active = app.settings.activeConnectionId === profile.id;
		await app.patchSettings({ activeConnectionId: active ? null : profile.id });
	}
</script>

<section class="content-section clamp-2xl scroll-y grow min0 pad-lg">
	<header class="page-header">
		<h1 class="page-title">Connections</h1>
		<p class="page-desc">
			Where the model lives. Any OpenAI-compatible chat completions server works: give it a base URL,
			a model id and, if the server asks for one, an API key.
		</p>
	</header>

	<article class="page-content">
		<div class="row wrap ycenter gap-sm">
			<button class="h-bs mincurved gap-sm" data-variant="primary" onclick={() => begin()}>
				<Icon icon={luPlus} />
				New profile
			</button>
			{#if status && status.state !== 'idle'}
				<span class="row ycenter gap-sm">
					{#if status.state === 'connected'}
						<span class="dot text-success"></span>
					{:else if status.state === 'error'}
						<span class="dot text-danger"></span>
					{:else}
						<span class="dot text-muted"></span>
					{/if}
					<span class="text-body-sm text-secondary">{status.message}</span>
					{#if status.latencyMs}
						<span class="text-xs text-muted tabular-nums">{Math.round(status.latencyMs)} ms</span>
					{/if}
				</span>
				<button class="ghost h-bs mincurved" onclick={() => void app.disconnect()}>Disconnect</button>
			{/if}
		</div>

		{#if editing}
			<div class="box gap-md bg-panel mincurved pad-lg">
				<h2 class="page-heading-lg">{editing.id ? 'Edit profile' : 'New profile'}</h2>
				<Field label="Name" bind:value={editing.name} error={error ?? undefined} />
				<Field
					label="Base URL"
					type="url"
					bind:value={editing.baseUrl}
					placeholder="http://127.0.0.1:8888/v1"
					hint="The server root, usually ending in /v1."
				/>
				<Field
					label="Model"
					bind:value={editing.model}
					placeholder="gpt-4o-mini"
					hint="The model id sent with every request."
				/>
				<div class="row wrap ycenter gap-sm">
					<button
						class="outline h-bs mincurved gap-sm"
						disabled={saving || busy === 'models'}
						onclick={() => void fetchModels()}
					>
						<Icon icon={luList} />
						{busy === 'models' ? 'Fetching…' : 'Fetch models'}
					</button>
					<span class="text-xs text-muted">Saves the profile first, then asks the server.</span>
				</div>
				{#if models.length > 0}
					<div class="row wrap gap-sm">
						{#each models as model (model)}
							<button
								class="tag mincurved pad-xs bg-input"
								onclick={() => editing && (editing.model = model)}
							>
								{model}
							</button>
						{/each}
					</div>
				{/if}
				<TextArea
					label="Extra request body"
					rows={4}
					bind:value={editing.extraBody}
					placeholder={'{"top_k": 40}'}
					hint="A JSON object merged into every request. Blank for none."
				/>

				<div class="box gap-sm">
					<span class="row ycenter gap-sm">
						<Icon icon={luKeyRound} />
						<span class="text-sm weight-500">API key</span>
					</span>
					{#if saved?.hasKey}
						<span class="text-xs text-muted">
							A key is stored{saved.keyHint ? ` (${saved.keyHint})` : ''}. It never leaves the keychain.
						</span>
					{:else}
						<span class="text-xs text-muted">
							No key stored. Leave it blank for a server that does not ask for one.
						</span>
					{/if}
					{#if editing.id}
						<Field
							label="New key"
							type="password"
							bind:value={keyDraft}
							placeholder="sk-…"
						/>
						<div class="row wrap ycenter gap-sm">
							<button
								class="outline h-bs mincurved"
								disabled={busy === 'key'}
								onclick={() => void setKey()}>Set key</button
							>
							<button
								class="ghost h-bs mincurved"
								disabled={busy === 'key' || !saved?.hasKey}
								onclick={() => void clearKey()}>Clear key</button
							>
						</div>
					{:else}
						<span class="text-xs text-muted">Save the profile to add a key.</span>
					{/if}
				</div>

				<div class="row xright gap-sm">
					<button class="ghost h-bs mincurved" onclick={() => (editing = null)}>Cancel</button>
					<button class="h-bs mincurved" data-variant="primary" disabled={saving} onclick={() => void save()}>
						{saving ? 'Saving…' : 'Save profile'}
					</button>
				</div>
			</div>
		{:else if app.connections.length === 0}
			<div class="box xcenter ycenter gap-md pad-2xl">
				<Icon icon={luPlug} />
				<h2 class="page-heading-lg">No profiles yet</h2>
				<p class="text-body text-secondary clamp-md ta-c">
					Create one to point the app at a model server.
				</p>
			</div>
		{:else}
			<div class="card-grid gap-bs">
				{#each app.connections as profile (profile.id)}
					{@const isDefault = app.settings.activeConnectionId === profile.id}
					{@const isLive = status?.profileId === profile.id && status.state === 'connected'}
					<div class="elevated box gap-sm pad-lg mincurved">
						<div class="box min0 gap-xs">
							<h3 class="card-title truncate">{profile.name}</h3>
							<p class="card-desc text-secondary truncate">{profile.baseUrl}</p>
						</div>
						<div class="row wrap gap-sm">
							<span class="tag mincurved pad-xs bg-panel">{profile.model}</span>
							{#if profile.hasKey}
								<span class="tag mincurved pad-xs bg-panel">key set</span>
							{/if}
							{#if isDefault}
								<span class="tag mincurved pad-xs bg-panel">App default</span>
							{/if}
							{#if isLive}
								<span class="row ycenter gap-xs text-xs text-success">
									<span class="dot"></span>
									connected
								</span>
							{/if}
						</div>
						<div class="row wrap ycenter gap-sm">
							<button
								class="h-sm mincurved gap-sm" data-variant="primary"
								disabled={busy === profile.id}
								onclick={() => void connect(profile)}
							>
								<Icon icon={isLive ? luPlugZap : luPlug} />
								Connect
							</button>
							<button
								class="outline h-sm mincurved gap-sm"
								disabled={busy === profile.id}
								onclick={() => void test(profile)}
							>
								<Icon icon={luRefreshCw} />
								Test
							</button>
							<button
								class="outline h-sm mincurved gap-sm"
								aria-pressed={isDefault}
								onclick={() => void toggleDefault(profile)}
							>
								<Icon icon={luCheck} />
								{isDefault ? 'Unset app default' : 'Use by default'}
							</button>
							<button class="outline h-sm mincurved gap-sm" onclick={() => begin(profile)}>
								<Icon icon={luPencil} />
								Edit
							</button>
							<span class="grow"></span>
							{#if confirmId === profile.id}
								<button
									class="h-sm mincurved" data-variant="danger"
									onclick={() => void remove(profile.id)}>Delete for good</button
								>
							{:else}
								<button
									class="btn-icon ghost h-sm"
									aria-label="Delete profile"
									onclick={() => (confirmId = profile.id)}
								>
									<Icon icon={luTrash2} />
								</button>
							{/if}
						</div>
					</div>
				{/each}
			</div>
		{/if}
	</article>
</section>
