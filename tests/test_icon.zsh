S() { "$ROOT/settings.sh" "$@"; }
fake_app() { export MT_APP=$TMUX_TMPDIR/Fake.app MT_NO_DOCK=1; mkdir -p $MT_APP/Contents/Resources; }
test_icon_choice_builds_icns() {
  t_env; trap t_teardown EXIT; fake_app
  "$ROOT/icon.sh" 6 || return 1
  [[ -s $MT_APP/Contents/Resources/applet.icns ]] || { print "no icns"; return 1; }
  assert_eq "$(S get app.icon)" 6 saved
}
test_icon_current_default() {
  t_env; trap t_teardown EXIT; fake_app
  assert_eq "$(S get app.icon)" 10 default &&
  "$ROOT/icon.sh" current && [[ -s $MT_APP/Contents/Resources/applet.icns ]]
}
test_icon_invalid_rejected() {
  t_env; trap t_teardown EXIT; fake_app
  "$ROOT/icon.sh" 42 2>/dev/null && { print "42 accepted"; return 1; }
  [[ ! -e $MT_APP/Contents/Resources/applet.icns ]]
}
test_icon_menu_lists_all() {
  t_setup; trap t_teardown EXIT
  out=$(MT_DRYRUN=1 S menu icon)
  assert_has "$out" "Current" cur && assert_has "$out" "Option 8" eight && assert_has "$(MT_DRYRUN=1 S menu main)" "App icon" main
}
