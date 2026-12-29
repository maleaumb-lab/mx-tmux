# The hidden dashboard (settings.sh height 0): it works on in a window of its own; the tabs get its rows.
tiles_of() { tmux list-panes -t "=$1:" -F '#{@label}' | sort | tr '\n' ' '; }
geo_of() { tmux display -p -t $1 '#{pane_left} #{pane_top} #{pane_width} #{pane_height}'; }
hid_board() {  # hid_board <board> <tabs>
  BOARD=$1 BOARD_BG=1 BOARD_W=157 BOARD_H=43 BOARD_DIR=$HOME "$ROOT/board.sh" $2 >/dev/null 2>&1
}
waiting() {  # waiting <pane> <id> <text>
  tmux respawn-pane -k -t $1 'sleep 600'; tmux set -p -t $1 @llm claude \; set -p -t $1 @state input
  print -r -- "input|$(date +%s)|permission" > $MT_STATE/${1#%}; print -r -- "$2"$'\tpermission\t'"$3"$'\tx' > $MT_STATE/${1#%}.last
}
test_dashboard_hides_and_comes_back() {
  t_env; trap t_teardown EXIT; export MT_PANELS=$TMUX_TMPDIR/none.json
  "$ROOT/settings.sh" set layout.mode '"banner"'; hid_board board 4; hid_board board-2 3
  local b p=$(pid_of T1) before pids=$(tmux list-panes -a -F '#{pane_id} #{pane_pid} #{@label}' | grep ' T' | sort) g=$(tiles_of board)
  before=$(for b in T1 T2 T3 T4; do geo_of $(pid_of $b); done)
  "$ROOT/settings.sh" height 0 || return 1
  assert_eq "$(tiles_of board)|$(tiles_of board-2)" "SIDEBAR T1 T2 T3 T4 |SIDEBAR T1 T2 T3 " 'no dashboard cell on any board' &&
  assert_eq "$(tmux display -p -t $(pid_of T2) '#{e|+:#{pane_top},#{pane_height}}')" 43 'the tabs reach the bottom' &&
  assert_eq "$(tmux list-panes -a -F '#{pane_id} #{pane_pid} #{@label}' | grep ' T' | sort)" "$pids" 'no tab restarted' || return 1
  assert_eq "$(tmux list-windows -t "=board:" -F '#{T:window-status-format}' | grep -c '^$')" 1 'its window is not listed in the status line' || return 1
  # it still feeds the bar, on whatever board is shown
  rm -f $MT_STATE/usage.bar; "$ROOT/ws.sh" switch board-2 ""; tmux send-keys -t $(live DASHBOARD | cut -d' ' -f2) r
  till 12 '[[ -s $MT_STATE/usage.bar ]]'; assert_has "$(cat $MT_STATE/usage.bar)" "kv|CPU|" 'usage goes on' || return 1
  "$ROOT/ws.sh" switch board ""; assert_eq "$(live DASHBOARD | cut -d' ' -f1)$(tiles_of board)" "boardSIDEBAR T1 T2 T3 T4 " 'switching keeps it hidden' || return 1
  # tabs can still be added, closed and resized; the bar keeps its width
  "$ROOT/layout.sh" banner-add auto board; assert_eq "$(tiles_of board)" "SIDEBAR T1 T2 T3 T4 T5 " added || return 1
  BOARD=board "$ROOT/tabs.sh" kill $(pid_of T5); assert_eq "$(tiles_of board)" "SIDEBAR T1 T2 T3 T4 " closed || return 1
  tmux resize-pane -t $(pid_of SIDEBAR) -x 50; BOARD=board "$ROOT/lock.sh" check
  assert_eq "$(tmux display -p -t $(pid_of SIDEBAR) '#{pane_width}')" 30 'bar width guarded' || return 1
  "$ROOT/settings.sh" height 12
  assert_eq "$(tiles_of board)" "$g" 'back in its cell' || return 1
  assert_eq "$(for b in T1 T2 T3 T4; do geo_of $(pid_of $b); done)" "$before" 'same places as before' &&
  assert_eq "$(tmux list-windows -t "=board:" | wc -l | tr -d ' ')" 1 'one window again' || return 1
  "$ROOT/settings.sh" height 0; "$ROOT/settings.sh" layout grid
  assert_has "$(tiles_of board)" DASHBOARD 'the grid always shows it'
}
test_bar_has_what_the_dashboard_had() {
  t_env; trap t_teardown EXIT; export MT_PANELS=$TMUX_TMPDIR/none.json
  "$ROOT/settings.sh" set layout.mode '"banner"'; "$ROOT/settings.sh" set layout.banner_height 0; hid_board board 3
  assert_eq "$(tiles_of board)" "SIDEBAR T1 T2 T3 " 'a new board starts without it' || return 1
  local a=$(pid_of T1) b=$(pid_of T2) f=$(tmux display -p -t $(pid_of SIDEBAR) '#{E:pane-border-format}') c
  assert_has "$f" "⚙ Settings" 'settings button in the title of the bar' || return 1
  waiting $a i1 'git push origin main'
  c=$("$ROOT/sidebar.sh" frame 30 40 1)
  assert_not_has "$c" $'48;5;160' 'no red block' && c=$(print -r -- "$c" | sed $'s/\e\\[[0-9;]*[A-Za-z]//g') &&
  assert_eq "$(print -r -- "$c" | grep -c '○ input')" 1 'the status' && assert_not_has "$c" 'git push' 'and nothing else about it' &&
  assert_has "$(tmux display -p -t $b '#{E:pane-border-format}')" "]home " 'the home folder is not shown as the user name' || return 1
  print 'lim|Claude 5h|48|9999999999\nkv|CPU|7%|GPU|100%\nkv|Load|15.10|Batt|26%' > $TMUX_TMPDIR/u
  tmux kill-pane -t $(live DASHBOARD | cut -d' ' -f2); sleep 0.3; cp $TMUX_TMPDIR/u $MT_STATE/usage.bar      # (nobody rewrites it now)
  c=$("$ROOT/sidebar.sh" frame 30 40 1 | sed $'s/\e\\[[0-9;]*[A-Za-z]//g')
  assert_has "$c" ' CPU  7%      GPU  100%' aligned && assert_has "$c" ' Load 15.10   Batt 26%' 'values start in the same columns' && assert_has "$c" '░░░  48% ' 'the limits'
}
