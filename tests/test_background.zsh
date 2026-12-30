# Sessions of Claude Code's background service (mt_bg.py): no $TMUX_PANE in their hooks; the tab that shows one has its name as title.
rec() {  # rec <file> <json> : a session record as Claude Code writes it, of a process that runs (this test)
  print -r -- "{\"pid\":$$,$2}" > $MT_CLAUDE_SESSIONS/$1.json
}
hook() { print -r -- "{\"session_id\":\"$1\"${3:+,$3}}" | env -u TMUX_PANE "$ROOT/state-hook.py" $2; }
st() { tmux display -p -t $1 '#{@state}'; }
shows() {  # shows <pane> <title> : a tab running a program with that terminal title
  tmux respawn-pane -k -t $1 "printf '\\033]2;%s\\007' '$2'; exec sleep 600"; till 3 '[[ $(tmux display -p -t '$1' "#{pane_title}|#{pane_current_command}") == "'$2'|sleep" ]]'
}
test_background_session_drives_the_tab_that_shows_it() {
  t_setup; trap t_teardown EXIT
  local p=$(pid_of T1) q=$(pid_of T3) d=$(pid_of DASHBOARD)
  rec own '"sessionId":"own","kind":"interactive","tmux":"board:@0.'$p'","name":"Old talk","status":"idle"'
  rec one '"sessionId":"one","kind":"bg","jobId":"j1","name":"Fix the cards","status":"busy"'
  rec two '"sessionId":"two","kind":"bg","jobId":"j2","name":"Other work","status":"idle"'
  shows $p '✳ Fix the cards'; shows $q '✳ Something else'
  hook one PreToolUse '"tool_name":"Bash"'; assert_eq "$(st $p)|$(st $q)" "working|" 'only the tab that shows it' || return 1
  hook one PermissionRequest '"tool_name":"Bash","tool_input":{"command":"ls"}'
  assert_eq "$(st $p)" input 'needs you' && assert_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "✋" 'the hand' &&
  assert_has "$("$ROOT/sidebar.sh" frame 30 40)" "○ input" 'and in the boards bar' || return 1
  hook two PreToolUse '"tool_name":"AskUserQuestion"'; assert_eq "$(st $p)" input 'a session no tab shows changes no tab' || return 1
  hook one PostToolUse '"tool_name":"Write","tool_input":{"file_path":"/tmp/x"}'; hook one Stop '"last_assistant_message":"Done."'
  assert_eq "$(st $p)|$(cut -d'|' -f3 $MT_STATE/${p#%})" "review|deliverable" 'finished' || return 1
  # the tab goes to another agent, then back to its own session: the dashboard notices
  shows $p '⠂ Other work'; tmux send-keys -t $d r; till 8 '[[ $(st '$p') == input ]]'; assert_eq "$(st $p)" input 'what the other one asked before it was opened' || return 1
  shows $p '✳ Old talk'; tmux send-keys -t $d r; till 8 '[[ $(st '$p') == ready ]]'; assert_eq "$(st $p)|$(tmux show -pv -t $p @bg)" "ready|" 'its own session again' || return 1
  hook one PreToolUse '"tool_name":"Bash"'; assert_eq "$(st $p)" ready 'the one left behind no longer drives it' || return 1
  hook one SessionEnd; [[ ! -e $MT_STATE/bg/one ]] || { print 'state of an ended session kept'; return 1; }
}
test_background_never_guesses() {
  t_setup; trap t_teardown EXIT
  local p=$(pid_of T1); local own='"sessionId":"own","kind":"interactive","tmux":"board:@0.'$p'","name":"Same name"'
  shows $p '✳ Same name'
  hook nobody PreToolUse; assert_eq "$(st $p)" "" 'unknown session' || return 1
  rec bg '"sessionId":"bg","kind":"bg","jobId":"j1","name":"Same name"'; rec own $own
  hook own PreToolUse; hook bg PreToolUse; assert_eq "$(st $p)" "" 'the tab shows its own session, which has the same name' || return 1
  rec own $own',"parkedJobId":"j1"'; hook bg PreToolUse; assert_eq "$(st $p)" working 'unless it was sent to the background from this tab' || return 1
  rec own '"sessionId":"x","kind":"interactive"'; rec twin '"sessionId":"twin","kind":"bg","jobId":"j2","name":"Same name"'
  hook twin PermissionRequest; assert_eq "$(st $p)" working 'two background sessions with one name: neither' || return 1
  rm $MT_CLAUDE_SESSIONS/*.json; print junk > $MT_CLAUDE_SESSIONS/a.json; hook bg Stop; "$ROOT/mt_bg.py" sync; assert_eq $? 0 'broken records are ignored'
}
# the bar's title is the face of the mascot, four times a second: no reason to look; a tab's title and a session record are
test_only_real_session_changes_start_a_sync() {
  export MT_TICK_LOG=$(mktemp) MT_ACTIVE_WINDOW=9999; t_setup; trap 't_teardown; rm -f $MT_TICK_LOG' EXIT
  local p=$(pid_of T1) d=$(live DASHBOARD | cut -d' ' -f2) sb=$(live SIDEBAR | cut -d' ' -f2) n i
  syncs() { grep -c '^bg' $MT_TICK_LOG; }
  shows $p '✳ Fix the cards'; ticks 2; n=$(syncs)
  tmux respawn-pane -k -t $sb "for i in 1 2 3 4 5 6 7 8 9; do printf '\\033]2;face %s\\007' \$i; sleep 0.1; done; exec sleep 600"
  till 3 '[[ $(tmux display -p -t '$sb' "#{pane_title}") == "face 2" ]]'; ticks 2; till 3 '[[ $(tmux display -p -t '$sb' "#{pane_title}") == "face 9" ]]' || return 1; ticks 2
  assert_eq "$(syncs)" $n 'a face starts nothing' || return 1
  rec one '"sessionId":"one","kind":"bg","jobId":"j1","name":"Fix the cards","status":"busy"'; ticks 2
  assert_eq "$(syncs)|$(st $p)" "$(( n + 1 ))|working" 'a session record: once, and the tab takes its state' || return 1
  shows $p '✳ Another talk'; ticks 2; assert_eq "$(( $(syncs) > n + 1 ))" 1 'another title in a tab'
}
# Esc and /compact end an answer without any hook: Claude Code's own record then says idle, later than the last sign of work
test_stopped_answer_goes_from_working_to_ready() {
  t_setup; trap t_teardown EXIT
  local p=$(pid_of T1) q=$(pid_of T3) d=$(pid_of DASHBOARD)
  own() { rec own '"sessionId":"own","kind":"interactive","tmux":"'${3:-board}':@0.'$p'","name":"Mine","status":"'$1'","statusUpdatedAt":'$(( (EPOCHREALTIME + $2) * 1000 )); }
  bg() { rec one '"sessionId":"one","kind":"bg","jobId":"j1","name":"Fix the cards","status":"'$1'","statusUpdatedAt":'$(( (EPOCHREALTIME + $2) * 1000 )); }
  mine() { print -r -- "$2" | TMUX_PANE=$p "$ROOT/state-hook.py" $1; }
  sync() { "$ROOT/mt_bg.py" sync; st ${1:-$p}; }
  shows $p '✳ Mine'; shows $q '✳ Fix the cards'
  own busy 0; mine UserPromptSubmit '{}'; assert_eq "$(sync)" working 'at work' || return 1
  own idle -30; assert_eq "$(sync)" working 'idle before the message: an old word' || return 1
  own idle 1 elsewhere; assert_eq "$(sync)" working 'a tab with the same number on another tmux server' || return 1
  own idle 1; rec sub '"sessionId":"sub","kind":"interactive","tmux":"board:@0.'$p'","status":"busy"'; assert_eq "$(sync)" working 'another Claude still works in that tab' || return 1
  rm $MT_CLAUDE_SESSIONS/sub.json; assert_eq "$(sync)" ready 'stopped' || return 1
  mine UserPromptSubmit '{}'; mine Stop '{"last_assistant_message":"Done."}'; own idle 1; assert_eq "$(sync)" review 'finished: still to review' || return 1
  mine PermissionRequest '{"tool_name":"Bash","tool_input":{"command":"ls"}}'; assert_eq "$(sync)" input 'a question still asks' || return 1
  # a background session, seen by the dashboard itself; /compact in between changes nothing
  bg busy 0; hook one UserPromptSubmit; assert_eq "$(sync $q)" working 'background: at work' || return 1
  hook one SessionStart '"source":"compact"'; assert_eq "$(sync $q)" working 'shortened in the middle of an answer: goes on' || return 1
  bg idle 1; tmux send-keys -t $d r; till 8 '[[ $(st '$q') == ready ]]'
  assert_eq "$(st $q)|$(cut -d'|' -f1 $MT_STATE/bg/one)" 'ready|ready' 'background: stopped'
}
