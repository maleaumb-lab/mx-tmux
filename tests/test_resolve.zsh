S() { "$ROOT/settings.sh" "$@"; }
test_resolve_has_all_keys() {
  t_env; trap t_teardown EXIT
  j=$(S resolve)
  for k in colours.highlight colours.title_active colours.title colours.path colours.input colours.review colours.working shades.input shades.review alerts.enabled layout.mode layout.banner_height app.icon; do
    v=$(print -r -- "$j" | jq -r ".$k // empty"); [[ -n $v ]] || { print "missing $k"; return 1; }
  done
}
test_resolve_shade_matches_alerts() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true
  p=$(pid_of T2); tmux respawn-pane -k -t $p 'sleep 600'; sleep 0.2; tmux set -p -t $p @state input
  "$ROOT/alerts.sh" apply
  assert_eq "$(tmux show -p -v -t $p window-style)" "bg=$(S resolve | jq -r .shades.input)" default-colour || return 1
  S set colours.input '"colour45"'; "$ROOT/alerts.sh" apply
  assert_eq "$(tmux show -p -v -t $p window-style)" "bg=$(S resolve | jq -r .shades.input)" custom-colour
}
test_resolve_lists_icons() {
  t_env; trap t_teardown EXIT
  assert_eq "$(S resolve | jq -r '.icons | join(" ")')" "current 1 2 3 4 5 6 7 8 9 10" icons
}
test_wrong_shaped_settings_fall_back_and_stay_writable() {
  t_env; trap t_teardown EXIT
  print -r -- '{"colours":"x","alerts":{"input":true}}' > $MT_SETTINGS
  assert_eq "$(S resolve | jq -r .colours.input)" colour160 resolve-default &&
  assert_eq "$(S resolve | jq -r .alerts.input.fill)" false alerts-default || return 1
  S pick colours.review colour45 >/dev/null 2>&1; S toggle alerts.input.fill >/dev/null 2>&1
  assert_eq "$(S get colours.review)" colour45 pick-saved && assert_eq "$(S get alerts.input.fill)" true toggle-saved &&
  [[ ! -e $MT_SETTINGS.tmp ]] || { print "stray tmp"; return 1; }
  print -r -- '{"colours":{"input":5}}' > $MT_SETTINGS
  assert_eq "$(S resolve | jq -r .colours.input)" colour160 wrong-leaf-type
}
