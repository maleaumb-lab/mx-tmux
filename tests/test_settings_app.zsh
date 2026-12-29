APPBIN="$HOME/Applications/MultitaskTmux Settings.app/Contents/MacOS/MultitaskTmuxSettings"
test_selftest_when_built() {
  t_env; trap t_teardown EXIT
  [[ -x $APPBIN ]] || { print "skipped: settings window not built"; return 0; }
  out=$(MT_ROOT=$ROOT "$APPBIN" --selftest); assert_has "$out" "ok colours=" selftest && assert_has "$out" "notifications=5" "notifications page" &&
  assert_eq "$(MT_ROOT=$ROOT "$APPBIN" --selftest palette colour27)" "#005fff" palette
}
test_gear_binding_opens_app() {
  t_setup; trap t_teardown EXIT
  assert_has "$(tmux list-keys -T root MouseDown1Control5)" "open -a 'MultitaskTmux Settings'" gear &&
  assert_has "$(tmux list-keys -T prefix S)" "MultitaskTmux Settings" ctrl-b-S
}
test_text_menu_on_ctrl_b_g() {
  t_setup; trap t_teardown EXIT
  assert_has "$(tmux list-keys -T prefix G)" "settings.sh' menu main" ctrl-b-G
}
