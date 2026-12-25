#!/bin/zsh
# llm.sh start <pane> [claude|codex|perplexity|gemini|shell] (omitted: use the default)
# llm.sh bin <claude|codex|perplexity|gemini> full path of that CLI (also used by agent.py); Perplexity is our own pplx.py
D=${0:A:h}

binary() {
  if [[ $1 == claude ]]; then
    local candidate=${MT_CLAUDE_BIN:-$HOME/.local/bin/claude}
    if [[ -x $candidate ]]; then print -r -- "$candidate"; else whence -p claude; fi
  elif [[ $1 == perplexity ]]; then print -r -- "$D/pplx.py"
  elif [[ $1 == gemini ]]; then whence -p ${MT_GEMINI_BIN:-gemini}   # Google's own CLI, when it is installed
  else
    local candidate=${MT_CODEX_BIN:-/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex}
    if [[ -n $MT_CODEX_BIN && -x $candidate ]]; then print -r -- "$candidate"
    elif whence -p codex; then return
    elif [[ -x $candidate ]]; then print -r -- "$candidate"
    elif [[ -x /Applications/Codex.app/Contents/Resources/codex ]]; then
      print -r -- /Applications/Codex.app/Contents/Resources/codex
    else
      return 1
    fi
  fi
}

start() {
  local pane=$1 llm=$2 label cmd placeholder launch bin
  [[ $pane == '%'[0-9]## ]] || return 2
  if [[ -z $llm ]]; then
    llm=$("$D/settings.sh" get llm.default) || return
    [[ $llm == (claude|codex|perplexity) ]] || llm=shell
  fi
  tmux wait-for -L "mt-launch-$pane" || return
  {
    IFS='|' read -r label cmd placeholder launch <<< "$(tmux display -p -t "$pane" '#{@label}|#{pane_current_command}|#{@view_of}|#{@llm_run}')"
    if [[ -z $label || $label == DASHBOARD || -n $placeholder || -n $launch || $cmd != (zsh|bash|fish|sh) ]]; then
      tmux display-message "Open a shell prompt in this tab first"
      return 1
    fi
    case $llm in
      shell) tmux set -p -t "$pane" @llm shell; return ;;
      claude|codex|perplexity|gemini) ;;
      *) return 2 ;;
    esac
    bin=$(binary "$llm")
    if [[ $bin != /* || ! -x $bin ]]; then
      tmux display-message "$llm executable not found"
      return 1
    fi
    launch=$(uuidgen) || return
    tmux set -p -t "$pane" @llm_run "$launch" || return
    local command="${(q)D}/llm.sh run ${(q)llm} ${(q)launch} ${(q)bin}"
    if ! tmux send-keys -t "$pane" C-u \; send-keys -l -t "$pane" "$command" \; send-keys -t "$pane" Enter; then
      tmux set -pu -t "$pane" @llm_run
      return 1
    fi
    tmux select-pane -t "$pane"
  } always {
    tmux wait-for -U "mt-launch-$pane"
  }
}

run_llm() {
  local llm=$1 launch=$2 bin=$3 pane=$TMUX_PANE
  [[ -n $pane && -n $launch && $(tmux show -pv -t "$pane" @llm_run 2>/dev/null) == $launch ]] || return 1
  local -a args=()
  local st=${MT_STATE:-$HOME/.config/tmux-board/state}
  export MT_LLM_RUN=$launch
  {
    tmux set -p -t "$pane" @llm "$llm"
    "$D/alerts.sh" apply "$pane" >/dev/null 2>&1 &!   # the tab takes its model's look at once
    if [[ $llm == codex ]]; then
      local event handler
      handler=$(printf '%s' "/usr/bin/python3 -I ${(q)D}/codex-hook.py" | jq -Rs .) || return
      args+=(--no-daemon)
      for event in SessionStart UserPromptSubmit PreToolUse PostToolUse PermissionRequest Stop Interrupt SessionEnd; do
        args+=(-c "hooks.$event=[{hooks=[{type=\"command\",command=$handler,timeout=3}]}]")
      done
      # The CLI queues SessionStart until the first prompt in a fresh tab.
      print -r -- '{"hook_event_name":"SessionStart"}' | "$D/codex-hook.py"
    fi
    [[ $llm == perplexity ]] && trap : INT   # Ctrl-C stops the answer (pplx.py), not this script around it
    "$bin" "${args[@]}"
  } always {
    if [[ $(tmux show -pv -t "$pane" @llm_run 2>/dev/null) == $launch ]]; then
      rm -f "$st/${pane#%}" "$st/${pane#%}.status.json" "$st/${pane#%}.produced"
      tmux set -pu -t "$pane" @state \; set -pu -t "$pane" @ack \; set -p -t "$pane" @llm shell \; set -pu -t "$pane" @codex_session \; set -pu -t "$pane" @llm_run
      "$D/alerts.sh" apply "$pane"
    fi
  }
}

setopt extendedglob
case $1 in
  start) start "$2" "$3" ;;
  run) run_llm "$2" "$3" "$4" ;;
  bin) binary "$2" ;;
  *) print -u2 'usage: llm.sh start <pane> [claude|codex|perplexity|gemini|shell]'; exit 2 ;;
esac
