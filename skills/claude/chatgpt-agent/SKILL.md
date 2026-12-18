---
name: chatgpt-agent
description: Use when the user asks to hand a task to ChatGPT / Codex / "the other model", to "deploy a ChatGPT agent", or wants a second opinion or parallel work from ChatGPT. Starts a ChatGPT (Codex CLI) helper through the MultitaskTmux board and brings its answer back to you automatically.
---

# Hand a task to ChatGPT (Codex) and get its answer back

One command starts the helper, waits, and prints its final answer:

```
~/.config/tmux-board/agent.py run codex --dir "<folder to work in>" --name "<2-4 words>" "<brief>"
```

## How to call it
1. Run it with the Bash tool and **`run_in_background: true`**. You are woken up with the answer when the helper ends. Do not poll, do not sleep, do not start a second copy; keep working or end your turn.
2. A long brief goes on stdin: `agent.py run codex --dir "<folder>" - <<'BRIEF' ... BRIEF`.
3. When the answer arrives, read it critically (the helper can be wrong), then use it or report it. Say which parts come from ChatGPT.

## Writing the brief
The helper starts with no context and nobody to ask. Give it: the goal, the folder and files to read, what is already decided or ruled out, what "done" looks like, and what to return. Put every closing step the user asked for in the brief (notify, start another agent, deploy, write a file): the helper is told to follow them all and to name any step it could not do.

## Options
- `--mode auto` (default): the helper acts alone; risky actions go through ChatGPT's own automatic review. `--mode read`: read-only (reviews, second opinions). `--mode full`: no checks at all, only when the user asked for it in so many words.
- `--notify`: macOS notification at the end. `--timeout MIN` (default 60).
- Several helpers: one background command per helper; they run in parallel.

## Follow-up
`agent.py list` (last 24 h) · `agent.py result <id>` · `agent.py stop <id>` · watch one live: `tmux attach -t agent-<id>`. Everything is kept in `~/.config/tmux-board/state/agents/<id>/` (brief.md, result.md, log).

## Never
- Paste secrets or credentials into a brief.
- Tell the user the helper did something its answer does not show.
