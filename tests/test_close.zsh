test_close_busy_two_clicks_no_extra_question() {
  t_setup; trap t_teardown EXIT
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null
  p=$(pid_of T1); tmux respawn-pane -k -t $p 'sleep 600'; sleep 0.3
  out=$(MT_DRYRUN=1 BOARD=board "$ROOT/tabs.sh" close $p 2>&1)
  assert_not_has "$out" "confirm-before" first-click-only-arms || return 1
  BOARD=board "$ROOT/tabs.sh" close $p
  ! tmux list-panes -a -F '#{pane_id}' | grep -qx -- $p || { print "busy tab not closed by the second click"; return 1; }
}
test_icon_bindings_never_show_errors() {
  t_setup; trap t_teardown EXIT
  local k; for k in MouseDown1Control1 MouseDown1Control2 MouseDown1Control3 MouseDown1Control4; do
    assert_has "$(tmux list-keys -T root $k)" "|| true" "$k silent" || return 1
  done
}
test_close_idle_side_pane_closes() {
  t_setup; trap t_teardown EXIT
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null
  p=$(pid_of T1); close2 $p; rc=$?
  assert_eq $rc 0 rc && ! tmux list-panes -a -F '#{pane_id}' | grep -qx -- $p
}

test_kill_never_removes_the_dashboard() {
  t_setup; trap t_teardown EXIT
  local d=$(pid_of DASHBOARD)
  BOARD=board "$ROOT/tabs.sh" kill $d 2>/dev/null
  assert_eq "$(pid_of DASHBOARD)" "$d" 'dashboard still there'
}
