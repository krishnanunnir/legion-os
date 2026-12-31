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
  # Prefer qcom-battmgr battery node when multiple Battery supplies exist
  for ps in /sys/class/power_supply/*batt* /sys/class/power_supply/*; do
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
    if [ -r "$BAT/voltage_now" ]; then
      uv=$(cat "$BAT/voltage_now" 2>/dev/null || echo 0)
      echo "  voltage = $((uv / 1000)) mV (${uv} uV)"
    fi
    if [ -r "$BAT/current_now" ]; then
      ua=$(cat "$BAT/current_now" 2>/dev/null || echo 0)
      echo "  current = $((ua / 1000)) mA (${ua} uA)"
    fi
    for k in charge_control_end_threshold charge_behaviour input_suspend; do
      [ -r "$BAT/$k" ] && echo "  $k = $(cat "$BAT/$k")"
    done
    for usb in /sys/class/power_supply/*usb*; do
      [ -d "$usb" ] || continue
      echo "USB Supply: $(basename "$usb") type=$(cat "$usb/usb_type" 2>/dev/null || echo ?) V=$(cat "$usb/voltage_now" 2>/dev/null || echo 0)uV I=$(cat "$usb/current_now" 2>/dev/null || echo 0)uA"
    done
    ;;
  limit)
    [ "$(id -u)" -eq 0 ] || { echo "[charge] Run as root: sudo $0 limit <55-100>" >&2; exit 1; }
    if [[ ! "$VAL" =~ ^[0-9]+$ ]] || [ "$((10#$VAL))" -lt 55 ] || [ "$((10#$VAL))" -gt 100 ]; then
      echo "Usage: sudo $0 limit <55-100>" >&2
      exit 2
    fi
    PCT="$((10#$VAL))"
    if [ -w "$BAT/charge_control_end_threshold" ]; then
      echo "$PCT" >"$BAT/charge_control_end_threshold"
      ACTUAL=$(cat "$BAT/charge_control_end_threshold" 2>/dev/null || echo "$PCT")
      echo "[charge] Charge ceiling requested=${PCT}%, read-back=${ACTUAL}%"
    else
      echo "[charge] Kernel qcom-battmgr did not expose writable charge_control_end_threshold on $BAT." >&2
      exit 1
    fi
    ;;
  bypass)
    [ "$(id -u)" -eq 0 ] || { echo "[charge] Run as root: sudo $0 bypass on|off" >&2; exit 1; }
    case "$VAL" in on|off) ;; *) echo "Usage: sudo $0 bypass on|off" >&2; exit 2 ;; esac
    if [ -w "$BAT/charge_behaviour" ]; then
      if [ "$VAL" = "on" ]; then
        echo "inhibit-charge" >"$BAT/charge_behaviour"
      else
        echo "auto" >"$BAT/charge_behaviour"
        [ -w "$BAT/input_suspend" ] && echo "0" >"$BAT/input_suspend" 2>/dev/null || true
      fi
      ACTUAL=$(cat "$BAT/charge_behaviour" 2>/dev/null || echo "?")
      echo "[charge] Bypass charging -> $VAL (charge_behaviour=$ACTUAL)"
    elif [ -w "$BAT/input_suspend" ]; then
      if [ "$VAL" = "on" ]; then
        echo "1" >"$BAT/input_suspend"
      else
        echo "0" >"$BAT/input_suspend"
      fi
      ACTUAL=$(cat "$BAT/input_suspend" 2>/dev/null || echo "?")
      echo "[charge] Input suspend -> $VAL (input_suspend=$ACTUAL; note: input_suspend halts external power draw rather than pure bypass)"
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
