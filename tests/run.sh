#!/bin/zsh
# tests/run.sh [file-filter] [test-filter]  ->  runs tests/test_*.zsh, each test function in its own process, several at once.
#   MT_JOBS=<n>  how many at once (default: one per processor core)
#   MT_TIMES=<file>  also writes every test's time there
# Tests that measure time (test_speed.zsh) run alone at the end. A test that fails is tried once more on its own: passing then
# is reported as FLAKY (too slow or badly written under load), not hidden. The slowest tests are listed: keep them short.
zmodload zsh/datetime
if [[ $1 == --one ]]; then      # --one <file> <test> <out dir>
  cd ${0:A:h}; out=$4/$2.$3
  t0=$EPOCHREALTIME
  # into a file, not through a pipe: a pipe would also wait for every helper the test left in the background
  ( source ./lib.zsh; source ./$2; $3 ) >$out.log 2>&1 </dev/null; rc=$?
  printf '%.1f %d %s::%s\n' $(( EPOCHREALTIME - t0 )) $rc $2 $3 > $out.res
  (( rc == 0 )) && print "PASS $2::$3"
  exit 0
fi
cd ${0:A:h}; self=$PWD/run.sh; t0=$EPOCHREALTIME
out=$(mktemp -d ${TMPDIR:-/tmp}/mt-run.XXXXXX); trap 'rm -rf $out' EXIT
typeset -a many alone
for f in test_*.zsh; do
  [[ -n $1 && $f != *$1* ]] && continue
  for t in $(grep -oE '^test_[a-z0-9_]+' $f); do
    [[ -n $2 && $t != *$2* ]] && continue
    [[ $f == test_speed.zsh ]] && alone+=("$f $t") || many+=("$f $t")
  done
done
(( $#many + $#alone )) || { print "no test matches: $*"; exit 2; }     # (else tail below would wait for ever)
jobs=${MT_JOBS:-$(sysctl -n hw.ncpu)}
# longest first (times of the last run on this Mac), so that no long test is left running alone at the end
last=${TMPDIR:-/tmp}/mt-test-times
[[ -f $last ]] && many=(${(f)"$(print -l $many | awk -v L=$last 'BEGIN { while ((getline l < L) > 0) { split(l, a, " "); n = a[3]; sub("::", " ", n); t[n] = a[1] } } { print (($0 in t) ? t[$0] : 99) "|" $0 }' | sort -rn | cut -d"|" -f2-)"})
(( $#many )) && print -l $many | xargs -P $jobs -L1 /bin/zsh -c '/bin/zsh "$0" --one "$2" "$3" "$1"' $self $out
for t in $alone; do /bin/zsh $self --one ${=t} $out; done
pass=0; fail=0; flaky=0
for r in $out/*.res(N); do
  read -r secs rc name < $r
  if (( rc == 0 )); then ((pass++)); continue; fi
  first=$(tail -8 ${r%.res}.log)
  /bin/zsh $self --one ${name%%::*} ${name##*::} $out >/dev/null; read -r secs rc name < $r
  if (( rc == 0 )); then ((pass++)); ((flaky++)); print "FLAKY $name (failed at first, passed alone)"; else ((fail++)); print "FAIL $name"; fi
  print -r -- "$first"
done
[[ -n $MT_TIMES ]] && cat $out/*.res(N) | sort -rn > $MT_TIMES      # every test's time, slowest first
[[ -z $1$2 ]] && cat $out/*.res(N) > $last
print "slowest: $(cat $out/*.res(N) | sort -rn | head -5 | awk '{printf "%s %ss  ", $3, $1}')"
printf '== %d passed, %d failed%s, %.0f s\n' $pass $fail "$( (( flaky )) && print ", $flaky flaky")" $(( EPOCHREALTIME - t0 ))
(( fail == 0 ))
