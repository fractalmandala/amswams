<script lang="ts">
	import { tick } from 'svelte';
	import { Icon } from '@fractaldesign/icons';
	import { luMessageSquare, luPencil, luPlus, luTrash2, luUser } from '@fractaldesign/icons/lucide';
	import { app } from '$lib/state/app.svelte';
	import ContextMenu, { type MenuItem } from '$lib/components/ContextMenu.svelte';
	import { assetUrl } from '$lib/bridge/client';
	import { plainPreview } from '$lib/utils/markdown';
	import type { ChatSummary } from '$schema';

	const groups = $derived(
		app.characters.map((character) => ({
			character,
			avatar: assetUrl(character.avatar),
			chats: app.chats.filter((chat) => chat.characterId === character.id)
		}))
	);

	let menuFor = $state<{ id: string; title: string; x: number; y: number } | null>(null);
	let renaming = $state<string | null>(null);
	let renameDraft = $state('');
	let renameInput = $state<HTMLInputElement | null>(null);

	// A right-click on selected text is left to the system, so its Copy, Look Up and Share stay.
	function openMenu(event: MouseEvent, chat: ChatSummary): void {
		if (window.getSelection()?.toString()) return;
		event.preventDefault();
		menuFor = { id: chat.id, title: chat.title, x: event.clientX, y: event.clientY };
	}

	const chatItems = $derived.by(() => {
		const target = menuFor;
		if (!target) return [] satisfies MenuItem[];
		return [
			{ label: 'Open chat', icon: luMessageSquare, run: () => void app.openChat(target.id) },
			// The menu clears its target before an item runs, so Rename carries the chat with it.
			{ label: 'Rename', icon: luPencil, run: () => beginRename(target) },
			{
				label: 'Delete',
				icon: luTrash2,
				confirm: `Delete "${target.title}"?`,
				run: () => app.deleteChat(target.id)
			}
		];
	});

	function beginRename(chat: { id: string; title: string }): void {
		renameDraft = chat.title;
		renaming = chat.id;
		menuFor = null;
		void tick().then(() => renameInput?.select());
	}

	function commitRename(id: string): void {
		const title = renameDraft.trim();
		const current = app.chats.find((chat) => chat.id === id)?.title;
		renaming = null;
		if (!title || title === current) return;
		void app.renameChat(id, title);
	}
</script>

{#if groups.length === 0}
	<nav class="nav-section pad-sm gap-xs">
		<span class="nav-header">Roster</span>
		<div class="box">
			<button class="item focus-ring" onclick={() => app.setView('characters')}>
				<Icon icon={luUser} />
				<span class="text-sm">Add a character</span>
			</button>
		</div>
	</nav>
{:else}
	{#each groups as group (group.character.id)}
		<nav class="nav-section pad-sm gap-xs">
			<span class="nav-header row ycenter gap-sm">
				{#if group.avatar}
					<img class="h-sm square fit-cover radius-full shrink-0" src={group.avatar} alt="" />
				{/if}
				<span class="truncate wmin0 grow">{group.character.name}</span>
				<button
					class="btn-icon ghost fit-icon"
					aria-label="New chat with {group.character.name}"
					onclick={() => void app.newChat(group.character.id)}
				>
					<Icon icon={luPlus} />
				</button>
			</span>
			<div class="box">
				{#each group.chats as chat (chat.id)}
					{#if renaming === chat.id}
						<span class="field border mincurved bg-input h-md">
							<input
								class="input wfull hfull"
								bind:this={renameInput}
								bind:value={renameDraft}
								aria-label="New title for {chat.title}"
								onblur={() => (renaming = null)}
								onkeydown={(event) => {
									if (event.key === 'Enter') commitRename(chat.id);
									else if (event.key === 'Escape') renaming = null;
								}}
							/>
						</span>
					{:else}
						<button
							class="item focus-ring"
							class:selected={app.chat?.id === chat.id}
							aria-current={app.chat?.id === chat.id ? 'true' : undefined}
							onclick={() => void app.openChat(chat.id)}
							oncontextmenu={(event) => openMenu(event, chat)}
						>
							<span class="box min0 gap-xs">
								<span class="text-sm truncate" class:weight-600={app.chat?.id === chat.id}>
									{chat.title}
								</span>
								<span class="text-xs text-muted truncate">
									{plainPreview(chat.lastMessagePreview, 56) || 'No messages yet'}
								</span>
							</span>
						</button>
					{/if}
				{:else}
					<button
						class="item focus-ring"
						onclick={() => void app.newChat(group.character.id)}
					>
						<span class="text-sm text-muted">Start a chat</span>
					</button>
				{/each}
			</div>
		</nav>
	{/each}
{/if}

{#if menuFor}
	<ContextMenu
		label="Chat actions"
		at={{ x: menuFor.x, y: menuFor.y }}
		items={chatItems}
		onclose={() => (menuFor = null)}
	/>
{/if}
