# tests/run.sh itself, on a folder of small tests of its own.
r_setup() { t_env; RT=$TMUX_TMPDIR/tests; mkdir -p $RT $TMUX_TMPDIR/tmp; cp $ROOT/tests/{run.sh,lib.zsh} $RT/; print '{}' > $TMUX_TMPDIR/defaults.json; }
run() { OUT=$(cd $RT && env -u MT_RESULTS -u MT_TIMES TMPDIR=$TMUX_TMPDIR/tmp ./run.sh "$@" 2>&1); RC=$?; }
test_run_refuses_a_bad_number_of_jobs() {
  r_setup; trap t_teardown EXIT; print 'test_ok() { true; }' > $RT/test_a.zsh; local j
  for j in invalid 0 -1 2.5 '' 1000 '3 4'; do MT_JOBS=$j run; assert_eq $RC 2 "MT_JOBS=[$j]" && assert_has "$OUT" 'MT_JOBS must be' said || return 1; done
  MT_JOBS=2 run; assert_eq $RC 0 'a good one' && assert_has "$OUT" '1 tests, 1 passed, 0 failed, 0 skipped, 0 flaky' counted || return 1
  MT_JOBS=2 run --nonsense; assert_eq $RC 2 'an unknown option' || return 1
  MT_JOBS=2 run nothing_like_this; assert_eq $RC 2 'no test matches'
}
test_run_counts_every_test_it_found() {      # slow
  r_setup; trap t_teardown EXIT; export MT_JOBS=2 MT_ONCE=$TMUX_TMPDIR/once
  print -r -- $'test_ok() { true; }\ntest_bad() { print "why it fails"; false; }\ntest_not_here() { skip "no such font"; return 77; }\ntest_second_time() { [[ -e $MT_ONCE ]] && return 0; : > $MT_ONCE; print "the first time"; false; }' > $RT/test_a.zsh
  print -r -- $'test_stopped() { kill -9 $PPID $$; }\ntest_after() { true; }' > $RT/test_b.zsh
  print -r -- $'import unittest\nclass T(unittest.TestCase):\n    def test_py(self): self.assertEqual(1, 1)\n    def test_py_bad(self): self.assertEqual(1, 2)\nunittest.main()' > $RT/test_c.py
  run a; assert_eq $RC 1 'a failure' && assert_has "$OUT" '4 tests, 2 passed, 1 failed, 1 skipped, 1 flaky' numbers && assert_has "$OUT" 'FAIL test_a.zsh::test_bad' failed &&
  assert_has "$OUT" $'FLAKY test_a.zsh::test_second_time (failed at first, passed alone)\n  attempt 1: failed (1)' 'first attempt' && assert_has "$OUT" '  attempt 2: passed' 'second attempt' && assert_has "$OUT" 'the first time' 'and why' &&
  assert_has "$OUT" 'test_a.zsh::test_not_here: no such font' 'why it was skipped' || return 1
  local d=${${(M)${(f)OUT}:#every attempt*}#*: }; assert_eq "$(cd $d && print *second_time*.res)" 'test_a.zsh.test_second_time.1.res test_a.zsh.test_second_time.2.res' 'both results are kept' || return 1
  run b; assert_eq $RC 1 'a test that was stopped' && assert_has "$OUT" 'FAIL test_b.zsh::test_stopped (no result' 'is a failure' || return 1
  run c; assert_eq $RC 1 python && assert_has "$OUT" '2 tests, 1 passed, 1 failed' 'python tests too' && assert_has "$OUT" 'FAIL test_c.py::T.test_py_bad' named || return 1
  print -r -- $'test_quick() { true; }\ntest_long() {   # slow\n  true\n}' > $RT/test_d.zsh; print 'test_limit() { true; }' > $RT/test_speed.zsh; print 'test_app() { true; }' > $RT/test_native.zsh
  rm $RT/test_{a,b}.zsh $RT/test_c.py
  run; assert_has "$OUT" 'full run: 4 tests, 4 passed' full || return 1; run --fast; assert_has "$OUT" 'fast run: 1 tests, 1 passed' fast || return 1
  run --perf; assert_has "$OUT" 'perf run: 1 tests' perf && assert_has "$OUT" test_limit perf || return 1; run --native; assert_has "$OUT" 'native run: 1 tests' native && assert_has "$OUT" test_app native
}
test_run_stops_a_test_that_hangs() {      # slow
  r_setup; trap t_teardown EXIT; export MT_JOBS=2 MT_LIMIT=1 MT_TEST_BASE=$TMUX_TMPDIR/inner; local s=$TMUX_TMPDIR/inner
  print -r -- $'test_hangs() { t_env; print $TMUX > '$TMUX_TMPDIR$'/socket; tmux new-session -d "sleep 60"; sleep 47 & while true; do sleep 0.1; done; }\ntest_after() { true; }' > $RT/test_a.zsh
  run; assert_eq $RC 1 'it fails' && assert_has "$OUT" '2 tests, 1 passed, 1 failed' 'the others go on' && assert_has "$OUT" 'still running after 1 s: stopped' said || return 1
  assert_eq "$(ls $s)" '' 'its folder is gone' && ! command tmux -S "$(<$TMUX_TMPDIR/socket)" ls 2>/dev/null || { print '    its tmux server still runs'; return 1; }
}
