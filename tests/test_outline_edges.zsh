zmodload zsh/datetime
# The outline of a box: its frame, and the line under the tabs; nothing on the board moves when it blinks.
outline_on() { S set alerts.input.outline true; p=$(pid_of $1); busy $p; tmux set -p -t $p @state input; A apply; }
edge() { tmux display -p -t "=${1:-board}:" "$(tmux show -v -t board 'status-format[0]')"; }     # the row under the tabs, as tmux works it out
test_outline_moves_nothing_and_goes_when_acknowledged() {
  t_tabs; trap t_teardown EXIT; local r p before
  widths() { tmux list-panes -t "=board:" -F '#{@label} #{pane_width} #{pane-scrollbars}'; }
  before=$(widths); outline_on T3; r=$p; outline_on T4
  assert_eq "$(widths)" "$before" 'every box keeps its width, no scrollbar' && assert_eq "$(pv $r pane-border-style)" "fg=colour160" 'the frame of T3' &&
  assert_has "$(edge)" "fg=colour160]" 'its bottom line has the colour of its frame' || return 1
  A dismiss $p; A dismiss $r
  assert_eq "$(pv $r pane-border-style)" "" 'plain frame' && assert_not_has "$(edge)" "colour160" 'plain line'
}

# the bottom line is always there, as wide as the window, with a ┴ under every border; the focused tab's part has the highlight colour
test_bottom_line_is_always_there() {
  t_tabs; trap t_teardown EXIT; local W l p want i k
  plain() { edge | sed 's/#\[[^]]*\]//g'; }
  check() {
    W=$(tmux display -p -t "=board:" '#{window_width}'); l=$(plain); want="${(l:$W::─:)}"
    for p in $(tmux list-panes -t "=board:" -f '#{&&:#{pane_at_bottom},#{!=:#{pane_left},0}}' -F '#{pane_left}'); do want[p]=┴; done
    assert_eq "$l" "$want" "$1"
  }
  check 'dashboard at the bottom' || return 1
  S set layout.banner_height 0; "$ROOT/layout.sh" to banner board
  tmux select-pane -t $(pid_of T2); check 'three tabs' && [[ $(plain) == *┴*┴*┴* ]] || return 1
  i=$(S get colours.highlight); assert_eq "$(edge | grep -o "$i" | wc -l | tr -d ' ')" 2 'only the focused tab: its line and the ┴ on its left' || return 1
  outline_on T3; check 'with an alert at the right edge' && assert_has "$(edge)" colour160 'alert colour' || return 1
  tmux respawn-pane -k -t $(pid_of T1) "printf '\e[?1049h'; sleep 600"; till 3 '[[ $(tmux display -p -t $(pid_of T1) "#{alternate_on}") == 1 ]]'; check 'and a full-screen program'
}

# tabs side by side share one line: a strip in the lit tab's colour lies over it, and no other tab changes colour
strips_now() { tmux list-panes -a -f '#{m:mt-strip*,#{pane_title}}' -F '#{pane_left},#{pane_top},#{pane_width},#{pane_height} #{window-style}'; }
strip_setup() { export MT_ASSUME_ATTACHED=1; ${1:-t_setup}; export BOARD=board;      # (before: the board's own dashboard scans too, and takes the strips off a board nobody looks at)
  S set layout.banner_height 0; "$ROOT/layout.sh" to banner board; S set alerts.input.blink false; R='fg=colour160'
  a=$(pid_of T1) b=$(pid_of T2) c=$(pid_of T3); }
left_of() { tmux display -p -t $1 "#{e|-:#{pane_left},1},0,1,#{e|+:#{pane_height},1} ${2:-$R}"; }
test_lit_tab_has_its_whole_frame() {
  local a b c R x before; strip_setup; trap t_teardown EXIT
  others() { for x in $(pid_of SIDEBAR) $a $b; do print -n "$(pv $x pane-border-style)/$(pv $x pane-active-border-style) "; done; }
  tmux select-pane -t $b; A apply; before=$(others); outline_on T3
  assert_eq "$(strips_now)" "$(left_of $c)" 'beside the selected tab' || return 1
  assert_eq "$(others)|$(tmux display -p -t $b '#{pane_active}')" "$before|1" 'the others keep their colours, the selected tab stays selected' || return 1
  tmux select-pane -t $a; A apply; assert_eq "$(strips_now)" "$(left_of $c)" 'beside a plain tab' || return 1
  tmux select-pane -t $c; A apply; assert_eq "$(strips_now)" '' 'the selected tab has its sides itself' || return 1
  tmux select-pane -t $b; A dismiss $c; assert_eq "$(strips_now)" '' 'seen: gone' || return 1
  outline_on T1; assert_eq "$(strips_now | sort -n)" "$(left_of $a; left_of $b)" 'T1 lit: over the line of the bar and that of the selected T2' || return 1
  tmux resize-pane -Z -t $b; A apply; assert_eq "$(strips_now)" '' 'none over a zoomed tab' || return 1
  A apply; assert_eq "$(strips_now)|$(tmux display -p -t $b '#{window_zoomed_flag}#{pane_active}')" '|11' 'and it stays zoomed'
}
# a scan that listed the tabs before a change does not write after the scan of that change (it would lay a strip that is over)
test_slow_scan_does_not_bring_back_an_old_strip() {      # (light board: only the scans of the test)
  local a b c R gate; strip_setup t_tabs; trap t_teardown EXIT; tmux set-hook -u -t board 'window-pane-changed[71]'
  tmux select-pane -t $c; outline_on T3; assert_eq "$(strips_now)" '' 'the selected tab has none' || return 1
  hold_scan || return 1; A dismiss $c & sleep 0.5; rm $gate; wait      # (dismiss waits for the lock)
  assert_eq "$(strips_now)|$(pv $c pane-border-style)|$(pv $c @al)" '||||' 'seen meanwhile: nothing comes back'
}
hold_scan() {  # a scan that saw T3 lit beside T2 and has not written yet; it goes on when $gate is removed
  gate=$TMUX_TMPDIR/listed; tmux select-pane -t $b; MT_SCAN_GATE=$gate A apply & till 5 '[[ -e $gate ]]'
}
# the same when it stalls for longer than the others wait for it (3 s): they go ahead without the lock, and what it writes in the end does not count
test_scan_stalled_past_the_lock_does_not_bring_back_an_outline() {      # slow
  local a b c R gate t0; strip_setup t_tabs; trap t_teardown EXIT; tmux set-hook -u -t board 'window-pane-changed[71]'
  tmux select-pane -t $c; outline_on T3; hold_scan || return 1
  t0=$EPOCHREALTIME; A dismiss $c; (( EPOCHREALTIME - t0 >= 3 )) && [[ -e $gate ]] || { print '    dismiss did not have to go ahead without the lock'; return 1; }
  now() { print -r -- "$(strips_now)|$(pv $c pane-border-style)|$(pv $c @lit)|$(pv $c @state)"; }
  assert_eq "$(now)" '|||review' 'dismissed: plain' || return 1
  rm $gate; wait; assert_eq "$(now)" '|||review' 'the old scan ends: still plain' || return 1
  tmux set -p -t $c @ack 0 \; set -p -t $c @state input; A apply; assert_eq "$(now)" "$(left_of $c)|$R|colour160|input" 'and a new question is drawn as ever'
}
# 32 tabs ask at once: too much for one tmux command line. All are lit, and a large scan that stalls does not bring back what was dismissed meanwhile
test_32_alerts_at_once() {      # slow
  local b i x gate n; local -a ps; t_env; trap t_teardown EXIT; export MT_ASSUME_ATTACHED=1 TMPDIR=$TMUX_TMPDIR; gate=$TMUX_TMPDIR/listed
  S set alerts.input.fill true; S set alerts.input.outline true; S set alerts.input.blink false
  for b in board board-2 board-3 board-4; do
    tmux new-session -d -s $b -x 202 -y 61 'sleep 600'; for i in {1..7}; do tmux split-window -t "=$b:" 'sleep 600' \; select-layout -t "=$b:" tiled; done
  done
  ps=($(tmux list-panes -a -F '#{pane_id}')); assert_eq $#ps 32 tabs || return 1
  all() { for i in $ps; do tmux set -p -t $i @label T1 \; set -p -t $i @state $1 \; set -p -t $i @ack 0; done; }
  lit() { tmux list-panes -a -f '#{==:#{@label},T1}' -F '#{window-style} #{@lit}' | grep -c '^bg=[^ ]* colour160$'; }
  left() { print -l $TMPDIR/mt-alerts.*(N) | grep -c .; }
  all input; A apply; assert_eq "$(lit) $(left)" '32 0' 'all lit, no file left' || return 1
  all working; A apply; assert_eq "$(lit)" 0 'answered: all plain' || return 1
  x=$(tmux list-panes -t '=board:' -f '#{==:#{pane_active},0}' -F '#{pane_id}' | head -1); all input
  MT_SCAN_GATE=$gate A apply & till 5 '[[ -e $gate ]]' || return 1
  now() { print -r -- "$(lit)|$(pv $x window-style)|$(pv $x pane-border-style)|$(pv $x @lit)|$(tmux list-panes -a -F '#{pane_title}' | grep -c "^mt-strip:$x:")"; }
  A dismiss $x; [[ -e $gate ]] || { print '    the old scan did not stall long enough'; return 1; }
  assert_eq "$(now)" '31||||0' 'one dismissed, the others lit' || return 1
  rm $gate; wait; assert_eq "$(now) $(left)" '31||||0 0' 'the old large scan ends: still plain'
}
# another tab is selected: the colours follow at once, by the hook alone (no dashboard scan here)
test_alert_colours_follow_the_selected_tab_at_once() {
  local a b c R; strip_setup t_tabs; trap t_teardown EXIT; tmux select-pane -t $b; outline_on T3
  assert_eq "$(strips_now)" "$(left_of $c)" 'beside the selected tab' || return 1
  tmux select-pane -t $c; till 1.5 '[[ -z $(strips_now) && -z $(pv $c pane-border-style) ]]'; assert_eq "$(strips_now)|$(pv $c pane-border-style)" '|' 'in it: its title only' || return 1
  tmux select-pane -t $b; till 1.5 '[[ -n $(strips_now) ]]'; assert_eq "$(strips_now)|$(pv $c pane-border-style)" "$(left_of $c)|$R" 'left: its whole frame again'
}
test_strip_blinks_with_its_tab() {      # slow
  local a b c R i; strip_setup; trap t_teardown EXIT; tmux select-pane -t $b; outline_on T3; S set alerts.input.blink true
  A apply; for i in {1..60}; do [[ -f $MT_STATE/blink.phase ]] && break; sleep 0.1; done; sleep 1.2
  local seen="" ids=""; for i in {1..12}; do seen+="$(strips_now | cut -d' ' -f2) "; ids+="$(tmux list-panes -a -f '#{m:mt-strip*,#{pane_title}}' -F '#{pane_id}') "; sleep 0.17; done
  assert_eq "${(j: :)${(ou)=seen}}|${#${(u)=ids}}" 'fg=colour160 fg=colour220|1' 'red, then the colour of the selected tab, one strip all along' || return 1
  tmux set -p -t $c @state working; sleep 1.3; assert_eq "$(strips_now)" '' 'gone when it stops'
}
# whatever moves the tabs takes the strips away first: still one step, and they come back in the right place
test_strips_do_not_disturb_the_layout() {
  local a b c R n; strip_setup; trap t_teardown EXIT; tmux select-pane -t $b; outline_on T3
  assert_eq "$(strips_now)" "$(left_of $c)" || return 1
  back() { tmux set -gu @strip_hold; A apply; assert_eq "$(strips_now)" "$(left_of $c)" "$1"; }
  "$ROOT/tabs.sh" minimize $a; assert_eq "$(tmux list-panes -t '=board:' -F '#{@label}' | sort | tr '\n' ' ')" 'SIDEBAR T1 T2 ' 'minimized, no strip left' || return 1
  tmux select-pane -t $b; back 'after a minimize' || return 1
  "$ROOT/tabs.sh" restore $a; tmux select-pane -t $a; assert_eq "$(tmux list-panes -t '=board:' -F '#{@label}' | sort | tr '\n' ' ')" 'SIDEBAR T1 T2 T3 ' 'restored' || return 1
  tmux set -gu @strip_hold; A apply; assert_eq "$(strips_now | sort -n)" "$(left_of $c; left_of $a)" 'restored beside it and selected: both sides' || return 1
  tmux select-pane -t $b; back 'one side again' || return 1
  BOARD=board "$ROOT/relabel.sh"; BOARD=board "$ROOT/lock.sh" check; tmux set -g @x 1
  assert_eq "$(tmux show -v -t board @lock_layout | grep -c '"z"')|$(tmux list-panes -a -f '#{==:#{@label},float}' -F x)" '0|' 'not in the saved layout, not a floating tab' || return 1
  "$ROOT/tabs.sh" view $b; tmux set -gu @strip_hold; A apply; assert_eq "$(strips_now)" '' 'none over the pop-up' || return 1
  "$ROOT/tabs.sh" view $b; back 'pop-up back' || return 1
  tmux resize-pane -t $b -x 30; back 'after a resize'
}

# a tab opened in the pop-up during a flash does not keep the alert's colour; back on the board, a tab still waiting is lit again
test_popup_does_not_stay_lit() {
  t_setup; trap t_teardown EXIT; local c
  S set alerts.input.blink false; S set alerts.input.fill true; sleep 0.3; c=$(pid_of T3); tmux select-pane -t $(pid_of T1)
  outline_on T3; assert_eq "$(pv $c pane-border-style)" 'fg=colour160' 'lit on the board' || return 1
  "$ROOT/tabs.sh" view $c; A apply
  assert_eq "$(tmux display -p -t $c '#{pane_floating_flag}')|$(pv $c pane-border-style)|$(pv $c pane-active-border-style)" '1||' 'no alert frame in the pop-up' || return 1
  assert_eq "$(pv $c window-style)" '' 'nor its fill' || return 1
  "$ROOT/tabs.sh" view $c; tmux select-pane -t $(pid_of T1); A apply; assert_eq "$(pv $c pane-border-style)" 'fg=colour160' 'lit again on the board'
}

# a tab that needs input or a review: its title row is filled with the alert's colour, white text; not once seen; the buttons stay
test_alert_fills_the_title() {
  local a b c R f; strip_setup t_tabs; trap t_teardown EXIT; "$ROOT/style.sh"; tmux select-pane -t $b
  title() { tmux display -p -t $1 '#{E:pane-border-format}'; }
  outline_on T3; f=$(title $c); assert_has "$f" '#[bg=colour160 fg=colour231 bold]' 'filled' && assert_has "$f" 'range=control|2' 'still has its buttons' || return 1
  assert_not_has "$(title $a)$(title $b)" 'bg=colour160' 'only that tab' || return 1
  A dismiss $c; assert_not_has "$(title $c)" 'bg=colour160' 'seen: plain again' || return 1
  S set alerts.review.outline true; tmux set -p -t $c @ack 0; tmux set -p -t $c @state review; A apply; assert_has "$(title $c)" '#[bg=colour27 fg=colour231 bold]' 'blue for a review'
}

# a blink lasts MT_BLINK_SECS, then the colour stays. Blue (review) until the tab is seen; red (input) until it is answered: in the tab you are in
# only its title row, elsewhere the whole frame. A click on the hand: no answer needed
test_colour_stays_after_the_blink() {
  local a b c R; export MT_BLINK_SECS=0; strip_setup; trap t_teardown EXIT; "$ROOT/style.sh"; tmux select-pane -t $a; S set alerts.input.blink true; S set alerts.input.outline false; S set alerts.review.blink true
  look() { print -r -- "$(pv $1 pane-border-style)|$(pv $1 @lit)"; }
  busy $c; busy $b; tmux set -p -t $c @state input \; set -p -t $c @ack 0 \; set -p -t $b @state review \; set -p -t $b @ack 0; A apply
  assert_eq "$(look $c) $(look $b)" "$R|colour160 fg=colour27|colour27" 'after the blink: steady' || return 1
  sleep 0.8; assert_eq "$([[ -f $MT_STATE/blink.pid ]] && kill -0 $(<$MT_STATE/blink.pid) 2>/dev/null && print on)" '' 'no blink loop any more' || return 1
  A ack $b; assert_eq "$(look $b)" '|' 'blue: gone once seen' || return 1
  A ack $c; assert_eq "$(look $c)" "$R|colour160" 'red: stays, also once seen' || return 1
  tmux select-pane -t $c; A apply; assert_eq "$(look $c)" '|colour160' 'in it: the title only, the frame is that of the selected tab' || return 1
  assert_has "$(tmux display -p -t $c '#{E:pane-border-format}')" '#[bg=colour160 fg=colour231 bold]' 'red title' && assert_has "$(tmux display -p -t $c '#{E:pane-border-format}')" 'range=control|6' 'the hand is a button' || return 1
  tmux select-pane -t $a; A apply; assert_eq "$(look $c)" "$R|colour160" 'left unanswered: all red again' || return 1
  tmux set -p -t $c @state working; A apply; assert_eq "$(look $c)" '|' 'answered: gone' || return 1
  tmux set -p -t $c @state input \; set -p -t $c @ack 0; A apply; A dismiss $c; assert_eq "$(look $c)|$(pv $c @state)" '||review' 'dismissed' || return 1
  assert_has "$(tmux list-keys -T root MouseDown1Control6)" 'dismiss' 'by a click on the hand'
}
