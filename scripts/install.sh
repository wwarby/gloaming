#!/bin/zsh
# Installs a built Gloaming.app (or the app inside a DMG) into /Applications
# and launches it.
#
#   scripts/install.sh scratch/release/Gloaming-1.0.0.dmg
#   scripts/install.sh path/to/Gloaming.app
set -euo pipefail
SRC=${1:?usage: scripts/install.sh <Gloaming.dmg|Gloaming.app>}
SRC=${SRC:A}
DEST=/Applications/Gloaming.app

MOUNT=""
cleanup() { [[ -n $MOUNT ]] && hdiutil detach $MOUNT -quiet || true }
trap cleanup EXIT

if [[ $SRC == *.dmg ]]; then
  MOUNT=$(hdiutil attach $SRC -nobrowse -readonly | awk -F'\t' '/\/Volumes\// {print $NF}' | tail -1)
  APP=$MOUNT/Gloaming.app
else
  APP=$SRC
fi
[[ -d $APP ]] || { echo "no Gloaming.app at $APP" >&2; exit 1; }

running() { pgrep -x Gloaming >/dev/null }

# Quit any running copy cleanly (restores brightness, stops its watchdog).
if running; then
  osascript -e 'tell application id "com.wwarby.gloaming" to quit' 2>/dev/null || pkill -TERM -x Gloaming || true
  for _ in {1..40}; do running || break; sleep 0.25; done
  running && { echo "Gloaming is still running; quit it and try again." >&2; exit 1; }
fi

if [[ -d $DEST ]]; then
  # Keep the old copy recoverable instead of deleting it. /usr/bin/trash
  # arrived in macOS 15; Finder does the same job on macOS 14.
  if command -v trash >/dev/null; then
    trash $DEST
  else
    osascript -e "tell application \"Finder\" to delete POSIX file \"$DEST\"" >/dev/null
  fi
fi
ditto $APP $DEST
open $DEST
print "Installed $(defaults read $DEST/Contents/Info CFBundleShortVersionString) to $DEST"
