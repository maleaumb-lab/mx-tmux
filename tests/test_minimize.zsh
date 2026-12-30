# − minimize: the tab leaves the grid but keeps running in mt-min; the boards bar lists it; a click (restore) puts it back.
tabs_on() { tmux list-panes -t "=${1:-board}:" -f '#{==:#{pane_floating_flag},0}' -F '#{@label}' | grep -c '^T'; }


test_minimize_keeps_it_running_lists_it_and_restores() {
  t_setup; trap t_teardown EXIT
  tmux set -t "=board:" @min_open 1
  local p=$(pid_of T1) n=$(tabs_on) d=$(pid_of DASHBOARD) pid
  BOARD=board "$ROOT/tabs.sh" minimize $p
  assert_eq "$(tmux display -p -t $p '#{session_name}') $(tabs_on)" "board $n" 'a tab of the minimum grid stays' || return 1
  BOARD=board "$ROOT/tabs.sh" add $p >/dev/null; n=$(tabs_on); p=$(pid_of T1); tmux respawn-pane -k -t $p 'sleep 600'; pid=$(tmux display -p -t $p '#{pane_pid}')
  BOARD=board "$ROOT/tabs.sh" minimize $p
  assert_eq "$(tmux display -p -t $p '#{session_name} #{@min_board} #{@min_label} #{pane_pid}')" "mt-min board T1 $pid" 'parked, same process' &&
  assert_eq "$(tabs_on) $(pid_of DASHBOARD)" "$(( n - 1 )) $d" 'one tab less, dashboard stays' || return 1
  assert_has "$("$ROOT/sidebar.sh" frame 22 40 | sed $'s/\e\\[[0-9;?]*[A-Za-z]//g')" "minimized" 'its own section' && assert_has "$("$ROOT/sidebar.sh" frame 22 40)" 'minimized · 1' 'one' && assert_has "$("$ROOT/sidebar.sh" frame 30 40 | sed $'s/\e\\[[0-9;?]*[A-Za-z]//g' | grep -A1 minimized | tail -1)" "↗" 'its row'  || return 1
  local y=$(rowof "min|board|$p") w=$(tmux display -p -t $(pid_of SIDEBAR) '#{pane_width}')
  "$ROOT/sidebar.sh" frame $w $(tmux display -p -t $(pid_of SIDEBAR) '#{pane_height}') >/dev/null
  "$ROOT/ws.sh" click $y 3 ""; "$ROOT/ws.sh" click $y $(( w - 4 )) ""      # its face, the end of its name: nothing
  assert_eq "$(tmux display -p -t $p '#{session_name}')" mt-min 'only ↗ restores' || return 1
  "$ROOT/ws.sh" click $y $(( w - 2 )) ""      # ↗
  assert_eq "$(tmux display -p -t $p '#{session_name} #{@min_board} #{pane_pid}')" "board  $pid" 'back on its board' && assert_eq "$(tabs_on)" $n same-count-again || return 1
  assert_not_has "$("$ROOT/sidebar.sh" frame 22 40)" "minimized" bar-section-gone
}

test_middle_tab_minimize_keeps_dashboard_in_place() {
  t_tabs; trap t_teardown EXIT
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T3) >/dev/null
  local d=$(pid_of DASHBOARD) geo p=$(pid_of T2)
  geo=$(tmux display -p -t $d '#{pane_left} #{pane_width}')
  BOARD=board "$ROOT/tabs.sh" minimize $p
  alive $p && assert_eq "$(tmux display -p -t $p '#{session_name}')" mt-min parked || return 1
  assert_eq "$(tmux display -p -t $d '#{pane_left} #{pane_width}')" "$geo" dashboard-column-unchanged
}



test_closing_a_board_closes_its_minimized_tabs() {
  t_setup; trap t_teardown EXIT
  t_board board-2 4
  BOARD=board-2 "$ROOT/tabs.sh" add $(pid_of T1 board-2) >/dev/null
  local p=$(pid_of T1 board-2)
  BOARD=board-2 "$ROOT/tabs.sh" minimize $p
  alive $p || return 1
  "$ROOT/ws.sh" kill board-2 >/dev/null 2>&1
  ! alive $p || { print "    minimized tab of a closed board still runs"; return 1; }
}

test_title_bar_buttons() {
  t_tabs; trap t_teardown EXIT
  BOARD=board "$ROOT/tabs.sh" add $(pid_of T1) >/dev/null      # T1 can now close: every button shows
  local f=$(tmux display -p -t $(pid_of T1) '#{E:pane-border-format}') sym i prev=0
  for sym in '✎' ' + ' ' − ' ' ⇱ ' ' ✕ '; do
    i=${f[(i)$sym]}; (( i <= $#f && i > prev )) || { print "    [$sym] missing or out of order"; return 1; }; prev=$i
  done
  assert_not_has "$f" "○ working" 'the status is in the boards bar' || return 1
  assert_has "$(tmux list-keys -T root MouseDown1Control4)" "tabs.sh' minimize" minimize-binding
}

# a restored tab is always the last one, the others keep their order; while minimized its row has its face and name, no number and no status; the line above counts them
test_restored_tab_is_the_last_one() {      # slow
  t_setup; trap t_teardown EXIT
  "$ROOT/layout.sh" to banner board
  order() { tmux list-panes -t "=board:" -f '#{==:#{pane_floating_flag},0}' -F '#{@label} #{pane_id}' | grep '^T' | sort | awk '{printf "%s ", $2}'; }
  local -a o=($(order)); local f k p before
  [[ $#o == 3 ]] || { print "    expected 3 tabs, got $#o"; return 1; }
  for k in 1 1 3 2; do      # with 3 tabs, then with 5 (two rows)
    [[ $k == 3 ]] && { BOARD=board "$ROOT/tabs.sh" add $o[1]; BOARD=board "$ROOT/tabs.sh" add $o[1]; } >/dev/null 2>&1
    o=($(order)); p=$o[k]; BOARD=board "$ROOT/tabs.sh" minimize $p; before=$(order)
    assert_eq "$(tmux display -p -t $p '#{session_name}') $(tabs_on)" "mt-min $(( $#o - 1 ))" "T$k of $#o: parked, one less" || return 1
    BOARD=board "$ROOT/tabs.sh" restore $p
    assert_eq "$(order)" "$before$p " "T$k of $#o" || return 1
  done
  tmux set -t "=board:" @min_open 1; tmux set -p -t $o[2] @name Audit; tmux set -p -t $o[2] @llm claude; tmux set -p -t $o[2] @llm_run 1; tmux set -p -t $o[2] @state input
  BOARD=board "$ROOT/tabs.sh" minimize $o[2]; BOARD=board "$ROOT/tabs.sh" minimize $o[1]
  assert_has "$("$ROOT/sidebar.sh" frame 30 40)" 'minimized · 2' 'how many' || return 1
  f=$("$ROOT/sidebar.sh" frame 30 40 | sed $'s/\e\\[[0-9;?]*[A-Za-z]//g'); print -r -- "$f" > $TMUX_TMPDIR/f
  f=$(grep -A2 minimized <<< $f)
  assert_has "$f" "$CM Audit" 'name, no number' && assert_not_has "$f" '○' 'no status' && assert_eq "$(grep -c ↗ <<< $f)" 2 'both rows' && assert_not_has "$f" ' T' 'no T number' || return 1
}

# the minimized tabs are one line with their count; a click on it lists them, another hides them; nothing else moves
test_minimized_list_folds() {
  t_setup; trap t_teardown EXIT; "$ROOT/layout.sh" to banner board
  local p=$(pid_of T2) sb=$(pid_of SIDEBAR) y
  BOARD=board "$ROOT/tabs.sh" minimize $p
  bar() { tmux capture-pane -p -t $sb; }
  till 5 '[[ "$(bar)" == *"minimized · 1"* ]]' || { print "    no line with the count"; return 1; }
  assert_not_has "$(bar)" '↗' 'hidden to begin with' || return 1
  y=$(rowof 'minhead|board'); "$ROOT/ws.sh" click $y 6 ""
  till 5 '[[ "$(bar)" == *↗* ]]' || { print "    a click does not list them"; return 1; }
  assert_eq "$(rowof 'minhead|board') $(rowof "min|board|$p")" "$y $(( y + 1 ))" 'listed under the line, which stays' || return 1
  "$ROOT/ws.sh" click $y 6 ""
  till 5 '[[ "$(bar)" != *↗* ]]' || { print "    another click does not hide them"; return 1; }
  assert_has "$(bar)" 'minimized · 1' 'the count stays' && assert_eq "$(tmux display -p -t $p '#{session_name}')" mt-min 'still minimized'
}

# ↗ is grey, blue under the mouse (that the hover helper finds it where it is drawn: test_native.zsh)
test_restore_arrow_hover() {
  t_setup; trap t_teardown EXIT
  "$ROOT/layout.sh" to banner board
  local p=$(pid_of T2) sb=$(pid_of SIDEBAR) y
  tmux set -t "=board:" @min_open 1; BOARD=board "$ROOT/tabs.sh" minimize $p; y=$(rowof "min|board|$p")
  till 5 '[[ "$(tmux show -p -v -t $sb @arrows)" == $y ]]' || { print "    the bar did not list its ↗"; return 1; }
  row() { tmux capture-pane -e -p -t $sb | sed -n "$(( y + 1 ))p"; }
  assert_has "$(row)" '↗' drawn && assert_not_has "$(row)" '38;5;39m' 'no colour' || return 1
  tmux set -g @hover "$sb-r$y"; tmux send-keys -t $sb h
  till 3 '[[ "$(row)" == *"38;5;39m"* ]]' || { print "    not blue under the mouse"; return 1; }
  assert_not_has "$(row)" '48;5;' 'no background' || return 1
  tmux set -g @hover ""; tmux send-keys -t $sb h
  till 3 '[[ "$(row)" != *"38;5;39m"* ]]' || { print "    it stays blue"; return 1; }
}

# minimize, restore, + and ✕ go to the final picture in one redraw (layout.sh one_step): it must be the very layout the long way ends in
test_tabs_come_and_go_in_one_step() {      # slow
  t_setup; trap t_teardown EXIT; local hb p n m
  geo() { tmux list-panes -t "=board:" -F '#{@label} #{pane_id} #{pane_left},#{pane_top},#{pane_width},#{pane_height}'; }
  sound() {   # sizes as size_banner makes them, tmux's own list in the order of the screen, the saved layout is this one
    local a=$(geo) l=$(tmux display -p -t "=board:" '#{window_layout}')
    assert_eq "$(tmux show -v -t board @lock_layout)|$(tmux show -v -t board @lock_busy)" "$l|0" "$1: saved" || return 1
    "$ROOT/layout.sh" resize board; BOARD=board "$ROOT/relabel.sh"; assert_eq "$(geo)" "$a" "$1: same sizes and labels" || return 1
    a=$(tmux list-panes -t "=board:" -f '#{!=:#{@label},DASHBOARD}' -F '#{pane_left} #{pane_top}'); assert_eq "$a" "$(sort -n -k1,1 -k2,2 <<< "$a")" "$1: order"
  }
  tmux new-session -d -s mt-min 'sleep 600'
  for hb in 0 12; do
    "$ROOT/settings.sh" set layout.banner_height $hb; "$ROOT/layout.sh" to banner board
    for n in 3 5; do
      while (( $(tabs_on) < n )); do MT_NO_START=1 "$ROOT/layout.sh" banner-add $(pid_of T1) board; sound "+ ($hb, $n)" || return 1; done
      p=$(pid_of T2); m=$(pid_of T1)
      "$ROOT/layout.sh" banner-out $p board park && "$ROOT/layout.sh" banner-out $m board park || { print "    minimize took the long way ($hb, $n)"; return 1; }
      (( hb == 12 )) || sound "minimize ($hb, $n)" || return 1
      "$ROOT/layout.sh" banner-in $p board && "$ROOT/layout.sh" banner-in $m board || { print "    restore took the long way ($hb, $n)"; return 1; }
      (( hb == 12 )) || sound "restore ($hb, $n)" || return 1
      assert_eq "$(pid_of T$(( n == 5 ? 5 : 3 ))) $(tabs_on)" "$m $n" 'back as the last one' || return 1
    done
    "$ROOT/layout.sh" banner-out $(pid_of T1) board kill && assert_eq "$(tabs_on)" 4 closed || return 1
    "$ROOT/layout.sh" banner-out $(pid_of T1) board kill || return 1
  done
}
