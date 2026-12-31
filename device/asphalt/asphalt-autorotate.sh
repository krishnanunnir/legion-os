#!/bin/bash
# Lightweight iio-sensor-proxy auto-rotation daemon for TB320FC (asphalt).
# Works with BOTH Hyprland 0.57+ Lua config (`hyprctl eval`) and Niri,
# honors rotation-lock, preserves current refresh/scale, and applies initial orientation.
set -euo pipefail

STATE_ROOT="${XDG_STATE_HOME:-$HOME/.local/state}"
LOCK_OMAMOBILE="$STATE_ROOT/omamobile/rotation-lock"
LOCK_OMARCHY="$STATE_ROOT/omarchy/toggles/rotation-lock"
DEFAULT_SCALE="${ASPHALT_SCALE:-3.2}"

command -v monitor-sensor >/dev/null 2>&1 || {
  echo "[autorotate] monitor-sensor (iio-sensor-proxy) not installed." >&2
  exit 1
}
command -v jq >/dev/null 2>&1 || {
  echo "[autorotate] jq not installed." >&2
  exit 1
}

is_locked() {
  [ -e "$LOCK_OMAMOBILE" ] || [ -e "$LOCK_OMARCHY" ]
}

apply_transform() {
  local hypr_t="$1" niri_t="$2"
  is_locked && return 0

  if command -v hyprctl >/dev/null 2>&1 && [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    local mon_json out width height rate scale posx posy
    mon_json=$(hyprctl monitors -j 2>/dev/null | jq -c '([.[] | select(.name | test("^(DSI|eDP)-"))] | .[0]) // .[0] // empty' || true)
    [ -n "$mon_json" ] || return 0
    out=$(jq -r '.name // empty' <<<"$mon_json")
    width=$(jq -r '.width // 1600' <<<"$mon_json")
    height=$(jq -r '.height // 2560' <<<"$mon_json")
    rate=$(jq -r '(.refreshRate // 120) | round' <<<"$mon_json")
    scale=$(jq -r ".scale // ${DEFAULT_SCALE}" <<<"$mon_json")
    posx=$(jq -r '.x // 0' <<<"$mon_json")
    posy=$(jq -r '.y // 0' <<<"$mon_json")
    [ -n "$out" ] || return 0
    # Omarchy 4.5 / Hyprland 0.57+ uses the Lua config provider (hyprctl keyword monitor is rejected)
    hyprctl eval "hl.monitor({ output = \"${out}\", mode = \"${width}x${height}@${rate}\", position = \"${posx}x${posy}\", scale = ${scale}, transform = ${hypr_t} })" >/dev/null 2>&1 \
      || hyprctl keyword monitor "${out},${width}x${height}@${rate},${posx}x${posy},${scale},transform,${hypr_t}" >/dev/null 2>&1 || true
  elif command -v niri >/dev/null 2>&1 && [ -n "${NIRI_SOCKET:-}" ]; then
    local out
    out=$(niri msg -j outputs 2>/dev/null | jq -r '(keys | map(select(test("^(DSI|eDP|winit)"))) | .[0]) // (keys[0]) // empty' || true)
    [ -n "$out" ] && niri msg output "$out" transform "$niri_t" >/dev/null 2>&1 || true
  fi
}

echo "[autorotate] Listening to iio-sensor-proxy accelerometer..."
monitor-sensor --accel 2>/dev/null | while IFS= read -r line; do
  case "$line" in
    *"orientation changed: normal"*|*"(orientation: normal"*)       apply_transform 0 normal ;;
    *"orientation changed: left-up"*|*"(orientation: left-up"*)     apply_transform 1 90 ;;
    *"orientation changed: bottom-up"*|*"(orientation: bottom-up"*) apply_transform 2 180 ;;
    *"orientation changed: right-up"*|*"(orientation: right-up"*)   apply_transform 3 270 ;;
  esac
done
