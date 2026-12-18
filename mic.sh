#!/bin/zsh
# mic.sh : presses the dictation shortcut (Sophist, toggle mode: once = start, again = stop).
# The 🎙 button in the board's status bar calls it: a click there never moves the cursor, so the text
# lands in the tab you were in. Shortcut: MT_MIC_SHORTCUT, default "rightcommand" (modifiers: command,
# option, control, shift; key: one character, f1..f12, or rightcommand / rightoption tapped alone).
# First use: macOS asks to let Terminal control "System Events" (Accessibility): allow it once.
sc=${MT_MIC_SHORTCUT:-rightcommand}
parts=(${(s:+:)sc}); key=${parts[-1]:l}; mods=()
for m in ${parts[1,-2]}; do
  case ${m:l} in
    command|cmd) mods+=("command down") ;; option|alt) mods+=("option down") ;;
    control|ctrl) mods+=("control down") ;; shift) mods+=("shift down") ;;
    *) print -u2 "mic.sh: unknown modifier $m"; exit 2 ;;
  esac
done
typeset -A fkey=(f1 122 f2 120 f3 99 f4 118 f5 96 f6 97 f7 98 f8 100 f9 101 f10 109 f11 103 f12 111 rightcommand 54 rightoption 61)
if [[ -n ${fkey[$key]} ]]; then press="key code ${fkey[$key]}"
elif (( ${#key} == 1 )) && [[ $key != '"' && $key != '\' ]]; then press="keystroke \"$key\""
else print -u2 "mic.sh: unknown key $key"; exit 2; fi
(( ${#mods} )) && press+=" using {${(j:, :)mods}}"
script="tell application \"System Events\" to $press"
if [[ -n $MT_DRYRUN ]]; then print -r -- "$script"; exit 0; fi
out=$(osascript -e "$script" 2>&1) || tmux display-message "🎙 could not press the dictation shortcut: allow Terminal under Privacy & Security > Accessibility (${out[1,80]})" 2>/dev/null
