zmodload zsh/datetime
# Hand-over notes: note.sh stores them; a saved note pins a card on its tab; the dashboard has one show / hide button per tab.
PY() { /usr/bin/python3 -I "$@"; }
cards() { tmux list-panes -a -f '#{==:#{@label},NOTE}' -F '#{pane_id}' | wc -l | tr -d ' '; }
button_click() {  # button_click <dashboard pane> <text on the button> : click in the middle of that button
  local line row col; line=$(tmux capture-pane -p -t $1 | grep -n "$2" | head -1); row=$(( ${line%%:*} - 1 ))
  col=$(PY -c 'import sys,unicodedata as u; s=sys.argv[1]; print(sum(2 if u.east_asian_width(c) in "WF" else 1 for c in s[:s.index("📝")]))' "${line#*:}")
  W dash-click $row $(( col + 3 )) "" $1
}

test_note_set_get_clear() {
  t_tabs; trap t_teardown EXIT
  local p=$(pid_of T1)
  print -r -- $'first line\nsecond line' | "$ROOT/note.sh" set $p
  assert_eq "$("$ROOT/note.sh" get $p)" $'first line\nsecond line' 'note read back' || return 1
  assert_eq "$(tmux show -p -v -t $p @note_flag)" 1 'flag set' || return 1
  print -r -- '   ' | "$ROOT/note.sh" set $p
  assert_eq "$("$ROOT/note.sh" get $p)" '' 'a blank note clears it' || return 1
  assert_eq "$(tmux show -p -v -t $p @note_flag 2>/dev/null)" '' 'flag gone' || return 1
  assert_eq "$(cards)" 0 'no card without a note'
}

test_saved_note_pins_a_card_that_never_takes_focus_and_is_not_a_tab() {
  t_setup; trap t_teardown EXIT
  local p=$(pid_of T1) c
  tmux select-pane -t $p
  print -r -- 'Call Maxime back' | "$ROOT/note.sh" set $p; till 5 '(( $(cards) == 1 ))'
  assert_eq "$(cards)" 1 'one card' || return 1
  c=$(tmux show -p -v -t $p @note_card)
  sees $c 'Call Maxime back'; assert_has "$(tmux capture-pane -p -t $c)" 'Call Maxime back' 'the card shows the note' || return 1
  assert_eq "$(tmux display -p '#{pane_id}')" $p 'the tab keeps the focus' || return 1
  BOARD=board "$ROOT/relabel.sh"
  assert_eq "$(tmux show -p -v -t $c @label)" NOTE 'relabel leaves the card alone' || return 1
  assert_eq "$(tmux show -p -v -t $c @closable)" 0 'no close icon' || return 1
  print -r -- '' | "$ROOT/note.sh" set $p; till 5 '(( $(cards) == 0 ))'
  assert_eq "$(cards)" 0 'deleting the note removes the card'
}

test_dashboard_has_one_button_per_tab_and_no_note_text() {
  t_setup; trap t_teardown EXIT
  local p=$(pid_of T1) q=$(pid_of T3) d=$(live DASHBOARD | cut -d' ' -f2) out
  print -r -- 'Call Maxime back' | "$ROOT/note.sh" set $p; print -r -- 'Other note' | "$ROOT/note.sh" set $q; till 5 '(( $(cards) == 2 ))'
  till 6 '[[ $(dash "Note: shown" | grep -c "Note: shown") == 2 ]]'; out=$(tmux capture-pane -p -t $d)
  assert_eq "$(print -r -- $out | grep -c 'Note: shown')" 2 'one button per tab with a note' || return 1
  [[ $out != *'Call Maxime back'* && $out != *'Other note'* ]] || { print 'the dashboard lists note text'; return 1; }
  button_click $d 'T1.*Note: shown'; till 5 '(( $(cards) == 1 ))'
  assert_eq "$(cards)" 1 'the click hid only T1 card' || return 1
  assert_eq "$(tmux show -p -v -t $p @note_show)" 0 'T1 hidden' || return 1
  assert_eq "$(tmux show -p -v -t $q @note_show)" 1 'T3 still shown' || return 1
  assert_has "$(dash 'Note: hidden')" 'Note: hidden' 'button says hidden' || return 1
  button_click $d 'T1.*Note: hidden'; till 5 '(( $(cards) == 2 ))'
  assert_eq "$(cards)" 2 'shown again'
}

test_card_border_has_only_hide_new_delete_and_they_work() {
  t_tabs; trap t_teardown EXIT
  local p=$(pid_of T1) c b
  print -r -- 'x' | "$ROOT/note.sh" set $p; till 5 '(( $(cards) == 1 ))'; c=$(tmux show -p -v -t $p @note_card)
  b=$(tmux display -p -t $c '#{T:pane-border-format}')
  assert_has "$b" 'Hide' hide || return 1; assert_has "$b" 'New' new || return 1; assert_has "$b" 'Delete' delete || return 1
  [[ $b != *'◉'* && $b != *'✎'* && $b != *'⇱'* && $b != *'⌃'* ]] || { print "tab icons still on the card: $b"; return 1; }
  assert_has "$(tmux list-keys -T root MouseDown1Control3)" 'border hide' 'hide is bound on the card' || return 1
  assert_has "$(tmux list-keys -T root MouseDown1Control1)" 'border new' 'new is bound on the card' || return 1
  assert_has "$(tmux list-keys -T root MouseDown1Control2)" 'border delete' 'delete is bound on the card' || return 1
  assert_has "$(tmux list-keys -T root MouseDown1Control1)" 'tabs.sh' 'a tab keeps its + button' || return 1
  "$ROOT/note.sh" border hide $c; till 5 '(( $(cards) == 0 ))'
  assert_eq "$(cards)" 0 'the Hide button hides the card' || return 1
  "$ROOT/note.sh" show $p; till 5 '(( $(cards) == 1 ))'; c=$(tmux show -p -v -t $p @note_card)
  "$ROOT/note.sh" delete $p $c; till 2 '[[ "$(tmux display -p -t $c "#{T:pane-border-format}")" == *"Delete?"* ]]' || { print 'armed label missing'; return 1; }
  assert_eq "$("$ROOT/note.sh" get $p)" x 'the first click only arms delete' || return 1
  "$ROOT/note.sh" delete $p $c; till 5 '(( $(cards) == 0 ))'
  assert_eq "$("$ROOT/note.sh" get $p)" '' 'the second click deletes the note' || return 1
  assert_eq "$(cards)" 0 'and its card'
}

test_hide_keeps_the_note_and_marks_it_hidden() {
  t_tabs; trap t_teardown EXIT
  local p=$(pid_of T1)
  print -r -- 'x' | "$ROOT/note.sh" set $p; till 5 '(( $(cards) == 1 ))'; assert_eq "$(cards)" 1 shown || return 1
  "$ROOT/note.sh" hide $p; till 5 '(( $(cards) == 0 ))'
  assert_eq "$(cards)" 0 'hide removes the card' || return 1
  assert_eq "$(tmux show -p -v -t $p @note_show)" 0 'and marks it hidden' || return 1
  assert_eq "$("$ROOT/note.sh" get $p)" x 'note kept'
}

test_card_does_not_blink_and_never_moves_the_focus() {      # slow
  t_setup; trap t_teardown EXIT
  local p=$(pid_of T1) q=$(pid_of T3) c c2 i
  tmux select-pane -t $q
  print -r -- 'x' | "$ROOT/note.sh" set $p; till 5 '(( $(cards) == 1 ))'; c=$(tmux show -p -v -t $p @note_card)
  assert_eq "$(tmux list-panes -s -f '#{pane_active}' -F '#{pane_id}' | head -1)" $q 'saving a note in T1 leaves the user in T3' || return 1
  for i in 1 2 3; do "$ROOT/note.sh" sync $p; sleep 0.3; done
  c2=$(tmux show -p -v -t $p @note_card)
  assert_eq "$c2" "$c" 'sync with nothing moved keeps the very same card' || return 1
  assert_eq "$(tmux list-panes -s -f '#{pane_active}' -F '#{pane_id}' | head -1)" $q 'and still the same focus' || return 1
  tmux resize-pane -t $p -x 40; sleep 0.5; "$ROOT/note.sh" sync $p; sleep 0.5
  [[ $(tmux show -p -v -t $p @note_card) != "$c" ]] || { print 'the card did not follow its tab'; return 1; }
  assert_eq "$(tmux list-panes -s -f '#{pane_active}' -F '#{pane_id}' | head -1)" $q 'following the tab keeps the focus too' || return 1
  tmux resize-pane -t $p -x 50; for i in 1 2 3; do "$ROOT/note.sh" sync $p & done; wait
  assert_eq "$(cards)" 1 'several redraws at once: still one card'
}
