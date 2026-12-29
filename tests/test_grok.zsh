# Grok: the chat tab and the questions of a helper. A stand-in for xAI's grok: never the real app or account.
grok_env() {  # after t_env ; $1 = out: not signed in
  export FAKE_GROK=$TMUX_TMPDIR/grokd MT_GROK_BIN="$ROOT/tests/fake_grok.py" TMPDIR=$TMUX_TMPDIR
  mkdir -p $FAKE_GROK; [[ $1 == out ]] || : > $FAKE_GROK/signed_in
}
wait_for() { local n=$(( $1 * 20 )) i; shift; for (( i = 0; i < n; i++ )); do "$@" >/dev/null 2>&1 && return 0; sleep 0.1; done; return 1; }
shows() { [[ $(tmux capture-pane -p -J -t $1 -S -200) == *"$2"* ]]; }
gone() { ! tmux has-session -t "=$1" 2>/dev/null; }
say() { tmux send-keys -l -t $1 "$2"; tmux send-keys -t $1 Enter; }
req() { sed -n ${1}p $FAKE_GROK/requests | jq -r "$2"; }
argv() { req $1 '.argv | join(" ")'; }

test_grok_ask_is_locked_to_the_web() {
  t_env; grok_env; trap t_teardown EXIT
  export XAI_API_KEY=paid GROK_CODE_XAI_API_KEY=paid CURSOR_API_KEY=paid GROK_MODELS_BASE_URL=http://elsewhere
  local out x
  out=$(print 'weather in Rome' | "$ROOT/grok.py" ask --effort low) || return 1
  assert_has "$out" 'GROK(weather in Rome) ' answer && assert_not_has "$out" $'\e' 'no escape codes' && assert_not_has "$out" thinking 'no thoughts' || return 1
  assert_has "$(argv 1)" '--tools web_search,web_fetch,XSearch --disallowed-tools CallMcpTool,GetMcpTools,ListMcpResources,FetchMcpResource' 'web tools only' || return 1
  assert_has "$(argv 1)" '--permission-mode dontAsk' 'nothing without a rule' || return 1
  for x in Bash Read Edit Write Grep MCPTool; do assert_has "$(argv 1)" "--deny $x" "denies $x" || return 1; done
  assert_not_has "$(argv 1)" 'always-approve' 'never approves by itself' && assert_not_has "$(argv 1)" yolo 'never approves by itself' || return 1
  assert_has "$(argv 1)" '--effort low' effort && assert_not_has "$(argv 1)" weather 'the question is not on the command line' || return 1
  assert_eq "$(req 1 '[.env | keys[] | select(test("^(XAI_|CURSOR_)|API_KEY|BASE_URL"))] | length')" 0 'no API key, no other server' || return 1
  for x in CLAUDE_MCPS CLAUDE_HOOKS CLAUDE_AGENTS CLAUDE_RULES CLAUDE_SKILLS CURSOR_MCPS CURSOR_HOOKS; do
    assert_eq "$(req 1 ".env.GROK_${x}_ENABLED")" 0 "leaves $x alone" || return 1
  done
  assert_eq "$(req 1 '.env.GROK_CONFIG | fromjson | .models.allowed_models | join(" ")')" '*grok* *composer*' 'only models the plan covers' || return 1
  assert_eq "$(ls -A "$(req 1 .cwd)")" '' 'an empty folder' && assert_not_has "$(req 1 .cwd)" "$ROOT" 'outside the project'
}

test_grok_questions_stay_questions() {
  t_env; grok_env; trap t_teardown EXIT
  "$ROOT/grok.py" ask '/always-approve' >/dev/null && assert_eq "$(req 1 .q)" 'Question: /always-approve' 'not a command of the app' || return 1
  assert_has "$("$ROOT/grok.py" ask 'twice please')" $'Let me look.\n\nGROK(' 'a paragraph after a search'
}

test_grok_errors_are_plain() {
  t_env; grok_env; trap t_teardown EXIT
  local out
  out=$("$ROOT/grok.py" ask 'quota please' 2>&1) && return 1
  assert_has "$out" 'allowance is used up' quota || return 1
  out=$("$ROOT/grok.py" ask --model claude-9 hi 2>&1) && return 1
  assert_has "$out" 'not part of your Grok plan' 'paid model' || return 1
  out=$("$ROOT/grok.py" ask 'cut off' 2>&1) && return 1
  assert_has "$out" 'before the answer was complete' 'no end' || return 1
  assert_eq "$("$ROOT/grok.py" status)" 'signed in to Grok' status || return 1
  rm $FAKE_GROK/signed_in; out=$("$ROOT/grok.py" ask hello 2>&1) && return 1
  assert_has "$out" 'not signed in' 'signed out' && assert_eq "$(print -r -- "$out" | wc -l | tr -d ' ')" 1 'one line' || return 1
  : > $FAKE_GROK/old; out=$("$ROOT/grok.py" status 2>&1) && return 1
  assert_has "$out" 'older or another program' 'old app' || return 1
  out=$(MT_GROK_BIN=/nonexistent "$ROOT/grok.py" ask hello 2>&1) && return 1
  assert_has "$out" 'not set up' 'no app'
}

test_grok_tab_installs_signs_in_and_chats() {
  t_env; grok_env out; trap t_teardown EXIT
  export MT_GROK_BIN=$TMUX_TMPDIR/grok MT_GROK_INSTALLER=$TMUX_TMPDIR/inst.sh
  print -r -- "ln -s '$ROOT/tests/fake_grok.py' $MT_GROK_BIN" > $MT_GROK_INSTALLER
  tmux new-session -d -s no -x 100 -y 40 "'$ROOT/grok.py'"; wait_for 6 shows no: 'install it now' || { tmux capture-pane -p -t no:; return 1; }
  tmux new-session -d -s chat -x 100 -y 40 "'$ROOT/grok.py'"
  tmux send-keys -t no: C-c; wait_for 4 gone no || return 1
  [[ ! -e $MT_GROK_BIN ]] || { print 'installed without a yes'; return 1; }
  local p=chat:
  wait_for 6 shows $p 'install it now' && tmux send-keys -t $p Enter; wait_for 5 test -e $FAKE_GROK/signed_in || return 1
  sleep 0.5; say $p 'slow one'; wait_for 3 shows $p 'thinking' || return 1
  wait_for 6 shows $p 'GROK(slow one)' && shows $p 'web search rome weather' && shows $p 'your Grok account' || { tmux capture-pane -p -t $p; return 1; }
  say $p 'touch it'; wait_for 5 shows $p 'GROK(touch it)' && wait_for 3 shows $p 'switched off here' || return 1
  assert_has "$(argv 2)" '--resume conv-1' 'follow-up keeps the conversation' || return 1
  say $p '/new'; sleep 0.3; say $p '/effort high'; sleep 0.3; say $p '/model grok-4.6'; sleep 0.3; say $p 'fresh'; wait_for 5 shows $p 'GROK(fresh)' || return 1
  assert_not_has "$(argv 3)" '--resume' '/new' && assert_has "$(argv 3)" '--effort high --model grok-4.6' '/effort and /model' || return 1
  say $p '/usage'; wait_for 4 shows $p 'Weekly usage: 12%' && say $p '/model' && wait_for 4 shows $p 'Available models' || return 1
  say $p '/open'; wait_for 4 shows $p 'FULL GROK --resume conv-3 claude-tools=0' || return 1
  say $p '/nonsense'; wait_for 4 shows $p "xAI's full app, which can" || return 1
  say $p 'slow two'; wait_for 4 eval '[[ $(wc -l < $FAKE_GROK/requests) -eq 4 ]]' || return 1
  sleep 0.5; tmux send-keys -t $p C-c; wait_for 8 shows $p 'Stopped.' || { tmux capture-pane -p -t $p; return 1; }
  assert_eq "$(sort -u $FAKE_GROK/stopped)" 2 'grok is told to stop' && assert_not_has "$(tmux capture-pane -p -t $p -S -200)" Traceback 'no traceback' || return 1
  say $p '/login'; wait_for 4 eval '[[ $(grep -c "^login$" $FAKE_GROK/calls) -eq 2 ]]' && assert_eq "$(grep -c '^logout$' $FAKE_GROK/calls)" 1 '/login signs out first' || return 1
  sleep 0.5; say $p '/quit'; wait_for 4 gone chat
}

test_grok_start_screen() {
  t_env; grok_env; trap t_teardown EXIT
  tmux new-session -d -s big -x 90 -y 40 "'$ROOT/grok.py'"; tmux new-session -d -s low -x 60 -y 14 "'$ROOT/grok.py'"
  wait_for 5 shows big: 'What do you want to know?' && wait_for 5 shows low: '⊘ Grok' || return 1
  sleep 0.5; local big="$(tmux capture-pane -p -t big:)" row n=0
  while IFS= read -r row; do
    [[ -n $row ]] || break
    assert_has "$big" "${row%%[[:space:]]#}" 'logo row' || return 1; (( ++n ))
  done < "$ROOT/app/logos/grok_logo.txt"
  (( n >= 16 )) && assert_has "$big" '⊘ ' prompt && assert_not_has "$(tmux capture-pane -p -t low:)" '⣿' 'none in a small tab' || return 1
  local shades=(${(f)"$(tmux capture-pane -pe -t big: | grep -o '38;2;[0-9;]*m' | sort -u)"}) s
  (( $#shades > 20 )) || { print 'no gradient'; return 1; }
  for s in $shades; do [[ $s =~ '^38;2;([0-9]+);([0-9]+);([0-9]+)m$' && $match[1] == $match[2] && $match[2] == $match[3] ]] || { print "not grey: $s"; return 1; }; done
}
