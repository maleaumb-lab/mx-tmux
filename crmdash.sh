#!/bin/zsh
# crmdash        print the panels box once (up to 3 panels, see panels.py)
# crmdash -w     live, refresh every 15 s (each panel has its own `refresh`), q to quit
R=${0:A:h}
# room in this pane: the box shortens its sections to fit (live mode keeps 2 lines for the footer)
run() { local keep=${1:-0}; local -a sz; sz=($(stty size </dev/tty 2>/dev/null))
  MT_COLS=${sz[2]:-} MT_LINES=$(( keep && ${sz[1]:-0} > keep ? ${sz[1]:-0} - keep : 0 )) /usr/bin/python3 -I "$R/panels.py" 2>&1; }
[[ $1 != -w ]] && { run; exit; }
tput civis; printf '\e[?7l'; trap 'tput cnorm; printf "\e[?7h"' EXIT   # no line wrap: a narrow pane cuts lines instead of mangling them
while true; do out=$(run 2); clear; print -r -- "$out"; print -n "\n \e[38;5;245mq quit · panels.json\e[0m"   # -n: a last newline would scroll the top line away
  read -k1 -t 15 k && [[ $k == q ]] && break; done
