<script lang="ts">
	import { Icon } from '@fractaldesign/icons';
	import { luMoon, luSun } from '@fractaldesign/icons/lucide';
	import { app, THEME_NAMES, themeTitle } from '$lib/state/app.svelte';
	import Select from '$lib/components/form/Select.svelte';
	import Toggle from '$lib/components/form/Toggle.svelte';
	import type { Settings } from '$schema';

	const personaOptions = $derived([
		{ value: '', label: 'None' },
		...app.personas.map((persona) => ({ value: persona.id, label: persona.name }))
	]);

	const presetOptions = $derived([
		{ value: '', label: 'None' },
		...app.presets.map((preset) => ({ value: preset.id, label: preset.name }))
	]);

	const connectionOptions = $derived([
		{ value: '', label: 'None' },
		...app.connections.map((profile) => ({ value: profile.id, label: profile.name }))
	]);

	// Each control holds its own copy and saves only when the copy and the stored value disagree,
	// which is also what stops a save from looping back into itself.
	let sendOnEnter = $state(app.settings.sendOnEnter);
	let autoConnect = $state(app.settings.autoConnect);
	let limitDraft = $state(app.settings.contextLimit == null ? '' : String(app.settings.contextLimit));

	async function apply(patch: Partial<Settings>): Promise<void> {
		try {
			await app.patchSettings(patch);
		} catch (err) {
			app.notify('error', err instanceof Error ? err.message : String(err));
		}
	}

	$effect(() => {
		if (sendOnEnter !== app.settings.sendOnEnter) void apply({ sendOnEnter });
	});

	$effect(() => {
		if (autoConnect !== app.settings.autoConnect) void apply({ autoConnect });
	});

	function storedLimit(): string {
		return app.settings.contextLimit == null ? '' : String(app.settings.contextLimit);
	}

	// The limit is checked once the field is left, not on every key.
	function commitLimit(): void {
		const raw = limitDraft.trim();
		if (!raw) {
			if (app.settings.contextLimit != null) void apply({ contextLimit: null });
			return;
		}
		const limit = Number(raw);
		if (!Number.isInteger(limit) || limit <= 0) {
			app.notify('warning', 'The context window is a whole number of tokens, or left blank.');
			limitDraft = storedLimit();
			return;
		}
		if (limit !== app.settings.contextLimit) void apply({ contextLimit: limit });
	}
</script>

<section class="content-section clamp-lg scroll-y grow min0 pad-lg">
	<header class="page-header">
		<h1 class="page-title">Settings</h1>
		<p class="page-desc">How the app sends, starts up and looks. Every change is saved at once.</p>
	</header>

	<div class="page-content">
		<section class="box gap-sm bg-panel mincurved pad-lg">
			<h2 class="page-heading-lg">Sending</h2>
			<Toggle
				label="Send with Enter"
				bind:checked={sendOnEnter}
				hint="Off: Enter adds a new line and the Send button sends."
			/>
		</section>

		<section class="box gap-sm bg-panel mincurved pad-lg">
			<h2 class="page-heading-lg">Startup and defaults</h2>
			<Toggle
				label="Connect on launch"
				bind:checked={autoConnect}
				hint="Joins the default connection as soon as the app opens."
			/>
			<div class="row wrap gap-md">
				<div class="grow min0">
					<Select
						label="Default connection"
						value={app.settings.activeConnectionId ?? ''}
						options={connectionOptions}
						hint="Used by chats that do not bind a connection."
						onchange={(value) => void apply({ activeConnectionId: value || null })}
					/>
				</div>
				<div class="grow min0">
					<Select
						label="Default persona"
						value={app.settings.activePersonaId ?? ''}
						options={personaOptions}
						hint="Used by chats that do not bind a persona."
						onchange={(value) => void apply({ activePersonaId: value || null })}
					/>
				</div>
				<div class="grow min0">
					<Select
						label="Default preset"
						value={app.settings.activePresetId ?? ''}
						options={presetOptions}
						hint="Used by chats that do not bind a preset."
						onchange={(value) => void apply({ activePresetId: value || null })}
					/>
				</div>
			</div>
		</section>

		<section class="box gap-sm bg-panel mincurved pad-lg">
			<h2 class="page-heading-lg">Context</h2>
			<label class="box gap-sm measure-md">
				<span class="text-sm weight-500">Context window (tokens)</span>
				<span class="field border mincurved bg-input h-bs">
					<input
						class="input wfull hfull tabular-nums"
						type="number"
						min="1"
						step="1024"
						placeholder="Reported by the server"
						value={limitDraft}
						oninput={(event) => (limitDraft = event.currentTarget.value)}
						onblur={commitLimit}
						onkeydown={(event) => {
							if (event.key === 'Enter') event.currentTarget.blur();
						}}
					/>
				</span>
				<span class="text-xs text-muted">
					Blank uses the window the server reports. The inspector measures the prompt against it.
				</span>
			</label>
		</section>

		<section class="box gap-sm bg-panel mincurved pad-lg">
			<h2 class="page-heading-lg">Appearance</h2>
			<div class="box gap-xs">
				<span class="text-sm weight-500" id="settings-mode-label">Mode</span>
				<div class="button-group mincurved" role="radiogroup" aria-labelledby="settings-mode-label">
					<button
						class="outline h-bs row ycenter gap-xs"
						class:selected={app.settings.mode === 'light'}
						role="radio"
						aria-checked={app.settings.mode === 'light'}
						onclick={() => void apply({ mode: 'light' })}
					>
						<Icon icon={luSun} />
						Light
					</button>
					<button
						class="outline h-bs row ycenter gap-xs"
						class:selected={app.settings.mode === 'dark'}
						role="radio"
						aria-checked={app.settings.mode === 'dark'}
						onclick={() => void apply({ mode: 'dark' })}
					>
						<Icon icon={luMoon} />
						Dark
					</button>
				</div>
			</div>
			<div class="box gap-xs">
				<span class="text-sm weight-500" id="settings-theme-label">Theme</span>
				<div class="row wrap gap-xs" role="radiogroup" aria-labelledby="settings-theme-label">
					{#each THEME_NAMES as name (name)}
						<button
							class="outline h-bs mincurved"
							class:selected={app.settings.theme === name}
							role="radio"
							aria-checked={app.settings.theme === name}
							onclick={() => void apply({ theme: name })}
						>
							{themeTitle(name)}
						</button>
					{/each}
				</div>
			</div>
		</section>
	</div>
</section>
