<script lang="ts">
	interface Props {
		label: string;
		checked: boolean;
		hint?: string;
	}

	let { label, checked = $bindable(false), hint }: Props = $props();
</script>

<label class="box gap-xs">
	<span class="row ycenter gap-sm">
		<span class="switch-box"><input type="checkbox" role="switch" bind:checked /></span>
		<span class="text-body-sm">{label}</span>
	</span>
	{#if hint}
		<span class="text-xs text-muted">{hint}</span>
	{/if}
</label>
