#!/bin/bash
# Privileged system-level provisioning for real Lenovo Legion Tab Gen 2 (TB320FC / asphalt)
# running Arch Linux ARM + Omarchy/Omamobile on Slot B.
# Do NOT run inside the Mac Docker emulator — run once on the real tablet as root (sudo).
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo $0" >&2; exit 1; }

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TARGET_USER="${SUDO_USER:-oma}"
TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"

echo "[asphalt-sys] Provisioning TB320FC system layer for user=$TARGET_USER ($TARGET_HOME)..."

# 1. Install full daily tablet + hardware packages from apps/packages.list
bash "$REPO_ROOT/scripts/install-packages.sh"

# 2. Generate en_US.UTF-8 locale (fixes Qt/Python/GTK C-locale fallback warnings)
sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
echo 'LANG=en_US.UTF-8' >/etc/locale.conf

# 3. Enable NTP time sync, OOM killer, power profiles, Bluetooth, sensors, fstrim
systemctl enable --now systemd-timesyncd.service || true
systemctl enable --now systemd-oomd.service || true
systemctl enable --now power-profiles-daemon.service || true
systemctl enable --now iio-sensor-proxy.service || true
systemctl enable --now bluetooth.service || true
systemctl enable --now fstrim.timer || true

# 4. Power button, s2idle deep sleep & Android power semantics
mkdir -p /etc/systemd/logind.conf.d /etc/systemd/sleep.conf.d /etc/environment.d
cat >/etc/systemd/logind.conf.d/50-legion-asphalt.conf <<'EOF'
[Login]
HandlePowerKey=ignore
HandlePowerKeyLongPress=poweroff
InhibitDelayMaxSec=15
EOF

cat >/etc/systemd/sleep.conf.d/50-legion-s2idle.conf <<'EOF'
[Sleep]
AllowSuspend=yes
AllowHibernation=no
SuspendState=freeze
EOF

cat >/etc/environment.d/50-legion-asphalt.conf <<'EOF'
OMAMOBILE_POWER_KEY_ANDROID=1
LANG=en_US.UTF-8
EOF

# Enable omamobile auto-sleep toggle (s2idle) so the locked tablet sleeps instead of draining all night
sudo -u "$TARGET_USER" mkdir -p "$TARGET_HOME/.local/state/omamobile/toggles"
sudo -u "$TARGET_USER" touch "$TARGET_HOME/.local/state/omamobile/toggles/omamobile-sleep"

# 5. Per-SSID Wi-Fi MAC address randomization (privacy on public Wi-Fi)
mkdir -p /etc/NetworkManager/conf.d
cat >/etc/NetworkManager/conf.d/50-legion-mac-randomization.conf <<'EOF'
[device]
wifi.scan-rand-mac-address=yes

[connection]
wifi.cloned-mac-address=stable-ssid
EOF

# 6. Host firewall (ufw) + SSH key-only hardening
if command -v ufw >/dev/null 2>&1; then
  ufw default deny incoming
  ufw default allow outgoing
  ufw limit ssh comment 'Rate-limited SSH'
  ufw --force enable
fi

if [ -d /etc/ssh/sshd_config.d ]; then
  if [ -s "$TARGET_HOME/.ssh/authorized_keys" ]; then
    cat >/etc/ssh/sshd_config.d/50-legion-hardening.conf <<'EOF'
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
EOF
    systemctl reload sshd 2>/dev/null || true
    echo "[asphalt-sys] Hardened sshd (key-only auth; authorized_keys verified)."
  else
    echo "[asphalt-sys] WARNING: $TARGET_HOME/.ssh/authorized_keys is empty — add your SSH public key, then re-run to disable password auth!"
  fi
fi

# 7. Protect custom asphalt kernel from pacman overwrites + pacman hook to keep Style.qml uiFont token
if ! grep -q '^IgnorePkg.*linux-aarch64' /etc/pacman.conf; then
  sed -i '/^\[options\]/a IgnorePkg = linux-aarch64 linux-aarch64-headers' /etc/pacman.conf
fi

mkdir -p /etc/pacman.d/hooks
cat >/etc/pacman.d/hooks/99-legion-style-reapply.hook <<EOF
[Trigger]
Operation = Install
Operation = Upgrade
Type = Package
Target = omarchy

[Action]
Description = Re-applying Legion OS Style.qml tokens after omarchy update...
When = PostTransaction
Exec = /usr/bin/python3 -c 'p="/usr/share/omarchy/shell/Commons/Style.qml"; import os; s=open(p).read(); s=s.replace("property int cornerRadius: 0","property int cornerRadius: 22").replace("property int gapsOut: 5","property int gapsOut: 14"); s=s.replace("property string fontFamily: \"monospace\"","property string fontFamily: \"monospace\"\n  readonly property string uiFont: \"Adwaita Sans\"") if "uiFont" not in s else s; open(p,"w").write(s)'
EOF

# 8. Install Hyprland asphalt tablet config + legion-autorotate systemd user unit
install -Dm755 "$REPO_ROOT/device/asphalt/asphalt-autorotate.sh" /usr/local/bin/legion-autorotate
install -Dm755 "$REPO_ROOT/device/asphalt/asphalt-refresh.sh" /usr/local/bin/asphalt-refresh
install -Dm755 "$REPO_ROOT/device/asphalt/asphalt-charge.sh" /usr/local/bin/asphalt-charge
install -Dm755 "$REPO_ROOT/device/asphalt/asphalt-usb-mux.sh" /usr/local/bin/asphalt-usb-mux

mkdir -p /etc/systemd/user
cat >/etc/systemd/user/legion-autorotate.service <<'EOF'
[Unit]
Description=Legion OS (TB320FC) iio-sensor-proxy auto-rotation daemon
After=graphical-session.target

[Service]
ExecStart=/usr/local/bin/legion-autorotate
Restart=on-failure
RestartSec=3

[Install]
WantedBy=graphical-session.target
EOF

sudo -u "$TARGET_USER" mkdir -p "$TARGET_HOME/.config/hypr/conf.d"
cp "$REPO_ROOT/device/asphalt/hypr-asphalt.conf" "$TARGET_HOME/.config/hypr/conf.d/50-legion-asphalt.conf"
chown -R "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.config/hypr"

echo "[asphalt-sys] System provisioning complete!"
echo "[asphalt-sys] Next steps as $TARGET_USER:"
echo "  1. Run: ./scripts/apply.sh"
echo "  2. Run: omamobile-set-pin   (set a real PIN & lock-on-start)"
echo "  3. Run: ./device/asphalt/slot-b-verify.sh"
