MV() { BOARD=board "$ROOT/move.sh" "$@" >/dev/null 2>&1; }
test_arrows_move_a_tab_but_never_the_dashboard() {
  t_tabs; trap t_teardown EXIT
  local a=$(pid_of T1) b t2=$(pid_of T2) d=$(pid_of DASHBOARD) g dg
  g=$(geo $a); MV U $a; assert_eq "$(geo $a)" "$g" 'at the edge: nothing' || return 1
  g=$(geo $t2); dg=$(geo $d); MV D $t2; assert_eq "$(geo $t2)|$(geo $d)" "$g|$dg" 'not into the dashboard' || return 1
  BOARD=board "$ROOT/tabs.sh" add $a >/dev/null
  a=$(pid_of T1); b=$(pid_of T5); g=$(geo $a); tmux select-pane -t $(pid_of T3)
  MV U $b; assert_eq "$(geo $b)" "$g" 'swapped with the tab above'
}
