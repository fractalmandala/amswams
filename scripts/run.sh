#!/usr/bin/env bash
# One command for the live dev app: dev servers (if needed), build, launch.
# Safe to run from any directory. Bash 3.2-safe.
set -euo pipefail

self="${BASH_SOURCE[0]:-$0}"
ROOT="$(cd "$(dirname "$self")/.." && pwd)"
cd "$ROOT"

usage() {
  cat <<'USAGE'
Usage: scripts/run.sh [--release] [--no-launch]

  --release    Build the bundled UI, then a Release app (no Vite)
  --no-launch  Build only; do not start Vite, and do not quit or open the app
USAGE
}

CONFIG=Debug
LAUNCH=1
for arg in "$@"; do
  case "$arg" in
    --release) CONFIG=Release ;;
    --no-launch) LAUNCH=0 ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo "unknown option: $arg" >&2
      usage >&2
      exit 2
      ;;
  esac
done

VITE_PORT=5199
DEVHOST_PORT=5200
APP="$ROOT/build/DerivedData/Build/Products/${CONFIG}/Amswams.app"
APP_BIN="$APP/Contents/MacOS/Amswams"
HOST_BIN="$ROOT/build/devhost/amswams-devhost"

app_pids() {
  local pid cmd
  while read -r pid; do
    [ -z "${pid:-}" ] && continue
    cmd=$(ps -p "$pid" -o command= 2>/dev/null || true)
    if [ "$cmd" = "$APP_BIN" ]; then
      printf '%s\n' "$pid"
    fi
  done < <(pgrep -f "$APP_BIN" 2>/dev/null || true)
}

host_pids() {
  {
    listen_pids "$DEVHOST_PORT"
    pgrep -f "amswams-devhost" 2>/dev/null || true
  } | sort -u
}

quit_pids() {
  local pid
  for pid in "$@"; do
    [ -z "${pid:-}" ] && continue
    kill "$pid" 2>/dev/null || true
  done
  local i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    local remaining=0
    for pid in "$@"; do
      if ps -p "$pid" >/dev/null 2>&1; then
        remaining=1
        break
      fi
    done
    [ "$remaining" -eq 0 ] && return 0
    sleep 0.2
  done
  for pid in "$@"; do
    if ps -p "$pid" >/dev/null 2>&1; then
      echo "process $pid did not exit after SIGTERM" >&2
      exit 1
    fi
  done
}

LOG=/tmp/amswams-dev.log
VITE_URL="http://localhost:$VITE_PORT"

listen_pids() {
  lsof -nP -iTCP:"$1" -sTCP:LISTEN -t 2>/dev/null | sort -u || true
}

VITE_STARTED=0
VITE_STARTER_PID=""
VITE_PID=""

ensure_vite() {
  local existing
  existing=$(listen_pids "$VITE_PORT" | tr '\n' ' ')
  existing=${existing% }
  if [ -n "$existing" ]; then
    VITE_PID=${existing%% *}
    echo "[run] reusing Vite already on $VITE_URL (pid $VITE_PID)"
    return 0
  fi

  : > "$LOG"
  echo "[run] starting pnpm --dir ui dev (log $LOG)"
  nohup pnpm --dir ui dev >> "$LOG" 2>&1 &
  VITE_STARTER_PID=$!
  VITE_STARTED=1
  echo "[run] dev server pid $VITE_STARTER_PID"

  local i
  for i in $(seq 1 60); do
    if curl -s -o /dev/null --max-time 1 "$VITE_URL/" 2>/dev/null; then
      VITE_PID=$(listen_pids "$VITE_PORT" | head -n 1)
      [ -z "$VITE_PID" ] && VITE_PID=$VITE_STARTER_PID
      echo "[run] Vite is up on $VITE_URL (pid $VITE_PID)"
      return 0
    fi
    if ! ps -p "$VITE_STARTER_PID" >/dev/null 2>&1; then
      echo "[run] dev server (pid $VITE_STARTER_PID) exited before $VITE_URL was ready. See $LOG" >&2
      exit 1
    fi
    sleep 0.5
  done
  echo "[run] timed out after 30s waiting for $VITE_URL. See $LOG" >&2
  exit 1
}

if [ "$CONFIG" = Release ]; then
  echo "[run] pnpm --dir ui build"
  pnpm --dir ui build
fi

if [ "$CONFIG" = Debug ] && [ "$LAUNCH" -eq 1 ]; then
  ensure_vite
fi

echo "[run] xcodegen generate"
xcodegen generate

echo "[run] xcodebuild $CONFIG"
xcodebuild -project amswams.xcodeproj -scheme amswams \
  -configuration "$CONFIG" -derivedDataPath build/DerivedData build \
  -quiet

host_before=$(stat -f %m "$HOST_BIN" 2>/dev/null || echo 0)
echo "[run] scripts/devhost.sh --build-only"
scripts/devhost.sh --build-only
host_after=$(stat -f %m "$HOST_BIN" 2>/dev/null || echo 0)
if [ "$host_after" != "$host_before" ]; then
  echo "[run] devhost was rebuilt"
fi

if [ "$LAUNCH" -eq 0 ]; then
  echo "[run] --no-launch: $APP"
  exit 0
fi

running_app=$(app_pids | tr '\n' ' ')
running_app=${running_app% }
if [ -n "$running_app" ]; then
  echo "[run] quitting running Amswams: $running_app"
  # shellcheck disable=SC2086
  quit_pids $running_app
fi

running_host=$(host_pids | tr '\n' ' ')
running_host=${running_host% }
if [ -n "$running_host" ]; then
  echo "[run] restarting devhost: $running_host"
  # shellcheck disable=SC2086
  quit_pids $running_host
  mkdir -p "$ROOT/build/devhost"
  scripts/devhost.sh >>"$ROOT/build/devhost/devhost.log" 2>&1 &
fi

echo "[run] open -g $APP"
AMSWAMS_UI_DEV_SERVER="$VITE_URL" open -g "$APP"

new_pid=""
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  new_pid=$(app_pids | head -n 1)
  if [ -n "$new_pid" ]; then
    break
  fi
  sleep 0.2
done

if [ -z "$new_pid" ]; then
  echo "[run] launched, but no PID found for $APP_BIN" >&2
  exit 1
fi

echo "[run] Amswams pid $new_pid"
if [ -n "$VITE_PID" ]; then
  echo "[run] Vite: $VITE_URL (pid $VITE_PID)"
  if [ "$VITE_STARTED" -eq 1 ]; then
    if [ -n "$VITE_STARTER_PID" ] && [ "$VITE_STARTER_PID" != "$VITE_PID" ]; then
      echo "[run] Stop dev server: kill $VITE_STARTER_PID $VITE_PID"
    else
      echo "[run] Stop dev server: kill $VITE_PID"
    fi
  else
    echo "[run] Reused an already-running dev server; stop with: kill $VITE_PID"
  fi
fi
