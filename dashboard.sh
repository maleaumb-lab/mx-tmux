#!/bin/zsh
# Control board. ONE process per tmux server: its pane sits in the dashboard slot of the board on screen
# (ws.sh moves it there on every switch), so it works out its board on every tick.
# The helpers it starts get /dev/null, not its terminal: a zsh that starts while the terminal closes waits for ever for it.
# Tick: 2 s while a tab works or you were active in the last minute, else 5 s; a key (ws.sh sends one) redraws at once.
B=$'\e[1m'; G=$'\e[38;5;245m'; N=$'\e[0m'; Y=$'\e[38;5;220m'
GRN=$'\e[38;5;41m'
IN=$'\e[48;5;160;38;5;231;1m'    # red badge   = needs input (question/permission before the task)
RV=$'\e[48;5;33;38;5;231;1m'     # blue badge  = ready for review (something was produced)
SD="${MT_STATE:-$HOME/.config/tmux-board/state}"; R=${0:A:h}; source "$R/mt.zsh"
(( $+functions[mt_stamp] )) || { sleep 1; exec "${0:A}"; }   # update in progress (mt.zsh not written yet): try again, never run half-loaded
SETTINGS=${MT_SETTINGS:-$HOME/.config/multitasktmux/settings.json}
SOCK=$(tmux display -p -t "$TMUX_PANE" "#{socket_path}")
tput civis; trap 'tput cnorm' EXIT; clear
hbar() { local p=${1%.*} f; f=$(( (p + 8) / 17 )); (( f > 6 )) && f=6; local c=$GRN; (( p >= 70 )) && c=$Y; (( p >= 90 )) && c=$'\e[38;5;203m'; printf "%s%s\e[38;5;240m%s${N}" "$c" "${(l:$f::█:)}" "${(l:$((6-f))::░:)}"; }
left() { local s=$(( $1 - EPOCHSECONDS )); (( s <= 0 )) && { echo "now"; return; }; (( s >= 86400 )) && echo "$((s/86400))d $(( s%86400/3600 ))h" || echo "$((s/3600))h $(( s%3600/60 ))m"; }
usage_block() {
  local u="$SD/usage.json" l5 r5 l7 r7 out=""
  # Context is per session: each tab's own status line shows it (statusline-tee.sh).
  [[ -f $u ]] || { print -r -- "$out ${G}Claude usage n/a${N}\n"; return; }
  read -r l5 r5 l7 r7 <<< "$(jq -r '[.rate_limits.five_hour.used_percentage // -1, .rate_limits.five_hour.resets_at // 0, .rate_limits.seven_day.used_percentage // -1, .rate_limits.seven_day.resets_at // 0] | @tsv' $u)"
  (( ${l5%.*} >= 0 )) && out+=" Claude 5h   $(hbar $l5) ${(l:3:)${l5%.*}}% ${G}(resets in $(left $r5))${N}\n"
  (( ${l7%.*} >= 0 )) && out+=" Claude week $(hbar $l7) ${(l:3:)${l7%.*}}% ${G}(resets in $(left $r7))${N}\n"
  print -rn -- "$out"
}
usage_bar() {  # state/usage.bar: usage and machine, for the bottom of the boards bar while the dashboard is hidden (sidebar.sh starts no process for them)
  local out="" l5 r5 l7 r7 a b c d
  [[ -f $SD/usage.json ]] && read -r l5 r5 l7 r7 <<< "$(jq -r '[.rate_limits.five_hour.used_percentage // -1, .rate_limits.five_hour.resets_at // 0, .rate_limits.seven_day.used_percentage // -1, .rate_limits.seven_day.resets_at // 0] | map(floor) | @tsv' "$SD/usage.json" 2>/dev/null)"
  [[ -n $l7 ]] && out+="lim|Claude 5h|$l5|$r5"$'\n'"lim|Claude week|$l7|$r7"$'\n'      # -1: not known now, n/a
  if [[ -f $SD/codex-usage.json ]]; then
    read -r a b c d <<< "$(codex_limits)"
    out+="lim|Codex 5h|$a|$b"$'\n'"lim|Codex week|$c|$d"$'\n'
  fi
  [[ -n $MACH ]] && out+=$MKV
  [[ $shown == 1 ]] && out=""      # the dashboard shows them itself
  [[ $out == "$lastuse" ]] || { print -rn -- "$out" >| "$SD/usage.bar.tmp" && mv -f "$SD/usage.bar.tmp" "$SD/usage.bar" && lastuse=$out; } 2>/dev/null
}
codex_limits() {   # "<5h percent> <reset> <week percent> <reset>", -1 0 when unknown or over: the account's, whatever tab or board (codex-usage.json)
  jq -r 'def limit($key): .rate_limits[$key] | if (.resets_at // 0) > now then [(.used_percentage | floor), (.resets_at | floor)] else [-1, 0] end;
    (limit("five_hour") + limit("seven_day")) | @tsv' "$SD/codex-usage.json" 2>/dev/null || print -- "-1 0 -1 0"
}
codex_ask() {      # Codex says it itself, in the background: every 5 min (MT_USAGE_EVERY), so that the lines are there without a Codex tab
  (( EPOCHSECONDS - ${ASKED:-0} >= ${MT_USAGE_EVERY:-300} )) || return 0
  local bin=${MT_USAGE_BIN:-$("$R/llm.sh" bin codex </dev/null 2>/dev/null)}; ASKED=$EPOCHSECONDS
  [[ -x $bin ]] && /usr/bin/python3 -I "$R/codex_usage.py" refresh "$SD/codex-usage.json" "$bin" </dev/null >/dev/null 2>&1 &!
}
codex_usage() {   # the same two gauges as Claude
  [[ -f $SD/codex-usage.json ]] || return 0
  local p5 r5 p7 r7 out=""
  read -r p5 r5 p7 r7 <<< "$(codex_limits)"
  if [[ $p5 == <-> ]]; then out+=" Codex 5h    $(hbar $p5) ${(l:3:)p5}% ${G}(resets in $(left $r5))${N}\n"; else out+=" Codex 5h    ${G}n/a${N}\n"; fi
  if [[ $p7 == <-> ]]; then out+=" Codex week  $(hbar $p7) ${(l:3:)p7}% ${G}(resets in $(left $r7))${N}\n"; else out+=" Codex week  ${G}n/a${N}\n"; fi
  print -rn -- "$out"
}
legend() {  # legend <width> <rows left> : the cheatsheet. Each group says how it is done ("Click", "Ctrl-b then", "Type"),
             # wraps at " · " so no label is cut by the frame, and is cut to the rows left so the frame is never lost for it
  local w=$1 room=${2:-99} line it head grp n=0 plain; local -a items out
  local -a groups=(
    "Click in a tab's title bar:|◉ float tab|⌃⌄ move|▷ start Claude / ChatGPT / another AI|✎ rename|+ new tab|− minimize (back: ↗ in the boards bar)|⇱ own board|✕ close|⇱ ✕ click twice"
    "Press Ctrl-b, then:|z zoom|d leave (boards stay)|1-9 board n|C panels box|G settings|L model look"
    "Type in a shell:|board add|board rm|board (come back)"
  )
  out=(" ${B}SHORTCUTS CHEATSHEET${N}")
  for grp in $groups; do
    items=("${(@s:|:)grp}"); head=$items[1]; shift items
    line="${Y}${head}${N}${G}"; plain=${#head}
    for it in $items; do
      if (( plain + 3 + ${#it} <= w )); then
        [[ $plain == ${#head} ]] && { line+=" $it"; (( plain += 1 + ${#it} )); } || { line+=" · $it"; (( plain += 3 + ${#it} )); }
      else out+=(" ${line}${N}"); line="${G}  $it"; plain=$(( 2 + ${#it} )); fi
    done
    out+=(" ${line}${N}")
  done
  for line in $out; do (( n++ < room )) || break; print -rn -- "${line}\n"; done
}
# ago <epoch> : AGO = "12s" / "5m" / "3h"; IDLE = "idle 1d 3h" once it is more than 24 h, else "" (no process started)
ago() { local s=$(( EPOCHSECONDS - $1 )); mt_idle $s; IDLE=$REPLY; (( s < 60 )) && AGO="${s}s" || { (( s < 3600 )) && AGO="$((s/60))m" || AGO="$((s/3600))h"; }; }
typeset -A PC TN   # per model: its colour, its tabs on every board
colours() {  # one settings read for every colour, and only again when the settings change
  local -a v; v=("${(@f)$("$R/settings.sh" get-many colours.input colours.review colours.working colours.highlight actions.enabled llm_look.enabled </dev/null)}")
  ACT_ON=$v[5]   # the "✓ allow" / "▶ run" buttons (act.py)
  IN=$'\e[48;'"$(mt_sgr "$v[1]" '5;160');38;5;231;1m"; RV=$'\e[48;'"$(mt_sgr "$v[2]" '5;27');38;5;231;1m"
  GRN=$'\e[38;'"$(mt_sgr "$v[3]" '5;41')m"; HL=$(mt_sgr "$v[4]" '5;220')
  PC=()   # model look: the provider word of a row in its product's colour
  local m; [[ $v[6] == true ]] && for m in $MT_LLMS; do PC[$m]=$'\e[1;38;'"$(mt_sgr "$MT_LOOK[$m.acc]" '5;255')m"; done; true
}
OKB=$'\e[48;5;28;38;5;231;1m'; ACT_ON=true; lastuse=$'\x00'; NBTN=$'\e[48;5;238;38;5;231;1m'; lastmap=$'\x00'
# machine: CPU = share of all cores in use (ps, about 25 ms), GPU = Apple GPU "Device Utilization %" (ioreg, no sudo).
# Read every 3rd tick at most; MACH = "CPU 20% · GPU 11% · Load 2.7 · Batt 24%"
NCPU=$(/usr/sbin/sysctl -n hw.ncpu 2>/dev/null); [[ $NCPU == <-> ]] || NCPU=1; MACH=""; mtick=0
machine() {
  (( mtick++ % 3 == 0 )) || [[ -z $MACH ]] || return 0
  local cpu gpu load batt
  cpu=$(ps -A -o %cpu= 2>/dev/null | awk -v n=$NCPU '{s+=$1} END {v=s/n; if (v>100) v=100; printf "%.0f", v}')
  gpu=$(/usr/sbin/ioreg -r -d 1 -c IOAccelerator 2>/dev/null | grep -o '"Device Utilization %"=[0-9]*' | head -1); gpu=${gpu##*=}
  load=$(/usr/sbin/sysctl -n vm.loadavg | awk '{print $2}'); batt=$(pmset -g batt | grep -o '[0-9]*%' | head -1)
  MKV="kv|CPU|${cpu:-?}%${gpu:+|GPU|${gpu}%}"$'\n'"kv|Load|${load}|Batt|${batt}"$'\n'      # for the boards bar
  MACH="CPU ${cpu:-?}%${gpu:+ · GPU ${gpu}%} · Load ${load} · Batt ${batt}"
}
totals() {   # tabs per model (Claude and ChatGPT always, the others when there are any), tabs at work
  local m; REPLY="${G}boards${N}"
  for m in $MT_LLMS; do [[ $m == (claude|codex) || -n $TN[$m] ]] && REPLY+=" ${PC[$m]}${MT_LOOK[$m.mark]}${TN[$m]:-0}${N}"; done
  REPLY+=" ${GRN}●${tw}${N}"
}
SELF=${0:A}; mt_stamp "$SELF"; BORN=$REPLY; mt_lib_stamp "$R/mt.zsh"; LIB=$REPLY; seen=""; lastkey=""; sep=$'\x1f'
while true; do
  mt_stamp "$SELF"; a=$REPLY; mt_lib_stamp "$R/mt.zsh"
  [[ $a == "$BORN" && $REPLY == "$LIB" ]] || exec "$SELF"   # the board was updated: restart with the new code
  mt_stamp "$SETTINGS"; now=$REPLY; mt_stamp "$R/defaults.json"; now+="/$REPLY"; [[ $now == "$seen" ]] || { colours; seen=$now; }
  # the board this pane is on right now
  IFS=$sep read -r S layout tn shown wl <<< "$(tmux display -p -t "$TMUX_PANE" "#{session_name}$sep#{@layout}$sep#{@task_name}$sep#{window_active}$sep#{window_layout}" 2>/dev/null)"
  [[ -n $S ]] || { sleep 2; continue; }
  # hidden (settings.sh height 0): this pane sits in a window of its own; it keeps feeding the bar, the labels and the alerts, and draws nothing
  [[ $shown == 1 ]] || wl=$(tmux display -p -t "=$S:" '#{window_layout}' 2>/dev/null)
  [[ -n $MT_TICK_LOG ]] && print -r -- "tick $EPOCHSECONDS $S" >> "$MT_TICK_LOG"   # tests only
  rows=""; ni=0; nr=0; nw=0; key=""; anyw=0; lastact=0; dmap=""; TN=(); tw=0; titles=""
  while IFS='|' read -r lab id cmd dir act ack vof ving llm ses wact pst sact slot shared fl tty nflag nshow ttl; do
    if [[ $ses == board* ]]; then
      [[ $shared == SIDEBAR ]] || titles+="$id${ttl#* }"$'\n'      # (the bar's title is the face of the mascot: it changes all the time)
      [[ $pst == working ]] && anyw=1
      if [[ $lab == T<-> && -z $slot && -z $shared && -z $vof ]]; then   # totals over every board: Claude tabs, ChatGPT tabs, tabs at work
        t=$llm; [[ $t == $~MT_ANY ]] || case $cmd in claude|[0-9]*.[0-9]*) t=claude ;; codex) t=codex ;; gemini|agy) t=gemini ;; grok) t=grok ;; *) t="" ;; esac
        [[ -n $t ]] && TN[$t]=$(( ${TN[$t]:-0} + 1 ))
        [[ $pst == working ]] && ((tw++))
      fi
      (( sact > lastact )) && lastact=$sact
    fi
    [[ $ses == $S && $wact == 1 ]] || continue
    key+="$id$fl "
    [[ -n $vof ]] && continue   # placeholder of a popped-out tab
    [[ $lab == DASHBOARD || $lab == SIDEBAR || $lab == NOTE || -z $lab || -n $slot ]] && continue   # the boards bar, and the slots of live panes that are elsewhere
    mark=" "; [[ $act == 1 ]] && mark="${Y}▶${N}"
    f="$SD/${id#%}"; st=""; ts=""; note=""
    if [[ $llm != $~MT_ANY ]]; then
      case $cmd in
        claude|[0-9]*.[0-9]*) llm=claude ;;
        codex) llm=codex ;;
        gemini|agy) llm=gemini ;;
        grok) llm=grok ;;
        *) llm="" ;;
      esac
    fi
    provider=""
    if [[ -n $llm ]]; then
      local_context=$(jq -r '.context_window.used_percentage | select(type == "number" and . >= 0 and . <= 100) | floor' "$f.status.json" 2>/dev/null)
      [[ -n $local_context ]] && local_context="${local_context}%" || local_context="n/a"
      local_context="ctx $local_context"
      case $llm in
        claude) provider=Claude ;;
        codex) provider=Codex ;;
        perplexity) provider=Perplexity   # what this tab used of the plan, instead of the context
          local_context=$(jq -r '.credits | select(type == "number")' "$f.status.json" 2>/dev/null)
          [[ -n $local_context ]] && local_context+=" cr" ;;
        *) provider=$MT_LOOK[$llm.name]; local_context="" ;;
      esac
      pcol=$PC[$llm]
    fi
    if [[ -z $provider && $cmd == (zsh|bash|sh|fish) ]]; then
      [[ -e $f || -e $f.status.json ]] && rm -f "$f" "$f.status.json" 2>/dev/null
      if [[ $shared == CRM ]]; then line="${G}○ Panels box${N}"
      else
        mt_tty_time "$tty"; mt_idle $(( REPLY > 0 ? EPOCHSECONDS - REPLY : 0 ))   # a shell: idle since its terminal last moved
        line="${G}${REPLY:-○ shell}${N}"
      fi
    elif [[ -f $f ]]; then
      IFS='|' read -r st ts note < "$f"
      [[ $ts == <-> ]] || ts=$EPOCHSECONDS
      ago $ts
      case $st in
        input)   ((ni++)); line="${IN} ✋ NEEDS INPUT ${N} ${note} ${AGO}" ;;
        review)  if [[ $ack == 1 ]]; then line="${G}${IDLE:-✔ seen $AGO}${N}"; else ((nr++)); line="${RV} ✔ REVIEW ${N} ${note} ${IDLE:-$AGO}"; fi ;;
        working) ((nw++)); line="${GRN}● working${N} ${AGO}" ;;
        *)       line="${G}${IDLE:-○ ready}${N}" ;;
      esac
      under=""
      if [[ $st == (input|review) && -r $f.last ]]; then   # what the tab wants (mt_last.py); a button when act.py can apply it
        lid="" lkind="" ltext=""; IFS=$'\t' read -r lid lkind ltext lprobe < "$f.last"
        ltext=${ltext//\\/∖}; (( ${#ltext} > 44 )) && ltext="${ltext[1,43]}…"
        if [[ $lkind == permission && $ACT_ON != false ]]; then under="${G}${lab}${N} ${OKB} ✓ allow ${N} ${ltext}"; dmap+="$lab|$id|$lid"$'\n'
        elif [[ $lkind == git && $ACT_ON != false ]]; then under="${G}${lab}${N} ${OKB} ▶ run ${N} ${ltext}"; dmap+="$lab|$id|$lid"$'\n'
        elif [[ $st == input || $ack != 1 || $lkind == git ]]; then under="${G}${ltext}${N}"; fi
      fi
    else
      if [[ $llm == (gemini|grok) ]]; then line="${G}○ open${N}"   # an agy or grok started by hand: the board knows it runs, not what it does
      elif [[ -n $provider ]]; then line="${G}○ starting${N}"
      else line="${G}○ ${cmd}${N}"; fi
    fi
    [[ -n $ving ]] && line="${line} ${Y}◉${N}"
    if [[ -n $provider ]]; then
      rows+=" $mark ${B}${lab}${N} ${pcol}${provider}${N} ${line} ${G}${local_context:+$local_context }${dir:t}${N}\n"
    else
      rows+=" $mark ${B}${lab}${N} ${line} ${G}${dir:t}${N}\n"
    fi
    if [[ -n $under ]]; then      # its own row: the tab's line, with its button
      rows+="      ${under}\n"
    fi
    under=""
    if [[ $nflag == 1 && -r $SD/${id#%}.note ]]; then   # this tab has a hand-over note: one show / hide button for its card (note.sh toggle)
      [[ $nshow == 1 ]] && under=shown || under=hidden
      rows+="      ${B}${lab}${N} ${NBTN} 📝 Note: $under ${N}\n"; under=""
      dmap+="$lab|$id|NOTE"$'\n'
    fi
  done < <(tmux list-panes -a -F '#{@label}|#{pane_id}|#{pane_current_command}|#{pane_current_path}|#{pane_active}|#{@ack}|#{@view_of}|#{@viewing}|#{@llm}|#{session_name}|#{window_active}|#{@state}|#{session_activity}|#{@slot}|#{@shared}|#{pane_floating_flag}|#{pane_tty}|#{@note_flag}|#{@note_show}|#{pane_title}' 2>/dev/null | sort -V)
  # a tab that shows a session of Claude Code's background service takes over its state (mt_bg.py): looked at when a title or a session record changed
  for f in ${MT_CLAUDE_SESSIONS:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions}/*.json(N); do mt_stamp "$f"; titles+="$REPLY "; done
  [[ $titles == "$lasttitles" ]] || { lasttitles=$titles; [[ -n $MT_TICK_LOG ]] && print -r -- "bg" >> "$MT_TICK_LOG"; /usr/bin/python3 -I "$R/mt_bg.py" sync </dev/null >/dev/null 2>&1; }
  # helpers handed to the other model (agent.py): one row each while they run, and for 10 min after.
  # Python only starts when state/agents/ holds something that changed in the last 2 h.
  recent=($SD/agents/*(Nmh-2) $SD/agents/*/*(Nmh-2))
  (( $#recent )) && [[ -n $MT_TICK_LOG ]] && print -r -- "agents" >> "$MT_TICK_LOG"
  helpers=""; (( $#recent )) && helpers=$(/usr/bin/python3 -I "$R/agent.py" rows "$SOCK" 2>/dev/null | sed 's/$/\\n/' | tr -d '\n')
  rows+=$helpers
  machine; codex_ask; usage_bar
  [[ $dmap == "$lastmap" ]] || { print -rn -- "$dmap" >| "$SD/dash.map" 2>/dev/null && lastmap=$dmap; }   # what a click on a button means (act.py dash)
  tn=${tn//\\/∖}   # display only: %b would read a backslash as an escape
  if [[ $shown != 1 ]]; then :
  elif [[ $layout == banner ]]; then
    totals
    ub=" ${B}Usage${N}  ${G}$(date '+%H:%M:%S')${N}\n$(usage_block)$(codex_usage)\n ${G}${MACH}${N}"
    bb=" ${Y}${B}${tn:-CONTROL BOARD}${N} ${IN} ${ni} ${N} ${RV} ${nr} ${N} ${GRN}${nw} ●${N}  ${REPLY}\n${rows}"
    if ! { [[ -f $SD/crm_cache.pid ]] && kill -0 $(<$SD/crm_cache.pid) 2>/dev/null; }; then
      ( "$R/crm_cache.sh" </dev/null >/dev/null 2>&1 & )
      for i in {1..12}; do [[ -f $SD/crm_compact.txt ]] && break; sleep 0.1; done   # first start: give the CRM a moment
    fi
    cb=$(cat "$SD/crm_compact.txt" 2>/dev/null || print " Panels loading…")
    tput cup 0 0
    { printf "%b" "$ub"; printf '\x1e'; printf "%b" "$bb"; printf '\x1e'; print -r -- "$cb"; } | /usr/bin/python3 "$R/banner_render.py" $(( $(tput cols) - 2 )) $(tput lines) | /usr/bin/python3 "$R/frame.py" $(tput cols) $(tput lines) none
    tput ed
  else
    out=" ${Y}${B}CONTROL BOARD${N}${tn:+  ${B}${tn}${N}}  $(date '+%H:%M:%S')\n"
    totals
    out+=" ${IN} ${ni} input ${N} ${RV} ${nr} review ${N} ${GRN}${nw} working${N}  ${REPLY}\n\n${rows}"
    out+="\n$(usage_block)$(codex_usage)"
    out+="\n ${G}${MACH}${N}\n"
    used=$(( ${#${(@f)"$(printf '%b.' "$out")"}} - 1 ))   # rows the frame already holds; the cheatsheet gets what is left
    out+="$(legend $(( $(tput cols) - 4 )) $(( $(tput lines) - 2 - used )))"
    tput cup 0 0; printf "%b" "$out" | /usr/bin/python3 "$R/frame.py" $(tput cols) $(tput lines) none; tput ed
  fi
  # the lock and the labels only need another look when the layout or the pane list changed since the last tick
  key="$S|$wl|$key"
  if [[ $key != "$lastkey" ]]; then
    lastkey=$key
    [[ -n $MT_TICK_LOG ]] && print -r -- "relabel $S" >> "$MT_TICK_LOG"
    BOARD=$S "$R/lock.sh" check </dev/null >/dev/null 2>&1
    BOARD=$S "$R/relabel.sh" </dev/null >/dev/null 2>&1   # labels + ✕ for new floating panes
    for np in ${(f)"$(tmux list-panes -s -t "$S" -f '#{==:#{@note_show},1}' -F '#{pane_id}' 2>/dev/null)"}; do "$R/note.sh" sync $np </dev/null >/dev/null 2>&1; done   # note cards follow their tab
  fi
  "$R/alerts.sh" apply </dev/null >/dev/null 2>&1       # safety net: alerts follow state even if a hook was missed (one scan for every board)
  if (( anyw || EPOCHSECONDS - lastact < ${MT_ACTIVE_WINDOW:-60} )); then wait=2; else wait=5; fi
  [[ -n $MT_TICK_LOG ]] && print -r -- "wait $wait" >> "$MT_TICK_LOG"
  read -t $wait -k 1 -s woke
done
