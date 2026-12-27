#!/bin/bash
# Starts the bar from /Applications, with the settings in ~/.config/kalon. One that is already running is replaced.
#   ./run.sh build    starts the one that build.sh just made instead, to try a change before it is installed
#   ./run.sh stop     only stops it. While it is on Galene's list "Always Keep Running", Galene opens it again after two minutes
# Started from the terminal on purpose: it then uses the terminal's Accessibility and Screen Recording permissions.
cd "$(dirname "$0")"
# Galene opens a Kalon that ended again. For the next two minutes it leaves that to this script, or to whoever comes after it.
touch ~/Library/Caches/keep-running-paused
places="^(/Applications|$PWD/build)"
pkill -f "$places/Kalon.app/Contents/MacOS/kalon( --config.*)?$" && sleep 0.5
[ "${1:-}" = stop ] && exit 0
apps=/Applications; [ "${1:-}" = build ] && apps=$PWD/build
[ -x "$apps/Kalon.app/Contents/MacOS/kalon" ] || { echo "There is no Kalon in $apps. Run ./build.sh, and ./install.sh to install it."; exit 1; }
# An open settings window of the last build would go on writing settings the way that build knew them.
pkill -f "$places/Kalon Settings.app/Contents/MacOS/kalon( --config.*)?$" && sleep 0.5 && reopen=1
nohup "$apps/Kalon.app/Contents/MacOS/kalon" > /dev/null 2>&1 &
[ -z "${reopen:-}" ] || open "$apps/Kalon Settings.app" --args --config ~/.config/kalon/kalon.toml
