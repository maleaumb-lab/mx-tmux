pillow() { /usr/bin/python3 -c 'import PIL' 2>/dev/null || { skip 'no Pillow for the system python (draws the icon)'; return 77; }; }
fake_app() { export MT_APP=$TMUX_TMPDIR/Fake.app MT_NO_DOCK=1; mkdir -p $MT_APP/Contents/Resources; }
test_icon_choice_builds_icns() {
  pillow || return
  t_env; trap t_teardown EXIT; fake_app
  "$ROOT/icon.sh" 6 || return 1
  [[ -s $MT_APP/Contents/Resources/applet.icns ]] || { print "no icns"; return 1; }
  assert_eq "$(S get app.icon)" 6 saved
}
test_icon_current_default() {
  pillow || return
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
  t_tabs; trap t_teardown EXIT
  out=$(MT_DRYRUN=1 S menu icon)
  assert_has "$out" "Current" cur && assert_has "$out" "Option 8" eight && assert_has "$(MT_DRYRUN=1 S menu main)" "App icon" main
}
test_build_app_completes() {
  t_env; trap t_teardown EXIT
  MT_APP=$TMUX_TMPDIR/T.app MT_NO_DOCK=1 MT_NO_LINKS=1 "$ROOT/build-app.sh" >/dev/null 2>&1; assert_eq $? 0 rc &&
  [[ -s $TMUX_TMPDIR/T.app/Contents/Resources/applet.icns ]]
}
