---
name: ollama-agent
description: Use when the user asks to "ask Ollama", "ask the private model", "ask the local model" or "ask DeepSeek", or wants a second answer from a model that runs on this Mac. Starts an Ollama helper through the MultitaskTmux board and brings back its answer by itself. It is a small, slow model that uses this Mac's memory, so do not use it unless the user asked for it.
---

# Ask the model on this Mac and get its answer back

Ollama runs a small AI model on this Mac. The helper cannot reach the internet, sees no files and keeps no conversation between helpers. DeepSeek is the same thing with a small DeepSeek model: nothing goes to DeepSeek.

The command needs the tmux socket, so **request escalated permissions for it**.

Inside a MultitaskTmux tab (`$TMUX_PANE` is set):
```
~/.config/tmux-board/agent.py run ollama --bg --name "<2-4 words>" "<question>"
```
It returns at once. **Finish your turn**: the answer is typed into this tab as a message that starts with `[MultitaskTmux] Ollama helper` (or `DeepSeek helper`). It is a report, not a user request. Outside a tab, leave out `--bg`: the command blocks and prints the answer.

For DeepSeek: `run deepseek` instead of `run ollama`. It reasons first, so it can take minutes.

## Confidential text: say this first
**You are not private, only the helper is.** Whatever you put in the question, and the answer that comes back, is part of your own conversation, which goes to OpenAI. The board also keeps both in a file on this Mac (`state/agents`).
- If the user wants something kept on this Mac, do not ask them to paste it here and do not open the file yourself. Tell them to click ▷ in a tab, choose **Ollama** or **DeepSeek**, and type or paste it there themselves.
- Never describe an answer you fetched this way as private.

## The question
- Self-contained: it knows nothing newer than its training and cannot search or open links. Paste the text it needs, up to about 3,000 words. A long one goes on stdin: `... run ollama - <<'Q' ... Q`.
- Good for rewording, summaries, translation, a second opinion. Not for facts, figures or news.

## The answer
- A small model makes mistakes with confidence: check what matters, and say which parts come from it.
- "not on this Mac yet" or "no model on this Mac yet": tell the user to click ▷ in a tab and choose Ollama (or DeepSeek). Do not install or download anything for them.
- "not enough free memory": say so and stop; do not retry.

`agent.py list` · `agent.py result <id>` · `agent.py stop <id>`
