test_state_hook_writes_mt_state() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T1)
  echo '{"tool_name":"AskUserQuestion"}' | TMUX_PANE=$p python3 "$ROOT/state-hook.py" PreToolUse
  [[ -f $MT_STATE/${p#%} ]] || { print "state not written to MT_STATE"; return 1; }
  assert_eq "$(tmux show -p -v -t $p @state)" input state-option
}
test_statusline_writes_mt_state() {
  t_env; trap t_teardown EXIT
  echo '{"rate_limits":{"five_hour":{"used_percentage":1}}}' | TMUX_PANE=%77 MT_HUD_CMD=cat "$ROOT/statusline-tee.sh" >/dev/null
  [[ -f $MT_STATE/usage.json && -f $MT_STATE/77.status.json ]] || { print "status files not in MT_STATE"; return 1; }
}
test_board_builds_isolated() {
  t_setup; trap t_teardown EXIT
  assert_eq "$(tmux list-panes -t board -F '#{@label}' | sort | tr '\n' ' ')" "DASHBOARD SIDEBAR T1 T2 T3 T4 " labels
}
test_statusline_keeps_context_per_tab() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T1)
  printf 'Model x\nContext 40%%\nUsage 10%%\nWeekly 5%%\n' > $TMUX_TMPDIR/hud
  out=$(echo '{}' | TMUX_PANE=$p MT_HUD_CMD="cat $TMUX_TMPDIR/hud" "$ROOT/statusline-tee.sh")
  assert_has "$out" "Context 40%" context-kept || return 1
  assert_not_has "$out" "Usage" usage-hidden || return 1
  assert_not_has "$out" "Weekly" weekly-hidden
}
