<script lang="ts">
	interface Props {
		label: string;
		value: string;
		rows?: number;
		placeholder?: string;
		hint?: string;
		error?: string;
	}

	let { label, value = $bindable(''), rows = 4, placeholder, hint, error }: Props = $props();

	const uid = $props.id();
</script>

<label class="box gap-sm">
	<span class="text-sm weight-500">{label}</span>
	<span class="field border mincurved bg-input pad-xs" class:is-invalid={!!error}>
		<textarea
			class="input wfull no-resize"
			{rows}
			{placeholder}
			bind:value
			aria-invalid={error ? 'true' : undefined}
			aria-describedby={error ? `${uid}-error` : undefined}
		></textarea>
	</span>
	{#if error}
		<span id="{uid}-error" class="text-sm text-danger">{error}</span>
	{:else if hint}
		<span class="text-xs text-muted">{hint}</span>
	{/if}
</label>
