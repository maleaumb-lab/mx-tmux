#!/bin/zsh
# layout.sh to grid|banner [session]   re-arrange board(s) without killing or restarting any pane
# layout.sh mode [session]             print the session's layout (grid|banner)
# layout.sh banner-add <pane> [session]  banner: + on a pane (new column if <3 columns, else bottom of its column)
# layout.sh resize [session]           re-apply even sizes for the current layout
export PATH=/opt/homebrew/bin:/usr/bin:/bin
R=${0:A:h}; source "$R/mt.zsh"
TILE='#{==:#{pane_floating_flag},0}'
sessions() { if [[ -n $1 ]]; then print -r -- $1; else tmux ls -F '#{session_name}' 2>/dev/null | grep '^board'; fi; }
dash() { tmux list-panes -s -t $1 -F '#{@label} #{pane_id}' | awk '$1=="DASHBOARD"{print $2; exit}'; }
ordered() {  # terminal pane ids of session $1 (all windows), by label number
  tmux list-panes -s -t $1 -f "$TILE" -F '#{@label} #{pane_id}' | awk '$1 ~ /^T[0-9]+$/ {print substr($1,2), $2}' | sort -n | awk '{print $2}'
}
sb() { tmux list-panes -s -t $1 -F '#{@label} #{pane_id}' | awk '$1=="SIDEBAR"{print $2; exit}'; }
prep() {  # prep <session> : D = its dashboard cell, SB = its sidebar column (may be empty), SBW = the bar's width, X0 = content left edge, HB = banner rows
  D=$(dash $1); SB=$(sb $1); X0=0
  local -a v; v=("${(@f)$("$R/settings.sh" get-many sidebar.width layout.banner_height)}")   # one settings read
  SBW=$v[1]; [[ $SBW == <16-40> ]] || SBW=22; HB=$v[2]; [[ $HB == <-> ]] || HB=12
  [[ -n $SB ]] && X0=$(( SBW + 1 ))
}
wsize() { tmux display -p -t $1 '#{window_width} #{window_height}'; }
gather() {  # gather <session> <anchor> : every other tile pane of the session goes to its own hidden window (the sidebar column stays)
  local s=$1 a=$2 p
  [[ $(tmux display -p -t $a '#{window_zoomed_flag}') == 1 ]] && tmux resize-pane -Z -t $a
  for p in ${(f)"$(tmux list-panes -s -t $s -f "$TILE" -F '#{pane_id}')"}; do
    [[ $p == $a || $p == $SB ]] || tmux break-pane -d -s $p
  done
  tmux select-window -t $a
}
jn() { tmux join-pane -d "$@"; }   # jn -h|-v [-f] [-l n] -s src -t dst

build_grid() {  # build_grid <session> <ids in label order (>=4)> ; dashboard id in $D
  local s=$1; shift; local -a T=($@)
  gather $s ${T[1]}
  local W H; read W H <<< "$(wsize ${T[1]})"
  [[ -n $SB ]] && tmux resize-pane -t $SB -x $SBW
  jn -h -s ${T[2]} -t ${T[1]}; jn -h -s ${T[3]} -t ${T[2]}
  jn -v -s $D -t ${T[2]}; jn -v -s ${T[4]} -t $D
  (( $#T >= 5 )) && jn -v -s ${T[5]} -t ${T[1]}
  (( $#T >= 6 )) && jn -v -s ${T[6]} -t ${T[5]}
  (( $#T >= 7 )) && jn -v -s ${T[7]} -t ${T[3]}
  (( $#T >= 8 )) && jn -v -s ${T[8]} -t ${T[7]}
  local cw=$(( (W - X0 - 2) / 3 )) rh=$(( (H - 2) / 3 ))
  tmux resize-pane -t ${T[1]} -x $cw; tmux resize-pane -t ${T[2]} -x $cw
  tmux resize-pane -t ${T[2]} -y $rh; tmux resize-pane -t $D -y $rh
  (( $#T >= 5 )) && tmux resize-pane -t ${T[1]} -y $rh
  (( $#T >= 6 )) && tmux resize-pane -t ${T[5]} -y $rh
  (( $#T >= 7 )) && tmux resize-pane -t ${T[3]} -y $rh
  (( $#T >= 8 )) && tmux resize-pane -t ${T[7]} -y $rh
  true
}

build_banner() {  # build_banner <session> "<col1 ids>" "<col2 ids>" "<col3 ids>" ; dashboard id in $D
  local s=$1
  local -a c1=(${=2}) c2=(${=3}) c3=(${=4})
  local a=${c1[1]}; gather $s $a
  local hb=$(( HB - 1 ))
  if [[ -n $SB ]]; then tmux resize-pane -t $SB -x $SBW; jn -v -l $hb -s $D -t $a   # the bar is full height: the dashboard spans the content area only
  else jn -v -f -l $hb -s $D -t $a; fi
  local -a tops=($a); local p prev
  [[ -n ${c2[1]} ]] && { jn -h -s ${c2[1]} -t $a; tops+=(${c2[1]}); }
  [[ -n ${c3[1]} ]] && { jn -h -s ${c3[1]} -t ${tops[-1]}; tops+=(${c3[1]}); }
  for col in c1 c2 c3; do   # each new cell takes its fair share of what is left, so 6+ stacked cells still fit
    local -a cells=(${(P)col}); local k=$#cells j=1 h=0
    prev=""; for p in $cells; do
      if [[ -n $prev ]]; then h=$(tmux display -p -t $prev '#{pane_height}'); jn -v -l $(( h * (k - j) / (k - j + 1) )) -s $p -t $prev; ((j++)); fi
      prev=$p
    done
  done
  size_banner $s
}

size_banner() {  # even column widths, even stacks, dashboard at its fixed height
  local s=$1 W H hb; [[ -n $D ]] || prep $s
  read W H <<< "$(wsize $D)"; hb=$(( HB - 1 ))
  [[ -n $SB ]] && tmux resize-pane -t $SB -x $SBW
  W=$(( W - X0 ))
  tmux resize-pane -t $D -y $hb
  local -A col; local l t id
  while read -r l t id; do col[$l]+="$t:$id "; done < <(tmux list-panes -t $D -f "$TILE" -F '#{pane_left} #{pane_top} #{pane_id} #{@label}' | awk '$4!="DASHBOARD" && $4!="SIDEBAR"{print $1, $2, $3}')
  local -a lefts=(${(on)${(k)col}})
  local n=${#lefts}
  local cw=$(( (W - (n - 1)) / n )) i=0 A=$(( H - hb - 1 ))
  for l in $lefts; do
    local -a cells=(${(on)${=col[$l]}})
    local k=$#cells; local rh=$(( (A - (k - 1)) / k )) j=0
    (( ++i < n )) && tmux resize-pane -t ${cells[1]#*:} -x $cw
    for c in $cells; do (( ++j < k )) && tmux resize-pane -t ${c#*:} -y $rh; done
  done
  tmux resize-pane -t $D -y $hb
}

columns() {  # current banner columns of session $1, one line per column: ids top->bottom
  local -A col; local l t id
  while read -r l t id; do col[$l]+="$t:$id "; done < <(tmux list-panes -t $(dash $1) -f "$TILE" -F '#{pane_left} #{pane_top} #{pane_id} #{@label}' | awk '$4 ~ /^T/ {print $1, $2, $3}')
  for l in ${(on)${(k)col}}; do local -a cells=(${(on)${=col[$l]}}); print -r -- "${(j: :)${cells[@]#*:}}"; done
}

grid_bar() {  # grid_bar <session> : the bar goes back to its width; the three columns share what that takes or gives, in their proportions (not T1 alone)
  local s=$1 W now c1 l m r tot avail
  # one listing: the bar's width now, a pane of the first column (it starts right after the bar, whatever its label), the middle column
  read -r now W c1 l m <<< "$(tmux list-panes -t $D -f "$TILE" -F '#{pane_id} #{pane_left} #{pane_width} #{window_width}' | awk -v sb=$SB -v d=$D '
    {id[NR]=$1; x[NR]=$2; w[NR]=$3; W=$4; if ($1==sb) now=$3; if ($1==d) m=$3}
    END {for (i=1; i<=NR; i++) if (id[i]!=sb && x[i]==now+1) {c=id[i]; l=w[i]; break}; print now, W, c, l, m}')"
  [[ $now == <-> ]] || return 0
  [[ $now == $SBW ]] && return 0
  tmux resize-pane -t $SB -x $SBW
  [[ -n $c1 && $c1 != $D && $l == <-> && $m == <-> ]] || return 0
  r=$(( W - now - 1 - l - 1 - m - 1 )); tot=$(( l + m + r )); avail=$(( W - SBW - 3 ))
  (( r > 0 && tot > 0 && avail > 30 )) || return 0
  tmux resize-pane -t $c1 -x $(( (avail * l + tot / 2) / tot )); tmux resize-pane -t $D -x $(( (avail * m + tot / 2) / tot ))   # rounded: no column gains a cell at every resize
}
busy() { tmux set -t $1 @lock_busy 1; }
finish() { tmux set -t $1 @layout $2; BOARD=$1 "$R/relabel.sh"; BOARD=$1 "$R/lock.sh" save; tmux set -t $1 @lock_busy 0; }   # the new layout is saved before the lock looks again

to() {
  local mode=$1 s
  for s in $(sessions $2); do
    prep $s; [[ -z $D ]] && continue
    busy $s
    [[ $mode == banner ]] && "$R/ws.sh" crm-out $s    # banner has no CRM cell (the dashboard shows the compact CRM)
    local -a ids=(${(f)"$(ordered $s)"})
    if [[ $mode == grid ]]; then
      local dir=$(tmux display -p -t ${ids[1]} '#{pane_current_path}') n
      n=$("$R/ws.sh" crm-slot $s); [[ -n $n ]] && ids=(${ids[1]} $n ${ids[2,-1]})   # the CRM cell is back at T2
      while (( $#ids < 4 )); do
        n=$(tmux new-window -d -t $s -c "$dir" -P -F '#{pane_id}'); tmux set -p -t $n @label T$(( $#ids + 1 )); ids+=($n)
      done
      build_grid $s $ids
    else
      local -a c=("" "" ""); local i=0 p
      for p in $ids; do c[$(( i % 3 + 1 ))]+="$p "; ((i++)); done
      build_banner $s "${c[1]}" "${c[2]}" "${c[3]}"
    fi
    finish $s $mode
    [[ $mode == grid ]] && "$R/ws.sh" settle $s   # the board on screen gets the live CRM box back
    true
  done
}

nw() { local -a w=(${=1}); print $#w; }   # word count (a 1-pane column is 1, not its length)
banner_add() {  # banner_add <clicked pane> <session>
  local s=$2; prep $s
  local -a cols=(${(f)"$(columns $s)"}); local n=$(ordered $s | wc -l)
  (( n >= 8 )) && { tmux display-message "Max 8 terminals"; return; }
  busy $s
  local dir=$(tmux display -p -t ${${1:#auto}:-$D} '#{pane_current_path}')
  local new=$(tmux new-window -d -t $s -c "$dir" -P -F '#{pane_id}'); tmux set -p -t $new @label T9
  local i best=1 tgt=0
  if (( $#cols < 3 )); then cols+=("$new")
  else
    for i in {1..3}; do [[ $1 != auto && " ${cols[$i]} " == *" $1 "* ]] && tgt=$i; done
    for i in {2..3}; do (( $(nw "${cols[$i]}") < $(nw "${cols[$best]}") )) && best=$i; done
    (( tgt == 0 )) || (( $(nw "${cols[$tgt]}") >= 3 )) && tgt=$best      # auto, or a full column: shortest column
    cols[$tgt]+=" $new"
  fi
  build_banner $s "${cols[1]}" "${cols[2]:-}" "${cols[3]:-}"
  finish $s banner; tmux select-pane -t $new
  NEWTAB=$new
}

case $1 in   # to / banner-add take panes out of the window and back: no board switch may swap panes meanwhile
  to) lock; { to $2 $3 >/dev/null } always { unlock } ;;
  mode) m=$(tmux show -v -t ${2:-$(tmux display -p '#{session_name}')} @layout 2>/dev/null); print -r -- ${m:-grid} ;;
  banner-add) NEWTAB=""; s=${3:-$(tmux display -p -t ${${2:#auto}:-.} '#{session_name}')}
          lock; { banner_add $2 $s >/dev/null } always { unlock }
          [[ -n $NEWTAB ]] && "$R/llm.sh" start "$NEWTAB" >/dev/null; true ;;
  resize) s=${2:-$(tmux display -p '#{session_name}')}; prep $s; busy $s
          if [[ $(tmux show -v -t $s @layout 2>/dev/null) == banner ]]; then size_banner $s
          elif [[ -n $SB ]]; then grid_bar $s; fi   # the boards bar keeps its width when the window changes
          BOARD=$s "$R/lock.sh" save; tmux set -t $s @lock_busy 0 ;;   # saved before the lock looks again
esac
