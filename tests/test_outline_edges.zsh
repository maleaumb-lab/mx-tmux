# The outline goes all the way round a box, also on the sides that touch the window edge.
S() { "$ROOT/settings.sh" "$@"; }
A() { "$ROOT/alerts.sh" "$@"; }
busy() { tmux respawn-pane -k -t $1 'sleep 600'; sleep 0.2; }
pv() { tmux show -p -v -t $1 $2 2>/dev/null; }
outline_on() { S set alerts.input.outline true; p=$(pid_of $1); busy $p; tmux set -p -t $p @state input; A apply; }
test_left_edge_gets_side_strip() {   # a tab that really touches the window edge: a board without the boards bar (not migrated yet)
  t_env; t_old_board board; trap t_teardown EXIT; outline_on T1
  assert_eq "$(pv $p pane-scrollbars)" on strip-on && assert_eq "$(pv $p pane-scrollbars-position)" left side &&
  assert_has "$(pv $p pane-scrollbars-style)" colour160 colour
}
test_right_edge_gets_side_strip() {
  t_setup; trap t_teardown EXIT; outline_on T3
  assert_eq "$(pv $p pane-scrollbars)" on strip-on && assert_eq "$(pv $p pane-scrollbars-position)" right side
}
test_middle_pane_gets_no_side_strip() {
  t_setup; trap t_teardown EXIT; outline_on T2
  assert_eq "$(pv $p pane-scrollbars)" "" no-strip
}
test_bottom_edge_drawn_in_frame_row() {
  t_setup; trap t_teardown EXIT; outline_on T4
  assert_eq "$(tmux show -v -t board status)" 2 two-status-rows &&
  assert_has "$(tmux show -v -t board 'status-format[0]')" "@frame" frame-row &&
  assert_has "$(tmux show -v -t board @frame)" "colour160]▔" bottom-line
}
test_ack_clears_edges() {
  t_setup; trap t_teardown EXIT; outline_on T1; A ack $p
  assert_eq "$(pv $p pane-scrollbars)" "" strip-off && assert_not_has "$(tmux show -v -t board @frame)" "▔" frame-cleared
}
test_alerts_apply_is_fast() {
  zmodload zsh/datetime
  t_setup; trap t_teardown EXIT; t_board board-2 4; t_board board-3 4; t_board board-4 4
  local t0=$EPOCHREALTIME; A apply; local ms=$(( (EPOCHREALTIME - t0) * 1000 ))
  (( ms < 400 )) || { print "    alerts apply took ${ms%.*} ms for 4 boards"; return 1; }
}
