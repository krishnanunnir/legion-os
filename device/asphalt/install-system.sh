#!/bin/bash
# Privileged system-level provisioning for real Lenovo Legion Tab Gen 2 (TB320FC / asphalt)
# running Arch Linux ARM + Omarchy/Omamobile on Slot B.
# Do NOT run inside the Mac Docker emulator — run once on the real tablet as root (sudo).
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo $0" >&2; exit 1; }

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TARGET_USER="${SUDO_USER:-oma}"
if [ "$TARGET_USER" = "root" ] && id oma >/dev/null 2>&1; then
  TARGET_USER="oma"
fi
TARGET_HOME="$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f6 || true)"
TARGET_GROUP="$(id -gn "$TARGET_USER" 2>/dev/null || echo "$TARGET_USER")"
if [ -z "$TARGET_HOME" ] || [ ! -d "$TARGET_HOME" ]; then
  echo "[asphalt-sys] ERROR: Could not resolve home directory for user '$TARGET_USER'." >&2
  exit 1
fi

echo "[asphalt-sys] Provisioning TB320FC system layer for user=$TARGET_USER ($TARGET_HOME)..."

# 1. Install full daily tablet + hardware packages from apps/packages.list
bash "$REPO_ROOT/scripts/install-packages.sh"

# 2. Generate en_US.UTF-8 locale (fixes Qt/Python/GTK C-locale fallback warnings)
sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
echo 'LANG=en_US.UTF-8' >/etc/locale.conf

# 3. Enable NTP time sync, OOM killer, power profiles, Bluetooth, sensors, fstrim
for unit in systemd-timesyncd.service systemd-oomd.service power-profiles-daemon.service iio-sensor-proxy.service bluetooth.service fstrim.timer; do
  systemctl enable --now "$unit" || echo "[asphalt-sys] Warning: could not enable/start $unit" >&2
done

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

# Enable omamobile auto-sleep toggle (s2idle) in ~/.local/state/omarchy/toggles (where omamobile-sleepd reads it!)
sudo -u "$TARGET_USER" mkdir -p "$TARGET_HOME/.local/state/omarchy/toggles"
sudo -u "$TARGET_USER" touch "$TARGET_HOME/.local/state/omarchy/toggles/omamobile-sleep"

# 5. Per-SSID Wi-Fi MAC address randomization (privacy on public Wi-Fi)
mkdir -p /etc/NetworkManager/conf.d
cat >/etc/NetworkManager/conf.d/50-legion-mac-randomization.conf <<'EOF'
[device]
wifi.scan-rand-mac-address=yes

[connection]
wifi.cloned-mac-address=stable-ssid
EOF

# 6. Host firewall (ufw) — enable at boot too (ufw --force enable alone doesn't enable ufw.service on Arch!)
if command -v ufw >/dev/null 2>&1; then
  {
    ufw default deny incoming
    ufw default allow outgoing
    ufw limit ssh comment 'Rate-limited SSH'
    ufw --force enable
    systemctl enable ufw.service
  } || echo "[asphalt-sys] Warning: ufw configuration failed (non-fatal; check iptables/nftables kernel modules)" >&2
fi

# 7. SSH key-only hardening (01- drop-in for OpenSSH first-match-wins, validated with sshd -t)
AUTH_KEYS="$TARGET_HOME/.ssh/authorized_keys"
if [ -d /etc/ssh/sshd_config.d ]; then
  if [ -s "$AUTH_KEYS" ] && grep -Eq '^(ssh-|ecdsa-sha2-|sk-ssh-|sk-ecdsa-)' "$AUTH_KEYS"; then
    chown "$TARGET_USER:$TARGET_GROUP" "$TARGET_HOME/.ssh" "$AUTH_KEYS" 2>/dev/null || true
    chmod 700 "$TARGET_HOME/.ssh" 2>/dev/null || true
    chmod 600 "$AUTH_KEYS" 2>/dev/null || true
    rm -f /etc/ssh/sshd_config.d/50-legion-hardening.conf
    cat >/etc/ssh/sshd_config.d/01-legion-hardening.conf <<'EOF'
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
EOF
    if sshd -t 2>/dev/null; then
      systemctl reload sshd 2>/dev/null || true
      echo "[asphalt-sys] Hardened sshd (01-legion-hardening.conf validated with sshd -t)."
    else
      rm -f /etc/ssh/sshd_config.d/01-legion-hardening.conf
      echo "[asphalt-sys] WARNING: sshd -t failed; reverted SSH hardening drop-in to avoid lockout!" >&2
    fi
  else
    echo "[asphalt-sys] WARNING: $AUTH_KEYS has no valid SSH public keys — add your key, then re-run to disable password auth!"
  fi
fi

# 8. Protect custom asphalt kernel from pacman overwrites + pacman hook to keep Style.qml uiFont token
if ! grep -Eq '^[[:space:]]*IgnorePkg[[:space:]]*=.*\blinux-aarch64\b' /etc/pacman.conf; then
  sed -i '/^\[options\]/a IgnorePkg = linux-aarch64 linux-aarch64-headers' /etc/pacman.conf
fi

PATCH_STYLE_CMD='import os, tempfile; p="/usr/share/omarchy/shell/Commons/Style.qml"; s=open(p).read(); orig=s; s=s.replace("property int cornerRadius: 0","property int cornerRadius: 22").replace("property int gapsOut: 5","property int gapsOut: 14"); s=s.replace("property string fontFamily: \"monospace\"","property string fontFamily: \"monospace\"\n  readonly property string uiFont: \"Adwaita Sans\"") if "readonly property string uiFont:" not in s else s; (lambda fd,tmp: (os.fdopen(fd,"w").write(s), os.chmod(tmp,0o644), os.replace(tmp,p)))(*tempfile.mkstemp(dir=os.path.dirname(p),prefix=".Style.qml.")) if s!=orig else None'
if [ -f /usr/share/omarchy/shell/Commons/Style.qml ] && command -v python3 >/dev/null 2>&1; then
  python3 -c "$PATCH_STYLE_CMD" || echo "[asphalt-sys] Warning: initial Style.qml patch failed" >&2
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
Depends = python
Exec = /usr/bin/python3 -c '${PATCH_STYLE_CMD}'
EOF

# 9. Install hardware helpers + enabled legion-autorotate systemd user unit
install -Dm755 "$REPO_ROOT/device/asphalt/asphalt-autorotate.sh" /usr/local/bin/legion-autorotate
install -Dm755 "$REPO_ROOT/device/asphalt/asphalt-refresh.sh" /usr/local/bin/legion-refresh
install -Dm755 "$REPO_ROOT/device/asphalt/asphalt-charge.sh" /usr/local/bin/legion-charge
install -Dm755 "$REPO_ROOT/device/asphalt/asphalt-usb-mux.sh" /usr/local/bin/legion-usb-mux

mkdir -p /etc/systemd/user
cat >/etc/systemd/user/legion-autorotate.service <<'EOF'
[Unit]
Description=Legion OS (TB320FC) iio-sensor-proxy auto-rotation daemon
After=graphical-session.target
StartLimitIntervalSec=60
StartLimitBurst=5

[Service]
ExecStart=/usr/local/bin/legion-autorotate
Restart=on-failure
RestartSec=3

[Install]
WantedBy=graphical-session.target
EOF
systemctl --global enable legion-autorotate.service 2>/dev/null || true

# 10. Install Hyprland 0.57+ Lua tablet config (~/.config/hypr/asphalt.lua) and wire into hyprland.lua
sudo -u "$TARGET_USER" mkdir -p "$TARGET_HOME/.config/hypr"
install -m 644 -o "$TARGET_USER" -g "$TARGET_GROUP" "$REPO_ROOT/device/asphalt/hypr-asphalt.lua" "$TARGET_HOME/.config/hypr/asphalt.lua"
HYPR_MAIN="$TARGET_HOME/.config/hypr/hyprland.lua"
if [ -f "$HYPR_MAIN" ] && ! grep -q 'hypr\.asphalt' "$HYPR_MAIN"; then
  printf '\n-- Legion OS (TB320FC / asphalt) hardware overrides\npcall(require, "hypr.asphalt")\n' >>"$HYPR_MAIN"
  chown "$TARGET_USER:$TARGET_GROUP" "$HYPR_MAIN"
fi

echo "[asphalt-sys] System provisioning complete!"
echo "[asphalt-sys] Next steps as $TARGET_USER:"
echo "  1. Run: ./scripts/apply.sh"
echo "  2. Run: omamobile-set-pin   (set a real PIN & lock-on-start)"
echo "  3. Run: sudo ./device/asphalt/slot-b-verify.sh"
