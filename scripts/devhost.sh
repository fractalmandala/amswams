#!/bin/sh
set -e
cd "$(dirname "$0")/.."
OUT=build/devhost
BIN="$OUT/amswams-devhost"
SRC="Sources/DevHost/*.swift Sources/Bridge/BridgeMessage.swift Sources/Bridge/EventBatcher.swift Sources/Bridge/BridgeDispatcher.swift Sources/Bridge/DataSchemeHandler.swift Sources/Engine/*.swift Sources/Features/*.swift"
mkdir -p "$OUT"
# shellcheck disable=SC2086
if [ ! -x "$BIN" ] || [ -n "$(find $SRC -newer "$BIN" 2>/dev/null | head -1)" ]; then
  echo "[devhost] building…" >&2
  # shellcheck disable=SC2086
  swiftc -Onone -g -module-name amswams_devhost -o "$BIN" $SRC
fi
[ "${1:-}" = "--build-only" ] && exit 0
exec "$BIN"
