#!/bin/zsh
# tests/run.sh [--fast | --native | --perf] [file-filter] [test-filter]  ->  runs the tests, each in its own process, several at once.
#   (nothing)   the full run: every test
#   --fast      for everyday changes: without the tests marked "# slow", the native programs and the time limits
#   --native    only test_native.zsh: the settings window and the hover helper, built from this checkout (kept until their source changes)
#   --perf      only test_speed.zsh: the time limits, one test at a time
#   MT_JOBS=<n>        how many at once, 1 to 64 (default: one per processor core)
#   MT_LIMIT=<s>       a test still running after that long is stopped and fails (default: 180)
#   MT_TIMES=<file>    also writes every test's time there
#   MT_RESULTS=<dir>   keeps the output and the result of every attempt there (else only when something failed or was flaky: the folder is named at the end)
# Tests: functions test_* in test_*.zsh, and methods test_* of the unittest classes in test_*.py. A test that cannot run here (a font, a program or a
# compiler is missing) says so with `skip` and counts as SKIP, never as passed. A test that fails is tried once more on its own: passing then is
# FLAKY (too slow or badly written under load), and both attempts are shown. A test without a result is a failure. The slowest tests are listed.
zmodload zsh/datetime
if [[ $1 == --one ]]; then      # --one <file> <test> <out dir> [attempt]
  export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin; cd ${0:A:h}; out=$4/$2.$3.${5:-1}
  t0=$EPOCHREALTIME
  # into a file, not through a pipe: a pipe would also wait for every helper the test left in the background
  export MT_TEST_DIRS=$out.dirs; limit=${MT_LIMIT:-180}
  if [[ $2 == *.py ]]; then /usr/bin/python3 -I ./$2 $3 >$out.log 2>&1 </dev/null &
  else ( source ./lib.zsh; source ./$2; $3 ) >$out.log 2>&1 </dev/null & fi
  test=$!
  ( zmodload zsh/zselect; for (( i = 0; i < limit; i++ )); do zselect -t 100; kill -0 $$ || exit; done
    [[ $(ps -o ppid= -p $test) -eq $$ ]] || exit      # a test that hangs: it and everything it started is stopped, by process number, only while it is ours
    family() { local p; for p in $(pgrep -P $1); do family $p; done; print $1; }
    print "    still running after $limit s: stopped" >> $out.log; kill -9 $(family $test) ) >/dev/null 2>&1 </dev/null &
  watch=$!; wait $test; rc=$?; kill $watch 2>/dev/null
  if (( rc == 137 )) && [[ -f $out.dirs ]]; then      # its own tidying did not run
    for d in ${(f)"$(<$out.dirs)"}; do [[ $d == */mt-test.* && -d $d ]] && { tmux -S $d/tmux-$UID/default kill-server; rm -rf $d; } 2>/dev/null; done
  fi
  rm -f $out.dirs
  printf '%.1f %d %s::%s\n' $(( EPOCHREALTIME - t0 )) $rc $2 $3 > $out.tmp && mv $out.tmp $out.res
  if (( rc == 0 )); then print "PASS $2::$3"; elif (( rc == 77 )); then print "SKIP $2::$3 ($(sed -n 's/^SKIP: //p' $out.log | tail -1))"; fi
  exit 0
fi
kind=full; case $1 in --fast|--native|--perf) kind=${1#--}; shift ;; --full) shift ;; -*) print -u2 "run.sh: unknown option $1 (--fast, --native, --perf)"; exit 2 ;; esac
cd ${0:A:h}; self=$PWD/run.sh; t0=$EPOCHREALTIME
jobs=${MT_JOBS-$(sysctl -n hw.ncpu)}
[[ $jobs == <1-64> ]] || { print -u2 "run.sh: MT_JOBS must be a number from 1 to 64, not '$jobs'"; exit 2; }
if [[ -n $MT_RESULTS ]]; then mkdir -p $MT_RESULTS || exit 2; out=$(mktemp -d ${MT_RESULTS:A}/run.XXXXXX) || exit 2; keep=1
else out=$(mktemp -d ${TMPDIR:-/tmp}/mt-run.XXXXXX) || exit 2; keep=0; fi
trap '(( keep )) || rm -rf $out' EXIT
list() {  # list <file> : "<test> <slow or nothing>" per test
  if [[ $1 == *.py ]]; then awk '/^class /{c=$2; sub(/[(:].*/, "", c)} /^    def test_/{t=$2; sub(/\(.*/, "", t); print c "." t, ($0 ~ /# slow/ ? "slow" : "")}' $1
  else sed -nE 's/^(test_[a-z0-9_]+)\(\) *\{(.*)$/\1 \2/p' $1 | awk '{print $1, ($0 ~ /# slow/ ? "slow" : "")}'; fi
}
typeset -a many alone
for f in test_*.(zsh|py)(N); do
  [[ -n $1 && $f != *$1* ]] && continue
  case $f:$kind in test_native.*:(fast|perf)|test_speed.*:(fast|native)) continue ;; esac
  [[ $kind == native && $f != test_native.* || $kind == perf && $f != test_speed.* ]] && continue
  while read -r t slow; do
    [[ -z $t || -n $2 && $t != *$2* || $kind == fast && -n $slow ]] && continue
    [[ $f == test_speed.* ]] && alone+=("$f $t") || many+=("$f $t")
  done < <(list $f)
done
all=($many $alone); (( $#all )) || { print "no test matches: $*"; exit 2; }
# longest first (times of the last full run on this Mac), so that no long test is left running alone at the end
last=${TMPDIR:-/tmp}/mt-test-times
[[ -f $last ]] && many=(${(f)"$(print -l $many | awk -v L=$last 'BEGIN { while ((getline l < L) > 0) { split(l, a, " "); n = a[3]; sub("::", " ", n); t[n] = a[1] } } { print (($0 in t) ? t[$0] : 99) "|" $0 }' | sort -rn | cut -d"|" -f2-)"})
(( $#many )) && print -l $many | xargs -P $jobs -L1 /bin/zsh -c '/bin/zsh "$0" --one "$2" "$3" "$1"' $self $out
for t in $alone; do /bin/zsh $self --one ${=t} $out; done
pass=0; fail=0; flaky=0; skipped=0
show() { print -r -- "  attempt $1: $2, $3 s"; tail -8 $4 | sed 's/^/  /'; }
said() { case $1 in 0) print passed ;; 77) print skipped ;; *) print "failed ($1)" ;; esac; }
for t in $all; do
  name=${t/ /::} r=$out/${t/ /.}
  if ! read -r secs rc _ 2>/dev/null < $r.1.res; then
    ((fail++)); print "FAIL $name (no result: it was stopped, or never started)"; [[ -e $r.1.log ]] && tail -8 $r.1.log | sed 's/^/  /'; continue
  fi
  case $rc in 0) ((pass++)); continue ;; 77) ((skipped++)); continue ;; esac
  /bin/zsh $self --one ${=t} $out 2 >/dev/null; secs2=- rc2=1; read -r secs2 rc2 _ 2>/dev/null < $r.2.res
  if (( rc2 == 0 )); then ((pass++)); ((flaky++)); print "FLAKY $name (failed at first, passed alone)"; else ((fail++)); print "FAIL $name"; fi
  show 1 "$(said $rc)" $secs $r.1.log; show 2 "$(said $rc2)" $secs2 $r.2.log
done
res=($out/*.res(N))
[[ -n $MT_TIMES ]] && cat $res | sort -rn > $MT_TIMES      # every attempt's time, slowest first
[[ $kind == full && -z $1$2 ]] && cat $out/*.1.res(N) > $last
(( skipped )) && { print "skipped:"; for r in $out/*.1.res(N); do read -r secs rc name < $r; (( rc == 77 )) && print "  $name: $(sed -n 's/^SKIP: //p' ${r%.res}.log | tail -1)"; done; }
print "slowest: $(cat $res | sort -rn | head -5 | awk '{printf "%s %ss  ", $3, $1}')"
(( fail || flaky )) && { keep=1; }
(( keep )) && print "every attempt's output: $out"
printf '== %s run: %d tests, %d passed, %d failed, %d skipped, %d flaky, %.0f s\n' $kind $#all $pass $fail $skipped $flaky $(( EPOCHREALTIME - t0 ))
(( fail == 0 ))
