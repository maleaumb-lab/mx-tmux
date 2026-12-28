N() { BOARD=board "$ROOT/name.sh" "$@"; }
fake_claude() {  # stand-in for Haiku: records its input, prints $1
  export MT_CLAUDE_CMD="$TMUX_TMPDIR/fake_claude.sh"
  print -r -- "#!/bin/zsh
cat > $TMUX_TMPDIR/claude_input.txt
print -r -- ${(qq)1}" > $MT_CLAUDE_CMD; chmod +x $MT_CLAUDE_CMD
}
fake_transcript() {  # fake_transcript <pane> <first user msg> : writes a transcript + status file for the pane
  tmux respawn-pane -k -t $1 'sleep 600'; sleep 0.2   # busy: the dashboard cleans status files of idle shells
  local t=$TMUX_TMPDIR/t_${1#%}.jsonl
  print -r -- '{"type":"user","message":{"role":"user","content":"'"$2"'"}}' > $t
  print -r -- '{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"Sure, I will clean the leads table."}]}}' >> $t
  print -r -- '{"transcript_path":"'"$t"'"}' > $MT_STATE/${1#%}.status.json
}
test_suggest_uses_transcript() {
  t_setup; trap t_teardown EXIT; fake_claude "CRM Lead Cleanup"
  p=$(pid_of T1); fake_transcript $p "Please deduplicate the CRM leads before the Q4 campaign"
  out=$(N suggest $p); rc=$?
  assert_eq $rc 0 rc && assert_eq "$out" "CRM Lead Cleanup" answer &&
  assert_has "$(cat $TMUX_TMPDIR/claude_input.txt)" "deduplicate the CRM leads" got-transcript
}
test_suggest_sanitises() {
  t_setup; trap t_teardown EXIT
  fake_claude $'Title: "CRM Import Pipeline Fix For Q4 Outreach Leads"\nextra line'
  p=$(pid_of T1); fake_transcript $p "x"
  out=$(N suggest $p)
  assert_not_has "$out" '"' no-quotes && assert_not_has "$out" "Title" no-prefix && assert_not_has "$out" "extra" one-line &&
  (( ${#out} <= 32 )) || { print "too long: $out"; return 1; }
}
test_suggest_no_transcript() {
  t_setup; trap t_teardown EXIT; fake_claude "X"
  out=$(N suggest $(pid_of T2)); rc=$?
  assert_eq $rc 3 rc && assert_has "$out" "No Claude conversation" message
}
test_suggest_board_combines_tabs() {
  t_setup; trap t_teardown EXIT; fake_claude "Q4 Sales Push"
  fake_transcript $(pid_of T1) "Write the cold email sequence"; fake_transcript $(pid_of T3) "Fix the CRM import bug"
  out=$(N suggest board)
  i=$(cat $TMUX_TMPDIR/claude_input.txt)
  assert_eq "$out" "Q4 Sales Push" answer && assert_has "$i" "cold email sequence" tab1 && assert_has "$i" "CRM import bug" tab3
}
test_box_star_applies_suggestion() {
  t_setup; trap t_teardown EXIT; fake_claude "Lead Cleanup"
  p=$(pid_of T1); fake_transcript $p "clean leads"
  b=$(tmux new-window -d -t board -P -F '#{pane_id}' "BOARD=board MT_STATE=$MT_STATE MT_CLAUDE_CMD=$MT_CLAUDE_CMD ESCDELAY=25 /usr/bin/python3 '$ROOT/rename.py' $p; sleep 1"); till 5 '[[ $(tmux capture-pane -p -t $b) == *✳* ]]'
  tmux send-keys -t $b Tab; till 5 '[[ -n $(tmux show -p -v -t $p @name) ]]'
  assert_eq "$(tmux show -p -v -t $p @name)" "Lead Cleanup" applied-at-once
}
