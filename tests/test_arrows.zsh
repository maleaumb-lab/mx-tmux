geo() { tmux display -p -t $1 '#{pane_left} #{pane_top} #{pane_width} #{pane_height}'; }
MV() { BOARD=board "$ROOT/move.sh" "$@" >/dev/null 2>&1; }
test_up_arrow_swaps_with_tab_above() {
  t_setup; trap t_teardown EXIT
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null
  a=$(pid_of T1); b=$(pid_of T5); ga=$(geo $a); tmux select-pane -t $(pid_of T3)
  MV U $b
  assert_eq "$(geo $b)" "$ga" moved-up
}
test_arrow_never_moves_dashboard() {
  t_setup; trap t_teardown EXIT
  t2=$(pid_of T2); g=$(geo $t2); dg=$(geo $(pid_of DASHBOARD))
  MV D $t2
  assert_eq "$(geo $t2)" "$g" t2-stays && assert_eq "$(geo $(pid_of DASHBOARD))" "$dg" dash-stays
}
test_arrow_at_edge_noop() {
  t_setup; trap t_teardown EXIT
  a=$(pid_of T1); g=$(geo $a); MV U $a
  assert_eq "$(geo $a)" "$g" edge
}
test_button_order() {
  t_setup; trap t_teardown EXIT
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null   # T1 becomes closable, so ✕ shows
  f=$(tmux display -p -t $(pid_of T1) '#{E:pane-border-format}')   # a tab's own rendered bar
  local prev=0 sym i
  for sym in '◉' '⌃' '⌄' '✎' ' + ' '⇱' '✕'; do
    i=${f[(i)$sym]}; (( i <= $#f )) || { print "missing $sym"; return 1; }
    (( i > prev )) || { print "$sym out of order"; return 1; }; prev=$i
  done
}
test_arrow_bindings_silent() {
  t_setup; trap t_teardown EXIT
  assert_has "$(tmux list-keys -T root MouseDown1Control6)" "|| true" up && assert_has "$(tmux list-keys -T root MouseDown1Control7)" "|| true" down
}
