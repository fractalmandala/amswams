import { svelte } from '@sveltejs/vite-plugin-svelte';
import { spawn, type ChildProcess } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { defineConfig, type Plugin } from 'vite';

const DEVHOST_PORT = process.env.AMSWAMS_DEVHOST_PORT ?? '5200';
const DEVHOST = `http://127.0.0.1:${DEVHOST_PORT}`;

async function hostUp(): Promise<boolean> {
	try {
		const res = await fetch(`${DEVHOST}/__host/ping`, { signal: AbortSignal.timeout(800) });
		if (!res.ok) return false;
		const body = (await res.json()) as { app?: string };
		return body.app === 'amswams';
	} catch {
		return false;
	}
}

function devHost(): Plugin {
	let child: ChildProcess | null = null;
	const stop = () => {
		if (child && !child.killed) {
			try {
				child.kill('SIGTERM');
			} catch {}
		}
		child = null;
	};
	return {
		name: 'amswams-devhost',
		apply: 'serve',
		async configureServer(server) {
			if (process.env.AMSWAMS_DEVHOST === 'off') return;
			if (await hostUp()) return;
			const script = fileURLToPath(new URL('../scripts/devhost.sh', import.meta.url));
			child = spawn('sh', [script], { stdio: ['ignore', 'inherit', 'inherit'], env: process.env });
			server.httpServer?.once('close', stop);
			process.once('exit', stop);
			for (let i = 0; i < 240 && child && !(await hostUp()); i++) {
				await new Promise((r) => setTimeout(r, 500));
			}
		}
	};
}

const fromHere = (rel: string) => fileURLToPath(new URL(rel, import.meta.url));

export default defineConfig({
	plugins: [svelte(), devHost()],
	base: './',
	resolve: {
		alias: [
			{ find: /^\$schema$/, replacement: fromHere('../bridge-schema/index.ts') },
			{ find: /^\$lib$/, replacement: fromHere('./src/lib') },
			{ find: /^\$lib\//, replacement: fromHere('./src/lib/') }
		],
		dedupe: ['svelte']
	},
	server: {
		port: 5199,
		strictPort: true,
		host: 'localhost',
		fs: {
			allow: ['..']
		},
		proxy: {
			'/__host': { target: DEVHOST }
		}
	},
	build: {
		outDir: '../Sources/Resources/ui',
		emptyOutDir: true,
		target: 'safari18'
	}
});
