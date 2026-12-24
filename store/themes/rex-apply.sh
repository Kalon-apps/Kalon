#!/bin/sh
# Rex redraws only when another theme is selected than the one it shows. So the new colours are
# imported and shown under a second name first, and then under the plain one. Needs Remote Control in Rex.
rex="$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
# Not 0 while Rex could not be told: its old themes are kept then.
[ -x "$rex" ] || exit 1
client=$("$rex" --autostart=false client ls 2>/dev/null | awk '$0 ~ / app / {print $NF}' | head -n 1)
[ -n "$client" ] || exit 1
work="$HOME/Library/Caches/Kalon/rex"
mkdir -p "$work" || exit 1
# The side in use goes last, because an import also selects what it imports.
if [ "$KALON_MODE" = light ]; then order="Dark Light"; else order="Light Dark"; fi
for prefix in "$KALON_NAME Alt" "$KALON_NAME"; do
  for side in $order; do
    cp "$HOME/.config/rex/themes/$KALON_NAME $side" "$work/$prefix $side" || exit 1
    "$rex" --autostart=false -C "$client" do client.theme.import path="$work/$prefix $side" >/dev/null || exit 1
  done
  for side in $order; do
    lower=$(echo "$side" | tr A-Z a-z)
    "$rex" --autostart=false -C "$client" do "client.setting.themes.$lower.palette" value="$prefix $side" >/dev/null || exit 1
  done
done
