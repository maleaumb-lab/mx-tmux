#!/bin/zsh
# move.sh L|R|U|D [pane] : swap the given (default: active) terminal with the pane right beside the middle of that edge.
# The dashboard never moves and nothing swaps into it.
export PATH=/opt/homebrew/bin:/usr/bin:/bin
S=${BOARD:-$(tmux display -p "#{session_name}" 2>/dev/null)}; S=${S:-board}; D=${0:A:h}
read -r cur cl ct cw ch clab fl cslot <<< "$(tmux display -p -t ${2:-$S} '#{pane_id} #{pane_left} #{pane_top} #{pane_width} #{pane_height} #{@label} #{pane_floating_flag} #{@slot}')"
[[ $fl == 1 ]] && exit 0   # floating / popped-out panes are not in the grid
[[ $clab == DASHBOARD ]] && { tmux display-message "The dashboard stays in the centre"; exit 0; }
[[ $clab == SIDEBAR || -n $cslot ]] && exit 0   # the boards bar and placeholders never move
case $1 in
  L) x=$((cl - 2));       y=$((ct + ch / 2)) ;;
  R) x=$((cl + cw + 1));  y=$((ct + ch / 2)) ;;
  U) x=$((cl + cw / 2));  y=$((ct - 2)) ;;
  D) x=$((cl + cw / 2));  y=$((ct + ch + 1)) ;;
esac
nb=""; nlab=""; nslot=""
while read -r id l t w h lab slot; do
  (( x >= l && x < l + w && y >= t && y < t + h )) && { nb=$id; nlab=$lab; nslot=$slot; break; }
done < <(tmux list-panes -t $S -f '#{==:#{pane_floating_flag},0}' -F '#{pane_id} #{pane_left} #{pane_top} #{pane_width} #{pane_height} #{@label} #{@slot}')
[[ -z $nb ]] && exit 0
[[ $nlab == SIDEBAR || -n $nslot ]] && exit 0   # nothing swaps into the boards bar or a placeholder
[[ $nlab == DASHBOARD ]] && { tmux display-message "The dashboard stays in the centre"; exit 0; }
tmux swap-pane -s $cur -t $nb
tmux select-pane -t $cur
"$D/relabel.sh"
