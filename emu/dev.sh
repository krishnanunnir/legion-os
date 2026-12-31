#!/bin/bash
# Boots the ARM64 VNC sandbox (540x864 portrait, fits MacBook screen) with this repo bind-mounted at /workspace.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAME="omamobile-legion-emu"

if ! docker image inspect omamobile-emu:latest >/dev/null 2>&1; then
  echo "[emu] Image omamobile-emu:latest not found. Build it first:"
  echo "  1. Download http://os.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz"
  echo "  2. docker import --platform linux/arm64 ArchLinuxARM-aarch64-latest.tar.gz omamobile-alarm-base:latest"
  echo "  3. docker build --platform linux/arm64 -t omamobile-emu:latest $REPO_ROOT/emu"
  exit 1
fi

mkdir -p "$REPO_ROOT/emu/shots"
docker rm -f "$NAME" >/dev/null 2>&1 || true

docker run -d --name "$NAME" --platform linux/arm64 \
  -p 127.0.0.1:5900:5900 \
  -v "$REPO_ROOT:/workspace" \
  -v "$REPO_ROOT/emu/shots:/shots" \
  -e EMU_W="540" -e EMU_H="864" -e EMU_SCALE="1.0" \
  omamobile-emu:latest >/dev/null

echo "[emu] Waiting for Wayland + VNC..."
sleep 5
"$REPO_ROOT/emu/reload.sh"
echo "[emu] Live! Connect with: open vnc://:oma@127.0.0.1:5900"
