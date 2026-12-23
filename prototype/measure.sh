#!/bin/bash
# Measures a hidden copy of the bar with your own settings: measure.sh [APP] [STEP, such as panel.sound]
# The first 20 seconds are for starting. Then memory and processor time over 30 quiet seconds, for the bar and all it started.
cd "$(dirname "$0")"; app=${1:-$PWD/build/Kalon.app}; step=${2:-}; dir=$(mktemp -d)
cp -R ~/.config/kalon/ "$dir/"
KALON_HOME="$dir/home" KALON_REHEARSAL=1 "$app/Contents/MacOS/kalon" --config "$dir/kalon.toml" ${step:+--do "$step"} > /dev/null 2>&1 & bar=$!
trap 'kill $bar 2>/dev/null; rm -rf "${dir:?}"' EXIT
family() { local p; for p in "$@"; do echo "$p"; family $(pgrep -P "$p"); done; }
seconds() { ps -o time= -p "$1" 2>/dev/null | awk -F: '{ print $1 * 60 + $2 }'; }
sleep 20; all=$(family $bar); before=$(for p in $all; do echo "$p $(seconds $p)"; done)
sleep 30
echo "$(basename "$(dirname "$app")") ${step:-at rest}"
while read -r p old; do
    size=$(footprint -p "$p" 2>/dev/null | sed -n 's/.*Footprint: \([0-9.]* [KM]B\).*/\1/p' | head -1); [ -n "$size" ] || continue
    printf '  %-52s %9s  %5.2f s\n' "$(ps -o command= -p "$p" | sed 's/ --config.*//; s#[^ ]*/##g' | cut -c1-52)" "$size" "$(echo "$(seconds "$p") - $old" | bc)"
done <<< "$before" | sort
