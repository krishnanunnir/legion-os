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
DEFAULT_HOME="${HOME:-}"
if [ -z "${TARGET_HOME:-}" ] && [ "$(id -u)" -eq 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
  DEFAULT_HOME="$(getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6 || echo "$DEFAULT_HOME")"
fi
if [ -z "${TARGET_HOME:-$DEFAULT_HOME}" ] || [ ! -d "${TARGET_HOME:-$DEFAULT_HOME}" ]; then
  echo "[legion-os] ERROR: Could not resolve valid TARGET_HOME" >&2
  exit 1
fi
TARGET_HOME="$(cd "${TARGET_HOME:-$DEFAULT_HOME}" && pwd)"
export HOME="$TARGET_HOME"
export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}"

STAGING_DIRS=()
cleanup_staging() {
  for d in "${STAGING_DIRS[@]:-}"; do
    [ -n "$d" ] && rm -rf "$d" 2>/dev/null || true
  done
}
trap cleanup_staging EXIT

echo "[legion-os] Applying config from $REPO_ROOT -> $TARGET_HOME (reset_configs=$RESET_CONFIGS)"

# 1. Optional Style.qml rounding + uiFont token (plugins also carry safe Adwaita Sans
#    fallbacks so non-root tablet deploys never fail or break UI if Style.qml isn't writable).
STYLE_QML="/usr/share/omarchy/shell/Commons/Style.qml"
if [ -f "$STYLE_QML" ] && [ -w "$STYLE_QML" ] && command -v python3 >/dev/null 2>&1; then
  python3 - "$STYLE_QML" <<'PY' || echo "[legion-os] Warning: Style.qml patch failed (non-fatal)" >&2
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

# 2. Safe staging swap of user QML plugin overrides (~/.config/omarchy/plugins/)
PLUGINS_DST="$TARGET_HOME/.config/omarchy/plugins"
mkdir -p "$PLUGINS_DST"
# Clean up any legacy rejected omarchy.polkit folder from earlier runs
rm -rf "$PLUGINS_DST/omarchy.polkit"
for p in "$REPO_ROOT"/shell/plugins/*; do
  [ -d "$p" ] || continue
  name="$(basename "$p")"
  stage="$PLUGINS_DST/.${name}.tmp.$$"
  old="$PLUGINS_DST/.${name}.old.$$"
  STAGING_DIRS+=("$stage" "$old")
  rm -rf "$stage" "$old"
  cp -r "$p" "$stage"
  find "$stage" -maxdepth 2 -name '*.sh' -exec chmod +x {} + 2>/dev/null || true
  [ -e "$PLUGINS_DST/$name" ] && mv "$PLUGINS_DST/$name" "$old"
  mv "$stage" "$PLUGINS_DST/$name"
  rm -rf "$old"
done

# 3. Safe staging swap of theme + square landscape/portrait-safe blurred frosted backdrop
THEMES_DST="$TARGET_HOME/.config/omarchy/themes"
mkdir -p "$THEMES_DST"
theme_stage="$THEMES_DST/.android-glass.tmp.$$"
theme_old="$THEMES_DST/.android-glass.old.$$"
STAGING_DIRS+=("$theme_stage" "$theme_old")
rm -rf "$theme_stage" "$theme_old"
cp -r "$REPO_ROOT/shell/themes/android-glass" "$theme_stage"
[ -e "$THEMES_DST/android-glass" ] && mv "$THEMES_DST/android-glass" "$theme_old"
mv "$theme_stage" "$THEMES_DST/android-glass"
rm -rf "$theme_old"

WP_DIR="$THEMES_DST/android-glass/backgrounds"
if command -v magick >/dev/null 2>&1 && [ -f "$WP_DIR/alpine.jpg" ]; then
  if [ ! -f "$WP_DIR/alpine-blur-frosted.jpg" ] || [ "$REPO_ROOT/shell/themes/android-glass/backgrounds/alpine.jpg" -nt "$WP_DIR/alpine-blur-frosted.jpg" ]; then
    echo "[legion-os] Generating square portrait/landscape-safe frosted wallpaper..."
    magick "$WP_DIR/alpine.jpg" -resize 1280x1280^ -gravity center -extent 1280x1280 -blur 0x18 -quality 88 "$WP_DIR/alpine-blur.jpg" \
      && magick "$WP_DIR/alpine-blur.jpg" -fill "#141e2e" -colorize 56% -quality 88 "$WP_DIR/alpine-blur-frosted.jpg" \
      || echo "[legion-os] Warning: frosted wallpaper generation failed (non-fatal)" >&2
  fi
fi

# 4. Install shell/home/quicksettings configs (preserve existing user edits unless --reset-configs)
mkdir -p "$TARGET_HOME/.config/omarchy" "$TARGET_HOME/.config/omamobile"
backup_once() {
  local dst="$1"
  [ -f "$dst" ] || return 0
  if [ ! -f "${dst}.orig.bak" ]; then
    cp "$dst" "${dst}.orig.bak"
  else
    cp "$dst" "${dst}.bak"
  fi
}
install_cfg() {
  local src="$1" dst="$2"
  if [ "$RESET_CONFIGS" = "1" ] || [ ! -f "$dst" ]; then
    backup_once "$dst"
    cp "$src" "$dst"
  else
    echo "[legion-os] Preserving existing $(basename "$dst") (pass --reset-configs to overwrite)"
  fi
}
install_cfg "$REPO_ROOT/shell/configs/shell.json" "$TARGET_HOME/.config/omarchy/shell.json"
install_cfg "$REPO_ROOT/shell/configs/home.json" "$TARGET_HOME/.config/omamobile/home.json"
install_cfg "$REPO_ROOT/shell/configs/quicksettings.json" "$TARGET_HOME/.config/omamobile/quicksettings.json"

# Ensure upgraded shell.json replaces upstream polkit/lock with legion touch overrides even without --reset-configs
if [ "$RESET_CONFIGS" != "1" ] && [ -f "$TARGET_HOME/.config/omarchy/shell.json" ] && command -v python3 >/dev/null 2>&1; then
  python3 - "$TARGET_HOME/.config/omarchy/shell.json" <<'PY' || true
import json, sys
p = sys.argv[1]
try:
    with open(p) as f:
        d = json.load(f)
except Exception:
    sys.exit(0)
if not isinstance(d, dict):
    sys.exit(0)
plugins = d.setdefault("plugins", {})
changed = False
if "legion.polkit" not in plugins:
    plugins["legion.polkit"] = {"enabled": True}
    plugins["omarchy.polkit"] = {"enabled": False}
    changed = True
if "legion.lock" not in plugins:
    plugins["legion.lock"] = {"enabled": True}
    plugins["omarchy.lock"] = {"enabled": False}
    changed = True
if changed:
    with open(p, "w") as f:
        json.dump(d, f, indent=2)
        f.write("\n")
PY
fi

# 5. Seed lockscreen privacy toggle (hide full notification text on lockscreen by default)
for tdir in "$TARGET_HOME/.local/state/omarchy/toggles" "$TARGET_HOME/.local/state/omamobile/toggles"; do
  mkdir -p "$tdir"
  if [ ! -e "$tdir/lock-hide-notification-text" ] && [ ! -e "$tdir/.legion-privacy-seeded" ]; then
    touch "$tdir/lock-hide-notification-text" "$tdir/.legion-privacy-seeded"
  fi
done

# 6. Seed touch-friendly browser, mpv (V4L2M2M HW decode + touch OSC), foot & MIME defaults
if [ ! -f "$TARGET_HOME/.config/chromium-flags.conf" ] || [ "$RESET_CONFIGS" = "1" ]; then
  backup_once "$TARGET_HOME/.config/chromium-flags.conf"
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
  backup_once "$TARGET_HOME/.config/mpv/mpv.conf"
  cat >"$TARGET_HOME/.config/mpv/mpv.conf" <<'EOF'
hwdec=auto-safe,v4l2m2m-copy
vo=gpu
gpu-context=wayland
script-opts=osc-layout=bottombar,osc-seekbarstyle=bar,osc-scalewindowed=1.5,osc-scalefullscreen=1.5,osc-hidetimeout=3000
EOF
fi

mkdir -p "$TARGET_HOME/.config/foot"
if [ ! -f "$TARGET_HOME/.config/foot/foot.ini" ] || [ "$RESET_CONFIGS" = "1" ]; then
  backup_once "$TARGET_HOME/.config/foot/foot.ini"
  cat >"$TARGET_HOME/.config/foot/foot.ini" <<'EOF'
[main]
selection-target=both

[touch]
long-press-delay=300
EOF
fi

has_desktop() {
  local d="$1"
  [ -f "$TARGET_HOME/.local/share/applications/$d" ] || [ -f "/usr/share/applications/$d" ] || [ -f "/usr/share/omarchy/applications/$d" ]
}
if [ ! -f "$TARGET_HOME/.config/mimeapps.list" ] || [ "$RESET_CONFIGS" = "1" ]; then
  backup_once "$TARGET_HOME/.config/mimeapps.list"
  {
    echo "[Default Applications]"
    if has_desktop "chromium.desktop"; then
      echo "x-scheme-handler/http=chromium.desktop"
      echo "x-scheme-handler/https=chromium.desktop"
      echo "text/html=chromium.desktop"
    elif has_desktop "omarchy-browser.desktop"; then
      echo "x-scheme-handler/http=omarchy-browser.desktop"
      echo "x-scheme-handler/https=omarchy-browser.desktop"
      echo "text/html=omarchy-browser.desktop"
    fi
    if has_desktop "org.gnome.Evince.desktop"; then
      echo "application/pdf=org.gnome.Evince.desktop"
    fi
    if has_desktop "org.gnome.TextEditor.desktop"; then
      echo "text/plain=org.gnome.TextEditor.desktop"
      echo "text/markdown=org.gnome.TextEditor.desktop"
    fi
    if has_desktop "org.gnome.Loupe.desktop"; then
      echo "image/jpeg=org.gnome.Loupe.desktop"
      echo "image/png=org.gnome.Loupe.desktop"
      echo "image/webp=org.gnome.Loupe.desktop"
      echo "image/heif=org.gnome.Loupe.desktop"
    fi
    if has_desktop "mpv.desktop" && command -v mpv >/dev/null 2>&1; then
      echo "video/mp4=mpv.desktop"
      echo "video/x-matroska=mpv.desktop"
      echo "video/webm=mpv.desktop"
      echo "audio/mpeg=mpv.desktop"
      echo "audio/flac=mpv.desktop"
      echo "audio/ogg=mpv.desktop"
    fi
  } >"$TARGET_HOME/.config/mimeapps.list"
fi

# 7. Apply debloat list safely (validated desktop basenames only)
USER_APPS="$TARGET_HOME/.local/share/applications"
mkdir -p "$USER_APPS"
while IFS= read -r line || [ -n "$line" ]; do
  line="${line%%#*}"
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  [ -z "$line" ] && continue
  case "$line" in
    remove:*)
      entry="${line#remove:}"
      case "$entry" in ""|*/*|*..*) continue ;; esac
      rm -f "$USER_APPS/$entry"
      ;;
    hide:*)
      entry="${line#hide:}"
      case "$entry" in ""|*/*|*..*) continue ;; esac
      printf '[Desktop Entry]\nType=Application\nName=Hidden\nExec=/usr/bin/true\nHidden=true\nNoDisplay=true\n' >"$USER_APPS/$entry"
      ;;
  esac
done <"$REPO_ROOT/apps/debloat.list"

# 8. Build & wire bespoke circular Material icon set (non-fatal)
if command -v python3 >/dev/null 2>&1; then
  python3 "$REPO_ROOT/shell/icons/build-icons.py" || echo "[legion-os] Warning: build-icons.py failed (non-fatal)" >&2
else
  echo "[legion-os] Warning: python3 not found; skipping circular icon generation." >&2
fi

# 9. Activate android-glass theme cleanly (current/theme may be a real directory created by omarchy-theme-set)
CURR_DIR="$TARGET_HOME/.local/state/omarchy/current"
mkdir -p "$CURR_DIR"
if command -v omarchy-theme-set >/dev/null 2>&1; then
  omarchy-theme-set android-glass >/dev/null 2>&1 || true
fi
# Ensure android-glass colors/shell.toml and wallpaper are staged even if omarchy-theme-set exited non-zero (e.g. Niri)
if [ -d "$CURR_DIR/theme" ] && [ ! -L "$CURR_DIR/theme" ]; then
  rm -rf "$CURR_DIR/theme"
fi
ln -sfn "$TARGET_HOME/.config/omarchy/themes/android-glass" "$CURR_DIR/theme"
ln -sfn "$WP_DIR/alpine.jpg" "$CURR_DIR/background"
echo "android-glass" >"$CURR_DIR/theme.name"

echo "[legion-os] Applied cleanly! Reload Quickshell to see changes."
