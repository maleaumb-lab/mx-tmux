# The dashboard draws no frame of its own (tmux's border is the outline): a blank margin where the frame was.
check_frame() {
  local -a L=("${(@f)1}")
  [[ $1 != *[┏┓┗┛┃]* ]] || { print "    frame still drawn: ${L[1]}"; return 1; }
  [[ ${L[1]} != *[[:alnum:]]* && ${L[2]} == ' '* ]] || { print "    no margin: ${L[1]} / ${L[2]}"; return 1; }
}
test_dashboard_margin_and_cheatsheet() {
  t_setup; trap t_teardown EXIT
  tmux set -t board @lock_busy 1; tmux resize-pane -t $(pid_of DASHBOARD) -y 36      # room for every line
  local out=$(dash '✕ close')
  check_frame "$out" && assert_has "$out" "SHORTCUTS CHEATSHEET" title && assert_has "$out" "Click in a tab's title bar" 'says how' &&
  assert_has "$out" "▷ start Claude / ChatGPT" launcher && assert_has "$out" "✕ close" 'wrapped, not cut'
}
test_frame_with_a_colour() {
  local out=$(print -n "hello" | python3 "$ROOT/frame.py" 10 4 "5;220")
  assert_has "$out" $'\e[38;5;220m┏' colour && assert_eq "$(printf %s "$out" | wc -l | tr -d ' ')" 3 four-rows-no-trailing-newline
}
