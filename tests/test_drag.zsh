D() { BOARD=board "$ROOT/tabs.sh" drop "$@" >/dev/null 2>&1; }
mid() { read l t w h <<< "$(geo $1)"; print -r -- "$(( l + w / 2 )) $(( t + h / 2 ))"; }
title() { read l t w h <<< "$(geo $1)"; print -r -- "$(( l + w - 3 )) $(( t - 1 ))"; }   # far right of the title row = "the line"
test_drop_swaps_tabs_and_never_moves_the_dashboard() {
  t_tabs; trap t_teardown EXIT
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

# a drag that starts inside a tab and crosses a border must not resize or move anything; one that starts on the border does
test_selection_drag_across_a_border_does_not_resize() {
  t_tabs; trap t_teardown EXIT; local p=$(pid_of T1)
  tmux respawn-pane -k -t $p "printf '\\033[?1000h\\033[?1002h\\033[?1006h'; seq 1 200; exec cat"; sees $p $'\n200'   # an app that reports the mouse
  /usr/bin/python3 -I - "$ROOT/tests" $p <<'PYTHON'
import sys; sys.path.insert(0, sys.argv[1]); from client import Client, tmux
pane = sys.argv[2]; width = lambda: int(tmux("display", "-p", "-t", pane, "#{pane_width}"))
with Client(rows=61) as window:
    before, edge = width(), int(tmux("display", "-p", "-t", pane, "#{pane_right}")) + 1      # the border right of T1
    window.drag((59, 19), *[(edge + d, 19) for d in (-10, -2, -1, 0, 1)], (edge + 1, 20))
    window.drain(0.4)
    if "^[[<32;" not in tmux("capture-pane", "-p", "-t", pane): raise SystemExit("    the program in the tab did not get the drag")
    if width() != before: raise SystemExit(f"    selecting across the border changed the width: {before} -> {width()}")
    window.drag((edge, 29), (edge + 1, 29), (edge + 3, 29), (edge + 5, 29))
    window.wait(lambda: width() > before, "dragging the border itself no longer resizes", 4)
PYTHON
}
