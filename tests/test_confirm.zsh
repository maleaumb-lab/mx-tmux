T() { BOARD=board NOWIN=1 "$ROOT/tabs.sh" "$@" >/dev/null 2>&1; }
alive() { tmux list-panes -a -F '#{pane_id}' | grep -qx -- "$1"; }
test_close_needs_two_clicks() {
  export MT_ARM_SECS=1; t_setup; trap t_teardown EXIT
  local p k out
  for k in 1 2 3 4; do assert_has "$(tmux list-keys -T root MouseDown1Control$k)" "|| true" "icon $k silent" || return 1; done
  T add $(pid_of T1); p=$(pid_of T1); tmux respawn-pane -k -t $p 'sleep 600'      # something runs in it
  out=$(MT_DRYRUN=1 BOARD=board "$ROOT/tabs.sh" close $p 2>&1)
  assert_not_has "$out" "confirm-before" 'no extra question' && alive $p && assert_eq "$(tmux show -p -v -t $p @armed)" close armed &&
  assert_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "Close?" label-shown || return 1
  till 4 '[[ -z $(tmux show -p -v -t $p @armed 2>/dev/null) ]]' || { print "still armed"; return 1; }
  unset MT_ARM_SECS; T close $p; alive $p || { print "an expired first click closed it"; return 1; }
  T close $p; ! alive $p || { print "not closed on second click"; return 1; }
}
