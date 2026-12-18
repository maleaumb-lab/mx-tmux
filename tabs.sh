#!/bin/zsh
# tabs.sh add <pane>    + : add a terminal in the clicked pane's side column, in the cell next to the centre row
# tabs.sh close <pane>  ✕ : close a terminal (asks first if something runs in it)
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
  [[ -n $new ]] || return 1
  tmux set -p -t $new @label T; after; tmux select-pane -t $new
  "$D/llm.sh" start "$new" || true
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

kill_tab() {  # remove a tab (never the dashboard); a middle-column tab hands its slot to a side cell so the dashboard keeps its place
  [[ $(tmux display -p -t $1 '#{@label}#{@slot}') == (DASHBOARD*|SIDEBAR*|*(DASHBOARD|SIDEBAR|CRM)) ]] && return   # never the dashboard, the boards bar or a placeholder
  if [[ $(tmux show -v -t $S @layout 2>/dev/null) != banner && $(colof $1) == mid ]]; then
    local nl=$(panes_in left | wc -l) nr=$(panes_in right | wc -l) side rows src
    if (( nl < 2 && nr < 2 )); then tmux kill-pane -t $1; after; return; fi   # no side cell to hand over: the dashboard just grows into the freed row
    (( nl >= nr )) && side=left || side=right
    rows=("${(@f)$(panes_in $side)}")
    src=${rows[2]##* }              # the centre-row cell of that column
    tmux set -t $S @lock_busy 1
    tmux swap-pane -d -s $src -t $1   # the side session takes the middle slot
    tmux kill-pane -t $1
    tmux set -t $S @lock_busy 0
  else tmux kill-pane -t $1; fi
  after
}

fullwin() {  # open a new Terminal window, full screen width, running $1
  [[ -n $NOWIN ]] && return
  osascript -e 'tell application "Finder" to set sb to bounds of window of desktop' \
            -e "tell application \"Terminal\" to do script \"$1\"" \
            -e 'tell application "Terminal" to set bounds of front window to {0, 25, item 3 of sb, item 4 of sb}' \
            -e 'tell application "Terminal" to activate' >/dev/null
}

view() {  # ◉ toggle: pop the real session out as a big floating pane over the board (Claude redraws at that size), or put it back
  local p=$1 of ph lab dir W H
  of=$(tmux show -p -v -t $p @view_of 2>/dev/null); ph=$(tmux show -p -v -t $p @viewing 2>/dev/null)
  [[ -n $of ]] && { unview $of $p; return; }          # clicked on the placeholder
  [[ -n $ph ]] && { unview $p $ph; return; }          # clicked on the pop-up
  lab=$(tmux display -p -t $p '#{@label}')
  [[ $lab == DASHBOARD || $lab == SIDEBAR || -n $(tmux display -p -t $p '#{@slot}') ]] && return
  [[ $(tmux display -p -t $p '#{pane_floating_flag}') == 1 ]] && { tmux display-message "Floating panes are already pop-ups"; return; }
  dir=$(tmux display -p -t $p '#{pane_current_path}')
  tmux set -t $S @lock_busy 1
  ph=$(tmux new-pane -d -t $p -c "$dir" -P -F '#{pane_id}' "printf '\\n  ◉ $lab is open in the pop-up over the board.\\n  Click ◉ (here or on the pop-up) or press Ctrl-b v to bring it back.\\n\\n'; exec zsh -l")
  tmux set -p -t $ph @label $lab; tmux set -p -t $ph @view_of $p; tmux set -p -t $p @viewing $ph
  tmux swap-pane -d -s $p -t $ph                       # the session floats, the placeholder holds its cell
  read W H <<< "$(tmux display -p -t $p '#{window_width} #{window_height}')"
  tmux resize-pane -t $p -x $(( W * 92 / 100 )) -y $(( H * 88 / 100 ))
  tmux select-pane -t $p
  tmux set -t $S @lock_busy 0; "$D/lock.sh" save
}
unview() {  # unview <session pane> <placeholder>
  tmux set -t $S @lock_busy 1
  if tmux list-panes -a -F '#{pane_id}' | grep -qx -- "$1" && [[ $(tmux display -p -t $1 '#{pane_floating_flag}') == 1 ]]; then
    tmux swap-pane -d -s $1 -t $2; tmux kill-pane -t $2; tmux set -p -u -t $1 @viewing; tmux select-pane -t $1
  else tmux set -p -u -t $2 @view_of; fi
  tmux set -t $S @lock_busy 0; after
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
  tmux swap-pane -s $src -t $dst; tmux select-pane -t $src
  after
}
arm() {  # arm <pane> <action> : first click shows "✕ Close?" / "⇱ New board?" for 3 s; returns 1 when already armed (= confirmed)
  [[ $(tmux show -p -v -t $1 @armed 2>/dev/null) == $2 ]] && { tmux set -p -u -t $1 @armed; return 1; }
  tmux set -p -t $1 @armed $2
  ( sleep 3; [[ $(tmux show -p -v -t $1 @armed 2>/dev/null) == $2 ]] && tmux set -p -u -t $1 @armed ) </dev/null >/dev/null 2>&1 &!
  return 0
}
case $1 in title-at) pane_at $2 $3 title ;; drop) drop $2 $3 $4 ;; add) add $2 ;; close) close $2 ;; kill) kill_tab $2 ;; view) view $2 ;; detach) detach $2 "$3" ;; after) after ;; esac
