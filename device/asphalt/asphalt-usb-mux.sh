#!/bin/bash
# Dual USB-C helper for TB320FC (asphalt):
# - Controls GPIO 88 USB2 mux for the short-edge (side) USB-C port.
# - Resets SC2150 VCONN (GPIO 28/29) when a GameSir G8 controller enters a connect loop.
# Requires libgpiod v2 (`gpioset`) on real TB320FC hardware.
# Usage:
#   sudo ./device/asphalt/asphalt-usb-mux.sh [--chip gpiochip0] status|side-host|bottom-host|gamesir-reset
set -euo pipefail

CHIP="${ASPHALT_GPIOCHIP:-gpiochip0}"
if [ "${1:-}" = "--chip" ]; then
  CHIP="${2:-}"
  shift 2 || { echo "Usage: $0 [--chip gpiochipN] [status|side-host|bottom-host|gamesir-reset]" >&2; exit 2; }
fi
CMD="${1:-status}"

require_gpio() {
  [ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo $0 $CMD" >&2; exit 1; }
  command -v gpioset >/dev/null 2>&1 || { echo "Install libgpiod first (pacman -S libgpiod)" >&2; exit 1; }
  [ -e "/dev/$CHIP" ] || { echo "[usb-mux] GPIO chip /dev/$CHIP not found. Available: $(ls /dev/gpiochip* 2>/dev/null || echo none)" >&2; exit 1; }
}

case "$CMD" in
  status)
    echo "=== USB-C Type-C Ports ==="
    for p in /sys/class/typec/port*; do
      [ -d "$p" ] || continue
      echo "$(basename "$p"): data_role=$(cat "$p/data_role" 2>/dev/null || echo ?) power_role=$(cat "$p/power_role" 2>/dev/null || echo ?)"
    done
    command -v lsusb >/dev/null 2>&1 && lsusb || true
    ;;
  side-host)
    require_gpio
    gpioset -t 0 -c "$CHIP" 88=1
    echo "[usb-mux] GPIO 88 -> 1 on $CHIP (side USB-C USB2 mux enabled)"
    ;;
  bottom-host)
    require_gpio
    gpioset -t 0 -c "$CHIP" 88=0
    echo "[usb-mux] GPIO 88 -> 0 on $CHIP (bottom USB-C USB2 mux enabled)"
    ;;
  gamesir-reset)
    require_gpio
    echo "[usb-mux] Pulsing SC2150 VCONN GPIO 28/29 low for 250ms then high on $CHIP..."
    gpioset -t 250ms,0 -c "$CHIP" 28=0 29=0
    echo "[usb-mux] Done. Re-check with: lsusb"
    ;;
  *)
    echo "Usage: $0 [--chip gpiochipN] [status|side-host|bottom-host|gamesir-reset]" >&2
    exit 2
    ;;
esac
