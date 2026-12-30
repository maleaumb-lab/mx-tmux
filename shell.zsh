# For ~/.zshrc:  source ~/.config/tmux-board/shell.zsh
# A Codex typed by hand in a tab of the board shows its status there, as one started by ▷ does (llm.sh typed). Without this its hooks
# are not connected: they cannot go in Codex's own settings, because it runs them in a server shared by every tab, which does not know the tab.
if [[ -n $TMUX && -x ${${(%):-%x}:A:h}/llm.sh ]]; then
  MT_LLM_SH=${${(%):-%x}:A:h}/llm.sh
  codex() { "$MT_LLM_SH" typed codex "$@"; }
fi
