llm_option() { tmux show -pv -t "$1" "$2" 2>/dev/null; }
codex_event() { print -r -- "$2" | TMUX_PANE=$1 MT_LLM_RUN=test-run "$ROOT/codex-hook.py"; }

test_codex_hook_states() {
  t_tabs; trap t_teardown EXIT
  local pane=$(pid_of T1) file
  file=$MT_STATE/${pane#%}
  tmux respawn-pane -kt "$pane" 'sleep 30'
  tmux set -p -t "$pane" @llm codex \; set -p -t "$pane" @llm_run test-run
  codex_event "$pane" '{"hook_event_name":"SessionStart","source":"startup"}'
  assert_eq "$(llm_option "$pane" @state)" ready start || return 1
  codex_event "$pane" '{"hook_event_name":"UserPromptSubmit"}'
  assert_eq "$(llm_option "$pane" @state)" working prompt || return 1
  codex_event "$pane" '{"hook_event_name":"PermissionRequest","tool_name":"Bash"}'
  assert_eq "$(llm_option "$pane" @state)" input approval || return 1
  assert_has "$(<"$file")" '|permission' 'approval note' || return 1
  tmux set -p -t "$pane" @ack 1
  codex_event "$pane" '{"hook_event_name":"PermissionRequest","tool_name":"Bash"}'
  assert_eq "$(llm_option "$pane" @ack)" 1 'keeps acknowledgement' || return 1
  codex_event "$pane" '{"hook_event_name":"PostToolUse","tool_name":"apply_patch"}'
  codex_event "$pane" '{"hook_event_name":"Stop","last_assistant_message":"Review this?"}' >/dev/null
  assert_has "$(<"$file")" '|deliverable' 'edit takes precedence' || return 1
  codex_event "$pane" '{"hook_event_name":"UserPromptSubmit"}'
  codex_event "$pane" '{"hook_event_name":"Stop","last_assistant_message":"Which tab?"}' >/dev/null
  assert_eq "$(llm_option "$pane" @state)" input question || return 1
  codex_event "$pane" '{"hook_event_name":"Interrupt"}'
  assert_eq "$(llm_option "$pane" @state)" ready interrupt || return 1
  tmux set -p -t "$pane" @llm_run newer-launch
  codex_event "$pane" '{"hook_event_name":"SessionEnd"}'
  assert_eq "$(llm_option "$pane" @state)" ready 'ignores stale hook' || return 1
  tmux set -p -t "$pane" @llm_run test-run
  codex_event "$pane" '{"hook_event_name":"SessionStart","session_id":"current"}'
  codex_event "$pane" '{"hook_event_name":"SessionEnd","session_id":"previous"}'
  assert_eq "$(llm_option "$pane" @state)" ready 'ignores a previous thread' || return 1
  codex_event "$pane" '{"hook_event_name":"SessionEnd","session_id":"current"}'
  assert_eq "$(llm_option "$pane" @state)" '' end && [[ ! -e $file ]]
}

# Claude shortens a long conversation in the middle of an answer and says "session started" again: the tab keeps its status
test_claude_compaction_keeps_the_status() {
  t_tabs; trap t_teardown EXIT
  local p=$(pid_of T1) st
  claude_event() { print -r -- "$2" | TMUX_PANE=$p "$ROOT/state-hook.py" $1; llm_option $p @state; }
  assert_eq "$(claude_event SessionStart '{"source":"startup"}')" ready 'a new session' &&
  assert_eq "$(claude_event UserPromptSubmit '{}')" working prompt &&
  assert_eq "$(claude_event SessionStart '{"source":"compact"}')" working 'compacted: still at work' || return 1
  st=$(claude_event Stop '{"last_assistant_message":"Done."}'); assert_eq "$st" review done &&
  assert_eq "$(claude_event SessionStart '{"source":"compact"}')" review 'compacted later: still to review' &&
  assert_eq "$(claude_event SessionStart '{"source":"clear"}')" ready 'cleared: a new one'
}

stub_llms() {
  export MT_CODEX_BIN=$TMUX_TMPDIR/codex-stub MT_CLAUDE_BIN=$TMUX_TMPDIR/claude-stub
  cat > "$MT_CODEX_BIN" <<'STUB'
#!/bin/zsh
[[ $1 == --help ]] && { print -- --no-daemon; exit; }
printf '%s\n' "$@" > "$MT_STATE/${TMUX_PANE#%}.argv"
while read -r line; do [[ $line == quit ]] && break; done
STUB
  cp "$MT_CODEX_BIN" "$MT_CLAUDE_BIN"
  chmod +x "$MT_CODEX_BIN" "$MT_CLAUDE_BIN"
}
wait_llm() {
  local pane=$1 expected=$2
  till 10 '[[ $(llm_option "$pane" @llm) == $expected ]]'      # a busy Mac takes a while to start one
  assert_eq "$(llm_option "$pane" @llm)" "$expected" provider
}

test_codex_launch_busy_guard_and_return_to_shell() {
  t_env; trap t_teardown EXIT
  stub_llms; t_board
  local pane=$(pid_of T1) dash=$(pid_of DASHBOARD) geom
  geom=$(tmux display -p -t "$dash" '#{pane_left}:#{pane_top}:#{pane_width}:#{pane_height}')
  assert_has "$(tmux list-keys -T root MouseDown1Control0)" 'llm.sh' menu || return 1
  "$ROOT/llm.sh" start "$pane" codex && wait_llm "$pane" codex || return 1
  till 10 '[[ -s "$MT_STATE/${pane#%}.argv" ]]'
  if [[ ! -f "$MT_STATE/${pane#%}.argv" ]]; then
    tmux capture-pane -p -t "$pane"
    return 1
  fi
  assert_has "$(<"$MT_STATE/${pane#%}.argv")" 'hooks.PermissionRequest' 'passes hook config' || return 1
  if "$ROOT/llm.sh" start "$pane" shell; then print 'replaced a busy tab'; return 1; fi
  assert_eq "$(llm_option "$pane" @llm)" codex 'busy tab survives' || return 1
  tmux send-keys -lt "$pane" quit; tmux send-keys -t "$pane" Enter
  wait_llm "$pane" shell || return 1
  assert_eq "$(llm_option "$pane" @llm_run)" '' 'clears launch marker' &&
    assert_eq "$(tmux display -p -t "$dash" '#{pane_left}:#{pane_top}:#{pane_width}:#{pane_height}')" "$geom" 'dashboard position'
}

# a Codex typed by hand goes the same way as one started by ▷ (shell.zsh); everything that is not a conversation is left alone
test_codex_typed_by_hand() {
  t_env; trap t_teardown EXIT
  stub_llms; t_tabs
  local p=$(pid_of T1) got
  got=$MT_STATE/${p#%}.argv
  tmux send-keys -t $p "export MT_CODEX_BIN=${(q)MT_CODEX_BIN} MT_STATE=${(q)MT_STATE}; source ${(q)ROOT}/shell.zsh; codex exec hello" Enter
  till 10 '[[ -s $got ]]'; assert_eq "$(<$got)" $'exec\nhello' 'codex exec: untouched' && assert_eq "$(llm_option $p @llm_run)" '' 'and not a conversation' || return 1
  rm -f $got; tmux send-keys -t $p quit Enter; sleep 0.3; tmux send-keys -t $p "codex resume 'my chat'" Enter
  wait_llm $p codex || return 1; till 10 '[[ -s $got ]]'
  assert_has "$(<$got)" 'hooks.Stop=' 'hooks connected' && assert_has "$(<$got)" --no-daemon 'its own process: a shared one does not know the tab' &&
  assert_eq "$(tail -2 $got)" $'resume\nmy chat' 'its arguments arrive' && assert_eq "$(llm_option $p @state)" ready 'has a status' || return 1
  tmux send-keys -t $p quit Enter; wait_llm $p shell && assert_eq "$(llm_option $p @llm_run)" '' 'over: a shell again'
}

test_llm_defaults_for_grid_and_banner_add() {
  t_env; trap t_teardown EXIT
  stub_llms; t_board
  "$ROOT/settings.sh" llm claude && BOARD=board "$ROOT/board.sh" add || return 1
  wait_llm "$(pid_of T5)" claude || return 1
  "$ROOT/layout.sh" to banner board && "$ROOT/settings.sh" llm codex &&
    BOARD=board "$ROOT/board.sh" add || return 1
  wait_llm "$(tmux display -p -t board '#{pane_id}')" codex || return 1
  assert_eq "$("$ROOT/settings.sh" resolve | jq -r '.llm.default')" codex 'settings picker value'
}

test_codex_dashboard_usage_and_context() {
  t_setup; trap t_teardown EXIT
  local pane=$(pid_of T1) reset=$(( $(date +%s) + 3600 )) out
  tmux respawn-pane -kt "$pane" 'sleep 30'
  tmux set -p -t "$pane" @llm codex \; set -p -t "$pane" @llm_run test-run
  cat > "$MT_STATE/rollout.jsonl" <<JSON
{"timestamp":"2026-11-29T10:00:00Z","type":"event_msg","payload":{"type":"token_count","info":{"model_context_window":1000,"last_token_usage":{"total_tokens":200}},"rate_limits":{"limit_id":"codex","primary":{"window_minutes":300,"used_percent":42,"resets_at":$reset},"secondary":{"window_minutes":10080,"used_percent":75,"resets_at":1}}}}
{"timestamp":"2026-11-29T10:00:01Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"model-specific","primary":{"window_minutes":300,"used_percent":99,"resets_at":$reset}}}}
JSON
  codex_event "$pane" "$(jq -nc --arg f "$MT_STATE/rollout.jsonl" '{hook_event_name:"Stop",last_assistant_message:"Done.",transcript_path:$f}')" >/dev/null
  out=$(dash 'Codex 5h    █')
  assert_has "$out" 'T1 Codex' provider &&
    assert_has "$out" 'ctx 20%' context &&
    assert_has "$out" ' 42% (resets in ' 'codex gauge with its reset time' && assert_has "$out" 'Codex week  n/a' 'no weekly figure: n/a' &&
    assert_eq "$(print -r -- "$out" | grep -c 'Codex 5h    █')" 1 'a bar like Claude'
}

# the limits of the Codex account are in the bar without any Codex tab, as long as somebody is signed in
test_codex_usage_without_a_codex_tab() {
  t_env; export MT_USAGE_BIN=$TMUX_TMPDIR/codex-account MT_USAGE_EVERY=1
  cat > $MT_USAGE_BIN <<'STUB'
#!/bin/zsh
if [[ $1 == login ]]; then [[ -e ${0:h}/out ]] && { print -u2 "Not logged in"; exit 1; }; print "Logged in using ChatGPT"; exit; fi
r=$(( $(date +%s) + 7230 ))
while read -r line; do case $line in
  *initialize\"*) print '{"id":1,"result":{}}' ;;
  *rateLimits*) print '{"id":2,"result":{"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":15,"windowDurationMins":300,"resetsAt":'$r'},"secondary":{"usedPercent":17,"windowDurationMins":10080,"resetsAt":'$r'}}}}}' ;;
esac; done
STUB
  chmod +x $MT_USAGE_BIN; t_board board 4; trap t_teardown EXIT
  local u=$MT_STATE/usage.bar
  till 15 'grep -q "Codex week|17" $u 2>/dev/null'; assert_has "$(<$u)" 'lim|Codex 5h|15|' 'five hours' && assert_has "$(<$u)" 'lim|Codex week|17|' week || return 1
  : > $TMUX_TMPDIR/out; till 15 '! grep -q Codex $u'; assert_not_has "$(<$u)" Codex 'signed out: gone'
}

test_title_menu_click_targets_clicked_pane() {
  t_env; trap t_teardown EXIT
  stub_llms; t_board
  local pane=$(pid_of T3) x y
  # Give the test a fixed click position inside range 0.
  tmux set -t board pane-border-format '#[range=control|0]Launch here#[norange]'
  read -r x y <<< "$(tmux display -p -t "$pane" '#{pane_left} #{pane_top}')"
  /usr/bin/python3 -I - "$ROOT/tests" "$(( x + 5 ))" "$(( y - 1 ))" <<'PYTHON' || return 1
import sys; sys.path.insert(0, sys.argv[1]); from client import Client
with Client(rows=61) as window:
    window.wait_output("Launch here")
    window.click(int(sys.argv[2]), int(sys.argv[3]))
    window.wait_output("Start in tab")
    window.send("x", 0.3)
PYTHON
  wait_llm "$pane" codex &&
    assert_eq "$(llm_option "$(pid_of T1)" @llm)" shell 'left tab stays a shell'
}

test_start_button_only_where_a_shell_prompt_waits() {
  t_tabs; trap t_teardown EXIT
  local pane=$(pid_of T1)
  assert_has "$(tmux display -p -t $pane '#{T:pane-border-format}')" "▷" 'shell: button' || return 1
  tmux respawn-pane -kt "$pane" 'sleep 30'; till 5 '[[ $(tmux display -p -t $pane "#{pane_current_command}") == sleep ]]'
  assert_not_has "$(tmux display -p -t $pane '#{T:pane-border-format}')" "▷" 'busy tab: no button'
}

test_claude_typed_by_hand_is_tagged_claude() {
  t_tabs; trap t_teardown EXIT
  local pane=$(pid_of T1)
  print '{}' | TMUX_PANE=$pane "$ROOT/state-hook.py" SessionStart
  assert_eq "$(llm_option "$pane" @llm)" claude start || return 1
  print '{}' | TMUX_PANE=$pane "$ROOT/state-hook.py" SessionEnd
  assert_eq "$(llm_option "$pane" @llm)" shell end
}

test_dictate_button_presses_the_shortcut() {
  t_tabs; trap t_teardown EXIT
  assert_has "$(tmux show -v -t board status-right)" "range=user|mic" 'button in the status bar' || return 1
  assert_has "$(tmux list-keys -T root)" "mic.sh" 'click bound' || return 1
  assert_eq "$(MT_DRYRUN=1 "$ROOT/mic.sh")" 'tell application "System Events" to key code 54' 'default: right command' || return 1
  assert_eq "$(MT_DRYRUN=1 MT_MIC_SHORTCUT=option+q "$ROOT/mic.sh")" 'tell application "System Events" to keystroke "q" using {option down}' combo || return 1
  assert_eq "$(MT_DRYRUN=1 MT_MIC_SHORTCUT=f6 "$ROOT/mic.sh")" 'tell application "System Events" to key code 97' 'function key' || return 1
  MT_MIC_SHORTCUT=hyper+q MT_DRYRUN=1 "$ROOT/mic.sh" 2>/dev/null && return 1; return 0
}
