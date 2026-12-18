#!/bin/zsh
# Builds "MultitaskTmux Viewer.app" (the native shell of the file viewer, view.py) with the Command Line Tools swiftc
# (no Xcode). MT_VIEWER_APP overrides the target. Run it again after a pull that changed app/viewer/.
set -e
R=${0:A:h:h:h}; S=${0:A:h}
APP=${MT_VIEWER_APP:-$HOME/Applications/MultitaskTmux Viewer.app}
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
rm -f "$APP/Contents/MacOS/MultitaskTmuxViewer"     # never report an old binary as a fresh build
if ! swiftc -parse-as-library -O -target arm64-apple-macos13.0 -o "$APP/Contents/MacOS/MultitaskTmuxViewer" "$S/MultitaskTmuxViewer.swift" 2> >(grep -v "^warning" >&2); then
  echo "build failed"; exit 1
fi
cp "$S/Info.plist" "$APP/Contents/Info.plist"
icns="$HOME/Applications/MultitaskTmux.app/Contents/Resources/applet.icns"
[[ -f $icns ]] && cp "$icns" "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true     # ad hoc: the bundle and its Info.plist as one signed thing
touch "$APP"; echo "built $APP"
