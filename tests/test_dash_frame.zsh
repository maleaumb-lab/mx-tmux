# The dashboard draws its own heavy frame just inside its edge, in the highlight colour (reads as a thicker border).
cap() { tmux capture-pane -p -t $(pid_of DASHBOARD); }
check_frame() {
  local out=$(cap) h=$(tmux display -p -t $(pid_of DASHBOARD) '#{pane_height}')
  local -a L=("${(@f)out}")
  [[ ${L[1]} == ┏━*┓ ]] || { print "    top: ${L[1]}"; return 1; }
  [[ ${L[2]} == ┃*┃ ]] || { print "    side: ${L[2]}"; return 1; }
  [[ ${L[$h]} == ┗━*┛ ]] || { print "    bottom: ${L[$h]}"; return 1; }
}
test_grid_dashboard_has_frame() {
  t_setup; trap t_teardown EXIT; sleep 2.5; check_frame
}
test_banner_dashboard_has_frame() {
  t_setup; trap t_teardown EXIT
  "$ROOT/layout.sh" to banner board; sleep 4.5; check_frame
}
test_frame_uses_highlight_colour() {
  t_env; trap t_teardown EXIT
  out=$(print -n "hello" | python3 "$ROOT/frame.py" 10 4 "5;220")
  assert_has "$out" $'\e[38;5;220m┏' colour && assert_eq "$(printf %s "$out" | wc -l | tr -d ' ')" 3 four-rows-no-trailing-newline
}

test_legend_wraps_instead_of_being_cut() {
  t_setup; trap t_teardown EXIT
  sleep 3
  local out=$(tmux capture-pane -p -t $(pid_of DASHBOARD))
  assert_has "$out" "SHORTCUTS CHEATSHEET" title && assert_has "$out" "Click in a tab's title bar" 'says how' || return 1
  assert_has "$out" "✕ close" 'close label whole' || return 1
  assert_has "$out" "▷ start Claude / ChatGPT" 'launcher explained' || return 1
  assert_has "$out" "┏" 'the cheatsheet never costs the frame its top' && assert_has "$out" "┗" 'nor its bottom'
}
