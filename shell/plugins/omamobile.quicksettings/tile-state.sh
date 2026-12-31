#!/bin/sh
# SPDX-License-Identifier: MIT
# tile-state.sh: one read-only pass over the backends of the quick-settings
# tiles that have no Quickshell service, printed as key=value lines for
# TilesModel.parseProbe. "none" means the tile has no backend on this device.
# Nothing here writes; each probe is bounded by timeout so a hung daemon
# cannot hold the sheet's refresh.
#
#   airplane      on when every Wi-Fi, Bluetooth and WWAN rfkill switch is
#                 soft-blocked (none without such a switch)
#   hotspot       on while NetworkManager's "Hotspot" connection is up
#   powerprofile  power-profiles-daemon's active profile
#   theme_mode    light or dark, as Omarchy resolves the current theme
#   theme_name    the current theme's directory name
#   nightlight    on while hyprsunset runs warmer than identity
#   stayawake     on while Omarchy's stay-awake indicator exists
#   record        on while omamobile-screenrecord (wf-recorder) records
#   data          on while omamobile-sit-data.service is active or being
#                 started again; none without omamobile-sitd running
#   data_status   the operator's name (never a bare network code) and the
#                 technology when registered, else "No signal"; with data
#                 on, "No APN" or "Connecting" while no connection is up;
#                 with no modem, the one line omamobile-modem-start left in
#                 /run/omamobile/modem-refused when it refused to start
#                 the modem this boot (a stale marker from a hang, a phone
#                 not yet provisioned), so the tile can say why
#   data_signal   the signal, 0-100, while registered; -1 otherwise
#   data_switch   off when the modem's switch (omamobile-modem-switch, the
#                 Mobile network page) has the modem off for this boot: the
#                 tile stays dimmed but keeps its chevron, so the page that
#                 turns it back on can be reached; absent otherwise
#   dictation     voxtype: on while recording, busy while transcribing, off
#                 when idle; down when its user service isn't running, none
#                 without voxtype (in the root image; Remove > Dictation
#                 takes it out)

#   vpn           on while an active NetworkManager VPN/WireGuard or Tailscale
#                 session is connected; none if no VPN backend/profile exists
#   vpn_status    active VPN/Tailscale label

t() { timeout -k 2 3 "$@" 2>/dev/null; }
have() { command -v "$1" >/dev/null 2>&1; }

nm_first_vpn() {
  # Parse nmcli -t NAME:TYPE safely even when NAME contains escaped colons (\:)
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

# airplane
if have rfkill; then
  t rfkill -rn -o TYPE,SOFT | awk '
    $1 == "wlan" || $1 == "bluetooth" || $1 == "wwan" { n++; if ($2 == "blocked") b++ }
    END { print "airplane=" (n == 0 ? "none" : (b == n ? "on" : "off")) }'
else
  echo "airplane=none"
fi

# hotspot
if have nmcli; then
  if t nmcli -t -f NAME connection show --active | grep -cx Hotspot >/dev/null; then
    echo "hotspot=on"
  else
    echo "hotspot=off"
  fi
else
  echo "hotspot=none"
fi

# vpn (prefer any active VPN first: Tailscale Running or NM active VPN/WireGuard)
vpn_done=0
if have tailscale; then
  ts_state=""
  if have python3; then
    ts_state=$(t tailscale status --json | python3 -I -c 'import json,sys; d=json.load(sys.stdin); print(d.get("BackendState",""))' 2>/dev/null || true)
  else
    ts_state=$(t tailscale status --json | sed -n 's/.*"BackendState"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1 || true)
  fi
  if [ "$ts_state" = "Running" ]; then
    echo "vpn=on"
    echo "vpn_status=Tailscale"
    vpn_done=1
  fi
fi
if [ "$vpn_done" -eq 0 ] && have nmcli; then
  vpn_name=$(t nmcli -t -f NAME,TYPE connection show --active | nm_first_vpn)
  if [ -n "$vpn_name" ]; then
    echo "vpn=on"
    echo "vpn_status=$vpn_name"
    vpn_done=1
  elif t nmcli -t -f TYPE connection show | grep -Eq '^(vpn|wireguard)$'; then
    echo "vpn=off"
    echo "vpn_status=Off"
    vpn_done=1
  fi
fi
if [ "$vpn_done" -eq 0 ]; then
  if have tailscale; then
    echo "vpn=off"
    echo "vpn_status=Tailscale off"
  else
    echo "vpn=none"
  fi
fi

# powerprofile
profile=$(have powerprofilesctl && t powerprofilesctl get)
echo "powerprofile=${profile:-none}"

# theme
if have omarchy-theme-color; then
  echo "theme_mode=$(t omarchy-theme-color mode)"
fi
name_file="$HOME/.local/state/omarchy/current/theme.name"
[ -r "$name_file" ] && echo "theme_name=$(head -n1 "$name_file")"

# nightlight
if have hyprsunset && have omarchy-toggle-nightlight; then
  case $(t omarchy-toggle-nightlight --status) in
    *'"enabled":true'*) echo "nightlight=on" ;;
    *) echo "nightlight=off" ;;
  esac
else
  echo "nightlight=none"
fi

# stayawake
if [ -e "$HOME/.local/state/omarchy/indicators/stay-awake" ]; then
  echo "stayawake=on"
else
  echo "stayawake=off"
fi

# record
if have omamobile-screenrecord && have wf-recorder; then
  echo "record=$(t omamobile-screenrecord status || echo off)"
else
  echo "record=none"
fi

# dictation: the daemon writes idle, recording or transcribing to its state
# file (state_file = "auto" in Omarchy's voxtype config). A stale file
# outlives a stopped daemon, so the user service has to be active too.
if have voxtype; then
  if t systemctl --user is-active --quiet voxtype.service; then
    vstate=
    [ -n "${XDG_RUNTIME_DIR:-}" ] && vstate=$(head -n1 "$XDG_RUNTIME_DIR/voxtype/state" 2>/dev/null)
    case $vstate in
      recording) echo "dictation=on" ;;
      transcribing) echo "dictation=busy" ;;
      *) echo "dictation=off" ;;
    esac
  else
    echo "dictation=down"
  fi
else
  echo "dictation=none"
fi

# data: the daemon's public state is world-readable; the bearer service's
# state is what "data on|off" switches.
# The status names the operator only by name: sitd's "operator" falls back
# to the numeric network code, which reads as noise, so a bare code is left
# out and the technology stands alone.
state=${OMAMOBILE_SIT_STATE:-/run/omamobile-sit/state.json}
if have omamobile-sit && [ -r "$state" ] && have python3; then
  # With no bearer the service ends and systemd starts it again 10 s later
  # ("activating"): mobile data is still switched on then.
  unit=$(t systemctl is-active omamobile-sit-data.service)
  case $unit in
    active | activating) data=on ;;
    *) data=off ;;
  esac
  echo "data=$data"
  python3 -I -c '
import json, sys
try:
    m = json.load(open(sys.argv[1])).get("modem") or {}
except (OSError, ValueError):
    sys.exit(0)
if not isinstance(m, dict):
    sys.exit(0)
if m.get("state") != "registered":
    print("data_signal=-1")
    print("data_status=No signal")
    sys.exit(0)
try:
    signal = max(0, min(100, int(m.get("signal") or 0)))
except (TypeError, ValueError):
    signal = 0
print("data_signal=%d" % signal)
# Switched on is not connected: sitd says whether it holds an internet
# bearer, and a service being started again has no link, whatever sitd says.
unit = sys.argv[2]
if unit in ("active", "activating"):
    if m.get("data_available", True) is False:
        print("data_status=No APN")
        sys.exit(0)
    if unit == "activating" or m.get("data", True) is False:
        print("data_status=Connecting")
        sys.exit(0)
name = " ".join(str(m.get("operator_name", m.get("operator")) or "").split())
if name.replace(" ", "").isdigit():
    name = ""
tech = " ".join(str(m.get("tech") or "").split())
words = [w for w in (name, tech) if w]
print("data_status=" + " ".join(words))
' "$state" "$unit"
else
  echo "data=none"
  refused=${OMAMOBILE_MODEM_REFUSED:-/run/omamobile/modem-refused}
  why=
  if [ -r "$refused" ]; then
    why=$(head -n1 "$refused" 2>/dev/null | head -c 48)
  fi
  # A modem the owner switched off is not "no modem": its page has the
  # switch that turns it back on, so the tile keeps its chevron.
  switch=${OMAMOBILE_MODEM_SWITCH:-/usr/lib/omamobile-vendor/omamobile-modem-switch}
  if [ -x "$switch" ] && have python3 &&
     t "$switch" status | python3 -I -c '
import json, sys
try:
    s = json.load(sys.stdin)
except ValueError:
    sys.exit(1)
sys.exit(0 if isinstance(s, dict) and s.get("available") and not s.get("running") else 1)
'; then
    echo "data_switch=off"
    [ -n "$why" ] || why="Modem off"
  fi
  if [ -n "$why" ]; then echo "data_status=$why"; fi
fi
