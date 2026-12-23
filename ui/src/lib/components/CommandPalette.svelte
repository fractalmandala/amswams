<script lang="ts">
	import { Icon, type IconData } from '@fractaldesign/icons';
	import {
		luFileUp,
		luMessageSquare,
		luMoon,
		luPalette,
		luPanelLeft,
		luPanelRight,
		luPlus,
		luRefreshCw,
		luSearch,
		luSettings,
		luSlidersHorizontal,
		luSun,
		luUser,
		luPlug
	} from '@fractaldesign/icons/lucide';
	import { app, type View } from '$lib/state/app.svelte';

	interface Command {
		id: string;
		group: string;
		label: string;
		icon: IconData;
		shortcut?: string;
		run: () => unknown;
	}

	const views: Array<{ id: View; label: string; icon: IconData }> = [
		{ id: 'chat', label: 'Chat', icon: luMessageSquare },
		{ id: 'characters', label: 'Characters', icon: luUser },
		{ id: 'personas', label: 'Personas', icon: luUser },
		{ id: 'presets', label: 'Presets', icon: luSlidersHorizontal },
		{ id: 'connections', label: 'Connections', icon: luPlug },
		{ id: 'settings', label: 'Settings', icon: luSettings }
	];

	const commands = $derived.by(() => {
		const list: Command[] = [
			{ id: 'newChat', group: 'Command', label: 'New chat', icon: luPlus, shortcut: '⌘N', run: () => app.newChat() },
			{
				id: 'importCard',
				group: 'Command',
				label: 'Import character card…',
				icon: luFileUp,
				shortcut: '⌘I',
				run: () => app.importCharacters()
			},
			{
				id: 'openSettings',
				group: 'Command',
				label: 'Open settings',
				icon: luSettings,
				shortcut: '⌘,',
				run: () => app.setView('settings')
			},
			{
				id: 'toggleMode',
				group: 'Command',
				label: app.settings.mode === 'dark' ? 'Switch to light' : 'Switch to dark',
				icon: app.settings.mode === 'dark' ? luSun : luMoon,
				shortcut: '⇧⌘L',
				run: () => app.toggleMode()
			},
			{
				id: 'nextTheme',
				group: 'Command',
				label: 'Next theme',
				icon: luPalette,
				shortcut: '⇧⌘T',
				run: () => app.nextTheme()
			},
			{
				id: 'toggleRoster',
				group: 'Command',
				label: 'Toggle roster',
				icon: luPanelLeft,
				shortcut: '⌘[',
				run: () => (app.leftOpen = !app.leftOpen)
			},
			{
				id: 'toggleInspector',
				group: 'Command',
				label: 'Toggle inspector',
				icon: luPanelRight,
				shortcut: '⌘\\',
				run: () => (app.rightOpen = !app.rightOpen)
			},
			{
				id: 'reload',
				group: 'Command',
				label: 'Reload interface',
				icon: luRefreshCw,
				shortcut: '⌘R',
				run: () => window.location.reload()
			}
		];
		for (const view of views) {
			list.push({ id: `view:${view.id}`, group: 'Go to', label: view.label, icon: view.icon, run: () => app.setView(view.id) });
		}
		for (const chat of app.chats) {
			list.push({
				id: `chat:${chat.id}`,
				group: 'Open chat',
				label: chat.title,
				icon: luMessageSquare,
				run: () => app.openChat(chat.id)
			});
		}
		for (const persona of app.personas) {
			list.push({
				id: `persona:${persona.id}`,
				group: 'Default persona',
				label: persona.name,
				icon: luUser,
				run: () => app.patchSettings({ activePersonaId: persona.id })
			});
		}
		for (const preset of app.presets) {
			list.push({
				id: `preset:${preset.id}`,
				group: 'Default preset',
				label: preset.name,
				icon: luSlidersHorizontal,
				run: () => app.patchSettings({ activePresetId: preset.id })
			});
		}
		for (const profile of app.connections) {
			list.push({
				id: `connection:${profile.id}`,
				group: 'Default connection',
				label: profile.name,
				icon: luPlug,
				run: () => app.patchSettings({ activeConnectionId: profile.id })
			});
		}
		return list;
	});

	const MAX_RESULTS = 14;

	let query = $state('');
	let active = $state(0);
	let dialog = $state<HTMLDialogElement | null>(null);
	let search = $state<HTMLInputElement | null>(null);

	const results = $derived.by(() => {
		const needle = query.trim().toLowerCase();
		const hits = needle
			? commands.filter((command) =>
					`${command.group} ${command.label}`.toLowerCase().includes(needle)
				)
			: commands;
		return hits.slice(0, MAX_RESULTS);
	});

	// A narrower list must not keep an index the list no longer has.
	$effect(() => {
		results;
		active = 0;
	});

	$effect(() => {
		if (!dialog) return;
		if (app.paletteOpen) {
			query = '';
			if (!dialog.open) dialog.showModal();
			search?.focus();
		} else if (dialog.open) {
			dialog.close();
		}
	});

	function choose(index: number): void {
		const command = results[index];
		if (!command) return;
		app.paletteOpen = false;
		void command.run();
	}

	function onKeydown(event: KeyboardEvent): void {
		if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
			event.preventDefault();
			if (results.length) {
				const step = event.key === 'ArrowDown' ? 1 : -1;
				active = (active + step + results.length) % results.length;
			}
		} else if (event.key === 'Enter') {
			event.preventDefault();
			choose(active);
		}
	}

	// The dialog element itself is the target only for a click on the dimmed area around it.
	function onBackdrop(event: MouseEvent): void {
		if (event.target === dialog) app.paletteOpen = false;
	}
</script>

<dialog
	class="dialog box paneled pad-sm gap-sm measure-lg anim-fade-in"
	bind:this={dialog}
	aria-label="Command palette"
	onclose={() => (app.paletteOpen = false)}
	onclick={onBackdrop}
>
	<span class="field border mincurved bg-input h-md row ycenter gap-sm">
		<Icon icon={luSearch} />
		<input
			class="input wfull hfull"
			bind:this={search}
			bind:value={query}
			placeholder="Type a command or search"
			role="combobox"
			aria-expanded="true"
			aria-controls="palette-results"
			aria-activedescendant={results[active] ? `palette-${results[active].id}` : undefined}
			autocomplete="off"
			onkeydown={onKeydown}
		/>
	</span>

	<div id="palette-results" class="box gap-xs scroll-y max-h-lg" role="listbox" aria-label="Commands">
		{#each results as command, index (command.id)}
			<button
				id="palette-{command.id}"
				class="item focus-ring"
				class:selected={index === active}
				role="option"
				aria-selected={index === active}
				onmouseenter={() => (active = index)}
				onclick={() => choose(index)}
			>
				<Icon icon={command.icon} />
				<span class="text-sm grow min0 truncate">{command.label}</span>
				{#if command.shortcut}
					<span class="kbd">{command.shortcut}</span>
				{:else}
					<span class="text-xs text-muted">{command.group}</span>
				{/if}
			</button>
		{:else}
			<p class="text-sm text-muted pad-sm">Nothing matches "{query}".</p>
		{/each}
	</div>

	<div class="row ycenter xbetween gap-sm pad-xs">
		<span class="text-xs text-muted">↑↓ to move · Enter to run · Esc to close</span>
	</div>
</dialog>
