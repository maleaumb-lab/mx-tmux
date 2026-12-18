#!/bin/zsh
# capture.sh : text evidence of the model look, from the running preview (preview.sh up) into docs/llm-look/.
# A second, throwaway tmux server attaches to the preview as a 24-bit-colour terminal; its screen is what a
# Terminal window would show: title bars, borders and tab colours included (capture-pane on a tab alone has
# neither its title bar nor its background). *.ansi = with colours (`cat` one in a terminal), *.txt = plain.
D=${0:A:h:h}; OUT=$D/docs/llm-look; SOCK=${MT_PREVIEW_DIR:-/tmp/mt-preview}/tmux-$UID/default
unset TMUX TMUX_PANE
inner() { command tmux -S $SOCK "$@"; }
inner has-session -t '=board' 2>/dev/null || { print -u2 "start the preview first: $D/preview.sh up"; exit 1; }
O=$(mktemp -d /tmp/mt-look-cap.XXXXXX); outer() { command tmux -S $O/sock -f /dev/null "$@"; }
trap 'outer kill-server 2>/dev/null; rm -rf $O' EXIT
mkdir -p $OUT
outer new-session -d -s cap -x ${1:-202} -y ${2:-60} "env -u TMUX COLORTERM=truecolor tmux -S $SOCK attach -t board"
outer set -g status off
shot() {  # shot <name> : once the look has settled, on the beat where blinking outlines are lit
  sleep 3; local i
  for i in {1..40}; do inner list-panes -t '=board' -F '#{@state}#{pane-border-style}' | grep -q '^inputfg=colour' && break; sleep 0.05; done
  sleep 0.15
  outer capture-pane -e -p -t cap > $OUT/$1.raw
  # the CRM box shows real outreach figures: its cell is emptied in what is kept
  local g=($(inner list-panes -t '=board' -f '#{==:#{@label},T2}' -F '#{pane_left} #{pane_top} #{pane_width} #{pane_height}'))
  if (( $#g == 4 )); then /usr/bin/python3 -I "$D/preview/crop.py" blank $g < $OUT/$1.raw > $OUT/$1.ansi; else cp $OUT/$1.raw $OUT/$1.ansi; fi
  rm -f $OUT/$1.raw; plain $OUT/$1
}
plain() { sed $'s/\e\\[[0-9;:]*[A-Za-z]//g' "$1.ansi" > "$1.txt"; }
"$D/preview.sh" look subtle >/dev/null; shot board-subtle
"$D/preview.sh" look off >/dev/null;    shot board-off
"$D/preview.sh" look full >/dev/null;   shot board-full   # last, so the preview is left as it started
# one file per kind of tab, cut out of the full-look screen: its title row, its borders, its first 20 rows
for t in "T1 tab-claude" "T3 tab-chatgpt" "T4 tab-shell" "T5 tab-claude-needs-input" "T6 tab-chatgpt-ready-for-review"; do
  g=($(inner list-panes -t '=board' -F '#{@label} #{pane_left} #{pane_top} #{pane_width} #{pane_height}' | awk -v l=${t%% *} '$1==l{print $2, $3, $4, $5}'))
  (( $#g == 4 )) || continue
  /usr/bin/python3 -I "$D/preview/crop.py" $(( g[1] - 1 )) $(( g[2] - 1 )) $(( g[3] + 2 )) $(( (g[4] < 20 ? g[4] : 20) + 1 )) < $OUT/board-full.ansi > $OUT/${t#* }.ansi
  plain $OUT/${t#* }
done
print "written to $OUT"; ls $OUT
