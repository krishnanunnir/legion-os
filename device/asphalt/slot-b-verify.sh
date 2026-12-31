#!/bin/bash
# Comprehensive Slot B hardware & daily-readiness verification gate for TB320FC (asphalt).
# Exits non-zero if any [FAIL] check fails. Run on real Lenovo Legion Tab Gen 2 after booting Slot B.
set -uo pipefail

PASS=0
WARN=0
FAIL=0

pass() { PASS=$((PASS + 1)); printf '\033[32m[PASS]\033[0m %s\n' "$1"; }
warn() { WARN=$((WARN + 1)); printf '\033[33m[WARN]\033[0m %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf '\033[31m[FAIL]\033[0m %s\n' "$1"; }

USER_HOME="${HOME:-$(getent passwd "${SUDO_USER:-$(id -un)}" 2>/dev/null | cut -d: -f6 || echo /root)}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=== Legion OS (TB320FC / asphalt) Slot B Hardware Verification ==="
echo "Kernel: $(uname -a)"
echo "Model:  $(tr -d '\0' </proc/device-tree/model 2>/dev/null || echo unknown)"
echo

# 1. Locale & Time
LANG_LINE=$(locale 2>/dev/null | awk -F= '$1=="LANG"{print $2; exit}' || true)
if printf '%s' "$LANG_LINE" | grep -qi 'UTF-8\|utf8'; then
  pass "UTF-8 locale active (LANG=$LANG_LINE)"
else
  fail "Non-UTF-8 LANG (${LANG_LINE:-unset})"
fi
if systemctl is-active --quiet systemd-timesyncd 2>/dev/null; then pass "systemd-timesyncd NTP active"; else warn "systemd-timesyncd inactive"; fi

# 2. GPU / Turnip / 144Hz Display
if command -v vulkaninfo >/dev/null 2>&1; then
  VINFO=$(vulkaninfo --summary 2>/dev/null || true)
  if printf '%s' "$VINFO" | grep -qi 'Turnip\|Adreno'; then
    pass "Mesa Turnip Vulkan (Adreno 730) detected"
  else
    warn "Turnip Vulkan not detected in vulkaninfo --summary"
  fi
else
  warn "vulkaninfo not installed (install vulkan-tools to verify Turnip)"
fi
if [ -d /sys/class/drm ]; then
  MODES=$(cat /sys/class/drm/card*-DSI-*/modes 2>/dev/null | tr '\n' ' ' | xargs || true)
  [ -n "$MODES" ] && pass "DSI panel modes: $MODES" || warn "No DSI modes found in /sys/class/drm"
else
  warn "/sys/class/drm unavailable"
fi

# 3. Battery & Charge Control (qcom-battmgr)
BAT_FOUND=0
for ps in /sys/class/power_supply/*; do
  [ -d "$ps" ] || continue
  name=$(basename "$ps")
  type=$(cat "$ps/type" 2>/dev/null || true)
  if [ "$type" = "Battery" ]; then
    BAT_FOUND=1
    cap=$(cat "$ps/capacity" 2>/dev/null || echo "?")
    st=$(cat "$ps/status" 2>/dev/null || echo "?")
    pass "Battery $name: ${cap}% ($st)"
    for knob in charge_control_end_threshold charge_behaviour input_suspend; do
      if [ -r "$ps/$knob" ]; then
        pass "  Power knob available: $knob=$(cat "$ps/$knob" 2>/dev/null || echo unreadable)"
      else
        warn "  Power knob missing: $knob"
      fi
    done
  fi
done
[ "$BAT_FOUND" -eq 1 ] || fail "No Battery power_supply node found (qcom-battmgr not probed!)"

# 4. Deep sleep (s2idle) & Power-key IRQ name (critical for omamobile-sleepd wake!)
MEM_SLEEP=$(cat /sys/power/mem_sleep 2>/dev/null || echo "unavailable")
if printf '%s' "$MEM_SLEEP" | grep -q '\[s2idle\]'; then
  pass "s2idle active: $MEM_SLEEP"
else
  warn "s2idle not default: $MEM_SLEEP"
fi
if [ -e "$USER_HOME/.local/state/omarchy/toggles/omamobile-sleep" ]; then
  pass "omamobile-sleep auto-sleep toggle enabled"
else
  warn "omamobile-sleep toggle missing in $USER_HOME/.local/state/omarchy/toggles/"
fi
PON_IRQ=$(grep -Ei 'pon|pwr|power|key' /proc/interrupts 2>/dev/null || true)
if [ -n "$PON_IRQ" ]; then
  echo "  Power/Key IRQs (verify omamobile-sleepd regex matches):"
  printf '%s\n' "$PON_IRQ" | head -n 10 | sed 's/^/    /'
else
  warn "No power key IRQ matched in /proc/interrupts"
fi

# 5. Thermals
ZONES=$(find /sys/class/thermal -maxdepth 1 -name 'thermal_zone*' 2>/dev/null | wc -l | tr -d '[:space:]')
[ "${ZONES:-0}" -gt 0 ] && pass "Thermal zones present: $ZONES (verify skin-temp trips under load!)" || fail "No thermal zones exposed!"

# 6. Speakers & Persist calibration safety
UCM_MATCH=$(find /usr/share/alsa/ucm2 -iname '*asphalt*' -o -iname '*sm8475*' 2>/dev/null || true)
if [ -n "$UCM_MATCH" ]; then
  pass "ALSA UCM2 profile found for asphalt/sm8475"
else
  warn "No asphalt/sm8475 ALSA UCM2 profile found — keep speaker volume low until calibrated!"
fi
PERSIST_IMG=$(ls -t "$SCRIPT_DIR/backups"/persist-*.img 2>/dev/null | head -n1 || true)
if [ -n "$PERSIST_IMG" ] && [ "$(wc -c <"$PERSIST_IMG" | tr -d '[:space:]')" -ge 1048576 ]; then
  pass "Local persist partition backup exists: $(basename "$PERSIST_IMG")"
else
  fail "No valid persist backup (>=1 MiB) in $SCRIPT_DIR/backups/ — run backup-persist.sh!"
fi

# 7. Sensors (iio-sensor-proxy) & Stylus (NT36523N)
ACCEL_PROP=$(busctl get-property net.hadess.SensorProxy /net/hadess/SensorProxy net.hadess.SensorProxy HasAccelerometer 2>/dev/null || true)
if printf '%s' "$ACCEL_PROP" | grep -q 'true'; then
  pass "iio-sensor-proxy accelerometer active"
else
  warn "iio-sensor-proxy accelerometer not detected"
fi
if grep -Eqi 'novatek|nt36523|stylus|pen' /proc/bus/input/devices 2>/dev/null; then
  pass "NT36523N touch/stylus input device enumerated"
else
  warn "NT36523N touch/stylus not found in /proc/bus/input/devices"
fi

# 8. Hardware Video Decode (V4L2M2M) & Camera
V4L_NODES=$(ls /dev/video* 2>/dev/null | tr '\n' ' ' | xargs || true)
if [ -n "$V4L_NODES" ]; then
  pass "V4L2 /dev/video* nodes present: $V4L_NODES (verify Venus/Iris M2M with v4l2-ctl --list-devices)"
else
  warn "No /dev/video* devices (VPU20/CamSS)"
fi

# 9. Waydroid kernel support
if [ -e /dev/binderfs/binder-control ] || [ -e /dev/binderfs/binder ] || grep -qw binder /proc/filesystems 2>/dev/null; then
  pass "Kernel binder/binderfs available for Waydroid"
else
  warn "binderfs not detected in kernel"
fi

# 10. Security & Reliability (ufw, sshd, oomd, lock privacy)
if command -v ufw >/dev/null 2>&1; then
  if [ "$(id -u)" -ne 0 ]; then
    warn "Skipping ufw status check (run with sudo to inspect firewall state)"
  else
    UFW_OUT=$(ufw status 2>/dev/null || true)
    if printf '%s' "$UFW_OUT" | grep -qi 'Status: active'; then
      pass "ufw firewall active"
    else
      warn "ufw firewall not active (run device/asphalt/install-system.sh)"
    fi
  fi
else
  warn "ufw not installed"
fi
if [ -f /etc/ssh/sshd_config.d/01-legion-hardening.conf ]; then
  pass "sshd key-only hardening drop-in present"
else
  warn "sshd hardening drop-in not installed (add ~/.ssh/authorized_keys and re-run install-system.sh)"
fi
if systemctl is-active --quiet systemd-oomd 2>/dev/null; then pass "systemd-oomd active"; else warn "systemd-oomd inactive"; fi
if [ -e "$USER_HOME/.local/state/omarchy/toggles/lock-hide-notification-text" ]; then
  pass "Lockscreen notification text hidden"
else
  warn "Lockscreen notification privacy toggle missing in $USER_HOME/.local/state/omarchy/toggles/"
fi

echo
echo "=== Summary: PASS=$PASS WARN=$WARN FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
