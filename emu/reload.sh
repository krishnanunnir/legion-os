#!/bin/bash
# Pushes your latest repo edits (QML, themes, icons, configs, debloat) into the
# live VNC sandbox in ~2 seconds with bounded log rotation and single-supervisor hygiene.
# Usage: ./emu/reload.sh [--reset-configs]
set -euo pipefail

NAME="omamobile-legion-emu"
APPLY_ARGS=("$@")

docker exec -i -u root "$NAME" bash -s -- "${APPLY_ARGS[@]}" <<'APPLY_REMOTE'
set -euo pipefail
TARGET_HOME=/home/oma bash /workspace/scripts/apply.sh "$@"
chown -R oma:oma /home/oma/.config /home/oma/.local
APPLY_REMOTE

docker exec -i "$NAME" bash -s <<'REMOTE'
set -euo pipefail
exec 9>/tmp/qs-reload.lock
if command -v flock >/dev/null 2>&1; then
  flock -w 15 9 || { echo "[reload] Another reload is stuck" >&2; exit 1; }
fi

export HOME=/home/oma USER=oma XDG_RUNTIME_DIR=/run/user/1000 DISPLAY=:99 OMARCHY_PATH=/usr/share/omarchy
WAYLAND_SOCK=$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -type s -name 'wayland-[0-9]*' 2>/dev/null | sort | head -n1 || true)
export WAYLAND_DISPLAY="${WAYLAND_SOCK:+$(basename "$WAYLAND_SOCK")}"
export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}"
export LANG=C.UTF-8 LC_ALL=C.UTF-8
if locale -a 2>/dev/null | grep -qi '^en_US\.utf8$'; then
  export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
fi
export NIRI_SOCKET=$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -type s -name 'niri.*.sock' 2>/dev/null | sort | head -n1 || true)

# Inherit live session DBUS_SESSION_BUS_ADDRESS from Niri so D-Bus services & IPC connect cleanly
NIRI_PID=$(pgrep -x niri | head -n1 || true)
if [ -n "$NIRI_PID" ] && [ -r "/proc/$NIRI_PID/environ" ]; then
  DBUS_ADDR=$(tr '\0' '\n' <"/proc/$NIRI_PID/environ" | awk -F= '$1=="DBUS_SESSION_BUS_ADDRESS"{sub(/^[^=]*=/,""); print; exit}' || true)
  [ -n "$DBUS_ADDR" ] && export DBUS_SESSION_BUS_ADDRESS="$DBUS_ADDR"
fi

# Match current Xvfb screen dimensions (supports both 540x864 portrait and 864x540 landscape)
RES=$(xdpyinfo -display :99 2>/dev/null | awk '/dimensions:/{print $2; exit}' || echo "540x864")
W="${RES%x*}"
H="${RES#*x}"
WID=$(xdotool search --name "niri" 2>/dev/null | head -n1 || xdotool search --onlyvisible . 2>/dev/null | head -n1 || true)
[ -n "$WID" ] && xdotool windowmove "$WID" 0 0 windowsize "$WID" "$W" "$H" 2>/dev/null || true

# Ensure x11vnc is up (without WAYLAND_DISPLAY!)
if ! pgrep -x x11vnc >/dev/null 2>&1; then
  env -u WAYLAND_DISPLAY x11vnc -display :99 -clip "${W}x${H}+0+0" -rfbport 5900 -forever -shared -passwd oma -defer 0 -wait 5 -noxdamage -bg -o /tmp/x11vnc.log 9>&-
fi

# Ensure squeekboard OSK is running in the live sandbox
if command -v squeekboard >/dev/null 2>&1 && ! pgrep -x squeekboard >/dev/null 2>&1; then
  gsettings set org.gnome.desktop.a11y.applications screen-keyboard-enabled true 2>/dev/null || true
  nohup env WAYLAND_DISPLAY="$WAYLAND_DISPLAY" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-}" squeekboard >/tmp/squeekboard.log 2>&1 </dev/null 9>&- &
fi

# Stop any prior supervisor loops, quickshell, and orphaned helper watchers cleanly
if [ -f /tmp/qs-supervisor.pid ]; then
  OLD_SUP=$(cat /tmp/qs-supervisor.pid 2>/dev/null || true)
  if [ -n "$OLD_SUP" ] && [ -r "/proc/$OLD_SUP/cmdline" ] && tr '\0' ' ' <"/proc/$OLD_SUP/cmdline" | grep -q 'qs-supervisor.sh'; then
    kill "$OLD_SUP" 2>/dev/null || true
  fi
  rm -f /tmp/qs-supervisor.pid
fi
pkill -f '/tmp/qs-supervisor.sh' 2>/dev/null || true
pkill -f 'while true; do OMARCHY_STARTUP_BACKGROUND=' 2>/dev/null || true
pkill -x quickshell 2>/dev/null || true
pkill -f 'omamobile-call-watch' 2>/dev/null || true
pkill -f 'omamobile-cell-watch' 2>/dev/null || true
pkill -f 'omamobile-osk-watch' 2>/dev/null || true
for _ in $(seq 1 25); do
  pgrep -x quickshell >/dev/null 2>&1 || break
  sleep 0.1
done
if pgrep -x quickshell >/dev/null 2>&1; then
  pkill -9 -x quickshell 2>/dev/null || true
  sleep 0.2
fi

# Rotate previous log once and truncate live log so /tmp/qs-dev.log stays bounded
[ -s /tmp/qs-dev.log ] && cp /tmp/qs-dev.log /tmp/qs-dev.log.prev 2>/dev/null || true
: >/tmp/qs-dev.log
BG=$(readlink -f "$HOME/.local/state/omarchy/current/background" 2>/dev/null || true)
{
  printf '#!/bin/bash\n'
  printf 'echo $$ >/tmp/qs-supervisor.pid\n'
  printf 'export OMARCHY_STARTUP_BACKGROUND=%q\n' "$BG"
  printf 'export LANG=%q LC_ALL=%q\n' "$LANG" "$LC_ALL"
  printf 'export WAYLAND_DISPLAY=%q NIRI_SOCKET=%q\n' "$WAYLAND_DISPLAY" "${NIRI_SOCKET:-}"
  printf 'export DBUS_SESSION_BUS_ADDRESS=%q\n' "${DBUS_SESSION_BUS_ADDRESS:-}"
  cat <<'SUP'
export QS_DISABLE_FILE_WATCHER=1 QS_NO_RELOAD_POPUP=1
export QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software
export QT_WAYLAND_FRAME_CALLBACK_TIMEOUT=5000
export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe
export MESA_LOADER_DRIVER_OVERRIDE=llvmpipe
restarts=0
while [ "$restarts" -lt 20 ]; do
  quickshell -n -p /usr/share/omarchy/shell >>/tmp/qs-dev.log 2>&1
  restarts=$((restarts + 1))
  sleep 1
done
SUP
} >/tmp/qs-supervisor.sh
chmod +x /tmp/qs-supervisor.sh
nohup /tmp/qs-supervisor.sh >/dev/null 2>&1 </dev/null 9>&- &
REMOTE
echo "[reload] Done! Check VNC (vnc://:oma@127.0.0.1:5900)."
