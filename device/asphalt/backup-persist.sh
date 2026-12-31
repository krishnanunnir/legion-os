#!/bin/bash
# Backs up and SHA-256 verifies the TB320FC factory `persist` partition (dual-speaker
# impedance calibration) into device/asphalt/backups/ BEFORE flashing Slot B.
# Usage:
#   sudo ./device/asphalt/backup-persist.sh            # Run on-device (root)
#   ./device/asphalt/backup-persist.sh --from-adb      # Pull via rooted adb from Mac/Linux
set -euo pipefail

MODE="local"
case "${1:-}" in
  "") MODE="local" ;;
  --from-adb) MODE="adb" ;;
  *) echo "Usage: $0 [--from-adb]" >&2; exit 2 ;;
esac
[ "$#" -le 1 ] || { echo "Usage: $0 [--from-adb]" >&2; exit 2; }

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/backups"
mkdir -p "$DIR"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="$DIR/persist-tb320fc-${STAMP}.img"
n=1
while [ -e "$OUT" ]; do
  OUT="$DIR/persist-tb320fc-${STAMP}-${n}.img"
  n=$((n + 1))
done
TMP="${OUT}.tmp.$$"

cleanup() {
  rm -f "$TMP" 2>/dev/null || true
}
trap cleanup EXIT

hash_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

EXPECTED_SIZE=""
EXPECTED_SHA=""

if [ "$MODE" = "adb" ]; then
  command -v adb >/dev/null 2>&1 || { echo "adb not found" >&2; exit 1; }
  echo "[persist] Reading source metadata + pulling /dev/block/by-name/persist over adb exec-out (binary-safe)..."
  EXPECTED_SIZE=$(adb exec-out 'su -c "blockdev --getsize64 /dev/block/by-name/persist"' 2>/dev/null | tr -dc '0-9' || true)
  EXPECTED_SHA=$(adb exec-out 'su -c "sha256sum /dev/block/by-name/persist"' 2>/dev/null | awk '{print $1}' | tr -dc '0-9a-fA-F' || true)
  adb exec-out 'su -c "dd if=/dev/block/by-name/persist bs=4194304 2>/dev/null"' >"$TMP"
else
  [ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo $0) or pass --from-adb" >&2; exit 1; }
  SRC=""
  for cand in /dev/disk/by-partlabel/persist /dev/block/by-name/persist; do
    [ -b "$cand" ] && { SRC="$cand"; break; }
  done
  [ -n "$SRC" ] || { echo "Could not locate persist block device." >&2; exit 1; }
  EXPECTED_SIZE=$(blockdev --getsize64 "$SRC" 2>/dev/null || true)
  EXPECTED_SHA=$(hash_file "$SRC" 2>/dev/null || true)
  echo "[persist] Dumping $SRC -> $OUT..."
  dd if="$SRC" of="$TMP" bs=4194304 conv=fsync
fi

SIZE=$(wc -c <"$TMP" | tr -d '[:space:]')
if [ -z "$SIZE" ] || [ "$SIZE" -lt 1048576 ]; then
  echo "[persist] ERROR: Backup too small (${SIZE:-0} bytes) — aborting!" >&2
  exit 1
fi
if [ -n "$EXPECTED_SIZE" ] && [ "$SIZE" -ne "$EXPECTED_SIZE" ]; then
  echo "[persist] ERROR: Size mismatch! Local=$SIZE bytes vs device=$EXPECTED_SIZE bytes — aborting!" >&2
  exit 1
fi

LOCAL_SHA=$(hash_file "$TMP")
if [ -n "$EXPECTED_SHA" ] && [ "$LOCAL_SHA" != "$EXPECTED_SHA" ]; then
  echo "[persist] ERROR: SHA-256 mismatch! Local=$LOCAL_SHA vs device=$EXPECTED_SHA — aborting!" >&2
  exit 1
fi

mv "$TMP" "$OUT"
printf '%s  %s\n' "$LOCAL_SHA" "$(basename "$OUT")" >"${OUT}.sha256"
echo "[persist] Verified backup saved: $OUT ($SIZE bytes)"
cat "${OUT}.sha256"
if [ -z "$EXPECTED_SHA" ]; then
  echo "[persist] Note: device-side sha256sum was unavailable; size & local checksum recorded."
fi
echo "[persist] IMPORTANT: Copy $OUT and ${OUT}.sha256 to an off-device backup as well!"
