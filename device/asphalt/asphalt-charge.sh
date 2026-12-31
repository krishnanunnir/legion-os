#!/bin/bash
# Battery charge-ceiling (e.g. 80%) and bypass-charging helper for TB320FC (qcom-battmgr).
# Usage:
#   ./device/asphalt/asphalt-charge.sh status
#   sudo ./device/asphalt/asphalt-charge.sh limit 80      # 55..100
#   sudo ./device/asphalt/asphalt-charge.sh bypass on|off
set -euo pipefail

CMD="${1:-status}"
VAL="${2:-}"

find_bat() {
  for ps in /sys/class/power_supply/*; do
    [ -r "$ps/type" ] && [ "$(cat "$ps/type")" = "Battery" ] && { echo "$ps"; return 0; }
  done
  return 1
}

BAT="$(find_bat || true)"
if [ -z "$BAT" ]; then
  echo "[charge] No Battery power_supply found (are you inside the Docker emulator?)." >&2
  exit 1
fi

case "$CMD" in
  status)
    echo "Battery:  $(basename "$BAT")"
    echo "Capacity: $(cat "$BAT/capacity" 2>/dev/null || echo ?)%"
    echo "Status:   $(cat "$BAT/status" 2>/dev/null || echo ?)"
    for k in voltage_now current_now power_now charge_control_end_threshold charge_behaviour input_suspend; do
      [ -r "$BAT/$k" ] && echo "  $k = $(cat "$BAT/$k")"
    done
    for usb in /sys/class/power_supply/*usb*; do
      [ -d "$usb" ] || continue
      echo "USB Supply: $(basename "$usb") type=$(cat "$usb/usb_type" 2>/dev/null || echo ?) V=$(cat "$usb/voltage_now" 2>/dev/null || echo 0) I=$(cat "$usb/current_now" 2>/dev/null || echo 0)"
    done
    ;;
  limit)
    [ -n "$VAL" ] && [ "$VAL" -ge 55 ] && [ "$VAL" -le 100 ] || { echo "Usage: sudo $0 limit <55-100>" >&2; exit 2; }
    if [ -w "$BAT/charge_control_end_threshold" ]; then
      echo "$VAL" >"$BAT/charge_control_end_threshold"
      echo "[charge] Charge ceiling set to ${VAL}%"
    else
      echo "[charge] Kernel qcom-battmgr did not expose writable charge_control_end_threshold on this DTS/kernel." >&2
      exit 1
    fi
    ;;
  bypass)
    case "$VAL" in on|off) ;; *) echo "Usage: sudo $0 bypass on|off" >&2; exit 2 ;; esac
    if [ -w "$BAT/charge_behaviour" ]; then
      [ "$VAL" = "on" ] && echo "inhibit-charge" >"$BAT/charge_behaviour" || echo "auto" >"$BAT/charge_behaviour"
      echo "[charge] Bypass charging -> $VAL (via charge_behaviour)"
    elif [ -w "$BAT/input_suspend" ]; then
      [ "$VAL" = "on" ] && echo "1" >"$BAT/input_suspend" || echo "0" >"$BAT/input_suspend"
      echo "[charge] Input suspend -> $VAL"
    else
      echo "[charge] Kernel does not expose charge_behaviour or input_suspend on $BAT." >&2
      exit 1
    fi
    ;;
  *)
    echo "Usage: $0 [status | limit <55-100> | bypass on|off]" >&2
    exit 2
    ;;
esac
