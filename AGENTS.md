# AGENTS

name - amswams
description - A native macOS chat client for any OpenAI-compatible model server: characters, personas, per-character chats, streaming replies. AppKit shell + WKWebView, Svelte 5 interface styled with Fractalstyler.
type - macOS app (AppKit + WKWebView + Svelte 5 + Vite)
gitlink - https://github.com/fractalmandala/amswams

---

## What this app is

One window, two halves. A Swift host owns everything that touches the machine —
files, the keychain, networking, the window and its menus — and a Svelte interface
owns presentation and intent. They speak through a typed bridge contract, and both
sides typecheck against it.

The app is written from scratch. It has no relation to, and takes no dependency on,
any other roleplay-chat project: no shared code, names, assets, file formats or
terminology. Borrow an idea for structure; never copy an artifact.

## The rules

These are not preferences. Breaking one is a bug.

1. **API keys never leave the keychain.** Storage is `KeychainStore`, service
   `dev.fractaldesign.amswams`. Nothing across the bridge carries a key — the web
   side sees `hasKey` and a masked `keyHint`, and that is the whole of it. No key in
   an event, a log line, an error string, a fixture, or a reply.
2. **Build and run from the scripts, never from Xcode.** `bash scripts/run.sh` is the
   whole loop. Opening the generated `.xcodeproj` in Xcode is not a workflow here.
3. **`amswams.xcodeproj` is generated.** `project.yml` is the source of truth;
   `scripts/run.sh` regenerates the project on every run.
4. **The interface composes Fractalstyler, closed-world.** Classes come from the
   registry and nowhere else: no new class names, no scoped `<style>` blocks, no
   `style="…"` attributes, no raw hex (every colour resolves through a semantic
   token), no pixels beyond a 1–2px hairline, corners only through
   `var(--radius-*)`, icons from `@fractaldesign/icons`.
5. **App-specific styling goes in the app.** `ui/src/lib/styles/custom.css`, under a
   scope class, with a comment saying why each class exists. It never goes into the
   Fractalstyler package, and the linter is never silenced to make it pass.
6. **The bridge contract is the API.** Add an action to `bridge-schema/index.ts`,
   mirror it in `bridge-schema/bridge-schema.json`, register a handler in
   `Sources/Features`, and wire it in `HandlerRegistry`.
   `dispatcher.verifyAgainstBundledSchema()` fails loudly when the two drift.
7. **Verify visually, headlessly.** Drive the browser against the DevHost, or the real
   app through its own test paths. Never click through the user's running window.
8. **No push, no publish, no version bump unless asked.**

## Commands

| You want to… | Run |
|:---|:---|
| work on the app | `bash scripts/run.sh` |
| build without touching the running app | `bash scripts/run.sh --no-launch` |
| build the Release `.app` with bundled UI | `bash scripts/run.sh --release --no-launch` |
| produce an installable disk image | `bash scripts/package.sh` → `build/Amswams-<version>.dmg` |
| run the Swift engine tests | `sh scripts/test-engine.sh` |
| typecheck the interface | `pnpm --dir ui check` |
| check the styling contract | `pnpm --dir ui lint:style` |
| build the UI bundle alone | `pnpm --dir ui build` |
| run only the native side, for a browser loop | `bash scripts/devhost.sh` |

Debug the UI in a browser at `http://localhost:5199`: Vite starts the DevHost on
`127.0.0.1:5200` and proxies `/__host`, so the identical interface runs with no
native window. Point the host at another data dir with `AMSWAMS_DATA_DIR`.

## The four gates before you report done

All four must be green in the same turn, with their output read, not assumed:

```sh
sh scripts/test-engine.sh
pnpm --dir ui check
pnpm --dir ui lint:style
bash scripts/run.sh --no-launch
```

For anything visual, add a headless capture of each affected view in both modes and
at least one named palette, and read the screenshots.

## Layout

| Path | What it holds |
|:---|:---|
| `Sources/App` | `AppDelegate`: window, menus, appearance sync, view loading |
| `Sources/Bridge` | Scheme handlers, dispatcher, event batching, the router |
| `Sources/Engine` | Paths, store, keychain, card codec, OpenAI client, prompt builder, chat runner |
| `Sources/Features` | One handler per bridge action, plus `AppModel` |
| `Sources/DevHost` | Headless host: the same handlers over HTTP |
| `bridge-schema` | The typed contract both sides compile against, and its JSON mirror |
| `ui/src/lib/components` | One component per view and per shared surface |
| `ui/src/lib/state/app.svelte.ts` | The single store: view, settings, streams, notices |
| `ui/src/lib/bridge/client.ts` | The one place that crosses to native |
| `ui/src/lib/styles/custom.css` | The sanctioned extension layer |
| `Tests/Engine` | Engine tests as a standalone `swiftc` harness |

## How events cross

Native → web: the host calls `window.__amswams.receiveBatch(messages)`
(client.ts:107). In the browser loop the same function is fed by
`new EventSource('/__host/events')` (client.ts:116), which is why no code branches on
which host it is in. Web → native goes through the `bridge` script message handler, and
`BridgeRouter` fans results back out through `EventEmitter`.

Menu actions arrive as an `app.menuAction` event with `data.action`; the native menu
bar is the only owner of ⌘K and ⌘,.

## Known platform constraints

- **Deployment target is macOS 15.0**, Vite build target `safari18`.
- **CSS anchor positioning** — which `.floating` and `.at-pointer` rely on — is
  WebKit-on-macOS-26 only. The pointer menus carry an app-scoped fallback in
  `custom.css` behind `@supports not (position-area: top)`; it is untested on 15.
- **WebKit's own context menu cannot be curated from native code.** On macOS no view in
  the `WKWebView` chain overrides `menuForEvent:`, `WKUIDelegate` has no context-menu
  method, and no public header mentions context menus at all. App commands on a
  right-click therefore live in `ContextMenu.svelte`, in the page. Do not re-open this.
- **View transitions swallow pointer events** for ~600ms after a view change, so a
  headless check that clicks right after switching views must wait for the transition
  class to clear and for the target to hit-test, not just for the DOM to appear.
- The app stays on **published Fractalstyler 2.2.1** and the workarounds that implies
  until a fixed release ships.

## Knowledge

- Styling system and its registry: `/Users/amrit/fractaldesign/packages/fractalstyler`
  (`registry.md` is the class API, `docs/` the reasoning).
- Swift host patterns: `/Users/amrit/.fdesign/skills/swift-scaffold`,
  `/Users/amrit/.fdesign/skills/swiftui-performance`.
