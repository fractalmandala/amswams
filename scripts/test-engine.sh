#!/bin/sh
# Compile the GUI-free Swift engine + tests into a scratch dir and run.
set -e
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/amswams-enginetest"
mkdir -p "$OUT"
swiftc -O -o "$OUT/enginetest" Tests/Engine/main.swift Sources/Engine/*.swift Sources/Bridge/BridgeMessage.swift
"$OUT/enginetest"
rm -rf "$OUT"
