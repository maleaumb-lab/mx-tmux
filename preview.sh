#!/bin/zsh
# preview.sh            build a throwaway board from THIS checkout on its own tmux server and attach to it
# preview.sh stop       end it (only ever the preview server) and delete its folder
# preview.sh look full|subtle|off|cycle     switch the model look inside the preview (also: Ctrl-b L)
# preview.sh alert      raise the two demo alerts again (clicking into a tab acknowledges them, as on a real board)
# preview.sh status     is it running, where, how to attach
# Nothing here touches the live boards: own tmux socket (/tmp/mt-preview/tmux-<uid>/default), own state, a COPY of your settings.
#   T1 Claude (static mock)   T3 ChatGPT (static mock)   T4 a plain shell: ▷ starts a real Claude Code or Codex
#   T5 Claude asking for a permission (needs input)   T6 ChatGPT finished (ready for review)
D=${0:A:h}; setopt extendedglob
P=${MT_PREVIEW_DIR:-/tmp/mt-preview}; SOCK=$P/tmux-$UID/default   # (MT_PREVIEW_DIR: the tests' own copy, /tmp/mt-preview.*)
[[ $P == /tmp/mt-preview || $P == /tmp/mt-preview.[A-Za-z0-9]## ]] || { print -u2 "preview: refusing folder $P"; exit 1; }
DIR=${BOARD_DIR:-$HOME}; [[ -d $DIR ]] || DIR=$HOME   # the folder real boards open in (already trusted by Claude Code)
INSIDE=$TMUX
unset TMUX_PANE BOARD
# Every tmux call made here, and by every script started from here, names the preview socket through $TMUX.
# TMUX_TMPDIR alone is not safe: when that folder is missing, tmux quietly falls back to /tmp, the live boards.
mkdir -p $P/tmux-$UID && chmod 700 $P/tmux-$UID || exit 1
export TMUX=$SOCK
[[ -n $MT_CLAUDE_BIN && $MT_CLAUDE_BIN != $D/preview/claude-preview ]] && export MT_REAL_CLAUDE=$MT_CLAUDE_BIN
export TMUX_TMPDIR=$P MT_STATE=$P/state MT_SETTINGS=$P/settings.json
export MT_CLAUDE_BIN=$D/preview/claude-preview   # ▷ Claude Code: the real CLI, with this checkout's hooks
export MT_NOTIFY_LOG=$P/notify.log               # Mac notifications of preview tabs are written there, not sent
export MT_TEXT_SETTINGS=1                        # ⚙ opens the text menu: the Settings window edits the live boards
ATTACH="env -u TMUX -u TMUX_PANE tmux -S $SOCK attach -t board"
running() { tmux has-session -t '=board' 2>/dev/null; }
tab() { tmux list-panes -t '=board' -F '#{@label} #{pane_id}' | awk -v l=$1 '$1==l{print $2}'; }

mock() {  # mock <label> <kind> <claude|codex> <name> [state note]
  local p=$(tab $1) kind=$2 llm=$3 name=$4 state=$5 note=$6
  [[ -n $p ]] || return 0
  local after="tmux set -p -t $p @llm shell \\; set -pu -t $p @state \\; set -pu -t $p @preview; rm -f ${(q)MT_STATE}/${p#%}; ${(q)D}/alerts.sh apply; exec ${SHELL:-/bin/zsh} -l"
  tmux respawn-pane -k -t $p -c "$DIR" "exec /usr/bin/python3 -I ${(q)D}/preview/mock.py $kind ${(q)after}"   # python = the pane's own process
  tmux set -p -t $p @llm $llm \; set -p -t $p @preview "${state:-working}|$note"
  [[ -n $name ]] && tmux set -p -t $p @name "$name"
}
states() {  # write the demo states the way the hooks would (state file + @state), alerts not yet seen
  local p st note
  tmux list-panes -a -f '#{!=:#{@preview},}' -F '#{pane_id} #{@preview}' | while read -r p st; do
    note=${st#*|}; st=${st%%|*}
    print -r -- "$st|$(date +%s)|$note" > $MT_STATE/${p#%}
    tmux set -p -t $p @state $st \; set -p -t $p @ack 0 \; set -pu -t $p @since
  done
  "$D/alerts.sh" apply
}
build() {
  mkdir -p $MT_STATE
  [[ -f $HOME/.config/multitasktmux/settings.json ]] && cp $HOME/.config/multitasktmux/settings.json $MT_SETTINGS
  [[ -f $HOME/.config/tmux-board/state/usage.json ]] && cp $HOME/.config/tmux-board/state/usage.json $MT_STATE/usage.json
  "$D/settings.sh" set llm_look.enabled true; "$D/settings.sh" set llm_look.strength '"full"'
  local w=202 h=60; [[ -t 1 ]] && { w=$(tput cols); h=$(tput lines); }
  tmux new-session -d -s mt-boot -x 80 -y 24 'sleep 600'   # the server starts here: its tabs inherit none of the build variables below
  BOARD=board BOARD_BG=1 BOARD_W=$w BOARD_H=$h BOARD_DIR=$DIR MT_INITIAL_LLM=shell "$D/board.sh" 6 >/dev/null 2>&1
  tmux kill-session -t '=mt-boot' 2>/dev/null
  running && [[ $(tmux display -p -t '=board:' '#{socket_path}') == ${P:A}/* || $(tmux display -p -t "=board:" "#{socket_path}") == $P/* ]] || { print -u2 "preview: the board did not start"; exit 1; }
  mock T1 claude            claude "mock"
  mock T3 codex             codex  "mock"
  mock T5 claude-permission claude "" input permission
  mock T6 codex-done        codex  "" review deliverable
  tmux set -p -t "$(tab T4)" @name "press ▷"
  tmux set -t board @task_name "Look preview"
  tmux bind-key L run-shell -b "'$D/preview.sh' look cycle >/dev/null 2>&1 || true"
  sleep 0.5; states
  tmux select-pane -t "$(tab T4)"
}

case ${1:-start} in
  start)
    if [[ -n $INSIDE ]]; then
      print -u2 "You are inside tmux. Open a new Terminal window (Cmd-N) and paste there:\n  $D/preview.sh"; exit 1
    fi
    running || build
    if [[ -t 0 && -t 1 ]]; then unset TMUX; exec tmux -S $SOCK attach -t '=board'; fi
    print -r -- "preview board is up. Attach from a new Terminal window with:\n  $ATTACH" ;;
  up) running || build; print -r -- "$ATTACH" ;;       # build without attaching (tests, captures)
  stop)
    [[ $TMUX == $P/tmux-$UID/default && $MT_STATE == $P/state && $P == /tmp/mt-preview* ]] || exit 1
    for f in $MT_STATE/crm_cache.pid $MT_STATE/blink.pid; do [[ -f $f ]] && kill "$(<$f)" 2>/dev/null; done
    command tmux -S $P/tmux-$UID/default kill-server 2>/dev/null   # this socket, never the default one
    sleep 0.6
    pkill -f "alerts.sh blink $P/state" 2>/dev/null
    rm -rf $P
    print "preview stopped, $P removed" ;;
  look)
    running || { print -u2 "preview is not running"; exit 1; }
    "$D/settings.sh" look "${2:-cycle}" || { print -u2 "usage: preview.sh look full|subtle|off|cycle"; exit 2; }
    if [[ $("$D/settings.sh" get llm_look.enabled) == true ]]; then m="Model look: $("$D/settings.sh" get llm_look.strength)"; else m="Model look: off"; fi
    tmux display-message "$m  (Ctrl-b L = next)" 2>/dev/null; print -r -- "$m" ;;
  alert) running || { print -u2 "preview is not running"; exit 1; }; states ;;
  status)
    if running; then print -r -- "running (socket folder $P). Attach:\n  $ATTACH\nStop:\n  $D/preview.sh stop"
    else print "not running. Start: $D/preview.sh"; fi ;;
  *) print -u2 "usage: preview.sh [start|stop|look full|subtle|off|cycle|alert|status]"; exit 2 ;;
esac
