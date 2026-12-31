#!/bin/bash
set -euo pipefail

export HOME=/home/oma
export USER=oma
if locale -a 2>/dev/null | grep -qi '^en_US\.utf8$'; then
  export LANG=en_US.UTF-8
  export LC_ALL=en_US.UTF-8
else
  export LANG=C.UTF-8
  export LC_ALL=C.UTF-8
fi
export XDG_RUNTIME_DIR=/run/user/1000
export XDG_SESSION_TYPE=wayland
export XDG_CURRENT_DESKTOP=niri
export OMARCHY_PATH=/usr/share/omarchy

# Software GL (llvmpipe) + Qt software backend (explicitly supported by Omamobile patches 0045/0046)
export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=llvmpipe
export MESA_LOADER_DRIVER_OVERRIDE=llvmpipe
export QT_QPA_PLATFORM=wayland
export QT_QUICK_BACKEND=software
export QT_WAYLAND_FRAME_CALLBACK_TIMEOUT=5000
export GDK_BACKEND=wayland
export QT_IM_MODULE=wayland
export GTK_IM_MODULE=wayland

# Lenovo Legion Tab Gen 2 (TB320FC) exact 16:10 aspect ratio:
# Portrait: 540x864 @ 1.0x (fits MacBook screen cleanly, mirrors 1600x2560 @ 3.2x)
# Landscape: 864x540 @ 1.0x
export EMU_W="${EMU_W:-540}"
export EMU_H="${EMU_H:-864}"
export EMU_SCALE="${EMU_SCALE:-1.0}"
export EMU_THEME="${EMU_THEME:-catppuccin}"

mkdir -p "$XDG_RUNTIME_DIR" "$HOME/.config/omarchy/themes" "$HOME/.config/niri" "$HOME/.local/state/omarchy" "$HOME/.cache"
chmod 700 "$XDG_RUNTIME_DIR"

exec dbus-run-session -- bash -lc '
  set -euo pipefail
  # 1. Seed Omarchy config, theme, wallpaper, and Omamobile shell profile
  if [ -d "$OMARCHY_PATH/config" ] && [ ! -f "$HOME/.config/omarchy/shell.json" ]; then
    cp -rn "$OMARCHY_PATH/config/." "$HOME/.config/" 2>/dev/null || true
  fi
  omarchy-theme-set "$EMU_THEME" >/tmp/theme-set.log 2>&1 || true
  omamobile-setup-user >/tmp/setup-user.log 2>&1 || true

  # Ensure current background symlink exists
  if [ ! -e "$HOME/.local/state/omarchy/current/background" ]; then
    BG_CAND=$(find "$HOME/.local/state/omarchy/current/theme/backgrounds" "$OMARCHY_PATH/themes" -type f \( -name "*.jpg" -o -name "*.png" -o -name "*.webp" \) 2>/dev/null | head -n1 || true)
    if [ -n "$BG_CAND" ]; then
      mkdir -p "$HOME/.local/state/omarchy/current"
      ln -sf "$BG_CAND" "$HOME/.local/state/omarchy/current/background"
    fi
  fi

  # 2. Clean Niri config sized for Legion Tab Gen 2 with mobile keybinds
  cat >"$HOME/.config/niri/config.kdl" <<KDL
hotkey-overlay {
    skip-at-startup
}
prefer-no-csd
layout {
    gaps 0
    default-column-width { proportion 1.0; }
    focus-ring { off; }
    border { off; }
}
output "winit" {
    scale ${EMU_SCALE}
}
window-rule {
    open-maximized true
}
binds {
    Super+H { close-window; }
    XF86AudioRaiseVolume allow-when-locked=true { spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "5%+"; }
    XF86AudioLowerVolume allow-when-locked=true { spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "5%-"; }
    XF86AudioMute allow-when-locked=true { spawn "wpctl" "set-mute" "@DEFAULT_AUDIO_SINK@" "toggle"; }
}
KDL

  # 3. Start Xvfb at exact requested resolution + x11vnc on :5900 for interactive viewing
  rm -f /tmp/.X99-lock /tmp/.X11-unix/X99
  Xvfb :99 -screen 0 "${EMU_W}x${EMU_H}x24" -ac >/tmp/xvfb.log 2>&1 &
  for _ in $(seq 1 40); do
    [ -S /tmp/.X11-unix/X99 ] && break
    sleep 0.1
  done
  env -u WAYLAND_DISPLAY x11vnc -display :99 -clip "${EMU_W}x${EMU_H}+0+0" -rfbport 5900 -forever -shared -passwd oma -defer 0 -wait 5 -noxdamage -bg -o /tmp/x11vnc.log || true

  # 4. Start Niri Wayland compositor filling the Xvfb screen
  WINIT_X11_SCALE_FACTOR=1 DISPLAY=:99 niri >/tmp/niri.log 2>&1 &
  NIRI_PID=$!
  WAYLAND_SOCK=""
  for _ in $(seq 1 60); do
    WAYLAND_SOCK=$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -type s -name "wayland-[0-9]*" 2>/dev/null | sort | head -n1 || true)
    [ -n "$WAYLAND_SOCK" ] && break
    sleep 0.25
  done
  if [ -z "$WAYLAND_SOCK" ]; then
    echo "[emu] ERROR: Wayland socket did not appear" >&2
    exit 1
  fi
  export WAYLAND_DISPLAY="$(basename "$WAYLAND_SOCK")"
  NIRI_SOCK=$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -type s -name "niri.*.sock" 2>/dev/null | sort | head -n1 || true)
  [ -n "$NIRI_SOCK" ] && export NIRI_SOCKET="$NIRI_SOCK"
  dbus-update-activation-environment --all WAYLAND_DISPLAY XDG_CURRENT_DESKTOP NIRI_SOCKET LANG LC_ALL 2>/dev/null || true

  # 5. Start squeekboard OSK so text input is testable inside the VNC dev loop
  if command -v squeekboard >/dev/null 2>&1; then
    gsettings set org.gnome.desktop.a11y.applications screen-keyboard-enabled true 2>/dev/null || true
    nohup squeekboard >/tmp/squeekboard.log 2>&1 </dev/null &
  fi

  # 6. Launch Omarchy + Omamobile shell (Quickshell)
  BG=$(readlink -f "$HOME/.local/state/omarchy/current/background" 2>/dev/null || true)
  echo "[emu] Launching Omamobile shell (theme=${EMU_THEME}, bg=$BG, ${EMU_W}x${EMU_H} @ ${EMU_SCALE}x, LANG=$LANG)..."
  OMARCHY_STARTUP_BACKGROUND="$BG" QS_DISABLE_FILE_WATCHER=1 QS_NO_RELOAD_POPUP=1 \
    quickshell -n -p "$OMARCHY_PATH/shell" >/tmp/omarchy-shell.log 2>&1 &

  echo "[emu] READY! Connect via VNC at vnc://127.0.0.1:5900"
  wait $NIRI_PID
'
