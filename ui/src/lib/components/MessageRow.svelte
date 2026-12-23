<script lang="ts">
	import { tick } from 'svelte';
	import { Icon } from '@fractaldesign/icons';
	import {
		luChevronLeft,
		luChevronRight,
		luGitBranch,
		luPencil,
		luRefreshCw,
		luTrash2
	} from '@fractaldesign/icons/lucide';
	import { app } from '$lib/state/app.svelte';
	import ContextMenu from '$lib/components/ContextMenu.svelte';
	import { renderMarkdown } from '$lib/utils/markdown';
	import type { Message } from '$schema';

	interface Props {
		message: Message;
		index: number;
		speaker: string;
		busy: boolean;
	}

	let { message, index, speaker, busy }: Props = $props();

	let editing = $state(false);
	let draft = $state('');
	let editor = $state<HTMLTextAreaElement | null>(null);
	let swiped = $state(false);
	let shownTake = message.activeSwipe;
	let menuAt = $state<{ x: number; y: number } | null>(null);

	const text = $derived(message.swipes[message.activeSwipe] ?? '');
	const html = $derived(renderMarkdown(text));
	const takes = $derived(message.swipes.length);
	const streaming = $derived(app.isStreaming(message.id));

	// The take body is keyed on the active take, so it is rebuilt when the reader swipes. Only that
	// rebuild plays the fade — a chat that opens must not flash its whole transcript.
	$effect.pre(() => {
		const take = message.activeSwipe;
		if (take === shownTake) return;
		shownTake = take;
		swiped = true;
	});

	function begin(): void {
		draft = text;
		editing = true;
		void tick().then(() => editor?.focus());
	}

	async function commit(): Promise<void> {
		const next = draft.trim();
		if (!next || next === text) {
			editing = false;
			return;
		}
		editing = false;
		await app.editMessage(message.id, next);
	}

	// A right-click on selected text is left to the system, so its Copy, Look Up and Share stay.
	function openMenu(event: MouseEvent): void {
		if (window.getSelection()?.toString()) return;
		event.preventDefault();
		menuAt = { x: event.clientX, y: event.clientY };
	}
</script>

<article
	class="box gap-sm"
	class:anim-fade-in={app.fresh.includes(message.id)}
	oncontextmenu={openMenu}
>
	<div class="row ycenter gap-sm">
		<span class="text-xs text-muted weight-600 tt-u ls-wide-bs">{speaker}</span>
		{#if takes > 1}
			<span class="text-xs text-muted tabular-nums">{message.activeSwipe + 1}/{takes}</span>
		{/if}
		{#if message.usage?.totalTokens}
			<span class="text-xs text-muted tabular-nums">{message.usage.totalTokens} tok</span>
		{/if}
		{#if streaming}
			<span class="row ycenter gap-xs text-xs text-theme">
				<span class="dot anim-pulse"></span>
				Writing…
			</span>
		{/if}
		<span class="grow"></span>
		{#if takes > 1}
			<button
				class="btn-icon ghost fit-icon"
				aria-label="Previous take"
				disabled={busy || message.activeSwipe === 0}
				onclick={() => void app.swipe(message.id, 'prev')}
			>
				<Icon icon={luChevronLeft} />
			</button>
			<button
				class="btn-icon ghost fit-icon"
				aria-label="Next take"
				disabled={busy || message.activeSwipe >= takes - 1}
				onclick={() => void app.swipe(message.id, 'next')}
			>
				<Icon icon={luChevronRight} />
			</button>
		{/if}
		{#if message.role === 'assistant'}
			<button
				class="btn-icon ghost fit-icon"
				aria-label="Regenerate this reply"
				disabled={busy}
				onclick={() => void app.regenerate(message.id)}
			>
				<Icon icon={luRefreshCw} />
			</button>
		{/if}
		<button
			class="btn-icon ghost fit-icon"
			aria-label="Edit message"
			disabled={busy}
			onclick={begin}
		>
			<Icon icon={luPencil} />
		</button>
		<button
			class="btn-icon ghost fit-icon"
			aria-label="Branch the chat from here"
			disabled={busy}
			onclick={() => void app.branchChat(index)}
		>
			<Icon icon={luGitBranch} />
		</button>
		<button
			class="btn-icon ghost fit-icon"
			aria-label="Delete message"
			disabled={busy}
			onclick={() => void app.deleteMessage(message.id)}
		>
			<Icon icon={luTrash2} />
		</button>
	</div>

	{#if editing}
		<span class="field border mincurved bg-input pad-xs">
			<textarea
				class="input wfull no-resize"
				rows="8"
				bind:this={editor}
				bind:value={draft}
				onkeydown={(event) => {
					if (event.key === 'Escape') editing = false;
				}}
			></textarea>
		</span>
		<div class="row xright gap-sm">
			<button class="ghost h-sm mincurved" onclick={() => (editing = false)}>Cancel</button>
			<button class="h-sm mincurved" data-variant="primary" onclick={() => void commit()}>Save</button>
		</div>
	{:else if !text}
		<p class="text-body-sm text-muted">{streaming || busy ? '…' : '(empty)'}</p>
	{:else}
		{#key message.activeSwipe}
			{#if message.role === 'user'}
				<div class="prose-content bg-panel mincurved pad-md" class:anim-fade-in={swiped}>
					{@html html}
				</div>
			{:else}
				<div class="prose-content" class:anim-fade-in={swiped}>{@html html}</div>
			{/if}
		{/key}
	{/if}

	{#if menuAt}
		<ContextMenu
			label="Message actions"
			at={menuAt}
			onclose={() => (menuAt = null)}
			items={[
				{ label: 'Edit', icon: luPencil, disabled: busy, run: begin },
				...(message.role === 'assistant'
					? [
							{
								label: 'Regenerate',
								icon: luRefreshCw,
								disabled: busy,
								run: () => app.regenerate(message.id)
							}
						]
					: []),
				{
					label: 'Branch from here',
					icon: luGitBranch,
					disabled: busy,
					run: () => app.branchChat(index)
				},
				{
					label: 'Delete',
					icon: luTrash2,
					disabled: busy,
					confirm: 'Delete this message?',
					run: () => app.deleteMessage(message.id)
				}
			]}
		/>
	{/if}
</article>
