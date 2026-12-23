<script lang="ts">
	import { Icon } from '@fractaldesign/icons';
	import { luCheck, luPencil, luPlus, luSlidersHorizontal, luTrash2 } from '@fractaldesign/icons/lucide';
	import { app } from '$lib/state/app.svelte';
	import { plainPreview } from '$lib/utils/markdown';
	import Field from '$lib/components/form/Field.svelte';
	import TextArea from '$lib/components/form/TextArea.svelte';
	import type { Preset, PresetInput } from '$schema';

	let editing = $state<PresetInput | null>(null);
	let temperature = $state<string | number>(0.8);
	let topP = $state<string | number>(1);
	let maxTokens = $state<string | number>('');
	let stopText = $state('');
	let error = $state<string | null>(null);
	let saving = $state(false);
	let confirmId = $state<string | null>(null);

	function numberOf(value: string | number): number {
		return typeof value === 'number' ? value : Number.parseFloat(value);
	}

	function parseStops(text: string): string[] {
		return text
			.split(/[\n,]/)
			.map((stop) => stop.trim())
			.filter((stop) => stop.length > 0);
	}

	function begin(preset?: Preset): void {
		editing = preset
			? {
					id: preset.id,
					name: preset.name,
					systemPrompt: preset.systemPrompt,
					temperature: preset.temperature,
					topP: preset.topP,
					maxTokens: preset.maxTokens ?? null,
					stop: preset.stop
				}
			: { name: '', systemPrompt: '', temperature: 0.8, topP: 1, maxTokens: null, stop: [] };
		temperature = editing.temperature;
		topP = editing.topP;
		maxTokens = editing.maxTokens ?? '';
		stopText = editing.stop.join('\n');
		error = null;
		confirmId = null;
	}

	async function save(): Promise<void> {
		if (!editing) return;
		const name = editing.name.trim();
		if (!name) {
			error = 'A preset needs a name.';
			return;
		}

		const t = numberOf(temperature);
		if (!Number.isFinite(t) || t < 0 || t > 2) {
			error = 'Temperature must be a number between 0 and 2.';
			return;
		}
		const p = numberOf(topP);
		if (!Number.isFinite(p) || p <= 0 || p > 1) {
			error = 'Top P must be a number greater than 0 and at most 1.';
			return;
		}
		const rawMax = String(maxTokens).trim();
		let limit: number | null = null;
		if (rawMax !== '') {
			const m = numberOf(maxTokens);
			if (!Number.isFinite(m) || m < 1) {
				error = 'Max tokens must be a whole number, or blank for no limit.';
				return;
			}
			limit = Math.round(m);
		}

		saving = true;
		error = null;
		try {
			await app.savePreset({
				...editing,
				name,
				temperature: t,
				topP: p,
				maxTokens: limit,
				stop: parseStops(stopText)
			});
			editing = null;
		} catch (err) {
			error = err instanceof Error ? err.message : String(err);
		} finally {
			saving = false;
		}
	}

	async function remove(id: string): Promise<void> {
		confirmId = null;
		await app.deletePreset(id);
	}

	async function toggleDefault(preset: Preset): Promise<void> {
		const active = app.settings.activePresetId === preset.id;
		await app.patchSettings({ activePresetId: active ? null : preset.id });
	}
</script>

<section class="content-section clamp-2xl scroll-y grow min0 pad-lg">
	<header class="page-header">
		<h1 class="page-title">Presets</h1>
		<p class="page-desc">
			How the model is asked. A preset carries the system prompt and the sampling settings sent with
			every message.
		</p>
	</header>

	<article class="page-content">
		<div class="row wrap ycenter gap-sm">
			<button class="h-bs mincurved gap-sm" data-variant="primary" onclick={() => begin()}>
				<Icon icon={luPlus} />
				New preset
			</button>
		</div>

		{#if editing}
			<div class="box gap-md bg-panel mincurved pad-lg">
				<h2 class="page-heading-lg">{editing.id ? 'Edit preset' : 'New preset'}</h2>
				<Field label="Name" bind:value={editing.name} error={error ?? undefined} />
				<TextArea
					label="System prompt"
					rows={8}
					bind:value={editing.systemPrompt}
					hint="Prepended to every request."
				/>
				<div class="grid-2 gap-md">
					<Field
						label="Temperature"
						type="number"
						min={0}
						max={2}
						step={0.05}
						bind:value={temperature}
						hint="0 to 2. Higher is less predictable."
					/>
					<Field
						label="Top P"
						type="number"
						min={0}
						max={1}
						step={0.05}
						bind:value={topP}
						hint="Above 0, at most 1."
					/>
				</div>
				<Field
					label="Max tokens"
					type="number"
					min={1}
					step={1}
					bind:value={maxTokens}
					placeholder="No limit"
					hint="Blank leaves the reply length to the server."
				/>
				<TextArea
					label="Stop sequences"
					rows={3}
					bind:value={stopText}
					placeholder="One per line"
					hint="One per line, or comma separated."
				/>
				<div class="row xright gap-sm">
					<button class="ghost h-bs mincurved" onclick={() => (editing = null)}>Cancel</button>
					<button class="h-bs mincurved" data-variant="primary" disabled={saving} onclick={() => void save()}>
						{saving ? 'Saving…' : 'Save preset'}
					</button>
				</div>
			</div>
		{:else if app.presets.length === 0}
			<div class="box xcenter ycenter gap-md pad-2xl">
				<Icon icon={luSlidersHorizontal} />
				<h2 class="page-heading-lg">No presets yet</h2>
				<p class="text-body text-secondary clamp-md ta-c">
					Create one to set a system prompt and sampling settings.
				</p>
			</div>
		{:else}
			<div class="card-grid gap-bs">
				{#each app.presets as preset (preset.id)}
					{@const isDefault = app.settings.activePresetId === preset.id}
					<div class="elevated box gap-sm pad-lg mincurved">
						<div class="box min0 gap-xs xleft">
							<h3 class="card-title truncate">{preset.name}</h3>
							{#if isDefault}
								<span class="tag mincurved pad-xs bg-panel">App default</span>
							{/if}
						</div>
						<p class="text-body-sm text-secondary">{plainPreview(preset.systemPrompt, 180)}</p>
						<div class="row wrap gap-sm">
							<span class="tag mincurved pad-xs bg-panel tabular-nums">
								temperature {preset.temperature}
							</span>
							<span class="tag mincurved pad-xs bg-panel tabular-nums">top p {preset.topP}</span>
							{#if preset.maxTokens}
								<span class="tag mincurved pad-xs bg-panel tabular-nums">max {preset.maxTokens}</span>
							{/if}
							{#if preset.stop.length > 0}
								<span class="tag mincurved pad-xs bg-panel tabular-nums">
									{preset.stop.length} stop{preset.stop.length === 1 ? '' : 's'}
								</span>
							{/if}
						</div>
						<div class="row wrap ycenter gap-sm">
							<button
								class="outline h-sm mincurved gap-sm"
								aria-pressed={isDefault}
								onclick={() => void toggleDefault(preset)}
							>
								<Icon icon={luCheck} />
								{isDefault ? 'Unset app default' : 'Use by default'}
							</button>
							<button class="outline h-sm mincurved gap-sm" onclick={() => begin(preset)}>
								<Icon icon={luPencil} />
								Edit
							</button>
							<span class="grow"></span>
							{#if confirmId === preset.id}
								<button
									class="h-sm mincurved" data-variant="danger"
									onclick={() => void remove(preset.id)}>Delete for good</button
								>
							{:else}
								<button
									class="btn-icon ghost h-sm"
									aria-label="Delete preset"
									onclick={() => (confirmId = preset.id)}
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
