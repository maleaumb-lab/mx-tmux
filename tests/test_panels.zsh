# Panels box: up to 3 panels, each the output of a configured command. No board needed, only panels.py.
P() { MT_PANELS=$TP/p.json MT_STATE=$TP/st /usr/bin/python3 -I "$ROOT/panels.py" "$@" | sed $'s/\x1b\\[[0-9;]*m//g'; }
tp_setup() { mkdir -p ${MT_TEST_BASE:-/tmp}; TP=$(mktemp -d ${MT_TEST_BASE:-/tmp}/mt-test.panels.XXXXXX); }
tp_end() { rm -rf "$TP"; }

test_no_config_says_how_to_start() {
  tp_setup; trap tp_end EXIT
  c=$(P); assert_has "$c" "No panels yet" empty && assert_has "$c" "--init" hint
}
test_init_writes_three_panels_and_never_overwrites() {
  tp_setup; trap tp_end EXIT
  MT_PANELS=$TP/p.json /usr/bin/python3 -I "$ROOT/panels.py" --init >/dev/null
  assert_eq "$(jq '.panels|length' $TP/p.json)" 3 'starter panels' || return 1
  print '{"panels":[]}' > $TP/p.json; MT_PANELS=$TP/p.json /usr/bin/python3 -I "$ROOT/panels.py" --init | grep -q "not touched" && assert_eq "$(cat $TP/p.json)" '{"panels":[]}' 'kept'
}
test_each_panel_shows_its_title_and_its_command_output() {
  tp_setup; trap tp_end EXIT
  print '{"panels":[{"title":"Alpha","cmd":"echo one"},{"title":"Beta","cmd":"echo two"},{"title":"Gamma","cmd":"echo three"}]}' > $TP/p.json
  c=$(P); assert_has "$c" "Alpha" a && assert_has "$c" "one" a1 && assert_has "$c" "Beta" b && assert_has "$c" "two" b1 && assert_has "$c" "Gamma" c && assert_has "$c" "three" c1
}
test_a_fourth_panel_is_ignored_and_said() {
  tp_setup; trap tp_end EXIT
  print '{"panels":[{"cmd":"echo a"},{"cmd":"echo b"},{"cmd":"echo c"},{"title":"Fourth","cmd":"echo d"}]}' > $TP/p.json
  c=$(P); assert_not_has "$c" "Fourth" no-fourth && assert_has "$c" "only the first 3" said
}
test_room_is_shared_and_the_long_panel_is_cut_with_dots() {
  tp_setup; trap tp_end EXIT
  print '{"panels":[{"title":"Short","cmd":"echo hi"},{"title":"Long","cmd":"seq 1 40"}]}' > $TP/p.json
  c=$(MT_LINES=8 P); assert_has "$c" "hi" short-kept && assert_has "$c" "…" cut && (( $(print -r -- "$c" | wc -l) <= 8 )) || { print "too many lines: $(print -r -- "$c" | wc -l)"; return 1; }
}
test_failing_and_slow_commands_show_a_warning_not_a_crash() {
  tp_setup; trap tp_end EXIT
  print '{"panels":[{"title":"Bad","cmd":"echo oops >&2; exit 3"},{"title":"Slow","cmd":"sleep 5","timeout":1},{"title":"Ok","cmd":"echo fine"}]}' > $TP/p.json
  c=$(P); assert_has "$c" "exit 3: oops" fail && assert_has "$c" "no answer after 1 s" slow && assert_has "$c" "fine" others-still-show
}
test_output_is_cached_for_refresh_seconds_and_compact_cmd_is_used_in_the_banner() {
  tp_setup; trap tp_end EXIT
  print '{"panels":[{"title":"T","cmd":"date +%N","compact_cmd":"echo small","refresh":60}]}' > $TP/p.json
  a=$(P); b=$(P); assert_eq "$a" "$b" 'cached within refresh' || return 1
  assert_has "$(P --compact)" "small" compact
}
test_bad_json_is_reported() {
  tp_setup; trap tp_end EXIT
  print '{nope' > $TP/p.json; assert_has "$(P)" "not valid JSON" bad
}
