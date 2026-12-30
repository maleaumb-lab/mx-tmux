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
test_an_unreadable_file_falls_back_and_stays_writable() {
  t_env; trap t_teardown EXIT; local bad
  for bad in '{"colours":' '{"layout":{"mode":"banner"}}}' '{"colours":"x","alerts":{"input":true}}' '{"colours":{"input":5}}'; do      # cut off, one brace too many, wrong shapes, wrong type
    print -rn -- $bad > $MT_SETTINGS
    assert_eq "$(S get colours.input)|$(S resolve | jq -r '.colours.input, .alerts.input.fill' | tr '\n' ' ')" 'colour160|colour160 false ' "$bad" || return 1
  done
  print -rn -- '{"colours":' > $MT_SETTINGS; S set layout.mode '"banner"' || return 1
  jq . $MT_SETTINGS >/dev/null || { print "file not valid json"; return 1; }
  assert_eq "$(S get layout.mode)" banner rewritten || return 1
  print -r -- '{"colours":"x","alerts":{"input":true}}' > $MT_SETTINGS
  S pick colours.review colour45 >/dev/null 2>&1; S toggle alerts.input.fill >/dev/null 2>&1
  assert_eq "$(S get colours.review)" colour45 pick-saved && assert_eq "$(S get alerts.input.fill)" true toggle-saved &&
  [[ ! -e $MT_SETTINGS.tmp ]] || { print "stray tmp"; return 1; }
}
