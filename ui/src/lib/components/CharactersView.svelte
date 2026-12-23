<script lang="ts">
	import { Icon } from '@fractaldesign/icons';
	import {
		luFileImage,
		luFileText,
		luImagePlus,
		luMessageSquare,
		luPencil,
		luPlus,
		luStar,
		luTrash2,
		luUpload,
		luUser
	} from '@fractaldesign/icons/lucide';
	import { app } from '$lib/state/app.svelte';
	import { assetUrl } from '$lib/bridge/client';
	import { plainPreview } from '$lib/utils/markdown';
	import Field from '$lib/components/form/Field.svelte';
	import TextArea from '$lib/components/form/TextArea.svelte';
	import Toggle from '$lib/components/form/Toggle.svelte';
	import type { Character, CharacterInput } from '$schema';

	let editing = $state<CharacterInput | null>(null);
	let tagsText = $state('');
	let error = $state<string | null>(null);
	let saving = $state(false);
	let confirmId = $state<string | null>(null);

	function blank(): CharacterInput {
		return {
			name: '',
			tagline: '',
			description: '',
			personality: '',
			scenario: '',
			firstMessage: '',
			exampleDialogue: '',
			tags: [],
			favorite: false
		};
	}

	function begin(character?: Character): void {
		editing = character
			? {
					id: character.id,
					name: character.name,
					tagline: character.tagline,
					description: character.description,
					personality: character.personality,
					scenario: character.scenario,
					firstMessage: character.firstMessage,
					exampleDialogue: character.exampleDialogue,
					tags: character.tags,
					favorite: character.favorite,
					avatar: character.avatar ?? null
				}
			: blank();
		tagsText = (editing.tags ?? []).join(', ');
		error = null;
		confirmId = null;
	}

	function parseTags(text: string): string[] {
		return text
			.split(',')
			.map((tag) => tag.trim())
			.filter((tag) => tag.length > 0);
	}

	async function save(): Promise<void> {
		if (!editing) return;
		const name = editing.name.trim();
		if (!name) {
			error = 'A character needs a name.';
			return;
		}
		saving = true;
		error = null;
		try {
			await app.saveCharacter({ ...editing, name, tags: parseTags(tagsText) });
			editing = null;
		} catch (err) {
			error = err instanceof Error ? err.message : String(err);
		} finally {
			saving = false;
		}
	}

	async function remove(id: string): Promise<void> {
		confirmId = null;
		await app.deleteCharacter(id);
	}

	async function toggleFavorite(character: Character): Promise<void> {
		await app.saveCharacter({
			id: character.id,
			name: character.name,
			tagline: character.tagline,
			description: character.description,
			personality: character.personality,
			scenario: character.scenario,
			firstMessage: character.firstMessage,
			exampleDialogue: character.exampleDialogue,
			tags: character.tags,
			favorite: !character.favorite,
			avatar: character.avatar ?? null
		});
	}
</script>

<section class="content-section clamp-2xl scroll-y grow min0 pad-lg">
	<header class="page-header">
		<h1 class="page-title">Characters</h1>
		<p class="page-desc">
			Who the model plays. A character carries its own description, personality, scenario, opening
			line and example dialogue.
		</p>
	</header>

	<article class="page-content">
		<div class="row wrap ycenter gap-sm">
			<button class="h-bs mincurved gap-sm" data-variant="primary" onclick={() => begin()}>
				<Icon icon={luPlus} />
				New character
			</button>
			<button class="outline h-bs mincurved gap-sm" onclick={() => void app.importCharacters()}>
				<Icon icon={luUpload} />
				Import card
			</button>
		</div>

		{#if editing}
			<div class="box gap-md bg-panel mincurved pad-lg">
				<h2 class="page-heading-lg">{editing.id ? 'Edit character' : 'New character'}</h2>
				<div class="grid-2 gap-md">
					<Field label="Name" bind:value={editing.name} error={error ?? undefined} />
					<Field label="Tagline" bind:value={editing.tagline} />
				</div>
				<TextArea label="Description" rows={5} bind:value={editing.description} />
				<TextArea label="Personality" rows={3} bind:value={editing.personality} />
				<TextArea label="Scenario" rows={3} bind:value={editing.scenario} />
				<TextArea
					label="First message"
					rows={5}
					bind:value={editing.firstMessage}
					hint="Seeded as the opening assistant message of every new chat."
				/>
				<TextArea label="Example dialogue" rows={5} bind:value={editing.exampleDialogue} />
				<Field
					label="Tags"
					bind:value={tagsText}
					hint="Comma separated."
					placeholder="fantasy, mentor"
				/>
				<Toggle label="Favorite" bind:checked={editing.favorite} />
				<div class="row xright gap-sm">
					<button class="ghost h-bs mincurved" onclick={() => (editing = null)}>Cancel</button>
					<button class="h-bs mincurved" data-variant="primary" disabled={saving} onclick={() => void save()}>
						{saving ? 'Saving…' : 'Save character'}
					</button>
				</div>
			</div>
		{:else if app.characters.length === 0}
			<div class="box xcenter ycenter gap-md pad-2xl">
				<Icon icon={luUser} />
				<h2 class="page-heading-lg">No characters yet</h2>
				<p class="text-body text-secondary clamp-md ta-c">
					Create one, or import a card you already have.
				</p>
			</div>
		{:else}
			<div class="card-grid gap-bs">
				{#each app.characters as character (character.id)}
					{@const avatar = assetUrl(character.avatar)}
					<div class="elevated box gap-sm pad-lg mincurved">
						<div class="row ycenter gap-md">
							{#if avatar}
								<img class="h-xl square fit-cover radius-full shrink-0" src={avatar} alt="" />
							{:else}
								<span class="h-xl square radius-full bg-panel row ycenter xcenter shrink-0">
									<Icon icon={luUser} />
								</span>
							{/if}
							<div class="box min0 gap-xs">
								<h3 class="card-title truncate">{character.name}</h3>
								<p class="card-desc text-secondary truncate">
									{character.tagline || plainPreview(character.description, 48)}
								</p>
							</div>
						</div>
						<p class="text-body-sm text-secondary">{plainPreview(character.description, 180)}</p>
						{#if character.tags.length > 0}
							<div class="row wrap gap-sm">
								{#each character.tags as tag (tag)}
									<span class="tag mincurved pad-xs bg-panel">{tag}</span>
								{/each}
							</div>
						{/if}
						<div class="row wrap ycenter gap-sm">
							<button
								class="h-sm mincurved gap-sm" data-variant="primary"
								onclick={() => void app.newChat(character.id)}
							>
								<Icon icon={luMessageSquare} />
								Chat
							</button>
							<button class="outline h-sm mincurved" onclick={() => begin(character)}>Edit</button>
							<button
								class="btn-icon ghost h-sm"
								class:selected={character.favorite}
								aria-pressed={character.favorite}
								aria-label="Favorite"
								onclick={() => void toggleFavorite(character)}
							>
								<Icon icon={luStar} />
							</button>
							<button
								class="btn-icon ghost h-sm"
								aria-label="Set avatar"
								onclick={() => void app.setCharacterAvatar(character.id)}
							>
								<Icon icon={luImagePlus} />
							</button>
							<button
								class="btn-icon ghost h-sm"
								aria-label="Export as JSON"
								onclick={() => void app.exportCharacter(character.id, 'json')}
							>
								<Icon icon={luFileText} />
							</button>
							<button
								class="btn-icon ghost h-sm"
								aria-label="Export as PNG card"
								onclick={() => void app.exportCharacter(character.id, 'png')}
							>
								<Icon icon={luFileImage} />
							</button>
							<span class="grow"></span>
							{#if confirmId === character.id}
								<button
									class="h-sm mincurved" data-variant="danger"
									onclick={() => void remove(character.id)}>Delete for good</button
								>
							{:else}
								<button
									class="btn-icon ghost h-sm"
									aria-label="Delete character"
									onclick={() => (confirmId = character.id)}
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
