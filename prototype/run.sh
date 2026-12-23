#!/bin/bash
# Starts the prototype (replacing one that is already running). Stop it with: ./run.sh stop
# Started from the terminal on purpose: it then uses the terminal's Accessibility and Screen Recording permissions.
cd "$(dirname "$0")"
pkill -f "$PWD/build/dbar.app/Contents/MacOS/dbar( --config.*)?$" && sleep 0.5
[ "${1:-}" = stop ] && exit 0
# An open settings window of the last build would go on writing settings the way that build knew them.
settings="$PWD/build/dbar Settings.app"
pkill -f "$settings/Contents/MacOS/dbar( --config.*)?$" && sleep 0.5 && reopen=1
[ -f config/dbar.toml ] && set -- --config "$PWD/config/dbar.toml" || set --                    # without one: ~/.config/dbar/dbar.toml
nohup "$PWD/build/dbar.app/Contents/MacOS/dbar" "$@" > /dev/null 2>&1 &
[ -z "${reopen:-}" ] || open "$settings" --args "$@"
