S() { "$ROOT/settings.sh" "$@"; }
stub_crm() {  # fixed compact CRM output, no real CRM involved
  export MT_CRM_CMD=$TMUX_TMPDIR/crm_stub.sh
  print -r -- $'#!/bin/zsh\nprint " TODAY"\nprint " Calls   5/20  25%"\nprint " Emails    13/30  43%"\nprint " Sig·A    0/10   0%"\nprint " Sig·B   0/10   0%"\nprint " WEEK LI 26/100 · Mail 26/180 · CIM 1/50 · Auto 0/50 · and a long tail to force truncation in narrow windows"\nprint " NEEDS YOU 4"\nprint " COST November 23.95 €"' > $MT_CRM_CMD
  chmod +x $MT_CRM_CMD
}
banner_board() {  # banner_board <width> <terminals>
  t_env; stub_crm; S set layout.mode '"banner"'
  BOARD=board BOARD_BG=1 BOARD_W=$1 BOARD_H=61 BOARD_DIR=/tmp "$ROOT/board.sh" ${2:-4} >/dev/null 2>&1
}
test_three_sections_present() {
  banner_board 202 4; trap t_teardown EXIT
  top=$(dash TODAY | head -3)
  assert_has "$top" "Usage" usage && assert_has "$top" "CONTROL BOARD" board && assert_has "$top" "TODAY" crm &&
  assert_eq "$(cat $MT_STATE/usage.bar 2>/dev/null)" "" "the usage is here, so not in the boards bar too"
}
test_eight_terminals_fit() {
  t_env; stub_crm; S set layout.mode '"banner"'; S set layout.banner_height 10
  BOARD=board BOARD_BG=1 BOARD_W=202 BOARD_H=61 BOARD_DIR=/tmp "$ROOT/board.sh" 8 >/dev/null 2>&1; trap t_teardown EXIT
  c=$(dash " T8 "); local i; for i in {1..8}; do assert_has "$c" " T$i " "T$i visible" || return 1; done
}
test_narrow_window_crm_truncates_first() {
  banner_board 150 4; trap t_teardown EXIT
  c=$(dash "T4 ○ shell")
  assert_has "$c" "T4 ○ shell" board-line-intact &&
  assert_not_has "$c" "force truncation in narrow windows" crm-cut || return 1
  local l; while IFS= read -r l; do (( ${#l} <= 150 )) || { print "line too long: ${#l}"; return 1; }; done <<< "$c"
}
test_grid_mode_unchanged() {
  t_setup; trap t_teardown EXIT
  c=$(dash 'CONTROL BOARD'); assert_has "$c" "CONTROL BOARD" board && assert_not_has "$c" "TODAY" no-crm-in-grid
}
