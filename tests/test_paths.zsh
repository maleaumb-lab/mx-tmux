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
test_statusline_shows_the_same_lines_in_every_tab() {
  t_setup; trap t_teardown EXIT
  local want=$'Model x\nContext 40%\nUsage 10%'; print -r -- "$want" > $TMUX_TMPDIR/hud; export MT_HUD_CMD="cat $TMUX_TMPDIR/hud"
  assert_eq "$(echo '{}' | TMUX_PANE=$(pid_of T1) "$ROOT/statusline-tee.sh")" "$want" 'a tab of the board' &&
  assert_eq "$(echo '{}' | env -u TMUX_PANE "$ROOT/statusline-tee.sh")" "$want" 'a session in the background service'
}
