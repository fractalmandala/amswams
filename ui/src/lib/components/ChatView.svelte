<script lang="ts">
	import { tick } from 'svelte';
	import { Icon } from '@fractaldesign/icons';
	import {
		luMessageSquare,
		luPencil,
		luPlus,
		luSend,
		luSquare,
		luTrash2,
		luUser
	} from '@fractaldesign/icons/lucide';
	import { app } from '$lib/state/app.svelte';
	import { assetUrl } from '$lib/bridge/client';
	import MessageRow from '$lib/components/MessageRow.svelte';

	let scroller = $state<HTMLDivElement | undefined>();
	let composer = $state<HTMLTextAreaElement | undefined>();
	let draft = $state('');
	let renaming = $state(false);
	let title = $state('');
	let confirmDelete = $state(false);
	let stick = true;

	const chat = $derived(app.chat);
	const character = $derived(app.activeCharacter);
	const persona = $derived(app.activePersona);
	const busy = $derived(app.isRunning(chat?.id));
	const avatar = $derived(assetUrl(character?.avatar));

	function onScroll(): void {
		if (!scroller) return;
		stick = scroller.scrollHeight - scroller.scrollTop - scroller.clientHeight < 120;
	}

	async function toBottom(): Promise<void> {
		await tick();
		if (scroller && stick) scroller.scrollTop = scroller.scrollHeight;
	}

	function fit(): void {
		const el = composer;
		if (!el) return;
		el.rows = 1;
		const line = parseFloat(getComputedStyle(el).lineHeight) || 20;
		el.rows = Math.min(12, Math.max(2, Math.ceil(el.scrollHeight / line)));
	}

	$effect(() => {
		const messages = chat?.messages ?? [];
		const last = messages[messages.length - 1];
		void (last ? (last.swipes[last.activeSwipe] ?? '').length : 0);
		void messages.length;
		void toBottom();
	});

	$effect(() => {
		void chat?.id;
		stick = true;
		confirmDelete = false;
		renaming = false;
		void toBottom();
	});

	async function send(): Promise<void> {
		const text = draft.trim();
		if (!text || !chat || busy) return;
		draft = '';
		await app.send(text);
		await tick();
		fit();
	}

	function onKeydown(event: KeyboardEvent): void {
		if (event.key !== 'Enter' || event.shiftKey || event.isComposing) return;
		if (!app.settings.sendOnEnter) return;
		event.preventDefault();
		void send();
	}

	function beginRename(): void {
		title = chat?.title ?? '';
		renaming = true;
	}

	async function commitRename(): Promise<void> {
		const next = title.trim();
		renaming = false;
		if (!chat || !next || next === chat.title) return;
		await app.renameChat(chat.id, next);
	}

	async function remove(): Promise<void> {
		if (!chat) return;
		confirmDelete = false;
		await app.deleteChat(chat.id);
	}

	function speaker(role: string): string {
		if (role === 'assistant') return character?.name ?? 'Assistant';
		if (role === 'user') return persona?.name ?? 'You';
		return 'System';
	}
</script>

{#if !chat}
	<div class="box grow ycenter xcenter pad-xl gap-md">
		<Icon icon={luMessageSquare} />
		<h2 class="page-heading-lg">No chat open</h2>
		<p class="text-body text-secondary clamp-md ta-c">
			Pick a chat from the roster, or start a new one with a character.
		</p>
		<button class="h-bs mincurved" data-variant="primary" onclick={() => void app.newChat()}>New chat</button>
	</div>
{:else}
	<div class="row ycenter px-lg py-md bb-sub bg">
		<div class="prose wfull row ycenter gap-bs">
			{#if avatar}
				<img class="h-xl square fit-cover radius-full shrink-0" src={avatar} alt="" />
			{:else}
				<span class="h-xl square radius-full bg-panel row ycenter xcenter shrink-0">
					<Icon icon={luUser} />
				</span>
			{/if}
			<div class="box min0 gap-xs grow">
				{#if renaming}
					<span class="field border mincurved bg-input h-bs">
						<input
							class="input wfull hfull"
							bind:value={title}
							aria-label="Chat title"
							onblur={() => void commitRename()}
							onkeydown={(event) => {
								if (event.key === 'Enter') void commitRename();
								if (event.key === 'Escape') renaming = false;
							}}
						/>
					</span>
				{:else}
					<span class="text-md weight-600 truncate">{chat.title}</span>
				{/if}
				<span class="text-xs text-muted truncate">
					{character?.name ?? 'Unknown character'}{persona ? ` · as ${persona.name}` : ''}
				</span>
			</div>
			<button class="btn-icon ghost h-sm" aria-label="Rename chat" onclick={beginRename}>
				<Icon icon={luPencil} />
			</button>
			<button
				class="btn-icon ghost h-sm"
				aria-label="New chat with this character"
				onclick={() => void app.newChat(chat.characterId)}
			>
				<Icon icon={luPlus} />
			</button>
			{#if confirmDelete}
				<button class="h-sm mincurved" data-variant="danger" onclick={() => void remove()}>Delete for good</button>
			{:else}
				<button
					class="btn-icon ghost h-sm"
					aria-label="Delete chat"
					onclick={() => (confirmDelete = true)}
				>
					<Icon icon={luTrash2} />
				</button>
			{/if}
		</div>
	</div>

	<div class="scroll-y grow min0 px-lg py-lg scroll-pad" bind:this={scroller} onscroll={onScroll}>
		<div class="prose">
			{#each chat.messages as message, index (message.id)}
				<MessageRow {message} {index} speaker={speaker(message.role)} {busy} />
			{/each}
		</div>
	</div>

	<div class="box px-lg py-md bt-sub bg-surface">
		<div class="prose wfull gap-sm">
			<span class="field border mincurved bg-input pad-xs">
				<textarea
					class="input wfull no-resize"
					rows="3"
					bind:this={composer}
					bind:value={draft}
					oninput={fit}
					onkeydown={onKeydown}
					placeholder="Write a message…"
					aria-label="Message"
				></textarea>
			</span>
			<div class="row ycenter gap-sm">
				<span class="text-xs text-muted grow truncate">
					{busy ? 'Generating…' : app.settings.sendOnEnter ? 'Enter sends · Shift+Enter adds a line' : ''}
				</span>
				{#if busy}
					<button class="h-bs mincurved gap-sm" data-variant="danger" onclick={() => void app.stop()}>
						<Icon icon={luSquare} />
						Stop
					</button>
				{:else}
					<button
						class="h-bs mincurved gap-sm" data-variant="primary"
						disabled={!draft.trim()}
						onclick={() => void send()}
					>
						<Icon icon={luSend} />
						Send
					</button>
				{/if}
			</div>
		</div>
	</div>
{/if}
