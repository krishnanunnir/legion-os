#!/bin/bash
# Comprehensive Slot B hardware & daily-readiness verification gate for TB320FC (asphalt).
# Run directly on the real Lenovo Legion Tab Gen 2 after booting Slot B.
set -uo pipefail

pass() { printf '\033[32m[PASS]\033[0m %s\n' "$1"; }
warn() { printf '\033[33m[WARN]\033[0m %s\n' "$1"; }
fail() { printf '\033[31m[FAIL]\033[0m %s\n' "$1"; }

echo "=== Legion OS (TB320FC / asphalt) Slot B Hardware Verification ==="
echo "Kernel: $(uname -a)"
echo "Model:  $(tr -d '\0' </proc/device-tree/model 2>/dev/null || echo unknown)"
echo

# 1. Locale & Time
if locale | grep -qi 'UTF-8'; then pass "UTF-8 locale active ($(locale | grep '^LANG='))"; else fail "Non-UTF-8 locale"; fi
if systemctl is-active --quiet systemd-timesyncd 2>/dev/null; then pass "systemd-timesyncd NTP active"; else warn "systemd-timesyncd inactive"; fi

# 2. GPU / Turnip / 144Hz Display
if command -v vulkaninfo >/dev/null 2>&1 && vulkaninfo --summary 2>/dev/null | grep -qi 'Turnip\|Adreno'; then
  pass "Mesa Turnip Vulkan (Adreno 730) detected"
else
  warn "Turnip Vulkan not detected (install vulkan-freedreno + vulkan-tools to verify)"
fi
if [ -d /sys/class/drm ]; then
  MODES=$(cat /sys/class/drm/card*-DSI-*/modes 2>/dev/null | tr '\n' ' ' || true)
  [ -n "$MODES" ] && pass "DSI panel modes: $MODES" || warn "No DSI modes found in /sys/class/drm"
fi

# 3. Battery & Charge Control (qcom-battmgr)
for ps in /sys/class/power_supply/*; do
  [ -d "$ps" ] || continue
  name=$(basename "$ps")
  type=$(cat "$ps/type" 2>/dev/null || true)
  if [ "$type" = "Battery" ]; then
    cap=$(cat "$ps/capacity" 2>/dev/null || echo "?")
    st=$(cat "$ps/status" 2>/dev/null || echo "?")
    pass "Battery $name: ${cap}% ($st)"
    for knob in charge_control_end_threshold charge_behaviour input_suspend; do
      [ -e "$ps/$knob" ] && pass "  Charge knob available: $knob=$(cat "$ps/$knob" 2>/dev/null)" || warn "  Charge knob missing: $knob"
    done
  fi
done

# 4. Deep sleep (s2idle) & Power-key IRQ name (critical for omamobile-sleepd wake!)
MEM_SLEEP=$(cat /sys/power/mem_sleep 2>/dev/null || echo "unavailable")
echo "$MEM_SLEEP" | grep -q '\[s2idle\]' && pass "s2idle active: $MEM_SLEEP" || warn "s2idle not default: $MEM_SLEEP"
PON_IRQ=$(grep -Ei 'pon|pwr|power|key' /proc/interrupts 2>/dev/null | head -n 5 || true)
[ -n "$PON_IRQ" ] && echo "  Power/Key IRQs (verify omamobile-sleepd regex matches):" && echo "$PON_IRQ" | sed 's/^/    /' || warn "No power key IRQ matched"

# 5. Thermals
ZONES=$(ls -d /sys/class/thermal/thermal_zone* 2>/dev/null | wc -l)
[ "$ZONES" -gt 0 ] && pass "Thermal zones present: $ZONES (verify skin-temp trips under load!)" || fail "No thermal zones exposed!"

# 6. Speakers & Persist calibration safety
if [ -d /usr/share/alsa/ucm2 ] && find /usr/share/alsa/ucm2 -iname '*asphalt*' -o -iname '*sm8475*' 2>/dev/null | grep -q .; then
  pass "ALSA UCM2 profile found for asphalt/sm8475"
else
  warn "No asphalt/sm8475 ALSA UCM2 profile found — keep speaker volume low until calibrated!"
fi
if ls "$(dirname "$0")/backups"/persist-*.img >/dev/null 2>&1; then
  pass "Local persist partition backup exists"
else
  fail "No local persist backup in device/asphalt/backups/ — run backup-persist.sh!"
fi

# 7. Sensors (iio-sensor-proxy) & Stylus (NT36523N)
if busctl get-property net.hadess.SensorProxy /net/hadess/SensorProxy net.hadess.SensorProxy HasAccelerometer 2>/dev/null | grep -q true; then
  pass "iio-sensor-proxy accelerometer active"
else
  warn "iio-sensor-proxy accelerometer not detected"
fi
if grep -Eqi 'novatek|nt36523|stylus|pen' /proc/bus/input/devices 2>/dev/null; then
  pass "NT36523N touch/stylus input device enumerated"
else
  warn "NT36523N touch/stylus not found in /proc/bus/input/devices"
fi

# 8. Hardware Video Decode (Iris VPU20 V4L2M2M) & Camera
if ls /dev/video* >/dev/null 2>&1; then
  pass "V4L2 video nodes present: $(ls /dev/video* | tr '\n' ' ')"
else
  warn "No /dev/video* devices (VPU20/CamSS)"
fi

# 9. Waydroid kernel support
if [ -e /dev/binderfs/binder ] || grep -q binder /proc/filesystems 2>/dev/null; then
  pass "Kernel binder/binderfs available for Waydroid"
else
  warn "binderfs not detected in kernel"
fi

# 10. Security & Reliability (ufw, sshd, oomd, sleepd)
if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi 'Status: active'; then
  pass "ufw firewall active"
else
  warn "ufw firewall not active (run device/asphalt/install-system.sh)"
fi
if systemctl is-active --quiet systemd-oomd 2>/dev/null; then pass "systemd-oomd active"; else warn "systemd-oomd inactive"; fi
if [ -e "$HOME/.local/state/omamobile/toggles/lock-hide-notification-text" ]; then
  pass "Lockscreen notification text hidden"
else
  warn "Lockscreen notification privacy toggle missing"
fi
echo "=== Verification complete ==="
