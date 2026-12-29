# Install MultitaskTmux (for you, or for the Claude that sets it up)

macOS only. Needs: tmux 3.8+ (floating panes), Python 3 (`/usr/bin/python3`), `jq`. Optional: Claude Code and/or Codex CLI (the tabs run them), `gh` (pull request in the boards bar), Command Line Tools (`xcode-select --install`, for the settings window and the notifier).

## 1. Install (about 5 minutes)
```sh
brew install tmux jq
git clone https://github.com/maleaumb-lab/mx-tmux ~/Developer/MultitaskTmux
cd ~/Developer/MultitaskTmux && ./build-app.sh
cp app/font/MultitaskTmuxMark.ttf ~/Library/Fonts/     # Claude's mascot in the tab titles (without it: ✻)
cp app/font/MultitaskTmuxFaces.ttf ~/Library/Fonts/    # its other faces: it walks, looks around, winks and sometimes whistles while Claude works (without it: it keeps still)
cp app/font/MultitaskTmuxSmall.ttf ~/Library/Fonts/    # the same faces, smaller, for the boards bar (without it: the large ones)
cp app/font/MultitaskTmuxCodex.ttf ~/Library/Fonts/    # the logo of Codex in the tab titles (without it: >_)
cp app/font/MultitaskTmuxSpin.ttf ~/Library/Fonts/     # the same logo turned: it spins while Codex works (without it: it keeps still)
```
`build-app.sh` builds `~/Applications/MultitaskTmux.app` (Desktop alias and Dock icon), links `~/.config/tmux-board` to the clone, and puts `board` and `crmdash` in `/opt/homebrew/bin`. Safe to run again. The scripts expect that `~/.config/tmux-board` link, so do not skip this step or move the clone afterwards.

## 2. Tell Claude Code about the board (state badges: needs input, review, working)
Merge this into `~/.claude/settings.json` (keep what is already there; each event gets one more hook, do not replace existing ones):
```json
{
  "statusLine": {"type": "command", "command": "~/.config/tmux-board/statusline-tee.sh"},
  "hooks": {
    "SessionStart":      [{"hooks": [{"type": "command", "command": "~/.config/tmux-board/state-hook.py SessionStart 2>/dev/null || true"}]}],
    "UserPromptSubmit":  [{"hooks": [{"type": "command", "command": "~/.config/tmux-board/state-hook.py UserPromptSubmit 2>/dev/null || true"}]}],
    "PreToolUse":        [{"hooks": [{"type": "command", "command": "~/.config/tmux-board/state-hook.py PreToolUse 2>/dev/null || true"}]}],
    "PostToolUse":       [{"hooks": [{"type": "command", "command": "~/.config/tmux-board/state-hook.py PostToolUse 2>/dev/null || true"}]}],
    "PermissionRequest": [{"hooks": [{"type": "command", "command": "~/.config/tmux-board/state-hook.py PermissionRequest 2>/dev/null || true"}]}],
    "Notification":      [{"hooks": [{"type": "command", "command": "~/.config/tmux-board/state-hook.py Notification 2>/dev/null || true"}]}],
    "Stop":              [{"hooks": [{"type": "command", "command": "~/.config/tmux-board/state-hook.py Stop 2>/dev/null || true"}]}],
    "SessionEnd":        [{"hooks": [{"type": "command", "command": "~/.config/tmux-board/state-hook.py SessionEnd 2>/dev/null || true"}]}]
  }
}
```
If a `statusLine` already exists, ask the owner before replacing it (`statusline-tee.sh` wraps a status line; read its header first).

**Codex** (the same badges). Add this line to `~/.zshrc`, so that a `codex` typed by hand is connected like one started with ▷, then open a new tab:
```sh
[[ -r ~/.config/tmux-board/shell.zsh ]] && source ~/.config/tmux-board/shell.zsh
```
The first Codex you start on the board says **Hooks need review**: choose **Trust all and continue** (or `/hooks` later). Until then its tab stays on "ready". Codex asks again when the clone moves to another folder.

Optional: `./install-skills.sh` teaches Claude Code and Codex to start each other and to show a file in the viewer.

## 3. Start
Click **MultitaskTmux** (Dock), or run `board` (or `board 6` for 6 terminals). Close Terminal, reopen it with `board`: everything keeps running while detached (`Ctrl-b d`).

## 4. Make the dashboard yours: the 3 panels
The box above the centre (grid) or the right column (banner) shows up to 3 **panels**: a title plus any shell command, its output is displayed.
```sh
python3 ~/Developer/MultitaskTmux/panels.py --init     # writes ~/.config/multitasktmux/panels.json
```
Edit that file (outside the repo, `git pull` never resets it). Example:
```json
{"panels": [
  {"title": "My tasks", "cmd": "cat ~/tasks.txt | head -8", "refresh": 10},
  {"title": "Deploys",  "cmd": "gh run list -L 3"},
  {"title": "Revenue",  "cmd": "~/bin/revenue.sh", "compact_cmd": "~/bin/revenue.sh --short", "refresh": 300}
]}
```
Each command runs with `zsh -c`, gets `MT_COLS`, `MT_LINES` (room left, `0` = no limit) and `MT_COMPACT` (`1` in the banner) in its environment, and should print less when the room is small. Check it with `python3 panels.py --check`; the box refreshes within 15 s. Full options: README, section "Panels".
Colours, alerts, layout, default tab type (Claude / Codex / shell): click **⚙ Settings** in the dashboard.

## 5. Check it works
```sh
cd ~/Developer/MultitaskTmux && tests/run.sh test_panels     # panels, 8 tests, no board needed
tests/run.sh --fast                                           # most of it, on an isolated tmux server (1 to 2 min); without --fast: everything
```
Run only one test suite at a time. The tests never touch a running board.
