T() { BOARD=board NOWIN=1 "$ROOT/tabs.sh" "$@" >/dev/null 2>&1; }
alive() { tmux list-panes -a -F '#{pane_id}' | grep -qx -- "$1"; }
test_close_needs_two_clicks() {
  t_setup; trap t_teardown EXIT
  T add $(pid_of T1); p=$(pid_of T1)
  T close $p
  alive $p || { print "closed on first click"; return 1; }
  assert_eq "$(tmux show -p -v -t $p @armed)" close armed &&
  assert_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "Close?" label-shown || return 1
  T close $p; ! alive $p || { print "not closed on second click"; return 1; }
}
test_armed_expires() {
  t_setup; trap t_teardown EXIT
  T add $(pid_of T1); p=$(pid_of T1); T close $p; sleep 3.6
  assert_eq "$(tmux show -p -v -t $p @armed)" "" expired && T close $p && alive $p
}
test_detach_needs_two_clicks() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T3); T detach $p
  assert_eq "$(tmux display -p -t $p '#{session_name}')" board first-click-stays &&
  assert_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "New board?" label || return 1
  T detach $p; assert_eq "$(tmux display -p -t $p '#{session_name}')" board-2 second-click-detaches
}
test_dashboard_legend() {
  t_setup; trap t_teardown EXIT; sleep 2.5
  assert_has "$(tmux capture-pane -p -t $(pid_of DASHBOARD))" "⇱ own board" legend
}
