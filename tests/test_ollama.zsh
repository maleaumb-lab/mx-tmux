# Ollama and DeepSeek: the chat tabs on models that run on this Mac (ollama_tab.py). A stand-in for Ollama: never the real program.
# Here the chat runs in a tab of the test server as ▷ would run it; test_models.zsh starts it through llm.sh.
oll_env() {  # after t_env ; the arguments: models already on this Mac
  export FAKE=$TMUX_TMPDIR/olld MT_OLLAMA_BIN="$ROOT/tests/fake_ollama.py" OLLAMA_MODELS=$TMUX_TMPDIR/olld
  mkdir -p $FAKE; print -l -- "$@" > $FAKE/have
}
QWEN=qwen3.5:4b-q4_K_M DEEP=deepseek-r1:8b
opt() { tmux show -pv -t "$1" "$2" 2>/dev/null; }
wait_for() { local n=$(( $1 * 20 )) i; shift; for (( i = 0; i < n; i++ )); do "$@" >/dev/null 2>&1 && return 0; sleep 0.1; done; return 1; }
is_state() { [[ $(opt $1 @state) == $2 ]]; }
shows() { [[ $(tmux capture-pane -p -J -t $1 -S -200) == *"$2"* ]]; }
say() { tmux send-keys -l -t $1 "$2"; tmux send-keys -t $1 Enter; }
asked() { sed -n ${1}p $FAKE/requests | jq -r "$2"; }
lines() { [[ -f $FAKE/$1 ]] && wc -l < $FAKE/$1 | tr -d ' ' || print 0; }
all_stopped() { [[ $(lines starts) == $(lines stops) ]]; }
launch() {  # launch <pane> [arguments] : the chat, owning the tab as ▷ does
  tmux set -p -t $1 @llm_run r1 \; set -p -t $1 @llm ollama
  tmux respawn-pane -k -t $1 -c /tmp "trap : INT; MT_LLM_RUN=r1 '$ROOT/ollama_tab.py' ${*[2,-1]}; print CLOSED; sleep 60"
}

test_ollama_ask_stays_on_this_mac() {
  t_env; oll_env $QWEN; trap t_teardown EXIT
  local out env
  out=$(print 'secret plan' | OLLAMA_HOST=0.0.0.0 OLLAMA_DEBUG=1 HTTP_PROXY=http://192.0.2.1:9 http_proxy=http://192.0.2.1:9 HTTPS_PROXY=http://192.0.2.1:9 "$ROOT/ollama_tab.py" ask) || { print -r -- "$out"; return 1; }
  assert_has "$out" 'LLAMA(secret plan) ' answer && assert_has "$out" 'nothing sent' footer && assert_not_has "$out" $'\e' 'no escape codes' || return 1
  assert_not_has "$out" SECRET 'reasoning is not shown' || return 1
  assert_eq "$(jq -r .outside $FAKE/starts)" no 'macOS refuses connections that leave this Mac' || return 1
  env=$(jq -c .env $FAKE/starts)
  assert_eq "$(jq -r '.OLLAMA_NO_CLOUD + .OLLAMA_KV_CACHE_DISK_SIZE' <<< $env)" 10 'cloud off, no conversations on disk' || return 1
  assert_has "$(jq -r .OLLAMA_HOST <<< $env)" 127.0.0.1: 'only this Mac can reach it' || return 1
  assert_eq "$(jq -r '[.OLLAMA_DEBUG, .HTTPS_PROXY, .HTTP_PROXY, .http_proxy] | map(select(. != null)) | length' <<< $env)" 0 'nothing else from the shell' || return 1
  assert_eq "$(asked 1 .keep_alive)" 2m 'leaves memory soon' && assert_eq "$(asked 1 .options.num_ctx)" 16384 context && assert_eq "$(asked 1 .truncate)" false 'never cut silently' || return 1
  wait_for 5 all_stopped || { print 'the server we started still runs'; return 1; }
  assert_eq "$(grep -rl 'secret plan' $TMUX_TMPDIR | grep -v olld)" '' 'nothing on disk'
}

test_ollama_refuses_what_is_not_this_mac() {
  t_env; oll_env gpt-oss:20b-cloud kimi:cloud far:7b embed:1b; trap t_teardown EXIT
  local out u m
  for u in http://192.0.2.7:11434 https://ollama.com http://127.0.0.1.example.com:80 http://127.0.0.1@example.com:80 http://0.0.0.0:11434 ollama.com; do
    out=$(MT_OLLAMA_URL=$u "$ROOT/ollama_tab.py" ask hi 2>&1) && { print "accepted $u"; return 1; }
    assert_has "$out" 'is not this Mac' $u || return 1
  done
  out=$("$ROOT/ollama_tab.py" ask hi 2>&1) && return 1
  assert_has "$out" 'no model on this Mac yet' 'cloud and embedding models are not models that chat here' || return 1
  for m in gpt-oss:20b-cloud kimi:cloud far:7b; do
    out=$("$ROOT/ollama_tab.py" ask --model $m hi 2>&1) && return 1
    assert_has "$out" 'does not run on this Mac' $m || return 1
  done
  print $QWEN >> $FAKE/have; out=$("$ROOT/ollama_tab.py" ask elsewhere 2>&1) && return 1
  assert_has "$out" 'did not come from this Mac' 'an answer from elsewhere' || return 1
  wait_for 5 all_stopped; : > $FAKE/cloud_on; out=$("$ROOT/ollama_tab.py" ask hi 2>&1) && return 1
  assert_has "$out" 'cloud is switched off' 'the cloud must be off' && assert_eq "$(lines requests)" 1 'nothing was asked'
}

test_ollama_errors_are_plain() {
  t_env; oll_env $QWEN; trap t_teardown EXIT
  local out q
  for q in 'crowded:not enough free memory' 'die now:before the answer was complete'; do
    out=$("$ROOT/ollama_tab.py" ask ${q%%:*} 2>&1) && return 1
    assert_has "$out" "${q#*:}" $q && assert_not_has "$out" Traceback $q && assert_eq "$(print -r -- "$out" | wc -l | tr -d ' ')" 1 'one line' || return 1
  done
  out=$(printf 'mot %.0s' {1..20000} | "$ROOT/ollama_tab.py" ask 2>&1) && return 1
  assert_has "$out" 'more text than this model can read' 'too long' || return 1
  out=$(MT_OLLAMA_BIN=/nonexistent "$ROOT/ollama_tab.py" ask hi 2>&1) && return 1
  assert_has "$out" 'not on this Mac yet' 'no program' || return 1
  out=$(MT_OLLAMA_BIN=/usr/bin/false "$ROOT/ollama_tab.py" ask hi 2>&1) && return 1
  assert_has "$out" 'does not start' 'a program that does not run' || return 1
  out=$("$ROOT/ollama_tab.py" --as deepseek status 2>&1) && return 1
  assert_has "$out" 'click ▷ DeepSeek' 'its own model is missing' && assert_has "$("$ROOT/ollama_tab.py" status)" 'ready: Qwen' status
}

test_ollama_tab_installs_downloads_and_chats() {
  t_env; oll_env; trap t_teardown EXIT
  export MT_OLLAMA_BIN=$TMUX_TMPDIR/ollama MT_OLLAMA_INSTALLER=$TMUX_TMPDIR/inst.sh; t_board
  local p=$(pid_of T1)
  print -r -- "echo \"no start: \$OLLAMA_NO_START\"; ln -s '$ROOT/tests/fake_ollama.py' $MT_OLLAMA_BIN" > $MT_OLLAMA_INSTALLER
  launch $p; wait_for 6 shows $p 'install it now' && shows $p '240 MB' || { tmux capture-pane -p -t $p; return 1; }
  tmux send-keys -t $p C-c; wait_for 4 shows $p CLOSED && [[ ! -e $MT_OLLAMA_BIN ]] || { print 'installed without a yes'; return 1; }
  launch $p; wait_for 6 shows $p 'install it now'; tmux send-keys -t $p Enter
  wait_for 8 shows $p 'download 1' && shows $p 'no start: 1' && shows $p '3.3 GB' && shows $p '5.2 GB' || { tmux capture-pane -p -t $p; return 1; }
  assert_eq "$(tr -d '\n' < $FAKE/have)" '' 'no download without a yes' || return 1
  mkdir $FAKE/blobs; : > $FAKE/blobs/sha256-abc-partial; : > $FAKE/blobs/sha256-abc-partial-0; : > $FAKE/blobs/sha256-abd     # a download that an earlier stop has broken
  tmux send-keys -t $p Enter; wait_for 8 shows $p 'answers here now' && shows $p '3.3 of 3.3 GB' || { tmux capture-pane -p -t $p; return 1; }
  assert_eq "$(ls $FAKE/blobs)" sha256-abd 'only the broken one is forgotten' || return 1
  assert_has "$(jq -r .outside $FAKE/starts | tr '\n' ' ')" 'no tried ' 'only the download may use the internet' || return 1
  wait_for 5 eval '[[ $(lines stops) == $(( $(lines starts) - 1 )) ]]' || { print 'the download server stays'; return 1; }
  say $p 'slow one'; wait_for 3 is_state $p working || return 1
  wait_for 6 is_state $p review && shows $p 'LLAMA(slow one)' || { tmux capture-pane -p -t $p; return 1; }
  assert_not_has "$(cat $MT_STATE/*.last 2>/dev/null)" LLAMA 'the answer is not written to disk' || return 1
  say $p 'and two'; wait_for 5 shows $p 'LLAMA(and two)' && wait_for 3 is_state $p review || return 1
  assert_eq "$(asked 2 '[.messages[].role] | join(" ")')" 'system user assistant user' 'follow-up keeps the conversation' || return 1
  assert_eq "$(asked 2 .think)" false 'answers at once' || return 1
  say $p '/new'; sleep 0.3; say $p '/think on'; sleep 0.3; say $p 'endless'; wait_for 5 shows $p 'cut at its longest' || { tmux capture-pane -p -t $p; return 1; }
  assert_eq "$(asked 3 '.messages | length')" 2 /new && assert_eq "$(asked 3 .think)" true '/think on' || return 1
  shows $p 'reasoning first (not shown' && ! shows $p 'SECRET' || { print 'reasoning'; return 1; }
  wait_for 3 is_state $p review; say $p 'slow two'; wait_for 3 is_state $p working; sleep 0.8; tmux send-keys -t $p C-c
  wait_for 5 is_state $p ready && shows $p 'Stopped.' && wait_for 3 test -s $FAKE/cancelled || { print 'Ctrl-C'; return 1; }
  say $p '/model 3'; wait_for 4 shows $p 'DeepSeek-R1 8B is not on this Mac yet' || return 1
  tmux send-keys -t $p C-c; sleep 0.5; say $p '/model kimi:cloud'; wait_for 4 shows $p 'is not a model on this Mac' || return 1
  say $p 'still'; wait_for 5 shows $p 'LLAMA(still)' && assert_eq "$(asked 5 .model)" $QWEN 'the model stays' || return 1
  say $p '/quit'; wait_for 4 shows $p CLOSED && wait_for 5 all_stopped
}

test_ollama_server_is_shared_and_stops() {
  t_env; oll_env $QWEN $DEEP; trap t_teardown EXIT
  tmux new-session -d -s a -x 90 -y 20 "'$ROOT/ollama_tab.py'"; wait_for 6 test -s $FAKE/starts || return 1
  tmux new-session -d -s b -x 90 -y 20 "'$ROOT/ollama_tab.py' --as deepseek"; sleep 1.5
  say a: one; wait_for 5 shows a: 'LLAMA(one)' || return 1
  say b: two; wait_for 5 shows b: 'LLAMA(two)' || return 1
  assert_eq "$(lines starts)" 1 'one server for both tabs' || return 1
  assert_eq "$(asked 1 .model) $(asked 2 .model)" "$QWEN $DEEP" 'each its own model' && assert_eq "$(asked 2 .think)" true 'DeepSeek reasons first' || return 1
  kill $(jq -r .pid $FAKE/starts); sleep 0.5; say a: three; wait_for 6 shows a: 'LLAMA(three)' && assert_eq "$(lines starts)" 2 'a server that died is started again' || return 1
  tmux kill-session -t a; sleep 1; assert_eq "$(lines stops)" 1 'the other tab still uses it' || return 1
  kill -9 $(tmux display -p -t b: '#{pane_pid}'); wait_for 6 all_stopped || { print 'a crashed tab leaves the server'; return 1; }
}

test_ollama_leaves_yours_alone() {
  t_env; oll_env $QWEN; trap 'kill $mine; t_teardown' EXIT
  local out port=$(/usr/bin/python3 -I -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])')
  OLLAMA_NO_CLOUD=1 OLLAMA_HOST=127.0.0.1:$port "$ROOT/tests/fake_ollama.py" serve >/dev/null 2>&1 & mine=$!       # mine: not local, the trap needs it
  wait_for 4 curl -sf 127.0.0.1:$port/api/version || return 1
  out=$("$ROOT/ollama_tab.py" ask one) && assert_has "$out" 'LLAMA(one)' && assert_eq "$(lines starts)" 2 'ours is another one' || return 1
  wait_for 5 eval '[[ $(lines stops) == 1 ]]'
  out=$(MT_OLLAMA_URL=http://localhost:$port "$ROOT/ollama_tab.py" ask two) && assert_has "$out" 'LLAMA(two)' && assert_eq "$(lines starts)" 2 'used as it is' || return 1
  kill -0 $mine && assert_eq "$(lines stops)" 1 'not stopped'
}

test_ollama_start_screens() {
  t_env; oll_env $QWEN $DEEP; trap t_teardown EXIT
  local x big row n
  for x in ollama deepseek; do
    tmux new-session -d -s $x -x 90 -y 40 "'$ROOT/ollama_tab.py' --as $x"; tmux new-session -d -s low$x -x 60 -y 14 "'$ROOT/ollama_tab.py' --as $x"
  done
  wait_for 6 shows ollama: 'Nothing you type here leaves this Mac.' && wait_for 6 shows lowollama: 'leaves this Mac' || return 1
  wait_for 6 shows deepseek: 'A small DeepSeek model, running on this Mac.' && shows deepseek: 'Nothing goes to DeepSeek.' && wait_for 6 shows lowdeepseek: 'Nothing goes to DeepSeek' || return 1
  sleep 0.5
  for x in ollama deepseek; do
    big="$(tmux capture-pane -p -t $x:)" n=0
    while IFS= read -r row; do
      [[ -n $row ]] || break
      assert_has "$big" "${row%%[[:space:]]#}" "$x logo row" || return 1; (( ++n ))
    done < "$ROOT/app/logos/${x}_logo.txt"
    (( n >= 16 )) && assert_not_has "$(tmux capture-pane -p -t low$x:)" '⣿' 'none in a small tab' || return 1
  done
  say deepseek: '/model 1'; wait_for 3 shows deepseek: 'always uses DeepSeek-R1 8B'
}
