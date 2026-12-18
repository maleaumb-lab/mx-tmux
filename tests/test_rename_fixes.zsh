N() { BOARD=board "$ROOT/name.sh" "$@"; }
busy() { tmux respawn-pane -k -t $1 'sleep 600'; sleep 0.2; }   # shell panes get their status file cleaned by the dashboard
fake_transcript() {
  local t=$TMUX_TMPDIR/t_${1#%}.jsonl; print -r -- "$2" > $t
  print -r -- '{"transcript_path":"'"$t"'"}' > $MT_STATE/${1#%}.status.json
}
# C1
test_rename_click_expands_pane_and_client() {
  t_setup; trap t_teardown EXIT
  local b; for b in MouseDown1Control8 MouseDown1Control9; do
    k=$(tmux list-keys -T root $b)
    assert_has "$k" "run-shell" "$b via run-shell (formats expanded)" && assert_has "$k" "display-popup -c '#{client_name}'" "$b client" || return 1
  done
}
# I1
test_real_claude_argv_keeps_empty_tools() {
  t_setup; trap t_teardown EXIT
  mkdir -p $TMUX_TMPDIR/home/.local/bin
  print -r -- "#!/bin/zsh
for a in \"\$@\"; do print -r -- \"[\$a]\"; done > $TMUX_TMPDIR/argv.txt; print OK Name" > $TMUX_TMPDIR/home/.local/bin/claude; chmod +x $TMUX_TMPDIR/home/.local/bin/claude
  p=$(pid_of T1); busy $p; fake_transcript $p '{"type":"user","message":{"role":"user","content":"hello world task"}}'
  HOME=$TMUX_TMPDIR/home N suggest $p >/dev/null
  assert_has "$(cat $TMUX_TMPDIR/argv.txt)" $'[--tools]\n[]\n[--strict-mcp-config]' empty-tools-arg
}
# I2
test_style_markup_in_name_not_applied() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T1); N set $p 'see #[fg=red,reverse]RED end'
  assert_not_has "$(tmux show -p -v -t $p @name)" '#[' neutralised
}
# I3
test_backslash_board_name_on_dashboard() {
  t_setup; trap t_teardown EXIT
  N set board 'a\cb x\ny'; sleep 2.5
  assert_has "$(tmux capture-pane -p -t $(pid_of DASHBOARD) | sed -n 2p)" 'a∖cb x∖ny' one-line-intact
}
# I4
test_trailing_semicolon_kept() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T1); N set $p 'foo;'
  assert_eq "$(N get $p)" 'foo;' kept
}
# I5
test_empty_transcript_body_not_sent() {
  t_setup; trap t_teardown EXIT
  export MT_CLAUDE_CMD="$TMUX_TMPDIR/fc.sh"; print -r -- $'#!/bin/zsh\ncat >/dev/null; print Hallucinated Name' > $MT_CLAUDE_CMD; chmod +x $MT_CLAUDE_CMD
  p=$(pid_of T1); busy $p; fake_transcript $p '{"type":"system","content":"x"}'
  out=$(N suggest $p); assert_eq $? 3 rc && assert_not_has "$out" Hallucinated not-applied
}
# I6 + Esc
test_box_esc_fast_and_suggest_timeout() {
  t_setup; trap t_teardown EXIT
  grep -q 'set_escdelay' "$ROOT/rename.py" && grep -q 'timeout=' "$ROOT/rename.py" || { print "missing escdelay/timeout"; return 1; }
}
# I7
test_status_right_fits_board_name() {
  t_setup; trap t_teardown EXIT
  (( $(tmux show -v -t board status-right-length) >= 90 )) || { print "status-right-length too small"; return 1; }
}
# ⇱ incident
test_detach_window_uses_same_tmux_server() {
  t_setup; trap t_teardown EXIT
  grep -q 'socket_path' "$ROOT/tabs.sh" || { print "fullwin attaches to the default server"; return 1; }
}
