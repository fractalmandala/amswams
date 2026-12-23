import { marked } from 'marked';
import DOMPurify from 'dompurify';

marked.setOptions({ gfm: true, breaks: true });

/**
 * Renders message text to sanitized HTML for `.prose-content`.
 * Raw HTML in a model reply is stripped rather than trusted — the output goes through DOMPurify
 * with no tag or attribute allowlist beyond its defaults.
 */
export function renderMarkdown(source: string): string {
	if (!source) return '';
	const html = marked.parse(source, { async: false });
	const safe = DOMPurify.sanitize(html, { USE_PROFILES: { html: true } });
	// Fractalstyler paints `em` inside .prose-content as an inline code chip. Roleplay prose marks
	// action beats and emphasis with *asterisks*, which has to read as emphasis, so it renders as
	// an italic element instead.
	return safe.replace(/<\/?em>/g, (tag) => (tag === '<em>' ? '<i>' : '</i>'));
}

/** Plain-text preview for roster rows and chat summaries. */
export function plainPreview(source: string, limit = 120): string {
	const text = source
		.replace(/```[\s\S]*?```/g, ' ')
		.replace(/[#>*_`~\-]+/g, ' ')
		.replace(/\s+/g, ' ')
		.trim();
	return text.length > limit ? `${text.slice(0, limit)}…` : text;
}
