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
  for sym n in ◉ 3 ✎ 8 ⇱ 4; do
    k=${line%$sym*}; col=${(m)#k}
    assert_eq "$("$H" hit board $col 0)" "$a-$n" "$sym at column $col" && assert_eq "$("$H" hit board $(( col - 1 )) 0)" "$a-$n" "$sym: the blank before it too" || return 1
  done
  # T2 can be closed: it has − too
  local b=$(pid_of T2) l2; read -r x w <<< "$(tmux display -p -t $b '#{pane_left} #{pane_width}')"; l2=${(mr:$(( x + w )):)${(f)"$(tmux -S $o capture-pane -p)"}[1]}
  for sym n in ◉ 3 − 5 ⇱ 4 ✕ 2; do k=${l2%$sym*}; assert_eq "$("$H" hit board ${(m)#k} 0)" "$b-$n" "T2: $sym" || return 1; done
  x=$(tmux display -p -t $a '#{pane_left}')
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
  BOARD=board "$ROOT/tabs.sh" minimize $p; y=$(rowof "min|board|$p"); till 5 '[[ "$(tmux show -p -v -t '$sb' @arrows)" == '$y' ]]' || { print "    the bar did not list its ↗"; return 1; }
  read -r x top w <<< "$(tmux display -p -t $sb '#{pane_left} #{pane_top} #{pane_width}')"
  assert_eq "$("$H" hit board $(( x + w - 2 )) $(( top + y )))" "$sb-r$y" 'found' && assert_eq "$("$H" hit board $(( x + w - 5 )) $(( top + y )))$("$H" hit board $(( x + w - 2 )) $(( top + y + 1 )))" "" 'only there'
}
