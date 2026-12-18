#!/bin/zsh
# Builds the two notifier apps with the Command Line Tools swiftc (no Xcode): the same program, two bundles, so a
# banner carries the right logo on its left:
#   ~/Applications/MultitaskTmux Notifier.app   icon = the board's logo (the icon chosen in Settings)
# MT_NOTIFIER_DIR overrides ~/Applications. The first notification of each app makes macOS ask for permission once.
set -e
R=${0:A:h:h:h}; S=${0:A:h}; D=${MT_NOTIFIER_DIR:-$HOME/Applications}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
if ! swiftc -parse-as-library -O -target arm64-apple-macos13.0 -o "$T/MultitaskTmuxNotifier" "$S/MultitaskTmuxNotifier.swift" 2> >(grep -v "^warning" >&2); then
  echo "build failed"; exit 1
fi
icns_from() {   # icns_from <png> <out.icns>
  local s; rm -rf "$T/i.iconset"; mkdir "$T/i.iconset"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$1" --out "$T/i.iconset/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$1" --out "$T/i.iconset/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$T/i.iconset" -o "$2"
}
bundle() {      # bundle <app name> <bundle id> <icon: .icns or .png>
  local app="$D/$1.app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp "$T/MultitaskTmuxNotifier" "$app/Contents/MacOS/MultitaskTmuxNotifier"
  if [[ $3 == *.icns ]]; then cp "$3" "$app/Contents/Resources/AppIcon.icns"; else icns_from "$3" "$app/Contents/Resources/AppIcon.icns"; fi
  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$2</string>
  <key>CFBundleName</key><string>$1</string>
  <key>CFBundleDisplayName</key><string>${1% Notifier}</string>
  <key>CFBundleExecutable</key><string>MultitaskTmuxNotifier</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
  codesign --force --sign - "$app" >/dev/null 2>&1 || true     # ad hoc: macOS only lets a signed bundle notify
  touch "$app"; echo "built $app"
}
choice=$("$R/settings.sh" get app.icon 2>/dev/null)
board="$R/app/icon-options/option_$choice.png"; [[ -f $board ]] || board="$HOME/Applications/MultitaskTmux.app/Contents/Resources/applet.icns"
[[ -f $board ]] || board="$R/app/icon-options/option_10.png"
bundle "MultitaskTmux Notifier" io.github.multitasktmux.notifier "$board"
