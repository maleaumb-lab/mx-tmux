#!/bin/zsh
# note.sh get|set|clear|show|hide|toggle|sync|delete <pane>   hand-over note of a tab.
# The text is in state/<pane>.note (plain text, readable by anyone taking over). Pane options: @note_flag (a note exists),
# @note_show (its card is shown), @note_card (the card's pane id). The card is a floating pane running note_card.py.
export PATH=/opt/homebrew/bin:/usr/bin:/bin
R=${0:A:h}; ST=${MT_STATE:-$HOME/.config/tmux-board/state}; mkdir -p $ST
p=$2; f=$ST/${p#%}.note
alive() { [[ -n $1 ]] && tmux list-panes -a -F '#{pane_id}' 2>/dev/null | grep -qx -- "$1"; }
card_of() { tmux show -p -v -t $p @note_card 2>/dev/null; }
kill_card() { local c=$(card_of); alive $c && tmux kill-pane -t $c 2>/dev/null; tmux set -p -u -t $p @note_card 2>/dev/null; }
origin_geo() { tmux display -p -t $p '#{pane_left} #{pane_top} #{pane_width} #{pane_height}'; }   # where the TAB was when the card was made
geometry() {   # where the card sits: top right corner of the tab; sets cw ch cx cy
  local l t w h
  read -r l t w h <<< "$(tmux display -p -t $p '#{pane_left} #{pane_top} #{pane_width} #{pane_height}')"
  cw=$(( w - 4 < 46 ? w - 4 : 46 )); ch=$(( h - 3 < 9 ? h - 3 : 9 )); cx=$(( l + w - cw - 2 )); cy=$(( t + 2 ))
  (( cw >= 18 && ch >= 4 ))
}
make_card() {   # a floating card in the top right corner of the tab, focus stays on the tab
  [[ -s $f ]] || return 0
  alive $p || return 0
  [[ $(tmux display -p -t $p '#{pane_floating_flag}') == 0 ]] || return 0
  geometry || return 0
  local c      # -d: never takes the focus (two redraws at once could otherwise leave it on the card)
  c=$(tmux new-pane -d -P -F '#{pane_id}' -t $p -x $cw -y $ch -X $cx -Y $cy \
      "/usr/bin/python3 '$R/note_card.py' '$p'" 2>/dev/null) || return 0
  tmux set -p -t $c @label NOTE \; set -p -t $c @card_of $p \; set -p -t $c @closable 0
  tmux set -p -t $p @note_card $c \; set -p -t $p @note_show 1 \; set -p -t $p @note_at "$(origin_geo)"
  true
}
# one at a time per tab: a resize can call `sync` twice at once, and each would open its own card
[[ $1 == (set|show|sync) ]] && { zmodload zsh/system; : >> "$f.lock"; zsystem flock -t 5 "$f.lock"; } 2>/dev/null
case $1 in
  get) [[ -f $f ]] && cat $f; true ;;
  set) cat > $f.tmp
       if [[ -s $f.tmp ]] && [[ -n ${$(<$f.tmp)//[[:space:]]/} ]]; then
         mv $f.tmp $f; tmux set -p -t $p @note_flag 1; kill_card; make_card     # a saved note shows its card
       else "$0" clear $p; rm -f $f.tmp; fi ;;
  clear) kill_card; rm -f $f; tmux set -p -u -t $p @note_flag 2>/dev/null; tmux set -p -u -t $p @note_show 2>/dev/null; true ;;
  show) [[ -s $f ]] || exit 0; kill_card; make_card ;;
  hide) tmux set -p -t $p @note_show 0; kill_card ;;   # flag first: the card may be what runs this (its own button)
  toggle) if [[ $(tmux show -p -v -t $p @note_show 2>/dev/null) == 1 ]]; then "$0" hide $p; else "$0" show $p; fi ;;
  border) card=$3; o=$(tmux show -p -v -t $card @card_of 2>/dev/null); [[ -n $o ]] || exit 0   # a click on a card's border button: border <hide|new|delete> <card> <client>
       case $p in
         hide) "$0" hide $o ;;
         delete) "$0" delete $o $card ;;
         new) tmux display-popup -c "$4" -E -w 70 -h 16 -T ' 📝 New note ' "/usr/bin/python3 '$R/note.py' '$o' --new" ;;
       esac ;;
  delete) c=$3   # two clicks on the card's Delete: the first arms it (red "Delete?" for 3 s), the second deletes
       if [[ $(tmux show -p -v -t $c @armed 2>/dev/null) == delete ]]; then "$0" clear $p
       else tmux set -p -t $c @armed delete; ( sleep 3; tmux set -p -u -t $c @armed 2>/dev/null ) >/dev/null 2>&1 & fi ;;
  sync)   # after a layout change: put the card back in its tab's corner
       [[ $(tmux show -p -v -t $p @note_show 2>/dev/null) == 1 ]] || exit 0
       alive "$(card_of)" && [[ $(tmux show -p -v -t $p @note_at 2>/dev/null) == "$(origin_geo)" ]] && exit 0   # its tab has not moved or changed size: leave the card alone (no blinking)
       kill_card; make_card; true ;;
  *) print -u2 "usage: note.sh get|set|clear|show|hide|toggle|sync <pane>"; exit 2 ;;
esac
