#!/bin/bash
# Brings up USB Gadget NCM Ethernet (172.16.42.1/24) over configfs for offline
# recovery SSH when Wi-Fi is unavailable on TB320FC Slot B.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo $0" >&2; exit 1; }

G="/sys/kernel/config/usb_gadget/legion_ssh"
modprobe libcomposite 2>/dev/null || true
mountpoint -q /sys/kernel/config || mount -t configfs none /sys/kernel/config

if [ -d "$G" ]; then
  echo "[usb-gadget] Gadget already configured at $G"
else
  mkdir -p "$G"
  echo 0x1d6b >"$G/idVendor"
  echo 0x0104 >"$G/idProduct"
  echo 0x0100 >"$G/bcdDevice"
  echo 0x0200 >"$G/bcdUSB"
  mkdir -p "$G/strings/0x409"
  echo "tb320fc-legion" >"$G/strings/0x409/serialnumber"
  echo "Legion OS" >"$G/strings/0x409/manufacturer"
  echo "TB320FC USB Recovery SSH" >"$G/strings/0x409/product"
  mkdir -p "$G/configs/c.1/strings/0x409"
  echo "NCM Ethernet" >"$G/configs/c.1/strings/0x409/configuration"
  echo 250 >"$G/configs/c.1/MaxPower"
  mkdir -p "$G/functions/ncm.usb0"
  ln -s "$G/functions/ncm.usb0" "$G/configs/c.1/"
fi

UDC=$(ls /sys/class/udc 2>/dev/null | head -n1 || true)
[ -n "$UDC" ] || { echo "[usb-gadget] No UDC found in /sys/class/udc" >&2; exit 1; }
echo "$UDC" >"$G/UDC" 2>/dev/null || true

sleep 0.5
IFACE=$(ls /sys/class/net 2>/dev/null | grep -E '^usb[0-9]+' | head -n1 || true)
if [ -n "$IFACE" ]; then
  ip addr flush dev "$IFACE" || true
  ip addr add 172.16.42.1/24 dev "$IFACE"
  ip link set "$IFACE" up
  echo "[usb-gadget] READY! Connect USB-C to host, set host IP 172.16.42.2/24, then: ssh <user>@172.16.42.1"
else
  echo "[usb-gadget] Bound UDC=$UDC; waiting for host cable to bring up usb0."
fi
