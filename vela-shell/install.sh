#!/bin/bash
# Zero-root user installer for Vela Shell on any Omamobile device (phone or tablet).
# Installs Vela CLI, GTK4/Libadwaita Vela Settings app, vela.* Quickshell plugins,
# 3 Looks (android-glass, vela-daylight, vela-night), offline Cards, and icons.
#
# Usage:
#   ./vela-shell/install.sh             # Install without activating yet
#   ./vela-shell/install.sh --enable    # Install AND activate Vela Shell immediately
set -euo pipefail

ENABLE=0
for arg in "$@"; do
  case "$arg" in
    --enable) ENABLE=1 ;;
    *) echo "Usage: $0 [--enable]" >&2; exit 2 ;;
  esac
done

SRC_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_HOME="$(cd "${TARGET_HOME:-$HOME}" && pwd)"
export HOME="$TARGET_HOME"

SHARE_DIR="$TARGET_HOME/.local/share/vela-shell"
BIN_DIR="$TARGET_HOME/.local/bin"
APPS_DIR="$TARGET_HOME/.local/share/applications"

echo "[vela-install] Installing Vela Shell -> $SHARE_DIR"
mkdir -p "$SHARE_DIR" "$BIN_DIR" "$APPS_DIR" "$TARGET_HOME/.config/vela/cards"

# Stage clean install of share assets
stage="$TARGET_HOME/.local/share/.vela-shell.tmp.$$"
rm -rf "$stage"
mkdir -p "$stage"
cp -r "$SRC_ROOT/plugins" "$SRC_ROOT/looks" "$SRC_ROOT/cards" "$SRC_ROOT/app" "$SRC_ROOT/icons" "$SRC_ROOT/bin" "$stage/"
chmod +x "$stage/bin/vela" "$stage/app/vela-settings.py"
find "$stage/plugins" -name '*.sh' -exec chmod +x {} + 2>/dev/null || true
rm -rf "$SHARE_DIR"
mv "$stage" "$SHARE_DIR"

# Install CLI symlink + desktop entry for Vela Settings GUI app
ln -sfn "$SHARE_DIR/bin/vela" "$BIN_DIR/vela"
sed "s|^Exec=vela settings|Exec=$BIN_DIR/vela settings|" "$SHARE_DIR/app/dev.vela.Shell.desktop" >"$APPS_DIR/dev.vela.Shell.desktop"

# Seed offline Cards and build circular icons
cp -n "$SHARE_DIR"/cards/*.json "$TARGET_HOME/.config/vela/cards/" 2>/dev/null || true
python3 "$SHARE_DIR/icons/build-icons.py"

echo "[vela-install] Installed! Ensure ~/.local/bin is in PATH, then run:"
echo "  vela enable        # Switch Omamobile to Vela full UI"
echo "  vela settings      # Open Vela Settings app"
echo "  vela disable       # Switch back to Stock Omamobile anytime"

if [ "$ENABLE" = "1" ]; then
  "$BIN_DIR/vela" enable
elif [ -d "$TARGET_HOME/.config/omarchy/plugins/vela.home" ]; then
  # Vela is already active — sync updated plugins & Looks in place
  for p in "$SHARE_DIR"/plugins/vela.*; do
    [ -d "$p" ] || continue
    name="$(basename "$p")"
    rm -rf "$TARGET_HOME/.config/omarchy/plugins/$name"
    cp -r "$p" "$TARGET_HOME/.config/omarchy/plugins/$name"
  done
  for lk in "$SHARE_DIR"/looks/*; do
    [ -d "$lk" ] || continue
    name="$(basename "$lk")"
    rm -rf "$TARGET_HOME/.config/omarchy/themes/$name"
    cp -r "$lk" "$TARGET_HOME/.config/omarchy/themes/$name"
  done
  "$BIN_DIR/vela" reload
fi
