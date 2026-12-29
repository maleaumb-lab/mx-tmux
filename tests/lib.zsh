# Test helpers. Every test runs on an isolated tmux server, temp settings and temp state:
# the live `board` session and ~/.config/multitasktmux are never touched.
ROOT=${${(%):-%x}:A:h:h}
export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin
# The socket is named in $TMUX, not only through TMUX_TMPDIR: when the TMUX_TMPDIR folder is missing (something
# removed /tmp/mt-test.* while a test ran), tmux silently falls back to /tmp, the LIVE server, and a test's
# respawn-pane or kill-server lands on the real boards. With $TMUX set, a lost folder is only an error.
# MT_TEST_BASE=<folder> puts the test folders somewhere else than /tmp (several checkouts testing at once).
t_env() {
  export MT_LOGOS=${MT_LOGOS:-0}   # the plain marks, whether or not this Mac has the logo font
  unset TMUX TMUX_PANE BOARD
  mkdir -p ${MT_TEST_BASE:-/tmp}
  export TMUX_TMPDIR=$(mktemp -d ${MT_TEST_BASE:-/tmp}/mt-test.XXXXXX)
  mkdir -m 700 $TMUX_TMPDIR/tmux-$UID
  export TMUX=$TMUX_TMPDIR/tmux-$UID/default
  export MT_STATE=$TMUX_TMPDIR/state MT_SETTINGS=$TMUX_TMPDIR/settings.json
  export MT_GEMINI_BIN=/nonexistent MT_PPLX_BIN=/nonexistent MT_MISTRAL_BIN=/nonexistent MT_GROK_BIN=/nonexistent MT_OLLAMA_BIN=/nonexistent MT_OPEN=/usr/bin/true; unset TYPESAFE_API_KEY; export MT_JEV_KEYCHAIN=mt-test-none MT_JEV_URL=http://127.0.0.1:9; unset MT_OLLAMA_URL OLLAMA_MODELS   # never the real apps, accounts or browser
  export MT_HOVER=${MT_HOVER:-$TMUX_TMPDIR/none}       # no helper that watches the real mouse
  export MT_FACES=${MT_FACES:-$TMUX_TMPDIR/none}       # the mascot keeps still, except in the test that plays it
  export MT_CLAUDE_SESSIONS=$TMUX_TMPDIR/sessions      # never the real Claude Code sessions
  mkdir -p $MT_STATE $MT_CLAUDE_SESSIONS
  export MT_NOTIFY_LOG=${MT_NOTIFY_LOG:-$TMUX_TMPDIR/notify.log}   # tests never send a real Mac notification (a test may name its own log)
}
t_board() {  # t_board [session] [n] : build a board in the background on the isolated server
  BOARD=${1:-board} BOARD_BG=1 BOARD_W=202 BOARD_H=61 BOARD_DIR=/tmp "$ROOT/board.sh" ${2:-4} >/dev/null 2>&1
  sleep 0.3
}
t_setup() { t_env; t_board board 4; }
t_old_board() {  # t_old_board [session] : a board as board.sh built it before the boards bar existed (own dashboard, own CRM box, no slots)
  local S=${1:-board} L M R C B p
  tmux new-session -d -s $S -c /tmp -x 202 -y 61
  L=$(tmux display -p -t "=$S:" '#{pane_id}')
  M=$(tmux split-window -h -t $L -l 67% -c /tmp -P -F '#{pane_id}')
  R=$(tmux split-window -h -t $M -l 50% -c /tmp -P -F '#{pane_id}')
  C=$(tmux split-window -v -t $M -l 67% -c /tmp -P -F '#{pane_id}' "'$ROOT/dashboard.sh'")
  B=$(tmux split-window -v -t $C -l 50% -c /tmp -P -F '#{pane_id}')
  for p in "$L:T1" "$M:T2" "$R:T3" "$B:T4" "$C:DASHBOARD"; do tmux set -p -t "${p%%:*}" @label "${p##*:}"; done
  tmux set -p -t $M @name CRM
  tmux respawn-pane -k -t $M -c /tmp "'$ROOT/crmdash.sh' -w; exec /bin/zsh -l"
  tmux resize-pane -t $M -y 26; tmux resize-pane -t $C -y 17
  BOARD=$S "$ROOT/style.sh"; tmux set -u -t $S @styled; BOARD=$S "$ROOT/lock.sh" save; BOARD=$S "$ROOT/relabel.sh"
  sleep 0.3
}
x0() { local sb=$(pid_of SIDEBAR ${1:-board}); [[ -n $sb ]] && tmux display -p -t $sb '#{e|+:#{e|+:#{pane_left},#{pane_width}},1}' || print 0; }   # left edge of the content area (after the boards bar)
live() { tmux list-panes -a -f "#{==:#{@shared},$1}" -F '#{session_name} #{pane_id}'; }       # live pane of a kind: "<board> <pane>"
slot_of() { tmux list-panes -s -t "=$1" -f "#{==:#{@slot},$2}" -F '#{pane_id}'; }               # placeholder of a kind on a board
running() {  # running <script> : panes of THIS test server whose own process is that script (never counts the live boards)
  local pid n=0
  for pid in $(tmux list-panes -a -F '#{pane_pid}'); do [[ "$(ps -o command= -p $pid 2>/dev/null)" == *"$1"* ]] && ((n++)); done
  print $n
}
t_teardown() {
  [[ -n $TMUX_TMPDIR && $TMUX_TMPDIR == ${MT_TEST_BASE:-/tmp}/mt-test.* ]] || return 0
  tmux -S "$TMUX_TMPDIR/tmux-$UID/default" kill-server 2>/dev/null   # this socket by name, never "whatever tmux finds"
  rm -rf "$TMUX_TMPDIR"
}
pid_of() { tmux list-panes -t ${2:-board} -F '#{@label} #{pane_id}' | awk -v l=$1 '$1==l{print $2}'; }
rowof() {  # rowof "<kind>|<board>[|<pane>]" [board]: its row (y) in the live bar
  ( source "$ROOT/mt.zsh"; mt_model; mt_rows $(tmux display -p -t $(live SIDEBAR | cut -d' ' -f2) '#{pane_height}'); print $(( ${ROWS[(Ie)$1]} - 1 )) )
}
till() {  # till <seconds> '<condition>' : goes on as soon as the condition holds (instead of a fixed sleep)
  local n=$(( $1 * 20 )); while ! eval "$2"; do (( n-- > 0 )) || return 1; sleep 0.05; done
}
dash() {  # dash [-e] <text> : the dashboard's screen, redrawn, as soon as it shows <text> (after 6 s: as it is); -e = with colour codes
  local e=""; [[ $1 == -e ]] && { e=-e; shift; }
  local d=$(live DASHBOARD | cut -d' ' -f2) c i
  for i in {0..119}; do
    (( i % 20 )) || tmux send-keys -t $d r
    c=$(tmux capture-pane -p $e -t $d); [[ $c == *"$1"* ]] && break; sleep 0.05
  done
  print -r -- "$c"
}
assert_eq() { [[ "$1" == "$2" ]] || { print -r -- "    expected [$2] got [$1] :: $3"; return 1; }; }
assert_has() { [[ "$1" == *"$2"* ]] || { print -r -- "    [$2] not found :: $3"; return 1; }; }
assert_not_has() { [[ "$1" != *"$2"* ]] || { print -r -- "    [$2] unexpectedly found :: $3"; return 1; }; }
close2() { BOARD=${BOARD:-board} "$ROOT/tabs.sh" close "$1" >/dev/null 2>&1; BOARD=${BOARD:-board} "$ROOT/tabs.sh" close "$1"; }   # ✕ needs two clicks
export MT_FONT=${MT_FONT:-$ROOT/app/font/MultitaskTmuxMark.ttf}   # Claude's mascot, whether or not this Mac has its font
CM=$(MT_LOGOS=${MT_LOGOS:-0}; source "$ROOT/mt.zsh" 2>/dev/null; print -r -- "$MT_LOOK[claude.mark]"); CM=${(r:3:)CM}      # Claude's mark in a title or a row
