# The outline of a box: its frame, and the line under the tabs; nothing on the board moves when it blinks.
S() { "$ROOT/settings.sh" "$@"; }
A() { "$ROOT/alerts.sh" "$@"; }
busy() { tmux respawn-pane -k -t $1 'sleep 600'; sleep 0.2; }
pv() { tmux show -p -v -t $1 $2 2>/dev/null; }
outline_on() { S set alerts.input.outline true; p=$(pid_of $1); busy $p; tmux set -p -t $p @state input; A apply; }
edge() { tmux display -p -t "=${1:-board}:" "$(tmux show -v -t board 'status-format[0]')"; }     # the row under the tabs, as tmux works it out
test_outline_moves_nothing_and_goes_when_acknowledged() {
  t_setup; trap t_teardown EXIT; local r p before
  widths() { tmux list-panes -t "=board:" -F '#{@label} #{pane_width} #{pane-scrollbars}'; }
  before=$(widths); outline_on T3; r=$p; outline_on T4
  assert_eq "$(widths)" "$before" 'every box keeps its width, no scrollbar' && assert_eq "$(pv $r pane-border-style)" "fg=colour160" 'the frame of T3' &&
  assert_has "$(edge)" "fg=colour160]" 'its bottom line has the colour of its frame' || return 1
  A dismiss $p; A dismiss $r
  assert_eq "$(pv $r pane-border-style)" "" 'plain frame' && assert_not_has "$(edge)" "colour160" 'plain line'
}

# the bottom line is always there, as wide as the window, with a ┴ under every border; the focused tab's part has the highlight colour
test_bottom_line_is_always_there() {
  t_setup; trap t_teardown EXIT; local W l p want i k
  plain() { edge | sed 's/#\[[^]]*\]//g'; }
  check() {
    W=$(tmux display -p -t "=board:" '#{window_width}'); l=$(plain); want="${(l:$W::─:)}"
    for p in $(tmux list-panes -t "=board:" -f '#{&&:#{pane_at_bottom},#{!=:#{pane_left},0}}' -F '#{pane_left}'); do want[p]=┴; done
    assert_eq "$l" "$want" "$1"
  }
  check 'dashboard at the bottom' || return 1
  S set layout.banner_height 0; "$ROOT/layout.sh" to banner board; sleep 0.3
  tmux select-pane -t $(pid_of T2); check 'three tabs' && [[ $(plain) == *┴*┴*┴* ]] || return 1
  i=$(S get colours.highlight); assert_eq "$(edge | grep -o "$i" | wc -l | tr -d ' ')" 2 'only the focused tab: its line and the ┴ on its left' || return 1
  outline_on T3; check 'with an alert at the right edge' && assert_has "$(edge)" colour160 'alert colour' || return 1
  tmux respawn-pane -k -t $(pid_of T1) "printf '\e[?1049h'; sleep 600"; till 3 '[[ $(tmux display -p -t $(pid_of T1) "#{alternate_on}") == 1 ]]'; check 'and a full-screen program'
}

# tabs side by side share one line: a strip in the lit tab's colour lies over it, and no other tab changes colour
strips_now() { tmux list-panes -a -f '#{m:mt-strip*,#{pane_title}}' -F '#{pane_left},#{pane_top},#{pane_width},#{pane_height} #{window-style}'; }
strip_setup() { export MT_ASSUME_ATTACHED=1; t_setup; export BOARD=board;      # (before: the board's own dashboard scans too, and takes the strips off a board nobody looks at)
  S set layout.banner_height 0; "$ROOT/layout.sh" to banner board; S set alerts.input.blink false; sleep 0.3; R='fg=colour160'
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
  tmux resize-pane -Z -t $b; A apply; assert_eq "$(strips_now)" '' 'none over a zoomed tab'
}
test_strip_blinks_with_its_tab() {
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
  local a b c R f; strip_setup; trap t_teardown EXIT; "$ROOT/style.sh"; tmux select-pane -t $b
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
  assert_has "$(tmux list-keys -T root MouseDown1Control9)" 'dismiss' 'by a click on the hand'
}
