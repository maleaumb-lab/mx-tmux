zmodload zsh/datetime
# Mac notifications (notify.py): never fires a real one, MT_NOTIFY_LOG captures what would be sent.
nt_put() {   # nt_put <pane> <state> [note] : the real mt_state.put, like a hook would call it
  /usr/bin/python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import mt_state; mt_state.put(*sys.argv[2:])' "$ROOT" "$@"
}
nt_setup() {  # nt_setup : board + a log file; sets LOG
  t_setup
  export MT_NOTIFY_LOG=$TMUX_TMPDIR/notify.log MT_NOTIFY_FRONT=Safari
  unset MT_AGENT; LOG=$MT_NOTIFY_LOG
}
nt_lines() { [[ -f $LOG ]] && wc -l < $LOG | tr -d ' ' || print 0; }
nt_wait() {   # nt_wait <n> : wait for n log lines
  local i; for i in {1..60}; do [[ $(nt_lines) == $1 ]] && return 0; sleep 0.1; done
  print "expected $1 notification(s), got $(nt_lines)"; return 1
}
nt_quiet() { sleep 0.8; assert_eq "$(nt_lines)" "$1" "$2"; }   # the notifier is asynchronous: give it time to (not) write
nt_attach() { (sleep 25 | tmux -C attach -t board >/dev/null 2>&1 &); sleep 0.4; }

test_notify_input_permission_and_question_wording() {
  nt_setup; trap t_teardown EXIT
  local p=$(pid_of T1) q=$(pid_of T3)
  nt_put $p input permission; nt_wait 1 || return 1
  assert_has "$(<$LOG)" $'MultitaskTmux · board\tT1: needs your input (permission)' permission || return 1
  nt_put $q input question; nt_wait 2 || return 1
  assert_has "$(<$LOG)" 'T3: needs your input (question)' question
}
test_notify_review_and_done_wording() {
  nt_setup; trap t_teardown EXIT
  local p=$(pid_of T1) q=$(pid_of T3) r=$(pid_of T4)
  nt_put $p review deliverable; nt_wait 1 || return 1
  nt_put $q review answer; nt_wait 2 || return 1
  nt_put $r review plan; nt_wait 3 || return 1
  assert_has "$(<$LOG)" 'T1: ready for review' deliverable || return 1
  assert_has "$(<$LOG)" 'T3: done' answer || return 1
  assert_has "$(<$LOG)" 'T4: ready for review' plan
}
test_notify_title_uses_board_name_and_tab_name() {
  nt_setup; trap t_teardown EXIT
  local p=$(pid_of T1)
  tmux set -t board @task_name 'Site audit'; tmux set -p -t $p @name 'Crawler'
  nt_put $p review deliverable; nt_wait 1 || return 1
  assert_has "$(<$LOG)" $'MultitaskTmux · Site audit\tT1 · Crawler: ready for review' names
}
test_notify_not_on_working_or_ready() {
  nt_setup; trap t_teardown EXIT
  local p=$(pid_of T1)
  nt_put $p working; nt_put $p ready
  nt_quiet 0 'only input/review notify'
}
test_notify_not_on_repeated_state() {
  nt_setup; export MT_NOTIFY_WINDOW=0; trap t_teardown EXIT
  local p=$(pid_of T1)
  nt_put $p input permission; nt_wait 1 || return 1
  nt_put $p input permission
  nt_quiet 1 'same state again'
}
test_notify_when_state_changes_again() {
  nt_setup; export MT_NOTIFY_WINDOW=0; trap t_teardown EXIT
  local p=$(pid_of T1)
  nt_put $p input permission; nt_wait 1 || return 1
  nt_put $p working; nt_put $p review answer; nt_wait 2
}
test_notify_silent_when_looking_at_the_tab() {
  nt_setup; export MT_NOTIFY_FRONT=Terminal; trap t_teardown EXIT
  nt_attach
  local p=$(pid_of T1); tmux select-pane -t $p
  nt_put $p input permission
  nt_quiet 0 'front Terminal + attached + active pane'
}
test_notify_when_terminal_is_front_but_another_pane_is_active() {
  nt_setup; export MT_NOTIFY_FRONT=Terminal; trap t_teardown EXIT
  nt_attach
  local p=$(pid_of T1); tmux select-pane -t $(pid_of T2)
  nt_put $p input permission; nt_wait 1
}
test_notify_when_board_is_not_attached() {
  nt_setup; export MT_NOTIFY_FRONT=Terminal; trap t_teardown EXIT
  local p=$(pid_of T1); tmux select-pane -t $p
  nt_put $p input permission; nt_wait 1
}
test_notify_when_another_app_is_front() {
  nt_setup; export MT_NOTIFY_FRONT=Safari; trap t_teardown EXIT
  nt_attach
  local p=$(pid_of T1); tmux select-pane -t $p
  nt_put $p input permission; nt_wait 1
}
test_notify_settings_switch_it_off() {
  nt_setup; export MT_NOTIFY_WINDOW=0; trap t_teardown EXIT
  local p=$(pid_of T1)
  "$ROOT/settings.sh" set notifications.enabled false
  nt_put $p input permission; nt_quiet 0 'enabled=false' || return 1
  "$ROOT/settings.sh" set notifications.enabled true
  "$ROOT/settings.sh" set notifications.input false
  nt_put $p working; nt_put $p input permission; nt_quiet 0 'input=false' || return 1
  nt_put $p working; nt_put $p review deliverable; nt_wait 1 || return 1
  "$ROOT/settings.sh" set notifications.review false
  nt_put $p working; nt_put $p review deliverable; nt_quiet 1 'review=false' || return 1
  nt_put $p working; nt_put $p review answer; nt_wait 2 || return 1
  "$ROOT/settings.sh" set notifications.done false
  nt_put $p working; nt_put $p review answer; nt_quiet 2 'done=false'
}
test_notify_defaults_and_toggle() {
  t_env; trap t_teardown EXIT
  local k; for k in enabled input review done; do assert_eq "$("$ROOT/settings.sh" get notifications.$k)" true "default $k" || return 1; done
  assert_eq "$("$ROOT/settings.sh" get notifications.sound)" false 'default sound' || return 1
  "$ROOT/settings.sh" toggle notifications.sound >/dev/null 2>&1
  assert_eq "$("$ROOT/settings.sh" get notifications.sound)" true toggled || return 1
  "$ROOT/settings.sh" toggle notifications.sound >/dev/null 2>&1
  assert_eq "$("$ROOT/settings.sh" get notifications.sound)" false 'toggled back' || return 1
  assert_eq "$("$ROOT/settings.sh" resolve | jq -c '.notifications.enabled, .notifications.sound')" $'true\nfalse' resolve
}
test_notify_text_menu_has_entries() {
  t_env; trap t_teardown EXIT
  assert_has "$(MT_DRYRUN=1 "$ROOT/settings.sh" menu main c)" 'Notifications' main || return 1
  local m=$(MT_DRYRUN=1 "$ROOT/settings.sh" menu notifications c)
  assert_has "$m" 'toggle notifications.enabled' enabled || return 1
  assert_has "$m" 'toggle notifications.done' done || return 1
  assert_has "$m" 'toggle notifications.sound' sound
}
test_notify_sound_flag_in_log() {
  nt_setup; trap t_teardown EXIT
  "$ROOT/settings.sh" set notifications.sound true
  nt_put $(pid_of T1) input permission; nt_wait 1 || return 1
  assert_has "$(<$LOG)" $'\tsound\t' sound
}
test_notify_not_for_agent_helpers() {
  nt_setup; export MT_AGENT=abc123; trap t_teardown EXIT
  nt_put $(pid_of T1) input permission
  nt_quiet 0 'MT_AGENT set'
}
test_notify_coalesces_per_tab_for_20s() {
  nt_setup; trap t_teardown EXIT
  local p=$(pid_of T1) q=$(pid_of T3)   # T2 is the CRM box: no tab, never notifies
  nt_put $p input permission; nt_wait 1 || return 1
  nt_put $p working; nt_put $p review answer
  nt_quiet 1 'same tab inside the window' || return 1
  nt_put $q input question; nt_wait 2 || return 1   # another tab is not affected
  touch -t 202001010000 $MT_STATE/${p#%}.notified   # window over
  nt_put $p working; nt_put $p input question; nt_wait 3
}
test_notify_click_goes_through_ws_or_tmux() {
  nt_setup; export MT_NOTIFY_WINDOW=0; trap t_teardown EXIT
  local p=$(pid_of T1) d=$TMUX_TMPDIR/alone
  nt_put $p input permission; nt_wait 1 || return 1
  assert_has "$(<$LOG)" "switch board;" 'with workspaces: ws.sh switch <board>' || return 1
  assert_has "$(<$LOG)" "select-pane -t $p" select || return 1
  assert_has "$(<$LOG)" 'open -a Terminal' activate || return 1
  # a checkout without ws.sh: plain tmux switch-client
  mkdir -p $d; cp "$ROOT/notify.py" "$ROOT/settings.sh" "$ROOT/defaults.json" $d/
  /usr/bin/python3 -I $d/notify.py $p review deliverable; nt_wait 2 || return 1
  assert_has "$(tail -1 $LOG)" 'switch-client' 'no ws.sh: tmux switch-client'
}
# ---- with workspaces: one window, the boards share one sidebar / dashboard / CRM box
test_notify_tab_on_a_board_that_is_not_on_screen() {
  nt_setup; t_board board-2 4; export MT_NOTIFY_FRONT=Terminal MT_NOTIFY_WINDOW=0; trap t_teardown EXIT
  nt_attach
  local here=$(pid_of T1) there=$(pid_of T1 board-2)
  tmux select-pane -t $here; tmux select-pane -t $there      # each is the active tab of its board
  nt_put $here input permission; nt_quiet 0 'the tab you look at' || return 1
  nt_put $there input permission; nt_wait 1 || return 1      # same position, but its board is not the one on screen
  assert_has "$(<$LOG)" "switch board-2;" 'click shows that board' || return 1
  "$ROOT/ws.sh" switch board-2 "$(tmux list-clients -F '#{client_name}' | head -1)"; sleep 0.3
  nt_put $there working; nt_put $there review answer; nt_quiet 1 'now on screen and active: silent' || return 1
  nt_put $here working; nt_put $here review answer; nt_wait 2 || return 1     # the board you left notifies
}
test_notify_never_for_the_bar_the_dashboard_or_a_placeholder() {
  nt_setup; t_board board-2 4; export MT_NOTIFY_WINDOW=0; trap t_teardown EXIT
  local p
  for p in $(pid_of SIDEBAR) $(pid_of DASHBOARD) $(live CRM | cut -d' ' -f2) $(slot_of board-2 SIDEBAR) $(slot_of board-2 DASHBOARD) $(slot_of board-2 CRM); do
    nt_put $p input permission; /usr/bin/python3 -I "$ROOT/notify.py" $p review deliverable
  done
  nt_quiet 0 'only tabs notify'
}
test_notify_hook_does_not_wait_for_notifier() {
  nt_setup; trap t_teardown EXIT
  local d=$TMUX_TMPDIR/fake p=$(pid_of T1) t0 ms
  mkdir -p $d; cp "$ROOT/mt_state.py" $d/
  printf '#!/usr/bin/python3 -I\nimport time\ntime.sleep(3)\nopen(%s, "w").close()\n' "'$TMUX_TMPDIR/slow.done'" > $d/notify.py; chmod +x $d/notify.py
  t0=$EPOCHREALTIME
  /usr/bin/python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import mt_state; mt_state.put(*sys.argv[2:])' $d $p input permission
  ms=$(( (EPOCHREALTIME - t0) * 1000 ))
  [[ ! -e $TMUX_TMPDIR/slow.done ]] || { print 'put() waited for the notifier'; return 1; }
  (( ms < 1500 )) || { print "put() took ${ms}ms"; return 1; }
}
test_notify_state_hook_end_to_end() {
  nt_setup; trap t_teardown EXIT
  local p=$(pid_of T1)
  print -r -- '{"hook_event_name":"PermissionRequest","tool_name":"Bash"}' | TMUX_PANE=$p "$ROOT/state-hook.py" PermissionRequest
  nt_wait 1 || return 1
  assert_has "$(<$LOG)" 'T1: needs your input (permission)' hook
}
