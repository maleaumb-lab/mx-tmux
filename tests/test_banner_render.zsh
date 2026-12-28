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
test_banner_shows_the_panels_and_only_what_waits_for_a_click() {   # tabs, usage and machine are in the boards bar
  banner_board 150 4; trap t_teardown EXIT
  local l p=$(pid_of T1) c=$(dash TODAY)
  assert_has "$c" "TODAY" panels && assert_not_has "$c" "Usage" no-usage && assert_not_has "$c" "CONTROL BOARD" no-tab-list && assert_not_has "$c" "T1" no-tabs && assert_not_has "$c" "│" 'one column' || return 1
  while IFS= read -r l; do (( ${#l} <= 119 )) || { print "line too long: ${#l}"; return 1; }; done <<< "$c"
  tmux respawn-pane -k -t $p 'sleep 600'; tmux set -p -t $p @llm claude \; set -p -t $p @state input
  print -r -- "input|$(date +%s)|permission" > $MT_STATE/${p#%}; print -r -- $'i1\tpermission\tgit push origin main\tx' > $MT_STATE/${p#%}.last
  c=$(dash '✓ allow')
  assert_has "$c" "T1  ✓ allow  git push origin main" button && assert_has "$c" "│" 'the panels beside it' && assert_has "$c" "TODAY" panels
}
