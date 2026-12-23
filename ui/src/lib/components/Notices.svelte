<script lang="ts">
	import { Icon } from '@fractaldesign/icons';
	import { luCircleAlert, luInfo, luTriangleAlert, luX } from '@fractaldesign/icons/lucide';
	import { app, type NoticeLevel } from '$lib/state/app.svelte';

	const tone: Record<NoticeLevel, 'info' | 'warning' | 'danger'> = {
		info: 'info',
		warning: 'warning',
		error: 'danger'
	};

	const glyph = {
		info: luInfo,
		warning: luTriangleAlert,
		error: luCircleAlert
	};
</script>

{#if app.notices.length > 0}
	<div class="layer at-bottom-end z-toast box gap-sm clamp-md" role="status" aria-live="polite">
		{#each app.notices as notice (notice.id)}
			<div
				class="banner msg {tone[notice.level]} h-md mincurved row ycenter gap-sm shad-lg anim-fade-in"
			>
				<Icon icon={glyph[notice.level]} />
				<span class="text-body-sm grow min0">{notice.message}</span>
				<button
					class="btn-icon ghost fit-icon"
					aria-label="Dismiss notice"
					onclick={() => app.dismissNotice(notice.id)}
				>
					<Icon icon={luX} />
				</button>
			</div>
		{/each}
	</div>
{/if}
