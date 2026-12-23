<script lang="ts">
	interface Props {
		label: string;
		value: string | number;
		type?: 'text' | 'url' | 'password' | 'number';
		placeholder?: string;
		hint?: string;
		error?: string;
		min?: number;
		max?: number;
		step?: number;
	}

	let {
		label,
		value = $bindable(''),
		type = 'text',
		placeholder,
		hint,
		error,
		min,
		max,
		step
	}: Props = $props();

	const uid = $props.id();
</script>

<label class="box gap-sm">
	<span class="text-sm weight-500">{label}</span>
	<span class="field border mincurved bg-input h-bs" class:is-invalid={!!error}>
		<input
			class="input wfull hfull"
			{type}
			{placeholder}
			{min}
			{max}
			{step}
			bind:value
			aria-invalid={error ? 'true' : undefined}
			aria-describedby={error ? `${uid}-error` : undefined}
		/>
	</span>
	{#if error}
		<span id="{uid}-error" class="text-sm text-danger">{error}</span>
	{:else if hint}
		<span class="text-xs text-muted">{hint}</span>
	{/if}
</label>
