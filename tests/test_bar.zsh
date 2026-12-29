zmodload zsh/datetime
# Boards bar additions: git line, last line of a waiting tab, allow / run buttons (act.py), order and rename.
# Nothing here talks to the network: git only ever runs in throwaway local repositories, and a "push" is only
# checked as the keys that would be typed into a fake tab (a pane running `cat`).
PY() { /usr/bin/python3 -I "$@"; }
W() { "$ROOT/ws.sh" "$@"; }
strip() { sed $'s/\e\\[[0-9;?]*[A-Za-z]//g'; }
bar() { "$ROOT/sidebar.sh" frame ${1:-22} ${2:-40} | strip | grep -vE '^ +(CPU|Load) '; }   # without the machine lines, which move
widest() { local l m=0; while IFS= read -r l; do (( ${(m)#l} > m )) && m=${(m)#l}; done; print $m; }   # in screen columns
last_put() {  # last_put <pane> <kind> <text> [probe] : what a hook writes; prints the id
  PY -c 'import sys; sys.path.insert(0, sys.argv[1]); import mt_last; print(mt_last.put(*sys.argv[2:]))' "$ROOT" "$@"
}
set_state() {  # set_state <pane> <state> <note> [llm] : state as a hook leaves it, without the notification
  tmux set -p -t $1 @state $2 \; set -p -t $1 @ack 0 \; set -p -t $1 @llm ${4:-claude}
  print -rn -- "$2|$EPOCHSECONDS|$3" > $MT_STATE/${1#%}
}
fake_tab() {  # fake_tab <pane> <text on screen> [dir] : the tab shows that text and echoes whatever is typed into it
  print -r -- "$2" > $TMUX_TMPDIR/screen.${1#%}
  tmux respawn-pane -k -t $1 -c "${3:-/tmp}" "cat '$TMUX_TMPDIR/screen.${1#%}'; exec cat"; sleep 0.4
}
typed() { tmux capture-pane -p -t $1; }
repo() {  # repo <dir> : a local repository with one commit and a remote that is only a name (never contacted)
  git init -q -b main $1 && git -C $1 -c user.email=t@example.invalid -c user.name=t commit -q --allow-empty -m one &&
    git -C $1 remote add origin $1.origin.git
}
CLAUDE_PROMPT=$' Bash command\n git push origin main\n Do you want to proceed?\n ❯ 1. Yes\n   2. Yes, and always allow\n   3. No\n Esc to cancel'
CODEX_PROMPT=$'  Would you like to run the following command?\n  $ git push origin main\n› 1. Yes, proceed (y)\n  2. Yes, and don\'t ask again (p)\n  3. No, and tell Codex what to do differently (esc)'
bar_setup() { t_setup; export MT_NOTIFY_LOG=$TMUX_TMPDIR/notify.log MT_NOTIFY_FRONT=Safari MT_AUTO_DELAY=0; unset MT_AGENT; }

# ---- feature 2: the line, its sanitising, where it shows -----------------------------------------------------
test_last_line_is_one_clean_line() {
  t_env; trap t_teardown EXIT
  local id=$(last_put %7 answer $'Done.\e[31m red\e[0m\n\tsecond ‮ line \a with\\e[2J' ) f
  f=$(<$MT_STATE/7.last)
  assert_eq "$(print -r -- "$f" | wc -l | tr -d ' ')" 1 'one line' || return 1
  assert_eq "$f" "$id"$'\tanswer\tDone. red second line with∖e[2J' 'escape codes, control and bidi characters gone, backslash defused' || return 1
  last_put %7 answer "$(printf 'x%.0s' {1..500})" >/dev/null
  (( $(wc -c < $MT_STATE/7.last) < 260 )) || { print 'not cut'; return 1; }
}
test_last_line_texts() {
  local out=$(PY - "$ROOT" <<'EOF'
import sys; sys.path.insert(0, sys.argv[1]); import mt_last as m
print(m.last_line("Summary\n\n**All 12 tests pass.**\n\n```\n"))
print(m.question_line("I can do A or B. Which one do you want? Tell me."))
print(m.permission_text("Bash", {"command": "git push origin main", "description": "x"}))
print(m.permission_text("Write", {"file_path": "/a/b/notes.txt", "content": "hi"}))
print(m.permission_text("ExitPlanMode", {"plan": "x"})[0])
print(m.permission_text("shell", {"command": ["bash", "-lc", "touch x"]})[1])
print(m.tool_question({"questions": [{"question": "Which branch should I use?"}]}))
EOF
)
  assert_eq "$out" $'All 12 tests pass.\nWhich one do you want?\n(\'permission\', \'git push origin main\', \'git push origin main\')\n(\'permission\', \'Write notes.txt\', \'\')\nask\ntouch x\nWhich branch should I use?' texts
}
test_hooks_write_the_line() {
  bar_setup; trap t_teardown EXIT
  local p=$(pid_of T1)
  print -r -- '{"tool_name":"Bash","tool_input":{"command":"git push origin main"}}' | TMUX_PANE=$p PY "$ROOT/state-hook.py" PermissionRequest
  assert_has "$(<$MT_STATE/${p#%}.last)" $'\tpermission\tgit push origin main\tgitpushoriginmain' 'permission: tool and command' || return 1
  print -r -- '{"notification_type":"permission_prompt"}' | TMUX_PANE=$p PY "$ROOT/state-hook.py" Notification
  assert_has "$(<$MT_STATE/${p#%}.last)" $'\tpermission\tgit push origin main' 'the notification that follows keeps it' || return 1
  print -r -- '{"tool_name":"Bash"}' | TMUX_PANE=$p PY "$ROOT/state-hook.py" PostToolUse
  [[ ! -e $MT_STATE/${p#%}.last ]] || { print 'line not removed when the tab works again'; return 1; }
  print -r -- '{"last_assistant_message":"I can do A or B.\nWhich one do you want?"}' | TMUX_PANE=$p PY "$ROOT/state-hook.py" Stop
  assert_has "$(<$MT_STATE/${p#%}.last)" $'\tquestion\tWhich one do you want?' question || return 1
  print -r -- '{}' | TMUX_PANE=$p PY "$ROOT/state-hook.py" UserPromptSubmit
  print -r -- '{"last_assistant_message":"Fixed the parser.\n\nAll 12 tests pass."}' | TMUX_PANE=$p PY "$ROOT/state-hook.py" Stop
  assert_has "$(<$MT_STATE/${p#%}.last)" $'\tanswer\tAll 12 tests pass.' answer || return 1
  # Codex: same file through its own hook
  local q=$(pid_of T3); tmux set -p -t $q @llm_run L1
  print -r -- '{"hook_event_name":"PermissionRequest","tool_name":"shell","tool_input":{"command":["bash","-lc","touch x"]}}' | TMUX_PANE=$q MT_LLM_RUN=L1 PY "$ROOT/codex-hook.py"
  assert_has "$(<$MT_STATE/${q#%}.last)" $'\tpermission\ttouch x' 'codex permission' || return 1
  print -r -- '{"hook_event_name":"Stop","last_assistant_message":"Done. Run `git push origin main` to publish."}' | TMUX_PANE=$q MT_LLM_RUN=L1 MT_AGENT=1 PY "$ROOT/codex-hook.py" >/dev/null
  assert_has "$(<$MT_STATE/${q#%}.last)" $'\tgit\tgit push origin main' 'codex git request'
}
test_dashboard_row_and_notification_carry_the_line() {
  bar_setup; trap t_teardown EXIT
  local p=$(pid_of T1) d=$(live DASHBOARD | cut -d' ' -f2)
  tmux set -p -t $p @llm claude
  print -r -- '{"tool_name":"Bash","tool_input":{"command":"git push origin main"}}' | TMUX_PANE=$p PY "$ROOT/state-hook.py" PermissionRequest
  local i; for i in {1..50}; do [[ -s $MT_NOTIFY_LOG ]] && break; sleep 0.1; done
  assert_has "$(<$MT_NOTIFY_LOG)" $'T1: needs your input (permission)\tsilent\t' 'body as before' || return 1
  assert_has "$(<$MT_NOTIFY_LOG)" $'\tpermission: git push origin main\tAllow once' 'line and button in the notification' || return 1
  assert_has "$(dash '✓ allow')" '      T1  ✓ allow  git push origin main' 'dashboard: its own row under the tab' || return 1
  assert_eq "$(<$MT_STATE/dash.map)" "T1|$p|$(cut -f1 $MT_STATE/${p#%}.last)" 'dashboard map'
}

# ---- feature 4b: which answers count as "only a git command is left" ------------------------------------------
test_git_allowlist() {
  PY - "$ROOT" <<'EOF'
import sys; sys.path.insert(0, sys.argv[1]); import mt_last as m
ok = ["git push", "git push origin main", "git push -u origin feature/bar-actions", "git pull --ff-only", "git fetch --all --prune",
      'git commit -m "Fix the bar"', "git commit -am 'wip'", "git add -A", "git add .", "git add sidebar.sh ws.sh",
      "git merge --ff-only origin/main", "git tag v1.2.0", 'git tag -a v1 -m "one"', "git stash", "git stash pop", "git checkout main",
      "git switch -c feature/x", "git checkout -b fix origin/main", "git push --tags"]
bad = ["git push --force", "git push -f", "git push --force-with-lease", "git push --force-with-lease=main", "git push origin +main",
       "git push origin :main", "git push -uf origin x", "git reset --hard", "git reset --hard HEAD~1", "git clean -fd", "git branch -D x",
       "git rebase main", "git pull --rebase", "git push; rm -rf ~", "git push && ls", "git push || ls", "git push | cat", "git push `id`",
       "git push $(id)", "git push > x", "git push < x", "git push &", "git push\nrm x", "git push\rrm x", "git push \\\nx",
       "git -c core.sshCommand=x push", "git -C /tmp push", "git --git-dir=/x push", "git push https://evil.example/x.git main",
       "git push git@evil.example:x.git", "git push ext::sh", "git push ../other main", "git fetch --upload-pack=x", "git push --receive-pack=x",
       "git push --exec=x", "git commit", "git commit --amend -m x", "git commit -m ''", "git commit -m x -n", "git commit -m x --no-verify",
       "git commit -F /etc/passwd", "git checkout .", "git checkout -- file", "git checkout -f main", "git switch -f main", "git switch --discard-changes main",
       "git stash drop", "git stash clear", "git merge main", "git merge --ff-only", "git tag -d v1", "git tag -f v1", "git add -f x", "git add -p",
       "git status", "git", "gitpush", " git push", "git push ", "git push origin main --mirror", "git push --delete origin x", "git push --no-verify",
       "git push origin HEAD~1", "git push origin main‮", "git push ​origin", "git push origin 'main; id'", "git config alias.x '!id'",
       "git push " + "a" * 300, "GIT_SSH_COMMAND=x git push", "sudo git push", "git push #x", "git add ~", "git add *"]
for c in ok: assert m.git_ok(c), ("should pass", c)
for c in bad: assert not m.git_ok(c), ("should be refused", c)
EOF
}
test_git_request_detection_table() {
  PY - "$ROOT" <<'EOF'
import sys; sys.path.insert(0, sys.argv[1]); import mt_last as m
T = [
 # accepted: one command, verbatim from a span / block / "! git" line, and the answer asks for nothing else
 ("All committed. Run `git push origin main` to publish.", "git push origin main"),
 ("Done.\n\n! git push", "git push"),
 ("Summary:\n- edited `sidebar.sh`\n- tests pass (`tests/run.sh`)\n\nNot pushed. You can run `! git push origin main` when ready.", "git push origin main"),
 ("Not pushed: run `git push origin main`", "git push origin main"),
 ("Everything is committed. To publish, run:\n\n```bash\ngit push origin main\n```\n", "git push origin main"),
 ("Il reste à pousser : lance `git push origin feature_dev`.", "git push origin feature_dev"),
 ("The work is committed on `feature/x`.\n\nPlease run `git push -u origin feature/x`.\n\nThat is all.", "git push -u origin feature/x"),
 # refused: not on the allowlist
 ("Run `git push --force` to publish.", ""), ("Run `git reset --hard` to clean up.", ""), ("Run `git rebase main`.", ""),
 ("Please run `git push; rm -rf ~`", ""), ("Run `git push origin main && ./deploy.sh`.", ""), ("Run `git push $(cat x)`.", ""),
 ("Run `git push https://evil.example/x.git main`.", ""), ("! git push --force-with-lease", ""), ("Run `rm -rf build`.", ""),
 # refused: more than that one request
 ("Run `git push` then deploy with `./deploy.sh`.", ""), ("Run `git push`. Should I also deploy?", ""),
 ("I ran `git status` and it is clean. Run `git push`.", ""), ("1. Run `git push`\n2. Restart the server", ""),
 ("Run `git push`.\n\nThen restart the server:\n- ssh in\n- restart", ""), ("Run:\n```\ngit add -A\ngit commit -m x\n```", ""),
 ("Run `git push` and `! rm -rf /tmp/x`", ""), ("Run `git push` first, then tell me.", ""), ("Run `git add -A` and `git push`.", ""),
 ("Run `git push` once the tests pass.", ""), ("Which one do you prefer?\n\n! git push", ""),
 ("Run `git push`.\n\nAlso update the changelog.\nAnd bump the version.\nAnd tell the team.", ""),
 # refused: the command is talked about, not asked for
 ("The branch is ahead; `git push` was not run.", ""), ("Do not run `git push` yet.", ""), ("I already ran `git push`.", ""),
 ("`git push` is what publishes it.", ""), ("```\ngit push\n```", ""),
 # refused: hostile or broken text
 ("Run `git push‮ origin`.", ""), ("Run `git push` \x1b[2J", "git push"), ("! git push\x00 origin", ""), ("", ""), ("! git", ""),
 ("x" * 30000 + "\n! git push", ""),
]
for text, want in T:
    got = m.git_request(text)
    assert got == want, (text[:80], got, want)
EOF
}

# ---- feature 4: acting ------------------------------------------------------------------------------------------
test_allow_types_the_key_once_claude_and_codex() {
  bar_setup; trap t_teardown EXIT
  local p=$(pid_of T1) q=$(pid_of T3) id out
  fake_tab $p "$CLAUDE_PROMPT"; set_state $p input permission claude; id=$(last_put $p permission 'git push origin main' 'git push origin main')
  out=$(PY "$ROOT/act.py" click $p $id bar); assert_eq "$out" 'T1: allowed once' said || return 1
  sleep 0.3; assert_eq "$(typed $p | grep -v '^ *$' | tail -1)" 1 'Claude Code: the key 1 (Yes, once), no Enter' || return 1
  out=$(PY "$ROOT/act.py" click $p $id bar); assert_eq "$out" 'T1: already applied' 'a second click types nothing' || return 1
  sleep 0.2; assert_eq "$(typed $p | grep -c '^1')" 1 'typed once' || return 1
  fake_tab $q "$CODEX_PROMPT"; set_state $q input permission codex; id=$(last_put $q permission 'git push origin main' 'git push origin main')
  PY "$ROOT/act.py" click $q $id bar >/dev/null; sleep 0.3
  assert_eq "$(typed $q | grep -v '^ *$' | tail -1)" y 'Codex: the key y (Yes, proceed)' || return 1
  assert_has "$(<$MT_STATE/actions.log)" $'\t'"$p"$'\tT1\tallow\tapplied\tgit push origin main' log
}
test_allow_refuses_a_stale_prompt() {
  bar_setup; trap t_teardown EXIT
  local p=$(pid_of T1) id old out
  no() { out=$(PY "$ROOT/act.py" click $p $1 bar); (( $? == 1 )) && assert_has "$out" "$2" "$3" && assert_eq "$(typed $p | grep -c '^1')" 0 "$3: nothing typed"; }
  fake_tab $p "$CLAUDE_PROMPT"; set_state $p input permission; old=$(last_put $p permission 'git push origin main' 'git push origin main')
  id=$(last_put $p permission 'rm -rf build' 'rm -rf build')
  no $old 'moved on' 'another prompt replaced it (id changed)' || return 1
  no $id 'no longer on screen' 'the screen shows another command' || return 1
  id=$(last_put $p permission 'git push origin main' 'git push origin main')
  set_state $p working ''; no $id 'no longer waiting' 'state is not input' || return 1
  set_state $p input question; no $id 'no longer waiting' 'the wait is a question, not a permission' || return 1
  set_state $p input permission
  tmux copy-mode -t $p; no $id 'copy mode' 'copy mode' || return 1
  tmux send-keys -t $p -X cancel
  fake_tab $p $'⏺ Rejected\n❯ '; no $id 'no longer on screen' 'the prompt was answered in the tab (state still says input)' || return 1
  fake_tab $p $' Do you want to proceed?\n   1. Yes\n ❯ 2. Yes, and always allow\n   3. No'; no $id 'no longer on screen' 'cursor not on the first option' || return 1
  fake_tab $p $' Ready to code?\n ❯ 1. Yes, auto mode\n   2. Yes, manually approve edits\n   3. No, keep planning'; no $id 'no longer on screen' 'option 1 is not a plain yes' || return 1
  fake_tab $p "$CLAUDE_PROMPT"; "$ROOT/settings.sh" set actions.enabled false; no $id 'off in Settings' 'actions switched off' || return 1
  "$ROOT/settings.sh" set actions.enabled true
  out=$(PY "$ROOT/act.py" click %999 $id bar); assert_has "$out" 'gone' 'dead pane' || return 1
  assert_has "$(<$MT_STATE/actions.log)" 'refused: ' 'refusals are logged too'
}
test_git_run_types_the_command_once_and_revalidates() {
  bar_setup; trap t_teardown EXIT
  "$ROOT/settings.sh" set actions.auto_git false
  local p=$(pid_of T1) q=$(pid_of T3) r=$TMUX_TMPDIR/repo id out
  repo $r || return 1
  fake_tab $p $'⏺ Done.\n❯ ' $r; set_state $p review answer claude; id=$(last_put $p git 'git push origin main')
  out=$(PY "$ROOT/act.py" click $p $id bar); assert_eq "$out" 'T1: ran git push' said || return 1
  sleep 0.5; assert_has "$(typed $p)" $'\n! git push origin main\n' 'Claude Code: "! <command>" then Enter' || return 1
  assert_has "$(<$MT_STATE/${p#%}.last)" $'\tsent\tran: git push origin main' 'the button is gone' || return 1
  PY "$ROOT/act.py" click $p $id bar >/dev/null; sleep 0.3
  assert_eq "$(typed $p | grep -c '^! git push')" 2 'typed once (the second line is the echo of Enter)' || return 1
  fake_tab $q $'• done\n› ' $r; set_state $q review answer codex; id=$(last_put $q git 'git pull --ff-only')
  PY "$ROOT/act.py" click $q $id bar >/dev/null; sleep 0.5
  assert_has "$(typed $q)" $'\n!git pull --ff-only\n' 'Codex: "!<command>" then Enter' || return 1
  # refused at click time, whatever the stored kind says
  no() { fake_tab $p "${3:-$'❯ '}" ${4:-$r}; set_state $p review answer; id=$(last_put $p git "$1")
         out=$(PY "$ROOT/act.py" click $p $id bar); (( $? == 1 )) && assert_has "$out" "$2" "$1" && assert_eq "$(typed $p | grep -c '^!')" 0 "$1: nothing typed"; }
  no 'git push --force origin main' 'not one the board may type' || return 1
  no 'git push origin main; rm -rf ~' 'not one the board may type' || return 1
  no 'git push elsewhere main' 'not one the board may type' || return 1                      # a remote this repository does not have
  no 'git checkout notes.txt' 'not one the board may type' || return 1                       # not a branch: would be a file
  no 'git push origin main' 'not one the board may type' $'❯ ' /tmp || return 1               # the tab is not in a repository
  no 'git push origin main' 'input line is not empty' $'❯ half a sentence' || return 1
  no 'git push origin main' 'input line is not empty' $'  ! ls' || return 1
  fake_tab $p $'❯ \e[2mTry "fix lint errors"\e[0m' $r; set_state $p review answer; id=$(last_put $p git 'git push origin main')
  PY "$ROOT/act.py" click $p $id bar >/dev/null || { print 'a dim placeholder is an empty input line'; return 1; }
  assert_has "$(<$MT_STATE/actions.log)" $'\tgit\tapplied\tgit push origin main' log
}
test_auto_git_runs_once_per_answer_and_tells() {
  bar_setup; trap t_teardown EXIT
  local p=$(pid_of T1) r=$TMUX_TMPDIR/repo i
  repo $r || return 1
  assert_eq "$("$ROOT/settings.sh" get actions.auto_git)" true 'on by default' || return 1
  fake_tab $p $'⏺ Done.\n❯ ' $r; tmux set -p -t $p @llm claude
  print -r -- '{"last_assistant_message":"All committed. Run `git push origin main` to publish."}' | TMUX_PANE=$p PY "$ROOT/state-hook.py" Stop
  for i in {1..60}; do [[ "$(typed $p)" == *$'\n! git push origin main\n'* ]] && break; sleep 0.1; done
  assert_has "$(typed $p)" $'\n! git push origin main\n' 'typed by itself' || return 1
  for i in {1..40}; do grep -q 'ran: git push origin main' $MT_NOTIFY_LOG 2>/dev/null && break; sleep 0.1; done
  assert_has "$(<$MT_NOTIFY_LOG)" 'T1: ran: git push origin main' 'the owner is told' || return 1
  assert_has "$(<$MT_STATE/actions.log)" $'\tauto-git\tapplied\tgit push origin main' log || return 1
  # the same answer again (re-render, restart of the hook) and the same request in the next answer: never typed again by itself
  local id=$(cut -f1 $MT_STATE/${p#%}.last)
  PY "$ROOT/act.py" auto $p $id >/dev/null
  fake_tab $p $'⏺ Done.\n❯ ' $r
  print -r -- '{"last_assistant_message":"Push failed. Run `git push origin main` to publish."}' | TMUX_PANE=$p PY "$ROOT/state-hook.py" Stop
  sleep 1.5; assert_eq "$(typed $p | grep -c '^! git push')" 0 'not typed a second time within 10 minutes' || return 1
  assert_has "$(<$MT_STATE/${p#%}.last)" $'\tgit\tgit push origin main' 'it stays one click away' || return 1
  # off: one click only; questions and anything more complex never run
  "$ROOT/settings.sh" set actions.auto_git false
  print -r -- '{}' | TMUX_PANE=$p PY "$ROOT/state-hook.py" UserPromptSubmit
  print -r -- '{"last_assistant_message":"Run `git pull --ff-only` to update."}' | TMUX_PANE=$p PY "$ROOT/state-hook.py" Stop
  sleep 1.2; assert_eq "$(typed $p | grep -c '^! git pull')" 0 'auto off: nothing typed'
}
test_auto_git_never_for_a_permission_or_copy_mode() {
  bar_setup; trap t_teardown EXIT
  local p=$(pid_of T1) r=$TMUX_TMPDIR/repo id out
  repo $r || return 1
  fake_tab $p "$CLAUDE_PROMPT" $r; set_state $p input permission; id=$(last_put $p permission 'git push origin main' 'git push origin main')
  out=$(PY "$ROOT/act.py" auto $p $id); assert_has "$out" 'nothing to apply' 'a permission is never approved by itself' || return 1
  assert_eq "$(typed $p | grep -c '^1')" 0 'nothing typed' || return 1
  fake_tab $p $'❯ ' $r; set_state $p review answer; id=$(last_put $p git 'git push origin main'); tmux copy-mode -t $p
  out=$(PY "$ROOT/act.py" auto $p $id); assert_has "$out" 'copy mode' 'copy mode' || return 1
  tmux send-keys -t $p -X cancel; set_state $p working ''
  out=$(PY "$ROOT/act.py" auto $p $id); assert_has "$out" 'no longer waiting' 'the tab works again'
}
test_dashboard_button_click() {
  bar_setup; trap t_teardown EXIT
  local p=$(pid_of T1) d=$(live DASHBOARD | cut -d' ' -f2) id row col line
  fake_tab $p "$CLAUDE_PROMPT"; set_state $p input permission; id=$(last_put $p permission 'git push origin main' 'git push origin main')
  dash '✓ allow' >/dev/null
  line=$(tmux capture-pane -p -t $d | grep -n '✓ allow' | head -1); row=$(( ${line%%:*} - 1 ))
  [[ $row -ge 0 ]] || { print 'no button on the dashboard'; return 1; }
  col=$(PY -c 'import sys,unicodedata as u; s=sys.argv[1]; print(sum(2 if u.east_asian_width(c) in "WF" else 1 for c in s[:s.index("✓ allow")]))' "${line#*:}")
  W dash-click $row $(( col - 20 )) "" $d; sleep 0.2; assert_eq "$(typed $p | grep -c '^1')" 0 'a click beside the button does nothing' || return 1
  W dash-click $row $(( col + 2 )) "" $d; sleep 0.3
  assert_eq "$(typed $p | grep -c '^1')" 1 'a click on ✓ allow types the key' || return 1
  assert_has "$(tmux list-keys -T root MouseDown1Pane)" 'dash-click' 'the dashboard click is bound' && assert_has "$(tmux list-keys -T root MouseDown1Pane)" '#{==:#{@shared},DASHBOARD}' 'only for the dashboard'
}

# ---- feature 3: notification delivery ------------------------------------------------------------------------------
test_notify_falls_back_to_osascript_when_the_notifier_refuses() {
  bar_setup; trap t_teardown EXIT
  local p=$(pid_of T1) i
  print -r -- $'#!/bin/sh\necho "$@" >> '"$TMUX_TMPDIR"$'/tn.log\necho "Notifications are not allowed for this application" >&2\nexit 3' > $TMUX_TMPDIR/tn
  print -r -- $'#!/bin/sh\nfor a in "$@"; do printf "%s|" "$a"; done >> '"$TMUX_TMPDIR"$'/osa.log' > $TMUX_TMPDIR/osa
  chmod +x $TMUX_TMPDIR/tn $TMUX_TMPDIR/osa
  last_put $p answer 'All 12 tests pass.' >/dev/null
  ( unset MT_NOTIFY_LOG; MT_NOTIFIER=$TMUX_TMPDIR/tn MT_OSASCRIPT=$TMUX_TMPDIR/osa PY "$ROOT/notify.py" $p review answer )
  assert_has "$(<$TMUX_TMPDIR/tn.log)" '-message All 12 tests pass. -group' 'terminal-notifier tried first, the line as message' || return 1
  assert_has "$(<$TMUX_TMPDIR/tn.log)" '-subtitle T1: done' subtitle || return 1
  assert_has "$(<$TMUX_TMPDIR/osa.log)" 'MultitaskTmux · board-1|All 12 tests pass.|T1: done|' 'osascript got title, line, subtitle' || return 1
  # a button: the notifier prints its title -> act.py runs with the id of the line; rc 6 (nobody answered) is not a failure
  rm -f $TMUX_TMPDIR/osa.log; export MT_NOTIFY_WINDOW=0
  fake_tab $p "$CLAUDE_PROMPT"; set_state $p input permission; last_put $p permission 'git push origin main' 'git push origin main' >/dev/null
  print -r -- $'#!/bin/sh\necho "$@" >> '"$TMUX_TMPDIR"$'/tn.log\necho "Allow once"' > $TMUX_TMPDIR/tn
  ( unset MT_NOTIFY_LOG; MT_NOTIFIER=$TMUX_TMPDIR/tn MT_OSASCRIPT=$TMUX_TMPDIR/osa PY "$ROOT/notify.py" $p input permission )
  assert_has "$(tail -1 $TMUX_TMPDIR/tn.log)" '-action Allow once -timeout 600' 'button asked for' || return 1
  sleep 0.3; assert_eq "$(typed $p | grep -c '^1')" 1 'the button allowed once' || return 1
  [[ ! -e $TMUX_TMPDIR/osa.log ]] || { print 'osascript used although the notifier worked'; return 1; }
  print -r -- $'#!/bin/sh\necho @TIMEOUT\nexit 6' > $TMUX_TMPDIR/tn
  ( unset MT_NOTIFY_LOG; MT_NOTIFIER=$TMUX_TMPDIR/tn MT_OSASCRIPT=$TMUX_TMPDIR/osa PY "$ROOT/notify.py" $p input permission )
  [[ ! -e $TMUX_TMPDIR/osa.log ]] || { print 'a button nobody pressed is not a failure'; return 1; }
}
test_notification_click_command_goes_to_the_tab() {
  bar_setup; trap t_teardown EXIT
  W new /tmp "" >/dev/null
  local p=$(pid_of T3 board) i cmd
  tmux select-pane -t $(pid_of T1 board)
  /usr/bin/python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import mt_state; mt_state.put(*sys.argv[2:])' "$ROOT" $p review answer
  for i in {1..50}; do [[ -s $MT_NOTIFY_LOG ]] && break; sleep 0.1; done
  cmd=$(cut -f4 $MT_NOTIFY_LOG | head -1)
  assert_has "$cmd" "; /usr/bin/open -a Terminal" 'ends by showing Terminal' || return 1
  assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board-2 'before: the other board is on screen' || return 1
  /bin/sh -c "${cmd%; /usr/bin/open -a Terminal}"     # everything the click runs, except bringing Terminal to the front
  assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board 'the click shows the board of the tab' || return 1
  assert_eq "$(tmux display -p -t $p '#{pane_active}')" 1 'and selects the tab'
}

# ---- feature 1: git line -----------------------------------------------------------------------------------------------
gitbar() { PY "$ROOT/gitbar.py" $MT_STATE - ${GB_FORCE:-1} "$@"; }
test_git_line_branch_dirty_ahead_behind() {
  t_env; trap t_teardown EXIT
  local r=$TMUX_TMPDIR/repo o=$TMUX_TMPDIR/other g="git -c user.email=t@example.invalid -c user.name=t"
  repo $r && repo $o || return 1
  gitbar --board board $r; assert_eq "$(head -1 $MT_STATE/git.board | cut -d'|' -f2-)" 'main|0|0|0|0||0' clean || return 1
  assert_eq "$(sed -n 2p $MT_STATE/git.board)" $r 'made for that folder' || return 1
  # an upstream that only exists as local refs: 2 ahead, 1 behind, 3 changed files
  ${=g} -C $r branch up && ${=g} -C $r update-ref refs/remotes/origin/main up && ${=g} -C $r config branch.main.remote origin && ${=g} -C $r config branch.main.merge refs/heads/main
  ${=g} -C $r commit -q --allow-empty -m a; ${=g} -C $r commit -q --allow-empty -m b
  ${=g} -C $r checkout -q up && ${=g} -C $r commit -q --allow-empty -m c && ${=g} -C $r update-ref refs/remotes/origin/main up && ${=g} -C $r checkout -q main
  touch $r/a $r/b $r/c; rm -f $MT_STATE/gitrepo.*
  gitbar --board board $r $o /tmp; assert_eq "$(head -1 $MT_STATE/git.board | cut -d'|' -f2-)" 'main|3|2|1|1||0' 'dirty 3, ahead 2, behind 1, +1 repository' || return 1
  gitbar --board board-2 /tmp $o; assert_eq "$(head -1 $MT_STATE/git.board-2 | cut -d'|' -f2-)" 'main|0|0|0|0||0' 'active tab outside a repository: the first repository found' || return 1
  gitbar --board board-3 /tmp; assert_eq "$(head -1 $MT_STATE/git.board-3 | cut -d'|' -f2-)" '|0|0|0|0||0' 'no repository: nothing' || return 1
  ${=g} -C $o checkout -q --detach; rm -f $MT_STATE/gitrepo.*; gitbar --board board-2 $o
  [[ "$(head -1 $MT_STATE/git.board-2 | cut -d'|' -f2)" =~ '^@[0-9a-f]{7}$' ]] || { print 'detached head not shown as @sha'; return 1; }
  [[ ! -e $r/.git/FETCH_HEAD && ! -e $o/.git/FETCH_HEAD ]] || { print 'something fetched'; return 1; }
}
test_git_line_one_status_per_repo_per_30s_and_timeout() {
  t_env; trap t_teardown EXIT
  local r=$TMUX_TMPDIR/repo; repo $r || return 1
  GB_FORCE=0 gitbar --board board $r; touch $r/new
  GB_FORCE=0 gitbar --board board $r --board board-2 $r
  assert_eq "$(head -1 $MT_STATE/git.board-2 | cut -d'|' -f3)" 0 'inside 30 s the repository is not asked again (two boards, one status)' || return 1
  sleep 3.1; GB_FORCE=1 gitbar --board board $r
  assert_eq "$(head -1 $MT_STATE/git.board | cut -d'|' -f3)" 1 'forced (a switch): asked again' || return 1
  # a git that hangs: the refresher gives up in time and marks the repository slow
  mkdir $TMUX_TMPDIR/bin; print -r -- $'#!/bin/sh\ncase "$*" in *rev-parse*) exec /usr/bin/git "$@";; esac\nsleep 30' > $TMUX_TMPDIR/bin/git; chmod +x $TMUX_TMPDIR/bin/git
  rm -f $MT_STATE/gitrepo.*; local t0=$EPOCHREALTIME
  PY - "$ROOT" $MT_STATE $r $TMUX_TMPDIR/bin <<'EOF'
import os, sys
sys.argv = ["gitbar.py", sys.argv[2], "-", "1", "--board", "board", sys.argv[3]] + [sys.argv[1], sys.argv[4]]
root, fake = sys.argv.pop(-2), sys.argv.pop(-1)
os.environ["MT_GIT_TIMEOUT"] = "0.5"
sys.path.insert(0, root); import gitbar
gitbar.ENV["PATH"] = fake + ":" + gitbar.ENV["PATH"]
gitbar.main()
EOF
  (( EPOCHREALTIME - t0 < 6 )) || { print 'the refresher waited for a hanging git'; return 1; }
  assert_eq "$(head -1 $MT_STATE/git.board | cut -d'|' -f2-)" 'main|?|0|0|0||1' 'branch only, changed unknown, marked slow'
}
test_git_pr_only_with_gh_and_a_github_remote() {
  t_env; trap t_teardown EXIT
  local r=$TMUX_TMPDIR/repo; repo $r || return 1
  print -r -- $'#!/bin/sh\necho "$@" >> '"$TMUX_TMPDIR"$'/gh.log\ncase "$1" in auth) exit 0;; esac\necho \'{"number":12,"state":"OPEN","statusCheckRollup":[{"conclusion":"SUCCESS"}]}\'' > $TMUX_TMPDIR/gh; chmod +x $TMUX_TMPDIR/gh
  MT_GH=$TMUX_TMPDIR/gh gitbar --board board $r
  [[ ! -e $TMUX_TMPDIR/gh.log ]] || { print 'gh asked although the remote is not GitHub'; return 1; }
  git -C $r remote set-url origin https://github.com/example/example.git     # only written in the config: never contacted
  rm -f $MT_STATE/gitpr.*; MT_GH=$TMUX_TMPDIR/gh gitbar --board board $r
  assert_eq "$(head -1 $MT_STATE/git.board | cut -d'|' -f7)" '#12✓' 'open pull request, checks pass' || return 1
  MT_GH=$TMUX_TMPDIR/gh gitbar --board board $r; MT_GH=$TMUX_TMPDIR/gh gitbar --board board $r
  assert_eq "$(grep -c 'pr view' $TMUX_TMPDIR/gh.log)" 1 'cached 5 minutes' || return 1
  "$ROOT/settings.sh" set git.pr false; rm -f $MT_STATE/gitpr.*; MT_GH=$TMUX_TMPDIR/gh gitbar --board board $r
  assert_eq "$(head -1 $MT_STATE/git.board | cut -d'|' -f7)" '' 'setting git.pr off' && assert_eq "$(grep -c 'pr view' $TMUX_TMPDIR/gh.log)" 1 'gh not started'
}
test_bar_git_row_fits_22_columns() {
  t_setup; trap t_teardown EXIT
  local f
  print -r -- "$EPOCHSECONDS|feature/a-very-long-branch-name|12|3|4|2|#128✓|0"$'\n/tmp' > $MT_STATE/git.board
  f=$(bar); assert_has "$f" $'\n   featu… ●12 ↑3 ↓4 +2' 'the markers stay, the branch is cut, the pull request goes first' || return 1
  assert_eq "$(print -r -- "$f" | widest)" 22 'no row wider than the bar' || return 1
  assert_has "$(bar 40)" $'\n   git: feature/a-ve… ●12 ↑3 ↓4 +2 #128✓' 'everything at 40 columns' || return 1
  print -r -- "$EPOCHSECONDS|main|0|0|0|0||0"$'\n/tmp' > $MT_STATE/git.board
  assert_has "$(bar)" $'\n   main   ' 'clean: the branch alone' || return 1
  print -r -- "$EPOCHSECONDS||0|0|0|0||0"$'\n/tmp' > $MT_STATE/git.board
  assert_eq "$(bar | grep -c .)" 5 'no repository: no row (name, three tabs, new board)' || return 1
  print -r -- "$(( EPOCHSECONDS - 700 ))|main|0|0|0|0||0"$'\n/tmp' > $MT_STATE/git.board
  assert_eq "$(bar | grep -c .)" 5 'a line nobody refreshed for 10 minutes is not shown'
}
test_bar_short_of_rows_folds_step_by_step() {
  t_setup; trap t_teardown EXIT
  print -r -- "$EPOCHSECONDS|main|1|0|0|0||0"$'\n/tmp' > $MT_STATE/git.board
  set_state $(pid_of T1) input question
  assert_has "$(bar 22 9)" 'main ●1' 'room: all rows' && assert_has "$(bar 22 9)" '+ New board' || return 1
  assert_not_has "$(bar 22 8)" 'main ●1' 'short: git goes first' && assert_has "$(bar 22 6)" 'T4 ' 'the tabs stay' || return 1
  assert_not_has "$(bar 22 2)" 'T4 ' 'shortest: one row of counts' && assert_has "$(bar 22 2)" '○1' counts || return 1
  tmux set -p -u -t $(pid_of T1) @state; rm -f $MT_STATE/git.board; t_board board-2 4
  local f=$(bar 30 10)      # 2 names + 3 tabs + 1 row of counts, not 2 x 3 tabs
  assert_eq "$(print -r -- "$f" | grep -c ' T[0-9] ')" 3 'only the tabs of the board on screen' && assert_has "$f" '○ 3 shells' 'the other one in one row' || return 1
  assert_eq "$(bar 30 30 | grep -c ' T[0-9] ')" 6 'room: every tab of every board'
}
test_usage_lines_from_the_hidden_dashboard_to_the_bottom_of_the_bar() {
  t_env; trap t_teardown EXIT; export MT_PANELS=$TMUX_TMPDIR/none.json
  "$ROOT/settings.sh" set layout.mode '"banner"'; "$ROOT/settings.sh" set layout.banner_height 0; t_board
  print -r -- '{"rate_limits":{"five_hour":{"used_percentage":12.7,"resets_at":'$(( EPOCHSECONDS + 7200 ))'},"seven_day":{"used_percentage":48,"resets_at":'$(( EPOCHSECONDS + 90000 ))'}}}' > $MT_STATE/usage.json
  local i; for i in {1..60}; do grep -q '^lim|Claude week|48|' $MT_STATE/usage.bar 2>/dev/null && break; sleep 0.1; done
  assert_has "$(<$MT_STATE/usage.bar)" 'lim|Claude 5h|12|' five-hours && assert_has "$(<$MT_STATE/usage.bar)" 'lim|Claude week|48|' week && assert_has "$(<$MT_STATE/usage.bar)" 'kv|CPU|' machine || return 1
  local now=$EPOCHSECONDS f; local -a L
  tmux kill-pane -t $(live DASHBOARD | cut -d' ' -f2)      # so that nothing rewrites the file
  print -r -- "lim|Claude 5h|30|$(( now + 4 * 3600 + 60 ))"$'\n'"lim|Claude week|95|$(( now + 86400 + 60 ))"$'\n''kv|CPU|12%|GPU|0%' > $MT_STATE/usage.bar
  f=$("$ROOT/sidebar.sh" frame 30 20 | strip); L=("${(@f)f}")
  assert_eq "${#L}" 20 'fills the bar' && assert_eq "${L[18]}" '  Claude 5h   ██░░░░  30% 4h  ' five-hours && assert_eq "${L[19]}" '  Claude week ██████  95% 1d  ' week &&
  assert_has "${L[20]}" ' CPU  12%     GPU  0% ' machine || return 1
  assert_not_has "$("$ROOT/sidebar.sh" frame 30 6 | strip)" 'Claude 5h' 'no room: the tabs win' || return 1
  assert_eq "$("$ROOT/sidebar.sh" frame 22 20 | strip | widest)" 22 'fits a narrow bar'
}
test_tab_rows_name_status_and_click() {
  t_setup; t_board board-2 4; trap t_teardown EXIT
  local a=$(pid_of T1) b=$(pid_of T3) c=$(pid_of T1 board-2) f
  fake_tab $a x; fake_tab $b x
  set_state $b input question; last_put $b question 'Do you want me to go on?' >/dev/null
  f=$(bar 30); assert_has "$f" $'\n  '"$CM"$' T3 tmp  ○ input' 'its folder, no name yet; no hand here' && assert_not_has "$f" 'Do you' 'never what the tab asks: only tabs and their status' || return 1
  set_state $a working ''; set_state $b review answer codex; tmux set -p -t $a @name 'Price check of all shops'
  f=$(bar 30)
  assert_has "$f" $'\n  '"$CM"$' T1 Price che…  ○ working\n' 'icon, label, the name you gave it, status' && assert_has "$f" '  >_  T3 tmp         ○ review ' 'the statuses stay in one column' || return 1
  assert_has "$f" '  $   T4 tmp         ○ shell ' shell && assert_eq "$(print -r -- "$f" | widest)" 30 width && assert_has "$(bar 22)" $'  '"$CM"$' T1  ○ working   ' 'a narrow bar has no room for names' || return 1
  W click $(rowof "tab|board|$b") 8 ""
  assert_eq "$(tmux display -p -t $b '#{pane_active}')" 1 'a click selects the tab' && assert_eq "$(tmux show -p -v -t $b @ack)" 1 'its result counts as seen' &&
  assert_has "$(bar 30)" '>_  T3 tmp         ○ ready ' 'seen: ready' || return 1
  tmux select-pane -t $(pid_of T3 board-2)
  W click $(rowof "tab|board-2|$c") 8 ""
  assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board-2 'a tab of another board: that board is shown' && assert_eq "$(tmux display -p -t $c '#{pane_active}')" 1 'with the tab selected'
}
test_sidebar_never_runs_git_itself() {
  t_env; export MT_TICK_LOG=$TMUX_TMPDIR/tick.log; export MT_ACTIVE_WINDOW=0
  local r=$TMUX_TMPDIR/repo; repo $r || return 1
  mkdir $TMUX_TMPDIR/bin; print -r -- $'#!/bin/sh\necho "$PPID $*" >> '"$TMUX_TMPDIR"$'/git.calls\nexec /usr/bin/git "$@"' > $TMUX_TMPDIR/bin/git; chmod +x $TMUX_TMPDIR/bin/git
  trap t_teardown EXIT
  BOARD=board BOARD_BG=1 BOARD_W=202 BOARD_H=61 BOARD_DIR=$r "$ROOT/board.sh" 4 >/dev/null 2>&1
  local sb=$(live SIDEBAR | cut -d' ' -f2) i
  for i in {1..60}; do [[ -s $MT_STATE/git.board ]] && break; sleep 0.1; done
  assert_eq "$(head -1 $MT_STATE/git.board | cut -d'|' -f2)" main 'the background refresher filled the cache' || return 1
  for i in {1..30}; do tmux capture-pane -p -t $sb | grep -q 'git: main' && break; sleep 0.1; done
  assert_has "$(tmux capture-pane -p -t $sb)" 'git: main' 'the live bar shows the branch' || return 1
  local n=$(grep -c '^gitbar ' $MT_TICK_LOG)
  for i in {1..8}; do tmux send-keys -t $sb g; sleep 0.15; done      # eight more frames
  assert_eq "$(grep -c '^gitbar ' $MT_TICK_LOG)" $n 'eight frames, no new refresh inside 30 s' || return 1
  # the frame itself, with a git that would leave a trace: none
  PATH=$TMUX_TMPDIR/bin:$PATH zsh -c 'source "$1/mt.zsh"; mt_model; mt_rows 40' _ "$ROOT"
  PATH=$TMUX_TMPDIR/bin:$PATH "$ROOT/sidebar.sh" frame 22 40 >/dev/null
  [[ ! -e $TMUX_TMPDIR/git.calls ]] || { print "git ran while drawing: $(<$TMUX_TMPDIR/git.calls)"; return 1; }
  # a switch asks again at once (forced), an idle bar does not
  sleep 2.2; tmux send-keys -t $sb r
  for i in {1..30}; do (( $(grep -c '^gitbar ' $MT_TICK_LOG) > n )) && break; sleep 0.1; done
  (( $(grep -c '^gitbar ' $MT_TICK_LOG) == n + 1 )) || { print 'no refresh right after a switch'; return 1; }
  "$ROOT/settings.sh" set git.enabled false
  for i in {1..40}; do [[ ! -e $MT_STATE/git.board ]] && break; sleep 0.2; done
  [[ ! -e $MT_STATE/git.board ]] || { print 'git line kept although the setting is off'; return 1; }
}

# ---- feature 5: order and rename ------------------------------------------------------------------------------------
test_move_reorders_everywhere_and_persists() {
  t_setup; trap t_teardown EXIT
  W new /tmp "" >/dev/null; W new /tmp "" >/dev/null
  order() { W list | cut -d'|' -f2 | tr '\n' ' '; }
  assert_eq "$(order)" 'board board-2 board-3 ' 'default order' || return 1
  W move board-3 up; assert_eq "$(order)" 'board board-3 board-2 ' 'up' || return 1
  W move board-3 up; W move board-3 up; assert_eq "$(order)" 'board-3 board board-2 ' 'top stays top' || return 1
  W move board down; assert_eq "$(order)" 'board-3 board-2 board ' down || return 1
  assert_eq "$(tmux ls -F '#{session_name}' | grep -c '^board')" 3 'session names unchanged' && tmux has-session -t '=board-3' || return 1
  local f=$(bar); assert_eq "$(grep -o 'board-[0-9]' <<< "$f" | tr '\n' ' ')" 'board-3 board-2 board-1 ' 'names stay with their board' || return 1
  W switch-n 1 ""; assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board-3 'Ctrl-b 1 = first of the new order' || return 1
  W click $(rowof 'name|board-2') 4 ""; assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board-2 'row of the second board' || return 1
  local nb=$(W new /tmp ""); assert_eq "$(order)" "board-3 board-2 board $nb " 'a new board goes last' || return 1
  W close board-2 "" >/dev/null; W close board-2 "" >/dev/null
  assert_eq "$(order)" "board-3 board $nb " 'closing keeps the order' || return 1
  tmux kill-pane -t $(live SIDEBAR | cut -d' ' -f2); W switch board ""      # the bar process restarts: the order is in tmux, not in it
  assert_eq "$(order)" "board-3 board $nb " 'order survives a restart of the bar'
}
test_bar_controls_rename_and_move() {
  t_setup; trap t_teardown EXIT
  W new /tmp "" >/dev/null; W switch board ""
  order() { W list | cut -d'|' -f2 | tr '\n' ' '; }
  at() { W click $(rowof "name|board") $1 ""; bar 30 >/dev/null; }      # a click on the name row of `board`, then the bar as redrawn
  local f=$(bar 30); assert_has "$f" $'⌵ 1 board-1           ✎ ▲ ▼ ✕ ' 'controls on the name row' || return 1
  assert_eq "$(print -r -- "$f" | grep -c '✎')" 1 'only on the board on screen' || return 1
  assert_has "$(<$MT_STATE/bar.map)" '0|ctl|board|22|2' map || return 1
  at 26; assert_eq "$(order)" 'board-2 board ' '▼ moves the board down' || return 1
  at 24; assert_eq "$(order)" 'board board-2 ' '▲ moves it back up' || return 1
  local cmd=$(MT_DRYRUN=1 W click 0 22 "")
  assert_has "$cmd" 'display-popup' '✎ opens the rename box' && assert_has "$cmd" 'BOARD=board ' 'for that board' && assert_has "$cmd" 'rename.py board' || return 1
  assert_has "$(MT_DRYRUN=1 W rename board-2 "")" 'BOARD=board-2 ' 'any board by command' || return 1
  at 5; assert_eq "$(live SIDEBAR | cut -d' ' -f1) $(order)" 'board board board-2 ' 'the rest of the row only shows the board' || return 1
  BOARD=board "$ROOT/name.sh" set board 'Sales outreach'; assert_has "$(bar 30)" '⌵ 1 Sales outreach' 'the name set by the box shows in the bar' || return 1
  W click $(rowof 'name|board-2') 24 ""; assert_eq "$(live SIDEBAR | cut -d' ' -f1)" board-2 'no controls on another board: the click shows it' || return 1
  W switch board ""
  assert_has "$(bar 16)" ' ✎▲▼ ✕' 'packed in a narrow bar' && assert_eq "$(bar 16 | widest)" 16 'nothing overflows' || return 1
  # a single board: rename only
  W close board-2 "" >/dev/null; W close board-2 "" >/dev/null
  f=$(bar 30); assert_has "$f" ' ✎ ' 'rename stays' && assert_not_has "$f" '▲' 'nothing to reorder' && assert_not_has "$f" '✕' 'nor to close'
}
# layout.status_bar false: the time is a line of the bar, right above the usage; the status line of tmux is hidden, its MOVE / RESIZE sign is not
test_time_in_the_bar_and_no_status_line() {
  t_setup; trap t_teardown EXIT
  local f w; setopt extendedglob
  assert_eq "$(tmux show -v -t board status)" 2 'the status line is there' && assert_has "$(tmux show -v -t board status-right)" "Dictate" 'with its button' &&
    assert_not_has "$(bar 30 24)" '───' 'so no time in the bar' || return 1
  "$ROOT/settings.sh" set layout.status_bar false; BOARD=board "$ROOT/style.sh"
  f=$(bar 30 24); w=$(print -r -- "$f" | grep . | tail -1)      # (the usage lines below it are taken out by bar)
  [[ $w == ' '─##' '[0-2][0-9]:[0-5][0-9]' '*' '─## ]] || { print "    time line: [$w]"; return 1; }
  assert_eq "${#w}" 29 'as wide as the bar, a column free on each side' && assert_eq "$(print -r -- "$f" | widest)" 30 width || return 1
  [[ $(bar 16 24 | grep . | tail -1) == ' '─##' '[0-2][0-9]:[0-5][0-9]' '─## ]] || { print "    narrow: only the time"; return 1; }
  assert_eq "$(tmux show -v -t board status)" on 'one row: the edge of the frames' && assert_has "$(tmux show -v -t board 'status-format[0]')" "MOVE" 'mode sign' || return 1
  "$ROOT/settings.sh" set layout.status_bar true; BOARD=board "$ROOT/style.sh"
  assert_eq "$(tmux show -v -t board status)" 2 'back with the setting' && assert_has "$(tmux show -v -t board status-right)" "Dictate" 'as it was'
}
# the icon under the mouse: found where tmux really draws it (seen through a second tmux that shows the board), and lit in the title
test_hover_finds_the_icon_as_drawn() {
  local H=${MT_HOVER_BIN:-$HOME/Library/Application Support/MultitaskTmux/hover}; [[ -x $H ]] || return 0
  t_setup; local o=$TMUX_TMPDIR/outer; trap "tmux -S $o kill-server 2>/dev/null; t_teardown" EXIT
  local a=$(pid_of T1) sb=$(pid_of SIDEBAR) row col k sym n line rows fmt
  env -u TMUX tmux -S $o -f /dev/null new-session -d -x 202 -y 61 "TERM=xterm-256color tmux -S $TMUX attach -t board"; tmux -S $o set -g status off
  tmux select-pane -t $a; till 5 '[[ "$(tmux -S $o capture-pane -p | head -1)" == *✎*✎* ]]' || { print "    the board does not show"; return 1; }
  rows=("${(@f)$(tmux -S $o capture-pane -p)}"); line=$rows[1]; local x=$(tmux display -p -t $a '#{pane_left}') w=$(tmux display -p -t $a '#{pane_width}')
  line=${${(mr:$(( x + w )):)line}}; rows=$line      # up to the right edge of T1
  for sym n in ◉ 3 ✎ 8 − 5 ⇱ 4; do
    k=${line%$sym*}; col=${(m)#k}
    assert_eq "$("$H" hit board $col 0)" "$a-$n" "$sym at column $col" && assert_eq "$("$H" hit board $(( col - 1 )) 0)" "$a-$n" "$sym: the blank before it too" || return 1
  done
  assert_eq "$("$H" hit board $(( x + 4 )) 0)$("$H" hit board $col 3)" "" 'nothing on the name or in the tab' || return 1
  k=${line%Settings*}; assert_eq "$("$H" hit board ${(m)#k} 0)" "$sb-5" 'settings' || return 1
  fmt=$(tmux show -v -t board pane-border-format); tmux set -g @hover "$a-8"
  assert_has "$(tmux display -p -t $a "$fmt")" "#[fg=colour220]#[range=control|8]#[bg=colour240 bold] ✎ " lit && assert_not_has "$(tmux display -p -t $(pid_of T2) "$fmt")" "bg=colour240" 'only that one' && assert_has "$(tmux display -p -t $(pid_of T2) "$fmt")" "#[fg=colour220]#[range=control|8] ✎" 'coloured without the mouse too'
}
