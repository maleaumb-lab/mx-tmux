geo() { tmux display -p -t $1 '#{pane_left} #{pane_top} #{pane_width} #{pane_height}'; }
V() { BOARD=board NOWIN=1 "$ROOT/tabs.sh" view "$1" >/dev/null 2>&1; }
setup_t3() { t_setup; t=$(pid_of T3); tmux respawn-pane -k -t $t 'sleep 600'; sleep 0.3; pid=$(tmux display -p -t $t '#{pane_pid}'); cell=$(geo $t); dash=$(geo $(pid_of DASHBOARD)); }
test_view_pops_session_out_big() {
  setup_t3; trap t_teardown EXIT
  V $t
  assert_eq "$(tmux display -p -t $t '#{pane_floating_flag}')" 1 floating &&
  assert_eq "$(tmux display -p -t $t '#{pane_pid}')" "$pid" same-process || return 1
  read W H <<< "$(tmux display -p -t board '#{window_width} #{window_height}')"; read _ _ w h <<< "$(geo $t)"
  (( w >= W * 85 / 100 && h >= H * 80 / 100 )) || { print "too small: ${w}x$h of ${W}x$H"; return 1; }
  assert_eq "$(geo $(pid_of DASHBOARD))" "$dash" grid-unchanged
}
test_view_toggle_returns_to_cell() {
  setup_t3; trap t_teardown EXIT
  V $t; ph=$(tmux show -p -v -t $t @viewing)
  V $t
  assert_eq "$(tmux display -p -t $t '#{pane_floating_flag}')" 0 tiled-again && assert_eq "$(geo $t)" "$cell" same-cell &&
  assert_eq "$(tmux display -p -t $t '#{@label}')" T3 label-back || return 1
  tmux list-panes -a -F '#{pane_id}' | grep -qx -- "$ph" && { print "placeholder still alive"; return 1; }; true
}
test_view_click_on_placeholder_returns() {
  setup_t3; trap t_teardown EXIT
  V $t; ph=$(tmux show -p -v -t $t @viewing)
  V $ph
  assert_eq "$(geo $t)" "$cell" back-from-placeholder
}
test_view_keeps_labels_and_count() {
  setup_t3; trap t_teardown EXIT
  V $t; sleep 2.5   # one dashboard cycle (relabel) must not rename the popped-out session
  assert_eq "$(tmux display -p -t $t '#{@label}')" T3 label-kept &&
  assert_eq "$(tmux list-panes -t board -f '#{==:#{pane_floating_flag},0}' -F '#{@label}' | grep -c '^T')" 4 still-four-tiles
}
test_view_target_exit_leaves_shell_in_cell() {
  setup_t3; trap t_teardown EXIT
  V $t; ph=$(tmux show -p -v -t $t @viewing)
  tmux kill-pane -t $t; sleep 2.5
  assert_eq "$(geo $ph)" "$cell" placeholder-holds-cell && assert_eq "$(tmux show -p -v -t $ph @view_of 2>/dev/null)" "" cleared
}
test_dashboard_one_row_per_tab_while_popped() {
  setup_t3; trap t_teardown EXIT
  V $t; sleep 2.5
  c=$(tmux capture-pane -p -t $(pid_of DASHBOARD))
  assert_eq "$(print -r -- "$c" | grep -c ' T3 ')" 1 one-row && assert_has "$c" "◉" popped-marker
}
