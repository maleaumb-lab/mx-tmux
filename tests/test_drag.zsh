geo() { tmux display -p -t $1 '#{pane_left} #{pane_top} #{pane_width} #{pane_height}'; }
D() { BOARD=board "$ROOT/tabs.sh" drop "$@" >/dev/null 2>&1; }
mid() { read l t w h <<< "$(geo $1)"; print -r -- "$(( l + w / 2 )) $(( t + h / 2 ))"; }
title() { read l t w h <<< "$(geo $1)"; print -r -- "$(( l + w - 3 )) $(( t - 1 ))"; }   # far right of the title row = "the line"
test_drop_swaps_tabs_and_never_moves_the_dashboard() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T1) b=$(pid_of T3) c=$(pid_of T4) d=$(pid_of DASHBOARD) ga dg
  ga=$(geo $a); dg=$(geo $d); gb=$(geo $b)
  assert_eq "$(BOARD=board "$ROOT/tabs.sh" title-at $(title $b))" "$b" 'a title row can be grabbed' &&
  assert_eq "$(BOARD=board "$ROOT/tabs.sh" title-at $(mid $b))" "" 'the content cannot' || return 1
  D $a $(mid $a); D $a 9999 9999; D $a $(mid $d); D $d $(mid $a); BOARD=board "$ROOT/tabs.sh" kill $d 2>/dev/null
  assert_eq "$(geo $a)|$(geo $d)" "$ga|$dg" 'on itself, outside, on the dashboard, the dashboard itself: nothing moves or closes' || return 1
  D $a $(mid $b)
  assert_eq "$(geo $a)|$(geo $b)" "$gb|$ga" swapped && assert_eq "$(tmux display -p -t $a '#{@label}')" T3 relabelled || return 1
  gb=$(geo $c); D $a $(title $c); assert_eq "$(geo $a)" "$gb" 'dropped on a title row'
}

# a drag that starts inside a tab and crosses a border must not resize or move anything (tests/drag_probe.py drives a real client)
test_selection_drag_across_a_border_does_not_resize() {
  t_setup; trap t_teardown EXIT
  local p=$(pid_of T1) S=$TMUX_TMPDIR/tmux-$UID/default w0 w1 x way
  x=$(tmux display -p -t $p '#{e|+:#{pane_right},2}')      # the border right of T1, 1-based like the mouse
  way=(60,20 $((x-10)),20 $((x-2)),20 $((x-1)),20 $x,20 $((x+1)),20 $((x+1)),21)
  tmux respawn-pane -k -t $p "printf '\\033[?1000h\\033[?1002h\\033[?1006h'; seq 1 200; exec cat"; sleep 0.6   # an app that reports the mouse
  /usr/bin/python3 "$ROOT/tests/drag_probe.py" $S $way >/dev/null; sleep 0.3
  w0=$(tmux display -p -t $p '#{pane_width}')
  /usr/bin/python3 "$ROOT/tests/drag_probe.py" $S $way >/dev/null; sleep 0.3
  w1=$(tmux display -p -t $p '#{pane_width}')
  assert_eq $w1 $w0 'selecting across the border leaves the width alone' || return 1
  /usr/bin/python3 "$ROOT/tests/drag_probe.py" $S $x,30 $((x+1)),30 $((x+3)),30 $((x+5)),30 >/dev/null; sleep 0.3
  [[ $(tmux display -p -t $p '#{pane_width}') -gt $w0 ]] || { print 'dragging the border itself no longer resizes'; return 1; }
}
