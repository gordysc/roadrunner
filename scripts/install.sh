#!/usr/bin/env bash
# Builds Roadrunner, installs it to /Applications (or ~/Applications), and opens it.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-app.sh

dest=/Applications
if [[ ! -w $dest ]]; then
    dest="$HOME/Applications"
    mkdir -p "$dest"
fi

# Quit a running copy first so the bundle can be replaced.
if pgrep -x Roadrunner >/dev/null; then
    osascript -e 'tell application id "local.roadrunner.Roadrunner" to quit' 2>/dev/null || pkill -x Roadrunner || true
    sleep 1
fi

rm -rf "$dest/Roadrunner.app"
cp -R build/Roadrunner.app "$dest/"
echo "Installed $dest/Roadrunner.app"
open "$dest/Roadrunner.app"
