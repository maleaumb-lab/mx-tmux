#!/bin/zsh
# Builds "MultitaskTmux Settings.app" with the Command Line Tools swiftc (no Xcode). MT_SETTINGS_APP overrides the target.
set -e
R=${0:A:h:h:h}; S=${0:A:h}
APP=${MT_SETTINGS_APP:-$HOME/Applications/MultitaskTmux Settings.app}
/usr/bin/python3 "$R/app/make_icon.py" "$R/app/icon-options/current.png"     # the "Current" tile in the icon gallery
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
rm -f "$APP/Contents/MacOS/MultitaskTmuxSettings"     # never report an old binary as a fresh build
if ! swiftc -parse-as-library -O -target arm64-apple-macos13.0 -o "$APP/Contents/MacOS/MultitaskTmuxSettings" "$S/MultitaskTmuxSettings.swift" 2> >(grep -v "^warning" >&2); then
  echo "build failed"; exit 1
fi
cp "$S/Info.plist" "$APP/Contents/Info.plist"
icns="$HOME/Applications/MultitaskTmux.app/Contents/Resources/applet.icns"
[[ -f $icns ]] && cp "$icns" "$APP/Contents/Resources/AppIcon.icns"
touch "$APP"; echo "built $APP"
