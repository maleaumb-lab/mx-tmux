#!/bin/zsh
# Board look, keys and click icons; safe to re-run on a live session. BOARD=<session> selects the board.
S=${BOARD:-$(tmux display -p "#{session_name}" 2>/dev/null)}; S=${S:-board}
D=${0:A:h}; source "$D/mt.zsh"
B='BOARD=#{session_name}'
# one settings read for everything (each settings.sh call costs a jq run)
v=("${(@f)$("$D/settings.sh" get-many colours.highlight colours.input colours.review colours.working colours.title_active colours.title colours.path alerts.enabled alerts.input.badge alerts.review.badge llm_look.enabled llm_look.strength)}")
CH=$v[1] CI=$v[2] CR=$v[3] CW=$v[4] CTA=$v[5] CT=$v[6] CP=$v[7] AE=$v[8] BI=$v[9] BR=$v[10] LE=$v[11] LS=$v[12]
# every tmux command below is queued and sent in a few tmux calls instead of one each. tmux refuses a call over 16 KB ("command too
# long") and then does none of it, so a call is sent before it gets there: the length depends on this folder's path and on the models.
typeset -a Q; typeset -i QN=0
send() { (( $#Q )) && command tmux "${Q[@]}"; Q=() QN=0; }
tmux() {
  setopt localoptions nomultibyte     # lengths in bytes
  local all="${(j: :)@}"; local -i n=$(( ${#all} + 3 * $# + 2 ))
  (( QN + n > 14000 )) && send
  Q+=("$@" ";"); (( QN += n ))
}
tmux set -t $S mouse on
# a selection must reach the Mac clipboard: Apple Terminal ignores tmux's own clipboard escape (OSC 52)
tmux set -s copy-command 'LC_CTYPE=UTF-8 pbcopy'
tmux set -t $S pane-border-status top
tmux set -t $S pane-active-border-style "fg=$CH"
tmux set -t $S status-style 'bg=colour235,fg=colour250'
tmux set -t $S status-right '#[range=user|mic]#[bg=colour53 fg=colour231 bold] 🎙 Dictate #[norange]#[default] #{?#{@task_name},#{@task_name} · ,}#{session_name} · %H:%M  %a %d %b '
# 🎙 presses the dictation shortcut (mic.sh); a click on the status bar leaves the cursor in your tab
tmux bind-key -n MouseDown1Status if -F '#{==:#{mouse_status_range},mic}' "run-shell -b \"'$D/mic.sh' >/dev/null 2>&1 || true\"" 'switch-client -t ='
tmux set -t $S status-right-length 104
tmux set -t $S set-titles on
tmux set -t $S set-titles-string '#{?#{@task_name},#{@task_name},MultitaskTmux}'
# Title bar: label · state badge · folder ............ +  ◉  ⇱  ✕
# (tmux cannot see hover: icons light up on the focused pane instead)
# Model mark, first thing in the title bar: full = a filled chip in the product's colour (with its name where the tab
# is wide enough), subtle = the mark alone in that colour. Shells and every non-tab pane have none.
M=""
if [[ $LE == true ]]; then
  for m in $MT_LLMS; do
    if [[ $LS == full && -n $MT_LOOK[logos] ]]; then   # a real logo: no box, in its own colour, with the name where the tab is wide
      M+="#{?$(mt_look_on $m),#[fg=$MT_LOOK[$m.acc]] $MT_LOOK[$m.mark] #{?#{e|>=:#{pane_width},80},#[bold]$MT_LOOK[$m.name] ,}#[default],}"
    elif [[ $LS == full ]]; then M+="#{?$(mt_look_on $m),#[bg=$MT_LOOK[$m.acc] fg=$MT_LOOK[$m.ink] bold] $MT_LOOK[$m.mark] #{?#{e|>=:#{pane_width},80},$MT_LOOK[$m.name] ,}#[default],}"
    else M+="#{?$(mt_look_on $m),#[fg=$MT_LOOK[$m.acc] bold] $MT_LOOK[$m.mark]#[default],}"; fi
  done
fi
L="${M}#{?pane_active,#[fg=$CTA bold],#[fg=$CT]} #{@label}#{?#{@name}, · #{@name},}#{?#{@note_flag}, 📝,} #[default]"
[[ $AE == true && $BI == true ]] && L+="#{?#{==:#{@state},input},#[bg=$CI fg=colour231 bold] ✋ NEEDS INPUT #[default],}"
[[ $AE == true && $BR == true ]] && L+="#{?#{&&:#{==:#{@state},review},#{!=:#{@ack},1}},#[bg=$CR fg=colour231 bold] ✔ READY FOR REVIEW #[default],}"
L+="#{?#{==:#{@state},working},#[fg=$CW] ● working#[default],}"
L+=" #[fg=$CP]#{b:pane_current_path} "
I='#[align=right]'
I+='#{?pane_active,#[fg=colour39],#[fg=colour245]}#[range=control|3] ◉ #[norange]#[default]'
I+='#{?#{||:#{==:#{@label},float},#{@viewing}},,#[fg=colour245]#[range=control|6]⌃#[norange]#[range=control|7]⌄ #[norange]#[default]}'
I+='#{?#{||:#{||:#{@view_of},#{@llm_run}},#{!=:#{m/r:^(zsh|bash|fish|sh)$,#{pane_current_command}},1}},,#[fg=colour39]#[range=control|0] ▷ #[norange]#[default]}'   # only where a shell prompt waits
I+='#[fg=colour245]#[range=control|8] ✎ #[norange]#[default]'
I+='#{?#{&&:#{==:#{@can_add},1},#{!=:#{@label},float}},#[fg=colour41 bold]#[range=control|1] + #[norange]#[default],}'
I+='#{?#{==:#{@label},float},,#{?#{==:#{@armed},detach},#[bg=colour202 fg=colour231 bold]#[range=control|4] ⇱ New board? #[norange]#[default],#[fg=colour245]#[range=control|4] ⇱ #[norange]#[default]}}'
I+='#{?#{==:#{@closable},1},#{?#{==:#{@armed},close},#[bg=colour196 fg=colour231 bold]#[range=control|2] ✕ Close? #[norange]#[default],#{?pane_active,#[fg=colour196 bold],#[fg=colour241]}#[range=control|2] ✕ #[norange]#[default]},}'
G="#[align=right]#[fg=colour245]#[range=control|9] ✎ Rename #[norange]#[default] #[bg=#3d3214 fg=$CH bold]#[range=control|5] ⚙ Settings #[norange]#[default]"   # soft gold box
# the boards bar has a plain title; a placeholder (slot of a board that is not on screen) has no buttons
# a note card (note.sh) has its own three buttons instead of the tab icons: Hide, New, Delete (they only touch the note)
NB='#[fg=colour39 bold] 📝 Hand-over note #[default]#[align=right]'
NB+='#[fg=colour245]#[range=control|3] Hide #[norange]#[default]'
NB+='#[fg=colour41 bold]#[range=control|1] + New #[norange]#[default]'
NB+='#{?#{==:#{@armed},delete},#[bg=colour196 fg=colour231 bold]#[range=control|2] Delete? #[norange]#[default],#[fg=colour196]#[range=control|2] Delete #[norange]#[default]}'
tmux set -t $S pane-border-format "#{?#{==:#{@label},NOTE},${NB},#{?#{==:#{@label},SIDEBAR},#[fg=$CT] BOARDS #[default],${L}#{?#{==:#{@label},DASHBOARD},${G},#{?#{@slot},,${I}}}}}"
# ⚙ opens the settings window (Ctrl-b S too); the old text menu stays on Ctrl-b G
# (MT_TEXT_SETTINGS=1, set by preview.sh: the text menu instead; the window always edits the real settings file)
OPEN="open -a 'MultitaskTmux Settings' >/dev/null 2>&1 ||"; [[ -n $MT_TEXT_SETTINGS ]] && OPEN=""
tmux bind-key -n MouseDown1Control5 run-shell -b "$OPEN '$D/settings.sh' menu main '#{client_name}' >/dev/null 2>&1 || true"
tmux bind-key S run-shell -b "$OPEN ${MT_TEXT_SETTINGS:+'$D/settings.sh' menu main '#{client_name}' >/dev/null 2>&1 ||} true"
tmux bind-key G run-shell "'$D/settings.sh' menu main '#{client_name}' >/dev/null 2>&1 || true"
tmux bind-key -n MouseDown1Control0 display-menu -O -t = -x M -y M -T 'Start in tab' \
  'Claude Code' c "run-shell \"'$D/llm.sh' start '#{pane_id}' claude || true\"" \
  'Codex' x "run-shell \"'$D/llm.sh' start '#{pane_id}' codex || true\"" \
  "$MT_LOOK[perplexity.name]" p "run-shell \"'$D/llm.sh' start '#{pane_id}' perplexity || true\"" \
  "$MT_LOOK[gemini.name]" g "run-shell \"'$D/llm.sh' start '#{pane_id}' gemini || true\"" \
  "$MT_LOOK[mistral.name]" m "run-shell \"'$D/llm.sh' start '#{pane_id}' mistral || true\"" \
  "$MT_LOOK[grok.name]" k "run-shell \"'$D/llm.sh' start '#{pane_id}' grok || true\"" \
  "$MT_LOOK[ollama.name]" o "run-shell \"'$D/llm.sh' start '#{pane_id}' ollama || true\"" \
  "$MT_LOOK[deepseek.name]" d "run-shell \"'$D/llm.sh' start '#{pane_id}' deepseek || true\"" \
  "$MT_LOOK[jev.name]" j "run-shell \"'$D/llm.sh' start '#{pane_id}' jev || true\"" \
  'Shell' s "run-shell \"'$D/llm.sh' start '#{pane_id}' shell || true\""
tmux bind-key -n MouseDown1Control1 if -F -t = '#{==:#{@label},NOTE}' "run-shell -b -t = \"'$D/note.sh' border new '#{pane_id}' '#{client_name}' >/dev/null 2>&1 || true\"" "run-shell -t = \"$B '$D/tabs.sh' add '#{pane_id}' >/dev/null 2>&1 || true\""
tmux bind-key -n MouseDown1Control2 if -F -t = '#{==:#{@label},NOTE}' "run-shell -b -t = \"'$D/note.sh' border delete '#{pane_id}' '#{client_name}' >/dev/null 2>&1 || true\"" "run-shell -t = \"$B '$D/tabs.sh' close '#{pane_id}' >/dev/null 2>&1 || true\""
tmux bind-key -n MouseDown1Control3 if -F -t = '#{==:#{@label},NOTE}' "run-shell -b -t = \"'$D/note.sh' border hide '#{pane_id}' '#{client_name}' >/dev/null 2>&1 || true\"" "run-shell -t = \"$B '$D/tabs.sh' view '#{pane_id}' >/dev/null 2>&1 || true\""
tmux bind-key v run-shell "$B '$D/tabs.sh' view '#{pane_id}'"
tmux bind-key V run-shell -b "'$D/view.py' show '#{pane_id}' >/dev/null 2>&1 || true"   # the file viewer of this tab, now
tmux bind-key -n MouseDown1Control6 run-shell -t = "$B '$D/move.sh' U '#{pane_id}' >/dev/null 2>&1 || true"
tmux bind-key -n MouseDown1Control7 run-shell -t = "$B '$D/move.sh' D '#{pane_id}' >/dev/null 2>&1 || true"
# run-shell expands #{pane_id}/#{session_name}; display-popup alone would not
tmux bind-key -n MouseDown1Control8 run-shell -b -t = "tmux display-popup -c '#{client_name}' -E -w 64 -h 8 -T ' ✎ Rename tab ' \"$B /usr/bin/python3 '$D/rename.py' '#{pane_id}'\" >/dev/null 2>&1 || true"
tmux bind-key -n MouseDown1Control9 run-shell -b -t = "tmux display-popup -c '#{client_name}' -E -w 64 -h 8 -T ' ✎ Rename board ' \"$B /usr/bin/python3 '$D/rename.py' board\" >/dev/null 2>&1 || true"
tmux bind-key -n MouseDown1Control4 run-shell -t = "$B '$D/tabs.sh' detach '#{pane_id}' '#{client_name}' >/dev/null 2>&1 || true"
# right click on a tab = hand-over note pop-up (note.py). Dashboard / placeholders keep tmux's default right click; on the boards bar it renames the board under it.
tmux bind-key -n MouseDown3Pane if -F -t = '#{||:#{||:#{||:#{==:#{@label},SIDEBAR},#{==:#{@label},NOTE}},#{==:#{@shared},DASHBOARD}},#{!=:#{@slot},}}' \
  "if -F -t = '#{==:#{@label},SIDEBAR}' \"run-shell -b -t = \\\"'$D/ws.sh' rclick #{mouse_y} '#{client_name}' '#{pane_id}' >/dev/null 2>&1 || true\\\"\" 'select-pane -t = ; send-keys -M'" \
  "select-pane -t = ; run-shell -b -t = \"tmux display-popup -c '#{client_name}' -E -w 70 -h 16 -T ' 📝 Hand-over note · #{@label}#{?#{@name}, · #{@name},} ' \\\"$B /usr/bin/python3 '$D/note.py' '#{pane_id}'\\\" >/dev/null 2>&1 || true\""
# ---- workspaces: a click in the boards bar switches / closes / adds a board (ws.sh click <row> <col>;
# over a pane, tmux gives mouse_y / mouse_x relative to that pane);
# everywhere else the click does what tmux does by default (select the pane, pass the click on)
tmux bind-key -n MouseDown1Pane if -F -t = '#{==:#{@label},SIDEBAR}' \
  "run-shell -b -t = \"'$D/ws.sh' click #{mouse_y} #{mouse_x} '#{client_name}' '#{pane_id}' >/dev/null 2>&1 || true\"" \
  "select-pane -t = ; send-keys -M ; if -F -t = '#{==:#{@shared},DASHBOARD}' \"run-shell -b -t = \\\"'$D/ws.sh' dash-click #{mouse_y} #{mouse_x} '#{client_name}' '#{pane_id}' >/dev/null 2>&1 || true\\\"\""
# (a click in the dashboard also goes to ws.sh dash-click: its "✓ allow" / "▶ run" buttons)
# the wheel over the boards bar or a placeholder does nothing (copy-mode would freeze them until `q`);
# every other pane keeps what tmux 3.8 binds by default
tmux bind-key -n WheelUpPane if -F -t = '#{||:#{==:#{@label},SIDEBAR},#{!=:#{@slot},}}' '' \
  "if -F '#{||:#{alternate_on},#{pane_in_mode},#{mouse_any_flag}}' 'send-keys -M' 'copy-mode -e'"
for k in 1 2 3 4 5 6 7 8 9; do   # Ctrl-b 1..9 = n-th board of the bar
  tmux bind-key $k run-shell -b "'$D/ws.sh' switch-n $k '#{client_name}' >/dev/null 2>&1 || true"
done
# the live sidebar / dashboard / CRM box follow the window to whatever board it shows (Ctrl-b s, Ctrl-b ( ) too)
tmux set-hook -t $S client-session-changed "run-shell -b \"'$D/ws.sh' sync '#{client_name}' >/dev/null 2>&1 || true\""
tmux set-hook -t $S client-attached "run-shell -b \"'$D/ws.sh' sync '#{client_name}' >/dev/null 2>&1 || true\""
tmux set -t $S @styled 1
tmux bind-key C display-popup -E -w 74 -h 38 -T ' Panels ' "'$D/crmdash.sh' -w"
# move / resize modes (arrows), dashboard locked
tmux bind-key m switch-client -T move
tmux bind-key r switch-client -T resize
typeset -A arrow=(Left L Right R Up U Down D)
for k d in ${(kv)arrow}; do
  tmux bind-key -T move $k "run-shell \"$B '$D/move.sh' $d\" ; switch-client -T move"
  tmux bind-key -T resize $k "resize-pane -$d 3 ; run-shell \"$B '$D/lock.sh' check\" ; switch-client -T resize"
done
for k in Escape q Enter; do tmux bind-key -T move $k switch-client -T root; tmux bind-key -T resize $k switch-client -T root; done
tmux set -t $S focus-events on
# focus alone never clears an alert (window switch, tab already selected): only a key or click does.
# Coming back to the window is not input: stamp it (+1 s: the focus event moves session_activity after this hook).
# The dashboard's 2 s tick then clears an alert once a key or click lands in its tab.
tmux set-hook -t $S client-focus-in "run-shell \"tmux set -t '#{session_name}' @focus_at \$(( \$(date +%s) + 1 ))\""
tmux set-hook -u -t $S pane-focus-in
# the file viewer's windows follow their tab (view.py sync): shown with it, hidden when another tab or board is selected.
# Nothing runs while no viewer server exists. Own hook slots ([70]): the hooks above and below keep theirs.
VS=${MT_STATE:-$HOME/.config/tmux-board/state}/view/server.json
for h in window-pane-changed session-window-changed client-session-changed client-focus-in; do
  tmux set-hook -t $S "${h}[70]" "run-shell -b \"[ -e '$VS' ] && '$D/view.py' sync >/dev/null 2>&1 || true\""
done
tmux set-hook -t $S after-resize-pane "run-shell \"$B '$D/lock.sh' check\""
tmux set-hook -t $S window-resized "run-shell \"'$D/layout.sh' resize #{session_name}\""
tmux set -t $S status-left-length 60
tmux set -t $S status-left '#{?#{==:#{client_key_table},move},#[bg=colour208 fg=colour16 bold] MOVE ←↑↓→ swap · Esc done #[default] ,}#{?#{==:#{client_key_table},resize},#[bg=colour33 fg=colour231 bold] RESIZE ←↑↓→ · Esc done #[default] ,}#{?#{==:#{client_key_table},root},#[fg=colour245] ^b m move · ^b r resize ,}'


# ---- drag and drop: grab a tab by its title row (title text and the line next to it, one text row tall),
# release on another tab: they swap. Drags on other borders still resize. The dashboard never moves.
TITLE='#{&&:#{&&:#{==:#{mouse_y},#{e|-:#{pane_top},1}},#{&&:#{!=:#{@label},DASHBOARD},#{!=:#{pane_floating_flag},1}}},#{&&:#{!=:#{@label},SIDEBAR},#{==:#{@slot},}}}'
tmux bind-key -n MouseDown1Border "select-pane -t = ; set -gu @pdrag"   # grabbing a border starts a fresh drag
# right click on a name = rename it: a tab's title row, the dashboard's title row and the right end of the status bar (this
# board), a board in the boards bar (ws.sh rclick). Inside a tab the right click stays the hand-over note.
# (tmux tells which pane a border click belongs to, not where it was: the line between two columns counts as the tab on its left)
TROW='#{&&:#{!=:#{pane_floating_flag},1},#{&&:#{==:#{@slot},},#{!=:#{@label},SIDEBAR}}}'
RTAB="run-shell -b -t = \"tmux display-popup -c '#{client_name}' -E -w 64 -h 8 -T ' ✎ Rename tab ' \\\"$B /usr/bin/python3 '$D/rename.py' '#{pane_id}'\\\" >/dev/null 2>&1 || true\""
RBOARD="run-shell -b \"'$D/ws.sh' rename '#{session_name}' '#{client_name}' >/dev/null 2>&1 || true\""
tmux bind-key -n MouseDown3Border if -F -t = "$TROW" "if -F -t = '#{==:#{@label},DASHBOARD}' { $RBOARD } { $RTAB }"
tmux bind-key -n MouseDown3StatusRight if -F '#{==:#{mouse_status_range},mic}' '' "$RBOARD"
# a drag that STARTED in a pane (text selection, or the app's own) goes on when the pointer crosses a border:
# @pdrag is set by the first pane-drag event and cleared when the drag ends or a border is grabbed, so such a drag never resizes or moves a tab
tmux bind-key -n MouseDrag1Border if -F '#{||:#{@drag_src},#{@pdrag}}' '' \
  "if -F -t = '$TITLE' \"set -g @drag_src '#{pane_id}' ; display-message 'Moving #{@label}: release on another tab'\" 'resize-pane -M'"
# while a tab is being carried, don't start a text selection in the panes it passes over
tmux bind-key -n MouseDrag1Pane if -F '#{@drag_src}' '' \
  "set -g @pdrag 1 ; if -F '#{||:#{pane_in_mode},#{mouse_any_flag}}' 'send-keys -M' 'copy-mode -M'"
# a text selection released outside its own tab (border, other tab, title row, status bar) is copied too:
# tmux only copies when the release lands in the selecting pane, which is still the active one
COPYSEL="if -F -t '{active}' '#{selection_present}' \"send-keys -t '{active}' -X copy-pipe-and-cancel\""
for w in Border Pane; do
  tmux bind-key -n MouseDragEnd1$w if -F '#{@drag_src}' \
    "run-shell \"$B '$D/tabs.sh' drop #{@drag_src} #{mouse_x} #{mouse_y}\" ; set -gu @drag_src ; set -gu @pdrag" \
    "set -gu @pdrag ; $([[ $w == Pane ]] && print 'send-keys -M' || print 'set -gu @drag_src') ; $COPYSEL"
done
for w in Status StatusLeft StatusRight StatusDefault; do tmux bind-key -n MouseDragEnd1$w "set -gu @pdrag ; set -gu @drag_src ; $COPYSEL"; done
# frame row above the status line: carries the bottom edge of outlined boxes (alerts.sh writes @frame)
tmux set -t $S status 2
tmux set -t $S 'status-format[0]' '#[fill=default bg=default]#{@frame}'
tmux set -t $S 'status-format[1]' "$(command tmux show -gv 'status-format[0]')"
send
