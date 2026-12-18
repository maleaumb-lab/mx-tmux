S() { "$ROOT/settings.sh" "$@"; }
A() { "$ROOT/alerts.sh" "$@"; }
busy() { tmux respawn-pane -k -t $1 'sleep 600'; sleep 0.2; }   # a tab that runs something (not a shell prompt)
pv() { tmux show -p -v -t $1 $2 2>/dev/null; }
title() { tmux display -p -t $1 '#{E:pane-border-format}'; }
CL='bg=default,fg=default'; CX='bg=#131619,fg=#ececec'
llm_tab() { busy $1; tmux set -p -t $1 @llm $2; }

# ---- the tab itself (strength full)
test_look_claude_and_codex_tabs_get_their_colours() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T1) b=$(pid_of T3) c=$(pid_of T4)
  llm_tab $a claude; llm_tab $b codex; busy $c
  A apply
  assert_eq "$(pv $a window-style)" "$CL" claude && assert_eq "$(pv $b window-style)" "$CX" codex &&
  assert_eq "$(pv $c window-style)" "" 'a tab that runs something else has none' &&
  assert_eq "$(pv $a pane-border-style)" "" 'borders stay the alerts own channel'
}
test_look_shell_prompt_has_none_and_back_to_shell_loses_it() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T1) b=$(pid_of T3)
  tmux set -p -t $a @llm claude; A apply     # a shell prompt whose @llm was left behind (Claude killed without SessionEnd)
  assert_eq "$(pv $a window-style)" "" stale-tag || return 1
  llm_tab $b claude; A apply; assert_eq "$(pv $b window-style)" "$CL" on || return 1
  tmux set -p -t $b @llm shell; A apply
  assert_eq "$(pv $b window-style)" "" 'shell again: look gone' &&
  assert_not_has "$(title $b)" "✻" 'mark gone'
}
test_look_launcher_tab_has_it_before_the_cli_draws() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T1)
  tmux set -p -t $a @llm codex \; set -p -t $a @llm_run some-launch; A apply   # still a shell process: ▷ just started it
  assert_eq "$(pv $a window-style)" "$CX" launched && assert_has "$(title $a)" ">_" mark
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
test_look_never_on_bar_dashboard_crm_or_placeholder() {
  t_setup; trap t_teardown EXIT
  t_board board-2 4
  local p
  for p in $(pid_of SIDEBAR) $(pid_of DASHBOARD) $(live CRM | awk '{print $2}') $(slot_of board-2 DASHBOARD) $(slot_of board-2 SIDEBAR) $(slot_of board-2 CRM); do
    tmux set -p -t $p @llm claude
  done
  A apply
  for p in $(pid_of SIDEBAR) $(pid_of DASHBOARD) $(live CRM | awk '{print $2}') $(slot_of board-2 DASHBOARD) $(slot_of board-2 SIDEBAR) $(slot_of board-2 CRM); do
    assert_eq "$(pv $p window-style)" "" "no colours on $p" && assert_not_has "$(title $p)" "✻" "no mark on $p" || return 1
  done
}
test_look_popped_out_tab_keeps_it_and_drops_it() {
  t_setup; trap t_teardown EXIT
  local f
  f=$(tmux new-pane -d -t board -P -F '#{pane_id}' 'sleep 600' 2>/dev/null) || { print "no floating support"; return 1; }
  tmux set -p -t $f @llm claude; A apply
  assert_eq "$(pv $f window-style)" "$CL" floating-on || return 1
  tmux set -p -t $f @llm shell; A apply
  assert_eq "$(pv $f window-style)" "" floating-off
}

# ---- alerts on top of the look
test_look_alert_fill_wins_then_look_returns() {
  t_setup; trap t_teardown EXIT
  S set alerts.input.fill true; S set alerts.input.outline true
  local a=$(pid_of T3); llm_tab $a claude; A apply
  tmux set -p -t $a @state input; A apply
  assert_eq "$(pv $a window-style)" "bg=colour52" 'alert fill replaces the look' &&
  assert_eq "$(pv $a pane-border-style)" "fg=colour160" outline || return 1
  A ack $a
  assert_eq "$(pv $a window-style)" "$CL" 'seen: look back' && assert_eq "$(pv $a pane-border-style)" "" outline-off
}
test_look_outline_and_badge_sit_on_the_look() {
  t_setup; trap t_teardown EXIT
  S set alerts.review.outline true
  local a=$(pid_of T3); llm_tab $a codex; tmux set -p -t $a @state review; A apply
  assert_eq "$(pv $a window-style)" "$CX" 'no fill: the look stays' &&
  assert_eq "$(pv $a pane-border-style)" "fg=colour27" 'outline in the review colour' &&
  assert_has "$(title $a)" "READY FOR REVIEW" badge
}
test_look_is_put_back_when_something_removed_it() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T3); llm_tab $a claude; A apply
  tmux set -p -u -t $a window-style; A apply
  assert_eq "$(pv $a window-style)" "$CL" restored
}
test_look_steady_state_sends_nothing() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T3); llm_tab $a claude; A apply
  tmux set -p -t $a @al "$(pv $a @al) "; tmux set -p -t $a @al "$(pv $a @al | sed 's/ $//')"   # same key again
  local before=$(tmux display -p -t $a '#{window-style}#{@al}')
  tmux set -p -t $a @probe 1; A apply
  assert_eq "$(tmux display -p -t $a '#{window-style}#{@al}')" "$before" unchanged
}

# ---- settings
test_look_settings_defaults_and_switches() {
  t_setup; trap t_teardown EXIT
  assert_eq "$(S get llm_look.enabled)" true default-on && assert_eq "$(S get llm_look.strength)" full default-full || return 1
  local a=$(pid_of T3); llm_tab $a claude; A apply
  S look subtle
  assert_eq "$(pv $a window-style)" "" 'subtle: no tab colours' && assert_has "$(title $a)" "fg=#d97757 bold] ✻" 'subtle: coloured mark' &&
  assert_not_has "$(title $a)" "bg=#d97757" 'subtle: no chip' || return 1
  S look off
  assert_eq "$(S get llm_look.enabled)" false off && assert_not_has "$(title $a)" "✻" 'off: no mark' && assert_eq "$(pv $a window-style)" "" off-plain || return 1
  S look full
  assert_eq "$(pv $a window-style)" "$CL" 'full again' && assert_has "$(title $a)" "bg=#d97757 fg=#1f1a17 bold] ✻ " chip || return 1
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
  assert_has "$f" "#[bg=#d97757 fg=#1f1a17 bold] ✻ #[default]" 'claude chip, no name in a narrow tab' && assert_eq "${f[1,10]}" "#[bg=#d977" 'the chip comes first' &&
  assert_has "$(title $b)" "#[bg=colour255 fg=colour16 bold] >_ #[default]" 'chatgpt chip' &&
  assert_not_has "$(title $c)" "#d97757" 'shell: none' && assert_not_has "$(title $c)" ">_" 'shell: none' || return 1
  tmux resize-window -t board -x 320 -y 61; sleep 0.5
  (( $(tmux display -p -t $a '#{pane_width}') >= 80 )) || { print "tab not wide"; return 1; }
  assert_has "$(title $a)" " ✻ Claude #[default]" 'name in a wide tab' && assert_has "$(title $b)" " >_ ChatGPT #[default]" 'name in a wide tab'
}
test_look_title_mark_costs_three_or_four_columns_in_a_usual_tab() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T1) b=$(pid_of T3) p; local -A on off
  llm_tab $a claude; llm_tab $b codex
  plain() { tmux display -p -t $1 '#{E:pane-border-format}' | sed -E 's/#\[[^]]*\]//g'; }
  for p in $a $b; do on[$p]=$(plain $p); done
  S look off; for p in $a $b; do off[$p]=$(plain $p); done
  assert_eq $(( ${#on[$a]} - ${#off[$a]} )) 3 'claude: " ✻ "' && assert_eq $(( ${#on[$b]} - ${#off[$b]} )) 4 'chatgpt: " >_ "' &&
  assert_eq "${on[$a]# ✻ }" "${off[$a]}" 'everything after the mark is the bar as it was'
}

# ---- dashboard and boards bar
test_look_dashboard_row_names_the_model_in_its_colour() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T3) b=$(pid_of T4)
  llm_tab $a claude; llm_tab $b codex; sleep 2.6
  local d=$(tmux capture-pane -e -p -t $(pid_of DASHBOARD))
  assert_has "$d" $'38;2;217;119;87mClaude' claude && assert_has "$d" $'38;5;255mCodex' codex || return 1
  S look off; sleep 2.6; d=$(tmux capture-pane -e -p -t $(pid_of DASHBOARD))
  assert_not_has "$d" $'38;2;217;119;87mClaude' 'off: plain' && assert_has "$(tmux capture-pane -p -t $(pid_of DASHBOARD))" "T3 Claude" still-named
}
test_look_sidebar_counts_models_where_there_is_room() {
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T1) b=$(pid_of T3) c=$(pid_of T4)
  llm_tab $a claude; llm_tab $b claude; llm_tab $c codex; tmux set -p -t $a @state working
  local f=$("$ROOT/sidebar.sh" frame 22 40)
  assert_has "$f" $'\e[38;2;217;119;87m✻2' claude && assert_has "$f" $'\e[38;5;255m>_1' codex || return 1
  local -a L=("${(@f)$(print -r -- "$f" | sed $'s/\e\\[[0-9;?]*[A-Za-z]//g')}")
  assert_eq "${#L[3]}" 22 'row keeps the bar width' && assert_eq "${L[3]}" "   ●1   ✻2 >_1  ✎     " 'before the rename control' || return 1
  assert_not_has "$("$ROOT/sidebar.sh" frame 12 40)" "✻2" 'no room: left out' || return 1
  S set llm_look.enabled false
  assert_not_has "$("$ROOT/sidebar.sh" frame 22 40)" "✻2" off
}
test_look_alert_scan_prints_nothing() {   # the dashboard runs it inside its own pane: one stray line scrolls the frame away
  t_setup; trap t_teardown EXIT
  local a=$(pid_of T3); llm_tab $a claude; tmux set -p -t $a @state input
  assert_eq "$(A apply 2>&1)" "" silent && assert_eq "$(A apply 2>&1)" "" silent-again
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
  assert_eq "$(pv $a window-style)" "$CL" 'claude by its program name' && assert_has "$(title $a)" "✻" mark &&
  assert_eq "$(pv $b window-style)" "$CX" 'codex by its program name' && assert_has "$(title $b)" ">_" mark &&
  assert_has "$("$ROOT/sidebar.sh" frame 32 40)" "✻1" 'counted in the boards bar (a row wide enough to hold the counts next to ✎ ▲ ▼)'
}

# ---- the dashboard: totals over every board, and the machine line
test_dashboard_totals_over_all_boards_and_machine_line() {
  t_setup; trap t_teardown EXIT
  t_board board-2 4
  llm_tab $(pid_of T1) claude; llm_tab $(pid_of T3) codex; llm_tab $(pid_of T1 board-2) claude
  tmux set -p -t $(pid_of T1 board-2) @state working
  sleep 6
  local c=$(tmux capture-pane -p -t $(pid_of DASHBOARD))
  assert_has "$c" "all boards ✻2 >_1 ●1" 'counts tabs of the other board too' &&
  assert_has "$c" "CPU " cpu && assert_has "$c" "Load " load && assert_has "$c" "Batt " battery || return 1
  [[ $c =~ 'CPU [0-9]+%' ]] || { print "    CPU has no number: $(print -r -- "$c" | grep CPU)"; return 1; }
}
