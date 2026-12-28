# Settings clicks must feel instant: one apply across several boards stays well under a second per board.
test_apply_and_alerts_are_fast_with_many_boards() {
  zmodload zsh/datetime
  t_setup; trap t_teardown EXIT
  local i; for i in 2 3 4; do t_board board-$i 4; done
  local t0=$EPOCHREALTIME; "$ROOT/settings.sh" apply; local ms=$(( (EPOCHREALTIME - t0) * 1000 ))
  (( ms < 1000 )) || { print "    apply took ${ms%.*} ms for 4 boards"; return 1; }
  t0=$EPOCHREALTIME; "$ROOT/alerts.sh" apply; ms=$(( (EPOCHREALTIME - t0) * 1000 ))
  (( ms < 400 )) || { print "    alerts apply took ${ms%.*} ms for 4 boards"; return 1; }
}
test_style_sh_batches_its_tmux_calls() {
  t_setup; trap t_teardown EXIT
  local log=$TMUX_TMPDIR/calls; mkdir -p $TMUX_TMPDIR/bin
  print -r -- "#!/bin/zsh
print x >> $log; exec /opt/homebrew/bin/tmux \"\$@\"" > $TMUX_TMPDIR/bin/tmux; chmod +x $TMUX_TMPDIR/bin/tmux
  BOARD=board PATH=$TMUX_TMPDIR/bin:$PATH "$ROOT/style.sh"
  (( $(wc -l < $log) <= 3 )) || { print "    style.sh ran tmux $(wc -l < $log | tr -d ' ') times"; return 1; }
  assert_has "$(tmux show -t board pane-border-format)" "⚙ Settings" still-styled
}
