#!/bin/bash
# Backs up and SHA-256 verifies the TB320FC factory `persist` partition (dual-speaker
# impedance calibration) into device/asphalt/backups/ BEFORE flashing Slot B.
# Usage:
#   sudo ./device/asphalt/backup-persist.sh            # Run on-device (root/adb shell)
#   ./device/asphalt/backup-persist.sh --from-adb      # Pull via rooted adb from Mac
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/backups"
mkdir -p "$DIR"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="$DIR/persist-tb320fc-${STAMP}.img"

if [ "${1:-}" = "--from-adb" ]; then
  command -v adb >/dev/null 2>&1 || { echo "adb not found" >&2; exit 1; }
  echo "[persist] Pulling /dev/block/by-name/persist over adb root..."
  adb shell 'su -c "dd if=/dev/block/by-name/persist bs=4M status=none"' >"$OUT"
else
  [ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo $0) or pass --from-adb" >&2; exit 1; }
  SRC=""
  for cand in /dev/disk/by-partlabel/persist /dev/block/by-name/persist; do
    [ -b "$cand" ] && { SRC="$cand"; break; }
  done
  [ -n "$SRC" ] || { echo "Could not locate persist block device." >&2; exit 1; }
  echo "[persist] Dumping $SRC -> $OUT..."
  dd if="$SRC" of="$OUT" bs=4M status=progress conv=fsync
fi

SIZE=$(wc -c <"$OUT")
if [ "$SIZE" -lt 1048576 ]; then
  echo "[persist] ERROR: Backup too small ($SIZE bytes) — aborting!" >&2
  rm -f "$OUT"
  exit 1
fi

if command -v sha256sum >/dev/null 2>&1; then
  sha256sum "$OUT" >"${OUT}.sha256"
else
  shasum -a 256 "$OUT" >"${OUT}.sha256"
fi
echo "[persist] Verified backup saved: $OUT ($SIZE bytes)"
cat "${OUT}.sha256"
echo "[persist] IMPORTANT: Copy $OUT and ${OUT}.sha256 to an off-device backup as well!"
