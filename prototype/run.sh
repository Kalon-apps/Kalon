#!/bin/bash
# Starts the prototype (replacing one that is already running). Stop it with: ./run.sh stop
# Started from the terminal on purpose: it then uses the terminal's Accessibility and Screen Recording permissions.
cd "$(dirname "$0")"
pkill -f "$PWD/build/Kalon.app/Contents/MacOS/kalon( --config.*)?$" && sleep 0.5
[ "${1:-}" = stop ] && exit 0
[ -f config/kalon.toml ] && set -- --config "$PWD/config/dbar.toml" || set --                    # without one: ~/.config/kalon/kalon.toml
nohup "$PWD/build/Kalon.app/Contents/MacOS/kalon" "$@" > /dev/null 2>&1 &
