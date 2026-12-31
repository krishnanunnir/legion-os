#!/bin/sh
# SPDX-License-Identifier: MIT
# tile-action.sh TILE on|off: switch one of the quick-settings tiles that
# tile-state.sh reads. Run as the session user; nothing here needs root
# except what polkit already guards (systemctl for mobile data).
set -u

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/omamobile"
tile=${1:-}
want=${2:-}
case $want in on | off) ;; *) echo "usage: tile-action.sh TILE on|off" >&2; exit 2 ;; esac

nm_first_vpn() {
  awk '{
    n = length($0); sep = 0; esc = 0
    for (i = 1; i <= n; i++) {
      c = substr($0, i, 1)
      if (esc) { esc = 0; continue }
      if (c == "\\") { esc = 1; continue }
      if (c == ":") { sep = i }
    }
    if (sep > 0) {
      type = substr($0, sep + 1)
      if (type == "vpn" || type == "wireguard") {
        name = substr($0, 1, sep - 1)
        gsub(/\\:/, ":", name)
        gsub(/\\\\/, "\\", name)
        print name
        exit
      }
    }
  }'
}

airplane_active() {
  command -v rfkill >/dev/null 2>&1 || return 1
  timeout -k 2 3 rfkill -rn -o TYPE,SOFT 2>/dev/null | awk '
    $1 == "wlan" || $1 == "bluetooth" || $1 == "wwan" { n++; if ($2 == "blocked") b++ }
    END { exit (n > 0 && b == n) ? 0 : 1 }'
}

case $tile in
  airplane)
    # Wi-Fi, Bluetooth and WWAN switches only: NFC keeps its own tile, as on
    # Android. Turning airplane mode off unblocks only what was on before it.
    restore="$state_dir/airplane-restore"
    command -v rfkill >/dev/null 2>&1 || exit 1
    if [ "$want" = on ]; then
      mkdir -p "$state_dir"
      timeout -k 2 3 rfkill -rn -o TYPE,SOFT | awk '($1 == "wlan" || $1 == "bluetooth" || $1 == "wwan") && $2 == "unblocked" { print $1 }' \
        | sort -u >"$restore"
      rc=0
      for type in wlan bluetooth wwan; do
        timeout -k 2 3 rfkill block "$type" 2>/dev/null || rc=1
      done
      exit "$rc"
    else
      rc=0
      if [ -f "$restore" ]; then
        types=$(cat "$restore" 2>/dev/null || true)
        # Empty file means every radio was already off before airplane mode: do not force them on.
        for type in $types; do
          timeout -k 2 3 rfkill unblock "$type" 2>/dev/null || rc=1
        done
      else
        for type in wlan bluetooth; do
          timeout -k 2 3 rfkill unblock "$type" 2>/dev/null || rc=1
        done
      fi
      rm -f "$restore"
      exit "$rc"
    fi
    ;;
  hotspot)
    # NetworkManager makes (or reuses) a connection named "Hotspot" with a
    # generated password; the Wi-Fi client link drops while it is up.
    if [ "$want" = on ]; then
      # Respect live airplane mode state (clear stale airplane-restore if radios were manually unblocked).
      if airplane_active; then
        echo "tile-action.sh: turn off airplane mode before enabling hotspot" >&2
        exit 1
      fi
      rm -f "$state_dir/airplane-restore"
      timeout -k 2 5 nmcli radio wifi on || exit 1
      exec timeout -k 2 10 nmcli device wifi hotspot con-name Hotspot
    else
      exec timeout -k 2 5 nmcli connection down Hotspot
    fi
    ;;
  vpn)
    if [ "$want" = off ]; then
      if command -v nmcli >/dev/null 2>&1; then
        vpn_con=$(timeout -k 2 3 nmcli -t -f NAME,TYPE connection show --active 2>/dev/null | nm_first_vpn)
        [ -n "$vpn_con" ] && exec timeout -k 2 10 nmcli connection down "$vpn_con"
      fi
      if command -v tailscale >/dev/null 2>&1; then
        exec timeout -k 2 10 tailscale down
      fi
    else
      if command -v nmcli >/dev/null 2>&1; then
        vpn_con=$(timeout -k 2 3 nmcli -t -f NAME,TYPE connection show 2>/dev/null | nm_first_vpn)
        [ -n "$vpn_con" ] && exec timeout -k 2 10 nmcli connection up "$vpn_con"
      fi
      if command -v tailscale >/dev/null 2>&1; then
        exec timeout -k 2 10 tailscale up --timeout=8s
      fi
    fi
    exit 1
    ;;
  battery-saver)
    # Remember the non-saver profile so toggling off restores performance/balanced cleanly.
    mkdir -p "$state_dir"
    saved_profile="$state_dir/power-profile-prev"
    if [ "$want" = on ]; then
      if command -v powerprofilesctl >/dev/null 2>&1; then
        cur=$(timeout -k 2 3 powerprofilesctl get 2>/dev/null || true)
        [ -n "$cur" ] && [ "$cur" != "power-saver" ] && printf '%s\n' "$cur" >"$saved_profile"
      fi
      exec timeout -k 2 5 omarchy-powerprofiles-set autodetect power-saver
    else
      prev=$(head -n1 "$saved_profile" 2>/dev/null || true)
      [ -n "$prev" ] && [ "$prev" != "power-saver" ] || prev="balanced"
      exec timeout -k 2 5 omarchy-powerprofiles-set autodetect "$prev"
    fi
    ;;
  dark-theme)
    # Swap between the user's last light and last dark Omarchy theme.
    mkdir -p "$state_dir"
    current=$(head -n1 "$HOME/.local/state/omarchy/current/theme.name" 2>/dev/null || true)
    mode=$(timeout -k 2 3 omarchy-theme-color mode 2>/dev/null || true)
    [ -n "$current" ] && [ -n "$mode" ] && printf '%s\n' "$current" >"$state_dir/theme-$mode"
    if [ "$want" = on ]; then
      target=$(head -n1 "$state_dir/theme-dark" 2>/dev/null || true)
      [ -n "$target" ] || target=tokyo-night
    else
      target=$(head -n1 "$state_dir/theme-light" 2>/dev/null || true)
      [ -n "$target" ] || target=catppuccin-latte
    fi
    [ "$target" = "$current" ] && exit 0
    exec timeout -k 2 10 omarchy-theme-set "$target"
    ;;
  night-light)
    on=$(timeout -k 2 3 omarchy-toggle-nightlight --status 2>/dev/null | grep -c '"enabled":true' || true)
    if { [ "$want" = on ] && [ "$on" = 0 ]; } || { [ "$want" = off ] && [ "$on" != 0 ]; }; then
      exec timeout -k 2 5 omarchy-toggle-nightlight
    fi
    exit 0
    ;;
  stay-awake)
    if [ "$want" = on ]; then exec timeout -k 2 5 omarchy-toggle-idle stay-awake; else exec timeout -k 2 5 omarchy-toggle-idle allow-idle; fi
    ;;
  screen-record)
    if [ "$want" = on ]; then
      if [ -n "${3:-}" ]; then
        exec timeout -k 2 5 omamobile-screenrecord start "$3"
      else
        exec timeout -k 2 5 omamobile-screenrecord start
      fi
    else
      exec timeout -k 2 5 omamobile-screenrecord stop
    fi
    ;;
  mobile-data)
    exec timeout -k 2 10 omamobile-sit data "$want"
    ;;
  dictation)
    if [ "$want" = on ]; then exec timeout -k 2 5 omamobile-voice start; else exec timeout -k 2 5 omamobile-voice done; fi
    ;;
  *)
    echo "tile-action.sh: unknown tile $tile" >&2
    exit 2
    ;;
esac
