# What style.sh binds: the buttons of the title bars, the keys, the mouse. (What a click then does: the test of each feature.)
root() { tmux list-keys -T root $1; }
prefix() { tmux list-keys -T prefix $1; }
test_buttons_and_keys_are_bound() {
  t_tabs; trap t_teardown EXIT; local k
  assert_has "$(root MouseDown1Control5)" "open -a 'MultitaskTmux Settings'" 'the gear' && assert_has "$(prefix S)" "MultitaskTmux Settings" ctrl-b-S && assert_has "$(prefix G)" "settings.sh' menu main" 'ctrl-b-G: the text menu' || return 1
  for k in 8 9; do      # rename, through run-shell, so that the clicked pane and its client are filled in
    k=$(root MouseDown1Control$k); assert_has "$k" "rename.py" box && assert_has "$k" "run-shell" expanded && assert_has "$k" "display-popup -c '#{client_name}'" client || return 1
  done
  assert_has "$(tmux display -p -t $(pid_of DASHBOARD) '#{E:pane-border-format}')" "✎ Rename" dash-button || return 1
  # the preview's own board: the text menu, never the window (it edits the real settings)
  MT_TEXT_SETTINGS=1 BOARD=board "$ROOT/style.sh"
  assert_not_has "$(root MouseDown1Control5)$(prefix S)" "open -a" 'preview: no window' && assert_has "$(root MouseDown1Control5)" "settings.sh" menu && assert_has "$(prefix S)" "menu main" key-menu
}
# the bar, the dashboard and the placeholders have clicks and a wheel of their own; everywhere else it is what tmux binds by default (checked on a bare server)
test_mouse_keeps_the_tmux_default_elsewhere() {
  t_tabs; trap t_teardown EXIT; local part def k=$(root MouseDown1Pane) bare=$(mktemp -d $TMUX_TMPDIR/bare.XXXX)/s   # its own socket, by name
  assert_has "$k" '#{==:#{@label},SIDEBAR}' only-the-bar && assert_has "$k" "ws.sh' click" click && assert_has "$k" "|| true" silent &&
  assert_has "$k" "'' 'select-pane -t = ; send-keys -M' ; if -F -t = " && assert_has "$k" 'mt-strip' 'a strip takes no click' && assert_has "$k" '#{==:#{@shared},DASHBOARD}' 'default behaviour kept for every other pane (then: a button of the dashboard)' || return 1
  def=$(tmux -S $bare new-session -d -s x; tmux -S $bare list-keys -T root MouseDown1Pane; tmux -S $bare list-keys -T root WheelUpPane; tmux -S $bare kill-server)
  assert_has "$def" 'select-pane -t = \; send-keys -M' 'tmux default unchanged' || return 1
  k=$(root WheelUpPane); assert_has "$k" '#{==:#{@label},SIDEBAR}' bar && assert_has "$k" '#{@slot}' placeholders || return 1
  for part in alternate_on pane_in_mode mouse_any_flag 'send-keys -M' 'copy-mode -e'; do assert_has "$def" "$part" "tmux default has $part" && assert_has "$k" "$part" "default kept: $part" || return 1; done
}
