# Mistral: the chat tab and the helper's command. A stand-in for Mistral's vibe: never the real app or account.
mis_env() {  # after t_env ; $1 = out: not signed in
  export FAKE_VIBE=$TMUX_TMPDIR/vibed MT_MISTRAL_BIN="$ROOT/tests/fake_vibe.py" MISTRAL_API_KEY=never-used
  mkdir -p $FAKE_VIBE; [[ $1 == out ]] || : > $FAKE_VIBE/signed_in
}
wait_for() { local n=$(( $1 * 20 )) i; shift; for (( i = 0; i < n; i++ )); do "$@" >/dev/null 2>&1 && return 0; sleep 0.1; done; return 1; }
shows() { [[ $(tmux capture-pane -p -J -t $1 -S -200) == *"$2"* ]]; }
say() { tmux send-keys -l -t $1 "$2"; tmux send-keys -t $1 Enter; }
field() { sed -n ${1}p $FAKE_VIBE/${3:-requests} | jq -r "$2"; }
argv() { field $1 '.argv | join(" ")' $2; }
is_state() { [[ $(tmux show -pv -t $1 @state 2>/dev/null) == $2 ]]; }
tab() {  # tab <name> <columns> <rows> : the chat alone in a pane, as ▷ starts it (the tag makes it tell the board its state)
  tmux new-session -d -s $1 -x $2 -y $3 "trap : INT; sleep 0.5; MT_LLM_RUN=run1 '$ROOT/mistral.py'; echo ENDED; sleep 60"
  tmux set -p -t $1: @llm_run run1
}

test_mistral_ask_is_locked_to_the_web() {
  t_env; mis_env; trap t_teardown EXIT
  local out a; export VIBE_AUTO_APPROVE=1 VIBE_TOOLS__BASH__PERMISSION=always
  out=$(print 'weather in Rome' | "$ROOT/mistral.py" ask --effort low --model zai-glm-5-3) || return 1
  assert_has "$out" 'MIS(weather in Rome) ' answer && assert_not_has "$out" $'\e' 'no escape codes' && assert_not_has "$out" DRAFT 'no draft' || return 1
  assert_has "$out" 'https://example.com/rome' source && assert_not_has "$out" 'file://' 'only web sources' || return 1
  a=$(argv 1)
  assert_has "$a" '--approval-policy ask --enabled-tools web_search --enabled-tools web_fetch --max-turns' lock || return 1
  assert_eq "$(field 1 '[.argv[] | select(. == "--enabled-tools")] | length')" 2 'no other tool' || return 1
  for x in --auto-approve --yolo --smart-approve --trust --add-dir weather; do assert_not_has "$a" $x "no $x on the command line" || return 1; done
  assert_has "$a" '--thinking low --model zai-glm-5-3' 'effort and model' || return 1
  assert_eq "$(field 1 .key)" null 'an API key is never used' || return 1
  assert_eq "$(field 1 '.env | [.VIBE_AUTO_APPROVE, .VIBE_TOOLS__BASH__PERMISSION] | map(. == null) | all')" true 'settings from outside do not count' || return 1
  assert_eq "$(field 1 '.env | [.VIBE_ENABLE_AUTO_APPROVE, .VIBE_ENABLE_MCP, .VIBE_ENABLE_CONNECTORS, .VIBE_ENABLE_SUBAGENTS, .VIBE_ENABLE_TELEMETRY, .VIBE_SESSION_LOGGING__ENABLED] | unique | join(",")')" false 'all off' || return 1
  assert_eq "$(field 1 .env.VIBE_HOME)" "${MT_STATE:A}/mistral" 'its own settings folder' || return 1
  assert_eq "$(field 1 '.files | length')" 0 'an empty folder' && assert_not_has "$(field 1 .cwd)" "$HOME" 'outside the home folder' || return 1
  assert_eq "$(jq -r .mechanism $MT_STATE/mistral/auth_mechanism.json)" oidc 'the account, not a key'
}

test_mistral_errors_are_plain() {
  t_env; mis_env; trap t_teardown EXIT
  local out x
  for x in 'limit please|allowance is used up' 'endless|ask something narrower' 'offline|not reachable'; do
    out=$("$ROOT/mistral.py" ask ${x%%|*} 2>&1) && return 1
    assert_has "$out" ${x#*|} "$x" && assert_eq "$(print -r -- "$out" | wc -l | tr -d ' ')" 1 'one line' || return 1
  done
  out=$("$ROOT/mistral.py" ask --model nope hi 2>&1) && return 1
  assert_has "$out" 'Available: mistral-large-4-0' 'wrong model' || return 1
  assert_eq "$("$ROOT/mistral.py" status)" 'signed in to Mistral' status && assert_has "$(argv 1 probes)" '--max-tokens 0' 'the check asks no model' || return 1
  rm $FAKE_VIBE/signed_in; out=$("$ROOT/mistral.py" ask hello 2>&1) && return 1
  assert_has "$out" 'not signed in' 'signed out' && assert_not_has "$out" API_KEY 'does not ask for a key' || return 1
  out=$("$ROOT/mistral.py" status 2>&1) && return 1
  assert_has "$out" 'not signed in' 'status, signed out' || return 1
  out=$(MT_MISTRAL_BIN=/nonexistent "$ROOT/mistral.py" ask hello 2>&1) && return 1
  assert_has "$out" 'not set up' 'no app'
}

test_mistral_tab_installs_signs_in_and_chats() {
  t_env; mis_env out; trap t_teardown EXIT
  export MT_MISTRAL_BIN=$TMUX_TMPDIR/vibe MT_MISTRAL_INSTALLER=$TMUX_TMPDIR/inst.sh; local p=chat:
  print -r -- "ln -s '$ROOT/tests/fake_vibe.py' $MT_MISTRAL_BIN; exit 1" > $MT_MISTRAL_INSTALLER   # 1: what the real one says when its folder is not on the PATH
  tab first 90 40; wait_for 8 shows first: 'install it now' || { tmux capture-pane -p -t first:; return 1; }
  tmux send-keys -t first: C-c; wait_for 4 shows first: ENDED || return 1
  [[ ! -e $MT_MISTRAL_BIN ]] || { print 'installed without a yes'; return 1; }
  tab chat 90 40; wait_for 8 shows $p 'install it now' || return 1
  tmux send-keys -t $p Enter; wait_for 8 shows $p 'not an API key' || { tmux capture-pane -p -t $p; return 1; }
  [[ ! -e $FAKE_VIBE/signed_in ]] || return 1
  tmux send-keys -t $p Enter; wait_for 5 test -e $FAKE_VIBE/signed_in || return 1
  sleep 1; say $p 'slow one'; wait_for 3 is_state $p working || { tmux capture-pane -p -t $p; return 1; }
  wait_for 6 is_state $p review && shows $p 'MIS(slow one)' && shows $p "Searching the web: 'rome weather'" || { tmux capture-pane -p -t $p; return 1; }
  say $p 'touch it'; wait_for 5 shows $p 'MIS(touch it)' && wait_for 3 shows $p 'switched off here' || return 1
  assert_has "$(argv 2)" '--resume conv-1' 'follow-up keeps the conversation' && assert_has "$(argv 2)" '--approval-policy ask' 'still locked' || return 1
  assert_eq "$(field 2 .env.VIBE_SESSION_LOGGING__ENABLED)" null 'the tab saves its conversation' || return 1
  wait_for 3 is_state $p review; say $p '/effort high'; sleep 0.3; say $p '/model'; wait_for 4 shows $p 'zai-glm-5-3' || return 1
  say $p '/model nope'; wait_for 4 shows $p 'no model nope' || return 1
  say $p '/model zai-glm-5-3'; wait_for 4 shows $p 'Model zai-glm-5-3' || return 1
  say $p fresh; wait_for 5 shows $p 'MIS(fresh)' || return 1
  assert_not_has "$(argv 3)" '--resume' 'a new conversation' && assert_has "$(argv 3)" '--thinking high --model zai-glm-5-3' 'effort and model' || return 1
  wait_for 3 is_state $p review; say $p '/new'; sleep 0.3; say $p '/usage'; wait_for 3 shows $p 'admin.mistral.ai' || return 1
  say $p '/open'; wait_for 4 shows $p 'FULL VIBE  home=own key=none' || { tmux capture-pane -p -t $p; return 1; }
  say $p 'limit now'; wait_for 4 shows $p 'allowance is used up' && wait_for 3 is_state $p input || return 1
  say $p 'slow two'; wait_for 3 is_state $p working && wait_for 5 eval "[[ \$(wc -l < $FAKE_VIBE/requests) -ge 5 ]]"; sleep 0.8; tmux send-keys -t $p C-c
  wait_for 8 is_state $p ready || { tmux capture-pane -p -t $p; return 1; }
  assert_eq "$(sort -u $FAKE_VIBE/stopped)" 2 'vibe is told to stop' || return 1
  say $p '/quit'; wait_for 4 shows $p ENDED && assert_not_has "$(tmux capture-pane -p -t $p -S -200)" Traceback 'no traceback'
}

test_mistral_start_screen() {
  t_env; mis_env; trap t_teardown EXIT
  tab big 90 40; tab mid 60 22; tab low 60 14
  wait_for 8 shows big: 'How can I help you today?' && wait_for 8 shows mid: Bonjour && wait_for 8 shows low: '▆ Mistral' || return 1
  sleep 1; local s c n
  for s in big:3 mid:2; do   # each colour of the flag fills its share of the rows
    for c in '255;215;0' '255;175;0' '255;130;5' '250;80;15' '225;5;0'; do
      n=$(tmux capture-pane -pe -t ${s%:*}: | grep -c "48;2;${c}m") ; (( n == ${s#*:} )) || { print "$s $c: $n rows"; return 1; }
    done
  done
  assert_not_has "$(tmux capture-pane -pe -t low:)" '48;2;' 'none in a small tab' && assert_not_has "$(tmux capture-pane -p -t low:)" Bonjour 'no greeting either' || return 1
  assert_eq "$(awk 'BEGIN { RS = "" } END { print NR }' "$ROOT/app/logos/mistral_logo.txt")" 3 'three sizes'
}
