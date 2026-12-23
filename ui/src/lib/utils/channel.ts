/**
 * Writes Fractalstyler component channels (`--value`, `--from`, `--ix`, …) from JavaScript.
 * The system expects these to be owned by the component's logic rather than by markup, so the
 * property is set imperatively instead of through a `style` attribute.
 */
export function channel(node: HTMLElement, params: Record<string, string | number>) {
	const apply = (next: Record<string, string | number>) => {
		for (const [name, value] of Object.entries(next)) {
			node.style.setProperty(name, String(value));
		}
	};
	apply(params);
	return { update: apply };
}
