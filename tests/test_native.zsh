# The native programs, built from this checkout (lib.zsh: native), never the ones installed on this Mac. tests/run.sh --native runs only these.
test_settings_window_selftest() {
  t_env; trap t_teardown EXIT; local REPLY out; native settings || return
  out=$(MT_ROOT=$ROOT "$REPLY" --selftest); assert_has "$out" "ok colours=" selftest && assert_has "$out" "notifications=5" "notifications page" &&
  assert_eq "$(MT_ROOT=$ROOT "$REPLY" --selftest palette colour27)" "#005fff" palette || return 1
  "$ROOT/settings.sh" set layout.mode '"banner"'; assert_has "$(MT_ROOT=$ROOT "$REPLY" --selftest)" "layout=banner" 'reads the settings of this test'
}
# the icon under the mouse: found where tmux really draws it (seen through a second tmux that shows the board), and lit in the title
test_hover_finds_the_icon_as_drawn() {
  local REPLY; native hover || return; local H=$REPLY
  t_setup; local o=$TMUX_TMPDIR/outer; trap "tmux -S $o kill-server 2>/dev/null; t_teardown" EXIT
  local a=$(pid_of T1) sb=$(pid_of SIDEBAR) row col k sym n line rows fmt
  env -u TMUX tmux -S $o -f /dev/null new-session -d -x 202 -y 61 "TERM=xterm-256color tmux -S $TMUX attach -t board"; tmux -S $o set -g status off
  tmux select-pane -t $a; till 5 '[[ "$(tmux -S $o capture-pane -p | head -1)" == *✎*✎* ]]' || { print "    the board does not show"; return 1; }
  rows=("${(@f)$(tmux -S $o capture-pane -p)}"); line=$rows[1]; local x=$(tmux display -p -t $a '#{pane_left}') w=$(tmux display -p -t $a '#{pane_width}')
  line=${${(mr:$(( x + w )):)line}}; rows=$line      # up to the right edge of T1
  for sym n in ✎ 8 ⇱ 3; do
    k=${line%$sym*}; col=${(m)#k}
    assert_eq "$("$H" hit board $col 0)" "$a-$n" "$sym at column $col" && assert_eq "$("$H" hit board $(( col - 1 )) 0)" "$a-$n" "$sym: the blank before it too" || return 1
  done
  assert_eq "$("$H" hit board $(( x + 4 )) 0)$("$H" hit board $col 3)" "" 'nothing on the name or in the tab' || return 1
  k=${line%Settings*}; assert_eq "$("$H" hit board ${(m)#k} 0)" "$sb-5" 'settings' || return 1
  fmt=$(tmux show -v -t board pane-border-format); tmux set -g @hover "$a-8"
  assert_has "$(tmux display -p -t $a "$fmt")" "#[fg=colour220]#[range=control|8]#[bg=colour240 bold] ✎ " lit && assert_not_has "$(tmux display -p -t $(pid_of T2) "$fmt")" "bg=colour240" 'only that one' && assert_has "$(tmux display -p -t $(pid_of T2) "$fmt")" "#[fg=colour220]#[range=control|8] ✎" 'coloured without the mouse too'
}
# the ↗ of a minimized tab: found where the bar draws it
test_hover_finds_the_restore_arrow() {
  local REPLY; native hover || return; local H=$REPLY
  t_setup; trap t_teardown EXIT; "$ROOT/layout.sh" to banner board
  local p=$(pid_of T2) sb=$(pid_of SIDEBAR) y w x top
  tmux set -t "=board:" @min_open 1; BOARD=board "$ROOT/tabs.sh" minimize $p; y=$(rowof "min|board|$p"); till 5 '[[ "$(tmux show -p -v -t '$sb' @arrows)" == '$y' ]]' || { print "    the bar did not list its ↗"; return 1; }
  read -r x top w <<< "$(tmux display -p -t $sb '#{pane_left} #{pane_top} #{pane_width}')"
  assert_eq "$("$H" hit board $(( x + w - 2 )) $(( top + y )))" "$sb-r$y" 'found' && assert_eq "$("$H" hit board $(( x + w - 5 )) $(( top + y )))$("$H" hit board $(( x + w - 2 )) $(( top + y + 1 )))" "" 'only there'
}
# ✎ ▲ ▼ ✕ of the boards: found where the bar draws them, in colour under the mouse only, and where a click counts for the same icon
test_hover_lights_the_icons_of_a_board() {
  local REPLY; native hover || return; local H=$REPLY
  t_setup; trap t_teardown EXIT; "$ROOT/ws.sh" new /tmp "" >/dev/null; "$ROOT/ws.sh" switch board ""
  local sb=$(live SIDEBAR | cut -d' ' -f2) y y2 w x top n sym k line plain
  y=$(rowof 'name|board') y2=$(rowof 'name|board-2')
  row() { tmux capture-pane -e -p -t $sb | sed -n "$(( y + 1 ))p"; }
  till 5 '[[ "$(tmux show -p -v -t $sb @icons)" == *"$y:2:"*"$y2:3:"* ]]' || { print "    the bar did not say where its icons are"; return 1; }
  read -r x top w <<< "$(tmux display -p -t $sb '#{pane_left} #{pane_top} #{pane_width}')"
  line=$(tmux capture-pane -p -t $sb | sed -n "$(( y + 1 ))p"); plain=$(row)
  for sym n in ✎ 0 ▲ 1 ▼ 2 ✕ 3; do
    k=${line%$sym*}; k=${(m)#k}
    assert_eq "$("$H" hit board $(( x + k )) $(( top + y )))" "$sb-r$y.$n" "$sym" && assert_eq "$("$H" hit board $(( x + k - 1 )) $(( top + y )))" "$sb-r$y.$n" "the blank before $sym" || return 1
    tmux set -g @hover "$sb-r$y.$n"; tmux send-keys -t $sb h
    till 3 '[[ "$(row)" != "$plain" ]]' || { print "    $sym: no colour under the mouse"; return 1; }
    assert_eq "$(tmux capture-pane -p -t $sb | sed -n "$(( y + 1 ))p")" "$line" "$sym: nothing moves" || return 1
    case $n in 0) k='38;5;220m' ;; 3) k='38;5;203m' ;; *) k='38;5;39m' ;; esac
    assert_has "${$(row)##*$k}" "$sym" "$sym in its colour" || return 1
    tmux set -g @hover ""; tmux send-keys -t $sb h; till 3 '[[ "$(row)" == "$plain" ]]' || { print "    $sym stays coloured"; return 1; }
  done
  assert_eq "$("$H" hit board $(( x + 4 )) $(( top + y )))$("$H" hit board $(( x + w - 5 )) $(( top + y2 )))" "" 'not on the name, no ▲ ▼ on another board' &&
    assert_eq "$("$H" hit board $(( x + w - 2 )) $(( top + y2 )))" "$sb-r$y2.3" '✕ of the other board'
}
