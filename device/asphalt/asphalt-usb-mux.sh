#!/bin/bash
# Dual USB-C helper for TB320FC (asphalt):
# - Controls GPIO 88 USB2 mux for the short-edge (side) USB-C port.
# - Resets SC2150 VCONN (GPIO 28/29) when a GameSir G8 controller enters a connect loop.
# Requires libgpiod (`gpioset`) on real TB320FC hardware.
# Usage:
#   sudo ./device/asphalt/asphalt-usb-mux.sh status
#   sudo ./device/asphalt/asphalt-usb-mux.sh side-host     # Route USB2 mux to side port (GPIO 88)
#   sudo ./device/asphalt/asphalt-usb-mux.sh bottom-host   # Route USB2 mux to bottom port
#   sudo ./device/asphalt/asphalt-usb-mux.sh gamesir-reset # Pulse SC2150 VCONN GPIO 28/29 rescue
set -euo pipefail

CMD="${1:-status}"
CHIP="${ASPHALT_GPIOCHIP:-gpiochip0}"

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
    command -v gpioset >/dev/null 2>&1 || { echo "Install libgpiod first (pacman -S libgpiod)" >&2; exit 1; }
    gpioset -t 0 -c "$CHIP" 88=1
    echo "[usb-mux] GPIO 88 -> 1 (side USB-C USB2 mux enabled)"
    ;;
  bottom-host)
    command -v gpioset >/dev/null 2>&1 || { echo "Install libgpiod first (pacman -S libgpiod)" >&2; exit 1; }
    gpioset -t 0 -c "$CHIP" 88=0
    echo "[usb-mux] GPIO 88 -> 0 (bottom USB-C USB2 mux enabled)"
    ;;
  gamesir-reset)
    command -v gpioset >/dev/null 2>&1 || { echo "Install libgpiod first (pacman -S libgpiod)" >&2; exit 1; }
    echo "[usb-mux] Pulsing SC2150 VCONN GPIO 28/29 for GameSir G8 recovery..."
    gpioset -t 250ms,0 -c "$CHIP" 28=0 29=0
    sleep 0.3
    gpioset -t 0 -c "$CHIP" 28=1 29=1
    echo "[usb-mux] Done. Re-check with: lsusb"
    ;;
  *)
    echo "Usage: $0 [status|side-host|bottom-host|gamesir-reset]" >&2
    exit 2
    ;;
esac
