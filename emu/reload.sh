#!/bin/bash
# Pushes your latest repo edits (QML, themes, icons, configs, debloat) into the live VNC sandbox in ~2 seconds!
set -euo pipefail

NAME="omamobile-legion-emu"

docker exec -u root "$NAME" bash -c '
  TARGET_HOME=/home/oma bash /workspace/scripts/apply.sh
  chown -R oma:oma /home/oma/.config /home/oma/.local
'

docker exec "$NAME" bash -c '
  export HOME=/home/oma USER=oma XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-1 DISPLAY=:99 OMARCHY_PATH=/usr/share/omarchy
  export NIRI_SOCKET=$(ls "$XDG_RUNTIME_DIR"/niri.*.sock 2>/dev/null | head -n1 || true)

  # Ensure portrait 540x864 window fit
  WID=$(xdotool search --name "niri" 2>/dev/null | head -n1 || xdotool search --onlyvisible . 2>/dev/null | head -n1 || true)
  [ -n "$WID" ] && xdotool windowmove "$WID" 0 0 windowsize "$WID" 540 864 2>/dev/null || true

  # Ensure x11vnc is up (without WAYLAND_DISPLAY!)
  if ! pgrep -x x11vnc >/dev/null 2>&1; then
    env -u WAYLAND_DISPLAY x11vnc -display :99 -clip 540x864+0+0 -rfbport 5900 -forever -shared -passwd oma -defer 0 -wait 5 -noxdamage -bg -o /tmp/x11vnc.log
  fi

  pkill -x quickshell 2>/dev/null || true
  sleep 0.5
  BG=$(readlink -f "$HOME/.local/state/omarchy/current/background" 2>/dev/null || true)
  if ! pgrep -x quickshell >/dev/null 2>&1; then
    nohup bash -c "while true; do OMARCHY_STARTUP_BACKGROUND=\"$BG\" QS_DISABLE_FILE_WATCHER=1 QS_NO_RELOAD_POPUP=1 QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software QT_WAYLAND_FRAME_CALLBACK_TIMEOUT=5000 LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe quickshell -n -p /usr/share/omarchy/shell >>/tmp/qs-dev.log 2>&1; sleep 1; done" >/dev/null 2>&1 &
  fi
'
echo "[reload] Done! Check VNC (vnc://:oma@127.0.0.1:5900)."
