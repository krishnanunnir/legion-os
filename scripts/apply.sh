#!/bin/bash
# Applies this repo's personal OS layer (plugins, theme, icons, configs, debloat)
# to the current user's $HOME — works identically inside Docker VNC AND on real TB320FC hardware.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_HOME="${TARGET_HOME:-$HOME}"
export HOME="$TARGET_HOME"
export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}"

echo "[legion-os] Applying config from $REPO_ROOT -> $TARGET_HOME"

# 1. Ensure Style.qml has rounded corners + Adwaita Sans UI font token (if writable/root)
STYLE_QML="/usr/share/omarchy/shell/Commons/Style.qml"
if [ -w "$STYLE_QML" ]; then
  python3 - "$STYLE_QML" <<'PY'
import sys
p = sys.argv[1]
with open(p) as f:
    s = f.read()
s = s.replace("property int cornerRadius: 0", "property int cornerRadius: 22")
s = s.replace("property int gapsOut: 5", "property int gapsOut: 14")
if 'readonly property string uiFont:' not in s:
    s = s.replace(
        'property string fontFamily: "monospace"',
        'property string fontFamily: "monospace"\n  readonly property string uiFont: "Adwaita Sans"'
    )
with open(p, "w") as f:
    f.write(s)
PY
fi

# 2. Install user QML plugin overrides (~/.config/omarchy/plugins/)
mkdir -p "$TARGET_HOME/.config/omarchy/plugins"
for p in "$REPO_ROOT"/shell/plugins/*; do
  [ -d "$p" ] || continue
  name="$(basename "$p")"
  rm -rf "$TARGET_HOME/.config/omarchy/plugins/$name"
  cp -r "$p" "$TARGET_HOME/.config/omarchy/plugins/$name"
done

# 3. Install theme + regenerate blurred frosted backdrop if alpine.jpg changed
mkdir -p "$TARGET_HOME/.config/omarchy/themes"
rm -rf "$TARGET_HOME/.config/omarchy/themes/android-glass"
cp -r "$REPO_ROOT/shell/themes/android-glass" "$TARGET_HOME/.config/omarchy/themes/android-glass"
WP_DIR="$TARGET_HOME/.config/omarchy/themes/android-glass/backgrounds"
if command -v magick >/dev/null 2>&1 && [ -f "$WP_DIR/alpine.jpg" ]; then
  if [ ! -f "$WP_DIR/alpine-blur-frosted.jpg" ] || [ "$WP_DIR/alpine.jpg" -nt "$WP_DIR/alpine-blur-frosted.jpg" ]; then
    echo "[legion-os] Generating frosted blurred wallpaper..."
    magick "$WP_DIR/alpine.jpg" -resize 800x1280^ -gravity center -extent 800x1280 -blur 0x16 "$WP_DIR/alpine-blur.jpg"
    magick "$WP_DIR/alpine-blur.jpg" -fill "#141e2e" -colorize 56% -quality 90 "$WP_DIR/alpine-blur-frosted.jpg"
  fi
fi

# 4. Install shell/home/quicksettings configs
mkdir -p "$TARGET_HOME/.config/omarchy" "$TARGET_HOME/.config/omamobile"
cp "$REPO_ROOT/shell/configs/shell.json" "$TARGET_HOME/.config/omarchy/shell.json"
cp "$REPO_ROOT/shell/configs/home.json" "$TARGET_HOME/.config/omamobile/home.json"
cp "$REPO_ROOT/shell/configs/quicksettings.json" "$TARGET_HOME/.config/omamobile/quicksettings.json"

# 5. Apply debloat list
USER_APPS="$TARGET_HOME/.local/share/applications"
mkdir -p "$USER_APPS"
while IFS= read -r line || [ -n "$line" ]; do
  line="${line%%#*}"
  line="$(echo "$line" | xargs)"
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

# 6. Build & wire bespoke circular Material icon set
python3 "$REPO_ROOT/shell/icons/build-icons.py"

# 7. Point active theme + wallpaper symlinks cleanly
mkdir -p "$TARGET_HOME/.local/state/omarchy/current"
ln -sfn "$TARGET_HOME/.config/omarchy/themes/android-glass" "$TARGET_HOME/.local/state/omarchy/current/theme"
ln -sfn "$WP_DIR/alpine.jpg" "$TARGET_HOME/.local/state/omarchy/current/background"
echo "android-glass" >"$TARGET_HOME/.local/state/omarchy/current/theme.name"

echo "[legion-os] Applied cleanly! Reload Quickshell to see changes."
