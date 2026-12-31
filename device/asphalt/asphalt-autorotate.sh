#!/bin/bash
# Lightweight iio-sensor-proxy auto-rotation daemon for TB320FC (asphalt).
# Works with BOTH Hyprland (tablet) and Niri, and honors ~/.local/state/omamobile/rotation-lock.
set -euo pipefail

LOCK_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/omamobile/rotation-lock"
SCALE="${ASPHALT_SCALE:-3}"

command -v monitor-sensor >/dev/null 2>&1 || {
  echo "[autorotate] monitor-sensor (iio-sensor-proxy) not installed." >&2
  exit 1
}

apply_transform() {
  local hypr_t="$1" niri_t="$2"
  [ -e "$LOCK_FILE" ] && return 0

  if command -v hyprctl >/dev/null 2>&1 && [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    local out
    out=$(hyprctl monitors -j 2>/dev/null | jq -r '.[0].name // empty' || true)
    [ -n "$out" ] && hyprctl keyword monitor "${out},preferred,auto,${SCALE},transform,${hypr_t}" >/dev/null 2>&1 || true
  elif command -v niri >/dev/null 2>&1 && [ -n "${NIRI_SOCKET:-}" ]; then
    local out
    out=$(niri msg -j outputs 2>/dev/null | jq -r 'keys[0] // empty' || true)
    [ -n "$out" ] && niri msg output "$out" transform "$niri_t" >/dev/null 2>&1 || true
  fi
}

echo "[autorotate] Listening to iio-sensor-proxy accelerometer..."
monitor-sensor --accel 2>/dev/null | while IFS= read -r line; do
  case "$line" in
    *"Accelerometer orientation changed: normal"*)    apply_transform 0 normal ;;
    *"Accelerometer orientation changed: left-up"*)   apply_transform 1 90 ;;
    *"Accelerometer orientation changed: bottom-up"*) apply_transform 2 180 ;;
    *"Accelerometer orientation changed: right-up"*)  apply_transform 3 270 ;;
  esac
done
