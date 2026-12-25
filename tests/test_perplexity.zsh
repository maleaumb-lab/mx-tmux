# Perplexity: the chat tab (▷), the helper (agent.py run perplexity) and its look. Fake API on localhost, isolated tmux
# server, a Keychain name that does not exist: never the real API, never the owner's key.
pplx_env() {  # after t_env
  export MT_PPLX_KEYCHAIN=mt-test-no-such-item PERPLEXITY_API_KEY=pplx-good-key-0123456789
  mkdir -p $TMUX_TMPDIR/api
  /usr/bin/python3 -I "$ROOT/tests/fake_pplx.py" $TMUX_TMPDIR/api >/dev/null 2>&1 &
  API=$!
  local i; for i in {1..60}; do [[ -s $TMUX_TMPDIR/api/port ]] && break; sleep 0.05; done
  export MT_PPLX_URL=http://127.0.0.1:$(<$TMUX_TMPDIR/api/port)/v1/agent
}
pplx_down() { [[ -n $API ]] && kill $API 2>/dev/null; t_teardown; }
opt() { tmux show -pv -t "$1" "$2" 2>/dev/null; }
wait_for() {  # wait_for <seconds> <command...>
  local n=$(( $1 * 10 )) i; shift
  for (( i = 0; i < n; i++ )); do "$@" >/dev/null 2>&1 && return 0; sleep 0.1; done
  return 1
}
is_state() { [[ $(opt $1 @state) == $2 ]]; }
shows() { [[ $(tmux capture-pane -p -J -t $1 -S -200) == *"$2"* ]]; }
say() { tmux send-keys -l -t $1 "$2"; tmux send-keys -t $1 Enter; }

test_pplx_ask_prints_answer_cited_sources_and_cost() {
  t_env; pplx_env; trap pplx_down EXIT
  local out; out=$(print 'weather in Paris' | "$ROOT/pplx.py" ask --effort fast) || return 1
  assert_has "$out" 'ECHO(weather in Paris)' answer || return 1
  assert_has "$out" '[2] Used' 'cited source' && assert_has "$out" 'https://example.org/used' url || return 1
  assert_not_has "$out" 'unused' 'only cited sources' || return 1
  assert_has "$out" '$0.0123' cost || return 1
  assert_not_has "$out" $'\e' 'no escape codes from the web' && assert_not_has "$out" $'\a' 'no control characters' || return 1
  assert_eq "$(jq -r '[.effort,.path,(.stream|tostring)] | join(" ")' $TMUX_TMPDIR/api/requests)" 'fast /v1/agent true' request
}

test_pplx_errors_are_plain_and_fail() {
  t_env; pplx_env; trap pplx_down EXIT
  local out
  out=$(PERPLEXITY_API_KEY=pplx-bad-key-00000000000 "$ROOT/pplx.py" ask hello 2>&1) && return 1
  assert_has "$out" 'rejected' 'bad key' && assert_not_has "$out" 'pplx-bad-key' 'never prints the key' || return 1
  out=$("$ROOT/pplx.py" ask 'this breaks' 2>&1) && return 1
  assert_has "$out" 'the model gave up' 'failed response' || return 1
  out=$("$ROOT/pplx.py" ask 'cut short' 2>&1) && return 1
  assert_has "$out" 'before the answer was complete' 'cut stream is not a success' || return 1
  out=$(PERPLEXITY_API_KEY= "$ROOT/pplx.py" ask hello 2>&1) && return 1
  assert_has "$out" 'no Perplexity API key' 'no key' || return 1
  out=$("$ROOT/pplx.py" ask --effort silly hello 2>&1) && return 1
  assert_has "$out" 'effort' 'unknown effort' || return 1
  out=$(MT_PPLX_URL=https://evil.example/v1 "$ROOT/pplx.py" ask hello 2>&1) && return 1
  assert_has "$out" 'localhost' 'the key only goes to Perplexity' 
}

test_pplx_tab_chat_states_follow_up_and_back_to_shell() {
  t_env; pplx_env; trap pplx_down EXIT; t_board
  local p=$(pid_of T1) R=$TMUX_TMPDIR/api/requests
  assert_has "$(tmux list-keys -T root MouseDown1Control0)" 'perplexity' menu || return 1
  "$ROOT/llm.sh" start $p perplexity || return 1
  wait_for 5 is_state $p ready || { tmux capture-pane -p -t $p; return 1; }
  assert_eq "$(opt $p @llm)" perplexity tag || return 1
  say $p 'slow one'
  wait_for 3 is_state $p working || { print 'never working'; return 1; }
  wait_for 6 is_state $p review || { tmux capture-pane -p -t $p; return 1; }
  shows $p 'ECHO(slow one)' && shows $p 'https://example.org/used' || { tmux capture-pane -p -t $p; return 1; }
  assert_has "$(<$MT_STATE/${p#%}.last)" $'\tanswer\t' 'one-line summary' || return 1
  assert_eq "$(jq -r .cost_usd $MT_STATE/${p#%}.status.json)" 0.0123 'cost for the dashboard' || return 1
  say $p 'and tomorrow'; wait_for 5 shows $p 'ECHO(and tomorrow)' || return 1
  assert_eq "$(sed -n 2p $R | jq -r .previous_response_id)" resp_1 'follow-up keeps the thread' || return 1
  wait_for 3 is_state $p review; say $p '/new'; wait_for 3 is_state $p ready || return 1
  say $p '/effort high'; sleep 0.3; say $p 'fresh'; wait_for 5 shows $p 'ECHO(fresh)' || return 1
  assert_eq "$(sed -n 3p $R | jq -r '"\(.previous_response_id) \(.effort)"')" 'null high' '/new and /effort' || return 1
  wait_for 3 is_state $p review; say $p '/quit'
  wait_for 4 eval "[[ \$(opt $p @llm) == shell ]]" || return 1
  assert_eq "$(opt $p @state)$(opt $p @llm_run)" '' 'clean after quit'
}

test_pplx_pasted_lines_are_one_question() {
  t_env; pplx_env; trap pplx_down EXIT; t_board
  local p=$(pid_of T1) R=$TMUX_TMPDIR/api/requests
  "$ROOT/llm.sh" start $p perplexity; wait_for 5 is_state $p ready || return 1
  tmux set-buffer -b t $'line one\nline two\nline three'; tmux paste-buffer -d -b t -t $p; sleep 0.5; tmux send-keys -t $p Enter
  wait_for 5 is_state $p review || { tmux capture-pane -p -t $p; return 1; }
  sleep 0.5
  assert_eq "$(wc -l < $R | tr -d ' ')" 1 'one request, one charge' || return 1
  assert_eq "$(jq -r .input $R)" $'line one\nline two\nline three' 'whole paste'
}

test_pplx_ctrl_c_stops_the_answer_not_the_tab() {
  t_env; pplx_env; trap pplx_down EXIT; t_board
  local p=$(pid_of T1)
  "$ROOT/llm.sh" start $p perplexity; wait_for 5 is_state $p ready || return 1
  say $p 'slow one'; wait_for 3 is_state $p working || return 1
  tmux send-keys -t $p C-c
  wait_for 3 is_state $p ready || { tmux capture-pane -p -t $p; return 1; }
  assert_eq "$(opt $p @llm)" perplexity 'still open'
}

test_pplx_helper_returns_answer_with_sources() {
  t_env; pplx_env; trap pplx_down EXIT
  local out; out=$(/usr/bin/python3 -I "$ROOT/agent.py" run perplexity --effort medium --dir /tmp 'weather in Rome') || return 1
  assert_has "$out" 'ECHO(weather in Rome)' 'brief sent as written, no wrapper' && assert_has "$out" 'https://example.org/used' sources || return 1
  assert_eq "$(jq -r .effort $TMUX_TMPDIR/api/requests)" medium effort || return 1
  assert_has "$(/usr/bin/python3 -I "$ROOT/agent.py" list)" Perplexity list || return 1
  /usr/bin/python3 -I "$ROOT/agent.py" run perplexity --effort silly x 2>/dev/null && return 1
  out=$(/usr/bin/python3 -I "$ROOT/agent.py" run perplexity 'this breaks') && return 1
  assert_has "$out" 'status: failed' 'failure is reported'
}

test_pplx_look_and_counts() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T1) b=$(pid_of T3)
  tmux respawn-pane -kt $a 'sleep 30'; tmux set -p -t $a @llm perplexity
  print 'review|0|answer' > $MT_STATE/${a#%}; print '{"cost_usd":0.0456}' > $MT_STATE/${a#%}.status.json
  sleep 2.6
  assert_has "$(tmux display -p -t $a '#{T:pane-border-format}')" '◈' 'mark in the title bar' || return 1
  assert_not_has "$(tmux display -p -t $b '#{T:pane-border-format}')" '◈' 'not on a shell' || return 1
  assert_has "$(tmux capture-pane -pt $(pid_of DASHBOARD))" 'T1 Perplexity' 'dashboard row' || return 1
  assert_has "$(tmux capture-pane -pt $(pid_of DASHBOARD))" '$0.0456' 'dashboard cost' || return 1
  assert_has "$(tmux capture-pane -pt $(pid_of DASHBOARD))" '◈1' 'total' || return 1
  "$ROOT/name.sh" can-suggest $a && { print 'offers a Claude name for a Perplexity tab'; return 1; }
  "$ROOT/settings.sh" llm perplexity && assert_eq "$("$ROOT/settings.sh" get llm.default)" perplexity 'default model'
}

test_pplx_start_screen_draws_the_logo_when_there_is_room() {
  t_env; pplx_env; trap pplx_down EXIT
  tmux new-session -d -s big -x 90 -y 40 "$ROOT/pplx.py"; tmux new-session -d -s low -x 60 -y 14 "$ROOT/pplx.py"
  wait_for 5 shows big: 'Perplexity' && wait_for 5 shows low: 'Perplexity' || return 1
  sleep 0.5
  local big="$(tmux capture-pane -p -t big:)" low="$(tmux capture-pane -p -t low:)"
  local row n=0
  while IFS= read -r row; do   # every row of the biggest size (the file's first block) is on screen
    [[ -n $row ]] || break
    assert_has "$big" "${row%%[[:space:]]#}" 'logo row' || return 1; (( ++n ))
  done < "$ROOT/app/logos/pplx_logo.txt"
  assert_eq $n 18 'the big logo, whole' && assert_not_has "$low" '⣿' 'none in a small tab' || return 1
  assert_has "$big" '◈ ' 'prompt still on screen' && assert_has "$big" 'answers from the web' 'title still on screen'
}

test_logos_replace_the_marks_when_the_font_is_there() {
  export MT_LOGOS=1; t_setup; trap t_teardown EXIT
  local a=$(pid_of T1) b=$(pid_of T3) c=$(pid_of T4) x
  for x in "$a claude" "$b codex" "$c gemini"; do tmux respawn-pane -kt ${x% *} 'sleep 30'; tmux set -p -t ${x% *} @llm ${x#* }; done
  sleep 2.6
  title() { tmux display -p -t $1 '#{T:pane-border-format}'; }
  assert_has "$(title $a)" $'\U1CE1A\U1CE1B' claude && assert_has "$(title $b)" $'\U1CE1C\U1CE1D' chatgpt && assert_has "$(title $c)" $'\U1CE1E\U1CE1F' gemini || return 1
  assert_not_has "$(title $b)" '>_' 'no old mark left' || return 1
  local d="$(tmux capture-pane -pt $(pid_of DASHBOARD))"
  assert_has "$d" $'\U1CE1A\U1CE1B'1 'dashboard count' && assert_has "$d" 'T4 Gemini ○ open' 'gemini row' || return 1
  "$ROOT/llm.sh" bin perplexity >/dev/null && ! MT_GEMINI_BIN=no-such-gemini "$ROOT/llm.sh" bin gemini >/dev/null
}
