#!/bin/bash
# Switches TB320FC (1600x2560 DFPS) refresh rate between 60 / 90 / 120 / 144 Hz
# for battery savings vs ultra-smooth scrolling. Works on Hyprland and Niri.
# Usage: ./device/asphalt/asphalt-refresh.sh [60|90|120|144|status]
set -euo pipefail

RATE="${1:-status}"
SCALE="${ASPHALT_SCALE:-3}"

if [ "$RATE" = "status" ]; then
  if command -v hyprctl >/dev/null 2>&1 && [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    hyprctl monitors -j | jq -r '.[] | "\(.name): \(.width)x\(.height)@\(.refreshRate)Hz scale=\(.scale)"'
  elif command -v niri >/dev/null 2>&1 && [ -n "${NIRI_SOCKET:-}" ]; then
    niri msg outputs
  else
    echo "No active Hyprland/Niri session detected."
  fi
  exit 0
fi

case "$RATE" in
  60|90|120|144) ;;
  *) echo "Usage: $0 [60|90|120|144|status]" >&2; exit 2 ;;
esac

if command -v hyprctl >/dev/null 2>&1 && [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
  OUT=$(hyprctl monitors -j | jq -r '.[0].name')
  hyprctl keyword monitor "${OUT},1600x2560@${RATE},auto,${SCALE}"
  echo "[refresh] Set Hyprland ${OUT} -> 1600x2560@${RATE}Hz (scale ${SCALE})"
elif command -v niri >/dev/null 2>&1 && [ -n "${NIRI_SOCKET:-}" ]; then
  OUT=$(niri msg -j outputs | jq -r 'keys[0]')
  niri msg output "$OUT" mode "1600x2560@${RATE}"
  echo "[refresh] Set Niri ${OUT} -> 1600x2560@${RATE}Hz"
else
  echo "[refresh] No active compositor session found." >&2
  exit 1
fi
