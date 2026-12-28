S() { "$ROOT/settings.sh" "$@"; }
A() { "$ROOT/alerts.sh" "$@"; }
busy() { tmux respawn-pane -k -t $1 'sleep 600'; sleep 0.2; }
pv() { tmux show -p -v -t $1 $2 2>/dev/null; }
geo() { tmux display -p -t $1 '#{pane_left} #{pane_top} #{pane_width} #{pane_height}'; }
hook() { echo "$2" | TMUX_PANE=$1 python3 "$ROOT/state-hook.py" $3; }
test_pick_invalid_exits_zero_unchanged() {
  t_env; trap t_teardown EXIT
  S pick colours.input '#ff88' >/dev/null 2>&1; assert_eq $? 0 rc && assert_eq "$(S get colours.input)" colour160 unchanged
}
test_custom_prompt_no_comma_and_escaped() {
  t_env; trap t_teardown EXIT
  out=$(MT_DRYRUN=1 S custom colours.input)
  p=${out#*-p }; p=${p%% set*}
  assert_not_has "$p" "," no-comma && assert_has "$out" "%%%" escaped-input
}
test_custom_input_cannot_run_shell() {
  t_setup; trap t_teardown EXIT
  f=$TMUX_TMPDIR/pwned
  tmux set -g @mt_input "x'; touch $f; '"
  S pick-input colours.input >/dev/null 2>&1
  [[ ! -e $f ]] || { print "shell code ran"; return 1; }
  tmux set -g @mt_input "#ff8800"; S pick-input colours.input >/dev/null 2>&1
  assert_eq "$(S get colours.input)" "#ff8800" valid-input-applied
}
# I3
test_trailing_junk_falls_back() {
  t_env; trap t_teardown EXIT
  print -r -- '{"layout":{"mode":"banner"}}}' > $MT_SETTINGS
  assert_eq "$(S get colours.input)" colour160 junk || return 1
  print -r -- '{"colours":"x"}' > $MT_SETTINGS
  assert_eq "$(S get colours.input)" colour160 wrong-shape
}
# I6
test_badge_toggle_and_none_preset_hide_badge() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T2); busy $p; tmux set -p -t $p @state input
  assert_has "$(tmux display -p -t $p '#{E:pane-border-format}')" '✋' 'on by default' || return 1
  S set alerts.input.badge false; S apply
  assert_not_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "✋" toggle || return 1
  S set alerts.input.badge true; S preset none >/dev/null
  assert_not_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "✋" none
}
# I8
test_same_state_keeps_ack() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true
  p=$(pid_of T2); busy $p
  hook $p '{"tool_name":"Bash"}' PermissionRequest; sleep 0.5; A ack $p
  hook $p '{"notification_type":"permission_prompt"}' Notification; sleep 0.5
  assert_eq "$(pv $p @ack)" 1 ack-kept && assert_eq "$(pv $p window-style)" "" no-refill || return 1
  tmux set -p -t $p @ack 0; A apply; assert_eq "$(pv $p window-style)" "bg=colour52" raised || return 1
  hook $p '{}' SessionEnd; till 3 '[[ -z $(pv $p window-style) ]]'; assert_eq "$(pv $p window-style)" "" 'the session ended: cleared'
}
test_only_input_after_the_alert_acknowledges() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true
  local p=$(pid_of T2) act; busy $p; tmux select-pane -t $p; tmux set -p -t $p @state input
  tmux send-keys -t $(pid_of DASHBOARD) r; till 5 '[[ $(pv $p window-style) == bg=colour52 ]]'
  assert_eq "$(pv $p window-style)" "bg=colour52" 'the dashboard applies it when no hook did' || return 1
  MT_ASSUME_ATTACHED=1 A apply; MT_ASSUME_ATTACHED=1 A apply
  assert_eq "$(pv $p window-style)|$(pv $p @ack)" "bg=colour52|" 'being selected is not enough' || return 1
  act=$(tmux display -p -t $p '#{session_activity}'); tmux set -p -t $p @since "input:$(( act - 10 ))"   # a key / click came after the alert
  MT_ASSUME_ATTACHED=1 A apply
  assert_eq "$(pv $p window-style)|$(pv $p @ack)" "|1" 'cleared and seen'
}
# I11
test_build_app_completes() {
  t_env; trap t_teardown EXIT
  MT_APP=$TMUX_TMPDIR/T.app MT_NO_DOCK=1 MT_NO_LINKS=1 "$ROOT/build-app.sh" >/dev/null 2>&1; assert_eq $? 0 rc &&
  [[ -s $TMUX_TMPDIR/T.app/Contents/Resources/applet.icns ]]
}
# I12
test_banner_board_add_uses_shortest_column_and_caps_rows() {
  t_setup; trap t_teardown EXIT
  assert_eq "$("$ROOT/layout.sh" to banner board 2>&1)$(BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) 2>&1)" "" 'nothing printed' || return 1
  local i; for i in 1 2; do BOARD=board "$ROOT/board.sh" add >/dev/null; done   # 3 terminals in banner (no CRM cell) + 3
  labs=$(tmux list-panes -t board -F '#{@label}' | grep '^T' | sort -V | tr '\n' ' ')
  assert_eq "$labs" "T1 T2 T3 T4 T5 T6 " shortest || return 1
  for i in 1 2 3 4; do BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null; done
  assert_not_has "$(tmux list-panes -t board -F '#{@label}' | tr '\n' ' ')" "T9" no-T9-or-more
}
# M11 (re-graded)
test_teardown_never_touches_default_server() {
  ( unset TMUX_TMPDIR; source "$ROOT/tests/lib.zsh"; tmux() { print -r -- "CALLED $*"; }; t_teardown ) | grep -q CALLED && { print "teardown would kill the default server"; return 1; }
  true
}
# real attached client: coming back to the window keeps the alert; a key in the tab clears it
test_window_focus_keeps_alert_key_clears_it() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true
  p=$(pid_of T2); busy $p; tmux select-pane -t $p; tmux set -p -t $p @state input
  ( python3 - "$p" "$ROOT" <<'PY'
import os, pty, sys, time, subprocess
p, root = sys.argv[1], sys.argv[2]
pid, fd = pty.fork()
if pid == 0:
    os.environ["TERM"] = "xterm-256color"; os.execvp("tmux", ["tmux", "attach", "-t", "board"])
def ws(): return subprocess.run(["tmux", "show", "-p", "-v", "-t", p, "window-style"], capture_output=True, text=True).stdout.strip()
def apply(): subprocess.run([root + "/alerts.sh", "apply"])
time.sleep(1.5); apply(); time.sleep(1.2)
os.write(fd, b"\x1b[O"); time.sleep(0.3); os.write(fd, b"\x1b[I"); time.sleep(0.6); apply()
after_focus = ws(); time.sleep(2.2)
os.write(fd, b"x"); time.sleep(0.4); apply()
after_key = ws()
os.kill(pid, 9)
print(after_focus + "|" + after_key)
PY
  ) > $TMUX_TMPDIR/out 2>/dev/null
  assert_eq "$(tail -1 $TMUX_TMPDIR/out)" "bg=colour52|" focus-keeps-key-clears
}
# a test folder that disappears mid-test (another checkout cleaning /tmp/mt-test.*) must be an error, not a detour to the live server
test_lost_test_folder_never_reaches_another_server() {
  t_env; local d=$TMUX_TMPDIR
  assert_eq "$TMUX" "$d/tmux-$UID/default" 'socket named in $TMUX' || { t_teardown; return 1; }
  rm -rf "$d"
  tmux ls >/dev/null 2>&1 && { print "    tmux reached a server after its folder was removed"; return 1; }
  true
}
