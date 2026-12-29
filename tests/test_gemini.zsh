# Gemini: the chat tab (▷) and the helper (agent.py run gemini). A stand-in for Google's agy: never the real app or account.
gem_env() {  # after t_env ; $1 = out: not signed in
  export FAKE_AGY=$TMUX_TMPDIR/agyd MT_GEMINI_BIN="$ROOT/tests/fake_agy.py"
  mkdir -p $FAKE_AGY; [[ $1 == out ]] || : > $FAKE_AGY/signed_in
}
opt() { tmux show -pv -t "$1" "$2" 2>/dev/null; }
wait_for() { local n=$(( $1 * 20 )) i; shift; for (( i = 0; i < n; i++ )); do "$@" >/dev/null 2>&1 && return 0; sleep 0.1; done; return 1; }
is_state() { [[ $(opt $1 @state) == $2 ]]; }
shows() { [[ $(tmux capture-pane -p -J -t $1 -S -200) == *"$2"* ]]; }
say() { tmux send-keys -l -t $1 "$2"; tmux send-keys -t $1 Enter; }
argv() { sed -n ${1}p $FAKE_AGY/requests | jq -r '.argv | join(" ")'; }

test_gemini_ask_is_locked_to_the_web() {
  t_env; gem_env; trap t_teardown EXIT
  local out rules x
  out=$(print 'weather in Rome' | "$ROOT/gemini.py" ask --effort low) || return 1
  assert_has "$out" 'GEM(weather in Rome) ' answer && assert_not_has "$out" $'\e' 'no escape codes' || return 1
  rules=$(jq -r '.argv as $a | $a[($a | index("--settings")) + 1]' $FAKE_AGY/requests)
  for x in 'command(*)' 'write_file(*)' 'read_file(*)' 'mcp(*)' 'execute_url(*)' 'download_url(*)'; do
    assert_eq "$(jq -r --arg x "$x" '.permissions.deny | index($x) != null' <<< "$rules")" true "denies $x" || return 1
  done
  assert_eq "$(jq -r .useG1Credits <<< "$rules")" false 'no paid credits' || return 1
  assert_has "$(argv 1)" '--effort low' effort && assert_not_has "$(argv 1)" weather 'the question is not on the command line' || return 1
  assert_not_has "$(argv 1)" 'dangerously' 'never approves by itself' || return 1
  assert_eq "$(ls -A "$(jq -r .cwd $FAKE_AGY/requests)")" '' 'an empty folder'
}

test_gemini_errors_are_plain() {
  t_env; gem_env; trap t_teardown EXIT
  local out
  out=$("$ROOT/gemini.py" ask 'quota please' 2>&1) && return 1
  assert_has "$out" 'allowance is used up' quota || return 1
  rm $FAKE_AGY/signed_in; out=$("$ROOT/gemini.py" ask hello 2>&1) && return 1
  assert_has "$out" 'not signed in' 'signed out' || return 1
  out=$(MT_GEMINI_BIN=/nonexistent "$ROOT/gemini.py" ask hello 2>&1) && return 1
  assert_has "$out" 'not set up' 'no app'
}

test_gemini_tab_installs_signs_in_and_chats() {
  t_env; gem_env out; trap t_teardown EXIT
  export MT_GEMINI_BIN=$TMUX_TMPDIR/agy MT_GEMINI_INSTALLER=$TMUX_TMPDIR/inst.sh; t_board
  local p=$(pid_of T1)
  print -r -- "ln -s '$ROOT/tests/fake_agy.py' $MT_GEMINI_BIN" > $MT_GEMINI_INSTALLER
  "$ROOT/llm.sh" start $p gemini || return 1
  wait_for 6 shows $p 'install it now' || { tmux capture-pane -p -t $p; return 1; }
  tmux send-keys -t $p C-c; wait_for 4 eval "[[ \$(opt $p @llm) == shell ]]" || return 1
  [[ ! -e $MT_GEMINI_BIN ]] || { print 'installed without a yes'; return 1; }
  "$ROOT/llm.sh" start $p gemini; sleep 1; tmux send-keys -t $p Enter; wait_for 5 test -e $FAKE_AGY/signed_in || return 1
  sleep 0.5; say $p 'slow one'; wait_for 3 is_state $p working || { tmux capture-pane -p -t $p; return 1; }
  wait_for 6 is_state $p review && shows $p 'GEM(slow one)' && shows $p 'search web rome weather' || { tmux capture-pane -p -t $p; return 1; }
  say $p 'touch it'; wait_for 5 shows $p 'GEM(touch it)' && wait_for 3 shows $p 'switched off here' || return 1
  assert_has "$(argv 2)" '--conversation conv-1' 'follow-up keeps the conversation' || return 1
  wait_for 3 is_state $p review; say $p '/new'; sleep 0.3; say $p '/effort high'; sleep 0.3; say $p 'fresh'; wait_for 5 shows $p 'GEM(fresh)' || return 1
  assert_not_has "$(argv 3)" '--conversation' '/new' && assert_has "$(argv 3)" '--effort high' '/effort' || return 1
  wait_for 3 is_state $p review; say $p '/open'; wait_for 4 shows $p 'FULL AGY --conversation conv-3' || return 1
  say $p 'slow two'; wait_for 3 is_state $p working && wait_for 3 shows $p 'thinking'; sleep 0.8; tmux send-keys -t $p C-c
  wait_for 8 is_state $p ready || { tmux capture-pane -p -t $p; return 1; }
  assert_eq "$(opt $p @llm)" gemini 'still open' && assert_eq "$(sort -u $FAKE_AGY/stopped)" 2 'agy is told to stop' || return 1
  say $p '/quit'; wait_for 4 eval "[[ \$(opt $p @llm) == shell ]]"
}

test_gemini_helper() {
  t_env; gem_env; trap t_teardown EXIT
  local out; out=$(/usr/bin/python3 -I "$ROOT/agent.py" run antigravity --dir /tmp 'weather in Rome') || return 1
  assert_has "$out" 'GEM(weather in Rome' answer && assert_has "$(jq -r .q $FAKE_AGY/requests)" 'the links you used' 'asks for links' || return 1
  assert_has "$(/usr/bin/python3 -I "$ROOT/agent.py" list)" Antigravity list || return 1
  "$ROOT/settings.sh" llm gemini && assert_eq "$("$ROOT/settings.sh" get llm.default)" gemini 'default model'
}

test_gemini_start_screen() {
  t_env; gem_env; trap t_teardown EXIT
  tmux new-session -d -s big -x 90 -y 40 "'$ROOT/gemini.py'"; tmux new-session -d -s low -x 60 -y 14 "'$ROOT/gemini.py'"
  wait_for 5 shows big: 'How can I help you today?' && wait_for 5 shows low: '✦ Antigravity' || return 1
  tmux new-session -d -s film -x 60 -y 30 "MT_GEMINI_NAME=Gemini '$ROOT/gemini.py'"; wait_for 5 shows film: '✦ Gemini' || return 1
  sleep 0.5; local big="$(tmux capture-pane -p -t big:)" row n=0
  while IFS= read -r row; do
    [[ -n $row ]] || break
    assert_has "$big" "${row%%[[:space:]]#}" 'logo row' || return 1; (( ++n ))
  done < "$ROOT/app/logos/gemini_logo.txt"
  (( n >= 16 )) && assert_has "$big" '✦ ' prompt && assert_not_has "$(tmux capture-pane -p -t low:)" '⣿' 'none in a small tab' || return 1
  (( $(tmux capture-pane -pe -t big: | grep -o '38;2;[0-9;]*m' | sort -u | wc -l) > 20 )) || { print 'no gradient'; return 1; }
}
