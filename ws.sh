#!/bin/zsh
# ws.sh : workspaces. Every board is a tmux session (board, board-2, ...); ONE Terminal window shows one of them.
# Per tmux server there is exactly one live SIDEBAR pane, one live DASHBOARD pane and one live CRM box
# (pane option @shared=<kind>). Every board has a slot for each; a board that is not on screen keeps a
# placeholder there (@slot=<kind>, costs nothing). Switching swaps the live panes into the target's slots.
#   ws.sh switch <board> [client]   show <board>: live panes move into its slots, the client follows
#   ws.sh switch-n <n> [client]     same, n-th board of the list (Ctrl-b 1..9)
#   ws.sh sync [client]             live panes follow the board the client is on (hook: Ctrl-b s, Ctrl-b ( ...)
#   ws.sh new [dir] [client]        create the next board in the background and show it
#   ws.sh close <board> [client]    first call arms for 3 s, second closes (asks if something still runs)
#   ws.sh click <row> <col> [client] [pane]   a click in the sidebar
#   ws.sh dash-click <row> <col> [client] <pane>   a click in the dashboard (its "✓ allow" / "▶ run" buttons)
#   ws.sh fold <board>              fold / open it in the bar: a folded board shows its name alone (@folded)
#   ws.sh move <board> up|down      one place up / down in the bar (kept in @order; session names never change)
#   ws.sh rename <board> [client]   the rename box for that board's name (@task_name)
#   ws.sh adopt                     migrate boards created before the sidebar existed (idempotent)
#   ws.sh list                      n|session|name|input|review|working|tabs|shells|idle seconds|on screen
# Internal: claim <board> [first], place <board>, crm-out <board>, crm-slot <board>, kill <board> [client], placeholder <kind>
export PATH=/opt/homebrew/bin:/usr/bin:/bin
R=${0:A:h}; source "$R/mt.zsh"
ST=${MT_STATE:-$HOME/.config/tmux-board/state}
KINDS=(SIDEBAR DASHBOARD CRM)
typeset -a TOUCHED; MOVED=0; SNAP=""

resnap() { SNAP=$(tmux list-panes -a -F '#{pane_id}|#{session_name}|#{@shared}|#{@slot}|#{@label}|#{pane_pid}|#{pane_floating_flag}' 2>/dev/null); }
real() { print -r -- "$SNAP" | awk -F'|' -v k=$1 '$3==k{print $1, $2, $6; exit}'; }             # "<pane> <session> <pid>" of the live pane
slot() { print -r -- "$SNAP" | awk -F'|' -v s=$1 -v k=$2 '$2==s && $4==k{print $1; exit}'; }    # placeholder of a kind on a board
here() { print -r -- "$SNAP" | awk -F'|' '$3=="SIDEBAR"{print $2; exit}'; }                     # board that holds the live sidebar
boards() {  # in the order of the bar: @order where `move` set one, then board, board-2, ... (same rule as mt_model)
  tmux ls -F '#{session_name}|#{@order}' 2>/dev/null | awk -F'|' '$1 ~ /^board/ {
    k = $2; if (k !~ /^[0-9]+$/) { n = $1; sub(/^board-?/, "", n); if (n !~ /^[0-9]+$/) n = 1; k = 100000 + n }
    printf "%09d|%s\n", k, $1 }' | sort | cut -d'|' -f2-
}
exists() { tmux has-session -t "=$1" 2>/dev/null; }
msg() { tmux display-message "$1" 2>/dev/null; true; }
a_client() {  # most recently used client that is on a board
  tmux list-clients -F '#{client_activity}|#{session_name}|#{client_name}' 2>/dev/null | awk -F'|' '$2 ~ /^board/' | sort -n | tail -1 | cut -d'|' -f3-
}
session_of_client() { tmux list-clients -F '#{client_name}|#{session_name}' 2>/dev/null | awk -F'|' -v c="$1" '$1==c{print $2; exit}'; }
ph_cmd() { print -r -- "${(q)R}/ws.sh placeholder $1"; }
live_cmd() {
  case $1 in
    SIDEBAR) print -r -- "${(q)R}/sidebar.sh" ;;
    DASHBOARD) print -r -- "${(q)R}/dashboard.sh" ;;
    CRM) print -r -- "${(q)R}/crmdash.sh -w; exec ${SHELL:-/bin/zsh} -l" ;;
  esac
}

promote() {  # promote <placeholder> <kind> : a placeholder (only ever a pane this script made) becomes the live pane
  local p=$1 kind=$2
  [[ -n $p && $(tmux display -p -t $p '#{@slot}' 2>/dev/null) == $kind ]] || return 1
  tmux respawn-pane -k -t $p "$(live_cmd $kind)" \; set -p -t $p @shared $kind \; set -p -u -t $p @slot
}
crm_runs() { [[ -n $1 && "$(ps -o command= -p $1 2>/dev/null)" == *crmdash.sh* ]]; }
check_crm() {  # the CRM box was quit (q) or closed: its pane is a plain tab again, and so are the slots that waited for it
  local r rs pid p s
  read -r r rs pid <<< "$(real CRM)"
  if [[ -n $r ]]; then
    crm_runs $pid && return 0
    tmux set -p -u -t $r @shared
  fi
  for p in $(print -r -- "$SNAP" | awk -F'|' '$4=="CRM"{print $1}'); do
    tmux respawn-pane -k -t $p \; set -p -u -t $p @slot \; set -p -u -t $p @name
  done
  resnap
}

place() {  # place <board> [tmux command ...] : the live panes move into <board>'s slots. Sets MOVED and TOUCHED (boards whose panes changed)
  local s=$1 kind r rs pid sl; shift; local -a mv then=("$@")
  MOVED=0; TOUCHED=()
  resnap; check_crm
  for kind in $KINDS; do
    read -r r rs pid <<< "$(real $kind)"; sl=$(slot $s $kind)
    [[ -n $sl ]] || continue
    if [[ -z $r ]]; then   # the live pane is gone (its process died): this board's slot takes over
      [[ $kind == CRM ]] || { promote $sl $kind && (( MOVED++ )); }
      continue
    fi
    [[ $rs == $s ]] && continue
    mv+=(swap-pane -d -s $r -t $sl ';'); (( MOVED++ ))
    if [[ $rs == $MT_PARK ]]; then mv+=(kill-pane -t $sl ';'); else TOUCHED+=($rs); fi
  done
  (( MOVED )) && TOUCHED+=($s)
  TOUCHED=(${(u)TOUCHED})
  (( $#mv + $#then )) && tmux "${mv[@]}" "${then[@]}" 2>/dev/null      # one call = one redraw: the board comes on screen with its bar in place
  resnap
}
post() {  # once per switch, what every dashboard used to redo every 2 s: labels, lock, look
  local s
  for s in "$@"; do
    exists $s || continue
    [[ $(tmux show -v -t "=$s:" @styled 2>/dev/null) == 1 ]] || BOARD=$s "$R/style.sh"
    BOARD=$s "$R/relabel.sh"; BOARD=$s "$R/lock.sh" save
  done
}
wake() {  # redraw now: sidebar, dashboard, and the "is on ..." line of every placeholder
  local p
  for p in $(print -r -- "$SNAP" | awk -F'|' '$3=="SIDEBAR"||$3=="DASHBOARD"{print $1}'); do tmux send-keys -t $p r 2>/dev/null; done
  tmux wait-for -S mt-ws 2>/dev/null; true
}
park() {  # park <live pane> <kind> : the live pane goes to the hidden session; prints the placeholder left in its cell
  local r=$1 kind=$2 ph lab
  if exists $MT_PARK; then ph=$(tmux new-window -d -t "=$MT_PARK:" -P -F '#{pane_id}' "$(ph_cmd $kind)")
  else ph=$(tmux new-session -d -s $MT_PARK -x 80 -y 40 -P -F '#{pane_id}' "$(ph_cmd $kind)"); fi
  [[ -n $ph ]] || return 1
  lab=$(tmux display -p -t $r '#{@label}')
  tmux set -p -t $ph @label "$lab" \; set -p -t $ph @slot $kind
  tmux swap-pane -d -s $r -t $ph || return 1
  print -r -- $ph
}

switch() {
  local s=$1 c=$2
  exists "$s" || { msg "No board $s"; return 1; }
  [[ -n $c ]] || c=$(a_client)
  # showing a board is not input: an alert there is only seen once a key or click lands in its tab
  local -a show=(set -t "=$s:" @focus_at $(( EPOCHSECONDS + 1 ))); [[ -n $c ]] && show+=(';' switch-client -c "$c" -t "=$s")
  lock; { place $s "${show[@]}" } always { unlock }
  wake; post $TOUCHED
}
switch_n() { local -a b=($(boards)); [[ -n ${b[$1]} ]] && switch ${b[$1]} "$2"; }
sync() {
  local c=$1 s
  [[ -n $c ]] || c=$(a_client)
  [[ -n $c ]] && s=$(session_of_client "$c")
  [[ $s == board* ]] || return 0
  lock; { place $s } always { unlock }
  (( MOVED )) || return 0
  tmux set -t "=$s:" @focus_at $(( EPOCHSECONDS + 1 ))
  post $TOUCHED; wake
}

new() {
  local dir=$1 c=$2 n=2 ns cur W H
  if exists board; then while exists board-$n; do ((n++)); done; ns=board-$n; else ns=board; fi
  resnap; cur=$(here); [[ -n $cur ]] || cur=$(boards | head -1)
  if [[ -n $cur ]]; then
    read -r W H <<< "$(tmux display -p -t "=$cur:" '#{window_width} #{window_height}')"
    [[ -n $dir ]] || dir=$(tmux list-panes -t "=$cur:" -F '#{pane_active}|#{@label}|#{pane_current_path}' | awk -F'|' '$2 ~ /^T/ {if ($1==1) {a=$3}; if (!f) {f=$3}} END{print (a!="" ? a : f)}')
  fi
  ( export BOARD=$ns BOARD_BG=1 BOARD_W=${W:-200} BOARD_H=${H:-60}; [[ -n $dir ]] && export BOARD_DIR=$dir; "$R/board.sh" ) >/dev/null 2>&1
  exists $ns || { msg "Could not create a new board"; return 1; }
  switch $ns "$c"
  print -r -- $ns
}

busy_tabs() {  # tabs of a board in which something other than a shell runs (placeholders and the CRM box do not count)
  tmux list-panes -s -t "=$1" -F '#{@label}|#{@slot}|#{@shared}|#{@view_of}|#{pane_current_command}' 2>/dev/null |
    awk -F'|' '$1 ~ /^(T[0-9]+|float)$/ && $2=="" && $3=="" && $4=="" && $5 !~ /^(zsh|bash|sh|fish)$/ {n++} END{print n+0}'
}
close() {
  local s=$1 c=$2 n name
  exists "$s" || return 1
  (( $(boards | wc -l) > 1 )) || { msg "The last board stays open"; return 1; }
  if [[ $(tmux show -v -t "=$s:" @ws_armed 2>/dev/null) != 1 ]]; then   # first click: "✕ Close?" for 3 s
    tmux set -t "=$s:" @ws_armed 1; resnap; wake
    ( sleep ${MT_ARM_SECS:-3}; tmux set -u -t "=$s:" @ws_armed 2>/dev/null; "$R/ws.sh" wake ) </dev/null >/dev/null 2>&1 &!
    return 0
  fi
  tmux set -u -t "=$s:" @ws_armed
  n=$(busy_tabs $s)
  if (( n > 0 )); then
    name=$(tmux show -v -t "=$s:" @task_name 2>/dev/null); name=${${name:-${s/%board/board-1}}//[\"\'\$\`\\;#]/}
    local -a ask=(confirm-before)
    [[ -n $c ]] && ask+=(-t "$c")
    ask+=(-p "Close board $name? $n tab(s) still run something (y/n)" "run-shell \"'$R/ws.sh' kill $s '$c' >/dev/null 2>&1 || true\"")
    if [[ -n $MT_DRYRUN ]]; then print -r -- "tmux ${(qq)ask[@]}"
    elif [[ -z $c && -z $(a_client) ]]; then return 1     # nobody to ask: keep the board
    else tmux "${ask[@]}"; fi
  else kill_board $s "$c"; fi
}
kill_board() {  # the live panes leave first; every window looking at the board moves to its neighbour
  local s=$1 c=$2 other cl kind r rs pid ph p
  exists "$s" || return 1
  local -a b=($(boards)); (( $#b > 1 )) || { msg "The last board stays open"; return 1; }
  local i=${b[(i)$s]}; (( i > 1 )) && other=${b[i-1]} || other=${b[2]}
  lock
  {
    resnap
    if [[ $(here) == $s || -n $(tmux list-clients -t "=$s" -F x 2>/dev/null) ]]; then
      place $other
      for cl in ${(f)"$(tmux list-clients -t "=$s" -F '#{client_name}' 2>/dev/null)"}; do tmux switch-client -c "$cl" -t "=$other"; done
      tmux set -t "=$other:" @focus_at $(( EPOCHSECONDS + 1 ))
    fi
    resnap
    for kind in $KINDS; do   # a live pane with no slot to go to (CRM box, all other boards in banner) waits in the hidden session
      read -r r rs pid <<< "$(real $kind)"
      [[ $rs == $s ]] && { ph=$(park $r $kind) || return 1; }
    done
    resnap
    [[ -z $(print -r -- "$SNAP" | awk -F'|' -v s=$s '$2==s && $3!=""') ]] || { msg "Board not closed: its dashboard could not be moved"; return 1; }
    [[ -z $(tmux list-clients -t "=$s" -F x 2>/dev/null) ]] || return 1
    for p in $(print -r -- "$SNAP" | awk -F'|' -v s=$s '$2==s{print $1}'); do rm -f "$ST/${p#%}" "$ST/${p#%}.status.json" "$ST/${p#%}.produced" "$ST/${p#%}.last" "$ST/${p#%}".applied.*(N); done
    rm -f "$ST/git.$s"
    for p in $(tmux list-panes -s -t "=$MT_MIN" -F '#{pane_id} #{@min_board}' 2>/dev/null | awk -v s=$s '$2==s{print $1}'); do   # its minimized tabs go with it
      rm -f "$ST/${p#%}" "$ST/${p#%}.status.json" "$ST/${p#%}.produced" "$ST/${p#%}.last" "$ST/${p#%}".applied.*(N); tmux kill-pane -t $p
    done
    tmux kill-session -t "=$s"
    resnap
  } always { unlock }
  post $other; wake
}

fold() {  # fold <board> : ⌵ / > in the bar
  if [[ $(tmux show -v -t "=$1:" @folded 2>/dev/null) == 1 ]]; then tmux set -u -t "=$1:" @folded; else tmux set -t "=$1:" @folded 1; fi
  resnap; wake
}
move() {  # move <board> up|down : swap with its neighbour in the bar; every board then carries its place in @order
  local s=$1 d=$2 i j t; local -a b=($(boards))
  i=${b[(i)$s]}; (( i <= $#b )) || return 1
  [[ $d == up ]] && j=$(( i - 1 )) || j=$(( i + 1 ))
  (( j >= 1 && j <= $#b )) || return 0
  t=$b[i]; b[i]=$b[j]; b[j]=$t
  i=0; for t in $b; do (( i++ )); tmux set -t "=$t:" @order $i; done
  resnap; wake
}
rename() {  # rename <board> [client] : the rename box (rename.py), for any board of the bar
  local s=$1 c=$2
  exists "$s" || return 1
  [[ -n $c ]] || c=$(a_client)
  local -a box=(display-popup); [[ -n $c ]] && box+=(-c "$c")
  box+=(-E -w 64 -h 8 -T ' ✎ Rename board ' "BOARD=${(q)s} /usr/bin/python3 ${(q)R}/rename.py board")
  if [[ -n $MT_DRYRUN ]]; then print -r -- "tmux ${(qq)box[@]}"; return 0; fi
  [[ -n $c ]] || return 1
  tmux "${box[@]}" 2>/dev/null; resnap; wake
}
dash_click() {
  local out; out=$(/usr/bin/python3 -I "$R/act.py" dash "$4" "$1" "$2" 2>/dev/null)
  [[ -n $out ]] || return 0
  if [[ -n $3 ]]; then tmux display-message -c "$3" -- "$out" 2>/dev/null; else msg "$out"; fi
  resnap; wake
}

goto_tab() {  # goto_tab <board> <pane> [client] : show the board with that tab selected; you asked for it, so its alert counts as seen
  switch $1 "$3"
  [[ -n $2 ]] || return 0
  tmux select-pane -t $2 2>/dev/null || return 0
  [[ $(tmux display -p -t $2 '#{@state}') == (input|review) ]] && tmux set -p -t $2 @ack 1
  wake
}
click() {  # rows come from mt_rows (the same map the bar draws from); buttons only count when state/bar.map says they were drawn
  local y=$1 x=$2 c=$3 p=$4 n s w h kind row hit rs pid
  resnap
  if [[ -n $p && -n $(print -r -- "$SNAP" | awk -F'|' -v p=$p '$1==p && $4=="SIDEBAR"') ]]; then
    # the bar of a board another window looks at: bring the live panes here
    switch "$(print -r -- "$SNAP" | awk -F'|' -v p=$p '$1==p{print $2}')" "$c"; return
  fi
  mt_model; n=$#BOARDS
  read -r p rs pid <<< "$(real SIDEBAR)"; read -r w h <<< "$(tmux display -p -t ${p:-$BOARDS[1]} '#{pane_width} #{pane_height}')"
  [[ -n $p && $h == <-> ]] || h=200
  mt_rows $h
  row=${ROWS[y+1]}; kind=${row%%|*}; s=${${row#*|}%%|*}
  local -a map; [[ -r $ST/bar.map ]] && map=("${(@f)$(<$ST/bar.map)}")
  case $kind in
    name)
      (( x < 2 )) && { fold $s; return; }
      local zone=3; [[ $(tmux show -v -t "=$s:" @ws_armed 2>/dev/null) == 1 ]] && zone=10   # armed: the whole red "✕ Close?"
      if (( n > 1 && x >= w - zone )); then close $s "$c"; return; fi
      # ✎ ▲ ▼ as drawn: "y|ctl|board|column of ✎|columns from one to the next"; the blank before an icon counts as the icon
      for hit in $map ""; do [[ $hit == "$y|ctl|$s|"* ]] && break; done
      local -a f=("${(@s:|:)hit}"); local step=${f[5]:-1} k=-1
      [[ -n $hit ]] && (( x >= f[4] - 1 )) && k=$(( (x - f[4] + step - 1) / step ))
      if (( k < 0 )); then switch $s "$c"
      elif (( k == 0 || n == 1 )); then rename $s "$c"
      elif (( k == 1 )); then move $s up
      else move $s down; fi ;;
    tab) goto_tab $s "${row##*|}" "$c" ;;
    sum) switch $s "$c" ;;
    git) switch $s "$c" ;;
    min)     # a minimized tab goes back into its board by its ↗ only
      for hit in $map ""; do [[ $hit == "$y|min|${row##*|}|"* ]] && break; done
      [[ -n $hit ]] && (( x >= ${hit##*|} )) || return 0
      BOARD=$s "$R/tabs.sh" restore "${row##*|}" "$c" >/dev/null 2>&1 ;;
    new) new "" "$c" >/dev/null ;;
  esac
}

rclick() {  # rclick <row> [client] [pane] : right click in the boards bar = rename what is on that row: a tab, else its board
  local y=$1 c=$2 p=$3 h row s
  resnap; mt_model
  h=$(tmux display -p -t "$p" '#{pane_height}' 2>/dev/null); [[ $h == <-> ]] || h=200
  mt_rows $h
  row=${ROWS[y+1]}; s=${${row#*|}%%|*}
  case ${row%%|*} in
    name|sum|git) rename "$s" "$c" ;;
    tab|min) [[ -n $c ]] || c=$(a_client); [[ -n $c ]] || return 1
      tmux display-popup -c "$c" -E -w 64 -h 8 -T ' ✎ Rename tab ' "BOARD=${(q)s} /usr/bin/python3 ${(q)R}/rename.py ${(q)row##*|}" 2>/dev/null; resnap; wake ;;
  esac
}

list() {
  mt_model; local i=0 s
  for s in $BOARDS; do
    ((i++)); print -r -- "$i|$s|${B_NAME[$s]}|${B_IN[$s]}|${B_RV[$s]}|${B_WK[$s]}|${B_TABS[$s]}|${B_SHELLS[$s]}|${B_IDLE[$s]}|$(( ${#HERE} && ${+B_TABS[$HERE]} && ${BOARDS[(i)$HERE]} == i ))"
  done
}

claim() {  # claim <board> [first] : a new board's slots become the live panes where the server has none yet
  local s=$1 kind sl
  lock
  {
    resnap
    for kind in $KINDS; do
      [[ -z $(real $kind) ]] || continue
      [[ $kind == CRM && $2 != first ]] && continue
      sl=$(slot $s $kind); [[ -n $sl ]] && promote $sl $kind
    done
    [[ $2 == first ]] || { resnap; check_crm; }
  } always { unlock }
}

crm_out() {  # crm-out <board> : banner has no CRM cell. A placeholder goes; the live box waits in the hidden session
  local s=$1 r rs pid sl ph
  lock
  {
    resnap; check_crm
    sl=$(slot $s CRM); [[ -n $sl ]] && tmux kill-pane -t $sl
    read -r r rs pid <<< "$(real CRM)"
    [[ $rs == $s ]] && { ph=$(park $r CRM) && tmux kill-pane -t $ph; }
  } always { unlock }
}
crm_slot() {  # crm-slot <board> : back to grid: a CRM placeholder in a window of its own (layout.sh puts it at T2); prints its id
  local s=$1 r rs pid ph n
  resnap; check_crm
  read -r r rs pid <<< "$(real CRM)"
  [[ -n $r && $rs != $s && -z $(slot $s CRM) ]] || return 0
  n=$(print -r -- "$SNAP" | awk -F'|' -v s=$s '$2==s && $5 ~ /^T[0-9]+$/ && $7==0' | wc -l)
  (( n < 8 )) || return 0
  ph=$(tmux new-window -d -t "=$s:" -P -F '#{pane_id}' "$(ph_cmd CRM)") || return 0
  tmux set -p -t $ph @slot CRM \; set -p -t $ph @name CRM \; set -p -t $ph @label T2
  print -r -- $ph
}
settle() {  # settle <board> : after a layout change, the board on screen takes the live panes back
  local s=$1
  lock; { resnap; [[ $(here) == $s ]] && place $s } always { unlock }
  (( MOVED )) && { post $TOUCHED; wake; }; true
}

needs_adopt() {  # one listing: is there a board without the bar, a dashboard or a running CRM box that is neither live nor a slot?
  tmux list-panes -a -F '#{session_name}|#{@label}|#{@shared}#{@slot}|#{pane_start_command}' 2>/dev/null | awk -F'|' '
    $1 !~ /^board/ {next}
    $2=="DASHBOARD" {d[$1]=1; if ($3=="") need=1}
    $2=="SIDEBAR" {s[$1]=1}
    $3=="" && $4 ~ /crmdash\.sh/ {need=1}
    END {for (b in d) if (!(b in s)) need=1; exit !need}'
}
adopt() {  # boards made before the sidebar: add the column, keep ONE dashboard and ONE CRM box. No terminal is touched.
  needs_adopt || return 0
  local s d sb w cmd p pid start lab dir did=0 first=""
  local -a ord
  ord=(${(f)"$(tmux ls -F '#{?session_attached,1,0}|#{session_activity}|#{session_name}' 2>/dev/null | awk -F'|' '$3 ~ /^board/' | sort -t'|' -k1,1nr -k2,2nr | cut -d'|' -f3-)"})
  (( $#ord )) || return 0
  w=$("$R/settings.sh" get sidebar.width); [[ $w == <16-40> ]] || w=30
  lock
  {
    for s in $ord; do
      resnap
      d=$(tmux list-panes -s -t "=$s" -F '#{@label}|#{pane_id}' | awk -F'|' '$1=="DASHBOARD"{print $2; exit}')
      [[ -n $d ]] || continue
      [[ -n $first ]] || first=$s
      local changed=0
      tmux set -t "=$s:" @lock_busy 1
      # 1. the sidebar column: a full-height split on the left; the terminals only get narrower
      if [[ -z $(tmux list-panes -s -t "=$s" -F '#{@label}' | grep -x SIDEBAR) ]]; then
        dir=$(tmux display -p -t $d '#{pane_current_path}')
        if [[ -z $(real SIDEBAR) ]]; then
          sb=$(tmux split-window -h -b -f -d -l $w -t $d -c "$dir" -P -F '#{pane_id}' "$(live_cmd SIDEBAR)") && tmux set -p -t $sb @label SIDEBAR \; set -p -t $sb @shared SIDEBAR
        else
          sb=$(tmux split-window -h -b -f -d -l $w -t $d -c "$dir" -P -F '#{pane_id}' "$(ph_cmd SIDEBAR)") && tmux set -p -t $sb @label SIDEBAR \; set -p -t $sb @slot SIDEBAR
        fi
        changed=1; resnap
      fi
      # 2. the dashboard: the first one stays as the live one, the others become placeholders (same pane, same cell)
      IFS='|' read -r lab start <<< "$(tmux display -p -t $d '#{@shared}#{@slot}|#{pane_start_command}')"
      if [[ -z $lab ]]; then
        if [[ $start != *dashboard.sh* ]]; then print -u2 "ws adopt: $s: the DASHBOARD pane runs something else, left alone"
        elif [[ -z $(real DASHBOARD) ]]; then tmux set -p -t $d @shared DASHBOARD
        else tmux respawn-pane -k -t $d "$(ph_cmd DASHBOARD)" \; set -p -t $d @slot DASHBOARD; fi
        changed=1; resnap
      fi
      # 3. CRM boxes: only a pane that still runs crmdash.sh. The first stays live, the others become placeholders
      #    (grid) or go (banner has no CRM cell). A T2 where the box was quit is a normal tab and is not touched.
      local banner=0; [[ $(tmux show -v -t "=$s:" @layout 2>/dev/null) == banner ]] && banner=1
      while IFS='|' read -r p pid start lab; do
        [[ $start == *crmdash.sh* ]] && crm_runs $pid || continue
        if [[ -z $(real CRM) ]]; then
          tmux set -p -t $p @shared CRM
          (( banner )) && { resnap; lab=$(park $p CRM) && tmux kill-pane -t $lab; }
        elif (( banner )); then tmux kill-pane -t $p
        else tmux respawn-pane -k -t $p "$(ph_cmd CRM)" \; set -p -t $p @slot CRM; fi
        changed=1; resnap
      done < <(tmux list-panes -s -t "=$s" -F '#{pane_id}|#{pane_pid}|#{pane_start_command}|#{@shared}#{@slot}' | awk -F'|' '$4==""')
      # 4. look, sizes, labels, lock
      if (( changed )); then
        BOARD=$s "$R/style.sh"
        "$R/layout.sh" resize $s; tmux set -t "=$s:" @lock_busy 1   # the lock stays off until the new layout is the saved one
        BOARD=$s "$R/relabel.sh"; BOARD=$s "$R/lock.sh" save
        did=1
      fi
      tmux set -t "=$s:" @lock_busy 0
    done
    (( did )) && { resnap; s=$(here); place ${s:-$first}; }
  } always { unlock }
  (( did )) && { post $TOUCHED; wake; }; true
}

placeholder() {  # runs in a slot pane: a dim line saying where the live pane is, then it blocks at no cost until the next switch
  local kind=$1 where
  printf '\e[?25l\e[?7l'
  while true; do
    where=$(tmux list-panes -a -f "#{==:#{@shared},$kind}" -F '#{?#{==:#{session_name},'$MT_PARK'},,#{?#{@task_name},#{@task_name},#{?#{==:#{session_name},board},board-1,#{session_name}}}}' 2>/dev/null | head -1)
    printf '\e[H\e[2J\e[38;5;242m'
    case $kind in
      SIDEBAR)   print -rn -- $'\n boards are on\n '"${where:-another board}"$'\n\n click here to\n bring them back' ;;
      DASHBOARD) print -rn -- $'\n  The dashboard is on '"${where:-the board on screen}"$'.\n  Click the left bar of this board to bring it here.' ;;
      CRM)       print -rn -- $'\n  The panels box is on '"${where:-the board on screen}"$'.' ;;
    esac
    printf '\e[0m'
    tmux wait-for mt-ws 2>/dev/null || sleep 3600
  done
}

case $1 in
  switch) switch "$2" "$3" ;;
  switch-n) switch_n "$2" "$3" ;;
  sync) sync "$2" ;;
  new) new "$2" "$3" ;;
  close) close "$2" "$3" ;;
  kill) kill_board "$2" "$3" ;;
  click) click "$2" "$3" "$4" "$5" ;;
  rclick) rclick "$2" "$3" "$4" ;;
  dash-click) dash_click "$2" "$3" "$4" "$5" ;;
  move) move "$2" "$3" ;;
  fold) fold "$2" ;;
  rename) rename "$2" "$3" ;;
  adopt) adopt ;;
  list) list ;;
  claim) claim "$2" "$3" ;;
  place) lock; { place "$2" } always { unlock }; (( MOVED )) && { post $TOUCHED; wake; }; true ;;
  settle) settle "$2" ;;
  crm-out) crm_out "$2" ;;
  crm-slot) crm_slot "$2" ;;
  wake) resnap; wake ;;
  placeholder) placeholder "$2" ;;
  *) print -u2 "usage: ws.sh switch|switch-n|sync|new|close|click|adopt|list"; exit 2 ;;
esac
