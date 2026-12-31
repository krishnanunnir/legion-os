#!/bin/bash
# ARM64 Waydroid setup helper for TB320FC (Snapdragon 8+ Gen 1, Linux 7.3).
# Runs Android ARM64 apps natively with zero x86 translation overhead.
# Usage: sudo ./device/asphalt/setup-waydroid.sh [VANILLA|GAPPS]
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo $0 [VANILLA|GAPPS]" >&2; exit 1; }
TYPE="${1:-VANILLA}"

if [ ! -e /dev/binderfs/binder ] && ! grep -q binder /proc/filesystems; then
  echo "[waydroid] ERROR: Kernel lacks binder/binderfs support. Verify Slot B kernel config." >&2
  exit 1
fi

echo "[waydroid] Installing waydroid / omamobile-waydroid + nftables/ufw support..."
pacman -S --needed --noconfirm waydroid wl-clipboard ufw || pacman -S --needed --noconfirm omamobile-waydroid wl-clipboard ufw

echo "[waydroid] Initializing Android image ($TYPE)..."
waydroid init -s "$TYPE" -f

systemctl enable --now waydroid-container.service

# Allow Waydroid bridge DHCP/DNS through ufw if active
if command -v ufw >/dev/null 2>&1; then
  ufw allow 53/udp comment 'Waydroid DNS' || true
  ufw allow 67/udp comment 'Waydroid DHCP' || true
  ufw default allow routed || true
fi

# Enable multi-window integration + shared clipboard
waydroid prop set persist.waydroid.multi_windows true || true
waydroid prop set persist.waydroid.uevent true || true

echo "[waydroid] Done! Start session as your user with: waydroid session start"
echo "[waydroid] Tip: Bind-mount ~/Downloads into ~/.local/share/waydroid/data/media/0/Download for shared files."
