LY() { "$ROOT/layout.sh" "$@"; }
tiles() { tmux list-panes -t ${1:-board} -f '#{==:#{pane_floating_flag},0}' -F '#{@label} #{pane_id}' | sort; }
win() { tmux display -p -t ${1:-board} '#{window_width} #{window_height}'; }
heights() { tmux list-panes -t board -F '#{pane_left} #{@label}' | awk '$2 ~ /^T/ {n[$1]++} END {for (x in n) print x, n[x]}' | sort -n | cut -d' ' -f2 | tr '\n' ' '; }      # tabs per column
grow() { local i; for i in {1..$1}; do BOARD=${2:-board} "$ROOT/tabs.sh" add "$(pid_of T1 ${2:-board})" >/dev/null; done; }
test_banner_geometry() {
  t_tabs; trap t_teardown EXIT
  grow 1; LY to banner board || return 1
  read W H <<< "$(win)"; read l t w h <<< "$(geo $(pid_of DASHBOARD))"
  assert_eq "$((t + h))" "$H" bottom && assert_eq "$l $((l + w))" "$(x0) $W" 'full width of the content area (after the boards bar)' && assert_eq "$h" 11 height || return 1
  read l1 t1 _ _ <<< "$(geo $(pid_of T1))"; read l2 _ _ _ <<< "$(geo $(pid_of T2))"; read l3 _ _ _ <<< "$(geo $(pid_of T3))"
  (( l1 < l2 && l2 < l3 )) || { print "T1 T2 T3 not left to right"; return 1; }
  read l4 t4 _ _ <<< "$(geo $(pid_of T4))"
  assert_eq "$l4" "$l1" t4-under-t1 && (( t4 > t1 )) || return 1
  local d=$(pid_of DASHBOARD) g; g=$(geo $d); tmux resize-pane -t $d -U 3; BOARD=board "$ROOT/lock.sh" check
  [[ "$(geo $d)" != "$g" ]] || { print "banner dashboard resize reverted"; return 1; }
  read l t w h <<< "$(geo $d)"; assert_eq "$((t + h)) $l $((l + w))" "$H $(x0) $W" 'resized by hand: still at the bottom, full width'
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
test_switch_keeps_panes_and_label_order() {
  t_setup; trap t_teardown EXIT
  terms() { tiles | awk '$1 ~ /^T/' | sort -V | awk -v c="$crm" '$2 != c {print $2}' | tr '\n' ' '; }   # terminals in label order, CRM box aside
  local all order labels crm f g; grow 2; crm=$(pid_of T2)
  tmux respawn-pane -k -t $(pid_of T3) 'sleep 1000'; f=$(tmux new-pane -d -t board -P -F '#{pane_id}' 'sleep 600'); g=$(geo $f)
  labels=$(tiles); order=$(terms); all=$(tmux list-panes -a -F '#{pane_id} #{pane_pid}' | sort)
  LY to banner board || return 1
  assert_eq "$(terms)" "$order" 'terminal order in banner (which has no CRM cell)' && assert_eq "$(geo $f) $(tmux display -p -t $f '#{pane_floating_flag}')" "$g 1" 'a floating pane is left alone' &&
  assert_eq "$(tmux list-panes -a -F '#{pane_id} #{pane_pid}' | sort)" "$all" 'same panes, same processes (the CRM box waits in the hidden session)' || return 1
  LY to grid board || return 1
  assert_eq "$(tiles)" "$labels" labels-grid
}
test_banner_add_close_rules() {
  t_tabs; trap t_teardown EXIT
  LY to banner board || return 1
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T2) >/dev/null
  read l2 _ _ _ <<< "$(geo $(pid_of T2))"; read l5 _ _ _ <<< "$(geo $(pid_of T5))"
  assert_eq "$l5" "$l2" under-t2 || return 1      # 1, 2, 1 tabs: `board add` takes the shortest column, twice
  local i; for i in 1 2; do assert_eq "$(BOARD=board "$ROOT/board.sh" add 2>&1)" '' 'nothing printed' || return 1; done
  assert_eq "$(tiles | sed -n 's/^\(T[0-9]*\) .*/\1/p' | tr '\n' ' ')$(heights)" "T1 T2 T3 T4 T5 T6 2 2 2 " 'two in every column' || return 1
  grow 2; assert_eq "$(tiles | grep -c '^T') $(tmux show -v -t board @can_add)" '8 0' 'eight: full' || return 1
  local eight=$(tiles); BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null; BOARD=board "$ROOT/board.sh" add >/dev/null
  assert_eq "$(tiles)|$(tmux show -v -t board @lock_busy)" "$eight|0" 'a ninth is refused, by either way, and leaves the lock free' || return 1
  for i in {1..7}; do close2 $(tiles | grep '^T' | tail -1 | awk '{print $2}') >/dev/null; done
  assert_eq "$(tiles | grep -c '^T')" 1 one-left && assert_eq "$(tmux show -p -v -t $(pid_of T1) @closable)" 0 last-not-closable || return 1
  BOARD=board BOARD_BG=1 "$ROOT/board.sh" >/dev/null 2>&1; assert_eq "$(tiles | grep -c '^T')" 1 'opening the board again does not refill it'
}
test_grid_dashboard_resizable_but_not_too_small() {
  t_setup; trap t_teardown EXIT
  local d=$(pid_of DASHBOARD) g l t w h l0 t0 w0 h0; g=$(geo $d)
  tmux resize-pane -t $d -U 3; BOARD=board "$ROOT/lock.sh" check
  tmux resize-pane -t $(pid_of T1) -R 6; BOARD=board "$ROOT/lock.sh" check
  read l t w h <<< "$(geo $d)"; read l0 t0 w0 h0 <<< "$g"
  (( h != h0 && l > l0 )) || { print "dashboard resize reverted: $g -> $l $t $w $h"; return 1; }
  BOARD=board "$ROOT/lock.sh" save; g=$(geo $d)
  tmux set -t board @lock_busy 1; tmux resize-pane -t $d -y 1; BOARD=board "$ROOT/lock.sh" check
  [[ "$(geo $d)" != "$g" ]] || { print "lock reverted while a layout change runs"; return 1; }
  tmux set -t board @lock_busy 0; BOARD=board "$ROOT/lock.sh" check; assert_eq "$(geo $d)" "$g" 'too small: restored'
}
test_layout_menu_and_switch_command() {
  t_setup; t_board board-2 4; trap t_teardown EXIT
  out=$(MT_DRYRUN=1 S menu layout)
  assert_has "$out" "Banner" banner && assert_has "$out" "Grid" grid && assert_has "$out" "height 14 rows" h14 || return 1
  S layout banner || return 1
  assert_eq "$(S get layout.mode)" banner saved && assert_eq "$(tmux show -v -t board @layout) $(tmux show -v -t board-2 @layout)" "banner banner" 'every board' || return 1
  S height 14 && read _ _ _ h <<< "$(geo $(pid_of DASHBOARD))" && assert_eq "$h" 13 height
}

# a drag of the pop-up starts with a resize-pane: no lock check then (the drag would wait for it); a tile still gets one
test_popup_drag_does_not_wait_for_the_lock() {
  t_env; trap t_teardown EXIT; export BOARD=board; local b APP log=$TMUX_TMPDIR/log; app_copy lock "print -r -- \"\$1\" >> $log"
  ROOT=$APP t_tabs; $APP/tabs.sh view $(pid_of T1); b=$(tmux list-panes -t '=board:' -f '#{pane_floating_flag}' -F '#{pane_id}')
  local w=$(tmux display -p -t $b '#{pane_width}'); : > $log; tmux resize-pane -t $b -x 60; sleep 0.4
  (( $(tmux display -p -t $b '#{pane_width}') < w )) || { print '    the pop-up was not resized'; return 1; }; assert_eq "$(<$log)" '' 'not for the pop-up' || return 1
  tmux resize-pane -t $(pid_of SIDEBAR) -x 28; till 5 '[[ -s $TMUX_TMPDIR/log ]]'; assert_eq "$(<$log)|$(tmux display -p -t $(pid_of SIDEBAR) '#{pane_width}')" 'check|30' 'for a tile, and the bar goes back to its width'
}
