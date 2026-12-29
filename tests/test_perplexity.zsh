# Perplexity: the chat tab (▷), the helper (agent.py run perplexity), its look, its two ways (app, browser). A stand-in for Perplexity's
# app, isolated tmux server: never the real app, never the owner's account.
pplx_env() {  # after t_env ; $1 = out: not signed in
  export FAKE_PPLX=$TMUX_TMPDIR/pplx MT_PPLX_BIN="$ROOT/tests/fake_pplx.py"
  export MT_OPEN=$FAKE_PPLX/open MT_PASTE=$FAKE_PPLX/paste MT_COPY=$FAKE_PPLX/copy   # never the real browser or clipboard
  mkdir -p $FAKE_PPLX; print 'old clipboard' > $FAKE_PPLX/clip
  print -r -- $'#!/bin/sh\nprintf "%s\\n" "$1" >> "'$FAKE_PPLX'/opened"' > $MT_OPEN; print -r -- $'#!/bin/sh\ncat "'$FAKE_PPLX'/clip"' > $MT_PASTE
  print -r -- $'#!/bin/sh\ncat > "'$FAKE_PPLX'/clip"' > $MT_COPY; chmod +x $MT_OPEN $MT_PASTE $MT_COPY
  [[ $1 == out ]] || : > $FAKE_PPLX/signed_in
}
pplx_down() { t_teardown; }
opt() { tmux show -pv -t "$1" "$2" 2>/dev/null; }
wait_for() {  # wait_for <seconds> <command...>
  local n=$(( $1 * 20 )) i; shift
  for (( i = 0; i < n; i++ )); do "$@" >/dev/null 2>&1 && return 0; sleep 0.1; done
  return 1
}
is_state() { [[ $(opt $1 @state) == $2 ]]; }
shows() { [[ $(tmux capture-pane -p -J -t $1 -S -200) == *"$2"* ]]; }
say() { tmux send-keys -l -t $1 "$2"; tmux send-keys -t $1 Enter; }

test_pplx_ask_prints_answer_cited_sources_and_credits() {
  t_env; pplx_env; trap pplx_down EXIT
  local out r; out=$(print 'weather in Paris' | "$ROOT/pplx.py" ask --effort light) || return 1
  assert_has "$out" 'ECHO(weather in Paris)' answer || return 1
  assert_has "$out" '[2] Used' 'cited source' && assert_has "$out" 'https://example.org/used' url || return 1
  assert_not_has "$out" 'unused' 'only cited sources' || return 1
  assert_has "$out" '12.5 credits' credits && assert_has "$out" 'computer/tasks/x' 'session link' || return 1
  assert_not_has "$out" $'\e' 'no escape codes from the web' && assert_not_has "$out" $'\a' 'no control characters' || return 1
  r=$(jq -r '.argv | join(" ")' $FAKE_PPLX/requests)
  assert_has "$r" '--device cloud' 'never on this Mac' && assert_has "$r" '--on-interaction deny' 'approves nothing' && assert_has "$r" '--effort light' effort || return 1
  assert_not_has "$r" 'weather' 'the question is not on the command line'
}

test_pplx_errors_are_plain_and_fail() {
  t_env; pplx_env; trap pplx_down EXIT
  local out
  out=$("$ROOT/pplx.py" ask 'this breaks' 2>&1) && return 1
  assert_has "$out" 'the model gave up' 'failed turn' || return 1
  out=$("$ROOT/pplx.py" ask 'cut short' 2>&1) && return 1
  assert_has "$out" 'before the answer was complete' 'cut stream is not a success' || return 1
  out=$("$ROOT/pplx.py" ask 'broke' 2>&1) && return 1
  assert_has "$out" 'no board is open' 'no credits left: on to the browser' || return 1
  out=$("$ROOT/pplx.py" ask 'which city' 2>&1) && return 1
  assert_has "$out" 'Paris or Rome? (Paris / Rome)' 'its question is passed on' || return 1
  out=$("$ROOT/pplx.py" ask --effort 'x;y' hello 2>&1) && return 1
  assert_has "$out" 'effort' 'odd effort' || return 1
  "$ROOT/settings.sh" set perplexity.answers '"app"'
  rm $FAKE_PPLX/signed_in; out=$("$ROOT/pplx.py" ask hello 2>&1) && return 1
  assert_has "$out" 'not signed in' 'signed out' || return 1
  out=$(MT_PPLX_BIN=/nonexistent "$ROOT/pplx.py" ask hello 2>&1) && return 1
  assert_has "$out" 'not installed' 'no app' || return 1
  "$ROOT/settings.sh" set perplexity.answers '"auto"'
  out=$("$ROOT/pplx.py" ask hello 2>&1) && return 1
  assert_has "$out" 'no board is open' 'the browser way needs the user'
}

test_pplx_browser_way_waits_for_the_copy() {   # no app, or a plan without Computer usage
  t_env; pplx_env; : > $FAKE_PPLX/no_usage; trap pplx_down EXIT; t_board
  local p=$(pid_of T1)
  "$ROOT/llm.sh" start $p perplexity || return 1
  wait_for 6 shows $p 'has no Computer usage' && wait_for 2 is_state $p ready || { tmux capture-pane -p -t $p; return 1; }
  sleep 0.3; say $p 'weather in Rome & Oslo?'
  wait_for 5 is_state $p input || { tmux capture-pane -p -t $p; return 1; }
  wait_for 3 test -s $FAKE_PPLX/opened
  assert_eq "$(<$FAKE_PPLX/opened)" 'https://www.perplexity.ai/search?q=weather%20in%20Rome%20%26%20Oslo%3F' 'opened once, escaped' || return 1
  sleep 0.3; tmux send-keys -t $p Enter; wait_for 3 shows $p 'Nothing new on the clipboard' || return 1
  shows $p 'old clipboard' && { print 'showed what was on the clipboard before'; return 1; }
  print 'Sunny in both [1]' > $FAKE_PPLX/clip; tmux send-keys -t $p Enter
  wait_for 4 is_state $p review && shows $p 'Sunny in both [1]' && shows $p 'copied from your browser' || { tmux capture-pane -p -t $p; return 1; }
  [[ ! -e $FAKE_PPLX/requests ]] || { print 'used the app without credits'; return 1; }
  say $p 'second'; wait_for 4 is_state $p input; tmux send-keys -t $p C-c; wait_for 4 is_state $p ready || return 1
  assert_eq "$(opt $p @llm)" perplexity 'Ctrl-C keeps the tab'
}

test_pplx_app_out_of_credits_goes_on_in_the_browser() {
  t_env; pplx_env; trap pplx_down EXIT; t_board
  local p=$(pid_of T1)
  "$ROOT/llm.sh" start $p perplexity; wait_for 6 shows $p 'Your Pro subscription' || return 1
  sleep 0.3; say $p 'broke'; wait_for 6 is_state $p input && shows $p 'goes on through your browser' || { tmux capture-pane -p -t $p; return 1; }
  wait_for 3 test -s $FAKE_PPLX/opened
  assert_has "$(<$FAKE_PPLX/opened)" 'q=broke' 'same question in the browser'
}

test_pplx_helper_asks_through_a_window_on_the_board() {
  t_env; pplx_env; : > $FAKE_PPLX/no_usage; trap pplx_down EXIT; t_board
  /usr/bin/python3 -I - "$ROOT" "$FAKE_PPLX" <<'PYTHON'
import fcntl, os, pty, select, struct, subprocess, sys, termios, time
root, d = sys.argv[1:]
pid, fd = pty.fork()
if pid == 0:
    fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", 61, 202, 0, 0))
    os.environ["TERM"] = "xterm-256color"
    os.execvp("tmux", ["tmux", "attach", "-t", "board"])
def read(wanted, secs=6):
    out, end = b"", time.monotonic() + secs
    while time.monotonic() < end:
        if select.select([fd], [], [], 0.05)[0]:
            try: out += os.read(fd, 65536)
            except OSError: break
            if wanted and wanted in out: return True
    return not wanted
def key(k): time.sleep(0.3); os.write(fd, k)
def step(wanted):
    if not read(wanted): sys.exit(f"window: no {wanted}")
try:
    read(b"", 1.0)
    run = subprocess.Popen([root + "/agent.py", "run", "perplexity", "price of tea"], stdout=subprocess.PIPE, text=True)
    step(b"price of tea"); assert not os.path.exists(d + "/opened"), "opened the browser before the yes"
    key(b"\r"); step(b"I clicked Copy")
    assert "price%20of%20tea" in open(d + "/opened").read()
    key(b"\r"); step(b"Nothing new")
    open(d + "/clip", "w").write("Tea costs 4 [1]"); key(b"\r"); step(b"Tea costs 4"); key(b"\r")
    out = run.communicate(timeout=20)[0]
    assert run.returncode == 0 and "Tea costs 4 [1]" in out, out
    run = subprocess.Popen([root + "/agent.py", "run", "perplexity", "second one"], stdout=subprocess.PIPE, text=True)
    step(b"second one"); key(b"n\r"); out = run.communicate(timeout=20)[0]
    assert run.returncode and "was closed" in out, out
finally:
    os.close(fd); os.waitpid(pid, 0)
PYTHON
}

test_pplx_app_signs_in_the_account_only_and_can_switch() {
  t_env; pplx_env out; trap pplx_down EXIT; t_board
  local p=$(pid_of T1)
  "$ROOT/llm.sh" start $p perplexity || return 1
  wait_for 6 shows $p 'ordinary searches' || { tmux capture-pane -p -t $p; return 1; }
  sleep 0.3; say $p '/app'; wait_for 6 shows $p 'Your Pro subscription (me@example.org)' || { tmux capture-pane -p -t $p; return 1; }
  assert_eq "$(grep '^login' $FAKE_PPLX/calls)" 'login --account-only' 'this Mac is never connected' || return 1
  : > $FAKE_PPLX/no_access; say $p '/browser'; sleep 0.5; say $p '/app'; wait_for 6 shows $p 'no Computer usage or credits' || { tmux capture-pane -p -t $p; return 1; }
  sleep 0.3; say $p '/login'; wait_for 6 shows $p '2. Come back here' || return 1
  tmux clear-history -t $p; tmux send-keys -t $p Enter; sleep 1.5
  assert_eq "$(grep -A1 '^logout' $FAKE_PPLX/calls)" $'logout --account-only\nlogin --account-only' 'signed out of the wrong account first'
}

test_pplx_tab_chat_states_follow_up_and_back_to_shell() {
  t_env; pplx_env; trap pplx_down EXIT; t_board
  local p=$(pid_of T1) R=$FAKE_PPLX/requests
  assert_has "$(tmux list-keys -T root MouseDown1Control0)" 'perplexity' menu || return 1
  "$ROOT/llm.sh" start $p perplexity || return 1
  wait_for 5 is_state $p ready || { tmux capture-pane -p -t $p; return 1; }
  assert_eq "$(opt $p @llm)" perplexity tag || return 1
  say $p 'slow one'
  wait_for 3 is_state $p working || { print 'never working'; return 1; }
  wait_for 6 is_state $p review || { tmux capture-pane -p -t $p; return 1; }
  shows $p 'ECHO(slow one)' && shows $p 'https://example.org/used' || { tmux capture-pane -p -t $p; return 1; }
  assert_has "$(<$MT_STATE/${p#%}.last)" $'\tanswer\t' 'one-line summary' || return 1
  assert_eq "$(jq -r .credits $MT_STATE/${p#%}.status.json)" 12.5 'credits for the dashboard' || return 1
  say $p 'and tomorrow'; wait_for 5 shows $p 'ECHO(and tomorrow)' || return 1
  assert_eq "$(sed -n 2p $R | jq -r .resume)" thread-1 'follow-up keeps the thread' || return 1
  wait_for 3 is_state $p review; say $p '/new'; wait_for 3 is_state $p ready || return 1
  say $p '/effort deep'; sleep 0.3; say $p 'fresh'; wait_for 5 shows $p 'ECHO(fresh)' || return 1
  assert_eq "$(sed -n 3p $R | jq -r '"\(.resume) \(.argv | join(" ") | test("--effort deep"))"')" 'null true' '/new and /effort' || return 1
  wait_for 3 is_state $p review; say $p 'which city'; wait_for 5 is_state $p input && shows $p 'Paris or Rome?' || return 1
  say $p 'Rome'; wait_for 5 shows $p 'ECHO(Rome)' || return 1
  assert_eq "$(sed -n 5p $R | jq -r .resume)" "$(sed -n 4p $R | jq -r .resume)" 'the answer goes to the session that asked' || return 1
  wait_for 3 is_state $p review; say $p '/quit'
  wait_for 4 eval "[[ \$(opt $p @llm) == shell ]]" || return 1
  assert_eq "$(opt $p @state)$(opt $p @llm_run)" '' 'clean after quit'
}

test_pplx_pasted_lines_are_one_question() {
  t_env; pplx_env; trap pplx_down EXIT; t_board
  local p=$(pid_of T1) R=$FAKE_PPLX/requests
  "$ROOT/llm.sh" start $p perplexity; wait_for 5 is_state $p ready || return 1
  tmux set-buffer -b t $'line one\nline two\nline three'; tmux paste-buffer -d -b t -t $p; sleep 0.5; tmux send-keys -t $p Enter
  wait_for 5 is_state $p review || { tmux capture-pane -p -t $p; return 1; }
  sleep 0.5
  assert_eq "$(wc -l < $R | tr -d ' ')" 1 'one question, one session' || return 1
  assert_eq "$(jq -r .q $R)" $'line one\nline two\nline three' 'whole paste'
}

test_pplx_ctrl_c_stops_the_answer_not_the_tab() {
  t_env; pplx_env; trap pplx_down EXIT; t_board
  local p=$(pid_of T1)
  "$ROOT/llm.sh" start $p perplexity; wait_for 5 is_state $p ready || return 1
  say $p 'slow one'; wait_for 3 is_state $p working && wait_for 3 shows $p 'Searching paris' || return 1
  tmux send-keys -t $p C-c
  wait_for 3 is_state $p ready || { tmux capture-pane -p -t $p; return 1; }
  assert_eq "$(opt $p @llm)" perplexity 'still open' && assert_eq "$(sort -u $FAKE_PPLX/stopped)" 2 'the session is told to stop'
}

test_pplx_helper_returns_answer_with_sources() {
  t_env; pplx_env; trap pplx_down EXIT
  local out; out=$(/usr/bin/python3 -I "$ROOT/agent.py" run perplexity --effort light --dir /tmp 'weather in Rome') || return 1
  assert_has "$out" 'ECHO(weather in Rome)' 'brief sent as written, no wrapper' && assert_has "$out" 'https://example.org/used' sources || return 1
  assert_has "$(jq -r '.argv|join(" ")' $FAKE_PPLX/requests)" '--effort light' effort || return 1
  assert_has "$(/usr/bin/python3 -I "$ROOT/agent.py" list)" Perplexity list || return 1
  /usr/bin/python3 -I "$ROOT/agent.py" run perplexity --effort 'x;y' x 2>/dev/null && return 1
  out=$(/usr/bin/python3 -I "$ROOT/agent.py" run perplexity 'this breaks') && return 1
  assert_has "$out" 'status: failed' 'failure is reported' || return 1
  /usr/bin/python3 -I "$ROOT/agent.py" run perplexity --name stopme --bg 'slow one' >/dev/null; wait_for 5 grep -q 'slow one' $FAKE_PPLX/requests; sleep 0.3
  /usr/bin/python3 -I "$ROOT/agent.py" stop $(/usr/bin/python3 -I "$ROOT/agent.py" list | awk '/stopme/{print $1}') >/dev/null; wait_for 5 test -s $FAKE_PPLX/stopped || { print 'a stopped helper left its session running'; return 1; }
}

test_pplx_look_and_counts() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T1) b=$(pid_of T3)
  tmux respawn-pane -kt $a 'sleep 30'; tmux set -p -t $a @llm perplexity
  print "review|$EPOCHSECONDS|answer" > $MT_STATE/${a#%}; print '{"credits":45.5}' > $MT_STATE/${a#%}.status.json
  dash_has() { [[ $(tmux capture-pane -pt $(pid_of DASHBOARD)) == *'T1 Perplexity'*'45.5 cr'* ]]; }; wait_for 6 dash_has
  assert_has "$(tmux display -p -t $a '#{T:pane-border-format}')" '◈' 'mark in the title bar' || return 1
  assert_not_has "$(tmux display -p -t $b '#{T:pane-border-format}')" '◈' 'not on a shell' || return 1
  assert_has "$(tmux capture-pane -pt $(pid_of DASHBOARD))" 'T1 Perplexity' 'dashboard row' || return 1
  assert_has "$(tmux capture-pane -pt $(pid_of DASHBOARD))" '45.5 cr' 'dashboard credits' || return 1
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
  export MT_LOGOS=1 MT_FONT=/nonexistent; t_setup; trap t_teardown EXIT
  local a=$(pid_of T1) b=$(pid_of T3) c=$(pid_of T4) x
  for x in "$a claude" "$b codex" "$c gemini"; do tmux respawn-pane -kt ${x% *} 'sleep 30'; tmux set -p -t ${x% *} @llm ${x#* }; done
  sleep 2.6
  title() { tmux display -p -t $1 '#{T:pane-border-format}'; }
  assert_has "$(title $a)" $'\U1CE1A\U1CE1B' claude && assert_has "$(title $b)" $'\U1CE1C\U1CE1D' chatgpt && assert_has "$(title $c)" $'\U1CE1E\U1CE1F' gemini || return 1
  assert_not_has "$(title $b)" '>_' 'no old mark left' || return 1
  assert_has "$(title $a)" '#[fg=#d97757] ' 'logo in its own colour' && assert_not_has "$(title $a)" 'bg=#d97757' 'no box around it' || return 1
  local d="$(tmux capture-pane -pt $(pid_of DASHBOARD))"
  assert_has "$d" $'\U1CE1A\U1CE1B'1 'dashboard count' && assert_has "$d" 'T4 Antigravity ○ open' 'gemini row' || return 1
  "$ROOT/llm.sh" bin perplexity >/dev/null && "$ROOT/llm.sh" bin gemini >/dev/null
}

test_logo_characters_count_one_column_each() {   # Python 3.9 calls them wide; the terminal draws each in one column
  /usr/bin/python3 -I - "$ROOT" <<'PYTHON'
import re, subprocess, sys
root = sys.argv[1]; sys.path.insert(0, root); sys.dont_write_bytecode = True
logos = "".join(map(chr, range(0x1CE1A, 0x1CE22)))
def run(name, *args, text):
    r = subprocess.run(["/usr/bin/python3", f"{root}/{name}", *args], input=text, capture_output=True, text=True, check=True)
    return [re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", l) for l in r.stdout.split("\n")]
rows = run("banner_render.py", "120", "9", text=f"u\nu\x1eall {logos}\nplain\x1eTODAY\nx")
assert rows[0].index("TODAY") == rows[1].index("x"), f"third section shifted: {rows[0].index('TODAY')} and {rows[1].index('x')}"
rows = run("frame.py", "40", "5", "5;220", text=f"all {logos}\nplain")
assert len({len(l) for l in rows}) == 1, f"frame rows of {[len(l) for l in rows]} columns"
import act
assert act.width(logos) == 8 and act.width("\u4e00a") == 3, act.width(logos)
PYTHON
}

test_pplx_own_messages_break_between_words() {
  t_env; pplx_env; trap pplx_down EXIT
  tmux new-session -d -s w60 -x 60 -y 30 "$ROOT/pplx.py"; wait_for 5 shows w60: 'on this Mac' || wait_for 1 shows w60: 'this Mac' || return 1
  local text="$(tmux capture-pane -p -t w60:)" w
  for w in "Perplexity's" cloud, subscription; do assert_has "$text" $w 'whole word on one row' || return 1; done
}
