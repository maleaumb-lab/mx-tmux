S() { "$ROOT/settings.sh" "$@"; }
A() { "$ROOT/alerts.sh" "$@"; }
busy() { tmux respawn-pane -k -t $1 'sleep 600'; sleep 0.2; }   # a tab that runs something (not a shell prompt)
pv() { tmux show -p -v -t $1 $2 2>/dev/null; }
title() { tmux display -p -t $1 '#{E:pane-border-format}'; }
CL='bg=default,fg=default'; CX='bg=#131619,fg=#ececec'
llm_tab() { busy $1; tmux set -p -t $1 @llm $2; }

# ---- the tab itself (strength full)
test_look_follows_what_the_tab_runs() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T1) b=$(pid_of T3) c=$(pid_of T4) before f
  tmux set -p -t $c @llm claude; A apply; assert_eq "$(pv $c window-style)" "" 'a shell prompt whose tag was left behind has none' || return 1
  tmux set -p -t $c @llm codex \; set -p -t $c @llm_run some-launch; A apply      # still a shell process: ▷ just started it
  assert_eq "$(pv $c window-style)" "$CX" launched && assert_has "$(title $c)" ">_" 'mark at once' || return 1
  f=$(tmux new-pane -d -t board -P -F '#{pane_id}' 'sleep 600' 2>/dev/null) || { print "no floating support"; return 1; }
  llm_tab $a claude; llm_tab $b codex; tmux set -p -t $f @llm claude; A apply
  assert_eq "$(pv $a window-style)" "$CL" claude && assert_eq "$(pv $b window-style)" "$CX" codex && assert_eq "$(pv $f window-style)" "$CL" 'a popped-out tab keeps it' &&
  assert_eq "$(pv $a pane-border-style)" "" 'borders stay the alerts own channel' || return 1
  before=$(tmux display -p -t $a '#{window-style}#{@al}'); assert_eq "$(A apply 2>&1)" "" 'the scan prints nothing (it runs inside the dashboard)' &&
  assert_eq "$(tmux display -p -t $a '#{window-style}#{@al}')" "$before" 'nothing new: nothing sent' || return 1
  tmux set -p -u -t $a window-style; A apply; assert_eq "$(pv $a window-style)" "$CL" 'put back when something removed it' || return 1
  tmux set -p -t $a @llm shell; tmux set -p -t $f @llm shell; A apply
  assert_eq "$(pv $a window-style)$(pv $f window-style)" "" 'shell again: gone' && assert_not_has "$(title $a)" "$CM" 'mark gone'
}
test_look_real_launch_and_exit() {
  t_env; trap t_teardown EXIT
  export MT_CLAUDE_BIN=$TMUX_TMPDIR/claude-stub
  print -r -- $'#!/bin/zsh\nwhile read -r line; do [[ $line == quit ]] && break; done' > $MT_CLAUDE_BIN; chmod +x $MT_CLAUDE_BIN
  t_board
  local p=$(pid_of T1) i
  "$ROOT/llm.sh" start $p claude
  for i in {1..40}; do [[ $(pv $p window-style) == $CL ]] && break; sleep 0.1; done
  assert_eq "$(pv $p window-style)" "$CL" 'look arrives with the launch (no dashboard tick needed)' || return 1
  tmux send-keys -t $p quit Enter
  for i in {1..40}; do [[ -z $(pv $p window-style) ]] && break; sleep 0.1; done
  assert_eq "$(pv $p window-style)" "" 'gone when the CLI exits' && assert_eq "$(pv $p @llm)" shell tag
}
# ---- alerts on top of the look
test_look_alert_wins_then_look_returns() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true; S set alerts.input.outline true; S set alerts.review.outline true
  local a=$(pid_of T3) b=$(pid_of T4); llm_tab $a claude; llm_tab $b codex
  tmux set -p -t $a @state input; tmux set -p -t $b @state review; A apply
  assert_eq "$(pv $a window-style)|$(pv $a pane-border-style)" "bg=colour52|fg=colour160" 'the fill replaces the look' &&
  assert_eq "$(pv $b window-style)|$(pv $b pane-border-style)" "$CX|fg=colour27" 'no fill: the outline sits on the look' || return 1
  A dismiss $a; assert_eq "$(pv $a window-style)|$(pv $a pane-border-style)" "$CL|" 'seen: look back, outline off'
}
# ---- settings
test_look_settings_defaults_and_switches() {
  t_setup; trap t_teardown EXIT
  assert_eq "$(S get llm_look.enabled)" true default-on && assert_eq "$(S get llm_look.strength)" full default-full || return 1
  local a=$(pid_of T3); llm_tab $a claude; A apply
  S look subtle
  assert_eq "$(pv $a window-style)" "" 'subtle: no tab colours' && assert_has "$(title $a)" "fg=#d97757] $CM" 'subtle: coloured mark' &&
  assert_not_has "$(title $a)" "bg=#d97757" 'subtle: no chip' || return 1
  S look off
  assert_eq "$(S get llm_look.enabled)" false off && assert_not_has "$(title $a)" "$CM" 'off: no mark' && assert_eq "$(pv $a window-style)" "" off-plain || return 1
  S look full
  assert_eq "$(pv $a window-style)" "$CL" 'full again' && assert_has "$(title $a)" "fg=#d97757] $CM" mark || return 1
  S toggle llm_look.enabled
  assert_eq "$(pv $a window-style)" "" 'toggle (text menu) applies at once'
}
test_look_cycle_and_bad_value() {
  t_env; trap t_teardown EXIT
  S look cycle >/dev/null; assert_eq "$(S get llm_look.strength)/$(S get llm_look.enabled)" subtle/true 1 || return 1
  S look cycle >/dev/null; assert_eq "$(S get llm_look.enabled)" false 2 || return 1
  S look cycle >/dev/null; assert_eq "$(S get llm_look.strength)/$(S get llm_look.enabled)" full/true 3 || return 1
  S look loud 2>/dev/null; assert_eq $? 2 'unknown strength refused'
}
test_look_old_or_wrong_settings_fall_back() {
  t_env; trap t_teardown EXIT
  print -r -- '{"colours":{"input":"colour196"}}' > $MT_SETTINGS      # a file written before the look existed
  assert_eq "$(S get llm_look.enabled)" true missing && assert_has "$(S resolve)" '"llm_look":{"enabled":true,"strength":"full"}' resolve || return 1
  print -r -- '{"llm_look":"yes"}' > $MT_SETTINGS                      # wrong shape
  assert_eq "$(S get-many llm_look.enabled llm_look.strength | tr '\n' ' ')" "true full " wrong-shape
}
test_look_menu() {
  t_env; trap t_teardown EXIT
  assert_has "$(MT_DRYRUN=1 S menu main)" "Model look" main || return 1
  local out=$(MT_DRYRUN=1 S menu look)
  assert_has "$out" "Model look: on" state && assert_has "$out" "Full" full && assert_has "$out" "look subtle" subtle-command
}

# ---- title bar
test_look_title_mark_first_and_name_only_when_wide() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T1) b=$(pid_of T3) c=$(pid_of T4) f
  llm_tab $a claude; llm_tab $b codex
  f=$(title $a)
  assert_has "$f" "#[fg=#d97757] $CM#[default]" 'the mascot, no name in a narrow tab' && assert_eq "${f[1,10]}" "#[fg=#d977" 'it comes first' &&
  assert_has "$(title $b)" "#[bg=colour255 fg=colour16 bold] >_ #[default]" 'chatgpt chip' &&
  assert_not_has "$(title $c)" "#d97757" 'shell: none' && assert_not_has "$(title $c)" ">_" 'shell: none' || return 1
  tmux resize-window -t board -x 320 -y 61; sleep 0.5
  (( $(tmux display -p -t $a '#{pane_width}') >= 80 )) || { print "tab not wide"; return 1; }
  assert_has "$(title $a)" " $CM Claude#[default]" 'name in a wide tab' && assert_has "$(title $b)" " >_ ChatGPT #[default]" 'name in a wide tab'
}

# ---- dashboard and boards bar
test_look_dashboard_row_names_the_model_in_its_colour() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T3) b=$(pid_of T4)
  llm_tab $a claude; llm_tab $b codex
  local d=$(dash -e $'38;5;255mCodex')
  assert_has "$d" $'38;2;217;119;87mClaude' claude && assert_has "$d" $'38;5;255mCodex' codex || return 1
  S look off; local dp=$(pid_of DASHBOARD); tmux send-keys -t $dp r
  till 6 '[[ "$(tmux capture-pane -p -e -t $dp)" != *"38;2;217;119;87mClaude"* ]]'; d=$(tmux capture-pane -p -e -t $dp)
  assert_not_has "$d" $'38;2;217;119;87mClaude' 'off: plain' && assert_has "$(tmux capture-pane -p -t $(pid_of DASHBOARD))" "T3 Claude" still-named
}
test_look_sidebar_marks_the_model_of_each_tab() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T1) c=$(pid_of T4)
  llm_tab $a claude; llm_tab $c codex
  local f=$("$ROOT/sidebar.sh" frame 30 40)
  assert_has "$f" $'\e[38;2;217;119;87m'"$CM" claude && assert_has "$f" $'\e[38;5;255m>_' codex || return 1
  S set llm_look.enabled false; f=$("$ROOT/sidebar.sh" frame 30 40)
  assert_has "$f" $'\e[38;5;245m'"$CM" 'look off: the mark stays, grey'
}
test_preview_settings_button_never_opens_the_real_window() {
  t_setup; trap t_teardown EXIT
  assert_has "$(tmux list-keys -T root MouseDown1Control5)" "open -a" 'normal board: the window' && assert_has "$(tmux list-keys -T prefix S)" "open -a" key || return 1
  MT_TEXT_SETTINGS=1 BOARD=board "$ROOT/style.sh"
  assert_not_has "$(tmux list-keys -T root MouseDown1Control5)" "open -a" 'preview: text menu' && assert_has "$(tmux list-keys -T root MouseDown1Control5)" "settings.sh" menu &&
  assert_not_has "$(tmux list-keys -T prefix S)" "open -a" key && assert_has "$(tmux list-keys -T prefix S)" "menu main" key-menu
}
test_look_claude_typed_by_hand_with_a_lost_tag() {   # seen on a real board: a running Claude whose @llm says shell
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T3) b=$(pid_of T4)
  # tmux knows a program by its file's name: Claude Code's is its version number (system binaries cannot be copied, so build one)
  print 'int pause(void); int main(void) { for (;;) pause(); }' > $TMUX_TMPDIR/p.c
  cc -o $TMUX_TMPDIR/2.1.333 $TMUX_TMPDIR/p.c 2>/dev/null && cp $TMUX_TMPDIR/2.1.333 $TMUX_TMPDIR/codex || { print "    (no C compiler: skipped)"; return 0; }
  tmux respawn-pane -k -t $a "exec $TMUX_TMPDIR/2.1.333"; tmux respawn-pane -k -t $b "exec $TMUX_TMPDIR/codex"; sleep 0.4
  tmux set -p -t $a @llm shell; A apply
  assert_eq "$(tmux display -p -t $a '#{pane_current_command}')" 2.1.333 'named like Claude Code' &&
  assert_eq "$(pv $a window-style)" "$CL" 'claude by its program name' && assert_has "$(title $a)" "$CM" mark &&
  assert_eq "$(pv $b window-style)" "$CX" 'codex by its program name' && assert_has "$(title $b)" ">_" mark &&
  assert_has "$("$ROOT/sidebar.sh" frame 32 40)" "$CM" 'marked in the boards bar'
}

# ---- the dashboard: totals over every board, and the machine line
test_dashboard_totals_over_all_boards_and_machine_line() {
  t_setup; trap t_teardown EXIT
  t_board board-2 4
  llm_tab $(pid_of T1) claude; llm_tab $(pid_of T3) codex; llm_tab $(pid_of T1 board-2) claude
  tmux set -p -t $(pid_of T1 board-2) @state working
  local c=$(dash "boards ${CM}2 >_1 ●1")
  assert_has "$c" "boards ${CM}2 >_1 ●1" 'counts tabs of the other board too' &&
  assert_has "$c" "CPU " cpu && assert_has "$c" "Load " load && assert_has "$c" "Batt " battery || return 1
  [[ $c =~ 'CPU [0-9]+%' ]] || { print "    CPU has no number: $(print -r -- "$c" | grep CPU)"; return 1; }
}

# a working Claude's mascot walks looking left and right, winks and whistles, in the bar and in its title; the other tabs keep still
test_working_mascot_moves() {
  local f=$(mktemp); MT_WHISTLE_ODDS=2 MT_FACES=$f t_setup
  source "$ROOT/mt.zsh"; (( $#MT_ANIM )) || { rm -f $f; return 0; }     # the mascot font is not on this Mac
  local a=$(pid_of T1) b=$(pid_of T2) sb=$(live SIDEBAR | cut -d' ' -f2) seen="" i s t w
  for i in $a $b; do tmux set -p -t $i @llm claude; tmux set -p -t $i @llm_run 1; done
  tmux set -p -t $a @state working; tmux set -p -t $b @state review; tmux send-keys -t $sb r
  local fmt=$(tmux show -v -t board pane-border-format)
  for i in {1..400}; do
    for s in {bar,title}-{left,right,wink,whistle}; do [[ $seen == *$s* ]] || break; done; [[ $seen == *$s* ]] && break
    s=$(tmux capture-pane -p -t $sb); t=$(tmux display -p -t $a "$fmt"); w=$(tmux display -p -t $b "$fmt")
    for s in "bar:$(grep ' T1' <<< $s)" "title:$t" "other:$(grep ' T2' <<< $s)$w"; do
      [[ $s == *$'\U10CA7D\U10CA7E\U10CA7F'* ]] && seen+=" ${s%%:*}-left"
      [[ $s == *$'\U10CA86\U10CA87\U10CA88'* ]] && seen+=" ${s%%:*}-right"
      [[ $s == *$'\U10CA56\U10CA57\U10CA58'* ]] && seen+=" ${s%%:*}-wink"
      [[ $s == *$'\U10CA8C\U10CA8D\U10CA8E'* ]] && seen+=" ${s%%:*}-whistle"
    done
    sleep 0.08
  done
  tmux set -p -t $a @state review; tmux send-keys -t $sb r; sleep 0.5
  t=$(tmux display -p -t $a "$fmt"); s=$(tmux capture-pane -p -t $sb | grep ' T1'); t_teardown; rm -f $f
  for i in bar-left bar-right bar-wink title-left title-right title-wink bar-whistle title-whistle; do assert_has "$seen" $i "working: $i" || return 1; done
  assert_not_has "$seen" other "a tab in review keeps still" || return 1
  assert_has "$t" "$MT_FACE[review]" "review face in the title" && assert_has "$s" "$MT_FACE[review]" "and in the bar"
}

# every other state has its own still face, the same in the bar and in the title
test_mascot_face_per_state() {
  local f=$(mktemp); MT_FACES=$f t_setup
  source "$ROOT/mt.zsh"; (( $#MT_FACE )) || { rm -f $f; return 0; }
  local a=$(pid_of T1) sb=$(live SIDEBAR | cut -d' ' -f2) k st ack age bar t rc=0
  local fmt=$(tmux show -v -t board pane-border-format)
  tmux set -p -t $a @llm claude; tmux set -p -t $a @llm_run 1
  for k in input:input:0:0 review:review:0:0 ready:review:1:0 ready:ready:0:0 idle:ready:0:90000 idle:review:0:90000 input:input:0:90000 ready:ready:0:0; do
    IFS=: read -r k st ack age <<< $k
    print -rn -- "$st|$(( EPOCHSECONDS - age ))|" > $MT_STATE/${a#%}
    tmux set -p -t $a @state $st \; set -p -t $a @ack $ack \; send-keys -t $sb r
    till 5 'bar=$(tmux capture-pane -p -t $sb | grep " T1" | head -1); t=$(tmux display -p -t $a "$fmt"); [[ $bar == *$MT_FACE[$k]* && $t == *$MT_FACE[$k]* ]]'
    assert_has "$bar" "$MT_FACE[$k]" "bar: $st seen=$ack age=$age" && assert_has "$t" "$MT_FACE[$k]" "title: $st seen=$ack age=$age" || { rc=1; break; }
    # red only while it needs you
    bar=$(tmux capture-pane -p -e -t $sb | grep "T1" | head -1)
    if [[ $k == input ]]; then assert_has "$bar" "38;2;255;59;48m$MT_FACE[input]" "bar: red" && assert_has "$t" "#[fg=#ff3b30]$MT_FACE[input]" "title: red"
    elif [[ $k == review ]]; then assert_has "$bar" "38;2;77;159;255m$MT_FACE[review]" "bar: blue" && assert_has "$t" "#[fg=#4d9fff]$MT_FACE[review]" "title: blue" &&
      assert_not_has "$bar" $'\e[48;' "no block behind the status"
    else assert_not_has "$bar" "38;2;255;59;48" "bar: $k not red" && assert_not_has "$t" "#ff3b30" "title: $k not red"; fi || { rc=1; break; }
  done
  t_teardown; rm -f $f; return $rc
}
