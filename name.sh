#!/bin/zsh
# name.sh get <pane|board>            current name (tab: @name, board: @task_name)
# name.sh set <pane|board> <name...>  set (empty clears); stored literally, never run or format-expanded
# name.sh suggest <pane|board>        ask Haiku for a 2-4 word name from the Claude conversation(s)
export PATH=/opt/homebrew/bin:/usr/bin:/bin
R=${0:A:h}; ST=${MT_STATE:-$HOME/.config/tmux-board/state}
S=${BOARD:-$(tmux display -p "#{session_name}" 2>/dev/null)}; S=${S:-board}
what=$2
can_suggest() {
  [[ $1 == board || $(tmux display -p -t "$1" '#{?#{||:#{m/r:^(codex|perplexity|gemini|mistral|grok|ollama|deepseek|jev)$,#{@llm}},#{==:#{pane_current_command},codex}},other,}') != other ]]   # only Claude leaves a transcript to name from
}
case $1 in
  get)
    if [[ $what == board ]]; then tmux show -v -t $S @task_name 2>/dev/null; else tmux show -p -v -t $what @name 2>/dev/null; fi; true ;;
  set)
    shift 2; local n="$*"; n=${n//$'\n'/ }; n=${n:0:40}
    n=${n//\#\[/# [}                       # no tmux style markup from a name (it would restyle the bar)
    [[ $n == *\; ]] && n="${n%;}\\;"     # a trailing ; is a command separator for tmux: escape it
    if [[ $what == board ]]; then
      if [[ -n $n ]]; then tmux set -t $S @task_name "$n"; else tmux set -u -t $S @task_name; fi
    else
      if [[ -n $n ]]; then tmux set -p -t $what @name "$n"; else tmux set -p -u -t $what @name; fi
    fi
    rc=$?; ( "$R/ws.sh" wake </dev/null >/dev/null 2>&1 & ); exit $rc ;;      # the boards bar shows it at once
  can-suggest)
    can_suggest "$what" ;;
  suggest)
    can_suggest "$what" || exit 3
    tp() { jq -r '.transcript_path // empty' "$ST/${1#%}.status.json" 2>/dev/null; }
    local -a srcs=(); local p lab t
    if [[ $what == board ]]; then
      for p in ${(f)"$(tmux list-panes -s -t $S -f '#{==:#{pane_floating_flag},0}' -F '#{pane_id}')"}; do
        can_suggest "$p" || continue
        t=$(tp $p); [[ -f $t ]] || continue
        lab=$(tmux display -p -t $p '#{@label}#{?#{@name}, (#{@name}),}'); srcs+=("$lab=$t")
      done
    else
      t=$(tp $what); [[ -f $t ]] && srcs+=("$t")
    fi
    (( $#srcs )) || { print "No Claude conversation in this tab yet"; exit 3; }
    tmp=$(mktemp -d); trap 'rm -rf $tmp' EXIT
    /usr/bin/python3 -I "$R/name_prompt.py" prompt "${srcs[@]}" > $tmp/prompt.txt || { print "No Claude conversation in this tab yet"; exit 3; }
    # Haiku in an empty folder, no tools, no MCP; outside any tab so board hooks don't record it
    local -a cmd
    if [[ -n $MT_CLAUDE_CMD ]]; then cmd=(${=MT_CLAUDE_CMD})
    else cmd=($HOME/.local/bin/claude -p --model haiku --tools "" --strict-mcp-config --no-session-persistence); fi
    out=$(cd $tmp && env -u TMUX_PANE "${cmd[@]}" < $tmp/prompt.txt 2>/dev/null)
    name=$(print -r -- "$out" | /usr/bin/python3 -I "$R/name_prompt.py" clean)
    [[ -n $name ]] || { print "Claude did not answer · type a name instead"; exit 4; }
    print -r -- "$name" ;;
  *) print -u2 "usage: name.sh get|set|suggest <pane|board> [name]"; exit 2 ;;
esac
