#!/bin/bash
# ARM64 Waydroid setup helper for TB320FC (Snapdragon 8+ Gen 1, Linux 7.3).
# Runs Android ARM64 apps natively with zero x86 translation overhead.
# Usage: sudo ./device/asphalt/setup-waydroid.sh [VANILLA|GAPPS] [--force]
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo $0 [VANILLA|GAPPS] [--force]" >&2; exit 1; }
TYPE="VANILLA"
FORCE_INIT=0
for arg in "$@"; do
  case "$arg" in
    VANILLA|GAPPS) TYPE="$arg" ;;
    --force) FORCE_INIT=1 ;;
    *) echo "Usage: sudo $0 [VANILLA|GAPPS] [--force]" >&2; exit 2 ;;
  esac
done

modprobe binder_linux 2>/dev/null || true
if [ ! -e /dev/binderfs/binder-control ] && [ ! -e /dev/binderfs/binder ] && ! grep -qw binder /proc/filesystems; then
  echo "[waydroid] ERROR: Kernel lacks binder/binderfs support. Verify Slot B kernel config." >&2
  exit 1
fi

echo "[waydroid] Installing omamobile-waydroid (preferred) or extra/waydroid + ufw..."
pacman -S --needed --noconfirm omamobile-waydroid wl-clipboard ufw \
  || pacman -S --needed --noconfirm waydroid wl-clipboard ufw

if [ "$FORCE_INIT" -eq 1 ] || [ ! -f /var/lib/waydroid/waydroid.cfg ]; then
  echo "[waydroid] Initializing Android image ($TYPE)..."
  if [ "$FORCE_INIT" -eq 1 ]; then
    waydroid init -s "$TYPE" -f
  else
    waydroid init -s "$TYPE"
  fi
else
  echo "[waydroid] Already initialized (/var/lib/waydroid/waydroid.cfg exists; pass --force to re-init)."
fi

systemctl enable --now waydroid-container.service

# Scope Waydroid firewall rules strictly to the waydroid0 bridge interface (never weaken host WAN policy!)
if command -v ufw >/dev/null 2>&1; then
  ufw allow in on waydroid0 to any port 53 proto udp comment 'Waydroid DNS' || true
  ufw allow in on waydroid0 to any port 67 proto udp comment 'Waydroid DHCP' || true
  ufw route allow in on waydroid0 comment 'Waydroid outbound NAT' || true
fi

echo "[waydroid] Container ready!"
echo "[waydroid] Next, as your desktop user (in a Wayland session), run:"
echo "  waydroid session start &"
echo "  waydroid prop set persist.waydroid.multi_windows true"
echo "  waydroid prop set persist.waydroid.uevent true"
