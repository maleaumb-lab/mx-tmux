N() { BOARD=board "$ROOT/name.sh" "$@"; }
test_set_pane_name_shows_in_title() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T1); N set $p CRM import
  assert_eq "$(tmux show -p -v -t $p @name)" "CRM import" stored &&
  assert_has "$(tmux display -p -t $p '#{E:pane-border-format}')" " T1 CRM import" 'label and name, as in the boards bar'
}
test_board_name_in_header_and_window_title() {
  t_setup; trap t_teardown EXIT
  N set board Q4 outreach
  assert_eq "$(tmux show -v -t board @task_name)" "Q4 outreach" stored &&
  assert_eq "$(tmux show -v -t board set-titles)" on titles-on &&
  assert_eq "$(tmux display -p -t board "$(tmux show -v -t board set-titles-string)")" "Q4 outreach" window-title || return 1
  assert_has "$(dash 'Q4 outreach')" "Q4 outreach" dashboard
}
test_names_are_literal_text_and_can_be_cleared() {
  t_setup; trap t_teardown EXIT
  local p=$(pid_of T1) n='a#{pane_id}'"'"';x'
  N set $p "$n"; assert_eq "$(N get $p)" "$n" literal && assert_has "$(tmux display -p -t $p '#{E:pane-border-format}')" '#{pane_id}' not-expanded || return 1
  N set $p 'foo;'; assert_eq "$(N get $p)" 'foo;' 'a semicolon at the end is kept' || return 1
  N set $p 'see #[fg=red,reverse]RED end'; assert_not_has "$(tmux show -p -v -t $p @name)" '#[' 'no style markup' || return 1
  N set $p ""; assert_eq "$(N get $p)" "" cleared
}
test_rename_bindings() {
  t_setup; trap t_teardown EXIT
  local k; for k in 8 9; do      # through run-shell, so that the clicked pane and its client are filled in
    k=$(tmux list-keys -T root MouseDown1Control$k)
    assert_has "$k" "rename.py" box && assert_has "$k" "run-shell" expanded && assert_has "$k" "display-popup -c '#{client_name}'" client || return 1
  done
  assert_has "$(tmux display -p -t $(pid_of DASHBOARD) '#{E:pane-border-format}')" "✎ Rename" dash-button
}
box() {  # box <target> : run the rename box in a hidden window, print its pane id
  tmux new-window -d -t board -P -F '#{pane_id}' "BOARD=board ESCDELAY=25 /usr/bin/python3 '$ROOT/rename.py' $1; sleep 1"
}
test_box_types_and_saves() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T1); b=$(box $p); till 5 '[[ $(tmux capture-pane -p -t $b) == *name* ]]'
  assert_has "$(tmux capture-pane -p -t $b)" "T1 name:" 'says which tab' || return 1
  tmux send-keys -t $b 'CRM import' Enter; till 3 '[[ -n $(tmux show -p -v -t $p @name) ]]'
  assert_eq "$(tmux show -p -v -t $p @name)" "CRM import" saved || return 1
  till 3 '[[ "$(tmux capture-pane -p -t $(pid_of SIDEBAR))" == *"T1 CRM import"* ]]' || { print 'the boards bar does not show the name'; return 1; }
}
test_box_prefills_and_escape_keeps() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T1); N set $p Old; b=$(box $p); till 5 '[[ $(tmux capture-pane -p -t $b) == *name* ]]'
  assert_has "$(tmux capture-pane -p -t $b)" "Old" prefilled || return 1
  tmux send-keys -t $b BSpace BSpace BSpace 'New' Escape; sleep 0.6
  assert_eq "$(tmux show -p -v -t $p @name)" "Old" esc-keeps
}
test_box_board_mode() {
  t_setup; trap t_teardown EXIT
  b=$(box board); till 5 '[[ $(tmux capture-pane -p -t $b) == *name* ]]'
  assert_has "$(tmux capture-pane -p -t $b)" "Board name" label && assert_has "$(tmux capture-pane -p -t $b)" "✳" claude-button || return 1
  tmux send-keys -t $b 'Sales Q4' Enter; till 3 '[[ -n $(tmux show -v -t board @task_name) ]]'
  assert_eq "$(tmux show -v -t board @task_name)" "Sales Q4" saved
}
