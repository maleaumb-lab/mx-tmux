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
