<script lang="ts">
	import { Icon } from '@fractaldesign/icons';
	import { luChevronDown } from '@fractaldesign/icons/lucide';

	interface Props {
		label: string;
		value: string;
		options: Array<{ value: string; label: string }>;
		hint?: string;
		onchange?: (value: string) => void;
	}

	let { label, value, options, hint, onchange }: Props = $props();
</script>

<label class="box gap-sm">
	<span class="text-sm weight-500">{label}</span>
	<span class="select-wrap relative row ycenter h-bs mincurved border bg-input">
		<select
			class="select wfull hfull"
			{value}
			onchange={(event) => onchange?.(event.currentTarget.value)}
		>
			{#each options as option (option.value)}
				<option value={option.value}>{option.label}</option>
			{/each}
		</select>
		<span class="select-chevron"><Icon icon={luChevronDown} /></span>
	</span>
	{#if hint}
		<span class="text-xs text-muted">{hint}</span>
	{/if}
</label>
