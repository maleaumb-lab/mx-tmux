N() { BOARD=board "$ROOT/name.sh" "$@"; }
test_set_pane_name_shows_in_title() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T1); N set $p CRM import
  assert_eq "$(tmux show -p -v -t $p @name)" "CRM import" stored &&
  assert_has "$(tmux display -p -t $p '#{E:pane-border-format}')" "T1 · CRM import" shown
}
test_board_name_in_header_and_window_title() {
  t_setup; trap t_teardown EXIT
  N set board Q4 outreach
  assert_eq "$(tmux show -v -t board @task_name)" "Q4 outreach" stored &&
  assert_eq "$(tmux show -v -t board set-titles)" on titles-on &&
  assert_eq "$(tmux display -p -t board "$(tmux show -v -t board set-titles-string)")" "Q4 outreach" window-title || return 1
  sleep 2.5; assert_has "$(tmux capture-pane -p -t $(pid_of DASHBOARD))" "Q4 outreach" dashboard
}
test_name_special_chars_literal() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T1); n='a#{pane_id}'"'"';x'
  N set $p "$n"
  assert_eq "$(N get $p)" "$n" literal-get &&
  assert_has "$(tmux display -p -t $p '#{E:pane-border-format}')" '#{pane_id}' not-expanded
}
test_empty_name_clears() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T1); N set $p hello; N set $p ""
  assert_eq "$(N get $p)" "" cleared
}
test_rename_bindings() {
  t_setup; trap t_teardown EXIT
  assert_has "$(tmux list-keys -T root MouseDown1Control8)" "rename.py" tab &&
  assert_has "$(tmux list-keys -T root MouseDown1Control9)" "rename.py" board &&
  assert_has "$(tmux display -p -t $(pid_of DASHBOARD) '#{E:pane-border-format}')" "✎ Rename" dash-button
}
box() {  # box <target> : run the rename box in a hidden window, print its pane id
  tmux new-window -d -t board -P -F '#{pane_id}' "BOARD=board ESCDELAY=25 /usr/bin/python3 '$ROOT/rename.py' $1; sleep 1"
}
test_box_types_and_saves() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T1); b=$(box $p); sleep 0.8
  tmux send-keys -t $b 'CRM import' Enter; sleep 0.6
  assert_eq "$(tmux show -p -v -t $p @name)" "CRM import" saved
}
test_box_prefills_and_escape_keeps() {
  t_setup; trap t_teardown EXIT
  p=$(pid_of T1); N set $p Old; b=$(box $p); sleep 0.8
  assert_has "$(tmux capture-pane -p -t $b)" "Old" prefilled || return 1
  tmux send-keys -t $b BSpace BSpace BSpace 'New' Escape; sleep 0.6
  assert_eq "$(tmux show -p -v -t $p @name)" "Old" esc-keeps
}
test_box_board_mode() {
  t_setup; trap t_teardown EXIT
  b=$(box board); sleep 0.8
  assert_has "$(tmux capture-pane -p -t $b)" "Board name" label && assert_has "$(tmux capture-pane -p -t $b)" "✳" claude-button || return 1
  tmux send-keys -t $b 'Sales Q4' Enter; sleep 0.6
  assert_eq "$(tmux show -v -t board @task_name)" "Sales Q4" saved
}
