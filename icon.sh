#!/bin/zsh
# icon.sh current|1..8 : draw the chosen icon, install it into MultitaskTmux.app, refresh the Dock, save the choice
export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin
R=${0:A:h}; APP=${MT_APP:-$HOME/Applications/MultitaskTmux.app}
c=$1
if [[ $c == current ]]; then gen=$R/app/make_icon.py
elif [[ $c == <1-99> && -f $R/app/icon-options/make_icon_option_$c.py ]]; then gen=$R/app/icon-options/make_icon_option_$c.py
else print -u2 "icon: choose current or an option number"; tmux display-message "Unknown icon: $c" 2>/dev/null; exit 1; fi
T=$(mktemp -d); trap 'rm -rf $T' EXIT
/usr/bin/python3 "$gen" $T/icon.png || exit 1          # system python: PIL lives in user site-packages
mkdir $T/i.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s $T/icon.png --out $T/i.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) $T/icon.png --out $T/i.iconset/icon_${s}x${s}@2x.png >/dev/null
done
mkdir -p "$APP/Contents/Resources"
iconutil -c icns $T/i.iconset -o "$APP/Contents/Resources/applet.icns" || exit 1
touch "$APP"
N="${MT_NOTIFIER_DIR:-$HOME/Applications}/MultitaskTmux Notifier.app"   # the notifier's banners carry the same logo
[[ -z $MT_APP && -d $N ]] && cp "$APP/Contents/Resources/applet.icns" "$N/Contents/Resources/AppIcon.icns" && { codesign --force --sign - "$N" >/dev/null 2>&1; touch "$N"; }
"$R/settings.sh" set app.icon "\"$c\""
if [[ -z $MT_NO_DOCK ]]; then
  # Finder caches alias icons: stamp the icon on the app and the Desktop shortcut so both update now
  osascript -l JavaScript "$R/app/seticon.js" "$APP/Contents/Resources/applet.icns" "$APP" "$HOME/Desktop/MultitaskTmux" >/dev/null 2>&1
  killall Dock 2>/dev/null
fi
true
