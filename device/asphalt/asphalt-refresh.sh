#!/bin/bash
# Switches TB320FC (1600x2560 DFPS) internal panel refresh rate between 60 / 90 / 120 / 144 Hz
# while preserving current rotation transform & scale. Works on Hyprland 0.57+ Lua and Niri.
# Usage: ./device/asphalt/asphalt-refresh.sh [60|90|120|144|status]
set -euo pipefail

if [ "$#" -eq 0 ]; then
  RATE="status"
else
  RATE="$1"
fi
DEFAULT_SCALE="${ASPHALT_SCALE:-3.2}"

command -v jq >/dev/null 2>&1 || { echo "[refresh] jq is required." >&2; exit 1; }

if [ "$RATE" = "status" ]; then
  if command -v hyprctl >/dev/null 2>&1 && [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    hyprctl monitors -j | jq -r '.[] | "\(.name): \(.width)x\(.height)@\(.refreshRate)Hz scale=\(.scale) transform=\(.transform)"'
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
  MON_JSON=$(hyprctl monitors -j | jq -c '([.[] | select(.name | test("^(DSI|eDP)-"))] | .[0]) // .[0] // empty')
  [ -n "$MON_JSON" ] || { echo "[refresh] No Hyprland monitor found." >&2; exit 1; }
  OUT=$(jq -r '.name // empty' <<<"$MON_JSON")
  SCALE=$(jq -r ".scale // ${DEFAULT_SCALE}" <<<"$MON_JSON")
  TRANSFORM=$(jq -r '.transform // 0' <<<"$MON_JSON")
  POSX=$(jq -r '.x // 0' <<<"$MON_JSON")
  POSY=$(jq -r '.y // 0' <<<"$MON_JSON")
  [ -n "$OUT" ] || { echo "[refresh] Empty monitor name." >&2; exit 1; }
  hyprctl eval "hl.monitor({ output = \"${OUT}\", mode = \"1600x2560@${RATE}\", position = \"${POSX}x${POSY}\", scale = ${SCALE}, transform = ${TRANSFORM} })" >/dev/null \
    || hyprctl keyword monitor "${OUT},1600x2560@${RATE},${POSX}x${POSY},${SCALE},transform,${TRANSFORM}" >/dev/null
  echo "[refresh] Set Hyprland ${OUT} -> 1600x2560@${RATE}Hz (scale=${SCALE}, transform=${TRANSFORM})"
elif command -v niri >/dev/null 2>&1 && [ -n "${NIRI_SOCKET:-}" ]; then
  OUT=$(niri msg -j outputs | jq -r '(keys | map(select(test("^(DSI|eDP|winit)"))) | .[0]) // (keys[0]) // empty')
  [ -n "$OUT" ] || { echo "[refresh] No Niri output found." >&2; exit 1; }
  niri msg output "$OUT" mode "1600x2560@${RATE}"
  echo "[refresh] Set Niri ${OUT} -> 1600x2560@${RATE}Hz"
else
  echo "[refresh] No active compositor session found." >&2
  exit 1
fi
