geo() { tmux display -p -t $1 '#{pane_left} #{pane_top} #{pane_width} #{pane_height}'; }
D() { BOARD=board "$ROOT/tabs.sh" drop "$@" >/dev/null 2>&1; }
mid() { read l t w h <<< "$(geo $1)"; print -r -- "$(( l + w / 2 )) $(( t + h / 2 ))"; }
title() { read l t w h <<< "$(geo $1)"; print -r -- "$(( l + w - 3 )) $(( t - 1 ))"; }   # far right of the title row = "the line"
test_drop_on_tab_swaps() {
  t_setup; trap t_teardown EXIT
  a=$(pid_of T1); b=$(pid_of T3); ga=$(geo $a); gb=$(geo $b)
  D $a $(mid $b)
  assert_eq "$(geo $a)" "$gb" moved && assert_eq "$(geo $b)" "$ga" swapped && assert_eq "$(tmux display -p -t $a '#{@label}')" T3 relabelled
}
test_drop_on_title_row_counts() {
  t_setup; trap t_teardown EXIT
  a=$(pid_of T1); b=$(pid_of T4); gb=$(geo $b)
  D $a $(title $b)
  assert_eq "$(geo $a)" "$gb" dropped-on-title-line
}
test_drop_on_dashboard_refused() {
  t_setup; trap t_teardown EXIT
  a=$(pid_of T1); ga=$(geo $a); dg=$(geo $(pid_of DASHBOARD))
  D $a $(mid $(pid_of DASHBOARD))
  assert_eq "$(geo $a)" "$ga" stays && assert_eq "$(geo $(pid_of DASHBOARD))" "$dg" dashboard-fixed
}
test_drag_from_dashboard_refused() {
  t_setup; trap t_teardown EXIT
  d=$(pid_of DASHBOARD); dg=$(geo $d)
  D $d $(mid $(pid_of T1))
  assert_eq "$(geo $d)" "$dg" dashboard-never-moves
}
test_drop_on_self_or_nowhere_is_noop() {
  t_setup; trap t_teardown EXIT
  a=$(pid_of T1); ga=$(geo $a)
  D $a $(mid $a); D $a 9999 9999
  assert_eq "$(geo $a)" "$ga" noop
}
test_title_hit_detects_source() {
  t_setup; trap t_teardown EXIT
  b=$(pid_of T3)
  assert_eq "$(BOARD=board "$ROOT/tabs.sh" title-at $(title $b))" "$b" title-row &&
  assert_eq "$(BOARD=board "$ROOT/tabs.sh" title-at $(mid $b))" "" not-content
}

# a drag that starts inside a tab and crosses a border must not resize or move anything (tests/drag_probe.py drives a real client)
test_selection_drag_across_a_border_does_not_resize() {
  t_setup; trap t_teardown EXIT
  local p=$(pid_of T1) S=$TMUX_TMPDIR/tmux-$UID/default w0 w1
  tmux respawn-pane -k -t $p "printf '\\033[?1000h\\033[?1002h\\033[?1006h'; seq 1 200; exec cat"; sleep 0.6   # an app that reports the mouse
  /usr/bin/python3 "$ROOT/tests/drag_probe.py" $S 60,20 70,20 80,20 81,20 82,20 83,20 83,21 >/dev/null; sleep 0.3
  w0=$(tmux display -p -t $p '#{pane_width}')
  /usr/bin/python3 "$ROOT/tests/drag_probe.py" $S 60,20 70,20 80,20 81,20 82,20 83,20 83,21 >/dev/null; sleep 0.3
  w1=$(tmux display -p -t $p '#{pane_width}')
  assert_eq $w1 $w0 'selecting across the border leaves the width alone' || return 1
  /usr/bin/python3 "$ROOT/tests/drag_probe.py" $S 83,30 84,30 86,30 88,30 >/dev/null; sleep 0.3
  [[ $(tmux display -p -t $p '#{pane_width}') -gt $w0 ]] || { print 'dragging the border itself no longer resizes'; return 1; }
}
