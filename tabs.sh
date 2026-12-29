#!/bin/zsh
# tabs.sh add <pane>    + : add a terminal in the clicked pane's side column, in the cell next to the centre row
# tabs.sh close <pane>  ✕ : close a terminal (asks first if something runs in it)
# tabs.sh minimize <pane>  − : the tab leaves the grid (like ✕) but keeps running in the hidden session mt-min;
#                       the boards bar lists it under its board
# tabs.sh restore <pane>   back into its board (a new cell, like +); no-op for a tab that is not minimized
# tabs.sh after         relabel + re-lock (after any add/close)
# Grid rules: the middle column is always T2 | DASHBOARD | T4 (never added to); closing T2 or T4 pulls a
# side cell into that slot so the dashboard never moves (no spare side cell: the cell closes and the dashboard grows into it).
# Each side column holds 1-3 cells, max 8 terminals.
export PATH=/opt/homebrew/bin:/usr/bin:/bin
S=${BOARD:-$(tmux display -p "#{session_name}" 2>/dev/null)}; S=${S:-board}; D=${0:A:h}; source "$D/mt.zsh"
X0=$(mt_x0 $S)   # left edge of the content area (after the boards bar)
W=$(tmux display -p -t $S '#{window_width}')
colof() {  # left | mid | right
  local l w; read -r l w <<< "$(tmux display -p -t $1 '#{pane_left} #{pane_width}')"
  (( l == X0 )) && echo left || { (( l + w >= W )) && echo right || echo mid; }
}
panes_in() {  # pane ids of a side column, top to bottom, as "top height id"
  local want=$1
  tmux list-panes -t $S -f '#{==:#{pane_floating_flag},0}' -F '#{pane_top} #{pane_height} #{pane_id} #{pane_left} #{pane_width}' | while read -r t h id l w; do
    if [[ $want == left ]]; then (( l == X0 )) && echo "$t $h $id"; else (( l + w >= W )) && echo "$t $h $id"; fi
  done | sort -n
}
count() { tmux list-panes -t $S -f '#{==:#{pane_floating_flag},0}' -F '#{@label}' | grep -c '^T'; }
after() { [[ $(tmux show -v -t $S @layout 2>/dev/null) == banner ]] && "$D/layout.sh" resize $S; "$D/relabel.sh"; "$D/lock.sh" save; }

add() {
  [[ $(tmux show -v -t $S @layout 2>/dev/null) == banner ]] && { "$D/layout.sh" banner-add $1 $S; return; }
  (( $(count) >= 8 )) && { tmux display-message "Max 8 terminals"; return; }
  local new; new=$(cell $1) || return 1
  tmux set -p -t $new @label T; after; tmux select-pane -t $new
  "$D/llm.sh" start "$new" || true
}
cell() {  # cell <pane> : split a new grid cell (a plain shell) on the side of that pane; prints its id
  local side=$(colof $1) nl nr
  nl=$(panes_in left | wc -l); nr=$(panes_in right | wc -l)
  if [[ $side == mid ]]; then (( nl <= nr )) && side=left || side=right; fi
  if [[ $side == left ]] && (( nl >= 3 )); then side=right; fi
  if [[ $side == right ]] && (( nr >= 3 )); then side=left; fi
  local rows=("${(@f)$(panes_in $side)}") H=$(tmux display -p -t $S '#{window_height}') new
  local dir=$(tmux display -p -t $1 '#{pane_current_path}')
  if (( ${#rows} == 1 )); then
    new=$(tmux split-window -v -d -t ${rows[1]##* } -l 67% -c "$dir" -P -F '#{pane_id}')
  else   # 2 cells: split the double-height one so the new pane lands on the centre row
    local t h id
    for r in $rows; do read -r t h id <<< "$r"; (( h > H / 2 )) && break; done
    if (( t <= 2 )); then new=$(tmux split-window -v -d -t $id -l 50% -c "$dir" -P -F '#{pane_id}')
    else new=$(tmux split-window -v -b -d -t $id -l 50% -c "$dir" -P -F '#{pane_id}'); fi
  fi
  [[ -n $new ]] && print -r -- $new
}

close() {
  [[ $(tmux display -p -t $1 '#{@closable}') == 1 ]] && { arm $1 close && return; CONFIRMED=1; }
  [[ $(tmux display -p -t $1 '#{@closable}') == 1 ]] || { [[ $(tmux show -v -t $S @layout 2>/dev/null) == banner ]] && tmux display-message "The last terminal stays open" || tmux display-message "This terminal is part of the minimum grid"; return; }
  local cmd=$(tmux display -p -t $1 '#{pane_current_command}') lab=$(tmux display -p -t $1 '#{@label}')
  if [[ $cmd == zsh || $cmd == bash || -n $CONFIRMED ]]; then kill_tab $1
  else
    [[ $cmd == [0-9]*.[0-9]* ]] && cmd=claude
    # confirm-before's -t is a CLIENT, not a pane: let tmux ask on the client that clicked
    local -a ask=(confirm-before -p "Close $lab? $cmd is running there (y/n)" "run-shell \"BOARD=$S '$D/tabs.sh' kill $1 >/dev/null 2>&1 || true\"")
    if [[ -n $MT_DRYRUN ]]; then print -r -- "tmux ${(qq)ask[@]}"; else tmux "${ask[@]}"; fi
  fi
}

kill_tab() { remove_tab $1 kill; }
remove_tab() {  # remove_tab <pane> kill|park : a tab leaves the grid (never the dashboard); a middle-column tab hands its slot to a side cell so the dashboard keeps its place
  [[ $(tmux display -p -t $1 '#{@label}#{@slot}') == (DASHBOARD*|SIDEBAR*|*(DASHBOARD|SIDEBAR|CRM)) ]] && return   # never the dashboard, the boards bar or a placeholder
  if [[ $(tmux show -v -t $S @layout 2>/dev/null) == banner ]]; then
    [[ $2 == park ]] && min_home
    "$D/layout.sh" banner-out $1 $S $2 && return      # in one redraw
    out $1 $2
  elif [[ $(colof $1) == mid ]]; then
    local nl=$(panes_in left | wc -l) nr=$(panes_in right | wc -l) side rows src
    if (( nl < 2 && nr < 2 )); then out $1 $2; after; return; fi   # no side cell to hand over: the dashboard just grows into the freed row
    (( nl >= nr )) && side=left || side=right
    rows=("${(@f)$(panes_in $side)}")
    src=${rows[2]##* }              # the centre-row cell of that column
    tmux set -t $S @lock_busy 1
    tmux swap-pane -d -s $src -t $1   # the side session takes the middle slot
    out $1 $2
    tmux set -t $S @lock_busy 0
  else out $1 $2; fi
  after
}
min_home() { tmux has-session -t "=$MT_MIN" 2>/dev/null || tmux new-session -d -s $MT_MIN -x $(tmux display -p -t $S '#{window_width}') -y $(tmux display -p -t $S '#{window_height}') "exec sleep 2147483647"; }
out() {  # out <pane> kill|park
  if [[ $2 == park ]]; then
    min_home
    tmux set -p -t $1 @min_board $S
    tmux break-pane -d -s $1 -t "=$MT_MIN:"
  else tmux kill-pane -t $1; fi
}

minimize() {  # − : same rules as ✕ (the minimum grid stays), but the tab keeps running in mt-min
  local lab=$(tmux display -p -t $1 '#{@label}')
  [[ $lab == (DASHBOARD|SIDEBAR|NOTE|float) || -n $(tmux display -p -t $1 '#{@slot}#{@view_of}') ]] && return
  [[ -n $(tmux display -p -t $1 '#{@viewing}') ]] && { tmux display-message "Put the pop-up back first (◉)"; return; }
  [[ $(tmux display -p -t $1 '#{@closable}') == 1 ]] || { [[ $(tmux show -v -t $S @layout 2>/dev/null) == banner ]] && tmux display-message "The last terminal stays on the board" || tmux display-message "This terminal is part of the minimum grid"; return; }
  tmux set -p -t $1 @min_label $lab
  remove_tab $1 park
  "$D/ws.sh" wake >/dev/null 2>&1 || true
}

to_last() {  # to_last <pane> : the tab becomes the last one of its board (highest T number), the others keep their order
  local -a ids=($(tmux list-panes -t "=$S:" -f '#{&&:#{==:#{pane_floating_flag},0},#{&&:#{==:#{@slot},},#{==:#{@shared},}}}' -F '#{@label} #{pane_id}' | sed -n 's/^T\([0-9]\)/\1/p' | sort -n | cut -d' ' -f2))
  local i=${ids[(Ie)$1]}; (( i && i < $#ids )) || return 0
  tmux set -t $S @lock_busy 1
  while (( ++i <= $#ids )); do tmux swap-pane -d -s $1 -t $ids[i]; done
  tmux set -t $S @lock_busy 0
  after
}
restore() {  # restore <pane> : a minimized tab goes back into its board (a new cell, as + would add) as the last tab; the board comes on screen
  local b=$(tmux display -p -t $1 '#{@min_board}' 2>/dev/null) c=$2 a before new
  [[ -n $b ]] || return 0
  tmux has-session -t "=$b" 2>/dev/null || { tmux display-message "Its board is gone"; return 1; }
  S=$b; X0=$(mt_x0 $S); W=$(tmux display -p -t $S '#{window_width}')
  (( $(count) >= 8 )) && { tmux display-message "Max 8 terminals: close or minimize one first"; return 1; }
  a=$(tmux list-panes -t "=$S:" -f '#{==:#{pane_floating_flag},0}' -F '#{pane_active} #{@label} #{pane_id}' | awk '$2 ~ /^T[0-9]+$/ {if ($1 == 1) {print $3; f=1; exit} if (!x) x=$3} END{if (!f && x) print x}')
  [[ -n $a ]] || return 1
  if [[ $(tmux show -v -t $S @layout 2>/dev/null) == banner ]] && "$D/layout.sh" banner-in $1 $S; then      # in one redraw
    if [[ $(tmux list-panes -a -f '#{==:#{@shared},SIDEBAR}' -F '#{session_name}') == $S && $(tmux display -p ${c:+-c} ${c:+"$c"} '#{client_session}' 2>/dev/null) == $S ]]
    then "$D/ws.sh" wake; else "$D/ws.sh" switch $S "$c"; fi >/dev/null 2>&1
    return 0
  fi
  if [[ $(tmux show -v -t $S @layout 2>/dev/null) == banner ]]; then
    before=$(tmux list-panes -t "=$S:" -F '#{pane_id}')
    MT_NO_START=1 "$D/layout.sh" banner-add $a $S >/dev/null 2>&1
    new=$(tmux list-panes -t "=$S:" -F '#{pane_id}' | grep -vxF -- "$before" | head -1)
  else new=$(cell $a); fi
  [[ -n $new ]] || { tmux display-message "No room to restore the tab"; return 1; }
  tmux set -t $S @lock_busy 1
  tmux swap-pane -d -s $1 -t $new; tmux kill-pane -t $new
  tmux set -p -u -t $1 @min_board; tmux set -p -u -t $1 @min_label
  tmux set -t $S @lock_busy 0
  after; to_last $1
  "$D/ws.sh" switch $S "$c" >/dev/null 2>&1 || true
  tmux select-pane -t $1
}

fullwin() {  # open a new Terminal window, full screen width, running $1
  [[ -n $NOWIN ]] && return
  osascript -e 'tell application "Finder" to set sb to bounds of window of desktop' \
            -e "tell application \"Terminal\" to do script \"$1\"" \
            -e 'tell application "Terminal" to set bounds of front window to {0, 25, item 3 of sb, item 4 of sb}' \
            -e 'tell application "Terminal" to activate' >/dev/null
}

view() {  # ◉ toggle: pop the real session out as a big floating pane over the board (Claude redraws at that size), or put it back
  local p=$1 of ph lab dir W H cl=$(tmux display -p -t $1 '#{@closable}')
  of=$(tmux show -p -v -t $p @view_of 2>/dev/null); ph=$(tmux show -p -v -t $p @viewing 2>/dev/null)
  [[ -n $of ]] && { unview $of $p; return; }          # clicked on the placeholder
  [[ -n $ph ]] && { unview $p $ph; return; }          # clicked on the pop-up
  lab=$(tmux display -p -t $p '#{@label}')
  [[ $lab == DASHBOARD || $lab == SIDEBAR || -n $(tmux display -p -t $p '#{@slot}') ]] && return
  [[ $(tmux display -p -t $p '#{pane_floating_flag}') == 1 ]] && { tmux display-message "Floating panes are already pop-ups"; return; }
  dir=$(tmux display -p -t $p '#{pane_current_path}')
  read W H <<< "$(tmux display -p -t $p '#{window_width} #{window_height}')"; mt_lock_cmds $S $p
  # one call = one redraw. The new pane is the active one until the end: "=$S:" is it, and P's second format (the active pane) names it
  tmux set -t $S @lock_busy 1 ';' new-pane -t $p -c "$dir" "printf '\\n  ◉ $lab is open in the pop-up over the board.\\n  Click ◉ (here or on the pop-up) or press Ctrl-b v to bring it back.\\n\\n'; exec zsh -l" ';' \
    set -p -t "=$S:" @label $lab ';' set -p -t "=$S:" @view_of $p ';' set -p -t "=$S:" @closable "$cl" ';' set -p -F -t $p @viewing '#{P:,#{pane_id}}' ';' set -p -t $p @closable 0 ';' \
    swap-pane -d -s $p -t "=$S:" ';' resize-pane -t $p -x $(( W * 92 / 100 )) -y $(( H * 88 / 100 )) ';' select-pane -t $p ';' "${LOCKQ[@]}"      # the session floats, the placeholder holds its cell
}
unview() {  # unview <session pane> <placeholder>
  if tmux list-panes -a -F '#{pane_id}' | grep -qx -- "$1" && [[ $(tmux display -p -t $1 '#{pane_floating_flag}') == 1 ]]; then
    local lab cl; IFS='|' read -r lab cl <<< "$(tmux display -p -t $2 '#{@label}|#{@closable}')"; mt_lock_cmds $S $1      # the label of its place now
    tmux set -t $S @lock_busy 1 ';' swap-pane -d -s $1 -t $2 ';' kill-pane -t $2 ';' set -p -u -t $1 @viewing ';' set -p -t $1 @label "$lab" ';' \
      set -p -t $1 @closable "${cl:-0}" ';' select-pane -t $1 ';' "${LOCKQ[@]}"
  else tmux set -p -u -t $2 @view_of; after; fi
}

detach() {  # detach <pane> [client] : the tab becomes T1 of a brand-new board; it shows in the boards bar and the window switches to it
  [[ $(tmux display -p -t $1 '#{@label}') == (DASHBOARD|SIDEBAR) || -n $(tmux display -p -t $1 '#{@slot}') ]] && return
  arm $1 detach && return
  local n=2 NS; while tmux has-session -t "=board-$n" 2>/dev/null; do ((n++)); done; NS=board-$n
  local dir=$(tmux display -p -t $1 '#{pane_current_path}') closable=$(tmux display -p -t $1 '#{@closable}')
  local cols=$(tmux display -p -t $S '#{window_width}') rows=$(tmux display -p -t $S '#{window_height}')
  MT_INITIAL_LLM=shell BOARD=$NS BOARD_BG=1 BOARD_DIR="$dir" BOARD_W=$cols BOARD_H=$((rows + 1)) "$D/board.sh" 4 >/dev/null
  local t1=$(tmux list-panes -t $NS -F '#{@label} #{pane_id}' | awk '$1=="T1"{print $2}')
  tmux swap-pane -d -s $1 -t $t1            # the tab moves; a fresh shell takes its old cell
  (( closable == 1 )) && kill_tab $t1
  after; BOARD=$NS "$D/relabel.sh"; BOARD=$NS "$D/lock.sh" save
  # no second Terminal window: one window shows every board. MT_OPEN_WINDOW=1 keeps the old way (same server, never the default one)
  if [[ -n $MT_OPEN_WINDOW ]]; then fullwin "/opt/homebrew/bin/tmux -S '$(tmux display -p '#{socket_path}')' attach -t $NS"
  else "$D/ws.sh" switch $NS "$2" >/dev/null 2>&1; fi
}

pane_at() {  # pane_at <x> <y> [title] : tile pane whose cell (title row included) holds the point; "title" = title row only
  local id l t w h lab
  while read -r id l t w h lab; do
    (( $1 >= l && $1 < l + w )) || continue
    if [[ $3 == title ]]; then (( $2 == t - 1 )) && { print -r -- $id; return; }
    else (( $2 >= t - 1 && $2 < t + h )) && { print -r -- $id; return; }; fi
  done < <(tmux list-panes -t $S -f '#{==:#{pane_floating_flag},0}' -F '#{pane_id} #{pane_left} #{pane_top} #{pane_width} #{pane_height} #{@label}')
}
drop() {  # drop <source pane> <x> <y> : drag-and-drop a tab onto another tab (they swap); the dashboard never moves
  local src=$1 dst; dst=$(pane_at $2 $3)
  [[ -z $dst || $dst == $src ]] && return
  [[ $(tmux display -p -t $src '#{@label}') == DASHBOARD || $(tmux display -p -t $dst '#{@label}') == DASHBOARD ]] && { tmux display-message "The dashboard stays where it is"; return; }
  [[ $(tmux display -p -t $src '#{@label}#{@slot}')$(tmux display -p -t $dst '#{@label}#{@slot}') == *(SIDEBAR|CRM)* ]] && return   # the boards bar and placeholders are no drag source or target
  if [[ $(tmux display -p -t $src '#{pane_floating_flag}#{@label}') == 0T<-> ]]; then mt_swap $src $dst $S
  else tmux swap-pane -s $src -t $dst; tmux select-pane -t $src; after; fi
}
arm() {  # arm <pane> <action> : first click shows "✕ Close?" / "⇱ New board?" for 3 s; returns 1 when already armed (= confirmed)
  [[ $(tmux show -p -v -t $1 @armed 2>/dev/null) == $2 ]] && { tmux set -p -u -t $1 @armed; return 1; }
  tmux set -p -t $1 @armed $2
  ( sleep ${MT_ARM_SECS:-3}; [[ $(tmux show -p -v -t $1 @armed 2>/dev/null) == $2 ]] && tmux set -p -u -t $1 @armed ) </dev/null >/dev/null 2>&1 &!
  return 0
}
[[ $1 == title-at ]] || mt_strips_off
case $1 in title-at) pane_at $2 $3 title ;; drop) drop $2 $3 $4 ;; add) add $2 ;; close) close $2 ;; kill) kill_tab $2 ;; view) view $2 ;; minimize) minimize $2 ;; restore) restore $2 "$3" ;; detach) detach $2 "$3" ;; after) after ;; esac
