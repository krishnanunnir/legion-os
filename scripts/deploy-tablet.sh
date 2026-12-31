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

echo "[deploy] Applying layer and safely reloading shell on $TARGET ..."
ssh "$TARGET" "bash ~/legion-os/scripts/apply.sh ${APPLY_FLAGS[*]:-}" && \
ssh "$TARGET" '
  set -euo pipefail
  # Never kill Quickshell while the tablet is screen-locked (would strand session failsafe).
  if command -v omarchy-shell >/dev/null 2>&1 && omarchy-shell lock isLocked 2>/dev/null | grep -qi true; then
    echo "[deploy] Tablet is currently locked — skipping live Quickshell restart. Unlock and run omarchy-restart-shell."
    exit 0
  fi
  if systemctl --user is-active --quiet omarchy-shell.service 2>/dev/null; then
    systemctl --user restart omarchy-shell.service
  elif command -v omarchy-restart-shell >/dev/null 2>&1; then
    omarchy-restart-shell
  else
    pkill -x quickshell 2>/dev/null || true
    sleep 0.5
    BG=$(readlink -f "$HOME/.local/state/omarchy/current/background" 2>/dev/null || true)
    nohup env OMARCHY_STARTUP_BACKGROUND="$BG" quickshell -n -p /usr/share/omarchy/shell >/tmp/quickshell.log 2>&1 </dev/null &
  fi
'
echo "[deploy] Done!"
