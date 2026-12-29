# Workspaces: one window, a boards bar on the left, ONE live sidebar / dashboard / CRM box per tmux server.
W() { "$ROOT/ws.sh" "$@"; }
S() { "$ROOT/settings.sh" "$@"; }
geo() { tmux display -p -t $1 '#{pane_left} #{pane_top} #{pane_width} #{pane_height}'; }
settle() {  # until the layout has not changed for 0.4 s (the resize hook runs in the background)
  local a b=x n=0 i; for i in {1..60}; do a=$(tmux display -p -t "=board:" "#{window_layout}"); [[ $a == $b ]] && (( ++n >= 8 )) && return 0; [[ $a == $b ]] || n=0; b=$a; sleep 0.05; done
}
win() { tmux display -p -t "=${1:-board}:" '#{window_width} #{window_height}'; }
alive() { tmux list-panes -a -F '#{pane_id}' | grep -qx -- "$1"; }
two() { t_setup; t_board board-2 4; }
busy() { tmux respawn-pane -k -t $1 'sleep 600'; sleep 0.2; }
attach() {  # attach <session> <seconds> : a real client on a pseudo-terminal, gone after <seconds>
  ( python3 - "$1" "$2" <<'PY'
import os, pty, sys, time
pid, fd = pty.fork()
if pid == 0:
    os.environ["TERM"] = "xterm-256color"; os.execvp("tmux", ["tmux", "attach", "-t", "=" + sys.argv[1]])
end = time.time() + float(sys.argv[2])
import select
while time.time() < end:
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        try: os.read(fd, 65536)
        except OSError: break
os.kill(pid, 9)
PY
  ) >/dev/null 2>&1 &
  local i; for i in {1..40}; do [[ -n $(tmux list-clients -F x 2>/dev/null) ]] && break; sleep 0.1; done
}

# ---- slots
test_placeholder_costs_nothing() {
  two; trap t_teardown EXIT
  local pid=$(tmux display -p -t $(slot_of board-2 DASHBOARD) '#{pane_pid}') a b
  sleep 0.5; a=$(ps -o time= -p $pid); sleep 1.5; b=$(ps -o time= -p $pid)
  assert_eq "$b" "$a" 'placeholder used no CPU'
}
test_switch_moves_the_three_live_panes() {
  two; trap t_teardown EXIT
  local sb=$(pid_of SIDEBAR) d=$(pid_of DASHBOARD) c=$(pid_of T2)
  local gs=$(geo $(slot_of board-2 SIDEBAR)) gd=$(geo $(slot_of board-2 DASHBOARD)) gc=$(geo $(slot_of board-2 CRM))
  local t1=$(pid_of T1) t1b=$(pid_of T1 board-2) pid=$(tmux display -p -t $d '#{pane_pid}')
  W switch board-2 "" || return 1
  assert_eq "$(live SIDEBAR)" "board-2 $sb" sidebar-moved && assert_eq "$(live DASHBOARD)" "board-2 $d" dashboard-moved &&
  assert_eq "$(live CRM)" "board-2 $c" crm-moved || return 1
  assert_eq "$(geo $sb)|$(geo $d)|$(geo $c)" "$gs|$gd|$gc" 'they sit exactly in the slots' || return 1
  assert_eq "$(tmux display -p -t $d '#{pane_pid}')" "$pid" same-dashboard-process || return 1
  [[ -n $(slot_of board SIDEBAR) && -n $(slot_of board DASHBOARD) && -n $(slot_of board CRM) ]] || { print "board kept no placeholders"; return 1; }
  assert_eq "$(pid_of T1) $(pid_of T1 board-2)" "$t1 $t1b" terminals-untouched &&
  assert_eq "$(tmux list-panes -t board -F '#{@label}' | sort | tr '\n' ' ')" "DASHBOARD SIDEBAR T1 T2 T3 T4 " labels-board &&
  assert_eq "$(tmux list-panes -t board-2 -F '#{@label}' | sort | tr '\n' ' ')" "DASHBOARD SIDEBAR T1 T2 T3 T4 " labels-board-2
}
test_one_dashboard_after_switching_back_and_forth() {
  two; trap t_teardown EXIT; t_board board-3 4
  local d=$(pid_of DASHBOARD) pid; pid=$(tmux display -p -t $d '#{pane_pid}')
  local b; for b in board-2 board-3 board board-3 board-2 board; do W switch $b "" || return 1; done
  assert_eq "$(running dashboard.sh)" 1 one-dashboard && assert_eq "$(running sidebar.sh)" 1 one-sidebar && assert_eq "$(running crmdash.sh)" 1 one-crm &&
  assert_eq "$(live DASHBOARD)" "board $d" back-home && assert_eq "$(tmux display -p -t $d '#{pane_pid}')" "$pid" never-restarted &&
  assert_eq "$(tmux list-panes -a -F '#{@slot}' | grep -c .)" 6 'three placeholders on each other board' || return 1
  tmux kill-pane -t $d; W switch board-2 ""; till 4 '[[ $(running dashboard.sh) == 1 ]]'      # a dead dashboard: the slot of the board on screen takes over
  assert_eq "$(live DASHBOARD | cut -d' ' -f1) $(running dashboard.sh)" "board-2 1" replaced
}
test_dashboard_shows_the_board_it_is_on_and_placeholders_say_where() {
  two; trap t_teardown EXIT
  assert_has "$(tmux capture-pane -p -t $(slot_of board-2 DASHBOARD))" "The dashboard is on board" where || return 1
  BOARD=board-2 "$ROOT/name.sh" set board "Second"
  W switch board-2 ""
  local c=$(dash Second)
  assert_has "$c" "Second" board-name-of-board-2 && assert_eq "$(print -r -- "$c" | grep -c ' T[0-9] ')" 4 'rows of board-2 (CRM box included)' || return 1
  local ph=$(slot_of board SIDEBAR); till 3 '[[ "$(tmux capture-pane -p -t $ph)" == *Second* ]]'
  assert_has "$(tmux capture-pane -p -t $ph)" "Second" 'the other board says where the bar went'
}
test_dashboard_rows_skip_bar_and_placeholders() {
  two; trap t_teardown EXIT
  local d=$(pid_of DASHBOARD)
  tmux swap-pane -d -s $d -t $(slot_of board-2 DASHBOARD); sleep 0.3; tmux send-keys -t $d r; sleep 1.2   # the dashboard alone on board-2: T2 there is a CRM placeholder
  local c=$(tmux capture-pane -p -t $d)
  assert_not_has "$c" " T2 " 'the CRM placeholder has no row' && assert_not_has "$c" "SIDEBAR" 'the bar has no row' &&
  assert_eq "$(print -r -- "$c" | grep -c ' T[0-9] ')" 3 'one row per real tab'
}
test_live_panes_follow_the_window() {
  two; trap t_teardown EXIT
  local h; for h in client-session-changed client-attached; do assert_has "$(tmux show-hooks -t board-2 $h)" "ws.sh' sync" "hook $h" || return 1; done
  attach board 9
  local c=$(tmux list-clients -F '#{client_name}' | head -1); [[ -n $c ]] || { print "no client"; return 1; }
  tmux switch-client -c "$c" -t "=board-2"     # like Ctrl-b s / Ctrl-b ) : not through ws.sh
  till 8 '[[ $(live CRM | cut -d" " -f1) == board-2 ]]'      # the CRM box moves last
  assert_eq "$(live SIDEBAR | cut -d' ' -f1) $(live DASHBOARD | cut -d' ' -f1)" "board-2 board-2" followed || return 1
  W switch board "$c"      # and the other way round: a switch moves the window
  assert_eq "$(tmux list-clients -F '#{session_name}')" board 'the one window switched'
}
test_switch_is_not_input_for_alerts() {
  two; trap t_teardown EXIT
  S set alerts.input.fill true
  local p=$(pid_of T1 board-2); busy $p; tmux select-pane -t $p; tmux set -p -t $p @state input; "$ROOT/alerts.sh" apply
  attach board 6; local c=$(tmux list-clients -F '#{client_name}' | head -1)
  sleep 1.2; W switch board-2 "$c"; "$ROOT/alerts.sh" apply; sleep 0.3; "$ROOT/alerts.sh" apply
  assert_eq "$(tmux show -p -v -t $p window-style)" "bg=colour52" 'alert survives the switch' && assert_eq "$(tmux show -p -v -t $p @ack)" "" not-acknowledged
}

# ---- the bar
test_sidebar_lists_boards_and_highlights_the_one_on_screen() {
  two; trap t_teardown EXIT
  BOARD=board-2 "$ROOT/name.sh" set board "CRM dev"
  local f=$("$ROOT/sidebar.sh" frame 30 40 | sed $'s/\e\\[[0-9;?]*[A-Za-z]//g')
  local -a L=("${(@f)f}")
  assert_eq "$(W list | cut -d'|' -f1-6)" $'1|board|board-1|0|0|0\n2|board-2|CRM dev|0|0|0' 'list: number, session, name, waiting, review, working' || return 1
  assert_has "${L[1]}" "⌵ 1 board-1" 'current marked, no title row' && assert_has "$f" $'\n⌵ 2 CRM dev' 'second named' &&
  assert_has "${L[2]}" "  $   T1 tmp  ○ shell" 'its tabs below it' && assert_has "$f" " + New board" new-row || return 1
  assert_has "$("$ROOT/sidebar.sh" frame 30 40)" $'\e[1;38;5;220mboard-1' 'highlight colour, bold' || return 1
  f=$(tmux display -p -t $(pid_of SIDEBAR) '#{E:pane-border-format}')
  assert_has "$f" " BOARDS " title && assert_eq "$(grep -o "range=control|." <<< "$f")" "range=control|5" 'its only button: settings' || return 1
  f=$(tmux display -p -t $(slot_of board-2 CRM) '#{E:pane-border-format}')
  assert_has "$f" " CRM" "its name" && assert_not_has "$f" "range=control" 'placeholder has no buttons' || return 1
  W switch board-2 ""; f=$("$ROOT/sidebar.sh" frame 30 40 | sed $'s/\e\\[[0-9;?]*[A-Za-z]//g')
  assert_has "$f" "⌵ 2 CRM dev" highlight-follows && assert_has "$f" "⌵ 1 board-1" other-plain
}
test_sidebar_badges_use_settings_colours() {
  two; trap t_teardown EXIT
  S set colours.input '"colour196"'; S set colours.review '"#3366ff"'; S set colours.working '"colour46"'
  local a=$(pid_of T1 board-2) b=$(pid_of T3 board-2) c=$(pid_of T4 board-2) p
  for p in $a $b $c; do busy $p; done
  tmux set -p -t $a @state input; tmux set -p -t $b @state review; tmux set -p -t $c @state working
  local f=$("$ROOT/sidebar.sh" frame 30 40)
  assert_has "$f" $'\e[1;38;2;255;59;48m○ input' 'input: red text, no block' && assert_has "$f" $'\e[1;38;2;51;102;255m○ review' 'review: coloured text, no block' &&
  assert_has "$f" $'\e[38;5;46m○ working' working-status || return 1
  tmux set -p -t $b @ack 1; f=$("$ROOT/sidebar.sh" frame 30 40)
  assert_not_has "$f" "review" 'a seen review is ready again' || return 1
  till 6 '[[ "$(tmux capture-pane -p -t $(pid_of SIDEBAR))" == *"○ input"* ]]' || { print "the live bar does not show it"; return 1; }
  # fill: the board's row takes the tint until the alert is seen (nothing blinks in the bar)
  S reset; S set alerts.input.fill true
  assert_has "$("$ROOT/sidebar.sh" frame 30 40)" $'\e[48;5;52mboard-2' 'same tint as the tab' || return 1
  tmux set -p -t $a @ack 1; assert_not_has "$("$ROOT/sidebar.sh" frame 30 40)" $'\e[48;5;52m' 'tint stops once seen' || return 1
}
test_click_binding_keeps_default_elsewhere() {
  t_setup; trap t_teardown EXIT
  local k=$(tmux list-keys -T root MouseDown1Pane)
  assert_has "$k" '#{==:#{@label},SIDEBAR}' only-the-bar && assert_has "$k" "ws.sh' click" click && assert_has "$k" "|| true" silent &&
  assert_has "$k" "'' 'select-pane -t = ; send-keys -M' ; if -F -t = " && assert_has "$k" 'mt-strip' 'a strip takes no click' && assert_has "$k" '#{==:#{@shared},DASHBOARD}' 'default behaviour kept for every other pane (then: a button of the dashboard)' || return 1
  # and it is exactly what tmux binds by default (checked on a bare server)
  local bare=$(mktemp -d $TMUX_TMPDIR/bare.XXXX)/s   # its own socket, by name
  local def=$(tmux -S $bare new-session -d -s x; tmux -S $bare list-keys -T root MouseDown1Pane; tmux -S $bare kill-server)
  assert_has "$def" 'select-pane -t = \; send-keys -M' 'tmux default unchanged'
}
test_click_rows_switch_close_new() {
  two; trap t_teardown EXIT
  local y=$(rowof 'name|board-2') k
  W click $y 4 ""; assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board-2 'name row = that board' || return 1
  W click 0 4 ""; assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board 'row 0 = first board' || return 1
  W click $(( y - 1 )) 4 ""; assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board 'a blank row does nothing' || return 1
  W click 1 3 "" $(slot_of board-2 SIDEBAR); assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board-2 'a click on a placeholder brings the bar there' || return 1
  for k in 1 2 9; do assert_has "$(tmux list-keys -T prefix $k)" "ws.sh' switch-n $k" "Ctrl-b $k" || return 1; done
  W switch-n 7 ""; assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board-2 'no 7th board: nothing moves' || return 1
  W switch-n 1 ""; assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board 'Ctrl-b 1' || return 1
  W click $(( y + 1 )) 28 ""; assert_eq "$(live SIDEBAR | cut -d' ' -f1)$(tmux show -v -t board-2 @ws_armed 2>/dev/null)" board-2 'a tab row goes to the tab and has no ✕' || return 1
  W click $y 21 ""; assert_eq "$(tmux show -v -t board-2 @ws_armed 2>/dev/null)" "" 'column 21 is not the ✕' || return 1
  W switch board ""; W click $y 28 ""; assert_eq "$(tmux show -v -t board-2 @ws_armed)" 1 '✕ arms' && tmux has-session -t "=board-2" || return 1
  W click $y 21 ""; ! tmux has-session -t "=board-2" 2>/dev/null || { print "the second click, on the word Close?, did not close"; return 1; }
  W close board ""; W close board ""; W kill board ""; tmux has-session -t "=board" || { print "the last board was closed"; return 1; }
  assert_not_has "$("$ROOT/sidebar.sh" frame 30 40)" "✕" 'no ✕ on the only board' || return 1
  W click $(rowof 'new|') 4 ""; tmux has-session -t "=board-2" || { print "+ New board row did nothing"; return 1; }
  assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board-2 'the new board is shown'
}

# ---- new / close
test_close_the_board_on_screen_keeps_the_live_panes() {
  two; trap t_teardown EXIT
  local sb=$(pid_of SIDEBAR) d=$(pid_of DASHBOARD) c=$(pid_of T2) pid; pid=$(tmux display -p -t $d '#{pane_pid}')
  local keep=$(tmux list-panes -s -t "=board-2" -F '#{pane_id} #{@slot}' | awk '$2==""{print $1}' | sort | tr '\n' ' ')
  attach board 9; local cl=$(tmux list-clients -F '#{client_name}' | head -1)
  W close board "$cl"; W close board "$cl" || return 1
  ! tmux has-session -t "=board" 2>/dev/null || { print "board still there"; return 1; }
  till 3 '[[ $(tmux list-clients -F "#{session_name}") == board-2 ]]'; assert_eq "$(tmux list-clients -F '#{session_name}')" board-2 'the window moved to the neighbour first' || return 1
  assert_eq "$(live SIDEBAR)|$(live DASHBOARD)|$(live CRM)" "board-2 $sb|board-2 $d|board-2 $c" 'live panes moved out first' &&
  assert_eq "$(tmux display -p -t $d '#{pane_pid}')" "$pid" same-dashboard-process && assert_eq "$(running dashboard.sh)" 1 one-dashboard || return 1
  local now=$(tmux list-panes -s -t "=board-2" -F '#{pane_id} #{@shared}' | awk '$2==""{print $1}' | sort | tr '\n' ' ')
  assert_eq "$now" "$keep" 'tabs of the other board untouched' && assert_eq "$(tmux list-panes -a -F '#{@slot}' | grep -c .)" 0 no-stray-placeholder
}
test_close_asks_when_something_runs() {
  two; trap t_teardown EXIT
  export MT_ARM_SECS=1; W close board-2 ""; assert_has "$("$ROOT/sidebar.sh" frame 30 40)" "✕ Close?" red-label || return 1
  till 4 '[[ -z $(tmux show -v -t board-2 @ws_armed 2>/dev/null) ]]' || { print "the first click never expires"; return 1; }
  unset MT_ARM_SECS; busy $(pid_of T3 board-2)
  W close board-2 ""; tmux has-session -t "=board-2" || { print "an expired arm closed the board"; return 1; }
  local out=$(MT_DRYRUN=1 W close board-2 "")
  assert_has "$out" "confirm-before" asks && assert_has "$out" "1 tab(s) still run" count && assert_has "$out" "kill board-2" then-kills || return 1
  tmux has-session -t "=board-2" || { print "closed without asking"; return 1; }
  W close board-2 ""; W close board-2 ""    # no client to ask: the board stays
  tmux has-session -t "=board-2" || { print "closed with nobody to ask"; return 1; }
  W kill board-2 ""; ! tmux has-session -t "=board-2" 2>/dev/null
}

# ---- ⇱
test_detach_makes_a_board_without_a_window() {
  t_setup; trap t_teardown EXIT
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null
  local p=$(pid_of T5); busy $p; local pid=$(tmux display -p -t $p '#{pane_pid}')
  BOARD=board "$ROOT/tabs.sh" detach $p "" >/dev/null 2>&1; BOARD=board "$ROOT/tabs.sh" detach $p "" >/dev/null 2>&1
  assert_eq "$(tmux display -p -t $p '#{session_name} #{@label} #{pane_pid}')" "board-2 T1 $pid" 'the tab is T1 of the new board, same process' &&
  assert_has "$(W list)" "2|board-2|" in-the-list && assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board-2 'shown at once' &&
  assert_eq "$(tmux list-clients | wc -l | tr -d ' ')" 0 no-terminal-window && assert_eq "$(running dashboard.sh)" 1 one-dashboard
}

# ---- geometry with the bar
bar_ok() {  # bar_ok [board] : the bar is the full-height column on the left, at its width
  local b=${1:-board} W H l t w h; read W H <<< "$(win $b)"; read l t w h <<< "$(geo $(pid_of SIDEBAR $b))"
  assert_eq "$l $t $w $h" "0 1 30 $(( H - 1 ))" "bar geometry ($2)"
}
dash_ok() {  # grid: the dashboard is in the middle column
  local b=${1:-board} W H l t w h; read W H <<< "$(win $b)"; read l t w h <<< "$(geo $(pid_of DASHBOARD $b))"
  (( l > 31 && l + w < W )) || { print "    dashboard not in the middle column: $l $t $w $h ($2)"; return 1; }
}
test_add_close_move_drag_keep_the_bar() {
  t_setup; trap t_teardown EXIT
  local T="$ROOT/tabs.sh" i sb=$(pid_of SIDEBAR) g; g=$(geo $sb)
  bar_ok board start && dash_ok board start && assert_eq "$(tmux display -p -t $(pid_of T1) '#{pane_left}')" 31 'T1 starts at X0' || return 1
  BOARD=board "$ROOT/lock.sh" save; tmux resize-pane -t $sb -x 40; BOARD=board "$ROOT/lock.sh" check; assert_eq "$(geo $sb)" "$g" 'a dragged bar border goes back' || return 1
  for i in 1 2 3 4; do BOARD=board $T add $(pid_of T1) >/dev/null; done
  assert_eq "$(tmux list-panes -t board -F '#{@label}' | grep -c '^T')" 8 eight && bar_ok board add && dash_ok board add || return 1
  assert_eq "$(tmux display -p -t $(pid_of T5) '#{pane_left}') $(tmux display -p -t $(pid_of T6) '#{pane_left}')" "31 31" 'left column cells at X0' || return 1
  close2 $(pid_of T6) >/dev/null; bar_ok board close && dash_ok board close || return 1
  local a=$(pid_of T1) b=$(pid_of T5) ga; ga=$(geo $a)
  BOARD=board "$ROOT/move.sh" D $a >/dev/null 2>&1; assert_eq "$(geo $b)" "$ga" moved-down && bar_ok board move || return 1
  a=$(pid_of T1); b=$(pid_of T3); ga=$(geo $a); local gb=$(geo $b) x y; read l t w h <<< "$gb"
  BOARD=board $T drop $a $(( l + w / 2 )) $(( t + h / 2 )) >/dev/null 2>&1
  assert_eq "$(geo $a)" "$gb" dragged && assert_eq "$(tmux display -p -t $a '#{@label}')" T3 relabelled && bar_ok board drag && dash_ok board drag
}
test_bar_is_no_target_and_never_closes() {
  two; trap t_teardown EXIT
  local sb=$(pid_of SIDEBAR) a=$(pid_of T1) g ga; g=$(geo $sb); ga=$(geo $a)
  BOARD=board "$ROOT/tabs.sh" drop $a 5 20 >/dev/null 2>&1; BOARD=board "$ROOT/tabs.sh" drop $sb 60 20 >/dev/null 2>&1
  BOARD=board "$ROOT/move.sh" L $a >/dev/null 2>&1; BOARD=board "$ROOT/move.sh" R $sb >/dev/null 2>&1
  assert_eq "$(geo $sb)|$(geo $a)" "$g|$ga" 'drag and arrows leave the bar alone' || return 1
  BOARD=board "$ROOT/tabs.sh" close $sb >/dev/null 2>&1; BOARD=board "$ROOT/tabs.sh" close $sb >/dev/null 2>&1; BOARD=board "$ROOT/tabs.sh" kill $sb 2>/dev/null
  alive $sb || { print "the bar was closed"; return 1; }
  assert_eq "$(tmux show -p -v -t $sb @closable)" "" bar-not-closable || return 1
  # placeholders: no ✕, no kill, no drag, no pop-out, no ⇱
  local ph=$(slot_of board-2 CRM) t=$(pid_of T1 board-2); g=$(geo $ph)
  assert_eq "$(tmux show -p -v -t $ph @closable)" 0 placeholder-not-closable || return 1
  BOARD=board-2 "$ROOT/tabs.sh" kill $ph 2>/dev/null; read l tt w h <<< "$g"
  BOARD=board-2 "$ROOT/tabs.sh" drop $t $(( l + 3 )) $(( tt + 3 )) >/dev/null 2>&1; BOARD=board-2 "$ROOT/tabs.sh" drop $ph 30 20 >/dev/null 2>&1
  BOARD=board-2 "$ROOT/tabs.sh" view $ph >/dev/null 2>&1; BOARD=board-2 "$ROOT/tabs.sh" detach $ph "" >/dev/null 2>&1; BOARD=board-2 "$ROOT/tabs.sh" detach $ph "" >/dev/null 2>&1
  BOARD=board-2 "$ROOT/move.sh" D $ph >/dev/null 2>&1
  alive $ph && assert_eq "$(geo $ph) $(tmux display -p -t $ph '#{session_name} #{pane_floating_flag}')" "$g board-2 0" placeholder-stays
}
test_alerts_never_style_the_bar_or_placeholders() {
  two; trap t_teardown EXIT
  S preset all >/dev/null
  local x; for x in $(pid_of SIDEBAR) $(pid_of DASHBOARD) $(live CRM | awk '{print $2}') $(slot_of board-2 DASHBOARD) $(slot_of board-2 SIDEBAR) $(slot_of board-2 CRM); do
    tmux set -p -t $x @llm claude; "$ROOT/alerts.sh" apply      # nor does the look of a model
    assert_eq "$(tmux show -p -v -t $x window-style)" "" "no colours on $x" && assert_not_has "$(tmux display -p -t $x '#{E:pane-border-format}')" "$CM" "no mark on $x" || return 1
  done
  local sb=$(pid_of SIDEBAR) ph=$(slot_of board-2 CRM)
  tmux set -p -t $sb @state input; tmux set -p -t $ph @state input; "$ROOT/alerts.sh" apply
  assert_eq "$(tmux show -p -v -t $sb window-style)$(tmux show -p -v -t $ph window-style)" "" no-style &&
  assert_eq "$(tmux show -p -v -t $sb pane-border-style)$(tmux show -p -v -t $ph pane-border-style)" "" no-outline || return 1
  local p=$(pid_of T1); busy $p; tmux set -p -t $p @state input; "$ROOT/alerts.sh" apply
  assert_eq "$(tmux show -p -v -t $p pane-border-style)|$(tmux show -p -v -t $p pane-scrollbars)" "fg=colour160|" 'the tab next to the bar: outlined, no window-edge strip'
}
test_sidebar_width_setting() {
  two; trap t_teardown EXIT
  assert_eq "$(S get sidebar.width)" 30 default || return 1
  S sidebar 26 || return 1
  assert_eq "$(tmux display -p -t $(pid_of SIDEBAR) '#{pane_width}') $(tmux display -p -t $(pid_of SIDEBAR board-2) '#{pane_width}')" "26 26" every-board &&
  assert_eq "$(tmux display -p -t $(pid_of T1) '#{pane_left}')" 27 content-follows || return 1
  BOARD=board "$ROOT/lock.sh" check; assert_eq "$(tmux display -p -t $(pid_of SIDEBAR) '#{pane_width}')" 26 lock-accepts || return 1
  S sidebar 99 2>/dev/null; assert_eq "$(S get sidebar.width)" 26 out-of-range-refused &&
  assert_has "$(MT_DRYRUN=1 S menu layout)" "Boards bar 30 columns" menu
}

# ---- CRM box
test_crm_quit_makes_a_plain_tab_everywhere() {
  two; trap t_teardown EXIT
  local c=$(pid_of T2) ph=$(slot_of board-2 CRM)
  tmux send-keys -t $c q; local i; for i in {1..150}; do [[ "$(ps -o command= -p $(tmux display -p -t $c '#{pane_pid}'))" != *crmdash.sh* ]] && break; sleep 0.2; done
  W switch board-2 ""
  assert_eq "$(live CRM)" "" 'no live CRM box any more' && assert_eq "$(tmux display -p -t $c '#{session_name}')" board 'the old box stays a tab of its board' &&
  assert_eq "$(tmux show -p -v -t $ph @slot)" "" 'the slot is a plain tab too' && assert_eq "$(running crmdash.sh)" 0 'never respawned' || return 1
  local i; for i in {1..20}; do [[ $(tmux display -p -t $ph '#{pane_current_command}') == zsh ]] && break; sleep 0.2; done
  assert_eq "$(tmux display -p -t $ph '#{pane_current_command}')" zsh shell-in-the-slot || return 1
  BOARD=board-2 "$ROOT/relabel.sh"; assert_eq "$(tmux show -p -v -t $ph @closable)" 1 closable-again || return 1
  t_board board-3 4; assert_eq "$(slot_of board-3 CRM)$(live CRM)" "" 'a later board gets no CRM box either'
}
test_banner_has_no_crm_cell_and_grid_gets_it_back() {
  two; trap t_teardown EXIT
  local c=$(pid_of T2) pid; pid=$(tmux display -p -t $c '#{pane_pid}')
  local terms=$(tmux list-panes -t board -F '#{@label} #{pane_id}' | sort -V | awk '$1 ~ /^T/ && $1 != "T2" {print $2}' | tr '\n' ' ')
  "$ROOT/layout.sh" to banner || return 1
  assert_eq "$(tmux list-panes -t board -F '#{@label}' | grep -c '^T')" 3 'banner shows the three terminals only' &&
  assert_eq "$(slot_of board-2 CRM)" "" 'no CRM slot on a banner board' && assert_eq "$(live CRM | cut -d' ' -f2)" "$c" 'the box lives on' &&
  assert_eq "$(tmux display -p -t $c '#{pane_pid}')" "$pid" not-restarted && assert_eq "$(live CRM | cut -d' ' -f1)" mt-park 'out of sight' && bar_ok board banner || return 1
  assert_eq "$(tmux list-panes -t board -F '#{@label} #{pane_id}' | sort -V | awk '$1 ~ /^T/ {print $2}' | tr '\n' ' ')" "$terms" same-terminals-same-order || return 1
  "$ROOT/layout.sh" to grid || return 1
  assert_eq "$(live CRM)" "board $c" 'back in T2 of the board on screen' && assert_eq "$(tmux display -p -t $c '#{@label}')" T2 label &&
  [[ -n $(slot_of board-2 CRM) ]] && assert_eq "$(tmux has-session -t '=mt-park' 2>/dev/null; print $?)" 1 'hidden session gone' &&
  assert_eq "$(running crmdash.sh)" 1 one-crm
}

# ---- idle time
test_idle_text_thresholds() {
  source "$ROOT/mt.zsh"
  assert_eq "$(mt_idle_text 0)" "" zero && assert_eq "$(mt_idle_text 86400)" "" 'exactly 24 h is not idle yet' &&
  assert_eq "$(mt_idle_text 86401)" "idle 1d 0h" just-over && assert_eq "$(mt_idle_text $(( 27 * 3600 + 3599 )))" "idle 1d 3h" 'whole hours, rounded down' &&
  assert_eq "$(mt_idle_text $(( 27 * 3600 + 3600 )))" "idle 1d 4h" next-hour && assert_eq "$(mt_idle_text $(( 51 * 3600 )))" "idle 2d 3h" days
}
test_dashboard_rows_show_idle_time() {
  t_setup; trap t_teardown EXIT
  local now=$(date +%s) a=$(pid_of T1) b=$(pid_of T3) c=$(pid_of T4) p
  ( source "$ROOT/mt.zsh"; mt_tty_time "$(tmux display -p -t $a '#{pane_tty}')"; (( REPLY > now - 120 && REPLY <= now + 5 )) ) || { print "a shell's last activity is not read from its terminal"; return 1; }
  for p in $a $b $c; do busy $p; tmux set -p -t $p @llm claude; done
  print "review|$(( now - 27 * 3600 - 60 ))|deliverable" > $MT_STATE/${a#%}; tmux set -p -t $a @state review; tmux set -p -t $a @ack 1
  print "ready|$(( now - 51 * 3600 ))|" > $MT_STATE/${b#%}
  print "review|$(( now - 23 * 3600 ))|plan" > $MT_STATE/${c#%}; tmux set -p -t $c @state review; tmux set -p -t $c @ack 1
  local out=$(dash 'idle 2d 3h')
  assert_has "$(print -r -- "$out" | grep ' T1 ')" "idle 1d 3h" 'seen review, 27 h' && assert_not_has "$(print -r -- "$out" | grep ' T1 ')" "seen" replaces-seen &&
  assert_has "$(print -r -- "$out" | grep ' T3 ')" "idle 2d 3h" 'ready, 51 h' && assert_has "$(print -r -- "$out" | grep ' T4 ')" "✔ seen 23h" 'under 24 h: as before'
}
test_sidebar_board_idle_time() {
  two; trap t_teardown EXIT
  local now=$(date +%s) p i=0
  for p in $(tmux list-panes -t board-2 -F '#{@label} #{pane_id} #{@slot}' | awk '$1 ~ /^T/ && $3=="" {print $2}'); do
    busy $p; tmux set -p -t $p @llm claude; print "ready|$(( now - (50 + 10 * i) * 3600 ))|" > $MT_STATE/${p#%}; ((i++))
  done
  local f=$("$ROOT/sidebar.sh" frame 30 40 | sed $'s/\e\\[[0-9;?]*[A-Za-z]//g')
  assert_has "$f" "○ idle 2d 2h" 'each tab its own time' && assert_eq "$(print -r -- "$f" | grep -c idle)" 3 'all three' || return 1
  assert_eq "$(W list | awk -F'|' '$2=="board-2"{print ($9 >= 50*3600 && $9 < 50*3600+60)}')" 1 list-idle-seconds || return 1
  p=$(pid_of T1 board-2); tmux set -p -t $p @state working
  f=$("$ROOT/sidebar.sh" frame 30 40 | sed $'s/\e\\[[0-9;?]*[A-Za-z]//g')
  assert_not_has "$(print -r -- "$f" | grep ' T1 ')" "idle" 'a working tab is not idle' && assert_has "$f" "○ working" working
}

# ---- performance
test_dashboard_skips_lock_and_relabel_when_nothing_changed() {
  t_env; trap t_teardown EXIT
  export MT_TICK_LOG=$TMUX_TMPDIR/ticks; t_board board 4
  local d=$(pid_of DASHBOARD) i n; count() { grep -c "^$1" $MT_TICK_LOG; }
  till 4 '(( $(count wait) ))'; sleep 0.5; tmux send-keys -t $d r; till 4 '(( $(count wait) >= 2 ))'; n=$(count relabel)
  for i in 1 2; do local w=$(count wait); tmux send-keys -t $d r; till 3 '(( $(count wait) > w ))'; done
  (( n >= 1 && n <= 2 )) && assert_eq "$(count relabel)" $n 'two more ticks, no change: not looked at again' || return 1
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null; tmux send-keys -t $d r
  till 5 '(( $(count relabel) > n ))' || { print "    no re-check after the layout changed"; return 1; }
}
test_dashboard_reads_colours_once() {
  assert_eq "$(grep -c 'settings.sh" get ' "$ROOT/dashboard.sh") $(grep -c 'get-many' "$ROOT/dashboard.sh")" "0 1" 'one settings read for every colour'
}
test_agent_rows_only_when_recent() {
  t_env; trap t_teardown EXIT
  export MT_TICK_LOG=$TMUX_TMPDIR/ticks; mkdir -p $MT_STATE/agents/old; touch -t 202601010000 $MT_STATE/agents/old $MT_STATE/agents
  t_board board 4; tmux send-keys -t $(pid_of DASHBOARD) r; till 4 '(( $(grep -c "^wait" $MT_TICK_LOG) >= 2 ))'
  assert_eq "$(grep -c agents $MT_TICK_LOG)" 0 'old entries: python not started' || return 1
  mkdir -p $MT_STATE/agents/new; tmux send-keys -t $(pid_of DASHBOARD) r
  till 4 '(( $(grep -c agents $MT_TICK_LOG) ))' || { print "    a fresh entry did not start agent.py rows"; return 1; }
}
test_tick_slows_down_when_nothing_happens() {
  t_env; trap t_teardown EXIT
  export MT_TICK_LOG=$TMUX_TMPDIR/ticks MT_ACTIVE_WINDOW=1; t_board board 4
  next() { tail -1 <(grep '^wait' $MT_TICK_LOG); }
  till 8 '[[ $(next) == "wait 5" ]]' || { print "    idle: $(next), want 5 s between ticks"; return 1; }
  local p=$(pid_of T1); busy $p; tmux set -p -t $p @state working; tmux send-keys -t $(pid_of DASHBOARD) r
  till 4 '[[ $(next) == "wait 2" ]]' || { print "    a tab works: $(next), want 2 s"; return 1; }
}
# ---- migration
old_two() { t_env; t_old_board board; t_old_board board-2; }
test_adopt_keeps_every_terminal_and_one_dashboard() {
  old_two; trap t_teardown EXIT
  assert_eq "$(running dashboard.sh) $(running crmdash.sh)" "2 2" 'before: one of each per board' || return 1
  local p; for p in $(pid_of T1) $(pid_of T3 board-2); do busy $p; done
  local before=$(tmux list-panes -a -F '#{pane_id} #{pane_pid} #{@label} #{session_name}' | awk '$3 ~ /^T[134]$/' | sort | tr '\n' ';')
  local all=$(tmux list-panes -a -F '#{pane_id}' | sort | tr '\n' ' ')
  local procs=$(tmux list-panes -a -F '#{@label}#{@name} #{pane_id} #{pane_pid}' | awk '$1=="DASHBOARD" || $1=="T2CRM" {print $2, $3}' | sort)
  W adopt || return 1
  assert_eq "$(tmux list-panes -a -F '#{pane_id} #{pane_pid} #{@label} #{session_name}' | awk '$3 ~ /^T[134]$/' | sort | tr '\n' ';')" "$before" 'every terminal: same pane, same process, same place' || return 1
  assert_eq "$(running dashboard.sh) $(running crmdash.sh) $(running sidebar.sh)" "1 1 1" 'after: one of each' || return 1
  # one board (the most recently used) keeps its own dashboard and CRM box, not restarted; on the other they are placeholders in the same panes
  local keep=$(live DASHBOARD | cut -d' ' -f1) other=board; [[ $keep == board ]] && other=board-2
  local d=$(live DASHBOARD | cut -d' ' -f2) c=$(live CRM | cut -d' ' -f2)
  assert_eq "$(live CRM | cut -d' ' -f1) $(live SIDEBAR | cut -d' ' -f1)" "$keep $keep" 'the three live panes are on one board' &&
  assert_has "$procs" "$d $(tmux display -p -t $d '#{pane_pid}')" 'kept dashboard: same pane, same process' &&
  assert_has "$procs" "$c $(tmux display -p -t $c '#{pane_pid}')" 'kept CRM box: same pane, same process' || return 1
  assert_has "$procs" "$(slot_of $other DASHBOARD) " 'the duplicate dashboard became a placeholder in its own pane' &&
  assert_has "$procs" "$(slot_of $other CRM) " 'the duplicate CRM box became a placeholder in its own pane' || return 1
  local now=$(tmux list-panes -a -F '#{pane_id} #{@label}' | awk '$2 != "SIDEBAR" {print $1}' | sort | tr '\n' ' ')
  assert_eq "$now" "$all" 'no pane was removed; only the two bars were added' || return 1
  local b; for b in board board-2; do
    assert_eq "$(tmux list-panes -t $b -F '#{@label}' | sort | tr '\n' ' ')" "DASHBOARD SIDEBAR T1 T2 T3 T4 " "labels $b" && bar_ok $b adopt && dash_ok $b adopt || return 1
    assert_eq "$(tmux display -p -t $(pid_of T1 $b) '#{pane_left}')" 31 "T1 of $b after the bar" || return 1
  done
  W switch $other ""; assert_eq "$(live DASHBOARD)|$(live CRM)|$(live SIDEBAR | cut -d' ' -f1)" "$other $d|$other $c|$other" 'switching works after the migration'
}
test_board_command_adopts_and_reuses_the_live_board() {
  old_two; trap t_teardown EXIT
  BOARD=board-3 BOARD_BG=1 BOARD_W=202 BOARD_H=61 BOARD_DIR=/tmp "$ROOT/board.sh" >/dev/null 2>&1
  assert_eq "$(running dashboard.sh) $(running sidebar.sh)" "1 1" 'board adopted the old boards and made no second set' && [[ -n $(slot_of board-3 DASHBOARD) ]] || return 1
  W switch board-2 ""
  local n=$(tmux ls | grep -c '^board')
  ( unset BOARD; BOARD_BG=1 BOARD_W=202 BOARD_H=61 BOARD_DIR=/tmp "$ROOT/board.sh" >/dev/null 2>&1 )
  assert_eq "$(tmux ls | grep -c '^board')" "$n" 'plain `board` goes to the board on screen, creates nothing' &&
  assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board-2 still-there
}

# ---- a real mouse click, through a real client on a pseudo-terminal
test_real_click_in_the_bar_switches_and_other_clicks_stay_default() {
  two; trap t_teardown EXIT
  /usr/bin/python3 -I - <<'PYTHON' || return 1
import fcntl, os, pty, select, struct, subprocess, sys, termios, time

pid, terminal = pty.fork()
if pid == 0:
    fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", 63, 202, 0, 0))
    os.environ["TERM"] = "xterm-256color"
    os.execvp("tmux", ["tmux", "attach", "-t", "=board"])

def tmux(*args):
    return subprocess.run(["tmux", *args], capture_output=True, text=True).stdout.strip()

def drain(seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if select.select([terminal], [], [], 0.1)[0]:
            try: os.read(terminal, 65536)
            except OSError: return

def wait_for(check, what, seconds=12):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        drain(0.2)
        if check(): return
    raise SystemExit("    " + what)

def click(x, y):   # 0-based window cell
    os.write(terminal, f"\033[<0;{x + 1};{y + 1}M".encode()); drain(0.1)
    os.write(terminal, f"\033[<0;{x + 1};{y + 1}m".encode())

def where(kind):
    return tmux("list-panes", "-a", "-f", "#{==:#{@shared},%s}" % kind, "-F", "#{session_name}")

try:
    wait_for(lambda: tmux("list-clients", "-F", "#{session_name}") == "board", "no client attached")
    drain(1.5)
    top = int(tmux("display", "-p", "-t", tmux("list-panes", "-a", "-f", "#{==:#{@shared},SIDEBAR}", "-F", "#{pane_id}"), "#{pane_top}"))
    screen = tmux("capture-pane", "-p", "-t", tmux("list-panes", "-a", "-f", "#{==:#{@shared},SIDEBAR}", "-F", "#{pane_id}")).split("\n")
    click(4, top + next(i for i, l in enumerate(screen) if l.startswith("⌵ 2 board-2")))      # the name of the second board
    wait_for(lambda: where("SIDEBAR") == "board-2" and where("DASHBOARD") == "board-2", "click on board 2: the live panes did not move")
    wait_for(lambda: tmux("list-clients", "-F", "#{session_name}") == "board-2", "click on board 2: the window did not switch")
    if len(tmux("list-clients").splitlines()) != 1: raise SystemExit("    a second window appeared")
    # a click in a normal tab still selects it (tmux default), and the bar never takes the focus
    panes = dict(l.split() for l in tmux("list-panes", "-t", "=board-2:", "-F", "#{@label} #{pane_id}").splitlines())
    left, ptop = tmux("display", "-p", "-t", panes["T3"], "#{pane_left} #{pane_top}").split()
    click(int(left) + 5, int(ptop) + 5)
    wait_for(lambda: tmux("display", "-p", "-t", panes["T3"], "#{pane_active}") == "1", "a click in a tab no longer selects it")
    click(4, top)                      # back to the first board
    wait_for(lambda: where("SIDEBAR") == "board", "click on board 1: the live panes did not come back")
    bar = tmux("list-panes", "-a", "-f", "#{==:#{@shared},SIDEBAR}", "-F", "#{pane_active}")
    if bar != "0": raise SystemExit("    the bar took the focus")
finally:
    os.kill(pid, 9)
PYTHON
}

# ---- the lock never puts panes in each other's cells
test_lock_does_not_restore_a_layout_of_other_panes() {
  t_env; t_old_board board; trap t_teardown EXIT
  "$ROOT/layout.sh" to banner board || return 1
  # what a dashboard tick could see in the middle of the migration: the bar is in, the CRM column is gone
  # (same pane count as before), and the saved layout is still the old one
  local d=$(pid_of DASHBOARD) c=$(pid_of T2) sb
  sb=$(tmux split-window -h -b -f -d -l 30 -t $d -P -F '#{pane_id}' 'sleep 600'); tmux set -p -t $sb @label SIDEBAR
  tmux kill-pane -t $c
  local before=$(tmux list-panes -t board -F '#{pane_id} #{pane_left} #{pane_top} #{pane_width} #{pane_height}')
  BOARD=board "$ROOT/lock.sh" check
  assert_eq "$(tmux list-panes -t board -F '#{pane_id} #{pane_left} #{pane_top} #{pane_width} #{pane_height}')" "$before" 'nothing was shuffled' &&
  assert_eq "$(tmux display -p -t $sb '#{pane_left} #{pane_width}')" "0 30" bar-in-place
}
test_layout_change_saves_before_the_lock_looks() {
  t_env; trap t_teardown EXIT
  local f; for f in "$(sed -n '/^finish() {/p' "$ROOT/layout.sh")" "$(sed -n '/^  resize) /,/;;/p' "$ROOT/layout.sh")"; do
    [[ ${f%%lock.sh\" save*} != *"@lock_busy 0"* ]] || { print "lock released before the save: $f"; return 1; }
  done
}

# ---- the wheel over the boards bar or a placeholder does nothing (copy-mode would freeze them); tabs keep the tmux default
test_wheel_over_the_bar_does_not_enter_copy_mode() {
  two; trap t_teardown EXIT
  local k=$(tmux list-keys -T root WheelUpPane)
  assert_has "$k" '#{==:#{@label},SIDEBAR}' bar && assert_has "$k" '#{@slot}' placeholders || return 1
  # everywhere else: exactly what tmux binds by default (checked on a bare server)
  local bare=$(mktemp -d $TMUX_TMPDIR/bare.XXXX)/s   # its own socket, by name
  local def=$(tmux -S $bare new-session -d -s x; tmux -S $bare list-keys -T root WheelUpPane; tmux -S $bare kill-server)
  local part; for part in alternate_on pane_in_mode mouse_any_flag 'send-keys -M' 'copy-mode -e'; do
    assert_has "$def" "$part" "tmux default has $part" && assert_has "$k" "$part" "default kept: $part" || return 1
  done
  WS="$ROOT/ws.sh" /usr/bin/python3 -I - <<'PYTHON' || return 1
import fcntl, os, pty, select, struct, subprocess, termios, time
pid, terminal = pty.fork()
if pid == 0:
    fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", 63, 202, 0, 0))
    os.environ["TERM"] = "xterm-256color"
    os.execvp("tmux", ["tmux", "attach", "-t", "=board-2"])
def tmux(*args):
    return subprocess.run(["tmux", *args], capture_output=True, text=True).stdout.strip()
def drain(seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if select.select([terminal], [], [], 0.1)[0]:
            try: os.read(terminal, 65536)
            except OSError: return
def wheel(pane):
    left, top = map(int, tmux("display", "-p", "-t", pane, "#{pane_left} #{pane_top}").split())
    for _ in range(3):
        os.write(terminal, f"\033[<64;{left + 4};{top + 4}M".encode()); drain(0.15)
    drain(0.6)
def mode(pane):
    return tmux("display", "-p", "-t", pane, "#{pane_in_mode}")
def pane(session, what):
    return tmux("list-panes", "-t", f"={session}:", "-f", what, "-F", "#{pane_id}").splitlines()[0]
try:
    end = time.monotonic() + 12
    while time.monotonic() < end and tmux("list-clients", "-F", "#{session_name}") != "board-2": drain(0.2)
    end = time.monotonic() + 12   # the attach hook brings the live panes to board-2
    while time.monotonic() < end and tmux("list-panes", "-a", "-f", "#{==:#{@shared},SIDEBAR}", "-F", "#{session_name}") != "board-2": drain(0.2)
    drain(1.0)
    bar = pane("board-2", "#{==:#{@shared},SIDEBAR}")
    wheel(bar)
    if mode(bar) != "0": raise SystemExit("    the wheel put the boards bar in copy-mode")
    tab = pane("board-2", "#{==:#{@label},T3}")
    wheel(tab)
    if mode(tab) != "1": raise SystemExit("    the wheel no longer scrolls a tab (tmux default lost)")
    # a placeholder: board-2's dashboard slot once the live panes are back on board
    subprocess.run([os.environ["WS"], "place", "board"]); drain(0.5)
    ph = pane("board-2", "#{==:#{@slot},DASHBOARD}")
    wheel(ph)
    if mode(ph) != "0": raise SystemExit("    the wheel put a placeholder in copy-mode")
finally:
    os.kill(pid, 9)
PYTHON
}

# ---- update on disk: a dashboard / bar that restarts while the checkout is half written (mt.zsh not there yet) tries again
test_half_updated_checkout_does_not_leave_a_broken_dashboard() {
  t_setup; trap t_teardown EXIT
  local d=$TMUX_TMPDIR/half log=$TMUX_TMPDIR/half.log p q i
  mkdir -p $d; cp "$ROOT"/*.sh "$ROOT"/*.py "$ROOT"/*.json $d/     # everything but mt.zsh
  p=$(tmux new-window -d -t "=board:" -P -F '#{pane_id}' "MT_TICK_LOG=$log $d/dashboard.sh")
  q=$(tmux new-window -d -t "=board:" -P -F '#{pane_id}' "$d/sidebar.sh")
  sleep 2.5
  alive $p && alive $q || { print "it died instead of waiting for the rest of the update"; return 1; }
  [[ ! -s $log ]] || { print "the dashboard ran without its helpers"; return 1; }
  cp "$ROOT/mt.zsh" $d/
  for i in {1..80}; do [[ -s $log ]] && break; sleep 0.1; done
  [[ -s $log ]] || { print "the dashboard never came back"; return 1; }
  for i in {1..80}; do [[ "$(tmux capture-pane -p -t $q)" == *"New board"* ]] && break; sleep 0.1; done
  assert_has "$(tmux capture-pane -p -t $q)" "New board" 'the bar came back'
}

# ---- `board add` / `board rm` typed in a tab act on that tab's board; without a tab, on the board on screen (never a prefix guess)
test_board_add_rm_target_the_board_you_are_on() {
  two; trap t_teardown EXIT
  tabs() { tmux list-panes -t "=$1:" -F '#{@label}' | grep -c '^T'; }
  local a=$(tabs board) b=$(tabs board-2)
  ( unset BOARD; TMUX_PANE=$(pid_of T1 board-2) "$ROOT/board.sh" add ) >/dev/null 2>&1
  assert_eq "$(tabs board) $(tabs board-2)" "$a $((b + 1))" 'add from a tab of board-2' || return 1
  ( unset BOARD; export TMUX_PANE=$(pid_of T1 board-2); "$ROOT/board.sh" rm; "$ROOT/board.sh" rm ) >/dev/null 2>&1   # like ✕: the first call arms
  assert_eq "$(tabs board) $(tabs board-2)" "$a $b" 'rm from a tab of board-2' || return 1
  t_board board-3 4; W close board ""; W close board ""      # the session called "board" is gone, two others remain
  ! tmux has-session -t "=board" 2>/dev/null || { print "board not closed"; return 1; }
  local on=$(live SIDEBAR | cut -d' ' -f1) n
  n=$(tabs $on)
  ( unset BOARD TMUX_PANE; "$ROOT/board.sh" add ) >/dev/null 2>&1
  assert_eq "$(tabs $on)" "$((n + 1))" 'add without a tab: the board on screen'
}

# ---- window resize: the bar goes back to its width and the three grid columns share the correction (not T1 alone)
test_grid_columns_keep_their_share_on_window_resize() {
  t_setup; trap t_teardown EXIT
  cols() { print -r -- "$(tmux display -p -t $(pid_of T1) '#{pane_width}') $(tmux display -p -t $(pid_of DASHBOARD) '#{pane_width}') $(tmux display -p -t $(pid_of T3) '#{pane_width}')"; }
  local a b c
  tmux resize-window -t board -x 150 -y 45; settle
  read a b c <<< "$(cols)"
  assert_eq "$(tmux display -p -t $(pid_of SIDEBAR) '#{pane_width}')" 30 bar || return 1
  (( a - b <= 2 && b - a <= 2 && c - a <= 2 && a - c <= 2 )) || { print "equal columns became $a $b $c at 150 columns"; return 1; }
  assert_eq "$(( 30 + 1 + a + 1 + b + 1 + c ))" 150 'columns fill the window' || return 1
  # columns set by hand keep their proportions (wide T1, narrow middle)
  tmux resize-window -t board -x 202 -y 61; settle
  tmux set -t board @lock_busy 1; tmux resize-pane -t $(pid_of T1) -x 80; tmux resize-pane -t $(pid_of DASHBOARD) -x 40
  BOARD=board "$ROOT/lock.sh" save; tmux set -t board @lock_busy 0
  tmux resize-window -t board -x 160 -y 50; settle
  read a b c <<< "$(cols)"
  (( a > c && c > b )) || { print "hand-set proportions lost: $a $b $c"; return 1; }
  dash_ok board resized || return 1
  "$ROOT/layout.sh" to banner board; tmux resize-window -t board -x 190 -y 50; till 4 '[[ $(geo $(pid_of SIDEBAR)) == "0 1 30 49" ]]'; settle
  assert_eq "$(geo $(pid_of SIDEBAR))" "0 1 30 49" 'banner: the bar' && assert_eq "$(geo $(pid_of DASHBOARD))" "31 39 159 11" 'banner: the dashboard keeps its height, at the bottom'
}

# ---- migration, the shape of the real boards on 2026-12-01: a board with no T2 / T4 (dashboard = whole middle column),
# a plain tab where `crmdash -w` was typed by hand, an original CRM box, sessions that are not boards, two windows attached
test_adopt_real_shape_two_windows_and_other_sessions() {
  t_env; t_old_board board; t_old_board board-2; t_old_board board-3; trap t_teardown EXIT
  tmux new-session -d -s 10 -x 202 -y 59 -c /tmp 'sleep 600'; tmux set -p -t "=10:" @state review
  tmux kill-pane -t $(pid_of T2); tmux kill-pane -t $(pid_of T4); BOARD=board "$ROOT/relabel.sh"; BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null
  BOARD=board "$ROOT/relabel.sh"; BOARD=board "$ROOT/lock.sh" save
  local hand=$(pid_of T2 board-2) i
  tmux respawn-pane -k -t $hand 'exec /bin/zsh -f'; tmux set -p -u -t $hand @name; sleep 0.5
  tmux send-keys -t $hand "'$ROOT/crmdash.sh' -w" Enter
  for i in {1..50}; do [[ -n $(pgrep -P $(tmux display -p -t $hand '#{pane_pid}')) ]] && break; sleep 0.1; done
  busy $(pid_of T1); busy $(pid_of T3 board-3)
  attach board-3 25; attach board 25
  for i in {1..40}; do [[ $(tmux list-clients -F x | wc -l) -eq 2 ]] && break; sleep 0.1; done
  local c1=$(tmux list-clients -F '#{client_name} #{session_name}' | sort)
  local tabs=$(tmux list-panes -a -F '#{session_name} #{pane_id} #{pane_pid} #{@label}' | awk '$4 != "DASHBOARD" && !($1=="board-3" && $4=="T2")' | sort)
  local other=$(tmux list-panes -t "=10:" -F '#{pane_id} #{pane_pid} #{pane_width} #{pane_height} #{@label}#{@slot}#{@shared}')
  W adopt || return 1
  assert_eq "$(tmux list-panes -a -F '#{session_name} #{pane_id} #{pane_pid} #{@label}' | awk '$4 != "DASHBOARD" && $4 != "SIDEBAR" && !($1=="board-3" && $4=="T2")' | sort)" "$tabs" 'every tab: same pane, same process, same label' || return 1
  assert_eq "$(tmux list-panes -t "=10:" -F '#{pane_id} #{pane_pid} #{pane_width} #{pane_height} #{@label}#{@slot}#{@shared}')" "$other" 'a session that is no board is untouched' || return 1
  assert_not_has "$(W list)" "|10|" 'and it is not in the bar' || return 1
  assert_eq "$(running dashboard.sh) $(running sidebar.sh)" "1 1" one-dashboard-one-bar || return 1
  # the tab where crmdash was typed by hand is a tab like any other; the original CRM box is the one live box
  assert_eq "$(tmux show -p -v -t $hand @slot)$(tmux show -p -v -t $hand @shared)" "" 'hand-typed crmdash: no slot' &&
  [[ -n $(pgrep -P $(tmux display -p -t $hand '#{pane_pid}')) ]] || { print "the hand-typed crmdash was stopped"; return 1; }
  assert_eq "$(live CRM | cut -d' ' -f1)" board-3 'the CRM box that board.sh made is the live one' || return 1
  # the board without T2 / T4: bar added, dashboard still the whole middle column
  assert_eq "$(tmux list-panes -t "=board:" -F '#{@label}' | sort | tr '\n' ' ')" "DASHBOARD SIDEBAR T1 T3 T5 " labels && bar_ok board real && dash_ok board real || return 1
  local W H l t w h; read W H <<< "$(win board)"; read l t w h <<< "$(geo $(pid_of DASHBOARD))"
  assert_eq "$t $((t + h))" "1 $H" 'dashboard keeps the whole middle column' || return 1
  local b; for b in board board-2 board-3; do [[ $(tmux list-panes -s -t "=$b" -F '#{@label}' | grep -c SIDEBAR) == 1 ]] || { print "$b: not exactly one bar"; return 1; }; done
  # both windows stay where they were, the live panes are with the one used last, and nothing moves afterwards
  assert_eq "$(tmux list-clients -F '#{client_name} #{session_name}' | sort)" "$c1" 'both windows stay on their board' || return 1
  local pos=$(tmux list-panes -a -f '#{!=:#{@shared},}' -F '#{@shared} #{session_name} #{pane_id}' | sort)
  assert_eq "$(live SIDEBAR | cut -d' ' -f1) $(live DASHBOARD | cut -d' ' -f1)" "board board" 'live panes on the most recently used window' || return 1
  local snap=$(tmux list-panes -a -F '#{session_name} #{pane_id} #{pane_pid} #{@label} #{@shared} #{@slot} #{pane_left} #{pane_top} #{pane_width} #{pane_height}')
  sleep 3
  assert_eq "$(tmux list-panes -a -f '#{!=:#{@shared},}' -F '#{@shared} #{session_name} #{pane_id}' | sort)" "$pos" 'no ping-pong between the two windows' || return 1
  W adopt || return 1
  assert_eq "$(tmux list-panes -a -F '#{session_name} #{pane_id} #{pane_pid} #{@label} #{@shared} #{@slot} #{pane_left} #{pane_top} #{pane_width} #{pane_height}')" "$snap" 'second adopt changes nothing'
}

# ---- the second click may land anywhere on the red "✕ Close?" (10 columns), not only on its last 3

# ---- a click on a board that is still being laid out waits for the layout (2026-12-23: the bar and the dashboard ended in hidden windows)
test_switch_during_a_layout_change_waits() {
  two; trap t_teardown EXIT
  local mode i b k
  for mode in banner grid; do
    "$ROOT/layout.sh" to $mode board-2 &
    for i in {1..400}; do (( $(tmux list-windows -t "=board-2" -F x | wc -l) > 1 )) && break; sleep 0.01; done
    (( i < 400 )) || { print "$mode: never caught the layout half-way"; return 1; }
    W switch board-2 "" || return 1
    wait
    for b in board board-2; do for k in SIDEBAR DASHBOARD; do
      assert_eq "$(tmux list-panes -s -t "=$b" -F '#{@label}' | grep -c $k)" 1 "$mode: $b has one $k" || return 1
    done; done
    assert_eq "$(tmux list-windows -t "=board-2" -F x | wc -l | tr -d ' ')" 1 "$mode: nothing left in a hidden window" || return 1
    assert_eq "$(live SIDEBAR | cut -d' ' -f1) $(live DASHBOARD | cut -d' ' -f1)" "board-2 board-2" "$mode: live panes on the board shown" || return 1
    assert_eq "$([[ -e $MT_STATE/ws.lock ]] && print left)" "" "$mode: lock released" || return 1
    W switch board "" || return 1
  done
}

# ⌵ folds a board to its name, > opens it; the click on the name still switches; a dot tells what waits inside
test_fold_board() {
  two; trap t_teardown EXIT; local f y t=$(tmux list-panes -s -t '=board-2' -F '#{@label} #{pane_id}' | awk '$1=="T1"{print $2}')
  y=$(rowof 'name|board-2'); W click $y 0 ""
  f=$("$ROOT/sidebar.sh" frame 30 40 | sed $'s/\e\\[[0-9;]*[A-Za-z]//g'); assert_eq "$(live SIDEBAR | cut -d' ' -f1)|$(tmux show -v -t '=board-2:' @folded)" 'board|1' 'folded, no switch' || return 1
  assert_has "$f" '> 2 ' 'the > of a folded board, and its number' && assert_has "$f" '⌵ 1 board-1' 'the other stays open' || return 1
  source "$ROOT/mt.zsh"; mt_model; mt_rows 40; assert_eq "$(print -rl -- $ROWS | grep 'board-2')" 'name|board-2' 'its name alone' || return 1
  tmux respawn-pane -k -t $t 'sleep 60'; tmux set -p -t $t @state input
  f=$("$ROOT/sidebar.sh" frame 30 40); assert_has "$(print -r -- "$f" | grep -a '> ')" '○' 'a dot: something waits inside' || return 1
  W click $(rowof 'name|board-2') 5 ""; assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board-2 'its name switches' || return 1
  W click $(rowof 'name|board-2') 0 ""; assert_eq "$(tmux show -v -t '=board-2:' @folded)" '' 'open again'
}
