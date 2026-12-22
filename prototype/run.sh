#!/bin/bash
# Starts the prototype (replacing one that is already running). Stop it with: ./run.sh stop
# Started from the terminal on purpose: it then uses the terminal's Accessibility and Screen Recording permissions.
cd "$(dirname "$0")"
pkill -f "dbar.app/Contents/MacOS/dbar --config" && sleep 0.5
[ "${1:-}" = stop ] && exit 0
nohup "$PWD/build/dbar.app/Contents/MacOS/dbar" --config "$PWD/config/dbar.toml" > /dev/null 2>&1 &
