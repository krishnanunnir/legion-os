#!/bin/sh
# SPDX-License-Identifier: MIT
# Take a full-screen screenshot for Quick Settings only if the display panel is
# still on after the sheet finishes dismissing. Falls back cleanly to grim when
# omarchy-capture-screenshot / omasnap is not installed.
set -u

sys=${OMAMOBILE_KEYS_SYSFS:-/sys}
device=$(omarchy-hw-display 2>/dev/null || true)
if [ -n "$device" ] && [ -r "$sys/class/backlight/$device/bl_power" ] &&
   [ "$(cat "$sys/class/backlight/$device/bl_power")" != 0 ]; then
  exit 0
fi
if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  hyprctl monitors -j 2>/dev/null | jq -e 'any(.[]; .dpmsStatus == false)' >/dev/null 2>&1 && exit 0
fi

mode="${1:-fullscreen}"

if command -v omasnap >/dev/null 2>&1 && command -v omarchy-capture-screenshot >/dev/null 2>&1; then
  exec omarchy-capture-screenshot "$mode"
fi

if command -v grim >/dev/null 2>&1; then
  base_dir="${OMASNAP_SCREENSHOT_DIR:-${OMARCHY_SCREENSHOT_DIR:-}}"
  if [ -z "$base_dir" ]; then
    base_dir="${XDG_PICTURES_DIR:-${HOME:-/tmp}/Pictures}/Screenshots"
  fi
  mkdir -p "$base_dir"
  stamp="$(date +%Y%m%d-%H%M%S)"
  out="$base_dir/screenshot-${stamp}.png"
  n=1
  while [ -e "$out" ]; do
    out="$base_dir/screenshot-${stamp}-${n}.png"
    n=$((n + 1))
  done
  tmp="${out}.tmp.$$"
  grim_ok=0
  if [ "$mode" = "region" ] && command -v slurp >/dev/null 2>&1; then
    geom=$(slurp 2>/dev/null || true)
    if [ -n "$geom" ] && grim -g "$geom" "$tmp" 2>/dev/null; then
      grim_ok=1
    fi
  elif grim "$tmp" 2>/dev/null; then
    grim_ok=1
  fi
  if [ "$grim_ok" -eq 1 ] && [ -s "$tmp" ]; then
    mv -f "$tmp" "$out"
    if command -v wl-copy >/dev/null 2>&1; then
      wl-copy --type image/png <"$out" 2>/dev/null || true
    fi
    if command -v notify-send >/dev/null 2>&1; then
      notify-send "Screenshot saved" "$(basename "$out")" 2>/dev/null || true
    fi
    exit 0
  fi
  rm -f "$tmp"
  if command -v notify-send >/dev/null 2>&1; then
    notify-send "Screenshot failed" "Could not capture screen" 2>/dev/null || true
  fi
  exit 1
fi

if command -v notify-send >/dev/null 2>&1; then
  notify-send "Screenshot failed" "Install grim or omasnap" 2>/dev/null || true
fi
exit 1
