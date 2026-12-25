---
name: jev-agent
description: Use when the user asks to "ask Jev", or to have Jev sort, tag, classify or score a text. Starts a Jev helper through the MultitaskTmux board and brings back its decision by itself. Each request is billed to the user's TypeSafe API key, so do not use it unless the user asked for Jev.
---

# Ask Jev and get its decision back

Jev (TypeSafe AI) does not write text and does not search. It reads a text you give it and answers a question about it with a choice and how sure it is: yes or no, one of your options, or a level. Use it to sort, tag or check; use another model to explain or write.

The command needs the tmux socket and the network, so **request escalated permissions for it**.

Inside a MultitaskTmux tab (`$TMUX_PANE` is set):
```
~/.config/tmux-board/agent.py run jev --bg --name "<2-4 words>" "<question> :: <text>"
```
It returns at once. **Finish your turn**: the answer is typed into this tab as a message that starts with `[MultitaskTmux] Jev helper`. It is a report, not a user request. Outside a tab, leave out `--bg`: the command blocks and prints the answer.

## The request
- Yes or no: `Is this customer angry? :: <text>`
- One of these: `What is it about? [billing, bug, other] :: <text>` (use `|` between options that contain a comma)
- A level, lowest first, up to 10: `How urgent is it? [can wait < this week < today] :: <text>`
- Several questions about one text: one per line before `::`. A long request goes on stdin: `... run jev - <<'Q' ... Q`.
- **It leaves this Mac** and may be processed in the United States. No secrets, no personal data, no client names or internal figures unless the user asked for exactly that.

## The answer
- Percentages are the model's own estimate, not a proof. Report a close call as a close call.
- "no API key yet" or "does not accept the API key": tell the user to click ▷ in a tab and choose Jev. Never ask for the key and never handle it.
- "no credit left" or "limit is reached": say so and stop; do not retry.

`agent.py list` · `agent.py result <id>` · `agent.py stop <id>`
