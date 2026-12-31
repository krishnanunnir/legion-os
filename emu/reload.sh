#!/bin/bash
# Pushes your latest repo edits (QML, themes, icons, configs, debloat) into the
# live VNC sandbox in ~2 seconds with bounded log rotation and single-supervisor hygiene.
# Usage: ./emu/reload.sh [--reset-configs]
set -euo pipefail

NAME="omamobile-legion-emu"
APPLY_ARGS=("$@")

docker exec -u root "$NAME" bash -c "
  set -euo pipefail
  TARGET_HOME=/home/oma bash /workspace/scripts/apply.sh ${APPLY_ARGS[*]:-}
  chown -R oma:oma /home/oma/.config /home/oma/.local
"

docker exec -i "$NAME" bash -s <<'REMOTE'
set -euo pipefail
export HOME=/home/oma USER=oma XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-1 DISPLAY=:99 OMARCHY_PATH=/usr/share/omarchy
export LANG=C.UTF-8 LC_ALL=C.UTF-8
if locale -a 2>/dev/null | grep -qi '^en_US\.utf8$'; then
  export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
fi
export NIRI_SOCKET=$(ls "$XDG_RUNTIME_DIR"/niri.*.sock 2>/dev/null | head -n1 || true)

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
  env -u WAYLAND_DISPLAY x11vnc -display :99 -clip "${W}x${H}+0+0" -rfbport 5900 -forever -shared -passwd oma -defer 0 -wait 5 -noxdamage -bg -o /tmp/x11vnc.log
fi

# Ensure squeekboard OSK is running in the live sandbox
if command -v squeekboard >/dev/null 2>&1 && ! pgrep -x squeekboard >/dev/null 2>&1; then
  gsettings set org.gnome.desktop.a11y.applications screen-keyboard-enabled true 2>/dev/null || true
  nohup env WAYLAND_DISPLAY="$WAYLAND_DISPLAY" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-}" squeekboard >/tmp/squeekboard.log 2>&1 </dev/null &
fi

# Stop any prior supervisor loops + quickshell cleanly (including legacy while-true loops)
if [ -f /tmp/qs-supervisor.pid ]; then
  OLD_SUP=$(cat /tmp/qs-supervisor.pid 2>/dev/null || true)
  [ -n "$OLD_SUP" ] && kill "$OLD_SUP" 2>/dev/null || true
  rm -f /tmp/qs-supervisor.pid
fi
pkill -f '/tmp/qs-supervisor.sh' 2>/dev/null || true
pkill -f 'while true; do OMARCHY_STARTUP_BACKGROUND=' 2>/dev/null || true
pkill -x quickshell 2>/dev/null || true
pkill -f 'omamobile-call-watch' 2>/dev/null || true
pkill -f 'omamobile-cell-watch' 2>/dev/null || true
for _ in $(seq 1 25); do
  pgrep -x quickshell >/dev/null 2>&1 || break
  sleep 0.1
done

# Truncate log on reload so /tmp/qs-dev.log never grows unbounded
: >/tmp/qs-dev.log
BG=$(readlink -f "$HOME/.local/state/omarchy/current/background" 2>/dev/null || true)
cat >/tmp/qs-supervisor.sh <<EOF
#!/bin/bash
echo \$\$ >/tmp/qs-supervisor.pid
restarts=0
while [ "\$restarts" -lt 20 ]; do
  OMARCHY_STARTUP_BACKGROUND="$BG" \
  QS_DISABLE_FILE_WATCHER=1 QS_NO_RELOAD_POPUP=1 \
  QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software \
  QT_WAYLAND_FRAME_CALLBACK_TIMEOUT=5000 \
  LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe \
  MESA_LOADER_DRIVER_OVERRIDE=llvmpipe \
  LANG="$LANG" LC_ALL="$LC_ALL" \
  NIRI_SOCKET="$NIRI_SOCKET" \
  DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-}" \
    quickshell -n -p /usr/share/omarchy/shell >>/tmp/qs-dev.log 2>&1
  restarts=\$((restarts + 1))
  sleep 1
done
EOF
chmod +x /tmp/qs-supervisor.sh
nohup /tmp/qs-supervisor.sh >/dev/null 2>&1 </dev/null &
REMOTE
echo "[reload] Done! Check VNC (vnc://:oma@127.0.0.1:5900)."
