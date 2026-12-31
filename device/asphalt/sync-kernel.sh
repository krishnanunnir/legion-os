#!/bin/bash
# Clones or updates upstream Lik-Msj/y700-2023-mainline-linux (gitignored) without polluting this repo.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/upstream-kernel"
URL="https://github.com/Lik-Msj/y700-2023-mainline-linux.git"

if [ -d "$DIR/.git" ]; then
  echo "[kernel] Updating $DIR..."
  git -C "$DIR" fetch --all --tags
  git -C "$DIR" status -sb
  echo "[kernel] Run 'git -C $DIR pull --ff-only' when ready to adopt new upstream commits."
else
  echo "[kernel] Cloning $URL -> $DIR..."
  git clone "$URL" "$DIR"
fi
