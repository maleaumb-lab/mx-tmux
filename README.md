# MX Tmux: a tmux dashboard for Claude Code and Codex on macOS

Run several Claude Code and Codex sessions side by side in tmux, and see which one needs your input. Free and open source (MIT).

[![MX Tmux: Claude Code, Perplexity and Codex side by side in tmux, above a dashboard](docs/mx-tmux-board.png)](https://youtu.be/k2gadxaTK1k)

**[▶ Watch the one-minute film on YouTube](https://youtu.be/k2gadxaTK1k)** · **[Install guide](INSTALL.md)** · [Web page](https://bybeyond.fr/en/apps/mx-tmux) ([français](https://bybeyond.fr/fr/apps/mx-tmux))

The picture shows the **Banner** layout, with the dashboard at the bottom: click **Settings** on the dashboard, then **Layout**.

- **Needs input / ready for review**: each tab gets a red or blue badge, the dashboard counts them, and a Mac notification tells you when you are elsewhere.
- **Claude Code and Codex call each other**: run `./install-skills.sh` once, and one can hand a task to the other. The answer comes back to the tab that asked.
- **Allow once**: approve a Claude Code or Codex permission from the bar, without looking for the tab.
- **Nine AIs or a plain shell** in any tab: Claude Code, Codex, Gemini, Perplexity, Mistral, Grok, Ollama, DeepSeek and Jev. Up to 8 terminals per board, one board per project.
- **Three panels** show the output of any command: deploys, to-do list, tickets.

The app installs under the name **MultitaskTmux**.

**Made by [B&Y Beyond](https://bybeyond.fr/en).** We help small and medium-sized companies win clients and save time: process automation and custom software on one side, market intelligence on the other (SEO and Google Ads audits, visibility in AI assistants, competitor monitoring). See [our automations](https://bybeyond.fr/en/automatisations).

## The board

```
3x3 grid, the centre cell is the dashboard
 4 terminals          8 terminals
 T1 | T2 | T3         T1 | T2 | T3
 T1 |DASH| T3         T5 |DASH| T7
 T1 | T4 | T3         T6 | T4 | T8
```

## Use
- Click **MultitaskTmux** (Dock or Desktop): pulls this repo and opens the board in **one** Terminal window. If a window already shows a board, Terminal just comes to the front.
- `board [4-8]`, `board add`, `board rm [-f]` from any terminal. Plain `board` opens the board that is on screen (or `board` if none); `BOARD=board-3 board` picks one. `board add` / `board rm` typed in a tab act on that tab's board, elsewhere on the board on screen.

## Boards bar (left)
```
⌵ 1 Sales outreach    ✎ ▲ ▼ ✕   the board on screen: in colour, bold; its number (Ctrl-b 1..9); ⌵ folds a board to its name, > opens it (board-1, board-2 ... without a name); ✎ rename, ▲ ▼ move, ✕ close
  ▟█▙ T1 Audit  ○ working        one row per tab: Claude's mascot, the logo of the other AIs, $ shell; label; its name (✎), else its folder; status
  >_  T3        ○ input
  $   T4        ○ shell

  ── minimized ─────────────
  ▟█▙ Import    ○ review   ↗     click ↗: back on the board, as the last tab
   git: main ●3 ↑2 ↓1 +1         branch, changed files, ahead / behind, other repositories, pull request

⌵ 2 CRM dev                 ✕
  ▟█▙ T1        ○ review

 + New board

 usage limits, CPU, GPU, battery (at the bottom, only while the dashboard is hidden)
```
- **⚙ Settings** is in the title of the bar.
- **Status line** under the tabs: key hints, 🎙 Dictate, board name, time. `settings.sh set layout.status_bar false` + `settings.sh apply` hides it; the time is then in the bar, and MOVE / RESIZE still shows in the thin row below the tabs.
- **Dashboard hidden**: `settings.sh height 0` (or `Ctrl-b G` > Layout). In the banner layout the tabs then use the whole height; the dashboard goes on in a background window (usage, labels, alerts) and draws nothing. `settings.sh height 4` (or 10 / 12 / 14) brings it back. Not in the bar: your panels (`Ctrl-b C` shows them), helper rows, and the show / hide button of a hand-over note.
- **Status of a tab**: `○ working` · `○ input` (needs you) · `○ review` (finished, not seen yet) · `○ ready` · `○ shell` · `○ idle 2d` (nothing for more than 24 h). Minimized tabs are in their own section below. **Click a tab's row** to go to that tab.
- **Too many rows for the window**: rows fold in steps: blank lines, git lines, the tabs of the other boards (a line of counts instead), usage, and last the tabs of the board on screen.
- Every board is a tmux session (`board`, `board-2`, …). **Click a board** (or `Ctrl-b 1..9`) to show it; `Ctrl-b s` and `Ctrl-b (` `)` work too. **+ New board** creates the next one in the background and shows it. **✕** closes a board: two clicks (red `✕ Close?` for 3 s), a question first if something still runs in one of its tabs; the last board has no ✕.
- **Order and name**: on the board on screen, **▲ ▼** move it one place up or down and **✎** opens the rename box for its name (packed as `✎▲▼` in a bar below 20 columns). The order is kept in tmux (`@order` on each board), drives the numbers, `Ctrl-b 1..9` and `ws.sh list`; a new board goes last; session names (`board`, `board-2`…) never change. `ws.sh move <board> up|down`, `ws.sh rename <board>` do the same from a terminal.
- **Git line**: for the repository of the board's most recently used tab: branch (`@abc1234` when detached), `●n` changed files (`●?` when the repository is too slow to count), `↑n ↓n` against the upstream from local refs (never a fetch), `+n` other repositories among its tabs, `#12✓` / `#12✗` / `#12●` the open pull request and its checks (only with `gh` installed and logged in, on a GitHub remote). No repository: no line. Git never runs in the bar itself: `gitbar.py` refreshes `state/git.<board>` in the background, at most every 30 s per repository (2 min for a slow one, 5 min for the pull request), right after a switch, every call with a timeout.
- **What a waiting tab wants** is not in the bar: read it in the tab (click its row), in the Mac notification (with its Allow once / Run button), or on the dashboard when it is shown.
- **Title bar of a tab**: its label (T1, T2 ...) and the name you gave it, folder, and ✋ after its face when it needs input. A tab that needs you blinks for 10 s, then stays blue (review) until you click into it, or red (input) until you answer; in the tab you are in, red is the title row only. A click on ✋ clears a question that needs no answer. Every other status is only in the bar.
- **One dashboard, one CRM box, one bar** per tmux server, whatever the number of boards: on every switch the three live panes move into the slots of the board you look at (`swap-pane`, nothing restarts). The other boards keep a placeholder in each slot that costs nothing and says where the live pane is. With two Terminal windows on two boards, the live panes follow the most recent switch; click the bar of the other window to bring them there.
- Alerts: with **fill** on, the board's two rows get the same tint as its tabs; **blink** is only for the frame of the tab, the bar keeps still. Input wins over review.
- The bar keeps its width (30 columns; `Ctrl-b G` > Layout > Boards bar, or `settings.sh sidebar <16..40>`) when the window changes, in grid and in banner. It never closes, never moves, and is no drag target; the mouse wheel does nothing over it or over a placeholder (no copy-mode). When the window is resized the three grid columns share the change in their proportions.
- **Panels box** (was the CRM box; see "Panels" below): lives in the top-centre cell (T2) of the board on screen in grid. Banner boards have no CRM cell (their dashboard already shows the compact CRM); the live box then waits in a hidden session (`mt-park`) and comes back with the grid. Press `q` in the box (or close its tab) and it is a normal tab from then on, on every board; it is not started again by itself.
- **Idle time**: a tab in review, ready, or a plain shell that has not moved for more than 24 h shows `idle 1d 3h` on the dashboard instead of `✔ seen 27h` / `○ ready` / `○ shell`.
- `ws.sh switch <board> | new [dir] | close <board> | list | adopt` from a terminal. `ws.sh adopt` (run by `board` too) converts boards created before the bar existed: it adds the column, keeps one dashboard and one CRM box, replaces the others by placeholders. No terminal is closed or restarted; running it twice changes nothing. Only a CRM box that `board` started is taken over: a tab where you typed `crmdash -w` yourself stays a normal tab. A zoomed tab is unzoomed.
- `Ctrl-b C` (Shift-C): panels box pop-up. `crmdash` / `crmdash -w` outside tmux.
- **Title bar icons** (click): `+` add a terminal on that side, in the cell next to the centre row (max 8; from the middle column it goes to the side with fewer) · `−` minimize: the tab leaves the grid (same rule as `✕`: the minimum grid stays) and keeps running in the hidden session `mt-min`; the boards bar lists it in a section **minimized** under its board, by name (its folder without one), with its face and status; a click on its `↗` (only there) puts it back as the **last** tab and shows that board; a notification of a minimized tab restores it too; closing a board closes its minimized tabs · `◉` pop-out (or `Ctrl-b v`): the real session floats over the board at ~92% size so Claude redraws wide tables and diagrams; a placeholder holds its cell; click `◉` again to put it back · `✕` close (asks first if something runs; the middle column and single side columns cannot close). **Moving a tab**: `⌃⌄`, drag its title onto another tab, or `Ctrl-b m` and the arrows. **Hover**: every icon has its colour; the one under the mouse gets a lighter box. tmux cannot see the mouse move, a small helper does (`app/hover/build.sh`; it reads only the position of the pointer, needs no permission, and ends with the boards bar); without it there is no hover.
- Floating panes (`Ctrl-b *`, tmux 3.8) are ignored by the grid; their title bar shows `◉` and `✕` (no `+`, no `−`).
- **Tab buttons** (title bar, in this order): `◉` pop-out · `⌃⌄` move up/down · `▷` start · `✎` rename · `+` new tab · `−` minimize · `⇱` open as a new board · `✕` close. **⇱ and ✕ need two clicks**: the first shows a "⇱ New board?" / "✕ Close?" label for 3 s, a second click confirms (closing can't be undone). The dashboard shows a legend of the buttons (tmux can't show hover tooltips).
- **✎ Rename**: a small box opens; type a name and Enter (Esc cancels). **✳** in the box (click or Tab) asks Claude Haiku for a 2-4 word name from that tab's Claude conversation and applies it (one small Haiku call per click; nothing runs on its own). The dashboard's `✎ Rename` names the whole board (shown in the header, status bar and Terminal window title).
- **Drag and drop**: grab a tab by its title row (title and the line next to it), release on another tab: they swap. The dashboard never moves. Drags on other borders still resize.
- **Right-click a name** to rename it: a tab's title bar, a board in the boards bar, or the board's name in the dashboard's title bar and at the right end of the status bar. It opens the same box as ✎. Right-click inside a tab still opens its hand-over note.
- `Ctrl-b m` **move mode**: arrows swap the active terminal with its neighbour (content and Claude session move, labels T1..T8 stay positions). `Esc` ends.
- `Ctrl-b r` **resize mode**: arrows grow/shrink the active terminal by 3. `Esc` ends.
- The **dashboard is locked**: any resize (keys or mouse drag) that would move or resize it is reverted (`lock.sh`). With 4 terminals every border touches the centre column, so only the side columns' stacked panes (5+ terminals) can be resized; `Ctrl-b z` zoom always works.
- `Ctrl-b z` zoom a pane, `Ctrl-b d` detach (everything keeps running).

## Panels (the 3 configurable boxes)
The centre-top box (and the banner's third column) shows up to **3 panels**. Each panel is a title and any shell command: link it to whatever private workflow you want (a CRM, a to-do list, a deploy status, a script of yours). 
- **Start**: `python3 panels.py --init` writes `~/.config/multitasktmux/panels.json` (outside the repo, `git pull` never resets it) with three demo panels (clock, disk, battery). Edit it; the box follows within 15 s. `python3 panels.py --check` says what is wrong with the file.
```json
{"panels": [
  {"title": "Outreach", "cmd": "cd ~/work && ./status.sh", "compact_cmd": "cd ~/work && ./status.sh --short",
   "refresh": 60, "timeout": 15},
  {"title": "Deploys",  "cmd": "gh run list -L 3"},
  {"title": "Todo",     "cmd": "head -5 ~/todo.txt", "refresh": 10}
]}
```
- `cmd` runs with `zsh -c`; its output is shown (ANSI colours are fine). `refresh` = seconds between two runs (5-3600, default 60; the output is cached in between), `timeout` = seconds (1-120, default 15), `compact_cmd` = what the small banner box runs instead of `cmd`.
- The command's environment has `MT_COLS`, `MT_LINES` (the room left for it, `0` = no limit), `MT_COMPACT` (`1` in the banner) and `MT_PANEL` (1..3): print less when the room is small.
- Room is shared: a short panel keeps what it needs, longer ones are cut with `…`. A failing or slow command shows a red `⚠` line, the others keep working. A fourth panel is ignored and the box says so.
- No file yet: the box tells you how to start.
- Claude is not involved: only the commands you wrote run.

## Settings (⚙ in the dashboard's title bar)
Click **⚙ Settings** (or `Ctrl-b S`) to open the **MultitaskTmux Settings** window: sidebar Colours · Alerts · Notifications · Layout · Sessions · App icon, with a live mock tab that previews every choice (hover a swatch to preview, click to apply; alerts animate; icons show the real images). The old text menu is on `Ctrl-b G`. The window is a thin SwiftUI front-end (`app/settings/`, built by `app/settings/build.sh` with the Command Line Tools) that only calls the scripts; every choice applies at once to every board and is saved in `~/.config/multitasktmux/settings.json` (outside the repo, so `git pull` never resets it; defaults in `defaults.json`).
- **Colours**: highlight, focused/other title text, input / review / working badges. 12 swatches or **Custom…** (`colourN`, `#rrggbb` or a colour name).
- **Action alerts**: on/off; presets All / Badge only (default) / None; per state (input, review): badge, fill (tinted background), outline, blink. Clicking into a tab acknowledges it: fill/outline/blink stop; a review's badge also disappears ("✔ seen" on the dashboard) until Claude produces something new; an input keeps its badge until answered.
- **Layout**: Grid (dashboard in the centre, 4-8 terminals) or Banner (up to 3 terminal columns, stackable, dashboard full width at the bottom: usage | control board | your panels). Banner height 0 (hidden) / 4 (slim: one line, for when you have no panels) / 10 / 12 / 14 rows; `settings.sh height <n>`. Switching never kills or restarts a terminal.
- **Sessions** lets you choose Claude Code, Codex, or Shell as the default for new terminal tabs.
- **App icon**: Current or options 1-10 (default 10), installed on the app, Dock and Desktop alias.
- **Reset to defaults**.

## Actions: allow a permission, run the git command that is left
- **✓ allow** (dashboard row, button of the notification): approves the permission prompt a tab waits on, **once**. It types `1` in Claude Code ("1. Yes") or `y` in Codex ("Yes, proceed"); never an "always allow" choice. One click, but only while the tab is verifiably still on that prompt: same line id as drawn, `@state` = input with note permission, not in copy mode, the prompt on screen with the cursor on its first option and showing the same command. Otherwise nothing is typed and the status line says why. Plan approvals, questions and MCP dialogs have no button.
- **▶ run**: when a finished answer asks for nothing but **one git command** (typically "run `git push`" / `! git push`), the line shows that command and one click types `! <command>` + Enter into that tab (`!<command>` in Codex). With **`actions.auto_git` on (default)** it is typed by itself, once per answer, and a notification says `ran: git push origin main`; the same command is never typed by itself twice in a tab within 10 minutes (it stays one click away). Permission prompts are never approved by themselves.
- **What counts**: a single command starting with `git `, taken verbatim from a code span, a code block or a `! git ...` line of the final message; no other git command in the message, no question, no further step. Allowed: `push`, `pull`, `fetch`, `commit -m`, `add`, `merge --ff-only`, `tag`, `stash` (push / pop / apply), `checkout` / `switch` of a branch, each with a short list of harmless options. Never: `--force`, `-f`, `--force-with-lease`, `reset`, `clean`, `branch -D`, `rebase`, `--amend`, `--no-verify`, a URL or path instead of a remote name, `git -c` / `-C`, shell syntax (`;` `&&` `|` backticks `$(` redirections), more than one line. When in doubt: the plain line, nothing to apply.
- The text comes from a model, so it is treated as untrusted: checked when the answer arrives **and again right before typing** (plus: the tab's folder is a repository, the remote / branch named exists, the input line is empty), sent with `tmux send-keys -l` (literal), never through a shell.
- Every attempt (applied or refused, with the reason) goes to `state/actions.log`: time, pane, tab, action, result, command.
- Switch off: `Ctrl-b G` > Actions and git (buttons, automatic git, git line, pull request), or `settings.sh set actions.auto_git false`, `actions.enabled`, `git.enabled`, `git.pr`.

## Mac notifications
When a tab's state **changes** to *needs input* or *review*, `mt_state.put()` starts `notify.py` in the background (the hook never waits for it; helpers started by `agent.py`, which have `MT_AGENT` set, never notify). A notification is sent only when you are **not looking at that tab**: Terminal is not the frontmost app (`lsappinfo`), or the board has no attached client, or the tab is not the active pane of its window. The boards bar, the dashboard, the CRM box and placeholders never notify.
- Title `MultitaskTmux · <board name>` (the board's name, else its session name); body `T3 · tab name: needs your input (permission|question)`, `ready for review` (deliverable or plan) or `done` (answer). When the tab left a line (what it wants), that line is the message and the body above becomes the subtitle.
- **Logo and delivery**: `app/notifier/build.sh` builds a small app from one Swift file (`swiftc`, no Xcode): `~/Applications/MultitaskTmux Notifier.app` (the board's logo, the icon chosen in Settings). A banner posted by one of them carries **that app's icon on its left**, so a board banner and a CRM banner are told apart at a glance (macOS takes the icon from the posting app, nothing else can set it: that is why there are two apps). The first banner of each app makes macOS ask once whether it may notify. Clicking a banner goes to the tab; the **Allow once** / **Run** button acts (see Actions). The click and button commands are stored as lists of arguments in `state/notify/<group>.json` and run without a shell; the app is started only to post, and again by macOS when a banner is clicked, and ends at once.
- Order: the notifier app when it is built and allowed; else `terminal-notifier` (logo as a picture on the right with `-contentImage`; 3.1 removed `-appIcon` and `-sender`; it needs its own permission, `terminal-notifier -diagnose` says `authorization denied` when it has none); else `osascript display notification` (no click, no button).
- **For another program** (a script of yours): `notify.py send --app crm|board --title T --message M [--subtitle S] [--icon PNG] [--group G] [--open URL] [--sound]` sends a banner the same way (`--app crm`, the default, = the CRM notifier; `--icon` is the picture for the terminal-notifier fallback); a click opens the URL.
- Delivery: `terminal-notifier` if installed (clicking it switches to that board, selects the pane and activates Terminal; `ws.sh switch <board>` when that script exists, else `tmux switch-client`; a button **Allow once** / **Run** when the line can be applied, see Actions). When terminal-notifier refuses (not allowed in System Settings > Notifications yet: exit 3) or is missing: `osascript display notification`, without click or button.
- At most one notification per tab per 20 s (timestamp file `state/<pane>.notified`).
- Settings (⚙ Settings window > Notifications, the text menu `Ctrl-b G`, or `settings.sh set`): `notifications.enabled`, `.input`, `.review`, `.done` (all on by default), `.sound` (off by default).
- Tests: `MT_NOTIFIER` / `MT_OSASCRIPT` replace the two programs; `MT_NOTIFIER_NATIVE` replaces the notifier app's program; `MT_NOTIFY_LOG=<file>` appends what would be sent (last field: the backend that would send it) instead of sending (the test harness always sets it); `MT_NOTIFY_FRONT=<app>` replaces the frontmost-app check; `MT_NOTIFY_WINDOW=<s>` replaces the 20 s window.

## Multi-LLM tabs

Click **▷** in a tab’s title bar and pick **Claude Code**, **Codex**, **Perplexity**, **Antigravity** (Google's Gemini), **Mistral**, **Grok**, **Ollama**, **DeepSeek**, **Jev**, or **Shell**. Start from a shell prompt. Exit the active session before starting another one in the same tab. The **Sessions** settings picker controls what **+**, `board add`, and new boards start in their terminal tabs. The initial default is Shell.

On first launch Codex says **Hooks need review**: trust the MultitaskTmux hooks (or later, with `/hooks`); until then its tab stays on "ready". The launcher registers them for that Codex invocation. A `codex` typed by hand in a tab goes through the same launcher when `~/.zshrc` sources `shell.zsh` (INSTALL.md); without that line it shows no status. It looks for `codex` on PATH and in the ChatGPT and Codex app bundles. Set `MT_CODEX_BIN` to an absolute executable path for another installation.

Both layouts show the provider, state, and context per LLM tab. Claude usage comes from its status line. Codex usage and context come from the latest token snapshots available to its turn-completion hook. Codex context is the latest reported turn token count as a fraction of the reported context window. Missing context and unavailable or expired Codex quota windows show `n/a`. Claude name suggestions are hidden in Codex, Perplexity and Antigravity tabs.

### Perplexity
A Perplexity tab (`pplx.py`) answers questions from the web, on **your own Perplexity account**: no API key. There are two ways, and the tab picks the one your plan allows:

- **Through your browser** (any plan, nothing to install): the question opens on perplexity.ai as an ordinary search. Click **Copy** under the answer and press Enter in the tab: the answer is there, and the board knows it. The page itself is never read by the board; Perplexity's terms do not allow that. Every question starts a new search.
- **Through [Perplexity's own app](https://github.com/perplexityai/perplexity)**: automatic, with sources and follow-ups. Every question is a *Computer* session in Perplexity's cloud and uses the plan's Computer usage or credits; free and promotional plans have none. `/app` installs it and signs in. Only your account is signed in: this Mac is not connected, so Perplexity cannot read files or run commands on it. What needs your approval is declined.
- `/browser` and `/app` change the way for this tab; `settings.sh set perplexity.answers '"browser"'` (or `"app"`, `"auto"`) for all.
- **In the tab**: type a question, or paste one (several lines stay one question). `/new`, `/login` (another account), `/usage`, `/effort [level]`, `/quit`; Ctrl-C stops an answer.

### Antigravity (Google's Gemini)
An Antigravity tab (`gemini.py`) answers questions and searches the web on **your Google account**: no API key. It goes through Google's `agy` ([Antigravity CLI](https://antigravity.google/docs/cli)), which replaced Gemini CLI for personal accounts in June 2026; the first ▷ Antigravity offers to install it and signs you in.

- `agy` can work on your Mac, so every question here runs with commands, files and connected tools denied: it can search and read the web, nothing else. It never uses paid AI credits.
- `/open` starts Google's full app in the tab, which can also work on files and asks before it does.
- `/new`, `/model [name]`, `/effort <level>`, `/usage`, `/login`, `/quit`; Ctrl-C stops an answer. Defaults: settings `gemini.model` and `gemini.effort`.
- Google uses these conversations to improve its products unless you turn that off in `agy` (`/config`, Enable Telemetry). Do not send it confidential data.

### Mistral
A Mistral tab (`mistral.py`) answers questions and searches the web on **your Mistral account** and plan, through Mistral's own app Vibe. ▷ Mistral offers to install it (about 400 MB) and signs you in: choose "Launch browser", not an API key. `MISTRAL_API_KEY` is ignored, because it would be billed apart from the plan. Commands and files are denied; `/open` starts the full app. Mistral's docs say Vibe uses the plan's allowance; pay-as-you-go is a switch in your account. Mistral may train on conversations unless you turn that off there, and its consumer terms limit how its products may be built into others: read them for your use.

### Grok
A Grok tab (`grok.py`) answers questions and searches the web and X on **your Grok account**, through xAI's own app Grok Build (about 700 MB in `~/.grok`). `XAI_API_KEY` is ignored and only xAI's own models are allowed, because others cost extra credit. Commands and files are denied; `/open` starts the full app.

**Good to know:** a `grok` you start yourself in a shell reads Claude Code's rules and skills and starts its connected tools. The tab and its `/open` switch that off.

### Ollama and DeepSeek: private, on this Mac
Both tabs (`ollama_tab.py`) run a model **on this Mac** through [Ollama](https://ollama.com): no account, and the questions do not leave the Mac. ▷ offers the install and shows the size of a model before it downloads it. The DeepSeek tab is a small DeepSeek model, not DeepSeek's online service. Small models know less and make more mistakes than the online ones, and have no web search. For text that must stay private, type it in the tab yourself: a Claude or ChatGPT tab that asks it for you has already seen the text.

### Jev
Jev, by [TypeSafe AI](https://docs.typesafe.ai/introduction), is a decision model: it does not write text. Give the Jev tab (`jev.py`) a question and a text, and it answers with a choice and how sure it is:

```
Is this customer angry? :: I was charged twice!
What is it about? [billing, bug, other] :: I was charged twice!
How urgent is it? [can wait < this week < today] :: I was charged twice!
```

A next question without `::` is about the same text. There is no subscription: it needs an API key, billed per use ([prices](https://typesafe.ai/pricing)). The first ▷ Jev asks for it (hidden) and keeps it in the macOS Keychain. Texts are sent to TypeSafe and may be processed in the United States.

Every start screen of these tabs shows the logo drawn in dots when the tab is tall enough (`app/logos/build_art.py`).

### Model look
Each tab wears the look of what it runs, so you can tell Claude from ChatGPT without reading:

| Tab | Title bar (first thing on the left) | Tab itself (strength **full**) | Dashboard row | Boards bar |
|---|---|---|---|---|
| Claude Code | Claude's mascot in terracotta `#d97757` (with `Claude` in a tab 80+ columns wide). It is drawn by a small font of its own, `app/font/MultitaskTmuxMark.ttf`, installed in `~/Library/Fonts`; without it the mark is `✻`. While Claude works it walks, looks around, winks and sometimes whistles (`MT_ANIM` in `mt.zsh`); it is dizzy and red when it needs input, wears sunglasses, in blue, for a review, smiles when ready and sleeps when idle for a day (`MT_FACE`; faces from `app/font/MultitaskTmuxFaces.ttf`, smaller ones for the boards bar from `MultitaskTmuxSmall.ttf`) | warm dark brown `#171210`, cream text `#f0eee6` | `Claude` in terracotta | mascot + n |
| ChatGPT (Codex) | The OpenAI logo in white, red when it needs input, blue for a review; it turns while Codex works (`app/font/MultitaskTmuxCodex.ttf`, `MultitaskTmuxSpin.ttf`, `MT_SPIN`; with `ChatGPT` in a tab 80+ columns wide). Without that font: `>_` black on white (`>_ ChatGPT` when wide) | near black `#131619`, neutral text `#ececec` | `Codex` in white | `>_n` |
| Perplexity | `◈` on turquoise `#20b8cd` (`◈ Perplexity` when wide) | your Terminal colours | `Perplexity` in turquoise | `◈n` |
| Antigravity | `✦` white on blue `#3b6fe0` | your Terminal colours | `Antigravity ○ open` (no hooks: the board cannot tell what it is doing) | `✦n` |
| Mistral | `▆` orange `#ff8205` | your Terminal colours | `Mistral` | `▆n` |
| Grok | `⊘` silver `#a7adb5` | your Terminal colours | `Grok` | `⊘n` |
| Ollama | `⌂` white `#ffffff` | your Terminal colours | `Ollama` | `⌂n` |
| DeepSeek | `≈` blue `#4d6bfe` | your Terminal colours | `DeepSeek` | `≈n` |
| Jev | `⬡` pink `#e551ba` | your Terminal colours | `Jev` | `⬡n` |
| Shell | nothing | your Terminal colours | as before | nothing |

- **Real logos**: `build-app.sh` installs a tiny font, `app/logos/MXTmuxLogos.ttf`, in `~/Library/Fonts`. With it the marks in this table become the logos of these products, two characters wide, each in its own colour and without a box. Without it (delete the file, then `settings.sh apply`) the marks stay. The logos are trademarks of their owners; they only name what a tab runs. MX Tmux is not affiliated with them.
- **Alerts always win.** Fill replaces the tab colours until you have seen the alert; outline and blink use the borders, which the look never touches; the state badge keeps its place right after the tab's label.
- The boards bar, the dashboard, the CRM box and placeholders never get a look. A tab that goes back to a shell prompt loses it at once.
- A tab counts as Claude / ChatGPT while ▷ runs it there, or while its hooks have tagged it and something other than a shell prompt is in front; a Claude typed by hand whose tag was lost is recognised by its program name (same rule everywhere: `mt_llm` in `mt.zsh`).
- Settings: `Ctrl-b G` > **Model look** (on/off, Full, Subtle), or `settings.sh look full|subtle|off|on`. **Subtle** = only the mark in the title bar, in colour, no chip and no tab colours. Keys: `llm_look.enabled` (default true), `llm_look.strength` (`full` default, `subtle`). The colours are fixed (`MT_LOOK` in `mt.zsh`).
- Colours are 24-bit; a terminal without them gets the nearest of the 256 (tmux converts): the marks stay clear, the two tab backgrounds become two close dark greys.
- **Try a change before it is merged**: `./preview.sh` (from a new Terminal window) builds a throwaway board from this checkout on its own tmux server, with static mock screens of both products, a shell tab to start a real one and two tabs in alert; `Ctrl-b L` switches full / subtle / off; `./preview.sh stop` ends it. It never talks to the live boards (own socket, own state, a copy of your settings). Evidence of the look as text: `docs/llm-look/`.

## Hand a task to another model (Claude, ChatGPT, Perplexity)
Ask a Claude tab to "hand this to ChatGPT", or a Codex tab to "hand this to Claude": each has a skill for it (`./install-skills.sh` installs them: `chatgpt-agent` for Claude Code, `claude-agent` for Codex). Both call one script:

`agent.py run <claude|codex|perplexity|antigravity|mistral|grok|ollama|deepseek|jev> [--dir DIR] [--name TEXT] [--mode auto|read|full] [--bg] [--notify] [--timeout MIN] "<brief>"`

- The helper runs in its own detached tmux session `agent-<id>` (watch it: `tmux attach -t agent-<id>`). It never changes the state of the tab that asked.
- **The answer comes back by itself.** Claude runs the command in the background and is woken up with the answer. A Codex tab uses `--bg`: the answer is typed into that tab as soon as it is idle (never into a permission prompt, never into a plain shell).
- The helper is told to follow the whole brief, closing steps included (notify, start another agent, deploy), and to name any step it could not do. Helpers can start helpers (3 levels at most).
- `--mode auto` (default): the helper acts alone and risky actions go through its own model's automatic review. `read` = read-only. `full` = no checks.
- The dashboard shows one `↳ helper` row per running helper, and for 10 minutes after it ends.
- **The other models as helpers**: ask a Claude or Codex tab to "ask Antigravity ..." (or Perplexity, Mistral, Grok, Ollama, DeepSeek, Jev; skills `*-agent`): `agent.py run antigravity "<question>"`. They get the question as written and return the answer. All but Perplexity answer by themselves. Perplexity does too when its app can be used; otherwise a window on the board opens the question in your browser and takes the answer you copy. `--dir` and `--mode` mean nothing to them, and they cannot start helpers.
- `agent.py list | result <id> | wait <id> | stop <id>`. Brief, answer and log are kept in `state/agents/<id>/`.

## File viewer (show a PDF, an image, a page; answer from the window)
An agent that produced a file, or you from any tab, runs:

`view.py open <file> [--pane %N] [--title T]`

- **The window belongs to its tab.** `open` never pops anything in front of you and never takes the keyboard: the file is registered, and a Mac notification says `T3 · tab name: resume.pdf is ready to view` (not again for the same file within 60 s). The window shows, **in front and placed over that tab**, when you select the tab (click, `Ctrl-b` arrows, a board switch), come back to Terminal on it, click the notification, or press **`Ctrl-b V`** on the tab. It is **hidden when you select another tab or another board** and comes back with its tab; **✕ Close** ends it until the agent opens a file again (or `Ctrl-b V`). While you are already on the tab, the native viewer shows it at once; with Chrome, the notification and a short message in the tmux status line are the sign (a Chrome window cannot come over the terminal without taking the keyboard from it, so it waits for you).
- `view.show` = `tab` (default, as above) | `board` (shown while its board is on screen, whatever the tab) | `always` (opens at once, in front, never hidden: the first version's behaviour). A file opened outside a tab opens at once.
- **Native viewer (default once built).** `app/viewer/build.sh` builds `~/Applications/MultitaskTmux Viewer.app` (one Swift file, `swiftc` of the Command Line Tools, no Xcode, no dependency; run it again after a pull that changed `app/viewer/`). It is a small agent app (no Dock icon, never in the app switcher): one floating panel per file, each a WebKit view on the viewer page. A panel **floats over the Terminal window, also when Terminal is in macOS full screen** (a normal window of another app, Chrome included, cannot enter a full-screen Space: it lands on the neighbouring desktop), and showing it **never takes the keyboard**: you keep typing in the terminal; a click in the feedback box lets you type there, a click back in the terminal gives the keyboard back. Because of that, a file opened while you are on its tab with Terminal in front shows at once, without a notification. Hiding keeps the page alive (scroll position, unsent feedback); the panel can be moved and resized, its place always comes back from the tab. One process: it keeps one request open on the viewer server (`/api/shell`), shows / moves / hides / closes panels to match the list it gets, and quits when no panel is left or the server ends (about 30 MB with one PDF open, WebKit helpers included). "Save a copy" saves into Downloads (never replacing a file) and shows it in Finder; a link of a document opens in your default browser.
- `view.browser` = `auto` (default: the native viewer when the app is built, else the viewer's own Chrome, else the default browser) | `native` | `chrome` | `default`.
- **Without the app: its own Chrome.** The window is then a Chrome window without tabs or address bar, in a separate Chrome started on its own profile folder (`state/view/chrome`): none of your Chrome windows is ever touched, your cookies and extensions are not there, and your Chrome being in full screen cannot pull the viewer into full screen on another Space (new windows of the same Chrome inherit it; that is what happened in the first version). A second Chrome icon sits in the Dock while a viewer window is shown; that Chrome quits by itself a few seconds after its last window is gone, and its profile folder (about 10 MB, no sync, no first-run page, no cache) is removed when the server ends. Hiding = the page closes its own window on the server's order, showing = the window is opened again where the tab is: no AppleScript is sent to Chrome, no Automation permission is asked.
- **Where** (`view.place`): `tab` (default) = over the tab: the Terminal window that shows that board (found by its tty, else the front Terminal window; one read-only question to Terminal) and the tab's place in the tmux grid give the rectangle (a Terminal window that covers its screen exactly is in full screen: no title bar is stepped over and the whole screen is usable), at least 560x640, grown from the tab's top-left corner and kept on that screen. `window` = over the whole Terminal window. `free` = Chrome chooses. No Terminal.app, no attached client: Chrome chooses.
- The header shows the file name, its folder, size and time, with **Save a copy**, **Reveal in Finder**, **Open in default app** and **✕ Close**.
- **What is shown**: PDF (the browser's own viewer), images, HTML pages (rendered), Markdown (rendered by a small built-in converter: headings, lists, code, links, tables, quotes), text / code / JSON, CSV as a table (up to 1 MB and 2000 rows, else as text); anything else gets a card with its size. Inline text is cut at 2 MB. The window **reloads by itself** when the file changes on disk (checked every 2 s), so a rewrite by the agent shows without opening it again; a hidden one loads the current file when it comes back.
- **Feedback box**: floats over the page at the bottom right (`–` folds it to a small pill; the document uses the whole window, text and Markdown get enough room at the end to scroll their last lines clear of it). Type, **Send** or Cmd/Ctrl+Enter; a text not sent yet survives hiding. The text is typed into the tab that opened the file as a prompt, `Feedback on <path>: <text>`, with the same rules as a helper's answer (`agent.py`): only when that tab is idle, never into a permission prompt, never into a plain shell, not in copy mode. The box says `Sent to T3.`, or why not: the tab is working (it waits up to 10 minutes, then gives up), is closed, or is back at a shell prompt. Every attempt goes to `state/view/feedback.log`.
- **The agents use it by themselves**: `./install-skills.sh` also installs `show-file` for Claude Code and for Codex ("when you produce or are asked to show a PDF / image / HTML page / document, run `view.py open`"). `view.py last [pane]` opens the most recent file the tab's last turn wrote (the hooks note the paths of `Edit` / `Write` / `apply_patch` in `state/<pane>.produced`; a file made by a command, like a compiled PDF, is not noted: the agent opens it by name).
- **No daemon**: the server starts on the first `view.py open`, listens on 127.0.0.1 on a free port, serves every viewer of that tmux server, and ends by itself after 30 minutes without a request (an open window keeps a connection, so it lives as long as one is shown; a window that only waits is forgotten with it). `view.py stop` ends it now, `view.py list` shows the registered files, `view.py sync` is what the tmux hooks run (`window-pane-changed`, `session-window-changed`, `client-session-changed`, `client-focus-in`, slot `[70]`, set by `style.sh`; nothing runs while no server exists), `view.py show [pane]` is `Ctrl-b V`. State in `state/view/` (`server.json`: port and token, readable by you only; `files.json`: the registered files). Boards that were open before this update get the hooks and the key at the next `board` / settings apply.
- **Security**: loopback only; a random token per server on every request (in the URL for pages, in a header for actions, which also need the page's own `Origin`; a foreign `Host` is refused); only files registered by `view.py open` are served, by a random id, never by a path from the URL; devices, pipes and folders are refused. A previewed HTML page is untrusted model output: it runs in a sandboxed frame with its own origin and its own key, so its scripts cannot read the token, the viewer page or the feedback box (files next to it are not served: a page that needs its own CSS or images shows without them, use "Open in default app"). Markdown, text and CSV are escaped on the server. Feedback has its control characters removed and goes through a tmux buffer, never a shell. "Open in default app" exists for document types only, never for something macOS would run.
- Settings: `settings.sh set view.enabled false` switches it off (`view.py open` then says so); `view.browser` as above (`default` = a background tab of the default browser, opened at once: such a tab cannot be hidden and brought back with its tmux tab); `view.show`, `view.place` as above.
- Tests: `MT_VIEW_NOOPEN=1` never opens a window or an app (the command goes to `state/view/window.log`), never asks macOS anything and never notifies unless `MT_NOTIFY_LOG` is set; a server started that way says so in `server.json`, and every later command for it (a tmux hook included) follows. `MT_VIEW_GEOM=<json>` stands in for the Terminal window and the screens; the native viewer is used only when `MT_VIEWER_APP` names one (a test stands in for it by asking `/api/shell` itself); `MT_VIEW_IDLE` / `MT_VIEW_WAIT` replace the 30 min and the 10 min (seconds).

## Tests
`tests/run.sh [file-filter] [test-filter]` runs everything on an isolated tmux server with temporary settings and state (never the live board). Each test is its own process, several run at once (`MT_JOBS`, 1 to 64; without it, one per processor core).
- `tests/run.sh --fast`: for everyday changes, without the tests marked `# slow`, the native programs and the time limits.
- `tests/run.sh`: everything. Run it before a push.
- `tests/run.sh --native`: the settings window and the hover helper, built from this checkout (never the installed ones). `tests/run.sh --perf`: the time limits, one at a time.

A test that cannot run on this Mac (no compiler, font or Pillow) is reported as skipped, with the reason. A failed test is tried once more on its own: if it then passes it is reported as flaky, and the output of both attempts is kept (the folder is named at the end; `MT_RESULTS=<folder>` always keeps it). A test that gives no result, or still runs after 180 s (`MT_LIMIT`), is a failure. `MT_TIMES=<file>` writes the time of each.

Writing one: `t_tabs` makes a light board (real panes, sizes, options, keys and hooks, nothing running in the bar and the dashboard) in a third of the time of `t_setup`, the real one; `till` / `sees` wait for something instead of a fixed `sleep`; `tests/client.py` is a real window with a mouse; rules without tmux go in a Python `unittest` (`tests/test_view_rules.py`).

## Files
| File | Role |
|---|---|
| `board.sh` | creates/attaches a board (slots for the bar, the dashboard and the CRM box), `add`/`rm` |
| `ws.sh` | workspaces: switch / sync / new / close / click / move / rename / adopt / list; moves the live sidebar, dashboard and CRM box between boards; placeholders |
| `sidebar.sh` | the boards bar (one `tmux list-panes -a` per refresh, no jq / python / git in the loop); writes `state/bar.map` (the buttons it drew) |
| `mt.zsh` | shared helpers: content left edge after the bar, idle text, the per-board model and the row map used by the bar, `ws.sh click` and `ws.sh list`, the model look (colours, which model a tab runs) |
| `gitbar.py` | background refresher of the bar's git line (`state/git.<board>`, per-repository and pull-request caches) |
| `mt_last.py` | `state/<pane>.last`: what a waiting tab wants in one clean line; the git allowlist and the "only a git command is left" detection |
| `act.py` | applies a line: allow a permission once, type the git command (click from the dashboard, the notification, or by itself); `state/actions.log` |
| `style.sh` | borders, state badges, `Ctrl-b C` binding |
| `dashboard.sh` | the one dashboard: per-pane state, counts, load, for the board it is on (works it out every tick; 2 s while something works or you were active in the last minute, else 5 s) |
| `llm.sh` | starts Claude Code, Codex, Perplexity, or a shell from the title bar or a new tab |
| `pplx.py`, `gemini.py`, `mistral.py`, `grok.py`, `ollama_tab.py`, `jev.py`, `webchat.py` | our own chat tabs, `ask` (one question), `status`; `webchat.py` is what they share |
| `preview.sh`, `preview/` | throwaway board from this checkout on its own tmux server (mock Claude / ChatGPT screens, real ones through ▷); `capture.sh` + `crop.py` write `docs/llm-look/` |
| `agent.py`, `skills/`, `install-skills.sh` | hand a task to the other model and bring its answer back; the skills that teach Claude Code and Codex to use it and the file viewer |
| `view.py` | file viewer: local on-demand server, one window per file that follows its tab, feedback typed into the tab that opened it (`state/view/`) |
| `app/viewer/` | native viewer shell (AppKit + WebKit, `build.sh`): floating panels over the terminal, full screen included |
| `codex-hook.py`, `codex_usage.py` | native Codex lifecycle hooks; usage of the Codex account (`state/codex-usage.json`): after every answer, and asked from Codex itself every 5 minutes (no message, no tokens), so it shows on every board while you are signed in |
| `shell.zsh` | sourced by `~/.zshrc`: a `codex` typed by hand in a tab starts through `llm.sh` |
| `notify.py` | macOS notification when a tab needs you and you are not looking at it |
| `app/hover/` | the hover helper (`build.sh`): the title-bar icon under the mouse, in the tmux option `@hover` |
| `app/notifier/` | notifier apps (`build.sh`): post the banners as their own app so the left icon is the board's or the CRM's logo; run click / button commands |
| `mt_state.py` | state files, pane options, and alerts shared by the hooks |
| `state-hook.py` | Claude Code hook (global `~/.claude/settings.json`): writes `state/<pane>` = working / input / review |
| `crmdash.sh` | the panels box of a board (T2, and `Ctrl-b C`): draws `panels.py` every 15 s; `q` leaves a plain shell |
| `name.sh`, `rename.py`, `name_prompt.py` | names (tab `@name`, board `@task_name`), rename box, Haiku prompt + clean-up |
| `app/settings/` | settings window (SwiftUI, `--selftest`, `--snapshot <section> out.png`) |
| `tabs.sh` | + / ✕ / − (minimize, restore) / ⇱ actions |
| `lock.sh`, `move.sh`, `relabel.sh` | dashboard lock, arrow moves, position labels |
| `mt_bg.py` | status of Claude sessions running in the background service ("← agents"), for the tab that shows them |
| `statusline-tee.sh` | status line wrapper: saves Context/Usage/Weekly for the dashboard, then prints claude-hud unchanged (same lines in every tab) |
| `settings.sh`, `defaults.json` | settings store, ⚙ menus, apply to all boards |
| `alerts.sh` | fill / outline / blink alerts, acknowledgement on focus, single blink loop; tab colours of the model look |
| `layout.sh` | grid ↔ banner switching (break-pane / join-pane only), banner add, sizing |
| `banner_render.py`, `crm_cache.sh`, `panels.py` | banner dashboard sections; panels box and its compact cache (15 s) |
| `icon.sh`, `app/icon-options/` | app icon choice |
| `tests/` | isolated test suite |
| `build-app.sh`, `app/` | builds `~/Applications/MultitaskTmux.app`, icon, Desktop alias, Dock tile |

## Cost
One dashboard and one bar run for all boards (before: one dashboard and one CRM box per board, each on a 2 s loop). The dashboard re-checks the lock and the labels only when the layout or the pane list changed, reads its colours once (again when the settings file changes), and starts `agent.py rows` only when `state/agents/` holds something changed in the last 2 h. `alerts.sh apply` stays one scan for every board.

## States
- **✋ input**: permission prompt, AskUserQuestion, or a question with nothing produced.
- **REVIEW** (blue): the agent edited, published, or left an answer.
- **working** (green).

## Install on a new Mac
`see **INSTALL.md**.

`~/.config/tmux-board` is a symlink to this folder; keep it, the hooks use that path.
