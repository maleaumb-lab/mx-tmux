S() { "$ROOT/settings.sh" "$@"; }
LY() { "$ROOT/layout.sh" "$@"; }
tiles() { tmux list-panes -t ${1:-board} -f '#{==:#{pane_floating_flag},0}' -F '#{@label} #{pane_id}' | sort; }
geo() { tmux display -p -t $1 '#{pane_left} #{pane_top} #{pane_width} #{pane_height}'; }
win() { tmux display -p -t ${1:-board} '#{window_width} #{window_height}'; }
grow() { local i; for i in {1..$1}; do BOARD=${2:-board} "$ROOT/tabs.sh" add "$(pid_of T1 ${2:-board})" >/dev/null; done; }
test_grid_to_banner_keeps_panes() {
  t_setup; trap t_teardown EXIT
  grow 2
  p3=$(pid_of T3); tmux respawn-pane -k -t $p3 'sleep 1000'; sleep 0.3
  # every pane of the server: banner has no CRM cell, so the live CRM box waits in the hidden session (it is not killed)
  pid3=$(tmux display -p -t $p3 '#{pane_pid}'); before=$(tmux list-panes -a -F '#{pane_id} #{pane_pid}' | sort | tr '\n' ' ')
  LY to banner board || return 1
  after=$(tmux list-panes -a -F '#{pane_id} #{pane_pid}' | sort | tr '\n' ' ')
  assert_eq "$after" "$before" same-panes &&
  assert_eq "$(tmux display -p -t $p3 '#{pane_pid}')" "$pid3" same-process
}
test_banner_geometry() {
  t_setup; trap t_teardown EXIT
  grow 1; LY to banner board || return 1
  read W H <<< "$(win)"; read l t w h <<< "$(geo $(pid_of DASHBOARD))"
  assert_eq "$((t + h))" "$H" bottom && assert_eq "$l $((l + w))" "$(x0) $W" 'full width of the content area (after the boards bar)' && assert_eq "$h" 11 height || return 1
  read l1 t1 _ _ <<< "$(geo $(pid_of T1))"; read l2 _ _ _ <<< "$(geo $(pid_of T2))"; read l3 _ _ _ <<< "$(geo $(pid_of T3))"
  (( l1 < l2 && l2 < l3 )) || { print "T1 T2 T3 not left to right"; return 1; }
  read l4 t4 _ _ <<< "$(geo $(pid_of T4))"
  assert_eq "$l4" "$l1" t4-under-t1 && (( t4 > t1 ))
}
test_banner_to_grid_fills_to_four() {
  t_setup; trap t_teardown EXIT
  LY to banner board || return 1
  close2 $(pid_of T3) >/dev/null      # banner shows the 3 terminals (no CRM cell)
  assert_eq "$(tiles | grep -c '^T')" 2 two-left || return 1
  LY to grid board || return 1
  local X=$(x0)
  assert_eq "$(tiles | grep -c '^T')" 4 filled && read W H <<< "$(win)" && read l _ _ _ <<< "$(geo $(pid_of DASHBOARD))" &&
  (( l >= X + (W - X) / 3 - 2 && l <= X + (W - X) / 3 + 2 )) || { print "dashboard not centred (left=$l W=$W X0=$X)"; return 1; }
}
test_label_order_preserved() {
  t_setup; trap t_teardown EXIT
  terms() { tiles | awk '$1 ~ /^T/' | sort -V | awk -v c="$crm" '$2 != c {print $2}' | tr '\n' ' '; }   # terminals in label order, CRM box aside
  grow 2; before=$(tiles); crm=$(pid_of T2); order=$(terms); LY to banner board || return 1
  assert_eq "$(terms)" "$order" 'terminal order in banner (which has no CRM cell)' || return 1
  LY to grid board || return 1
  assert_eq "$(tiles)" "$before" labels-grid
}
test_switch_applies_to_all_boards() {
  t_setup; trap t_teardown EXIT
  t_board board-2 4
  S set layout.mode '"banner"' && LY to banner || return 1
  assert_eq "$(tmux show -v -t board @layout)" banner b1 && assert_eq "$(tmux show -v -t board-2 @layout)" banner b2
}
test_floating_untouched_on_switch() {
  t_setup; trap t_teardown EXIT
  f=$(tmux new-pane -d -t board -P -F '#{pane_id}' 'sleep 600') || return 1
  g=$(geo $f); LY to banner board || return 1
  assert_eq "$(geo $f)" "$g" floating-geometry && assert_eq "$(tmux display -p -t $f '#{pane_floating_flag}')" 1 still-floating
}
test_banner_add_close_rules() {
  t_setup; trap t_teardown EXIT
  LY to banner board || return 1
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T2) >/dev/null
  read l2 _ _ _ <<< "$(geo $(pid_of T2))"; read l5 _ _ _ <<< "$(geo $(pid_of T5))"
  assert_eq "$l5" "$l2" under-t2 || return 1
  grow 5; assert_eq "$(tiles | grep -c '^T')" 8 max8 && assert_eq "$(tmux show -v -t board @can_add)" 0 can-add-0 || return 1
  for i in {1..7}; do close2 $(tiles | grep '^T' | tail -1 | awk '{print $2}') >/dev/null; done
  assert_eq "$(tiles | grep -c '^T')" 1 one-left && assert_eq "$(tmux show -p -v -t $(pid_of T1) @closable)" 0 last-not-closable
}
test_banner_dashboard_resizable() {
  t_setup; trap t_teardown EXIT
  LY to banner board || return 1
  d=$(pid_of DASHBOARD); g=$(geo $d)
  tmux resize-pane -t $d -U 3; BOARD=board "$ROOT/lock.sh" check
  [[ "$(geo $d)" != "$g" ]] || { print "banner dashboard resize reverted"; return 1; }
  read W H <<< "$(win)"; read l t w h <<< "$(geo $d)"; assert_eq "$((t + h)) $l $((l + w))" "$H $(x0) $W" still-bottom-full-width
}
test_grid_dashboard_resizable() {
  t_setup; trap t_teardown EXIT
  d=$(pid_of DASHBOARD); g=$(geo $d)
  tmux resize-pane -t $d -U 3; BOARD=board "$ROOT/lock.sh" check
  tmux resize-pane -t $(pid_of T1) -R 6; BOARD=board "$ROOT/lock.sh" check
  read l t w h <<< "$(geo $d)"; read l0 t0 w0 h0 <<< "$g"
  (( h != h0 && l > l0 )) || { print "dashboard resize reverted: $g -> $l $t $w $h"; return 1; }
}
test_grid_dashboard_too_small_restored() {
  t_setup; trap t_teardown EXIT
  d=$(pid_of DASHBOARD); BOARD=board "$ROOT/lock.sh" save; g=$(geo $d)
  tmux resize-pane -t $d -y 1; BOARD=board "$ROOT/lock.sh" check
  assert_eq "$(geo $d)" "$g" restored
}
test_board_starts_in_banner_mode() {
  t_env; trap t_teardown EXIT
  S set layout.mode '"banner"'; t_board board 4
  assert_eq "$(tmux show -v -t board @layout)" banner mode && read W H <<< "$(win)" && read _ t _ h <<< "$(geo $(pid_of DASHBOARD))" && assert_eq "$((t + h))" "$H" bottom
}
test_lock_paused_while_busy() {
  t_setup; trap t_teardown EXIT
  d=$(pid_of DASHBOARD); g=$(geo $d); BOARD=board "$ROOT/lock.sh" save
  tmux set -t board @lock_busy 1
  tmux resize-pane -t $(pid_of T2) -D 3; BOARD=board "$ROOT/lock.sh" check
  [[ "$(geo $d)" != "$g" ]] || { print "lock reverted while busy"; return 1; }
}
test_refused_add_does_not_leave_lock_paused() {
  t_setup; trap t_teardown EXIT
  LY to banner board; grow 5
  assert_eq "$(tiles | grep -c '^T')" 8 at-max || return 1
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null
  assert_eq "$(tmux show -v -t board @lock_busy)" 0 lock-resumed
}
test_layout_menu_and_switch_command() {
  t_setup; trap t_teardown EXIT
  out=$(MT_DRYRUN=1 S menu layout)
  assert_has "$out" "Banner" banner && assert_has "$out" "Grid" grid && assert_has "$out" "height 14 rows" h14 || return 1
  S layout banner || return 1
  assert_eq "$(S get layout.mode)" banner saved && assert_eq "$(tmux show -v -t board @layout)" banner applied || return 1
  S height 14 && read _ _ _ h <<< "$(geo $(pid_of DASHBOARD))" && assert_eq "$h" 13 height
}
