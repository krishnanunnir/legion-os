#!/bin/bash
# Installs packages declared in apps/packages.list using pacman --needed.
# Run on real TB320FC hardware during Slot B setup (or inside an image build).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_LIST="$REPO_ROOT/apps/packages.list"

if [ ! -f "$PKG_LIST" ]; then
  echo "[packages] Missing $PKG_LIST" >&2
  exit 1
fi

RAW_PKGS=$(sed 's/#.*//' "$PKG_LIST" | tr -s '[:space:]' '\n' | awk 'NF')
PKGS=()
while IFS= read -r pkg; do
  [ -n "$pkg" ] && PKGS+=("$pkg")
done <<<"$RAW_PKGS"
if [ "${#PKGS[@]}" -eq 0 ]; then
  echo "[packages] No packages found in $PKG_LIST"
  exit 0
fi

echo "[packages] Installing ${#PKGS[@]} packages from apps/packages.list..."
if [ "$(id -u)" -eq 0 ]; then
  pacman -S --needed --noconfirm "${PKGS[@]}"
else
  sudo pacman -S --needed "${PKGS[@]}"
fi
echo "[packages] Done."
