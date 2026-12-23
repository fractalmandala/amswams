<script lang="ts">
	import { Icon, type IconData } from '@fractaldesign/icons';
	import { channel } from '$lib/utils/channel';

	export interface MenuItem {
		label: string;
		icon: IconData;
		disabled?: boolean;
		/** A destructive item asks once: the first choice shows this text in its place. */
		confirm?: string;
		run: () => unknown;
	}

	interface Props {
		label: string;
		items: MenuItem[];
		at: { x: number; y: number };
		onclose: () => void;
	}

	let { label, items, at, onclose }: Props = $props();

	const uid = $props.id();
	// The system places a .floating box against an .anchor by name, so the pointer proxy and the menu
	// have to carry the same one. Each menu instance names its own, since two menus can overlap a frame.
	const anchor = `--pointer-${uid}`;

	let menu = $state<HTMLElement | null>(null);
	let armed = $state<string | null>(null);

	$effect(() => {
		if (menu && !menu.matches(':popover-open')) menu.showPopover();
	});

	function buttons(): HTMLButtonElement[] {
		return menu ? [...menu.querySelectorAll<HTMLButtonElement>('button:not(:disabled)')] : [];
	}

	function pick(item: MenuItem): void {
		if (item.confirm && armed !== item.label) {
			armed = item.label;
			return;
		}
		onclose();
		void item.run();
	}

	function onKeydown(event: KeyboardEvent): void {
		if (event.key === 'Escape') {
			event.preventDefault();
			onclose();
			return;
		}
		if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return;
		event.preventDefault();
		const list = buttons();
		if (!list.length) return;
		const index = list.indexOf(document.activeElement as HTMLButtonElement);
		const step = event.key === 'ArrowDown' ? 1 : -1;
		list[(index + step + list.length) % list.length].focus();
	}

	// The menu is a manual popover, so a press outside it is what puts it away.
	function outside(event: PointerEvent): void {
		if (menu && !menu.contains(event.target as Node)) onclose();
	}
</script>

<svelte:window onpointerdown={outside} />

<div class="at-pointer" use:channel={{ '--anchor': anchor, '--px': at.x, '--py': at.y }}></div>
<div
	popover="manual"
	role="menu"
	aria-label={label}
	class="floating at-bottom-start paneled box pad-xs pointer-menu z-modal anim-fade-in"
	bind:this={menu}
	use:channel={{ '--anchor': anchor, '--menu-x': at.x, '--menu-y': at.y }}
	onkeydown={onKeydown}
>
	{#each items as item (item.label)}
		<button
			class="item focus-ring"
			role="menuitem"
			disabled={item.disabled}
			class:text-danger={armed === item.label}
			onclick={() => pick(item)}
		>
			<Icon icon={item.icon} />
			<span class="text-sm grow">{armed === item.label ? item.confirm : item.label}</span>
		</button>
	{/each}
</div>
