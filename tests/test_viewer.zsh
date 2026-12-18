# view.py: the file viewer. Never opens a window or a banner (MT_VIEW_NOOPEN, MT_NOTIFY_LOG), own state dir, and each test
# stops the server it started. Tests with a board export MT_VIEW_NOOPEN before the tmux server starts (its hooks run view.py sync).
vw() { /usr/bin/python3 -I "$ROOT/view.py" "$@"; }
vw_env() {   # vw_env [idle s] [feedback wait s] : after t_env / t_setup
  export MT_VIEW_NOOPEN=1 MT_VIEW_IDLE=${1:-120} MT_VIEW_WAIT=${2:-3}
  export MT_NOTIFY_LOG=$TMUX_TMPDIR/notify.log                 # "ready to view" banners are only written down
  unset TMUX_PANE; DOCS=$TMUX_TMPDIR/docs; mkdir -p $DOCS
}
vw_end() {   # only the server of this test's state dir, through its own port and token
  [[ -n $TMUX_TMPDIR && $MT_STATE == $TMUX_TMPDIR/state ]] && vw stop >/dev/null 2>&1
  t_teardown
}
vw_open() {  # vw_open <file> [args] : sets URL BASE ID TOK
  URL=$(vw open "$@" 2>/dev/null) || return 1
  BASE=${URL%%/v/*}; ID=${${URL##*/v/}%%\?*}; TOK=${URL##*t=}
}
C() { curl -s --noproxy '*' --max-time 5 "$@"; }
code() { C -o /dev/null -w '%{http_code}' "$@"; }
post() {     # post <what> <json> [curl args] : a POST as the page sends it
  local what=$1 body=$2; shift 2
  C -X POST -H "Origin: $BASE" -H "X-MT-Token: $TOK" -H 'Content-Type: application/json' -d "$body" "$@" "$BASE/api/$what/$ID"
}
job_end() {  # job_end <job> : waits for the end of a feedback, prints "state|msg"
  local i out
  for i in {1..100}; do
    out=$(C "$BASE/api/job/$1?t=$TOK" | jq -r '.state + "|" + .msg')
    [[ $out == waiting* ]] || { print -r -- "$out"; return 0; }
    sleep 0.1
  done
  print -r -- "$out"
}
fake_tab() { # fake_tab <label> <state> [note] : a tab whose program writes what is typed into $GOT; sets PANE
  PANE=$(pid_of $1); GOT=$TMUX_TMPDIR/typed; : > $GOT
  tmux respawn-pane -kt "$PANE" "cat > $GOT"
  tmux set -p -t "$PANE" @state $2; print "$2|0|$3" > $MT_STATE/${PANE#%}
  sleep 0.2
}

test_viewer_serves_registered_files_by_id_only() {
  t_env; trap vw_end EXIT; vw_env
  print '# Hello\n\nbody text' > $DOCS/notes.md; print 'secret' > $DOCS/other.txt
  vw_open $DOCS/notes.md || return 1
  assert_has "$URL" "http://127.0.0.1:" 'loopback url' || return 1
  local page; page=$(C "$URL")
  assert_has "$page" "notes.md" 'file name' && assert_has "$page" "<h1>Hello</h1>" 'markdown rendered' &&
  assert_has "$page" 'id="fb"' 'feedback box' && assert_has "$page" "Save a copy" save && assert_has "$page" "Reveal in Finder" reveal || return 1
  assert_eq "$(code "$BASE/v/0123456789abcdef?t=$TOK")" 404 'unknown id' || return 1
  assert_eq "$(code --path-as-is "$BASE/v/../../../etc/passwd?t=$TOK")" 404 'dot-dot path' || return 1
  assert_eq "$(code "$BASE/raw/..%2f..%2f..%2fetc%2fpasswd?t=$TOK")" 404 'encoded dot-dot' || return 1
  assert_eq "$(code "$BASE/raw/$ID/..%2fother.txt?t=$TOK")" 404 'sibling file' || return 1
  assert_eq "$(code "$BASE$DOCS/other.txt?t=$TOK")" 404 'absolute path' || return 1
  assert_eq "$(code "$BASE/v/$ID?t=$TOK&path=$DOCS/other.txt")" 200 'path parameter ignored' || return 1
  assert_not_has "$(C "$BASE/v/$ID?t=$TOK&path=$DOCS/other.txt")" secret 'still the registered file' || return 1
  assert_eq "$(code "$BASE/raw/$ID?t=$TOK")" 404 'text is never served inline from this origin' || return 1
  assert_eq "$(C "$BASE/raw/$ID?t=$TOK&dl=1")" "$(<$DOCS/notes.md)" 'save a copy = the file' || return 1
  assert_has "$(C -D - -o /dev/null "$BASE/raw/$ID?t=$TOK&dl=1")" "attachment; filename*=UTF-8''notes.md" 'download name'
}

test_viewer_one_server_and_one_id_per_file() {
  t_env; trap vw_end EXIT; vw_env
  print a > $DOCS/a.txt; print b > $DOCS/b.txt
  vw_open $DOCS/a.txt || return 1; local base=$BASE id=$ID
  vw_open $DOCS/b.txt || return 1
  assert_eq "$BASE" "$base" 'same server' || return 1
  [[ $ID != $id ]] || { print "same id for two files"; return 1; }
  vw_open $DOCS/a.txt || return 1
  assert_eq "$ID" "$id" 'same file, same id' || return 1
  assert_eq "$(stat -f %Lp $MT_STATE/view/server.json)" 600 'token file is private' || return 1
  assert_has "$(vw list)" "b.txt" list
}

test_viewer_refuses_without_token_or_with_another_host() {
  t_env; trap vw_end EXIT; vw_env
  print x > $DOCS/a.txt; vw_open $DOCS/a.txt || return 1
  local p
  for p in /v/$ID /content/$ID /raw/$ID /api/stat/$ID /ping; do
    assert_eq "$(code "$BASE$p")" 403 "no token $p" || return 1
    assert_eq "$(code "$BASE$p?t=wrong")" 403 "wrong token $p" || return 1
    assert_eq "$(code "$BASE$p?dl=1&t=${TOK}x")" 403 "longer token $p" || return 1
  done
  assert_eq "$(code -H 'Host: evil.example' "$URL")" 403 'foreign Host (DNS rebinding)' || return 1
  assert_eq "$(code "$URL")" 200 'right token'
}

test_viewer_post_needs_token_and_same_origin() {
  t_env; trap vw_end EXIT; vw_env
  print x > $DOCS/a.txt; vw_open $DOCS/a.txt || return 1
  local u=$BASE/api/reveal/$ID j='Content-Type: application/json'
  assert_eq "$(code -X POST -H "X-MT-Token: $TOK" -H $j -d '{}' $u)" 403 'no Origin' || return 1
  assert_eq "$(code -X POST -H "X-MT-Token: $TOK" -H 'Origin: https://evil.example' -H $j -d '{}' $u)" 403 'foreign Origin' || return 1
  assert_eq "$(code -X POST -H "X-MT-Token: $TOK" -H 'Origin: null' -H $j -d '{}' $u)" 403 'sandboxed page (Origin null)' || return 1
  assert_eq "$(code -X POST -H "Origin: $BASE" -H $j -d '{}' $u)" 403 'no token' || return 1
  assert_eq "$(code -X POST -H "Origin: $BASE" -H $j -d '{}' "$u?t=$TOK")" 403 'token in the query is not enough' || return 1
  assert_eq "$(code "$u?t=$TOK")" 404 'GET never acts' || return 1
  [[ ! -e $MT_STATE/view/open.log ]] || { print "something was opened"; return 1; }
  assert_eq "$(post reveal '{}' | jq -r .ok)" true 'reveal' || return 1
  assert_eq "$(<$MT_STATE/view/open.log)" "-R ${DOCS:A}/a.txt" 'open -R on the registered file' || return 1
  print 'echo hi' > $DOCS/run.command; vw_open $DOCS/run.command || return 1
  assert_not_has "$(C "$URL")" 'id="openapp"' 'no button for something macOS would run' || return 1
  assert_eq "$(post openapp '{}' | jq -r .ok)" false 'refused on the server too' || return 1
  assert_eq "$(wc -l < $MT_STATE/view/open.log | tr -d ' ')" 1 'nothing else was opened'
}

test_viewer_registers_regular_files_only() {
  t_env; trap vw_end EXIT; vw_env
  local err
  vw open /dev/null 2>/dev/null && { print "device accepted"; return 1; }
  vw open $DOCS 2>/dev/null && { print "folder accepted"; return 1; }
  vw open $DOCS/missing.pdf 2>/dev/null && { print "missing file accepted"; return 1; }
  mkfifo $DOCS/pipe; vw open $DOCS/pipe 2>/dev/null && { print "fifo accepted"; return 1; }
  [[ ! -e $MT_STATE/view/files.json ]] || { print "a refused file was registered"; return 1; }
  print real > $DOCS/real.txt; ln -s real.txt $DOCS/link.txt
  vw_open $DOCS/link.txt || return 1
  assert_eq "$(jq -r ".\"$ID\".path" $MT_STATE/view/files.json)" "${DOCS:A}/real.txt" 'real path kept' || return 1
  err=$(vw open $DOCS/real.txt --pane %999 2>&1 >/dev/null)
  assert_has "$err" "not found" 'unknown tab is said'
}

test_viewer_html_is_sandboxed() {
  t_env; trap vw_end EXIT; vw_env
  print '<h1>page</h1><script>fetch("/api/feedback/x")</script>' > $DOCS/p.html
  vw_open $DOCS/p.html || return 1
  local page frame head; page=$(C "$URL")
  frame=${${page#*<iframe }%%>*}
  assert_has "$frame" 'sandbox="allow-scripts"' 'sandbox attribute' || return 1
  assert_not_has "$frame" allow-same-origin 'opaque origin' || return 1
  assert_not_has "$frame" "$TOK" 'the frame url carries no token' || return 1
  assert_not_has "$page" '<h1>page</h1>' 'never inlined in the viewer page' || return 1
  local src=${${frame#*src=\"}%%\"*}
  head=$(C -D - "$BASE$src")
  assert_has "$head" "Content-Security-Policy: sandbox allow-scripts" 'sandbox header' || return 1
  assert_not_has "$head" allow-same-origin 'header: opaque origin' || return 1
  assert_has "$head" '<h1>page</h1>' 'the page itself' || return 1
  assert_eq "$(code "$BASE/html/$ID/wrongkey")" 404 'wrong key' || return 1
  assert_eq "$(code "$BASE/html/$ID/$TOK")" 404 'the token is not the key' || return 1
  assert_eq "$(code "$BASE/raw/$ID?t=$TOK")" 404 'html never inline from the viewer origin' || return 1
  assert_has "$(C -D - -o /dev/null "$URL")" "script-src 'nonce-" 'viewer page: only its own script' || return 1
  print '<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>' > $DOCS/i.svg
  vw_open $DOCS/i.svg || return 1
  assert_has "$(C -D - -o /dev/null "$BASE/raw/$ID?t=$TOK")" "Content-Security-Policy: sandbox" 'svg opened directly cannot script'
}

test_viewer_escapes_markdown_text_and_names() {
  t_env; trap vw_end EXIT; vw_env
  local bad='<script>alert(1)</script>' page f
  print -r -- "# T $bad"$'\n\n'"para $bad [l](javascript:alert(1)) <img src=x onerror=alert(2)>"$'\n\n```\n'"$bad"$'\n```\n\n| a |\n|---|\n| '"$bad |" > $DOCS/a.md
  print -r -- "$bad {{token}}" > $DOCS/a.txt
  print -r -- "a,b"$'\n'"1,$bad" > $DOCS/a.csv
  print -r -- "{\"k\": \"$bad\"}" > $DOCS/a.json
  print -r -- "$bad" > "$DOCS/x<img src=x onerror=alert(3)>.log"
  for f in a.md a.txt a.csv a.json "x<img src=x onerror=alert(3)>.log"; do
    vw_open "$DOCS/$f" || return 1
    page=$(C "$URL")
    assert_has "$page" '&lt;script&gt;alert(1)&lt;/script&gt;' "escaped in $f" || return 1
    assert_not_has "$page" '<script>alert' "no live script from $f" || return 1
    assert_not_has "$page" '<img src=x' "no live tag from $f" || return 1
    assert_not_has "$(C "$BASE/content/$ID?t=$TOK" | jq -r .html)" '<script>alert' "reload fragment of $f" || return 1
  done
  vw_open $DOCS/a.md
  assert_not_has "$(C "$URL")" 'href="javascript' 'no javascript link' || return 1
  vw_open $DOCS/a.txt
  assert_has "$(C "$URL")" '{{token}}' 'placeholders in a file stay text'
}

test_viewer_shows_each_type() {
  t_env; trap vw_end EXIT; vw_env
  printf '%%PDF-1.4\n' > $DOCS/r.pdf; printf 'GIF89a' > $DOCS/i.gif; printf '\0\1\2' > $DOCS/b.bin
  print 'a;b\n1;2' > $DOCS/t.csv; print -- '- one\n- two\n\n[site](https://example.com)' > $DOCS/l.md
  vw_open $DOCS/r.pdf; assert_has "$(C "$URL")" "<iframe class=\"doc\" src=\"/raw/$ID?t=" 'pdf frame' || return 1
  assert_has "$(C -D - -o /dev/null "$BASE/raw/$ID?t=$TOK")" "Content-Type: application/pdf" 'pdf type' || return 1
  vw_open $DOCS/i.gif; assert_has "$(C "$URL")" "<img src=\"/raw/$ID?t=" image || return 1
  vw_open $DOCS/b.bin; assert_has "$(C "$URL")" "No preview for this type" 'card for the rest' || return 1
  vw_open $DOCS/t.csv; assert_has "$(C "$URL")" "<th>a</th><th>b</th>" 'csv table' || return 1
  vw_open $DOCS/l.md; assert_has "$(C "$URL")" "<ul><li>one</li><li>two</li></ul>" 'list' || return 1
  assert_has "$(C "$URL")" '<a href="https://example.com" target="_blank" rel="noopener noreferrer">site</a>' link
}

test_viewer_reload_follows_the_file() {
  t_env; trap vw_end EXIT; vw_env
  print 'first version' > $DOCS/a.txt; vw_open $DOCS/a.txt || return 1
  local s1 s2; s1=$(C "$BASE/api/stat/$ID?t=$TOK" | jq -r .sig)
  assert_has "$(C "$URL")" "data-sig=\"$s1\"" 'page knows its version' || return 1
  assert_eq "$(C "$BASE/api/stat/$ID?t=$TOK" | jq -r .sig)" "$s1" 'unchanged file, same signature' || return 1
  sleep 0.05; print 'second version, longer' > $DOCS/a.txt
  s2=$(C "$BASE/api/stat/$ID?t=$TOK" | jq -r .sig)
  [[ $s2 != $s1 ]] || { print "signature did not change"; return 1; }
  assert_has "$(C "$BASE/content/$ID?t=$TOK" | jq -r .html)" "second version" 'new content' || return 1
  assert_eq "$(C "$BASE/content/$ID?t=$TOK" | jq -r .sig)" "$s2" 'fragment carries the new signature' || return 1
  rm $DOCS/a.txt
  assert_eq "$(C "$BASE/api/stat/$ID?t=$TOK" | jq -r .exists)" false 'deleted file' || return 1
  assert_has "$(C "$BASE/content/$ID?t=$TOK" | jq -r .html)" "no longer there" 'says so'
}

test_viewer_server_ends_by_itself_when_unused() {
  t_env; trap vw_end EXIT; vw_env 1.5
  print x > $DOCS/a.txt; vw_open $DOCS/a.txt || return 1
  local pid=$(jq -r .pid $MT_STATE/view/server.json) i
  for i in {1..6}; do C -o /dev/null "$BASE/api/stat/$ID?t=$TOK"; sleep 0.5; done     # an open viewer keeps asking
  kill -0 $pid 2>/dev/null || { print "ended while a viewer was open"; return 1; }
  for i in {1..50}; do kill -0 $pid 2>/dev/null || break; sleep 0.1; done
  kill -0 $pid 2>/dev/null && { print "still running after the idle time"; return 1; }
  [[ ! -e $MT_STATE/view/server.json ]] || { print "server.json left behind"; return 1; }
  assert_eq "$(code "$URL")" 000 'port closed' || return 1
  local old=$TOK; vw_open $DOCS/a.txt || return 1                                     # started again on demand
  assert_eq "$(code "$URL")" 200 'new server' || return 1
  [[ $TOK != $old ]] || { print "token reused"; return 1; }
}

test_viewer_feedback_is_typed_into_the_idle_tab() {
  export MT_VIEW_NOOPEN=1; t_setup; trap vw_end EXIT; vw_env 120 20
  fake_tab T1 working
  print '# notes' > $DOCS/notes.md
  cd $DOCS && vw_open notes.md --pane $PANE || return 1
  assert_has "$(C "$URL")" "Feedback to T1" 'box names the tab' || return 1
  local job; job=$(post feedback '{"text":"make it shorter\nand \u001b[201~ bolder"}' | jq -r .job)
  sleep 2.5
  assert_eq "$(<$GOT)" "" 'waits while the tab works' || return 1
  assert_has "$(C "$BASE/api/job/$job?t=$TOK" | jq -r .msg)" "T1 is working" 'page is told why' || return 1
  tmux set -p -t "$PANE" @state review; print "review|0|answer" > $MT_STATE/${PANE#%}
  assert_eq "$(job_end $job)" "sent|Sent to T1." 'result for the page' || return 1
  sleep 0.8
  assert_has "$(<$GOT)" "Feedback on notes.md: make it shorter" 'prompt with the relative path' || return 1
  assert_has "$(<$GOT)" "and [201~ bolder" 'second line, escape character removed' || return 1
  assert_not_has "$(<$GOT)" $'\e' 'no control character typed' || return 1
  assert_eq "$(tmux show -pv -t "$PANE" @state)" review 'tab state untouched' || return 1
  assert_has "$(<$MT_STATE/view/feedback.log)" '"result": "sent"' log || return 1
  assert_eq "$(post feedback '{"text":"  "}' | jq -r .msg)" "Not sent: empty." 'empty text'
}

test_viewer_feedback_never_goes_to_a_permission_prompt_shell_or_dead_tab() {
  export MT_VIEW_NOOPEN=1; t_setup; trap vw_end EXIT; vw_env 120 2
  print x > $DOCS/a.txt
  fake_tab T1 input permission
  vw_open $DOCS/a.txt --pane $PANE || return 1
  local out; out=$(job_end $(post feedback '{"text":"hello"}' | jq -r .job))
  assert_has "$out" "failed|Not sent: T1 waits on a permission prompt" 'permission prompt' || return 1
  assert_eq "$(<$GOT)" "" 'nothing typed into the prompt' || return 1
  tmux copy-mode -t "$PANE"; tmux set -p -t "$PANE" @state review; print "review|0|answer" > $MT_STATE/${PANE#%}
  out=$(job_end $(post feedback '{"text":"hello"}' | jq -r .job))
  assert_has "$out" "failed|Not sent: T1 is in copy mode" 'copy mode' || return 1
  tmux send-keys -t "$PANE" -X cancel
  local shell=$(pid_of T3)                                  # a plain shell tab
  tmux set -p -t "$shell" @state review; print "review|0|answer" > $MT_STATE/${shell#%}
  vw_open $DOCS/a.txt --pane $shell || return 1
  out=$(job_end $(post feedback '{"text":"rm -rf nothing"}' | jq -r .job))
  assert_has "$out" "failed|Not sent: T3 is back at a shell prompt" shell || return 1
  assert_not_has "$(tmux capture-pane -p -t "$shell")" "rm -rf nothing" 'nothing typed into the shell' || return 1
  vw_open $DOCS/a.txt --pane $PANE || return 1
  tmux kill-pane -t "$PANE"
  out=$(job_end $(post feedback '{"text":"hello"}' | jq -r .job))
  assert_has "$out" "failed|Not sent: the tab that opened this file ($PANE) is closed" 'dead tab' || return 1
  vw_open $DOCS/a.txt || return 1                           # opened outside a tab
  out=$(job_end $(post feedback '{"text":"hello"}' | jq -r .job))
  assert_has "$out" "not opened from a board tab" 'no tab' || return 1
  assert_eq "$(grep -c '"result": "failed"' $MT_STATE/view/feedback.log)" 5 'every refusal is logged'
}

test_viewer_last_opens_what_the_turn_wrote() {
  export MT_VIEW_NOOPEN=1; t_setup; trap vw_end EXIT; vw_env
  local pane=$(pid_of T1) other=$(pid_of T3)
  print old > $DOCS/old.md; sleep 0.1; print new > $DOCS/report.html
  print -r -- "{\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$DOCS/old.md\"}}" | TMUX_PANE=$pane "$ROOT/state-hook.py" PostToolUse
  print -r -- "{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$DOCS/report.html\"}}" | TMUX_PANE=$pane "$ROOT/state-hook.py" PostToolUse
  print -r -- "{\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$DOCS/deleted.md\"}}" | TMUX_PANE=$pane "$ROOT/state-hook.py" PostToolUse
  URL=$(vw last $pane 2>/dev/null) || return 1
  assert_has "$(C "$URL")" "report.html" 'most recent file' || return 1
  tmux set -p -t "$other" @llm_run test-run
  print -r -- "{\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"apply_patch\",\"cwd\":\"$DOCS\",\"tool_input\":{\"command\":\"*** Begin Patch\\n*** Update File: old.md\\n@@\\n-old\\n+new\\n*** End Patch\"}}" |
    TMUX_PANE=$other MT_LLM_RUN=test-run "$ROOT/codex-hook.py"
  URL=$(vw last $other 2>/dev/null) || return 1
  assert_has "$(C "$URL")" "old.md" 'codex patch' || return 1
  print '{}' | TMUX_PANE=$pane "$ROOT/state-hook.py" UserPromptSubmit
  vw last $pane 2>/dev/null && { print "a new turn keeps the old files"; return 1; }
  return 0
}

test_viewer_settings() {
  t_env; trap vw_end EXIT; vw_env
  print x > $DOCS/a.txt
  assert_eq "$("$ROOT/settings.sh" get view.enabled)" true 'on by default' || return 1
  assert_eq "$("$ROOT/settings.sh" get view.browser)" auto 'browser' || return 1
  "$ROOT/settings.sh" set view.enabled false
  local err; err=$(vw open $DOCS/a.txt 2>&1) && { print "opened while switched off"; return 1; }
  assert_has "$err" "switched off" 'says how to switch it on' || return 1
  [[ ! -e $MT_STATE/view/server.json ]] || { print "server started while off"; return 1; }
  "$ROOT/settings.sh" set view.enabled true; vw_open $DOCS/a.txt
}

rect() { /usr/bin/python3 -I -c 'import sys, json; sys.path.insert(0, sys.argv[1]); import view; print(*view.place_rect(*json.loads(sys.argv[2])))' "$ROOT" "$1"; }
test_viewer_rectangle_over_the_tab() {
  local scr='[[0,25,1728,1050]]' win='[100,50,1010,638]'      # 202 x 61 cells of 5 x 10 points under a 28 point title bar
  assert_eq "$(rect "[\"tab\",$win,[101,10,100,51,202,61],$scr]")" "605 178 560 640" 'narrow tab: minimum size from its top-left' || return 1
  assert_eq "$(rect "[\"tab\",[0,25,1728,1050],[0,0,150,61,202,61],$scr]")" "0 53 1283 1022" 'the tab rectangle, below the title bar' || return 1
  assert_eq "$(rect "[\"window\",$win,[101,10,100,51,202,61],$scr]")" "100 50 1010 640" 'whole Terminal window (minimum height)' || return 1
  assert_eq "$(rect "[\"tab\",[900,500,828,575],[100,30,102,31,202,61],$scr]")" "1168 435 560 640" 'pushed back inside the screen' || return 1
  assert_eq "$(rect "[\"tab\",[0,25,500,400],[0,0,202,61,202,61],[[0,25,500,400]]]")" "0 25 500 400" 'never larger than the screen' || return 1
  assert_eq "$(rect "[\"tab\",[2000,100,1000,700],[0,0,101,61,202,61],[[0,25,1728,1050],[1728,0,1920,1080]]]")" "2000 128 560 672" 'stays on the second screen' || return 1
  assert_eq "$(rect "[\"tab\",$win,[101,10,100,51,202,61],[]]")" "605 178 560 640" 'no screen known: no clamp'
}

vw_board() {  # a board whose tmux server already knows that nothing may open (its hooks run view.py sync), with a client on it
  export MT_VIEW_NOOPEN=1 MT_NOTIFY_FRONT=Terminal; t_setup; vw_env "$@"
  export MT_NOTIFY_LOG=$TMUX_TMPDIR/notify.log; : > $MT_NOTIFY_LOG
  (sleep 60 | tmux -C attach -t board >/dev/null 2>&1 &); sleep 0.4
  WLOG=$MT_STATE/view/window.log
}
wlines() { [[ -f $WLOG ]] && wc -l < $WLOG | tr -d ' ' || print 0; }
wwait() { local i; for i in {1..50}; do [[ $(wlines) == $1 ]] && return 0; sleep 0.1; done; print "expected $1 window command(s), got $(wlines)"; return 1; }
wstate() { C "$BASE/api/windows?t=$TOK" | jq -r ".\"$ID\" | (.state // \"none\") + \" \" + ((.live // 0) | tostring)"; }
swait() { local i; for i in {1..60}; do [[ "$(wstate)" == "$1" ]] && return 0; sleep 0.1; done; print "window state [$(wstate)], expected [$1]"; return 1; }
page_on() {   # stands in for the viewer page of $ID: the connection a window keeps open; sets PAGE (its pid)
  curl -s -N --noproxy '*' "$BASE/api/events/$ID?t=$TOK" > $TMUX_TMPDIR/events 2>/dev/null &
  PAGE=$!; swait "shown 1"
}

test_viewer_show_hide_decision() {
  local d
  d() { /usr/bin/python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import view; a = sys.argv[2:]; print(view.decide(a[0], a[1], a[2] == "1", a[3] == "1", a[4] == "1"))' "$ROOT" "$@"; }
  #                 setting state   live selected on_screen
  assert_eq "$(d tab pending 0 1 1)" show 'its tab is selected: the waiting window shows' || return 1
  assert_eq "$(d tab pending 0 0 1)" None 'another tab of the board: it waits' || return 1
  assert_eq "$(d tab shown 1 0 1)" park 'the owner leaves the tab: hidden' || return 1
  assert_eq "$(d tab shown 1 0 0)" park 'another board: hidden' || return 1
  assert_eq "$(d tab parked 0 1 1)" show 'back on the tab: shown again' || return 1
  assert_eq "$(d tab shown 1 1 1)" None 'already there: nothing (no bounce when Terminal gets the focus back)' || return 1
  assert_eq "$(d tab closed 0 1 1)" None 'closed by the owner: stays closed' || return 1
  assert_eq "$(d board pending 0 0 1)" show 'board: any tab of the board on screen' || return 1
  assert_eq "$(d board shown 1 0 0)" park 'board: hidden with its board' || return 1
  assert_eq "$(d always pending 0 0 0)" show 'always' || return 1
  assert_eq "$(d always shown 1 0 0)" None 'always: never hidden'
}

test_viewer_open_waits_and_notifies_once() {
  vw_board; trap vw_end EXIT
  local pane=$(pid_of T3) n
  tmux select-pane -t $(pid_of T1); tmux set -p -t $pane @name resume
  print x > $DOCS/resume.txt
  vw_open $DOCS/resume.txt --pane $pane || return 1
  for n in {1..40}; do [[ -s $MT_NOTIFY_LOG ]] && break; sleep 0.1; done
  assert_eq "$(wlines)" 0 'nothing opens while the owner is elsewhere' || return 1
  assert_eq "$(wstate)" "pending 0" 'the window waits' || return 1
  assert_has "$(<$MT_NOTIFY_LOG)" "T3 · resume: resume.txt is ready to view" 'notification' || return 1
  assert_has "$(<$MT_NOTIFY_LOG)" "select-pane -t $pane" 'its click goes to the tab' || return 1
  assert_has "$(<$MT_NOTIFY_LOG)" "view.py" 'and shows the window' || return 1
  assert_has "$(<$MT_NOTIFY_LOG)" "/app/icon-options/option_10.png" 'with the board logo' || return 1
  vw_open $DOCS/resume.txt --pane $pane || return 1; sleep 0.8
  assert_eq "$(wc -l < $MT_NOTIFY_LOG | tr -d ' ')" 1 'same file again within a minute: no second notification' || return 1
  : > $MT_NOTIFY_LOG; tmux select-pane -t $pane; wwait 1 || return 1          # the owner is on the tab now
  page_on || return 1
  print y > $DOCS/other.txt; vw_open $DOCS/other.txt --pane $pane || return 1
  for n in {1..40}; do [[ -s $MT_NOTIFY_LOG ]] && break; sleep 0.1; done
  assert_has "$(<$MT_NOTIFY_LOG)" "other.txt is ready to view" 'on the tab already: the banner is the sign' || return 1
  assert_eq "$(wlines)" 1 'and still no window by itself' || return 1
  kill $PAGE 2>/dev/null; true
}

test_viewer_window_follows_its_tab() {
  vw_board; trap vw_end EXIT
  local pane=$(pid_of T3) l t w h want line
  export MT_VIEW_GEOM='{"window":[100,50,1414,882],"screens":[[0,25,1728,1050]],"client":[202,61]}'
  tmux set-environment -g MT_VIEW_GEOM "$MT_VIEW_GEOM"                       # the hooks run inside the tmux server
  tmux select-pane -t $(pid_of T1)
  print x > $DOCS/a.txt; vw_open $DOCS/a.txt --pane $pane || return 1
  sleep 0.5; assert_eq "$(wlines)" 0 'waits' || return 1
  tmux select-pane -t $pane; wwait 1 || return 1                             # the hook, not a command of the test
  read l t w h <<< "$(tmux display -p -t $pane '#{pane_left} #{pane_top} #{pane_width} #{pane_height}')"
  want=($(rect "[\"tab\",[100,50,1414,882],[$l,$t,$w,$h,202,61],[[0,25,1728,1050]]]"))
  line=$(tail -1 $WLOG)
  assert_has "$line" "open -n -a " 'in front: the owner asked by selecting the tab' || return 1
  assert_has "$line" "--user-data-dir=${MT_STATE:A}/view/chrome " "the viewer's own Chrome, never the owner's" || return 1
  assert_has "$line" "--no-first-run" 'quiet profile' || return 1
  assert_has "$line" "--app=$URL --window-size=$want[3],$want[4] --window-position=$want[1],$want[2]" 'over the tab' || return 1
  (( want[1] > 100 && want[3] >= 560 && want[4] >= 640 )) || { print "odd rectangle: $want"; return 1; }
  page_on || return 1
  vw sync; sleep 0.3; assert_eq "$(wlines)" 1 'shown already: nothing more' || return 1
  tmux select-pane -t $(pid_of T1); swait "parked 1" || return 1             # the owner leaves the tab
  for l in {1..30}; do grep -q '^data: close' $TMUX_TMPDIR/events && break; sleep 0.1; done
  assert_has "$(<$TMUX_TMPDIR/events)" "data: close" 'the window is told to close' || return 1
  kill $PAGE; swait "parked 0" || return 1
  assert_eq "$(wlines)" 1 'hidden: nothing opened' || return 1
  tmux select-pane -t $pane; wwait 2 || return 1                             # back on the tab: shown again
  page_on || return 1
  kill $PAGE; swait "none 0" || return 1                                     # closed by the owner (no order to close)
  tmux select-pane -t $(pid_of T1); tmux select-pane -t $pane; sleep 0.8
  assert_eq "$(wlines)" 2 'closed by the owner: it stays closed' || return 1
  TMUX_PANE=$pane vw show; wwait 3 || return 1                               # Ctrl-b V
  assert_has "$(tmux list-keys -T prefix V)" "view.py' show" 'Ctrl-b V is bound'
}

test_viewer_place_and_show_settings() {
  vw_board; trap vw_end EXIT
  local pane=$(pid_of T3)
  export MT_VIEW_GEOM='{"window":[100,50,1414,882],"screens":[[0,25,1728,1050]],"client":[202,61]}'
  tmux select-pane -t $(pid_of T1)
  print x > $DOCS/a.txt; print y > $DOCS/b.txt; print z > $DOCS/c.txt
  assert_eq "$("$ROOT/settings.sh" get view.place) $("$ROOT/settings.sh" get view.show)" "tab tab" defaults || return 1
  "$ROOT/settings.sh" set view.show '"always"'; "$ROOT/settings.sh" set view.place '"window"'
  vw_open $DOCS/a.txt --pane $pane || return 1; wwait 1 || return 1
  assert_has "$(tail -1 $WLOG)" "--window-size=1414,882 --window-position=100,50" 'always + window: at once, over the Terminal window' || return 1
  "$ROOT/settings.sh" set view.place '"free"'
  vw_open $DOCS/b.txt --pane $pane || return 1; wwait 2 || return 1
  assert_has "$(tail -1 $WLOG)" "--window-size=1100,1000" 'free: size as before' && assert_not_has "$(tail -1 $WLOG)" "window-position" 'free: no position' || return 1
  "$ROOT/settings.sh" set view.show '"board"'; "$ROOT/settings.sh" set view.place '"tab"'
  vw_open $DOCS/c.txt --pane $pane || return 1; sleep 0.3
  assert_not_has "$(<$WLOG)" "--app=$URL " 'board: open still waits' || return 1
  vw sync; sleep 0.3
  assert_has "$(grep -- "--app=$URL " $WLOG)" "window-position" 'board: shown while its board is on screen, whatever the tab' || return 1
  "$ROOT/settings.sh" set view.browser '"default"'; print d > $DOCS/d.txt
  vw_open $DOCS/d.txt --pane $pane || return 1; sleep 0.3
  assert_eq "$(tail -1 $WLOG)" "open -g $URL" 'default browser: a background tab, never in front' || return 1
  "$ROOT/settings.sh" set view.browser '"auto"'; print e > $DOCS/e.txt
  vw_open $DOCS/e.txt || return 1                                            # not opened from a tab: nothing to follow
  assert_has "$(tail -1 $WLOG)" "open -n -a " 'no tab: at once' && assert_has "$(tail -1 $WLOG)" "--app=$URL " 'that file'
}

test_viewer_notify_send_carries_the_logo() {
  t_env; trap t_teardown EXIT
  export MT_NOTIFY_LOG=$TMUX_TMPDIR/notify.log
  MT_NOTIFIER=/usr/bin/true /usr/bin/python3 -I "$ROOT/notify.py" send --title "CRM - B&Y Beyond" --subtitle "3 replies" --message "Open the inbox" \
    --icon "$ROOT/app/icon-options/option_10.png" --open "http://127.0.0.1:8000/inbox"
  assert_eq "$(<$MT_NOTIFY_LOG)" "CRM - B&Y Beyond"$'\t'"3 replies"$'\t'"Open the inbox"$'\t'"/usr/bin/open http://127.0.0.1:8000/inbox"$'\t'"$ROOT/app/icon-options/option_10.png"$'\t'"terminal-notifier" 'what would be sent' || return 1
  local stub=$TMUX_TMPDIR/tn; print '#!/bin/zsh\nprintf "%s\\n" "$@" > '"$TMUX_TMPDIR/tn.args" > $stub; chmod +x $stub
  unset MT_NOTIFY_LOG
  MT_NOTIFIER=$stub /usr/bin/python3 -I "$ROOT/notify.py" send --title T --message M --icon "$ROOT/app/icon-options/option_10.png"
  assert_has "$(<$TMUX_TMPDIR/tn.args)" "-contentImage"$'\n'"$ROOT/app/icon-options/option_10.png" 'the picture reaches the notifier' || return 1
  assert_not_has "$(<$TMUX_TMPDIR/tn.args)" "-execute" 'no click command without --open'
}

test_viewer_rectangle_on_a_full_screen_terminal() {
  local scr='[[0,25,1440,875]]' full='[[0,0,1440,900]]' py
  py() { /usr/bin/python3 -I -c 'import sys, json; sys.path.insert(0, sys.argv[1]); import view; a = json.loads(sys.argv[2]); print(*view.place_rect(*a[:4], full=a[4]))' "$ROOT" "$1"; }
  # 144 x 60 cells of 10 x 15 points when the window is the whole screen: no title bar to step over
  assert_eq "$(py "[\"tab\",[0,0,1440,900],[72,20,72,40,144,60],$scr,$full]")" "720 260 720 640" 'full screen: no title-bar offset, bottom row reaches the screen edge' || return 1
  assert_eq "$(py "[\"tab\",[0,0,1440,900],[0,0,72,60,144,60],$scr,$full]")" "0 0 720 900" 'full screen: the whole height is usable (no menu bar)' || return 1
  assert_eq "$(py "[\"window\",[0,0,1440,900],[0,0,72,60,144,60],$scr,$full]")" "0 0 1440 900" 'window mode: the whole screen' || return 1
  assert_eq "$(py "[\"tab\",[0,25,1440,875],[0,0,72,60,144,60],$scr,$full]")" "0 53 720 847" 'a normal window that fills the desktop keeps its title bar' || return 1
  assert_eq "$(py "[\"tab\",[1440,0,1920,1080],[96,0,96,60,192,60],[[0,25,1440,875],[1440,25,1920,1055]],[[0,0,1440,900],[1440,0,1920,1080]]]")" "2400 0 960 1080" 'full screen on the second display'
}

test_viewer_browser_choice() {
  local p
  p() { /usr/bin/python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import view; print(view.pick_browser(sys.argv[2], sys.argv[3] == "1", sys.argv[4] == "1"))' "$ROOT" "$@"; }
  #               setting app chrome
  assert_eq "$(p auto 1 1)" native 'auto: the native viewer when it is installed' || return 1
  assert_eq "$(p auto 0 1)" chrome 'auto: else its own Chrome' || return 1
  assert_eq "$(p auto 0 0)" default 'auto: else the default browser' || return 1
  assert_eq "$(p native 0 1)" chrome 'native asked, not installed: Chrome' || return 1
  assert_eq "$(p chrome 1 1)" chrome 'chrome asked' || return 1
  assert_eq "$(p chrome 1 0)" default 'chrome asked, not installed' || return 1
  assert_eq "$(p default 1 1)" default 'default asked' || return 1
  assert_eq "$(p nonsense 1 1)" native 'unknown value = auto' || return 1
  t_env; trap vw_end EXIT; vw_env
  print x > $DOCS/a.txt; vw_open $DOCS/a.txt || return 1
  assert_has "$(<$MT_STATE/view/window.log)" "open -n -a " 'tests without MT_VIEWER_APP never pick an installed viewer app'
}

shell() { C "$BASE/api/shell?t=$TOK&seq=-1&app=${1:-4242}"; }     # what the viewer app is told (the test stands in for it)
test_viewer_native_panel_follows_its_tab() {
  vw_board; trap vw_end EXIT
  local pane=$(pid_of T3) app=$TMUX_TMPDIR/Viewer.app l t w h want
  mkdir -p $app/Contents/MacOS; print '#!/bin/sh' > $app/Contents/MacOS/MultitaskTmuxViewer; chmod +x $app/Contents/MacOS/MultitaskTmuxViewer
  export MT_VIEWER_APP=$app MT_VIEW_GEOM='{"window":[0,0,1414,915],"screens":[[0,25,1414,890]],"full":[[0,0,1414,915]],"client":[202,61]}'
  tmux set-environment -g MT_VIEWER_APP $app; tmux set-environment -g MT_VIEW_GEOM "$MT_VIEW_GEOM"     # for the hooks
  tmux select-pane -t $(pid_of T1)
  print x > $DOCS/a.txt; vw_open $DOCS/a.txt --pane $pane || return 1
  for l in {1..40}; do [[ -s $MT_NOTIFY_LOG ]] && break; sleep 0.1; done
  assert_has "$(<$MT_NOTIFY_LOG)" "a.txt is ready to view" 'elsewhere: a notification' || return 1
  assert_eq "$(wstate)" "pending 0" 'and no panel' || return 1
  tmux select-pane -t $pane; swait "shown 0" || return 1                    # the hook
  read l t w h <<< "$(tmux display -p -t $pane '#{pane_left} #{pane_top} #{pane_width} #{pane_height}')"
  want=($(/usr/bin/python3 -I -c 'import sys, json; sys.path.insert(0, sys.argv[1]); import view; a = json.loads(sys.argv[2]); print(*view.place_rect("tab", [0,0,1414,915], a, [[0,25,1414,890]], full=[[0,0,1414,915]]))' "$ROOT" "[$l,$t,$w,$h,202,61]"))
  assert_eq "$(shell | jq -c '.panels[0] | [.id, .visible, .frame, .title]')" "[\"$ID\",true,[$want[1],$want[2],$want[3],$want[4]],\"a.txt\"]" 'the app is told: this panel, over the tab' || return 1
  assert_has "$(shell | jq -r '.panels[0].url')" "$BASE/v/$ID?t=" 'on the viewer page' || return 1
  assert_eq "$(( want[2] )) $(( want[2] + want[4] <= 915 ))" "$(( t * 15 )) 1" 'full-screen terminal: rows start at the top of the screen' || return 1
  assert_has "$(<$WLOG)" "viewer --state ${MT_STATE:A}/view" 'the app is started (none was connected)' || return 1
  assert_not_has "$(<$WLOG)" "Google Chrome" 'no Chrome window' || return 1
  assert_eq "$(shell 999 | jq -c .quit)" true 'a second app is sent away' || return 1
  local n=$(wlines); vw sync; sleep 0.3
  assert_eq "$(wlines)" "$n" 'the app answers: it is not started again' || return 1
  tmux select-pane -t $(pid_of T1); swait "parked 0" || return 1
  assert_eq "$(shell | jq -c '[.quit, .panels[0].visible]')" "[false,false]" 'another tab: the panel is hidden, kept' || return 1
  tmux select-pane -t $pane; swait "shown 0" || return 1
  assert_eq "$(shell | jq -c '.panels[0].visible')" true 'back on the tab: shown again' || return 1
  : > $MT_NOTIFY_LOG; print y > $DOCS/b.txt; vw_open $DOCS/b.txt --pane $pane || return 1; sleep 0.6
  assert_eq "$(wstate)" "shown 0" 'on the tab with Terminal in front: the panel shows at once' || return 1
  assert_eq "$(<$MT_NOTIFY_LOG)" "" 'without a notification' || return 1
  assert_eq "$(shell | jq -c '.panels | length')" 2 'two panels' || return 1
  post shell '{"closed": true}' >/dev/null; swait "none 0" || return 1       # the app reports: closed by the owner
  tmux select-pane -t $(pid_of T1); tmux select-pane -t $pane; sleep 0.6
  assert_eq "$(wstate)" "none 0" 'closed by the owner: stays closed' || return 1
  assert_eq "$(post shell '{"show": true, "frame": "0,0"}' -o /dev/null -w '%{http_code}')" 400 'a frame is four numbers'
}

test_viewer_native_notifier_gets_argument_lists() {
  t_setup; trap t_teardown EXIT
  local p=$(pid_of T1) nb=$TMUX_TMPDIR/nb tn=$TMUX_TMPDIR/tn spec
  print '#!/bin/zsh\nprint -r -- "$@" >> '"$TMUX_TMPDIR/nb.args"'; cp "$2" '"$TMUX_TMPDIR/nb.spec"'; exit ${NB_RC:-0}' > $nb
  print '#!/bin/zsh\nprint -r -- "$@" >> '"$TMUX_TMPDIR/tn.args" > $tn; chmod +x $nb $tn
  export MT_NOTIFIER_NATIVE=$nb MT_NOTIFIER=$tn MT_NOTIFY_FRONT=Safari
  /usr/bin/python3 -I "$ROOT/notify.py" $p review deliverable
  assert_has "$(tail -1 $MT_NOTIFY_LOG)" $'\tnative:board' 'the log names the backend' || return 1
  unset MT_NOTIFY_LOG
  /usr/bin/python3 -I "$ROOT/notify.py" $p view 'a"; open -a Calculator; ".pdf'
  spec=$MT_STATE/notify/mt-${p#%}-view.json
  assert_eq "$(<$TMUX_TMPDIR/nb.args)" "post $spec" 'the notifier app is called with a spec file, nothing else' || return 1
  assert_eq "$(jq -r .group $TMUX_TMPDIR/nb.spec)" "mt-${p#%}-view" 'group = one banner per tab' || return 1
  assert_has "$(jq -r .message $TMUX_TMPDIR/nb.spec)" 'open -a Calculator' 'the text is only text' || return 1
  assert_eq "$(jq -c '.click[1:3]' $TMUX_TMPDIR/nb.spec | sed 's|/opt/homebrew/bin/tmux|tmux|g')" "[[\"tmux\",\"select-window\",\"-t\",\"$p\"],[\"tmux\",\"select-pane\",\"-t\",\"$p\"]]" 'click = programs with arguments' || return 1
  assert_eq "$(jq -c '.click[0], .click[-1]' $TMUX_TMPDIR/nb.spec | tr '\n' ' ')" "[\"$ROOT/ws.sh\",\"switch\",\"board\"] [\"$ROOT/view.py\",\"sync\"] " 'board first, viewer last' || return 1
  assert_eq "$(jq -r '.click | map(type) | unique | join(",")' $TMUX_TMPDIR/nb.spec)" array 'no shell line anywhere' || return 1
  assert_eq "$(jq -r .env.MT_STATE $TMUX_TMPDIR/nb.spec)" "$MT_STATE" 'the commands get the state folder' || return 1
  [[ ! -e $TMUX_TMPDIR/tn.args ]] || { print "terminal-notifier was called too"; return 1; }
  NB_RC=3 /usr/bin/python3 -I "$ROOT/notify.py" $p view other.pdf          # not allowed yet: the next backend
  assert_has "$(<$TMUX_TMPDIR/tn.args)" "other.pdf is ready to view" 'refused: terminal-notifier takes over' || return 1
  : > $TMUX_TMPDIR/nb.args
  /usr/bin/python3 -I "$ROOT/notify.py" send --app crm --title "CRM - B&Y Beyond" --message "3 replies" --open "http://127.0.0.1:8000/inbox"
  assert_eq "$(<$TMUX_TMPDIR/nb.args)" "post $MT_STATE/notify/mt-send-crm.json" 'send --app crm' || return 1
  assert_eq "$(jq -c '[.title, .message, .click]' $TMUX_TMPDIR/nb.spec)" '["CRM - B&Y Beyond","3 replies",[["/usr/bin/open","http://127.0.0.1:8000/inbox"]]]' 'its click opens the page'
}
