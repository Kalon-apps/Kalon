#!/bin/bash
# Puts both apps from build/ into /Applications, or into the folder that is given. Run ./build.sh first, and ./run.sh afterwards.
# They belong side by side: each looks for the other in its own folder. Settings are not touched.
set -euo pipefail
cd "$(dirname "$0")"
to=${1:-/Applications}; apps=("Kalon.app" "Kalon Settings.app")
for app in "${apps[@]}"; do [ -d "build/$app" ] || { echo "build/$app is missing. Run ./build.sh first."; exit 1; }; done
# Both are copied completely before the ones that work are replaced.
for app in "${apps[@]}"; do rm -rf "${to:?}/.new $app"; ditto "build/$app" "$to/.new $app"; done
[ "$to" != /Applications ] || ./run.sh stop
for app in "${apps[@]}"; do rm -rf "${to:?}/$app"; mv "$to/.new $app" "$to/$app"; done
# Every setting with its explanation, to read beside your own.
[ ! -d ~/.config/kalon ] || cp build/all-settings.toml ~/.config/kalon/
echo "installed Kalon.app and Kalon Settings.app in $to"
