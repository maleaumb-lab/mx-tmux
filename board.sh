#!/bin/zsh
# board            open (or reattach) with 4 terminals
# board 6          open with 6 terminals (4..8)
# board add        add one terminal (up to 8)
# board rm         remove the last added terminal (refuses if it is busy; rm -f forces)
#
# 3x3 grid, dashboard is always the centre cell:
#   4: T1 | T2 | T3        8: T1 | T2 | T3
#      T1 |DASH| T3           T5 |DASH| T7
#      T1 | T4 | T3           T6 | T4 | T8
D=${0:A:h}; source "$D/mt.zsh"
DIR="${BOARD_DIR:-$HOME}"
# One Terminal window shows every board (left sidebar). Plain `board` opens the board the live sidebar is on;
# BOARD=<session> picks one. Only the first board of a tmux server gets the live sidebar, dashboard and CRM box:
# every later board gets placeholders in those slots (ws.sh moves the live panes on a switch).
# `board add` / `board rm` typed in a tab act on that tab's board.
if [[ -z $BOARD ]]; then
  if [[ ( $1 == add || $1 == rm ) && -n $TMUX_PANE ]]; then
    S=$(tmux display -p -t "$TMUX_PANE" '#{session_name}' 2>/dev/null); [[ $S == board* ]] || S=""
  fi
  [[ -n $S ]] || S=$(tmux list-panes -a -f '#{==:#{@shared},SIDEBAR}' -F '#{session_name}' 2>/dev/null | grep '^board' | head -1)
fi
[[ $BOARD == board-1 ]] && BOARD=board      # the bar's name of the first board, its session is `board`
S=${S:-${BOARD:-board}}; export BOARD=$S

pid_of() { tmux list-panes -t $S -f '#{==:#{pane_floating_flag},0}' -F '#{@label} #{pane_id}' | awk -v l="$1" '$1==l{print $2}'; }
count() { tmux list-panes -t $S -f '#{==:#{pane_floating_flag},0}' -F '#{@label}' | grep -c '^T'; }

add_one() {
  if [[ $(tmux show -v -t $S @layout 2>/dev/null) == banner ]]; then "$D/layout.sh" banner-add auto $S   # shortest column
  else "$D/tabs.sh" add "$(pid_of T1)"; fi
}

case "$1" in
  add) add_one; exit ;;
  rm)
    p=$(tmux list-panes -t $S -f '#{==:#{pane_floating_flag},0}' -F '#{@closable} #{pane_current_command} #{pane_id}' | awk '$1==1 && ($2=="zsh"||$2=="bash"){id=$3} END{print id}')
    [[ -z $p ]] && p=$(tmux list-panes -t $S -f '#{==:#{pane_floating_flag},0}' -F '#{@closable} #{pane_id}' | awk '$1==1{id=$2} END{print id}')
    [[ -z $p ]] && { [[ $(tmux show -v -t $S @layout 2>/dev/null) == banner ]] && echo "board: minimum is 1" || echo "board: minimum is 4"; exit 1; }
    "$D/tabs.sh" close $p; exit ;;
esac

WANT=${1:-4}
NEW=0
"$D/ws.sh" adopt   # boards made before the sidebar existed get their column (does nothing otherwise)
if ! tmux has-session -t "=$S" 2>/dev/null; then
  NEW=1
  FIRST=""; [[ -z $(tmux ls -F '#{session_name}' 2>/dev/null | grep '^board') ]] && FIRST=first
  CRMBOX=$(tmux list-panes -a -f '#{==:#{@shared},CRM}' -F '#{pane_id}' 2>/dev/null | head -1)
  SBW=$("$D/settings.sh" get sidebar.width); [[ $SBW == <16-40> ]] || SBW=30
  ph() { print -r -- "${(q)D}/ws.sh placeholder $1"; }
  tmux new-session -d -s $S -c "$DIR" -x "${BOARD_W:-$(tput cols)}" -y "${BOARD_H:-$(tput lines)}"
  L=$(tmux display -p -t "=$S:" '#{pane_id}')
  SB=$(tmux split-window -h -b -f -d -t $L -l $SBW -c "$DIR" -P -F '#{pane_id}' "$(ph SIDEBAR)")   # full-height column on the left
  M=$(tmux split-window -h -t $L -l 67% -c "$DIR" -P -F '#{pane_id}')
  R=$(tmux split-window -h -t $M -l 50% -c "$DIR" -P -F '#{pane_id}')
  C=$(tmux split-window -v -t $M -l 67% -c "$DIR" -P -F '#{pane_id}' "$(ph DASHBOARD)")
  B=$(tmux split-window -v -t $C -l 50% -c "$DIR" -P -F '#{pane_id}')
  for p in "$L:T1" "$M:T2" "$R:T3" "$B:T4" "$C:DASHBOARD" "$SB:SIDEBAR"; do
    tmux set -p -t "${p%%:*}" @label "${p##*:}"
  done
  tmux set -p -t $SB @slot SIDEBAR; tmux set -p -t $C @slot DASHBOARD
  tabs=("$R" "$B" "$L")
  # top-centre cell = the CRM box (zero tokens, `q` leaves a plain shell); one live box per server
  if [[ -n $FIRST || -n $CRMBOX ]]; then
    tmux set -p -t $M @name CRM; tmux respawn-pane -k -t $M -c "$DIR" "$(ph CRM)"; tmux set -p -t $M @slot CRM
  else tabs+=("$M"); fi
  tmux resize-pane -t $M -y $(( $(tmux display -p -t $S '#{window_height}') * 43 / 100 ))
  tmux resize-pane -t $C -y $(( $(tmux display -p -t $S '#{window_height}') * 28 / 100 ))   # control board: room for 8 tabs + usage
  "$D/ws.sh" claim $S $FIRST   # no live sidebar / dashboard / CRM box on this server yet: these slots become them
  for p in $tabs; do "$D/llm.sh" start "$p" "$MT_INITIAL_LLM" || true; done
  tmux select-pane -t $L
fi
"$D/style.sh"
# banner first (it has no CRM cell), then count: `board 8` gives 8 terminals in both layouts
[[ $("$D/settings.sh" get layout.mode) == banner && $(tmux show -v -t $S @layout 2>/dev/null) != banner ]] && "$D/layout.sh" to banner $S
# fill up to N only for a new board or an explicit `board N` (never re-grow a banner on plain re-open)
(( NEW )) || [[ -n $1 ]] && while (( $(count) < WANT && $(count) < 8 )); do add_one; done
"$D/lock.sh" save
"$D/relabel.sh"; [[ -n $BOARD_BG ]] && exit 0
"$D/ws.sh" place $S   # the live panes come to the board about to be shown
exec tmux attach -t "=$S"
