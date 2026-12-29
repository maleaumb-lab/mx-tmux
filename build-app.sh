#!/bin/zsh
# Builds ~/Applications/MultitaskTmux.app, adds a Desktop alias and a Dock icon. Safe to re-run.
set -e
R=${0:A:h}; APP="${MT_APP:-$HOME/Applications/MultitaskTmux.app}"; T=$(mktemp -d)
osacompile -o "$APP" "$R/app/MultitaskTmux.applescript"
MT_APP="$APP" MT_NO_DOCK=1 "$R/icon.sh" "$("$R/settings.sh" get app.icon)"   # draws + installs the chosen icon
[[ -n $MT_NO_LINKS ]] && { echo "built $APP"; exit 0; }   # tests: app bundle only
"$R/app/hover/build.sh" || echo "no hover colour on the title-bar icons (needs the Command Line Tools)"
"$R/app/settings/build.sh" || echo "settings window not built (needs the Command Line Tools: xcode-select --install)"
# symlinks used by the hooks and commands
[[ -L "$HOME/.config/tmux-board" ]] || ln -s "$R" "$HOME/.config/tmux-board"
ln -sf "$HOME/.config/tmux-board/board.sh" /opt/homebrew/bin/board
ln -sf "$HOME/.config/tmux-board/crmdash.sh" /opt/homebrew/bin/crmdash
mkdir -p "$R/state"
mkdir -p "$HOME/Library/Fonts" && cp "$R/app/logos/MXTmuxLogos.ttf" "$R"/app/font/*.ttf "$HOME/Library/Fonts/"   # the logos and Claude's faces in the title bars and the boards bar (mt.zsh)
# Desktop alias
[[ -e "$HOME/Desktop/MultitaskTmux" ]] || osascript -e "tell application \"Finder\" to make alias file to (POSIX file \"$APP\") at desktop" -e 'tell application "Finder" to set name of result to "MultitaskTmux"' >/dev/null
# Dock (once)
if ! defaults read com.apple.dock persistent-apps | grep -q "MultitaskTmux.app"; then
  defaults write com.apple.dock persistent-apps -array-add "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>file://$APP/</string><key>_CFURLStringType</key><integer>15</integer></dict></dict></dict>"
  killall Dock
else
  killall Dock   # refresh the icon
fi
echo "built $APP"
