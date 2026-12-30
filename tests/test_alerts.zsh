hook() { echo "$2" | TMUX_PANE=$1 python3 "$ROOT/state-hook.py" $3; }
loops() {  # top-level blink loops only (their own sub-shells share the command line)
  local -a ps=($(pgrep -f "$ROOT/alerts.sh blink")); local n=0 p pp
  for p in $ps; do
    [[ $(ps -o command= -p $p 2>/dev/null) == *"blink $MT_STATE"* ]] || continue   # this test's loop only, never the live board's
    pp=$(ps -o ppid= -p $p 2>/dev/null | tr -d ' '); (( ${ps[(I)$pp]} )) || ((n++))
  done; print $n
}
steady_loops() {  # a copy that is starting up and about to exit on the lock can show for a moment: lowest of 3 readings
  local a b c; a=$(loops); sleep 0.3; b=$(loops); sleep 0.3; c=$(loops); print ${${(n)$(print -l $a $b $c)}[1]}
}
test_alert_styles_acknowledge_and_exceptions() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true; S set alerts.input.outline true
  local p=$(pid_of T2) q=$(pid_of T3) sh=$(pid_of T4) f l=$(pid_of T1)
  f=$(tmux new-pane -d -t board -P -F '#{pane_id}' 'sleep 600' 2>/dev/null) || { print "no floating support"; return 1; }
  busy $p; busy $q; tmux set -p -t $p @state input; tmux set -p -t $sh @state input; tmux set -p -t $f @state input
  tmux set -p -t $l @llm_run some-launch \; set -p -t $l @llm claude \; set -p -t $l @state input     # started by ▷: tmux names such a tab "zsh"
  A apply
  assert_eq "$(pv $p window-style)|$(pv $p pane-border-style)" "bg=colour52|fg=colour160" 'fill and outline' &&
  assert_eq "$(pv $l window-style)|$(pv $l pane-border-style)" "bg=colour52|fg=colour160" 'a tab started by the launcher too' &&
  assert_eq "$(pv $sh window-style)$(pv $f window-style)" "" 'never a shell prompt or a floating pane' || return 1
  A ack $p
  assert_eq "$(pv $p window-style)|$(pv $p @state)" "|input" 'seen: styles gone, state kept' &&
  assert_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "✋" 'the hand stays until it is answered' || return 1
  tmux set -p -t $q @state review; print "review|$(date +%s)|deliverable" > $MT_STATE/${q#%}
  assert_not_has "$(tmux display -p -t $q '#{E:pane-border-format}')" "REVIEW" 'the title bar has no other status' && assert_has "$(dash '1 review')" "1 review" 'the dashboard counts it' || return 1
  A ack $q; assert_has "$(dash '0 review')" "0 review" 'and not counted' || return 1
  echo '{"tool_name":"AskUserQuestion"}' | TMUX_PANE=$q python3 "$ROOT/state-hook.py" PreToolUse
  till 3 '[[ $(pv $q window-style) == bg=colour52 ]]'
  assert_eq "$(pv $q @ack)|$(pv $q window-style)" "0|bg=colour52" 'a new question alerts again' || return 1
  S set alerts.enabled false; A apply; assert_eq "$(pv $q window-style)" "" 'alerts off: none'
}
test_blink_one_loop_with_its_phase_until_nothing_blinks() {      # slow
  t_setup; trap t_teardown EXIT
  t_board board-2 4
  S set alerts.input.blink true
  local p=$(pid_of T3) q=$(pid_of T3 board-2) i; busy $p; tmux set -p -t $p @state input; busy $q; tmux set -p -t $q @state input
  for i in 1 2 3 4 5 6; do ( "$ROOT/alerts.sh" blink "$MT_STATE" & ); done; A apply; A apply; sleep 1
  assert_eq "$(steady_loops)" 1 'one loop, however many start at once' || return 1
  till 3 '[[ -e $MT_STATE/blink.phase ]]'; [[ $(<$MT_STATE/blink.phase) == [01] ]] || { print "no phase file"; return 1; }
  tmux set -p -t $p @state working; tmux set -p -t $q @state working; till 5 '(( $(loops) == 0 ))'
  assert_eq "$(loops)" 0 exited && [[ ! -e $MT_STATE/blink.phase ]] || { print "loop or phase file left behind"; return 1; }
}
test_alerts_menu() {
  t_env; trap t_teardown EXIT
  local out=$(MT_DRYRUN=1 S menu alerts)
  assert_has "$out" "Badge only" preset && assert_has "$out" "Input" input && assert_has "$out" "Blink" blink
}
test_presets() {
  t_env; trap t_teardown EXIT
  S preset all >/dev/null; assert_eq "$(S get alerts.review.blink)" true all || return 1
  S preset badge >/dev/null; assert_eq "$(S get alerts.review.blink)" false badge && assert_eq "$(S get alerts.review.badge)" true badge2 || return 1
  S preset none >/dev/null; assert_eq "$(S get alerts.enabled)" false none
}
test_badge_toggle_and_none_preset_hide_badge() {
  t_tabs; trap t_teardown EXIT
  p=$(pid_of T2); busy $p; tmux set -p -t $p @state input
  assert_has "$(tmux display -p -t $p '#{E:pane-border-format}')" '✋' 'on by default' || return 1
  S set alerts.input.badge false; S apply
  assert_not_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "✋" toggle || return 1
  S set alerts.input.badge true; S preset none >/dev/null
  assert_not_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "✋" none
}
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
# real attached client: coming back to the window keeps the alert; a key in the tab clears it
test_window_focus_keeps_alert_key_clears_it() {      # slow
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true
  p=$(pid_of T2); busy $p; tmux select-pane -t $p
  /usr/bin/python3 -I - "$ROOT" $p <<'PYTHON'
import subprocess, sys; sys.path.insert(0, sys.argv[1] + "/tests"); from client import Client, tmux
style = lambda: tmux("show", "-p", "-v", "-t", sys.argv[2], "window-style")
scan = lambda: subprocess.run([sys.argv[1] + "/alerts.sh", "apply"])
with Client() as window:
    window.drain(1.2); tmux("set", "-p", "-t", sys.argv[2], "@state", "input"); scan(); window.drain(1.2)      # the alert begins once the window is there: opening one counts as input
    window.send("\033[O", 0.3); window.send("\033[I", 0.6); scan()      # tmux counts activity in whole seconds: these waits are real ones
    if style() != "bg=colour52": raise SystemExit(f"    coming back to the window cleared the alert: [{style()}]")
    window.drain(2.2); window.send("x", 0.4); scan()
    window.wait(lambda: style() == "", "a key in the tab did not clear it", 3)
PYTHON
}
