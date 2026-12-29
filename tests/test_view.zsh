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
test_view_goes_back_to_its_cell_and_keeps_its_label() {
  setup_t3; trap t_teardown EXIT
  local c ph
  V $t; ph=$(tmux show -p -v -t $t @viewing); c=$(dash ⇱)      # a dashboard cycle (relabel) must not rename it
  assert_eq "$(tmux display -p -t $t '#{@label}')" T3 label-kept && assert_eq "$(print -r -- "$c" | grep -c ' T3 ')" 1 'one dashboard row' && assert_has "$c" "⇱" 'marked as popped out' &&
  assert_eq "$(tmux list-panes -t board -f '#{==:#{pane_floating_flag},0}' -F '#{@label}' | grep -c '^T')" 4 still-four-tiles || return 1
  V $t; assert_eq "$(tmux display -p -t $t '#{pane_floating_flag}')|$(geo $t)|$(tmux display -p -t $t '#{@label}')" "0|$cell|T3" 'the same icon puts it back' || return 1
  tmux list-panes -a -F '#{pane_id}' | grep -qx -- "$ph" && { print "placeholder still alive"; return 1; }
  V $t; V $(tmux show -p -v -t $t @viewing); assert_eq "$(geo $t)" "$cell" 'so does the icon of its placeholder'
}
test_view_target_exit_leaves_shell_in_cell() {
  setup_t3; trap t_teardown EXIT
  V $t; ph=$(tmux show -p -v -t $t @viewing)
  tmux kill-pane -t $t; tmux send-keys -t $(pid_of DASHBOARD) r; till 6 '[[ -z $(tmux show -p -v -t $ph @view_of 2>/dev/null) ]]'
  assert_eq "$(geo $ph)" "$cell" placeholder-holds-cell && assert_eq "$(tmux show -p -v -t $ph @view_of 2>/dev/null)" "" cleared
}

# pop-up, drag and arrows, board switch: what the one-call versions leave behind is what relabel.sh and lock.sh would write
test_one_call_changes_leave_nothing_to_correct() {
  t_setup; t_board board-2 4; trap t_teardown EXIT; local a b ph
  state() { tmux list-panes -s -t "=board:" -F '#{pane_id} #{@label} #{@closable}'; tmux show -t board | grep '@lock_\|@can_add'; }
  sound() { local s=$(state); BOARD=board "$ROOT/relabel.sh"; BOARD=board "$ROOT/lock.sh" save; assert_eq "$(state)" "$s" "$1" && assert_has "$s" '@lock_busy 0' "$1: lock"; }
  "$ROOT/settings.sh" set layout.banner_height 0; "$ROOT/layout.sh" to banner board; sleep 0.3
  a=$(pid_of T1); b=$(pid_of T3); BOARD=board "$ROOT/move.sh" R $a; assert_eq "$(pid_of T2)" $a arrow && sound arrow || return 1
  BOARD=board "$ROOT/tabs.sh" drop $a $(tmux display -p -t $b '#{pane_left} #{pane_top}' | read x y; print $(( x + 3 )) $y); assert_eq "$(pid_of T3)" $a drag && sound drag || return 1
  V $a; ph=$(tmux show -p -v -t $a @viewing); assert_eq "$(tmux show -p -v -t $ph @view_of) $(tmux display -p -t $a '#{pane_floating_flag}#{pane_active}')" "$a 11" popped && sound pop-up || return 1
  V $a; assert_eq "$(pid_of T3) $(tmux show -p -v -t $a @viewing 2>/dev/null)" "$a " back && sound 'pop-up back' || return 1
  "$ROOT/ws.sh" switch board-2 ""; "$ROOT/ws.sh" switch board ""; sound switch
}
