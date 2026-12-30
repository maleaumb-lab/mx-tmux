# The test library itself: the isolation, and the light board.
snapshot() { see | sed "s#$TMUX_TMPDIR#TEST#g"; }
see() {  # everything a script can see of the board: places, options, keys, hooks
  tmux list-panes -s -t '=board' -F '#{pane_id} #{pane_left},#{pane_top},#{pane_width},#{pane_height} #{pane_active} #{pane_current_path} #{pane_current_command} #{window_layout}' | sort
  local p; for p in 0 1 2 3 4 5; do print "%$p"; tmux show -p -t %$p | grep -vE '^@(arrows|icons|al) '; done      # (@arrows, @icons: written by the live bar; @al: by the alert scan, whenever it has run)
  tmux show -t board | grep -v '^@focus_at'; tmux show -w -t board; tmux show-hooks -t board; tmux list-keys; tmux show -g | grep '^@'
}
test_light_board_is_like_the_real_one() {
  t_setup; local real=$(snapshot); t_teardown; unset TMUX_TMPDIR TMUX
  t_tabs; trap t_teardown EXIT; local light=$(snapshot) d; d=$(diff <(print -r -- "$real") <(print -r -- "$light")) || { print -r -- "$d" | head -20 | cut -c1-200; return 1; }
}
test_teardown_never_touches_default_server() {
  ( unset TMUX_TMPDIR; source "$ROOT/tests/lib.zsh"; tmux() { print -r -- "CALLED $*"; }; t_teardown ) | grep -q CALLED && { print "teardown would kill the default server"; return 1; }
  true
}
# a test folder that disappears mid-test (another checkout cleaning /tmp/mt-test.*) must be an error, not a detour to the live server
test_lost_test_folder_never_reaches_another_server() {
  t_env; local d=$TMUX_TMPDIR
  assert_eq "$TMUX" "$d/tmux-$UID/default" 'socket named in $TMUX' || { t_teardown; return 1; }
  rm -rf "$d"
  tmux ls >/dev/null 2>&1 && { print "    tmux reached a server after its folder was removed"; return 1; }
  true
}
# the box of a test board never runs a command of the panels.json in the home folder; a test that wants a panel writes its own
test_a_test_board_never_runs_the_panels_of_the_home_folder() {
  t_env; trap t_teardown EXIT; local h=$TMUX_TMPDIR/home; mkdir -p $h/.config/multitasktmux
  print '{"panels":[{"title":"Real","cmd":"touch '$TMUX_TMPDIR'/ran; echo real","refresh":5}]}' > $h/.config/multitasktmux/panels.json
  HOME=$h t_board; local c=$(live CRM | cut -d' ' -f2)
  till 5 '[[ "$(tmux capture-pane -p -t '$c')" == *"Nothing to show"* ]]'; assert_eq "$([[ -e $TMUX_TMPDIR/ran ]] && print ran)" '' 'a command of the home folder' && assert_has "$(tmux capture-pane -p -t $c)" 'Nothing to show' 'an empty box' || return 1
  print '{"panels":[{"title":"Mine","cmd":"echo from the test","refresh":5}]}' > $MT_PANELS; tmux send-keys -t $c x
  till 5 '[[ "$(tmux capture-pane -p -t '$c')" == *"from the test"* ]]'; assert_has "$(tmux capture-pane -p -t $c)" 'from the test' 'its own panel'
}
# a board that cannot be used fails the test at once, with the reason
test_board_that_is_not_ready_is_a_failure() {
  local MT_READY_SECS=1 o rc; t_env; trap t_teardown EXIT
  o=$(t_ready board); rc=$?; assert_eq "$rc $o" '1     board board is not ready: there is no such board' 'no server' || return 1
  t_tabs; o=$(t_ready board-9); rc=$?; assert_eq "$rc $o" '1     board board-9 is not ready: there is no such board' 'no such board' || return 1
  o=$(t_ready); rc=$?; assert_eq "$rc" 1 'the light board draws nothing' && assert_has "$o" 'nothing drawn yet in' 'time is up' && assert_has "$o" DASHBOARD 'names the pane' || return 1
  tmux kill-pane -t $(pid_of DASHBOARD); o=$(t_ready); rc=$?; assert_eq "$rc $o" '1     board board is not ready: no pane for DASHBOARD' 'a pane is missing' || return 1
  app_copy board 'exit 1'; o=$( unset TMUX_TMPDIR; ROOT=$APP; t_setup; print went on ); rc=$?
  assert_eq "$rc $o" '1     board board is not ready: there is no such board' 'a test does not go on without its board'
}
