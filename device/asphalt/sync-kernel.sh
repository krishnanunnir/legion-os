#!/bin/bash
# Clones or fetches upstream Lik-Msj/y700-2023-mainline-linux (gitignored) without polluting this repo.
set -euo pipefail

if [ "$(id -u)" -eq 0 ]; then
  echo "[kernel] Do not run as root — run as your regular user so upstream-kernel stays user-owned." >&2
  exit 1
fi

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/upstream-kernel"
URL="https://github.com/Lik-Msj/y700-2023-mainline-linux.git"

if [ -d "$DIR/.git" ]; then
  echo "[kernel] Fetching upstream updates in $DIR..."
  git -C "$DIR" fetch --all --tags
  git -C "$DIR" status -sb
  echo "[kernel] Run 'git -C $DIR pull --ff-only' when ready to adopt new upstream commits."
elif [ -e "$DIR" ]; then
  echo "[kernel] ERROR: $DIR exists but is not a git repository. Remove or move it first." >&2
  exit 1
else
  echo "[kernel] Cloning $URL -> $DIR..."
  git clone "$URL" "$DIR"
fi
