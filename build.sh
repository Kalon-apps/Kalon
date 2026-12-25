#!/bin/bash
# Builds build/Kalon.app and build/Kalon Settings.app (needs only Apple's Command Line Tools).
set -euo pipefail
cd "$(dirname "$0")"
./prelude.sh
log=$(mktemp); if ! swift build -c release > "$log" 2>&1; then grep error: "$log" | sort -u; rm "$log"; echo "BUILD FAILED, nothing was changed"; exit 1; fi; rm "$log"
bin=.build/release; v=vendor/mediaremote-adapter
# Reads what is playing. BSD licence, always this exact version.
[ -d $v ] || { git clone -q https://github.com/ungive/mediaremote-adapter $v && git -C $v checkout -q ca788dc4375c50433e64c7891a8002eda2018a3d; } || { echo "Could not download mediaremote-adapter"; exit 1; }
number=$(git rev-list --count HEAD 2>/dev/null || echo 1); commit=$(git rev-parse --short HEAD 2>/dev/null || echo unknown)
plist() { # folder, identifier, name, extra
  cat > "$1/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$2</string><key>CFBundleName</key><string>$3</string>
<key>CFBundleExecutable</key><string>kalon</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>0.0.3</string><key>CFBundleVersion</key><string>$number</string><key>KalonCommit</key><string>$commit</string>
<key>LSMinimumSystemVersion</key><string>15.0</string><key>NSHighResolutionCapable</key><true/>$4
</dict></plist>
P
}
bar="build/Kalon.app"; app="build/Kalon Settings.app"
mkdir -p "$bar/Contents/MacOS" "$bar/Contents/Resources" "$app/Contents/MacOS" "$app/Contents/Resources"
for a in "$bar" "$app"; do cp $bin/kalon "$a/Contents/MacOS/kalon"; cp Resources/settings.toml Resources/launcher.toml Resources/AppIcon.icns "$a/Contents/Resources/"; done
cp $bin/kalon-lua $bin/kalon-shrink $bin/kalon-record "$bar/Contents/MacOS/"; cp Sources/kalon-lua/LUA-LICENSE.txt store/palettes/NOCTALIA-LICENSE.txt "$bar/Contents/Resources/"
rm -rf "$app/Contents/Resources/marks"; cp -R Resources/marks "$app/Contents/Resources/marks"
rm -rf "$app/Contents/Resources/store"; cp -R store "$app/Contents/Resources/store"
fw="$bar/Contents/Resources/MediaRemoteAdapter.framework"
if [ ! -e "$fw/MediaRemoteAdapter" ]; then
  mkdir -p "$fw"
  clang -dynamiclib -fobjc-arc -fvisibility=default -O2 -arch arm64 -arch x86_64 -I$v/include -I$v/src \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
    $v/src/adapter/*.m $v/src/private/*.m $v/src/utility/*.m -o "$fw/MediaRemoteAdapter"
  cp $v/bin/mediaremote-adapter.pl "$bar/Contents/Resources/"; cp $v/LICENSE "$bar/Contents/Resources/mediaremote-adapter-LICENSE.txt"
  codesign -s - -f "$fw/MediaRemoteAdapter" 2>/dev/null
fi
plist "$bar" dev.kalon.Kalon Kalon '<key>LSUIElement</key><true/>
<key>NSBluetoothAlwaysUsageDescription</key><string>Shows your Bluetooth devices in the bar.</string>
<key>NSLocationWhenInUseUsageDescription</key><string>macOS needs this to reveal the Wi-Fi network name.</string>
<key>NSAudioCaptureUsageDescription</key><string>macOS counts changing the volume of one app as recording it. Kalon keeps and sends nothing.</string>
<key>NSMicrophoneUsageDescription</key><string>Only for screen recordings with your voice, when you choose that.</string>
<key>NSAppleEventsUsageDescription</key><string>Lets the session menu ask macOS to log out, restart or shut down.</string>
<key>NSLocationUsageDescription</key><string>macOS needs this to reveal the Wi-Fi network name.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Shows your meetings and holidays in the calendar of the bar. Kalon only reads them.</string>'
plist "$app" dev.kalon.Settings "Kalon Settings" ''
codesign -s - -f --deep "$bar" 2>/dev/null; codesign -s - -f --deep "$app" 2>/dev/null
"$bar/Contents/MacOS/kalon" settings-list > build/all-settings.toml
echo "built build/Kalon.app and build/Kalon Settings.app"
