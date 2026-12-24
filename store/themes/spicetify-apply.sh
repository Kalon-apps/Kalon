#!/bin/sh
# Applying reloads the Spotify window; Kalon runs this only when color.ini changed.
# Only from no theme or one of ours: a theme chosen in Spicetify by hand stays.
command -v spicetify >/dev/null && [ -d /Applications/Spotify.app ] || exit 0
now=$(spicetify config current_theme 2>/dev/null)
case "$now" in ""|"$KALON_NAME"|Wallpaper) ;; *) exit 0 ;; esac
spicetify config current_theme "$KALON_NAME" color_scheme Base >/dev/null 2>&1
spicetify apply -n >/dev/null 2>&1 || spicetify backup apply -n >/dev/null 2>&1
