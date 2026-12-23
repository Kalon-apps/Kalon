#!/bin/bash
# Puts both apps from build/ into /Applications, or into the folder that is given. Run ./build.sh first, and ./run.sh afterwards.
# They belong side by side: each looks for the other in its own folder. Settings are not touched.
set -euo pipefail
cd "$(dirname "$0")"
to=${1:-/Applications}; apps=("Kalon.app" "Kalon Settings.app")
for app in "${apps[@]}"; do [ -d "build/$app" ] || { echo "build/$app is missing. Run ./build.sh first."; exit 1; }; done
# Both are copied completely before the ones that work are replaced.
for app in "${apps[@]}"; do rm -rf "${to:?}/.new $app"; ditto "build/$app" "$to/.new $app"; done
# Neither may go on as the last build. An open settings window would write settings the way that build knew them.
if [ "$to" = /Applications ]; then
  ./run.sh stop
  ! pkill -f "^$to/Kalon Settings.app/Contents/MacOS/kalon( --config.*)?$" || { sleep 0.5; reopen=1; }
fi
for app in "${apps[@]}"; do rm -rf "${to:?}/$app"; mv "$to/.new $app" "$to/$app"; done
# Every setting with its explanation, to read beside your own.
[ ! -d ~/.config/kalon ] || cp build/all-settings.toml ~/.config/kalon/
[ -z "${reopen:-}" ] || open "$to/Kalon Settings.app" --args --config ~/.config/kalon/kalon.toml
echo "installed Kalon.app and Kalon Settings.app in $to"
