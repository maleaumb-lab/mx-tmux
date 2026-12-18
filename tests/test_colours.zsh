S() { "$ROOT/settings.sh" "$@"; }
test_border_format_uses_setting() {
  t_setup; trap t_teardown EXIT
  S set colours.input '"colour196"' && S apply
  assert_has "$(tmux show -v -t board pane-border-format)" "bg=colour196" input-colour
}
test_apply_reaches_all_boards() {
  t_setup; trap t_teardown EXIT
  t_board board-2 4
  S set colours.review '"colour135"' && S apply
  assert_has "$(tmux show -v -t board pane-border-format)" colour135 board &&
  assert_has "$(tmux show -v -t board-2 pane-border-format)" colour135 board-2
}
test_custom_invalid_colour_rejected() {
  t_env; trap t_teardown EXIT
  S validate '#ff88' && { print "#ff88 accepted"; return 1; }
  S validate rde && { print "rde accepted"; return 1; }
  S validate '#ff8800' && S validate colour45 && S validate red
}
test_dashboard_title_has_settings() {
  t_setup; trap t_teardown EXIT
  d=$(pid_of DASHBOARD)
  assert_has "$(tmux display -p -t $d '#{E:pane-border-format}')" "⚙ Settings" dash-title &&
  assert_not_has "$(tmux display -p -t $(pid_of T1) '#{E:pane-border-format}')" "⚙ Settings" t1-title
}
test_reset() {
  t_env; trap t_teardown EXIT
  S set colours.input '"colour1"' && S reset
  [[ ! -f $MT_SETTINGS ]] || { print "file still there"; return 1; }
  assert_eq "$(S get colours.input)" colour160 default
}
test_menu_builds() {
  t_setup; trap t_teardown EXIT
  # display-menu needs a client; dry-run prints the command it would run
  out=$(MT_DRYRUN=1 S menu colours)
  assert_has "$out" "display-menu" menu && assert_has "$out" "Input" input-item
  out=$(MT_DRYRUN=1 S menu colour colours.input)
  assert_has "$out" "Custom" custom && assert_has "$out" "colour196" swatch
}
test_dashboard_badge_uses_setting() {
  t_setup; trap t_teardown EXIT
  S set colours.input '"colour196"'
  p=$(pid_of T1); tmux respawn-pane -k -t $p 'sleep 60'; sleep 0.3
  print "input|$(date +%s)|question" > $MT_STATE/${p#%}; tmux set -p -t $p @state input
  sleep 2.5
  assert_has "$(tmux capture-pane -p -e -t $(pid_of DASHBOARD))" "48;5;196" dashboard-badge
}
test_dashboard_hex_colour_code() {
  t_env; trap t_teardown EXIT
  S set colours.input '"#ff8800"'
  source "$ROOT/mt.zsh"; grep -q 'mt_sgr "$v\[1\]"' "$ROOT/dashboard.sh" || { print "dashboard no longer converts its colours with mt_sgr"; return 1; }
  assert_eq "$(mt_sgr "$(S get colours.input)" '5;160')" "2;255;136;0" hex
}
test_review_default_is_deeper_blue() {
  t_env; trap t_teardown EXIT
  assert_eq "$(S get colours.review)" colour27 review-default
}
test_path_colour_pink_and_settable() {
  t_setup; trap t_teardown EXIT
  assert_eq "$(S get colours.path)" colour211 default-pink &&
  assert_has "$(tmux show -v -t board pane-border-format)" "#[fg=colour211]#{b:pane_current_path}" pink || return 1
  S set colours.path '"colour45"'; S apply
  assert_has "$(tmux show -v -t board pane-border-format)" "#[fg=colour45]#{b:pane_current_path}" settable &&
  assert_has "$(MT_DRYRUN=1 S menu colours)" "Folder name" in-menu
}
test_settings_button_gold_box() {
  t_setup; trap t_teardown EXIT
  assert_has "$(tmux display -p -t $(pid_of DASHBOARD) '#{E:pane-border-format}')" "bg=#3d3214" gold-box
}
test_menu_passes_client_as_separate_argument() {
  t_env; trap t_teardown EXIT
  assert_has "$(MT_DRYRUN=1 S menu main /dev/ttys9)" "'-c' '/dev/ttys9'" menu-client &&
  assert_has "$(MT_DRYRUN=1 S custom colours.input /dev/ttys9)" "'-c' '/dev/ttys9'" prompt-client
}
