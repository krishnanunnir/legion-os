#!/bin/bash
# Syncs this repo to your real TB320FC tablet (Slot B) over SSH and reloads Quickshell.
# Usage: ./scripts/deploy-tablet.sh oma@192.168.1.50
set -euo pipefail

TARGET="${1:-}"
if [ -z "$TARGET" ]; then
  echo "Usage: $0 <user@tablet-ip>"
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
echo "[deploy] Syncing $REPO_ROOT -> $TARGET:~/legion-os ..."
rsync -avz --delete \
  --exclude='.git' \
  --exclude='.local' \
  --exclude='emu/*.tar.gz' \
  --exclude='emu/shots' \
  --exclude='device/asphalt/upstream-kernel' \
  --exclude='device/asphalt/out' \
  --exclude='device/asphalt/blobs' \
  "$REPO_ROOT/" "$TARGET:~/legion-os/"

echo "[deploy] Applying layer and reloading shell on $TARGET ..."
ssh "$TARGET" 'bash ~/legion-os/scripts/apply.sh && (pkill -x quickshell || true)'
echo "[deploy] Done!"
