<script lang="ts">
	import { Icon } from '@fractaldesign/icons';
	import {
		luCheck,
		luImagePlus,
		luPencil,
		luPlus,
		luTrash2,
		luUser
	} from '@fractaldesign/icons/lucide';
	import { app } from '$lib/state/app.svelte';
	import { assetUrl } from '$lib/bridge/client';
	import { plainPreview } from '$lib/utils/markdown';
	import Field from '$lib/components/form/Field.svelte';
	import TextArea from '$lib/components/form/TextArea.svelte';
	import Toggle from '$lib/components/form/Toggle.svelte';
	import type { Persona, PersonaInput } from '$schema';

	let editing = $state<PersonaInput | null>(null);
	let error = $state<string | null>(null);
	let saving = $state(false);
	let confirmId = $state<string | null>(null);

	function begin(persona?: Persona): void {
		editing = persona
			? {
					id: persona.id,
					name: persona.name,
					description: persona.description,
					avatar: persona.avatar ?? null,
					isDefault: persona.isDefault
				}
			: { name: '', description: '', isDefault: app.personas.length === 0 };
		error = null;
		confirmId = null;
	}

	async function save(): Promise<void> {
		if (!editing) return;
		const name = editing.name.trim();
		if (!name) {
			error = 'A persona needs a name.';
			return;
		}
		const wanted = editing.isDefault;
		saving = true;
		error = null;
		try {
			const persona = await app.savePersona({ ...editing, name });
			if (wanted && !persona.isDefault) await app.setDefaultPersona(persona.id);
			if (!wanted && persona.isDefault) await app.setDefaultPersona(null);
			editing = null;
		} catch (err) {
			error = err instanceof Error ? err.message : String(err);
		} finally {
			saving = false;
		}
	}

	async function remove(id: string): Promise<void> {
		confirmId = null;
		await app.deletePersona(id);
	}

	async function makeDefault(persona: Persona): Promise<void> {
		await app.setDefaultPersona(persona.isDefault ? null : persona.id);
	}
</script>

<section class="content-section clamp-2xl scroll-y grow min0 pad-lg">
	<header class="page-header">
		<h1 class="page-title">Personas</h1>
		<p class="page-desc">
			Who you play. The default persona is used by every chat that does not bind one of its own.
		</p>
	</header>

	<article class="page-content">
		<div class="row wrap ycenter gap-sm">
			<button class="h-bs mincurved gap-sm" data-variant="primary" onclick={() => begin()}>
				<Icon icon={luPlus} />
				New persona
			</button>
		</div>

		{#if editing}
			<div class="box gap-md bg-panel mincurved pad-lg">
				<h2 class="page-heading-lg">{editing.id ? 'Edit persona' : 'New persona'}</h2>
				<Field label="Name" bind:value={editing.name} error={error ?? undefined} />
				<TextArea
					label="Description"
					rows={6}
					bind:value={editing.description}
					hint="Sent with every message so the model knows who it is talking to."
				/>
				<Toggle
					label="Default persona"
					bind:checked={editing.isDefault}
					hint="Used by chats that do not bind a persona."
				/>
				<div class="row xright gap-sm">
					<button class="ghost h-bs mincurved" onclick={() => (editing = null)}>Cancel</button>
					<button class="h-bs mincurved" data-variant="primary" disabled={saving} onclick={() => void save()}>
						{saving ? 'Saving…' : 'Save persona'}
					</button>
				</div>
			</div>
		{:else if app.personas.length === 0}
			<div class="box xcenter ycenter gap-md pad-2xl">
				<Icon icon={luUser} />
				<h2 class="page-heading-lg">No personas yet</h2>
				<p class="text-body text-secondary clamp-md ta-c">
					Create one to tell the model who you are.
				</p>
			</div>
		{:else}
			<div class="card-grid gap-bs">
				{#each app.personas as persona (persona.id)}
					{@const avatar = assetUrl(persona.avatar)}
					<div class="elevated box gap-sm pad-lg mincurved">
						<div class="row ycenter gap-md">
							{#if avatar}
								<img class="h-xl square fit-cover radius-full shrink-0" src={avatar} alt="" />
							{:else}
								<span class="h-xl square radius-full bg-panel row ycenter xcenter shrink-0">
									<Icon icon={luUser} />
								</span>
							{/if}
							<div class="box min0 gap-xs xleft">
								<h3 class="card-title truncate">{persona.name}</h3>
								{#if persona.isDefault}
									<span class="tag mincurved pad-xs bg-panel">Default</span>
								{/if}
							</div>
						</div>
						<p class="text-body-sm text-secondary">{plainPreview(persona.description, 180)}</p>
						<div class="row wrap ycenter gap-sm">
							<button
								class="outline h-sm mincurved gap-sm"
								aria-pressed={persona.isDefault}
								onclick={() => void makeDefault(persona)}
							>
								<Icon icon={luCheck} />
								{persona.isDefault ? 'Unset default' : 'Make default'}
							</button>
							<button class="outline h-sm mincurved" onclick={() => begin(persona)}>
								<Icon icon={luPencil} />
								Edit
							</button>
							<button
								class="btn-icon ghost h-sm"
								aria-label="Set avatar"
								onclick={() => void app.setPersonaAvatar(persona.id)}
							>
								<Icon icon={luImagePlus} />
							</button>
							<span class="grow"></span>
							{#if confirmId === persona.id}
								<button
									class="h-sm mincurved" data-variant="danger"
									onclick={() => void remove(persona.id)}>Delete for good</button
								>
							{:else}
								<button
									class="btn-icon ghost h-sm"
									aria-label="Delete persona"
									onclick={() => (confirmId = persona.id)}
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
