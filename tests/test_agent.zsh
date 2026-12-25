# agent.py: hand a task to the other model, bring the answer back. Stub CLIs, isolated tmux server.
agent() { /usr/bin/python3 -I "$ROOT/agent.py" "$@"; }
stub_agents() {  # stub_agents [exit code]
  export MT_CODEX_BIN=$TMUX_TMPDIR/codex-stub MT_CLAUDE_BIN=$TMUX_TMPDIR/claude-stub
  cat > "$MT_CLAUDE_BIN" <<STUB
#!/bin/zsh
printf '%s\n' "\$@" > "\$MT_STATE/claude.argv"; print -r -- "\${TMUX_PANE:-none}" > "\$MT_STATE/claude.pane"
cat > "\$MT_STATE/claude.stdin"; print "ANSWER-42 from claude"; exit ${1:-0}
STUB
  cat > "$MT_CODEX_BIN" <<STUB
#!/bin/zsh
printf '%s\n' "\$@" > "\$MT_STATE/codex.argv"; cat > "\$MT_STATE/codex.stdin"
print "noisy progress line"
while (( \$# )); do [[ \$1 == -o ]] && { print "ANSWER-7 from codex" > "\$2"; break; }; shift; done
exit ${1:-0}
STUB
  chmod +x "$MT_CODEX_BIN" "$MT_CLAUDE_BIN"
}

test_claude_helper_returns_its_answer() {
  t_env; trap t_teardown EXIT; stub_agents
  local out; out=$(agent run claude --dir /tmp --name demo "Count the files. In the end notify me.") || return 1
  assert_has "$out" "ANSWER-42 from claude" answer || return 1
  assert_has "$(<$MT_STATE/claude.argv)" "auto" 'default mode = automatic review' || return 1
  assert_has "$(<$MT_STATE/claude.stdin)" "In the end notify me." 'brief passed whole' || return 1
  assert_has "$(<$MT_STATE/claude.stdin)" "including every closing step" 'guidance rule' || return 1
  assert_eq "$(<$MT_STATE/claude.pane)" none 'helper never sees the caller tab' || return 1
  assert_has "$(agent list)" "done" list
}

test_codex_helper_answer_is_its_last_message() {
  t_env; trap t_teardown EXIT; stub_agents
  local out; out=$(print "Review this plan." | agent run codex --mode read --dir /tmp) || return 1
  assert_has "$out" "ANSWER-7 from codex" answer || return 1
  assert_not_has "$out" "noisy progress" 'only the final message' || return 1
  assert_has "$(<$MT_STATE/codex.argv)" "read-only" 'read mode' || return 1
  assert_has "$(<$MT_STATE/codex.stdin)" "Review this plan." 'brief from stdin'
}

test_failed_helper_reports_failure() {
  t_env; trap t_teardown EXIT; stub_agents 3
  local out rc; out=$(agent run claude --dir /tmp "do it"); rc=$?
  assert_eq $rc 1 'exit code' || return 1
  assert_has "$out" "status: failed" 'says so'
}

test_bad_input_is_refused() {
  t_env; trap t_teardown EXIT; stub_agents
  agent run claude --dir /nonexistent-dir "x" 2>/dev/null && return 1
  agent run claude --mode wild "x" 2>/dev/null && return 1
  agent run nosuchmodel "x" 2>/dev/null && return 1
  MT_AGENT_DEPTH=3 agent run claude --dir /tmp "x" 2>/dev/null && return 1
  return 0
}

test_bg_answer_is_typed_into_the_asking_tab_when_idle() {
  t_setup; trap t_teardown EXIT; stub_agents
  local pane=$(pid_of T1) got=$TMUX_TMPDIR/typed out i
  tmux respawn-pane -kt "$pane" "cat > $got"      # stands in for the agent that asked
  tmux set -p -t "$pane" @llm codex \; set -p -t "$pane" @state working
  print "working|0|" > $MT_STATE/${pane#%}
  out=$(TMUX_PANE=$pane agent run claude --bg --dir /tmp --name sub "do the thing") || return 1
  assert_has "$out" "started in the background" 'returns at once' || return 1
  for i in {1..40}; do [[ $(agent list) == *done* ]] && break; sleep 0.1; done
  sleep 2.5
  assert_not_has "$(<$got)" "ANSWER-42" 'waits while the tab works' || return 1
  tmux set -p -t "$pane" @state review; print "review|0|answer" > $MT_STATE/${pane#%}
  for i in {1..60}; do [[ $(<$got) == *"end of helper answer"* ]] && break; sleep 0.1; done
  assert_has "$(<$got)" "ANSWER-42 from claude" 'answer typed in' || return 1
  assert_has "$(<$got)" "Claude helper" 'says who answered' || return 1
  assert_eq "$(tmux show -pv -t "$pane" @state)" review 'helper never changed the tab state'
}

test_bg_never_types_into_a_permission_prompt_or_a_shell() {
  t_setup; trap t_teardown EXIT; stub_agents
  local pane=$(pid_of T1) got=$TMUX_TMPDIR/typed i
  tmux respawn-pane -kt "$pane" "cat > $got"
  tmux set -p -t "$pane" @state input; print "input|0|permission" > $MT_STATE/${pane#%}
  TMUX_PANE=$pane agent run claude --bg --dir /tmp "x" >/dev/null || return 1
  for i in {1..40}; do [[ $(agent list) == *done* ]] && break; sleep 0.1; done
  sleep 2.5
  assert_not_has "$(<$got)" "ANSWER-42" 'permission prompt left alone'
}

test_dashboard_shows_running_helpers() {
  t_env; trap t_teardown EXIT; stub_agents
  cat > "$MT_CLAUDE_BIN" <<'STUB'
#!/bin/zsh
cat >/dev/null; sleep 20
STUB
  local id out; out=$(agent run claude --bg --dir /tmp --name "long job" "x"); id=${${out#*helper }%% *}
  sleep 0.5
  assert_has "$(agent rows)" "Claude helper" row || return 1
  assert_has "$(agent rows)" "working" state || return 1
  agent stop $id >/dev/null
  assert_has "$(agent list)" "stopped" stop
}
