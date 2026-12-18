#!/bin/zsh
# T1..T8 name positions, not contents: re-assign labels from geometry after a move.
#   T1 | T2 | T3
#   T5 |DASH| T7
#   T6 | T4 | T8      (with 4 terminals T1 and T3 are whole columns)
export PATH=/opt/homebrew/bin:/usr/bin:/bin
S=${BOARD:-$(tmux display -p "#{session_name}" 2>/dev/null)}; S=${S:-board}
W=$(tmux display -p -t $S '#{window_width}'); source "${0:A:h}/mt.zsh"; X0=$(mt_x0 $S)
floats() {
  tmux list-panes -t $S -f '#{==:#{pane_floating_flag},1}' -F '#{pane_id}|#{@viewing}|#{@card_of}' | while IFS='|' read -r f v c; do
    [[ -n $c ]] && { tmux set -p -t $f @label NOTE; tmux set -p -t $f @closable 0; continue; }   # a note card (note.sh) is not a tab
    [[ -n $v ]] && { tmux set -p -t $f @closable 0; continue; }   # a popped-out tab keeps its T-label
    tmux set -p -t $f @label float; tmux set -p -t $f @closable 1
  done
  tmux list-panes -t $S -F '#{pane_id} #{@view_of}' | while read -r p o; do
    [[ -n $o ]] && ! tmux list-panes -a -F '#{pane_id}' | grep -qx -- "$o" && tmux set -p -u -t $p @view_of   # session gone: keep a plain shell
  done
}
if [[ $(tmux show -v -t $S @layout 2>/dev/null) == banner ]]; then
  # banner: columns left->right, rows top->bottom; label = 1 + column + 3 * row (col1 T1,T4,T7 · col2 T2,T5,T8 · col3 T3,T6)
  typeset -A col; typeset -a ids
  while read -r id left top lab; do
    [[ $lab == DASHBOARD || $lab == SIDEBAR ]] && continue; col[$left]+="$top:$id "; ids+=($id)
  done < <(tmux list-panes -t $S -f '#{==:#{pane_floating_flag},0}' -F '#{pane_id} #{pane_left} #{pane_top} #{@label}')
  c=0; for l in ${(on)${(k)col}}; do r=0; for e in ${(on)${=col[$l]}}; do tmux set -p -t "${e#*:}" @label T$(( 1 + c + 3 * r )); ((r++)); done; ((c++)); done
  for id in $ids; do tmux set -p -t $id @closable $(( $#ids >= 2 )); done
  tmux set -t $S @can_add $(( $#ids < 8 )); floats; exit 0
fi
typeset -a L M R P
# one listing for the bar's edge and the columns: a bar resized between two listings would leave no pane at X0
snap=$(tmux list-panes -t $S -f '#{==:#{pane_floating_flag},0}' -F '#{pane_id} #{pane_left} #{pane_top} #{pane_width} #{@label} #{@slot} #{window_width}')
X0=$(print -r -- "$snap" | awk '$5=="SIDEBAR"{print $2 + $4 + 1; f=1; exit} END{if(!f) print 0}')
W=$(print -r -- "$snap" | awk 'NR==1{print $NF}'); [[ $W == <-> ]] || exit 0
while read -r id left top width lab slot; do
  [[ -n $id ]] || continue
  [[ $lab == DASHBOARD || $lab == SIDEBAR ]] && continue
  [[ $slot == <-> ]] && slot=""        # no @slot: the field read here is the window width
  [[ -n $slot ]] && P+=($id)
  if (( left == X0 )); then L+=("$top:$id"); elif (( left + width >= W )); then R+=("$top:$id"); else M+=("$top:$id"); fi
done <<< "$snap"
put() { local names=(${=1}); shift; local i=1; for e in ${(on)@}; do tmux set -p -t "${e#*:}" @label ${names[$i]}; ((i++)); done; }
put "T1 T5 T6" "${(@)L}"; put "T2 T4" "${(@)M}"; put "T3 T7 T8" "${(@)R}"
# ✕ on side-column panes when that column has 2+ cells, always on T2 / T4; + while under 8 terminals
for col in L R; do arr=(${(P)col}); for e in $arr; do tmux set -p -t "${e#*:}" @closable $(( ${#arr} >= 2 )); done; done
for e in $M; do tmux set -p -t "${e#*:}" @closable 1; done
for id in $P; do tmux set -p -t $id @closable 0; done   # a placeholder (CRM slot of a board that is not on screen) never closes
n=$(( ${#L} + ${#M} + ${#R} )); tmux set -t $S @can_add $(( n < 8 ))
floats
