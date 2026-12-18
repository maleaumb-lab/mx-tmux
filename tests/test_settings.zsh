S() { "$ROOT/settings.sh" "$@"; }
test_defaults_when_missing() {
  t_env; trap t_teardown EXIT
  assert_eq "$(S get colours.input)" colour160 input &&
  assert_eq "$(S get layout.mode)" grid layout &&
  assert_eq "$(S get alerts.review.badge)" true badge
}
test_set_then_get() {
  t_env; trap t_teardown EXIT
  S set colours.input '"colour196"' &&
  assert_eq "$(S get colours.input)" colour196 set &&
  assert_eq "$(S get colours.review)" colour27 untouched
}
test_corrupt_file_falls_back() {
  t_env; trap t_teardown EXIT
  print -n '{"colours":' > $MT_SETTINGS
  assert_eq "$(S get colours.input)" colour160 fallback || return 1
  S set layout.mode '"banner"' || return 1
  jq . $MT_SETTINGS >/dev/null || { print "file not valid json"; return 1; }
  assert_eq "$(S get layout.mode)" banner rewritten
}
test_set_rejects_invalid_value() {
  t_env; trap t_teardown EXIT
  S set colours.input '"colour1"' || return 1
  before=$(cat $MT_SETTINGS)
  S set colours.input 'not json' 2>/dev/null && { print "should exit 1"; return 1; }
  assert_eq "$(cat $MT_SETTINGS)" "$before" unchanged
}
test_false_values_print_false() {
  t_env; trap t_teardown EXIT
  assert_eq "$(S get alerts.input.fill)" false default-false &&
  S set alerts.enabled false && assert_eq "$(S get alerts.enabled)" false set-false
}
