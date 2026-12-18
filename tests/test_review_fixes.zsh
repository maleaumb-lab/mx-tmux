S() { "$ROOT/settings.sh" "$@"; }
A() { "$ROOT/alerts.sh" "$@"; }
busy() { tmux respawn-pane -k -t $1 'sleep 600'; sleep 0.2; }
pv() { tmux show -p -v -t $1 $2 2>/dev/null; }
geo() { tmux display -p -t $1 '#{pane_left} #{pane_top} #{pane_width} #{pane_height}'; }
hook() { echo "$2" | TMUX_PANE=$1 python3 "$ROOT/state-hook.py" $3; }
# I1
test_banner_switch_is_silent() {
  t_setup; trap t_teardown EXIT
  "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null
  out=$("$ROOT/layout.sh" to banner board 2>&1); assert_eq "$out" "" silent-switch || return 1
  out=$(BOARD=board "$ROOT/tabs.sh" add $(pid_of T2) 2>&1); assert_eq "$out" "" silent-add
}
test_pick_invalid_exits_zero_unchanged() {
  t_env; trap t_teardown EXIT
  S pick colours.input '#ff88' >/dev/null 2>&1; assert_eq $? 0 rc && assert_eq "$(S get colours.input)" colour160 unchanged
}
# I2 + M1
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
# I4
test_dashboard_named_colour_and_no_stray_command() {
  t_setup; trap t_teardown EXIT
  S set colours.input '"red"'
  p=$(pid_of T1); busy $p; print "input|$(date +%s)|q" > $MT_STATE/${p#%}; tmux set -p -t $p @state input; sleep 2.5
  c=$(tmux capture-pane -p -e -t $(pid_of DASHBOARD))
  assert_not_has "$c" "command not found" stray && assert_has "$c" $'\e[48;5;160m' fallback-badge
}
# I5
test_title_colours_used() {
  t_setup; trap t_teardown EXIT
  S set colours.title_active '"colour196"'; S set colours.title '"colour39"'; S apply
  f=$(tmux show -v -t board pane-border-format)
  assert_has "$f" "fg=colour196 bold" active && assert_has "$f" "#[fg=colour39]} #{@label}" others
}
# I6
test_badge_toggle_and_none_preset_hide_badge() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T2); busy $p; tmux set -p -t $p @state input
  S set alerts.input.badge false; S apply
  assert_not_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "NEEDS INPUT" toggle || return 1
  S set alerts.input.badge true; S preset none >/dev/null
  assert_not_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "NEEDS INPUT" none
}
# I7
test_session_end_clears_alert() {
  t_setup; trap t_teardown EXIT
  S set alerts.review.fill true
  p=$(pid_of T3); busy $p; tmux set -p -t $p @state review; A apply
  hook $p '{}' SessionEnd; sleep 1
  assert_eq "$(pv $p window-style)" "" cleared
}
test_dashboard_reapplies_alerts() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true
  p=$(pid_of T2); busy $p; tmux set -p -t $p @state input; sleep 2.5
  assert_eq "$(pv $p window-style)" "bg=colour52" safety-net
}
# I8
test_same_state_keeps_ack() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true
  p=$(pid_of T2); busy $p
  hook $p '{"tool_name":"Bash"}' PermissionRequest; sleep 0.5; A ack $p
  hook $p '{"notification_type":"permission_prompt"}' Notification; sleep 0.5
  assert_eq "$(pv $p @ack)" 1 ack-kept && assert_eq "$(pv $p window-style)" "" no-refill
}
test_selected_pane_keeps_alert_until_input() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true
  p=$(pid_of T2); busy $p; tmux select-pane -t $p; tmux set -p -t $p @state input
  MT_ASSUME_ATTACHED=1 A apply; MT_ASSUME_ATTACHED=1 A apply
  assert_eq "$(pv $p window-style)" "bg=colour52" still-alerting && assert_eq "$(pv $p @ack)" "" not-acked
}
test_input_after_alert_acknowledges() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true
  p=$(pid_of T2); busy $p; tmux select-pane -t $p; tmux set -p -t $p @state input
  MT_ASSUME_ATTACHED=1 A apply
  act=$(tmux display -p -t $p '#{session_activity}'); tmux set -p -t $p @since "input:$(( act - 10 ))"   # a key/click came after the alert
  MT_ASSUME_ATTACHED=1 A apply
  assert_eq "$(pv $p window-style)" "" cleared && assert_eq "$(pv $p @ack)" 1 acked
}
test_focus_hook_does_not_acknowledge() {
  t_setup; trap t_teardown EXIT
  assert_not_has "$(tmux show-hooks -t board pane-focus-in)" "alerts.sh' ack" no-ack-on-focus
}
# I9
test_banner_window_resize_keeps_tile() {
  t_setup; trap t_teardown EXIT
  "$ROOT/layout.sh" to banner board
  tmux resize-window -t board -x 160 -y 40; sleep 1.5
  read _ t _ h <<< "$(geo $(pid_of DASHBOARD))"
  assert_eq "$h" 11 height-kept && assert_eq "$((t + h))" 40 bottom
}
# I10
test_banner_header_kept_with_eight() {
  t_env; S set layout.mode '"banner"'; S set layout.banner_height 10
  BOARD=board BOARD_BG=1 BOARD_W=202 BOARD_H=61 BOARD_DIR=/tmp "$ROOT/board.sh" 8 >/dev/null 2>&1; sleep 3.5; trap t_teardown EXIT
  local i; for i in {1..16}; do tmux capture-pane -p -t $(pid_of DASHBOARD) | head -2 | grep -q "CONTROL BOARD" && break; sleep 0.5; done
  assert_has "$(tmux capture-pane -p -t $(pid_of DASHBOARD) | head -2)" "CONTROL BOARD" header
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
  "$ROOT/layout.sh" to banner board; local i; for i in 1 2 3; do BOARD=board "$ROOT/board.sh" add >/dev/null; done   # 3 terminals in banner (no CRM cell) + 3
  labs=$(tmux list-panes -t board -F '#{@label}' | grep '^T' | sort -V | tr '\n' ' ')
  assert_eq "$labs" "T1 T2 T3 T4 T5 T6 " shortest || return 1
  for i in 1 2 3 4; do BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null; done
  assert_not_has "$(tmux list-panes -t board -F '#{@label}' | tr '\n' ' ')" "T9" no-T9-or-more
}
test_banner_rerun_board_does_not_refill() {
  t_setup; trap t_teardown EXIT
  "$ROOT/layout.sh" to banner board
  close2 $(pid_of T3) >/dev/null     # banner shows 3 terminals (no CRM cell): 2 left
  BOARD=board BOARD_BG=1 "$ROOT/board.sh" >/dev/null 2>&1
  assert_eq "$(tmux list-panes -t board -F '#{@label}' | grep -c '^T')" 2 still-two
}
# M4 (re-graded)
test_lock_saved_before_release() {
  t_env; trap t_teardown EXIT
  f=$(sed -n '/^finish() {/p' "$ROOT/layout.sh")
  [[ ${f#*lock.sh\" save} == *"@lock_busy 0"* ]] || { print "lock released before save: $f"; return 1; }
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
