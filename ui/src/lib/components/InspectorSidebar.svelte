<script lang="ts">
	import { app } from '$lib/state/app.svelte';
	import { channel } from '$lib/utils/channel';
	import { plainPreview } from '$lib/utils/markdown';
	import Select from '$lib/components/form/Select.svelte';

	const chat = $derived(app.chat);
	const preview = $derived(app.promptPreview);

	const tokens = $derived(preview?.estimatedTokens ?? 0);
	const limit = $derived(preview?.contextLimit ?? app.settings.contextLimit ?? 0);
	const fraction = $derived(limit > 0 ? Math.min(1, tokens / limit) : 0);
	const ceiling = $derived(limit > 0 ? limit : Math.max(tokens, 1));

	const personaOptions = $derived([
		{ value: '', label: 'App default' },
		...app.personas.map((persona) => ({ value: persona.id, label: persona.name }))
	]);

	const presetOptions = $derived([
		{ value: '', label: 'App default' },
		...app.presets.map((preset) => ({ value: preset.id, label: preset.name }))
	]);

	const connectionOptions = $derived([
		{ value: '', label: 'App default' },
		...app.connections.map((profile) => ({ value: profile.id, label: profile.name }))
	]);
</script>

<nav class="toc-section pad-sm gap-md">
	<span class="toc-header">Bindings</span>
	{#if chat}
		<div class="box gap-sm">
			<Select
				label="Persona"
				value={chat.personaId ?? ''}
				options={personaOptions}
				onchange={(value) => void app.setBindings({ personaId: value || null })}
			/>
			<Select
				label="Preset"
				value={chat.presetId ?? ''}
				options={presetOptions}
				onchange={(value) => void app.setBindings({ presetId: value || null })}
			/>
			<Select
				label="Connection"
				value={chat.connectionId ?? ''}
				options={connectionOptions}
				onchange={(value) => void app.setBindings({ connectionId: value || null })}
			/>
		</div>
	{:else}
		<p class="text-xs text-muted pad-sm">Open a chat to bind a persona, preset or connection.</p>
	{/if}

	<span class="toc-header">Context</span>
	<div class="box gap-sm">
		<div
			class="track h-xs tone-neutral"
			class:tone-warning={fraction > 0.8 && fraction <= 0.95}
			class:tone-danger={fraction > 0.95}
			role="progressbar"
			aria-label="Context used"
			aria-valuenow={tokens}
			aria-valuemin={0}
			aria-valuemax={ceiling}
			use:channel={{ '--value': fraction }}
		>
			<div class="fill spring"></div>
		</div>
		<span class="text-xs text-muted tabular-nums">
			{tokens} estimated tokens{limit > 0 ? ` of ${limit}` : ''}
		</span>
	</div>

	<span class="toc-header">Prompt</span>
	<div class="box gap-sm">
		{#if preview && preview.messages.length > 0}
			{#each preview.messages as message, index (index)}
				<div class="box gap-xs">
					<span class="text-xs text-muted tt-u ls-wide-bs">{message.role}</span>
					<p class="text-xs">{plainPreview(message.content, 160)}</p>
				</div>
			{/each}
		{:else}
			<p class="text-xs text-muted">Nothing to send yet.</p>
		{/if}
	</div>
</nav>
