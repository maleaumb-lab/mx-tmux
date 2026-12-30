test_colours_reach_every_board_and_the_dashboard() {
  t_setup; t_board board-2 4; trap t_teardown EXIT
  local b f p=$(pid_of T1)
  f=$(tmux display -p -t $(pid_of DASHBOARD) '#{E:pane-border-format}')
  assert_has "$f" "⚙ Settings" 'the dashboard has the button' && assert_has "$f" "bg=#3d3214" 'in its gold box' &&
  assert_not_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "⚙ Settings" 'a tab has not' &&
  assert_has "$(tmux show -v -t board pane-border-format)" "#[fg=colour211]#{?" 'pink folder by default' || return 1
  S set colours.input '"colour196"'; S set colours.review '"colour135"'; S set colours.path '"colour45"'
  S set colours.title_active '"colour197"'; S set colours.title '"colour39"'; S apply
  for b in board board-2; do
    f=$(tmux show -v -t $b pane-border-format)
    assert_has "$f" "#[default]#[range=control|9] ✋#[norange]," "$b: the hand, no block behind it" && assert_not_has "$f" "bg=colour135" "$b: no review badge" && assert_has "$f" "#[fg=colour45]#{?" "$b folder" &&
    assert_has "$f" "fg=colour197 bold" "$b active title" && assert_has "$f" "#[fg=colour39]} #{@label}#{?#{@name}," "$b title" || return 1
  done
  tmux respawn-pane -k -t $p 'sleep 60'; print "review|$(date +%s)|answer" > $MT_STATE/${p#%}; tmux set -p -t $p @state review
  assert_has "$(dash -e '48;5;135')" "48;5;135" 'dashboard badge' || return 1
  S set colours.review '"red"'      # a name is no dashboard colour: the default, and nothing is run by accident
  f=$(dash -e $'\e[48;5;27m'); assert_has "$f" $'\e[48;5;27m' fallback && assert_not_has "$f" "command not found" stray
}
test_colour_defaults_hex_and_menus() {
  t_env; trap t_teardown EXIT
  assert_eq "$(S get colours.review) $(S get colours.path)" "colour27 colour211" defaults || return 1
  source "$ROOT/mt.zsh"; assert_eq "$(mt_sgr '#ff8800' '5;160')" "2;255;136;0" hex || return 1
  local out=$(MT_DRYRUN=1 S menu colours)
  assert_has "$out" "display-menu" menu && assert_has "$out" "Input" input && assert_has "$out" "Folder name" folder || return 1
  out=$(MT_DRYRUN=1 S menu colour colours.input); assert_has "$out" "Custom" custom && assert_has "$out" "colour196" swatch
}
test_custom_invalid_colour_rejected() {
  t_env; trap t_teardown EXIT
  S validate '#ff88' && { print "#ff88 accepted"; return 1; }
  S validate rde && { print "rde accepted"; return 1; }
  S validate '#ff8800' && S validate colour45 && S validate red
}
test_reset() {
  t_env; trap t_teardown EXIT
  S set colours.input '"colour1"' && S reset
  [[ ! -f $MT_SETTINGS ]] || { print "file still there"; return 1; }
  assert_eq "$(S get colours.input)" colour160 default
}
test_menu_passes_client_as_separate_argument() {
  t_env; trap t_teardown EXIT
  assert_has "$(MT_DRYRUN=1 S menu main /dev/ttys9)" "'-c' '/dev/ttys9'" menu-client &&
  assert_has "$(MT_DRYRUN=1 S custom colours.input /dev/ttys9)" "'-c' '/dev/ttys9'" prompt-client
}
test_pick_invalid_exits_zero_unchanged() {
  t_env; trap t_teardown EXIT
  S pick colours.input '#ff88' >/dev/null 2>&1; assert_eq $? 0 rc && assert_eq "$(S get colours.input)" colour160 unchanged
}
test_custom_prompt_no_comma_and_escaped() {
  t_env; trap t_teardown EXIT
  out=$(MT_DRYRUN=1 S custom colours.input)
  p=${out#*-p }; p=${p%% set*}
  assert_not_has "$p" "," no-comma && assert_has "$out" "%%%" escaped-input
}
test_custom_input_cannot_run_shell() {
  t_tabs; trap t_teardown EXIT
  f=$TMUX_TMPDIR/pwned
  tmux set -g @mt_input "x'; touch $f; '"
  S pick-input colours.input >/dev/null 2>&1
  [[ ! -e $f ]] || { print "shell code ran"; return 1; }
  tmux set -g @mt_input "#ff8800"; S pick-input colours.input >/dev/null 2>&1
  assert_eq "$(S get colours.input)" "#ff8800" valid-input-applied
}
