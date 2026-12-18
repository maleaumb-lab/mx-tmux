# The middle-column tabs (above / below the dashboard) close too; the dashboard never moves.
geo() { tmux display -p -t $1 '#{pane_left} #{pane_top} #{pane_width} #{pane_height}'; }
alive() { tmux list-panes -a -F '#{pane_id}' | grep -qx -- "$1"; }
tcount() { tmux list-panes -t board -f '#{==:#{pane_floating_flag},0}' -F '#{@label}' | grep -c '^T'; }
test_mid_tabs_show_close() {
  t_setup; trap t_teardown EXIT
  assert_eq "$(tmux show -p -v -t $(pid_of T2) @closable)" 1 T2 && assert_eq "$(tmux show -p -v -t $(pid_of T4) @closable)" 1 T4
}
test_close_mid_takes_a_side_cell() {
  t_setup; trap t_teardown EXIT
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null
  d=$(pid_of DASHBOARD); before=$(geo $d); p=$(pid_of T2)
  close2 $p >/dev/null
  ! alive $p || { print "T2 session still open"; return 1; }
  assert_eq "$(geo $d)" "$before" dashboard-unmoved && assert_eq "$(tcount)" 4 four-left &&
  [[ -n $(pid_of T2) && -n $(pid_of T4) ]] || { print "middle cells not both filled"; return 1; }
}
test_close_mid_on_minimum_grid_closes_cell() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T4)
  close2 $p >/dev/null; sleep 0.5
  ! alive $p || { print "T4 still open"; return 1; }
  assert_eq "$(tcount)" 3 three-left && [[ -n $(pid_of DASHBOARD) ]] || { print "dashboard lost"; return 1; }
  BOARD=board "$ROOT/lock.sh" check; assert_eq "$(tmux display -p -t $(pid_of DASHBOARD) '#{pane_left}')" "$(tmux display -p -t $(pid_of T2) '#{pane_left}')" dashboard-still-middle
}
test_detach_mid_keeps_dashboard() {
  t_setup; trap t_teardown EXIT
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null
  d=$(pid_of DASHBOARD); before=$(geo $d); p=$(pid_of T2)
  BOARD=board NOWIN=1 "$ROOT/tabs.sh" detach $p >/dev/null 2>&1; BOARD=board NOWIN=1 "$ROOT/tabs.sh" detach $p >/dev/null 2>&1
  # the live dashboard followed to the new board: the dashboard cell of `board` (now a placeholder) is what must not move
  assert_eq "$(tmux display -p -t $p '#{session_name}')" board-2 detached && assert_eq "$(geo $(pid_of DASHBOARD))" "$before" dashboard-unmoved &&
  assert_eq "$(tcount)" 4 four-left
}
