#!/bin/zsh
# tests/run.sh [file-filter] [test-filter]  ->  runs tests/test_*.zsh, each test function in its own subshell
cd ${0:A:h}
pass=0; fail=0
for f in test_*.zsh; do
  [[ -n $1 && $f != *$1* ]] && continue
  for t in $(grep -oE '^test_[a-z0-9_]+' $f); do
    [[ -n $2 && $t != *$2* ]] && continue
    out=$( ( source ./lib.zsh; source ./$f; $t ) 2>&1 ); rc=$?
    if (( rc == 0 )); then ((pass++)); print "PASS $f::$t"; else ((fail++)); print "FAIL $f::$t"; print -r -- "$out" | tail -8; fi
  done
done
print "== $pass passed, $fail failed"
(( fail == 0 ))
