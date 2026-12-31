#!/bin/bash
# Syncs this repo to your real TB320FC tablet (Slot B) over SSH and safely
# reloads Quickshell without stranding a locked session or leaving the tablet shell-less.
# Usage: ./scripts/deploy-tablet.sh oma@192.168.1.50 [--reset-configs]
set -euo pipefail

TARGET="${1:-}"
shift || true
APPLY_FLAGS=("$@")

if [ -z "$TARGET" ]; then
  echo "Usage: $0 <user@tablet-ip> [--reset-configs]" >&2
  exit 1
fi

for cmd in rsync ssh; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "[deploy] Missing required command: $cmd" >&2; exit 1; }
done

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
echo "[deploy] Checking SSH + rsync on $TARGET..."
ssh -o ConnectTimeout=8 "$TARGET" 'command -v rsync >/dev/null 2>&1 || { echo "Install rsync on tablet first (sudo pacman -S rsync)" >&2; exit 1; }'

echo "[deploy] Syncing $REPO_ROOT -> $TARGET:~/legion-os ..."
rsync -avz --delete \
  --exclude='.git' \
  --exclude='.local' \
  --exclude='emu/*.tar.gz' \
  --exclude='emu/shots' \
  --exclude='device/asphalt/upstream-kernel' \
  --exclude='device/asphalt/out' \
  --exclude='device/asphalt/blobs' \
  --exclude='device/asphalt/backups' \
  "$REPO_ROOT/" "$TARGET:~/legion-os/"

echo "[deploy] Applying layer on $TARGET ..."
REMOTE_APPLY="bash ~/legion-os/scripts/apply.sh"
if [ "${#APPLY_FLAGS[@]}" -gt 0 ]; then
  for flag in "${APPLY_FLAGS[@]}"; do
    REMOTE_APPLY+=" $(printf '%q' "$flag")"
  done
fi
ssh "$TARGET" "$REMOTE_APPLY"

echo "[deploy] Safely reloading shell on $TARGET ..."
ssh "$TARGET" '
  set -euo pipefail
  # Never kill Quickshell while the tablet is screen-locked (would strand session failsafe).
  # Fail CLOSED if lock status cannot be determined.
  check_locked() {
    local out=""
    if command -v omarchy-shell >/dev/null 2>&1; then
      out=$(omarchy-shell lock isLocked 2>/dev/null | tr -d "[:space:]" || true)
    fi
    if [ -z "$out" ] && command -v qs >/dev/null 2>&1; then
      out=$(qs ipc -p /usr/share/omarchy/shell call -- lock isLocked 2>/dev/null | tr -d "[:space:]" || true)
    fi
    case "$out" in
      true|TRUE|1)  echo "locked" ;;
      false|FALSE|0) echo "unlocked" ;;
      *)            echo "unknown" ;;
    esac
  }

  if pgrep -x quickshell >/dev/null 2>&1; then
    LOCK_STATE=$(check_locked)
    if [ "$LOCK_STATE" = "locked" ]; then
      echo "[deploy] Tablet is currently locked — skipping live Quickshell restart. Unlock and run omarchy-restart-shell."
      exit 0
    elif [ "$LOCK_STATE" = "unknown" ]; then
      echo "[deploy] Could not verify lock state (missing socat/IPC?) — failing closed. Unlock and run omarchy-restart-shell." >&2
      exit 0
    fi
  fi

  if command -v omarchy-restart-shell >/dev/null 2>&1; then
    omarchy-restart-shell
  elif systemctl --user is-active --quiet omarchy-shell.service 2>/dev/null; then
    systemctl --user restart omarchy-shell.service
  else
    echo "[deploy] omarchy-restart-shell not found; please restart Quickshell from the tablet session." >&2
    exit 1
  fi
'
echo "[deploy] Done!"
