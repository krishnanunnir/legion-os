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

if command -v omasnap >/dev/null 2>&1 && command -v omarchy-capture-screenshot >/dev/null 2>&1; then
  exec omarchy-capture-screenshot fullscreen
fi

if command -v grim >/dev/null 2>&1; then
  dir="${XDG_PICTURES_DIR:-$HOME/Pictures}/Screenshots"
  mkdir -p "$dir"
  out="$dir/screenshot-$(date +%Y%m%d-%H%M%S).png"
  if grim "$out"; then
    if command -v wl-copy >/dev/null 2>&1; then
      wl-copy --type image/png <"$out" 2>/dev/null || true
    fi
    if command -v notify-send >/dev/null 2>&1; then
      notify-send "Screenshot saved" "$(basename "$out")" 2>/dev/null || true
    fi
    exit 0
  fi
fi

if command -v notify-send >/dev/null 2>&1; then
  notify-send "Screenshot failed" "Install grim or omasnap" 2>/dev/null || true
fi
exit 1
