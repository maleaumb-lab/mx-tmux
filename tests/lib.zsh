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
  mkdir -m 700 $TMUX_TMPDIR/tmux-$UID; [[ -z $MT_TEST_DIRS ]] || print -r -- $TMUX_TMPDIR >> $MT_TEST_DIRS      # (run.sh tidies up after a test it had to stop)
  export TMUX=$TMUX_TMPDIR/tmux-$UID/default
  export MT_STATE=$TMUX_TMPDIR/state MT_SETTINGS=$TMUX_TMPDIR/settings.json
  export MT_GEMINI_BIN=/nonexistent MT_PPLX_BIN=/nonexistent MT_MISTRAL_BIN=/nonexistent MT_GROK_BIN=/nonexistent MT_OLLAMA_BIN=/nonexistent MT_OPEN=/usr/bin/true; unset TYPESAFE_API_KEY; export MT_JEV_KEYCHAIN=mt-test-none MT_JEV_URL=http://127.0.0.1:9; unset MT_OLLAMA_URL OLLAMA_MODELS   # never the real apps, accounts or browser
  export MT_HOVER=${MT_HOVER:-$TMUX_TMPDIR/none}       # no helper that watches the real mouse
  export MT_FACES=${MT_FACES:-$TMUX_TMPDIR/none}       # the mascot keeps still, except in the test that plays it
  export MT_CODEX_FONT=${MT_CODEX_FONT:-$TMUX_TMPDIR/none}      # Codex wears >_, except in the tests of its logo
  export MT_USAGE_BIN=${MT_USAGE_BIN:-$TMUX_TMPDIR/none}      # never asks the real Codex account
  export MT_SMALL_FONT=${MT_SMALL_FONT:-$TMUX_TMPDIR/none}      # the same faces in the bar and in the titles, except in the test of the small ones
  export MT_SPIN_FONT=${MT_SPIN_FONT:-$TMUX_TMPDIR/none}
  export MT_CLAUDE_SESSIONS=$TMUX_TMPDIR/sessions      # never the real Claude Code sessions
  export MT_PANELS=$TMUX_TMPDIR/panels.json            # never the commands of the real panels box: no panel, unless a test writes its own file there
  mkdir -p $MT_STATE $MT_CLAUDE_SESSIONS; print '{"panels":[]}' > $MT_PANELS
  export MT_NOTIFY_LOG=${MT_NOTIFY_LOG:-$TMUX_TMPDIR/notify.log}   # tests never send a real Mac notification (a test may name its own log)
}
t_board() {  # t_board [session] [n] : build a board in the background on the isolated server
  BOARD=${1:-board} BOARD_BG=1 BOARD_W=202 BOARD_H=61 BOARD_DIR=/tmp "$ROOT/board.sh" ${2:-4} >/dev/null 2>&1
  t_ready ${1:-board} || t_giveup
}
t_ready() {  # t_ready [session] [kinds] : until that board has these app panes (the bar and the dashboard, unless named) and they, the panels box and the placeholders
             # have drawn something (5 s at most, MT_READY_SECS). If not: says what is wrong, and 1
  local rb=${1:-board} rw="" ; local -a rk=(${@[2,-1]}); (( $#rk )) || rk=(SIDEBAR DASHBOARD)
  till ${MT_READY_SECS:-5} 'rw=$(t_lacks $rb $rk); [[ -z $rw || $rw == "there is no"* ]]'      # (a board that is not there does not come later)
  [[ -z $rw ]] || { print -r -- "    board $rb is not ready: $rw"; return 1; }
}
t_lacks() {  # t_lacks <session> <kind> ... : what that board still lacks, nothing when it is ready
  local o k; local -a no blank
  o=$(tmux list-panes -s -t "=$1" -F '#{?#{@shared}#{@slot},#{@shared}#{@slot},#{@label}} #{C/r:[^ ]}' 2>/dev/null) && [[ -n $o ]] || { print "there is no such board"; return; }
  for k in ${@[2,-1]}; do [[ $'\n'$o == *$'\n'"$k "* ]] || no+=($k); done
  blank=(${(f)"$(print -r -- "$o" | awk '$1 ~ /^(SIDEBAR|DASHBOARD|CRM)$/ && $2 == 0 {print $1}')"})
  (( $#no )) && { print "no pane for $no"; return; }
  (( $#blank )) && print "nothing drawn yet in $blank (waited ${MT_READY_SECS:-5} s)"
}
t_giveup() { t_teardown; exit 1; }      # the board of a test cannot be built: the test ends here, as failed
t_setup() { t_env; t_board board 4; }
# the light board: the panes, sizes, options, keys and hooks of t_setup's (test_harness.zsh compares them), but nothing runs in the bar, the dashboard and the
# panels box (ws.sh knows that one by its command line), and the tabs are bare shells. For tests of what a script does to the panes; whoever looks at what the bar or the dashboard shows, or at a second board, takes t_setup
t_tabs() {
  local x='exec /bin/zsh -fc "zmodload zsh/zselect; zselect -t 90000"' sh='exec /bin/zsh -f' p; [[ -n $TMUX_TMPDIR && $TMUX == $TMUX_TMPDIR/* ]] || t_env
  tmux new-session -d -s board -c /tmp -x 202 -y 61 $sh ';' split-window -h -b -f -d -t %0 -l 30 -c /tmp $x ';' split-window -h -t %0 -l 67% -c /tmp "$x crmdash.sh" ';' \
    split-window -h -t %2 -l 50% -c /tmp $sh ';' split-window -v -t %2 -l 67% -c /tmp $x ';' split-window -v -t %4 -l 50% -c /tmp $sh ';' \
    resize-pane -t %2 -y 26 ';' resize-pane -t %4 -y 17 ';' select-pane -t %0
  local -a q; for p in 0:T1 2:T2 3:T3 5:T4 4:DASHBOARD 1:SIDEBAR; do q+=(set -p -t %${p%:*} @label ${p#*:} ';'); done
  for p in 0 3 5; do q+=(set -p -t %$p @llm shell ';'); done
  tmux "${q[@]}" set -p -t %1 @shared SIDEBAR ';' set -p -t %4 @shared DASHBOARD ';' set -p -t %2 @shared CRM ';' set -p -t %2 @name CRM
  BOARD=board "$ROOT/style.sh"; BOARD=board "$ROOT/lock.sh" save; BOARD=board "$ROOT/relabel.sh"
}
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
  t_ready $S DASHBOARD || t_giveup
}
skip() { print -r -- "SKIP: $*"; return 77; }      # skip <why> : this Mac lacks something the test needs. As the last command of the test: `skip 'no C compiler'; return 77`
native() {  # native hover|settings : REPLY = that program built from this checkout; the build is kept until its source changes. 77 = cannot be built here
  local k=$1 base key fd; REPLY=""
  xcrun -f swiftc >/dev/null 2>&1 || { skip "no swiftc (Command Line Tools)"; return 77; }
  [[ $k != settings ]] || /usr/bin/python3 -c 'import PIL' 2>/dev/null || { skip "no Pillow for the system python (draws the icon)"; return 77; }
  key=$(cat $ROOT/app/$k/*(.) $ROOT/app/make_icon.py | shasum | cut -c1-12); base=${TMPDIR:-/tmp}/mt-native-$UID/$k.$key; mkdir -p $base
  zmodload zsh/system; : >> $base/lock; zsystem flock -f fd $base/lock      # two tests that need it: one builds
  if [[ ! -x $base/$k ]]; then      # from a copy of app/: the build draws a picture into its own folder
    mkdir -p $base/src && cp -R $ROOT/app $base/src/
    if [[ $k == hover ]]; then MT_HOVER=$base/hover $base/src/app/hover/build.sh
    else MT_SETTINGS_APP=$base/Settings.app $base/src/app/settings/build.sh && ln -s $base/Settings.app/Contents/MacOS/MultitaskTmuxSettings $base/settings; fi > $base/build.log 2>&1
  fi
  zsystem flock -u $fd
  [[ -x $base/$k ]] || { print "    $k does not build:"; tail -5 $base/build.log; return 1; }
  REPLY=$base/$k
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
sees() {  # sees <pane> <text> [seconds] : as soon as the pane shows that text
  local sp=$1 st=$2; till ${3:-5} '[[ "$(tmux capture-pane -p -t $sp)" == *"$st"* ]]'
}
ticks() {  # ticks <n> : that many whole rounds of the dashboard, from now (needs MT_TICK_LOG, set before the board starts)
  local tw=$(( $(grep -c '^wait' $MT_TICK_LOG) + $1 )) td=$(live DASHBOARD | cut -d' ' -f2)
  till 15 'tmux send-keys -t $td r; (( $(grep -c "^wait" $MT_TICK_LOG) >= tw ))' || { print "    the dashboard made no $1 rounds in 15 s"; return 1; }
}
window() {  # window [board] [seconds] : a real client that shows the board; it goes with the tmux server of the test
  local wn=$(tmux list-clients -F x 2>/dev/null | grep -c x)
  /usr/bin/python3 -I "$ROOT/tests/client.py" ${1:-board} ${2:-30} >/dev/null 2>&1 </dev/null &
  till 8 '(( $(tmux list-clients -F x 2>/dev/null | grep -c x) > wn ))' || { print "    no window"; return 1; }
}
app_copy() {  # app_copy <script> <lines> ... : APP = a copy of the app in the test's folder, where script.sh runs those lines first (to note who calls it, or to stand in the way)
  APP=$TMUX_TMPDIR/app; mkdir $APP && cp $ROOT/*.(sh|py|zsh|json) $APP/
  while (( $# )); do { print '#!/bin/zsh'; print -r -- "$2"; sed 1d $ROOT/$1.sh; } > $APP/$1.sh; shift 2; done
}
S() { "$ROOT/settings.sh" "$@"; }
A() { "$ROOT/alerts.sh" "$@"; }
W() { "$ROOT/ws.sh" "$@"; }
geo() { tmux display -p -t $1 '#{pane_left} #{pane_top} #{pane_width} #{pane_height}'; }
alive() { tmux list-panes -a -F '#{pane_id}' | grep -qx -- "$1"; }
pv() { tmux show -p -v -t $1 $2 2>/dev/null; }      # an option of a pane
busy() {  # the tab runs something (alerts, looks and closing treat a shell prompt differently)
  local bp=$1; tmux respawn-pane -k -t $bp 'sleep 600'; till 5 '[[ $(tmux display -p -t $bp "#{pane_current_command}") == sleep ]]'
}
assert_eq() { [[ "$1" == "$2" ]] || { print -r -- "    expected [$2] got [$1] :: $3"; return 1; }; }
assert_has() { [[ "$1" == *"$2"* ]] || { print -r -- "    [$2] not found :: $3"; return 1; }; }
assert_not_has() { [[ "$1" != *"$2"* ]] || { print -r -- "    [$2] unexpectedly found :: $3"; return 1; }; }
close2() { BOARD=${BOARD:-board} "$ROOT/tabs.sh" close "$1" >/dev/null 2>&1; BOARD=${BOARD:-board} "$ROOT/tabs.sh" close "$1"; }   # ✕ needs two clicks
export MT_FONT=${MT_FONT:-$ROOT/app/font/MultitaskTmuxMark.ttf}   # Claude's mascot, whether or not this Mac has its font
CM=$(MT_LOGOS=${MT_LOGOS:-0}; source "$ROOT/mt.zsh" 2>/dev/null; print -r -- "$MT_LOOK[claude.mark]"); CM=${(r:3:)CM}      # Claude's mark in a title or a row
