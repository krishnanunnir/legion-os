#!/bin/bash
# Applies this repo's personal OS layer (plugins, theme, icons, configs, debloat,
# privacy/media defaults) to the current user's $HOME — works identically inside
# Docker VNC AND on real TB320FC hardware.
#
# Usage:
#   ./scripts/apply.sh                  # Preserves existing user home/qs/shell configs
#   ./scripts/apply.sh --reset-configs  # Overwrites configs from repo (backs up old to .bak)
set -euo pipefail

RESET_CONFIGS=0
for arg in "$@"; do
  case "$arg" in
    --reset-configs) RESET_CONFIGS=1 ;;
    *) echo "Usage: $0 [--reset-configs]" >&2; exit 2 ;;
  esac
done

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_HOME="$(cd "${TARGET_HOME:-$HOME}" && pwd)"
export HOME="$TARGET_HOME"
export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}"

echo "[legion-os] Applying config from $REPO_ROOT -> $TARGET_HOME (reset_configs=$RESET_CONFIGS)"

# 1. Optional Style.qml rounding + uiFont token (plugins also carry safe Adwaita Sans
#    fallbacks so non-root tablet deploys never fail or break UI if Style.qml isn't writable).
STYLE_QML="/usr/share/omarchy/shell/Commons/Style.qml"
if [ -f "$STYLE_QML" ] && [ -w "$STYLE_QML" ] && command -v python3 >/dev/null 2>&1; then
  python3 - "$STYLE_QML" <<'PY'
import os, sys, tempfile
p = sys.argv[1]
with open(p) as f:
    s = f.read()
orig = s
s = s.replace("property int cornerRadius: 0", "property int cornerRadius: 22")
s = s.replace("property int gapsOut: 5", "property int gapsOut: 14")
if 'readonly property string uiFont:' not in s and 'property string fontFamily: "monospace"' in s:
    s = s.replace(
        'property string fontFamily: "monospace"',
        'property string fontFamily: "monospace"\n  readonly property string uiFont: "Adwaita Sans"'
    )
if s != orig:
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(p), prefix=".Style.qml.")
    with os.fdopen(fd, "w") as f:
        f.write(s)
    os.chmod(tmp, 0o644)
    os.replace(tmp, p)
PY
elif [ -f "$STYLE_QML" ] && ! [ -w "$STYLE_QML" ]; then
  echo "[legion-os] Note: $STYLE_QML is read-only (non-root); plugins use built-in uiFont fallback."
fi

# 2. Atomically install user QML plugin overrides (~/.config/omarchy/plugins/)
PLUGINS_DST="$TARGET_HOME/.config/omarchy/plugins"
mkdir -p "$PLUGINS_DST"
# Clean up any legacy rejected omarchy.polkit folder from earlier runs
rm -rf "$PLUGINS_DST/omarchy.polkit"
for p in "$REPO_ROOT"/shell/plugins/*; do
  [ -d "$p" ] || continue
  name="$(basename "$p")"
  stage="$PLUGINS_DST/.${name}.tmp.$$"
  rm -rf "$stage"
  cp -r "$p" "$stage"
  find "$stage" -maxdepth 2 -name '*.sh' -exec chmod +x {} + 2>/dev/null || true
  rm -rf "$PLUGINS_DST/$name"
  mv "$stage" "$PLUGINS_DST/$name"
done

# 3. Atomically install theme + generate square landscape/portrait-safe blurred frosted backdrop
THEMES_DST="$TARGET_HOME/.config/omarchy/themes"
mkdir -p "$THEMES_DST"
theme_stage="$THEMES_DST/.android-glass.tmp.$$"
rm -rf "$theme_stage"
cp -r "$REPO_ROOT/shell/themes/android-glass" "$theme_stage"
rm -rf "$THEMES_DST/android-glass"
mv "$theme_stage" "$THEMES_DST/android-glass"

WP_DIR="$THEMES_DST/android-glass/backgrounds"
if command -v magick >/dev/null 2>&1 && [ -f "$WP_DIR/alpine.jpg" ]; then
  if [ ! -f "$WP_DIR/alpine-blur-frosted.jpg" ] || [ "$WP_DIR/alpine.jpg" -nt "$WP_DIR/alpine-blur-frosted.jpg" ]; then
    echo "[legion-os] Generating square portrait/landscape-safe frosted wallpaper..."
    magick "$WP_DIR/alpine.jpg" -resize 1280x1280^ -gravity center -extent 1280x1280 -blur 0x18 -quality 88 "$WP_DIR/alpine-blur.jpg"
    magick "$WP_DIR/alpine-blur.jpg" -fill "#141e2e" -colorize 56% -quality 88 "$WP_DIR/alpine-blur-frosted.jpg"
  fi
fi

# 4. Install shell/home/quicksettings configs (preserve existing user edits unless --reset-configs)
mkdir -p "$TARGET_HOME/.config/omarchy" "$TARGET_HOME/.config/omamobile"
install_cfg() {
  local src="$1" dst="$2"
  if [ "$RESET_CONFIGS" = "1" ] || [ ! -f "$dst" ]; then
    [ -f "$dst" ] && cp "$dst" "${dst}.bak"
    cp "$src" "$dst"
  else
    echo "[legion-os] Preserving existing $(basename "$dst") (pass --reset-configs to overwrite)"
  fi
}
install_cfg "$REPO_ROOT/shell/configs/shell.json" "$TARGET_HOME/.config/omarchy/shell.json"
install_cfg "$REPO_ROOT/shell/configs/home.json" "$TARGET_HOME/.config/omamobile/home.json"
install_cfg "$REPO_ROOT/shell/configs/quicksettings.json" "$TARGET_HOME/.config/omamobile/quicksettings.json"

# 5. Seed lockscreen privacy toggle (hide full notification text on lockscreen by default)
for tdir in "$TARGET_HOME/.local/state/omarchy/toggles" "$TARGET_HOME/.local/state/omamobile/toggles"; do
  mkdir -p "$tdir"
  if [ ! -e "$tdir/lock-hide-notification-text" ] && [ ! -e "$tdir/.legion-privacy-seeded" ]; then
    touch "$tdir/lock-hide-notification-text" "$tdir/.legion-privacy-seeded"
  fi
done

# 6. Seed touch-friendly browser, mpv (V4L2M2M HW decode + touch OSC), foot & MIME defaults
if [ ! -f "$TARGET_HOME/.config/chromium-flags.conf" ] || [ "$RESET_CONFIGS" = "1" ]; then
  cat >"$TARGET_HOME/.config/chromium-flags.conf" <<'EOF'
--ozone-platform-hint=auto
--enable-features=UseOzonePlatform,TouchpadOverscrollHistoryNavigation,AcceleratedVideoDecoder,AcceleratedVideoEncoder
--touch-events=enabled
--enable-pinch
--enable-smooth-scrolling
--use-angle=gles-egl
EOF
fi

mkdir -p "$TARGET_HOME/.config/mpv"
if [ ! -f "$TARGET_HOME/.config/mpv/mpv.conf" ] || [ "$RESET_CONFIGS" = "1" ]; then
  cat >"$TARGET_HOME/.config/mpv/mpv.conf" <<'EOF'
hwdec=auto-safe,v4l2m2m-copy
vo=gpu
gpu-context=wayland
script-opts=osc-layout=bottombar,osc-seekbarstyle=bar,osc-scalewindowed=1.5,osc-scalefullscreen=1.5,osc-hidetimeout=3000
EOF
fi

mkdir -p "$TARGET_HOME/.config/foot"
if [ ! -f "$TARGET_HOME/.config/foot/foot.ini" ] || [ "$RESET_CONFIGS" = "1" ]; then
  cat >"$TARGET_HOME/.config/foot/foot.ini" <<'EOF'
[main]
selection-target=both

[touch]
long-press-delay=300
EOF
fi

if [ ! -f "$TARGET_HOME/.config/mimeapps.list" ] || [ "$RESET_CONFIGS" = "1" ]; then
  cat >"$TARGET_HOME/.config/mimeapps.list" <<'EOF'
[Default Applications]
x-scheme-handler/http=chromium.desktop
x-scheme-handler/https=chromium.desktop
text/html=chromium.desktop
application/pdf=org.gnome.Evince.desktop
text/plain=org.gnome.TextEditor.desktop
text/markdown=org.gnome.TextEditor.desktop
image/jpeg=org.gnome.Loupe.desktop
image/png=org.gnome.Loupe.desktop
image/webp=org.gnome.Loupe.desktop
image/heif=org.gnome.Loupe.desktop
video/mp4=mpv.desktop
video/x-matroska=mpv.desktop
video/webm=mpv.desktop
audio/mpeg=mpv.desktop
audio/flac=mpv.desktop
audio/ogg=mpv.desktop
EOF
fi

# 7. Apply debloat list safely (no xargs filename mangling)
USER_APPS="$TARGET_HOME/.local/share/applications"
mkdir -p "$USER_APPS"
while IFS= read -r line || [ -n "$line" ]; do
  line="${line%%#*}"
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  [ -z "$line" ] && continue
  case "$line" in
    remove:*)
      rm -f "$USER_APPS/${line#remove:}"
      ;;
    hide:*)
      printf '[Desktop Entry]\nType=Application\nName=Hidden\nHidden=true\nNoDisplay=true\n' >"$USER_APPS/${line#hide:}"
      ;;
  esac
done <"$REPO_ROOT/apps/debloat.list"

# 8. Build & wire bespoke circular Material icon set (non-fatal if python3 missing)
if command -v python3 >/dev/null 2>&1; then
  python3 "$REPO_ROOT/shell/icons/build-icons.py"
else
  echo "[legion-os] Warning: python3 not found; skipping circular icon generation." >&2
fi

# 9. Point active theme + wallpaper symlinks cleanly
mkdir -p "$TARGET_HOME/.local/state/omarchy/current"
ln -sfn "$TARGET_HOME/.config/omarchy/themes/android-glass" "$TARGET_HOME/.local/state/omarchy/current/theme"
ln -sfn "$WP_DIR/alpine.jpg" "$TARGET_HOME/.local/state/omarchy/current/background"
echo "android-glass" >"$TARGET_HOME/.local/state/omarchy/current/theme.name"

echo "[legion-os] Applied cleanly! Reload Quickshell to see changes."
