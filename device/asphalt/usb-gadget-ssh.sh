#!/bin/bash
# Brings up or tears down USB Gadget NCM Ethernet (172.16.42.1/24) over configfs
# for offline recovery SSH when Wi-Fi is unavailable on TB320FC Slot B.
# Usage:
#   sudo ./device/asphalt/usb-gadget-ssh.sh [start|stop|status]
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo $0 [start|stop|status]" >&2; exit 1; }

CMD="${1:-start}"
G="/sys/kernel/config/usb_gadget/legion_ssh"

stop_gadget() {
  if [ ! -d "$G" ]; then
    echo "[usb-gadget] Not configured."
    return 0
  fi
  [ -w "$G/UDC" ] && echo "" >"$G/UDC" 2>/dev/null || true
  rm -f "$G/configs/c.1/ncm.usb0" 2>/dev/null || true
  rmdir "$G/configs/c.1/strings/0x409" 2>/dev/null || true
  rmdir "$G/configs/c.1" 2>/dev/null || true
  rmdir "$G/functions/ncm.usb0" 2>/dev/null || true
  rmdir "$G/strings/0x409" 2>/dev/null || true
  rmdir "$G" 2>/dev/null || true
  echo "[usb-gadget] Stopped and cleaned up $G"
}

case "$CMD" in
  stop)
    stop_gadget
    exit 0
    ;;
  status)
    if [ -d "$G" ]; then
      echo "Gadget: $G"
      echo "UDC:    $(cat "$G/UDC" 2>/dev/null || echo unbound)"
      echo "Iface:  $(cat "$G/functions/ncm.usb0/ifname" 2>/dev/null || echo none)"
    else
      echo "Gadget not configured."
    fi
    exit 0
    ;;
  start) ;;
  *) echo "Usage: sudo $0 [start|stop|status]" >&2; exit 2 ;;
esac

modprobe libcomposite || { echo "[usb-gadget] ERROR: failed to load libcomposite module" >&2; exit 1; }
mountpoint -q /sys/kernel/config || mount -t configfs none /sys/kernel/config

# Idempotently create or repair configfs hierarchy
mkdir -p "$G" "$G/strings/0x409" "$G/configs/c.1/strings/0x409" "$G/functions/ncm.usb0"
echo 0x1d6b >"$G/idVendor"
echo 0x0104 >"$G/idProduct"
echo 0x0100 >"$G/bcdDevice"
echo 0x0200 >"$G/bcdUSB"
echo "tb320fc-legion" >"$G/strings/0x409/serialnumber"
echo "Legion OS" >"$G/strings/0x409/manufacturer"
echo "TB320FC USB Recovery SSH" >"$G/strings/0x409/product"
echo "NCM Ethernet" >"$G/configs/c.1/strings/0x409/configuration"
echo 250 >"$G/configs/c.1/MaxPower"
[ -L "$G/configs/c.1/ncm.usb0" ] || ln -s "$G/functions/ncm.usb0" "$G/configs/c.1/ncm.usb0"

CURRENT_UDC=$(cat "$G/UDC" 2>/dev/null || true)
if [ -z "$CURRENT_UDC" ]; then
  UDC=$(ls /sys/class/udc 2>/dev/null | head -n1 || true)
  [ -n "$UDC" ] || { echo "[usb-gadget] ERROR: No UDC found in /sys/class/udc" >&2; exit 1; }
  if ! echo "$UDC" >"$G/UDC"; then
    echo "[usb-gadget] ERROR: Failed to bind UDC $UDC (busy or port not in peripheral mode)." >&2
    exit 1
  fi
  CURRENT_UDC="$UDC"
fi

# Read the exact network interface created by THIS gadget's NCM function
IFACE=""
for _ in $(seq 1 30); do
  IFACE=$(cat "$G/functions/ncm.usb0/ifname" 2>/dev/null || true)
  [ -n "$IFACE" ] && [ -d "/sys/class/net/$IFACE" ] && break
  IFACE=""
  sleep 0.1
done

if [ -n "$IFACE" ]; then
  ip addr replace 172.16.42.1/24 dev "$IFACE"
  ip link set "$IFACE" up
  echo "[usb-gadget] READY on $IFACE (UDC=$CURRENT_UDC)!"
  echo "[usb-gadget] Connect USB-C to host, set host IP 172.16.42.2/24, then: ssh <user>@172.16.42.1"
else
  echo "[usb-gadget] ERROR: Bound UDC=$CURRENT_UDC but NCM interface did not appear in 3s." >&2
  exit 1
fi
