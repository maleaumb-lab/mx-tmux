N() { BOARD=board "$ROOT/name.sh" "$@"; }
busy() { tmux respawn-pane -k -t $1 'sleep 600'; sleep 0.2; }   # shell panes get their status file cleaned by the dashboard
fake_transcript() {
  local t=$TMUX_TMPDIR/t_${1#%}.jsonl; print -r -- "$2" > $t
  print -r -- '{"transcript_path":"'"$t"'"}' > $MT_STATE/${1#%}.status.json
}
# C1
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
# I3
test_backslash_board_name_on_dashboard() {
  t_setup; trap t_teardown EXIT
  N set board 'a\cb x\ny'
  assert_has "$(dash 'x∖ny' | sed -n 2p)" 'a∖cb x∖ny' one-line-intact
}
# I4
# I5
test_empty_transcript_body_not_sent() {
  t_setup; trap t_teardown EXIT
  export MT_CLAUDE_CMD="$TMUX_TMPDIR/fc.sh"; print -r -- $'#!/bin/zsh\ncat >/dev/null; print Hallucinated Name' > $MT_CLAUDE_CMD; chmod +x $MT_CLAUDE_CMD
  p=$(pid_of T1); busy $p; fake_transcript $p '{"type":"system","content":"x"}'
  out=$(N suggest $p); assert_eq $? 3 rc && assert_not_has "$out" Hallucinated not-applied
}
# I6 + Esc
# I7
# ⇱ incident
