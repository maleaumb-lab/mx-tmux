#!/bin/zsh
# Installs the board's skills: Claude Code learns to start a ChatGPT helper, Codex learns to start a Claude helper,
# and both learn to ask Perplexity and Antigravity and to show a file in the viewer (view.py).
# Copies (not links) so each CLI reads a plain folder; re-run after editing skills/.
D=${0:A:h}
install() {  # install <source dir> <target dir>
  mkdir -p "$2" && cp "$1/SKILL.md" "$2/SKILL.md" && print "installed $2"
}
install "$D/skills/claude/chatgpt-agent" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/chatgpt-agent"
install "$D/skills/codex/claude-agent" "${CODEX_HOME:-$HOME/.codex}/skills/claude-agent"
install "$D/skills/claude/show-file" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/show-file"
install "$D/skills/codex/show-file" "${CODEX_HOME:-$HOME/.codex}/skills/show-file"
install "$D/skills/claude/perplexity-agent" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/perplexity-agent"
install "$D/skills/codex/perplexity-agent" "${CODEX_HOME:-$HOME/.codex}/skills/perplexity-agent"
install "$D/skills/claude/antigravity-agent" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/antigravity-agent"
install "$D/skills/codex/antigravity-agent" "${CODEX_HOME:-$HOME/.codex}/skills/antigravity-agent"
