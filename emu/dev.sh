#!/bin/bash
# Boots the ARM64 VNC sandbox (540x864 portrait by default, or pass --landscape)
# with this repo bind-mounted live at /workspace.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAME="omamobile-legion-emu"
EMU_W="540"
EMU_H="864"
EMU_SCALE="1.0"
HIDPI=0
for arg in "$@"; do
  case "$arg" in
    --landscape) EMU_W="864"; EMU_H="540" ;;
    --portrait)  EMU_W="540"; EMU_H="864" ;;
    --hidpi)     HIDPI=1 ;;
    *) echo "Usage: $0 [--portrait|--landscape] [--hidpi]" >&2; exit 2 ;;
  esac
done
if [ "$HIDPI" -eq 1 ]; then
  EMU_W=$((EMU_W * 2))
  EMU_H=$((EMU_H * 2))
  EMU_SCALE="2.0"
fi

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
  -e EMU_W="$EMU_W" -e EMU_H="$EMU_H" -e EMU_SCALE="$EMU_SCALE" \
  omamobile-emu:latest >/dev/null

echo "[emu] Waiting for Wayland compositor (${EMU_W}x${EMU_H})..."
READY=0
for _ in $(seq 1 60); do
  if docker exec "$NAME" bash -c 'ls /run/user/1000/wayland-[0-9]* >/dev/null 2>&1' 2>/dev/null; then
    READY=1
    break
  fi
  sleep 0.5
done
if [ "$READY" -ne 1 ]; then
  echo "[emu] ERROR: Wayland compositor did not become ready within 30s. Check: docker logs $NAME" >&2
  exit 1
fi

"$REPO_ROOT/emu/reload.sh" --reset-configs
echo "[emu] Live! Connect with: open vnc://:oma@127.0.0.1:5900"
