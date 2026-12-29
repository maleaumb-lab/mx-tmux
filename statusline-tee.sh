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
elif [[ -x $HOME/.bun/bin/bun ]]; then hud=$(print -r -- "$in" | "$HOME/.bun/bin/bun" --env-file /dev/null "${plugin_dir}src/index.ts")
else hud=$(print -r -- "$in" | /opt/homebrew/bin/node "${plugin_dir}dist/index.js"); fi   # no bun: the plugin's built copy
print -r -- "$hud"      # the same lines in every tab, so that their input boxes line up
