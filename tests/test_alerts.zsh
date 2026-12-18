S() { "$ROOT/settings.sh" "$@"; }
A() { "$ROOT/alerts.sh" "$@"; }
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
busy() { tmux respawn-pane -k -t $1 'sleep 600'; sleep 0.2; }   # alerts only apply to panes running something
pv() { tmux show -p -v -t $1 $2 2>/dev/null; }
test_fill_and_outline_applied() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true; S set alerts.input.outline true
  p=$(pid_of T2); busy $p; tmux set -p -t $p @state input
  A apply
  assert_eq "$(pv $p window-style)" "bg=colour52" fill &&
  assert_eq "$(pv $p pane-border-style)" "fg=colour160" outline
}
test_ack_clears_styles_keeps_input_badge() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true; S set alerts.input.outline true
  p=$(pid_of T2); busy $p; tmux set -p -t $p @state input; A apply
  A ack $p
  assert_eq "$(pv $p window-style)" "" fill-cleared &&
  assert_eq "$(pv $p @state)" input state-kept &&
  assert_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "NEEDS INPUT" badge-kept
}
test_ack_review_hides_badge_and_count() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T3); busy $p; tmux set -p -t $p @state review
  print "review|$(date +%s)|deliverable" > $MT_STATE/${p#%}
  A ack $p; sleep 2.5
  assert_not_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "READY FOR REVIEW" badge-hidden &&
  assert_has "$(tmux capture-pane -p -t $(pid_of DASHBOARD))" "0 review" count
}
test_new_state_rearms() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true
  p=$(pid_of T3); busy $p; tmux set -p -t $p @state review; A ack $p
  echo '{"tool_name":"AskUserQuestion"}' | TMUX_PANE=$p python3 "$ROOT/state-hook.py" PreToolUse; sleep 1
  assert_eq "$(pv $p @ack)" 0 ack-reset &&
  assert_eq "$(pv $p window-style)" "bg=colour52" rearmed
}
test_disabled_means_no_styles() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true; S set alerts.enabled false
  p=$(pid_of T2); busy $p; tmux set -p -t $p @state input; A apply
  assert_eq "$(pv $p window-style)" "" none
}
test_shell_pane_gets_no_alert() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true
  p=$(pid_of T2); tmux set -p -t $p @state input; A apply
  assert_eq "$(pv $p window-style)" "" shell
}
test_floating_pane_ignored() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true
  f=$(tmux new-pane -d -t board -P -F '#{pane_id}' 'sleep 600' 2>/dev/null) || { print "no floating support"; return 1; }
  tmux set -p -t $f @state input; A apply
  assert_eq "$(pv $f window-style)" "" floating
}
test_blink_single_loop_exits() {
  t_setup; trap t_teardown EXIT
  t_board board-2 4
  S set alerts.input.blink true
  p=$(pid_of T2); busy $p; tmux set -p -t $p @state input
  q=$(pid_of T2 board-2); busy $q; tmux set -p -t $q @state input
  A apply; A apply; sleep 0.5
  assert_eq "$(steady_loops)" 1 one-loop || return 1
  tmux set -p -t $p @state working; tmux set -p -t $q @state working; sleep 2
  assert_eq "$(loops)" 0 exited
}
test_focus_hook_registered() {
  t_setup; trap t_teardown EXIT
  assert_has "$(tmux show-hooks -t board client-focus-in)" "@focus_at" focus-stamped
}
test_alerts_menu() {
  t_setup; trap t_teardown EXIT
  out=$(MT_DRYRUN=1 S menu alerts)
  assert_has "$out" "Badge only" preset && assert_has "$out" "Input" input && assert_has "$out" "Blink" blink
}
test_presets() {
  t_env; trap t_teardown EXIT
  S preset all >/dev/null; assert_eq "$(S get alerts.review.blink)" true all || return 1
  S preset badge >/dev/null; assert_eq "$(S get alerts.review.blink)" false badge && assert_eq "$(S get alerts.review.badge)" true badge2 || return 1
  S preset none >/dev/null; assert_eq "$(S get alerts.enabled)" false none
}
test_blink_start_is_atomic() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.blink true
  p=$(pid_of T2); busy $p; tmux set -p -t $p @state input
  local i; for i in 1 2 3 4 5 6; do ( "$ROOT/alerts.sh" blink "$MT_STATE" & ); done; sleep 1
  assert_eq "$(steady_loops)" 1 one-loop-under-race
}
test_tab_started_by_the_launcher_gets_its_alert() {   # ▷ runs the CLI under llm.sh: tmux names such a tab "zsh"
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true; S set alerts.input.outline true
  p=$(pid_of T3); tmux set -p -t $p @llm_run some-launch \; set -p -t $p @llm claude \; set -p -t $p @state input
  A apply
  assert_eq "$(pv $p window-style)" "bg=colour52" fill && assert_eq "$(pv $p pane-border-style)" "fg=colour160" outline
}
