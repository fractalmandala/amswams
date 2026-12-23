<script lang="ts">
	import { onMount } from 'svelte';
	import { Icon } from '@fractaldesign/icons';
	import { luMoon, luPalette, luPanelLeft, luPanelRight, luSun } from '@fractaldesign/icons/lucide';
	import { app, themeTitle, type View } from '$lib/state/app.svelte';
	import RosterSidebar from '$lib/components/RosterSidebar.svelte';
	import InspectorSidebar from '$lib/components/InspectorSidebar.svelte';
	import ChatView from '$lib/components/ChatView.svelte';
	import CharactersView from '$lib/components/CharactersView.svelte';
	import PersonasView from '$lib/components/PersonasView.svelte';
	import PresetsView from '$lib/components/PresetsView.svelte';
	import ConnectionsView from '$lib/components/ConnectionsView.svelte';
	import SettingsView from '$lib/components/SettingsView.svelte';
	import CommandPalette from '$lib/components/CommandPalette.svelte';
	import Notices from '$lib/components/Notices.svelte';

	const views: Array<{ id: View; label: string }> = [
		{ id: 'chat', label: 'Chat' },
		{ id: 'characters', label: 'Characters' },
		{ id: 'personas', label: 'Personas' },
		{ id: 'presets', label: 'Presets' },
		{ id: 'connections', label: 'Connections' },
		{ id: 'settings', label: 'Settings' }
	];

	const status = $derived(app.connectionStatus);
	const connection = $derived(app.activeConnection);
	const statusTone = $derived(
		status?.state === 'connected'
			? 'text-success'
			: status?.state === 'error'
				? 'text-danger'
				: 'text-muted'
	);
	const statusLabel = $derived(
		status?.state === 'connected'
			? `Connected · ${connection?.model ?? 'model'}`
			: status?.state === 'error'
				? 'Connection failed'
				: 'Not connected'
	);

	onMount(() => {
		void app.init();
		return () => app.destroy();
	});

	function onKeydown(event: KeyboardEvent): void {
		if (!(event.metaKey || event.ctrlKey)) return;
		if (event.key === '[') {
			event.preventDefault();
			app.leftOpen = !app.leftOpen;
		} else if (event.key === '\\' && app.view === 'chat') {
			event.preventDefault();
			app.rightOpen = !app.rightOpen;
		}
	}
</script>

<svelte:window onkeydown={onKeydown} />

<div class="app-shell app-frame overflow-hidden layout-shell-amswams" class:open={app.leftOpen}>
	<header class="app-header bg bb-sub">
		<a
			class="logo-link text-md weight-600"
			href="#chat"
			onclick={(event) => {
				event.preventDefault();
				app.setView('chat');
			}}>{app.appName}</a
		>
		<div class="row grow ycenter xcenter">
			<div class="button-group mincurved">
				{#each views as view (view.id)}
					<button
						class="outline h-sm"
						class:selected={app.view === view.id}
						aria-current={app.view === view.id ? 'page' : undefined}
						onclick={() => app.setView(view.id)}>{view.label}</button
					>
				{/each}
			</div>
		</div>
		<div class="row ycenter gap-xs">
			<button
				class="ghost h-sm mincurved row ycenter gap-sm px-sm"
				aria-label="Connection status: {statusLabel}"
				onclick={() => app.setView('connections')}
			>
				<span class="dot {statusTone}"></span>
				<span class="text-xs text-secondary truncate">{statusLabel}</span>
			</button>
			<button
				class="btn-icon ghost h-sm"
				aria-label="Theme: {themeTitle(app.settings.theme)}. Switch to the next theme"
				title="Theme: {themeTitle(app.settings.theme)}"
				onclick={() => void app.nextTheme()}
			>
				<Icon icon={luPalette} />
			</button>
			<button
				class="btn-icon ghost h-sm"
				aria-label="Toggle light and dark"
				onclick={() => void app.toggleMode()}
			>
				<Icon icon={app.settings.mode === 'dark' ? luSun : luMoon} />
			</button>
			<button
				class="btn-icon ghost h-sm"
				aria-label="Toggle roster"
				onclick={() => (app.leftOpen = !app.leftOpen)}
			>
				<Icon icon={luPanelLeft} />
			</button>
			{#if app.view === 'chat'}
				<button
					class="btn-icon ghost h-sm"
					aria-label="Toggle inspector"
					onclick={() => (app.rightOpen = !app.rightOpen)}
				>
					<Icon icon={luPanelRight} />
				</button>
			{/if}
		</div>
	</header>

	<main class="app-main min0 hmin0">
		<aside class="sidebar-left bg-panel br-sub scroll-thin" class:display-none={!app.leftOpen}>
			<RosterSidebar />
		</aside>

		<section class="main-section column min0">
			{#if !app.ready}
				<div class="box grow ycenter xcenter pad-xl">
					<p class="text-body text-secondary">{app.bootError ?? 'Starting…'}</p>
				</div>
			{:else if app.view === 'chat'}
				<ChatView />
			{:else if app.view === 'characters'}
				<CharactersView />
			{:else if app.view === 'personas'}
				<PersonasView />
			{:else if app.view === 'presets'}
				<PresetsView />
			{:else if app.view === 'settings'}
				<SettingsView />
			{:else}
				<ConnectionsView />
			{/if}
		</section>

		<aside
			class="sidebar-right bg-panel bl-sub scroll-thin"
			class:display-none={!app.rightOpen || app.view !== 'chat'}
		>
			<InspectorSidebar />
		</aside>
	</main>
</div>

<CommandPalette />

<Notices />
