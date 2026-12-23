# Amswams

name - amswams
description - A native macOS chat client for any OpenAI-compatible model server: characters, personas, per-character chats, streaming replies.
type - macOS app (AppKit + WKWebView + Svelte 5)
gitlink - https://github.com/fractalmandala/amswams

A native macOS app for chatting with any OpenAI-compatible model server. You write characters and
personas, keep several chats per character, and stream replies from a local or remote endpoint.
The shell is AppKit with a WKWebView; the interface is Svelte 5 styled with Fractalstyler.

## Requirements

- macOS 15 or newer
- Xcode (for `xcodebuild` and the Swift toolchain)
- XcodeGen — `brew install xcodegen`
- Node 20.19 or newer (Vite 8 also accepts 22.12 and later) and pnpm — `brew install node pnpm`

Install the UI dependencies once:

```sh
pnpm --dir ui install
```

## Run the dev app

```sh
bash scripts/run.sh
```

This one command does everything:

1. Starts the Vite dev server on `http://localhost:5199` if nothing is listening there.
   Vite also starts the Swift DevHost on `127.0.0.1:5200`.
2. Regenerates `amswams.xcodeproj` with XcodeGen.
3. Builds the Debug app and the DevHost.
4. Quits any running Amswams and relaunches it against the dev server.

The script prints the app process id and how to stop the dev server.

Options:

| Option | Effect |
| --- | --- |
| `bash scripts/run.sh --release` | Builds the bundled UI and a Release app. No dev server. |
| `bash scripts/run.sh --no-launch` | Builds only. Does not start Vite, quit, or open the app. |

Edit files under `ui/src` and the app window hot-reloads. Edit Swift under `Sources` and run the
script again.

You can also open `http://localhost:5199` in a browser to drive the same interface against the
DevHost, with no native window.

## Build the .app

```sh
bash scripts/run.sh --release --no-launch
```

The app lands at:

```
build/DerivedData/Build/Products/Release/Amswams.app
```

That bundle is self-contained. Copy it anywhere and open it; it needs no dev server.

## Build the .dmg

```sh
bash scripts/package.sh
```

This builds the Release app, then writes a disk image with the app and an `Applications` shortcut:

```
build/Amswams-0.1.0.dmg
```

The version in the file name comes from the app's `Info.plist`.

To install: open the disk image and drag Amswams into Applications.

The app is signed ad hoc and is not notarized. On a Mac that received the disk image by download,
the first launch needs a right-click and **Open**, or:

```sh
xattr -dr com.apple.quarantine /Applications/Amswams.app
```

## Where your data lives

- Characters, personas, presets, chats and connection profiles:
  `~/Library/Application Support/Amswams`. Set `AMSWAMS_DATA_DIR` to use another folder.
- API keys: the macOS keychain, service `dev.fractaldesign.amswams`. A key never reaches the
  interface. The app only reports whether a key exists and a masked hint.

## Checks

```sh
sh scripts/test-engine.sh     # Swift engine tests
pnpm --dir ui check           # Svelte and TypeScript check
pnpm --dir ui lint:style      # Fractalstyler styling contract
pnpm --dir ui build           # Build the bundled UI
```

## Layout

| Path | What it holds |
| --- | --- |
| `Sources/App` | AppKit shell, window and panels |
| `Sources/Bridge` | Bridge protocol between the native host and the web view |
| `Sources/Engine` | Storage, keychain, OpenAI client, prompt builder, chat runner |
| `Sources/Features` | One handler per bridge action |
| `Sources/Resources` | Asset catalog and the bundled UI |
| `bridge-schema` | The typed contract shared by Swift and Svelte |
| `ui` | Svelte 5 interface |
| `scripts` | `run.sh`, `devhost.sh`, `package.sh`, `test-engine.sh` |

## Conventions

`AGENTS.md` carries the working rules for this repository: what is allowed to cross the
bridge, where styling belongs, and the checks that must be green before a change is
called done.

## License

MIT — see [LICENSE](LICENSE).
