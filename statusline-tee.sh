#!/bin/zsh
# Status line wrapper: saves what Claude Code sends (usage limits, context) for the board dashboard,
# then hands the same input to claude-hud unchanged.
in=$(cat)
S="${MT_STATE:-$HOME/.config/tmux-board/state}"
if [[ -d $S ]]; then
  [[ $in == *'"rate_limits"'* ]] && { print -r -- "$in" > "$S/.usage.tmp" && mv -f "$S/.usage.tmp" "$S/usage.json"; }
  [[ -n $TMUX_PANE ]] && print -r -- "$in" > "$S/${TMUX_PANE#%}.status.json"
fi 2>/dev/null
plugin_dir=$(ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/plugins/cache/claude-hud/claude-hud/*/ 2>/dev/null | awk -F/ '{ print $(NF-1) "\t" $(0) }' | sort -t. -k1,1n -k2,2n -k3,3n -k4,4n | tail -1 | cut -f2-)
if [[ -n $MT_HUD_CMD ]]; then hud=$(print -r -- "$in" | ${=MT_HUD_CMD})   # tests
else hud=$(print -r -- "$in" | "$HOME/.bun/bin/bun" --env-file /dev/null "${plugin_dir}src/index.ts"); fi
# Inside a board, the centre dashboard shows Usage / Weekly once (account-wide): drop them here.
# Context stays: it is per session, so each tab keeps its own.
if [[ -n $TMUX_PANE ]] && [[ $(/opt/homebrew/bin/tmux display -p -t "$TMUX_PANE" '#{session_name}' 2>/dev/null) == board* ]]; then
  print -r -- "$hud" | while IFS= read -r line; do
    plain=$(print -r -- "$line" | sed $'s/\e\[[0-9;]*m//g')
    [[ $plain == (Usage|Weekly)\ * ]] || print -r -- "$line"
  done
else
  print -r -- "$hud"
fi
