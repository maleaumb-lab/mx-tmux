# preview.sh: a throwaway board from this checkout on its own tmux server (the owner tries a change before it is merged).
PV() { MT_PREVIEW_DIR=$PD BOARD_DIR=/tmp "$ROOT/preview.sh" "$@"; }
pt() { command tmux -S $PD/tmux-$UID/default "$@"; }
p_setup() { t_env; PD=$(mktemp -d /tmp/mt-preview.XXXXXX); }
p_teardown() { [[ $PD == /tmp/mt-preview.* ]] && { PV stop >/dev/null 2>&1; rm -rf $PD; }; t_teardown; }
test_preview_board_from_start_to_stop() {      # slow
  p_setup; trap p_teardown EXIT
  assert_has "$(PV up)" "tmux -S $PD/tmux-$UID/default attach -t board" 'prints the attach command' || return 1
  tmux ls >/dev/null 2>&1 && { print "    the default server of this environment was started"; return 1; }
  local rows=$(pt list-panes -a -F '#{@label}|#{@llm}|#{@state}|#{window-style}|#{pane_current_command}')
  assert_has "$rows" "T1|claude|working|bg=default,fg=default|" 'claude mock' && assert_has "$rows" "T3|codex|working|bg=#131619,fg=#ececec|" 'chatgpt mock' &&
  assert_has "$rows" "T4|shell||default|zsh" 'plain shell to start a real one' &&
  assert_has "$rows" "T5|claude|input|bg=default,fg=default|" 'alert on a claude tab' && assert_has "$rows" "T6|codex|review|bg=#131619,fg=#ececec|" 'alert on a chatgpt tab' &&
  assert_has "$rows" "DASHBOARD|||default|" dashboard && assert_has "$rows" "SIDEBAR|||default|" bar || return 1
  # what a real Claude or Codex started in a preview tab inherits: preview state and settings, this checkout's hooks
  local env=$(pt show-environment -g)
  assert_has "$env" "MT_STATE=$PD/state" state && assert_has "$env" "MT_SETTINGS=$PD/settings.json" settings &&
  assert_has "$env" "MT_CLAUDE_BIN=$ROOT/preview/claude-preview" 'claude with this checkout hooks' && assert_has "$env" "MT_NOTIFY_LOG=$PD/notify.log" 'no real notification' &&
  assert_not_has "$env" "BOARD_BG" 'no build variable left in the tabs' || return 1
  assert_not_has "$(pt list-keys -T root MouseDown1Control5)" "open -a" 'the settings window (live settings) is not reachable' || return 1
  assert_has "$(pt capture-pane -p -t "$(pt list-panes -a -f '#{&&:#{==:#{@label},T5},#{==:#{@shared},}}' -F '#{pane_id}')")" "Do you want to proceed?" 'mock screen drawn' || return 1
  [[ -z "$(ls -A $MT_STATE)" ]] || { print "    the preview wrote into the state folder of the environment it was started from"; return 1; }
  # look switch, alert again, stop
  local t1=$(pt list-panes -a -f '#{&&:#{==:#{@label},T1},#{==:#{@shared},}}' -F '#{pane_id}') t5=$(pt list-panes -a -f '#{&&:#{==:#{@label},T5},#{==:#{@shared},}}' -F '#{pane_id}')
  assert_eq "$(PV look subtle)" "Model look: subtle" subtle && assert_eq "$(pt show -pv -t $t1 window-style)" "" 'subtle: no tab colours' || return 1
  assert_eq "$(PV look cycle)" "Model look: off" off && assert_eq "$(PV look cycle)" "Model look: full" full &&
  assert_eq "$(pt show -pv -t $t1 window-style)" "bg=default,fg=default" 'full again' || return 1
  assert_has "$(pt list-keys -T prefix L)" "preview.sh" 'Ctrl-b L' && assert_not_has "$(pt list-keys -T root MouseDown1Control5)" "open -a" 'still the text menu after a restyle' || return 1
  pt set -p -t $t5 @ack 1; PV alert; assert_eq "$(pt show -pv -t $t5 @ack)" 0 'alert raised again' || return 1
  pt send-keys -t $t1 C-c; till 8 '[[ $(pt show -pv -t $t1 @llm) == shell && -z $(pt show -pv -t $t1 window-style) ]]'      # leaving a mock = a shell again: no look
  assert_eq "$(pt show -pv -t $t1 @llm)" shell 'mock left' && assert_eq "$(pt show -pv -t $t1 window-style)" "" 'look gone' || return 1
  assert_has "$(PV stop)" "stopped" stop || return 1
  [[ ! -e $PD ]] || { print "    $PD left behind"; return 1; }
  pgrep -f "alerts.sh blink $PD/state" >/dev/null && { print "    blink loop left behind"; return 1; }
  true
}
test_preview_refuses_inside_tmux_and_other_folders() {
  t_env; trap t_teardown EXIT
  local out; out=$(TMUX=/tmp/somewhere,1,0 MT_PREVIEW_DIR=/tmp/mt-preview.inside "$ROOT/preview.sh" 2>&1); assert_eq $? 1 'inside tmux: no nested attach' || return 1
  assert_has "$out" "new Terminal window" hint || return 1; rm -rf /tmp/mt-preview.inside
  MT_PREVIEW_DIR=$HOME/x "$ROOT/preview.sh" status 2>/dev/null; assert_eq $? 1 'only /tmp/mt-preview*'
}
