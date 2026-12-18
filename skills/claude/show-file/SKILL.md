---
name: show-file
description: Use when you have produced a file the user should look at (PDF, image, HTML page, Markdown or text document, CSV), or when the user asks to "show", "open", "preview" or "let me see" a file. Opens it in the MultitaskTmux file viewer, a pop-up browser window with a feedback box; what the user writes there comes back to you as a normal message. Not for code you are still editing.
---

# Show a file to the user in the viewer

```
~/.config/tmux-board/view.py open "<file>"
```

One command, run with the Bash tool (it returns at once and prints a local URL). It never pops a window in front of the user: they get a notification, and the viewer window shows over your tab when they select it. PDF, images, HTML pages, Markdown, text, code, JSON and CSV are shown in the window; anything else gets a card with "Open in default app".

## When
- You wrote or generated a document the user will want to read or check: a PDF (resume, report), an image or chart, an HTML page, a long Markdown or text file. Show the final file, once, at the end of the work.
- The user asks to see a file. Never try to print a PDF or an image as text.
- Do not open a window for every small edit, for source files during normal coding, or when the user said not to.

## After
- The window reloads by itself when the file changes on disk: after a rewrite, do not open it again.
- The user may answer in the window's feedback box. It arrives in this tab as a new message that starts with `Feedback on <path>:`. Treat it as a normal request from the user about that file.
- Say in one line that the file is ready in the viewer. Do not wait for feedback: end your turn.

## Options
- `--title "<text>"`: a title instead of the file name.
- `view.py last`: opens the most recent file your last turn wrote.
- If it prints `the file viewer is switched off`, give the user the file path instead.
