# Every model of MT_LLMS (mt.zsh) is known everywhere: ▷ menu, llm.sh, look, dashboard, boards bar, helpers, settings, skills.
wait_for() { local n=$(( $1 * 20 )) i; shift; for (( i = 0; i < n; i++ )); do "$@" >/dev/null 2>&1 && return 0; sleep 0.1; done; return 1; }

test_models_are_known_everywhere() {
  t_env; trap t_teardown EXIT; t_board; source "$ROOT/mt.zsh"
  local m bin menu usage p=$(pid_of T1)
  BOARD=board "$ROOT/style.sh"; menu=$(tmux list-keys -T root MouseDown1Control0); usage=$(/usr/bin/python3 -I "$ROOT/agent.py" run nosuch x 2>&1)
  for m in $MT_LLMS; do
    [[ -n $MT_LOOK[$m.acc] && -n $MT_LOOK[$m.ink] && -n $MT_LOOK[$m.mark] && -n $MT_LOOK[$m.name] && -n $MT_LOOK[$m.bg] ]] || { print "no look for $m"; return 1; }
    assert_has "$menu" "start '#{pane_id}' $m" "menu $m" || return 1
    "$ROOT/settings.sh" llm $m || { print "settings refuse $m"; return 1; }
    [[ $m == gemini ]] && assert_has "$usage" antigravity 'helper gemini' || assert_has "$usage" $m "helper $m" || return 1
    [[ $m == (claude|codex) ]] && continue
    bin=$("$ROOT/llm.sh" bin $m); [[ -x $bin ]] || { print "no program for $m: $bin"; return 1; }
    jq -e --arg m $m 'has($m) or $m == "ollama" or $m == "deepseek"' "$ROOT/defaults.json" >/dev/null || { print "no defaults for $m"; return 1; }
  done
}

test_models_show_in_title_dashboard_and_boards_bar() {
  t_env; trap t_teardown EXIT; t_board; source "$ROOT/mt.zsh"
  local m p=$(pid_of T1) d title
  BOARD=board "$ROOT/style.sh"
  for m in $MT_CHATS; do
    tmux set -p -t $p @llm $m \; set -p -t $p @llm_run x
    title=$(tmux display -p -t $p "$(tmux show -v -t board pane-border-format)"); assert_has "$title" " $MT_LOOK[$m.mark] " "title $m" || return 1
    d=$(mt_model; print -r -- "$B_LLM[board.$m]"); assert_eq "$d" 1 "count $m" || return 1
    tmux set -p -t $p @state working
    assert_has "$("$ROOT/sidebar.sh" frame 34 40 | sed $'s/\e\\[[0-9;?]*[a-zA-Z]//g' | grep 'T1 ')" "$MT_LOOK[$m.mark]" "row of $m in the boards bar" || return 1
    assert_has "$("$ROOT/sidebar.sh" frame 34 40 | grep 'T1')" "working" "status of $m in the boards bar" || return 1
    tmux set -pu -t $p @state
  done
  tmux set -p -t $p @llm shell \; set -pu -t $p @llm_run
  assert_eq "$(mt_model; print -r -- "${#B_LLM}")" 0 'a shell counts as no model'
}

fakes() {  # stand-ins for the apps behind the tabs, signed in
  export FAKE_GROK=$TMUX_TMPDIR/g FAKE_VIBE=$TMUX_TMPDIR/v FAKE_AGY=$TMUX_TMPDIR/a FAKE=$TMUX_TMPDIR/o OLLAMA_MODELS=$TMUX_TMPDIR/o TMPDIR=$TMUX_TMPDIR
  export MT_GROK_BIN="$ROOT/tests/fake_grok.py" MT_MISTRAL_BIN="$ROOT/tests/fake_vibe.py" MT_GEMINI_BIN="$ROOT/tests/fake_agy.py" MT_OLLAMA_BIN="$ROOT/tests/fake_ollama.py"
  mkdir -p $FAKE_GROK $FAKE_VIBE $FAKE_AGY $FAKE; touch $FAKE_GROK/signed_in $FAKE_VIBE/signed_in $FAKE_AGY/signed_in
  print -l qwen3.5:4b-q4_K_M deepseek-r1:8b > $FAKE/have
}
shows() { [[ $(tmux capture-pane -p -J -t $1 -S -200) == *"$2"* ]]; }
is() { [[ $(tmux show -pv -t $1 $2 2>/dev/null) == $3 ]]; }

test_models_start_from_the_menu_answer_and_stop() {
  t_env; fakes; trap t_teardown EXIT; t_board
  local m p=$(pid_of T1); source "$ROOT/mt.zsh"
  for m in gemini mistral grok ollama deepseek; do
    tmux clear-history -t $p; "$ROOT/llm.sh" start $p $m || return 1
    wait_for 8 is $p @state ready && is $p @llm $m && wait_for 6 shows $p "$MT_LOOK[$m.name]" || { tmux capture-pane -p -t $p; return 1; }
    sleep 1; tmux send-keys -l -t $p "hello $m"; tmux send-keys -t $p Enter
    wait_for 8 is $p @state review && shows $p "(hello $m)" || { tmux capture-pane -p -t $p; return 1; }
    [[ $m == deepseek ]] && { assert_eq "$(tail -1 $FAKE/requests | jq -r .model)" deepseek-r1:8b 'its own model' || return 1; }
    tmux send-keys -t $p C-c; sleep 0.3; is $p @llm $m || { print "Ctrl-C closed $m"; return 1; }
    tmux send-keys -l -t $p /quit; tmux send-keys -t $p Enter; wait_for 6 is $p @llm shell || { tmux capture-pane -p -t $p; return 1; }
  done
}

test_models_answer_as_helpers() {
  t_env; fakes; trap t_teardown EXIT
  local m out
  for m in antigravity mistral grok ollama deepseek; do
    out=$(/usr/bin/python3 -I "$ROOT/agent.py" run $m --dir /tmp "tell me about $m" 2>&1) || { print -r -- "$out"; return 1; }
    assert_has "$out" "(tell me about $m" "helper $m" || return 1
  done
  /usr/bin/python3 -I "$ROOT/agent.py" run ollama --effort high x >/dev/null 2>&1 && return 1
  true
}
