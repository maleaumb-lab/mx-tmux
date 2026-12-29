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

rclicks() {  # rclicks <session> "<pane> <dx> <dy>|<text that must appear>|<text to type, may be empty>"... : real right clicks from a real client
  /usr/bin/python3 -I - "$@" <<'PYTHON'
import fcntl, os, pty, select, struct, subprocess, sys, termios, time
pid, fd = pty.fork()
if pid == 0:
    fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", 61, 202, 0, 0))
    os.environ["TERM"] = "xterm-256color"
    os.execvp("tmux", ["tmux", "attach", "-t", sys.argv[1]])
def read(wanted, secs):
    out, end = b"", time.monotonic() + secs
    while time.monotonic() < end:
        if select.select([fd], [], [], 0.05)[0]:
            try: out += os.read(fd, 65536)
            except OSError: break
            if wanted and wanted in out: return True
    return not wanted
bad = 0
try:
    read(b"", 1.0)
    for step in sys.argv[2:]:
        at, wanted, typed = step.split("|")
        pane, dx, dy = at.split()      # asked now: attaching a client moves the panes
        left, top = map(int, subprocess.run(["tmux", "display", "-p", "-t", pane, "#{pane_left} #{pane_top}"], capture_output=True, text=True).stdout.split())
        x, y = left + int(dx), top + int(dy)     # dy 0 = the title row, 1 = the first line inside
        os.write(fd, f"\x1b[<2;{x};{y}M\x1b[<2;{x};{y}m".encode())
        if not read(wanted.encode(), 4):
            print(f"    right click at {at}: no '{wanted}'"); bad = 1
        time.sleep(0.4)
        os.write(fd, (typed + "\r").encode() if typed else b"\x1b")
        read(b"", 0.7)
finally:
    os.close(fd); os.waitpid(pid, 0)
sys.exit(bad)
PYTHON
}
test_right_click_on_a_name_renames_tab_or_board() {
  t_env; trap t_teardown EXIT; t_board board 4; t_board board-2 4
  "$ROOT/ws.sh" switch board >/dev/null 2>&1; sleep 0.5
  local p=$(pid_of T1) q=$(pid_of T3) d=$(pid_of DASHBOARD) sb=$(pid_of SIDEBAR) y i
  local -a rows=("${(@f)$(tmux capture-pane -p -t $sb)}")
  for i in {1..$#rows}; do [[ $rows[i] == *board-2* ]] && y=$i; done
  [[ -n $y ]] || { print "board-2 not in the bar"; return 1; }
  rclicks board "$p 6 0|Rename tab|Checkout" "$q 6 0|Rename tab|" "$sb 5 $y|Rename board|Second" "$d 6 0|Rename board|First" || return 1
  assert_eq "$(N get $p)" Checkout 'tab under the pointer' && assert_eq "$(N get $q)" '' 'Esc changes nothing' || return 1
  assert_eq "$(BOARD=board-2 "$ROOT/name.sh" get board)" Second 'board in the bar, not the one on screen' &&
    assert_eq "$(N get board)" First 'dashboard title = this board'
}
test_right_click_inside_a_tab_is_still_the_note() {
  t_setup; trap t_teardown EXIT
  rclicks board "$(pid_of T1) 6 4|Hand-over note|" && assert_has "$(tmux list-keys -T root MouseDown3StatusRight)" 'ws.sh' 'status bar bound'
}
