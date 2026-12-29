# Jev: the decision tab and the helper. A stand-in for TypeSafe's API on this Mac: never the real service, key or Keychain item.
jev_env() {  # after t_env
  export J=$TMUX_TMPDIR/jevd TYPESAFE_API_KEY=${1-good-key-0123456789}; mkdir -p $J
  /usr/bin/python3 -I "$ROOT/tests/fake_jev.py" $J & JPID=$!
  wait_for 5 test -s $J/port; export MT_JEV_URL=http://127.0.0.1:$(<$J/port)
}
jev_down() { kill $JPID 2>/dev/null; t_teardown; }
wait_for() { local n=$(( $1 * 20 )) i; shift; for (( i = 0; i < n; i++ )); do "$@" >/dev/null 2>&1 && return 0; sleep 0.1; done; return 1; }
shows() { [[ $(tmux capture-pane -p -J -t $1 -S -200) == *"$2"* ]]; }
is_state() { [[ $(tmux show -pv -t $1 @state 2>/dev/null) == $2 ]]; }
say() { tmux send-keys -l -t $1 "$2"; tmux send-keys -t $1 Enter; }
req() { tail -1 $J/requests | jq -c "$1"; }

test_jev_ask_sends_typed_questions() {
  t_env; jev_env; trap jev_down EXIT
  local out
  out=$("$ROOT/jev.py" ask 'Is this about billing? :: I was charged twice') || { print -r -- "$out"; return 1; }
  assert_has "$out" 'yes, 98 % sure' yes && assert_has "$out" 'jev-1.14.0 · your API key · 120 tokens' footer || return 1
  assert_eq "$(req .body)" '{"model":"jev-latest","state":"I was charged twice","questions":{"q1":{"type":"noul","instructions":"Is this about billing?"}}}' 'the documented request' || return 1
  assert_has "$("$ROOT/jev.py" ask 'Angry? :: calm words')" 'no, 98 % sure' no || return 1
  out=$(print 'Tone? [angry, calm]\nHow urgent? [can wait < this week < today] :: line one\nline two' | "$ROOT/jev.py" ask) || return 1
  assert_has "$out" 'angry, confidence 70 %' choice && assert_has "$out" 'today (1.8 on 0 to 2), confidence 38 %' score || return 1
  assert_eq "$(req '.body.questions')" '{"q1":{"type":"choice","criteria":{"angry":"angry","calm":"calm"},"instructions":"Tone?"},"q2":{"type":"score","criteria":["can wait","this week","today"],"instructions":"How urgent?"}}' 'both questions' || return 1
  assert_eq "$(req '.body.state')" '"line one\nline two"' 'the whole text'
}

test_jev_errors_are_plain_and_the_key_stays_here() {
  t_env; jev_env; trap jev_down EXIT
  local q w out
  for q w in 'no text' 'write the question, then ::' 'Tone? [one] :: x' 'two or more answers' 'Ok? :: busy' 'busy or your limit' 'Ok? :: elsewhere' 'answered 302' 'Ok? :: invalid' 'answered 422: field'; do
    out=$("$ROOT/jev.py" ask "$q" 2>&1) && { print "no failure: $q"; return 1; }
    assert_has "$out" "$w" "$q" && assert_not_has "$out" Traceback "$q" && assert_not_has "$out" good-key "$q" && assert_not_has "$out" $'\e' "$q" || return 1
  done
  out=$(TYPESAFE_API_KEY=wrong-key-0123456789 "$ROOT/jev.py" ask 'Ok? :: x' 2>&1) && return 1; assert_has "$out" 'does not accept the API key' 'wrong key' || return 1
  out=$(TYPESAFE_API_KEY= "$ROOT/jev.py" ask 'Ok? :: x' 2>&1) && return 1; assert_has "$out" 'no API key yet' 'no key' || return 1
  local n=$(wc -l < $J/requests); MT_JEV_URL=http://127.0.0.1.example.org:80 /usr/bin/python3 -I -c "
import sys; sys.path.insert(0, '$ROOT'); sys.dont_write_bytecode = True
import jev, urllib.request
class Seen(Exception): pass
class O:
    def open(self, req, timeout): raise Seen(req.full_url)
urllib.request.build_opener = lambda *a: O()
try: jev.models('k')
except Seen as e: assert str(e) == 'https://api.typesafe.ai/v1/models', e" || return 1
  assert_eq "$(wc -l < $J/requests)" "$n" 'nothing sent'
}

test_jev_tab_keeps_the_text_and_stops() {
  t_env; jev_env; trap jev_down EXIT; t_board
  local p=$(pid_of T1)
  "$ROOT/llm.sh" start $p jev; wait_for 6 is_state $p ready && shows $p 'Is this customer angry?' || { tmux capture-pane -p -t $p; return 1; }
  sleep 0.5; say $p 'Angry? :: charged twice'; wait_for 5 is_state $p review && shows $p 'yes, 98 % sure' || { tmux capture-pane -p -t $p; return 1; }
  say $p 'Tone? [angry, calm]'; wait_for 5 shows $p 'angry, confidence 70 %' || return 1
  assert_eq "$(req .body.state)" '"charged twice"' 'the same text' || return 1
  wait_for 3 is_state $p review; say $p '/new'; sleep 0.3; say $p 'Tone?'; wait_for 4 shows $p 'write the question, then ::' || return 1
  say $p '/model'; wait_for 4 shows $p 'jev-1.16.0' || return 1
  say $p 'Ok? :: slow text'; wait_for 3 is_state $p working; tmux send-keys -t $p C-c; wait_for 5 is_state $p ready && shows $p 'Stopped.' || return 1
  say $p '/quit'; wait_for 4 eval "[[ \$(tmux show -pv -t $p @llm) == shell ]]"
}

test_jev_asks_for_a_key_and_checks_it_first() {
  t_env; jev_env ''; trap jev_down EXIT
  tmux new-session -d -s k -x 90 -y 44 "TYPESAFE_API_KEY= '$ROOT/jev.py'; sleep 30"
  wait_for 5 shows k: 'Paste it here' && shows k: 'console.typesafe.ai/keys' && shows k: '⣿' || { tmux capture-pane -p -t k:; return 1; }
  say k: wrong-key-0123456789; wait_for 5 shows k: 'does not accept the API key' || return 1
  shows k: wrong-key && { print 'the key is on the screen'; return 1; }
  /usr/bin/security find-generic-password -s $MT_JEV_KEYCHAIN >/dev/null 2>&1 && { print 'saved a refused key'; return 1; }
  true
}

test_jev_helper() {
  t_env; jev_env; trap jev_down EXIT
  local out; out=$(/usr/bin/python3 -I "$ROOT/agent.py" run jev --dir /tmp 'Angry? :: charged twice') || { print -r -- "$out"; return 1; }
  assert_has "$out" 'yes, 98 % sure' answer && assert_eq "$(req .body.state)" '"charged twice"' 'only the text'
}
