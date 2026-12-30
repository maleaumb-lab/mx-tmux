#!/bin/zsh
# sidebar.sh : the left bar. Lists the boards and, under each, its tabs one per row with what each one is doing, in the colours
# from Settings; the board on screen is highlighted. One `tmux list-panes -a` per refresh, no jq / python in the loop.
#  ⌵ Sales            ✎ ▲ ▼  ✕     ⌵ folds the board (> opens it; a folded one shows how many tabs it has); click = switch, ✕ twice = close; on the board on screen: rename, move up / down
#    ▟█▙ T1 Audit  ○ review     a tab: Claude's mascot or the logo of Codex (three columns), $ shell; its label; the name you gave it; its status. Click = go to that tab
#    ▟█▙ T2        ○ input            (what it asks, and the ✋, are in the tab itself and in the notification)
#   ── minimized · 1 ─────     how many; a click lists them, another hides them (hidden to begin with)
#    ▟█▙ Audit               ↗  a minimized tab: its name (or folder), no number, no status; click = back on its board, as the last tab: click its ↗ (the rest of the row does nothing)
#     git: main ●3 ↑2 ↓1 +1        only in a git repository: branch, changed files, ahead / behind, other repositories, pull request
#   + New board
#   ──── 17:12 Mon 28 Dec ────   the time, above the usage
#   Claude 5h  ██░░░░ 30% 4h       at the very bottom: usage, time to reset, the machine (state/usage.bar, from dashboard.sh)
# A bar narrower than 19 columns shows a status as its mark alone. A bar too short for every tab folds boards into one row of counts.
# mt_rows (mt.zsh) decides which row shows what; `ws.sh click` reads the same map, and state/bar.map (written here) for
# what was really drawn (buttons). `sidebar.sh frame` prints one frame and exits (tests).
# Git never runs here: gitbar.py refreshes state/git.<board> in the background (30 s per repository, and after a switch).
export PATH=/opt/homebrew/bin:/usr/bin:/bin
R=${0:A:h}; source "$R/mt.zsh"
(( $+functions[mt_stamp] )) || { sleep 1; exec "${0:A}"; }   # update in progress (mt.zsh not written yet): try again, never run half-loaded
SD=${MT_STATE:-$HOME/.config/tmux-board/state}
SETTINGS=${MT_SETTINGS:-$HOME/.config/multitasktmux/settings.json}
N=$'\e[0m'; G=$'\e[38;5;245m'; K=$'\e[K'
YL=$'\e[38;5;220m'; DIM=$'\e[38;5;250m'
zmodload -F zsh/files b:zf_mv b:zf_rm 2>/dev/null
typeset -A GIT_ASKED; GIT_ON=true; MAP=""; LASTMAP=$'\x00'
load2() {  # the bar's own switches (one more settings read, only when the settings change)
  GIT_ON=$("$R/settings.sh" get git.enabled </dev/null)
  [[ $GIT_ON == false ]] && zf_rm -f $SD/git.board*(N) 2>/dev/null
  true
}
save_map() {  # state/bar.map: the buttons of the frame just drawn ("row|ctl|board|first column|step", "row|min|tab|first column")
  [[ $MAP == "$LASTMAP" ]] && return 0
  print -rn -- "$MAP" >| $SD/bar.map.tmp 2>/dev/null && zf_mv -f $SD/bar.map.tmp $SD/bar.map 2>/dev/null && LASTMAP=$MAP
}
# ↗ of the minimized tabs: grey, blue like ⇱ under the mouse (app/hover names it in @hover)
typeset -A ARROW SPOT; HOVER=""; LASTARROWS="-"; LASTSPOTS="-"
arrow() { local c=$G; [[ $HOVER == "$TMUX_PANE-r$1" ]] && c=$'\e[38;5;39m'; REPLY="$c$2 ↗ "$'\e[0m'; }   # arrow <row> <tint of the row>
# ✎ ▲ ▼ ✕ of the boards: grey, in colour under the mouse. SPOT[<row>:<n>] = "<first column>:<last>:<colour of the row>:<what is drawn there>" (n: 0 ✎, 1 ▲, 2 ▼, 3 ✕)
spot() {  # spot <row> <n> : REPLY = that icon as it looks now
  local -a f=("${(@s.:.)SPOT[$1:$2]}"); local c=$G; (( $2 == 3 )) && c=$'\e[38;5;241m'
  if [[ $HOVER == "$TMUX_PANE-r$1.$2" ]]; then case $2 in 0) c=$HI ;; 3) c=$'\e[38;5;203m' ;; *) c=$'\e[38;5;39m' ;; esac; fi
  REPLY="$f[3]$c$f[4]"$'\e[0m'
}
arrows() {  # the mouse moved on or off a ↗ or an icon of a board: only those are redrawn
  local y o=""; HOVER=$(tmux show -gv @hover 2>/dev/null)
  for y in ${(k)ARROW}; do arrow $y "$ARROW[$y]"; o+=$'\e['"$(( y + 1 ));$(( OWN_W - 2 ))H$REPLY"; done
  for y in ${(k)SPOT}; do spot ${y%:*} ${y#*:}; o+=$'\e['"$(( ${y%:*} + 1 ));$(( ${SPOT[$y]%%:*} + 1 ))H$REPLY"; done
  print -rn -- "$o"
}
tell_arrows() {  # where they are, for the hover helper: @arrows "<row> ...", @icons "<row>:<n>:<first column>:<last> ..."
  local a="${(on)${(k)ARROW}}" k b=""; local -a f
  for k in ${(on)${(k)SPOT}}; do f=("${(@s.:.)SPOT[$k]}"); b+="$k:$f[1]:$f[2] "; done
  [[ $a == "$LASTARROWS" && $b == "$LASTSPOTS" ]] && return 0
  tmux set -p -t "$TMUX_PANE" @arrows "$a" \; set -p -t "$TMUX_PANE" @icons "$b" 2>/dev/null; LASTARROWS=$a LASTSPOTS=$b
}
git_refresh() {  # git_refresh <forced 0|1> : ask gitbar.py (background) about the boards whose git line is old or whose tab moved
  local force=$1 s ttl now=$EPOCHSECONDS; local -a ask
  [[ $GIT_ON == false ]] && return 0
  for s in $BOARDS; do
    [[ -n ${B_DIR[$s]} ]] || continue
    ttl=30; [[ ${B_GIT[$s]} == *\|1 ]] && ttl=120
    if (( now - ${${B_GIT[$s]%%\|*}:-0} >= ttl )) || [[ ${B_GITDIR[$s]} != ${B_DIR[$s]} ]] || { (( force )) && [[ $s == $HERE ]] }; then
      (( now - ${GIT_ASKED[$s]:-0} >= (force ? 2 : 10) )) || continue   # an answer is on its way
      GIT_ASKED[$s]=$now; ask+=(--board $s "${B_DIR[$s]}" "${(@f)B_DIRS[$s]}")
    fi
  done
  (( $#ask )) || return 0
  [[ -n $MT_TICK_LOG ]] && print -r -- "gitbar ${ask[*]}" >> "$MT_TICK_LOG"   # tests only
  /usr/bin/python3 -I "$R/gitbar.py" "$SD" "${TMUX_PANE:--}" $force "${ask[@]}" </dev/null >/dev/null 2>&1 &!
}
bgcode() {  # tmux colour name of a fill shade -> SGR background
  case $1 in colour<->) print -r -- "48;5;${1#colour}" ;; *) print -r -- "48;5;235" ;; esac
}
load() {  # one settings read (2 extra for the shades), again only when the settings file changes
  local -a v; v=("${(@f)$("$R/settings.sh" get-many colours.highlight colours.input colours.review colours.working alerts.enabled alerts.input.fill alerts.input.blink alerts.review.fill alerts.review.blink llm_look.enabled </dev/null)}")
  HI=$'\e[1;38;'"$(mt_sgr "$v[1]" '5;220')m"
  IN=$'\e[1;38;'"$(mt_sgr "$MT_LOOK[claude.ask]" '5;196')m"      # the red of the mascot that needs you
  mt_review "$v[3]"; RV=$'\e[1;38;'"$(mt_sgr "$REPLY" '5;75')m"; WK=$'\e[38;'"$(mt_sgr "$v[4]" '5;41')m"
  EN=$v[5] F_input=$v[6] F_review=$v[8] LKE=$v[10]
  RVF=${RV/1;/}      # the same blue, not bold (bold smears the mascot)
  LCA=$'\e[38;'"$(mt_sgr "$MT_LOOK[claude.ask]" '5;196')m"
  LCL=$'\e[38;'"$(mt_sgr "$MT_LOOK[claude.acc]" '5;173')m"; LCX=$'\e[38;'"$(mt_sgr "$MT_LOOK[codex.acc]" '5;255')m"
  SH_input=$'\e['"$(bgcode "$("$R/settings.sh" shade input </dev/null)")m"; SH_review=$'\e['"$(bgcode "$("$R/settings.sh" shade review </dev/null)")m"
}
status() {  # status <status> <seen> : ST_T its text, ST_C its colour ("" = grey), ST_BG the row's tint
  local st=$1 seen=$2 hot=0; ST_T="" ST_C=$G ST_BG=""
  case $st in
    input)   ST_T="○ input"; ST_C=$IN; hot=$(( ! seen )) ;;
    review)  ST_T="○ review"; ST_C=$RV; hot=1 ;;
    working) ST_T="○ working"; ST_C=$WK ;;
    shell)   ST_T="○ shell" ;;
    run:*)   ST_T="○ ${st#run:}" ;;
    idle:*)  mt_idle ${st#idle:}; ST_T="○ $REPLY"; (( ${#ST_T} > SW )) && ST_T=${ST_T% *}; (( ${#ST_T} > SW )) && ST_T="○ ${ST_T##* }" ;;   # less room: "○ idle 12d", "○ 12d"
    *)       ST_T="○ ready" ;;
  esac
  if (( SW < 9 )); then case $st in review) ST_T="✔" ;; working) ST_T="●" ;; *) ST_T="○" ;; esac; fi
  (( hot )) && [[ $EN == true && ${(P)${:-F_$st}} == true ]] && ST_BG=${(P)${:-SH_$st}}; true
}
fit() {  # fit <text> <columns> : REPLY = the text cut (with …) or padded to exactly that many columns
  local w=$(( $2 - 1 )); REPLY=$1; (( w < 0 )) && w=0
  (( ${(m)#REPLY} > $2 )) && REPLY="${(mr:$w:)REPLY}…"
  REPLY=${(mr:$2:)REPLY}
}
summary() {  # summary <board> <width> : one row of counts, when the bar has no room for the board's tabs
  local s=$1 W=$2 plain=3 t; REPLY="   "
  if (( B_IN[$s] > 0 )); then
    REPLY+="${IN} ○${B_IN[$s]} ${N}${bg} "; (( plain += 4 + ${#B_IN[$s]} ))
  fi
  if (( B_RV[$s] > 0 )); then
    REPLY+="${RV} ✔${B_RV[$s]} ${N}${bg} "; (( plain += 4 + ${#B_RV[$s]} ))
  fi
  if (( B_WK[$s] > 0 )); then REPLY+="${WK}●${B_WK[$s]}${N}${bg}"; (( plain += 1 + ${#B_WK[$s]} )); fi
  if (( plain == 3 )); then
    local line2=$REPLY; mt_idle ${B_IDLE[$s]}; t=$REPLY
    if [[ -n $t ]]; then :
    elif (( B_TABS[$s] > 0 && B_SHELLS[$s] == B_TABS[$s] )); then t="○ ${B_TABS[$s]} shell"; (( B_TABS[$s] > 1 )) && t+="s"
    else t="○ ready"; fi
    t=${t[1,$(( W - 3 ))]}; REPLY="${line2}${G}${t}${N}${bg}"; (( plain += ${#t} ))
  fi
  plain=$(( W - plain )); (( plain < 0 )) && plain=0
  REPLY+=${(l:$plain:: :)}
}
usage_row() {  # usage_row <line of USE> <width> : "lim|<name>|<percent>|<reset epoch>" or "kv|<name>|<value>|<name>|<value>" (values start in the same columns); each kind is a block of fixed width in the middle of the bar
  local -a f=("${(@s:|:)1}"); local W=$2 p left t c n lw=11; (( $2 < 28 )) && lw=4
  local m g=3; (( W < 24 )) && g=1
  [[ $f[1] == kv ]] && m=$(( (W - 19 - g) / 2 )) || m=$(( (W - lw - 15) / 2 )); (( m < 1 )) && m=1; m=${(l:$m:: :)}      # the left margin
  if [[ $f[1] == kv ]]; then
    t="$m${(r:5:)f[2]}${(r:5:)f[3]}"; [[ -n $f[4] ]] && { t+=${(l:$g:: :)}; t+="${(r:5:)f[4]}${(r:5:)f[5]}"; }
    fit "$t" $W; REPLY="${G}${REPLY}"; return
  fi
  if [[ $f[1] != lim ]]; then fit " $f[2]" $W; REPLY="${G}${REPLY}"; return; fi
  t=$f[2]; (( W < 28 )) && t=${t#* }; t="$m${(r:$lw:)t} "
  if [[ $f[3] != <-> ]]; then fit "${t}n/a" $W; REPLY="${G}${REPLY}"; return; fi
  p=$f[3]; left=$(( f[4] - EPOCHSECONDS ))
  if (( left <= 0 )); then left=now; elif (( left >= 86400 )); then left="$(( left / 86400 ))d"; elif (( left >= 3600 )); then left="$(( left / 3600 ))h"; else left="$(( left / 60 ))m"; fi
  n=$(( (p + 8) / 17 )); (( n > 6 )) && n=6
  c=$'\e[38;5;41m'; (( p >= 70 )) && c=$YL; (( p >= 90 )) && c=$'\e[38;5;203m'
  local tail=" ${(l:3:)p}% "; fit "$left" $(( W - ${#t} - 6 - ${#tail} ))
  REPLY="${t}${c}${(l:$n::█:)}"$'\e[38;5;240m'"${(l:$(( 6 - n ))::░:)}${N}${tail}${G}${REPLY}"
}
[[ -n $MT_SEED ]] && RANDOM=$MT_SEED      # tests only: the same whistles every time
FACE=$MT_LOOK[claude.mark] STEP=0 FACE_END=0; typeset -a FACE_AT PLAY   # the face of the working Claude tabs, when it changes, where they are drawn
SPIN=$MT_LOOK[codex.mark] TURN=0 SPIN_END=0; typeset -a SPIN_AT          # the same for the logo of the working Codex tabs
face() {  # the next face once the time of this one is over (MT_ANIM, MT_SPIN); only the mascots and logos are redrawn. Nothing works: the normal face
  local y o="" new=0
  if (( ! $#MT_ANIM || ! $#FACE_AT )); then
    [[ $FACE == "$MT_LOOK[claude.mark]" ]] || { FACE=$MT_LOOK[claude.mark] STEP=0 FACE_END=0 new=1; PLAY=(); }
  elif (( EPOCHREALTIME >= FACE_END )); then
    (( STEP++ ))
    if (( STEP > $#PLAY )); then      # a new round
      STEP=1; if (( $#PLAY && RANDOM % 10 == 0 )); then PLAY=($MT_WHISTLE); else PLAY=($MT_ANIM); fi
    fi
    FACE=${PLAY[STEP]%:*}; FACE_END=$(( EPOCHREALTIME + ${PLAY[STEP]##*:} )) new=1
    for y in $FACE_AT; do o+=$'\e['"$y;3H${FACE_C}${MT_SMALL[$FACE]:-$FACE}${N}"; done
  fi
  if (( ! $#MT_SPIN || ! $#SPIN_AT )); then
    [[ $SPIN == "$MT_LOOK[codex.mark]" ]] || { SPIN=$MT_LOOK[codex.mark] TURN=0 SPIN_END=0 new=1; }
  elif (( EPOCHREALTIME >= SPIN_END )); then
    TURN=$(( TURN % $#MT_SPIN + 1 )); SPIN=$MT_SPIN[TURN]; SPIN_END=$(( EPOCHREALTIME + 0.25 )) new=1
    for y in $SPIN_AT; do o+=$'\e['"$y;3H${SPIN_C}${SPIN}${N}"; done
  fi
  (( new )) && print -rn -- "$o"$'\e]2;face '"${(ml:3:)SPIN}${(ml:3:)FACE}"$'\a'     # the title: tmux redraws the title rows, nothing else
  true
}
mark() {  # the icon of the row being drawn: mk its text, mc its colour (reads llm, st and y of frame)
  case $llm in claude) mk=$MT_LOOK[claude.mark] mc=$LCL ;; codex) mk=$MT_LOOK[codex.mark] mc=$LCX ;; *) mk='$' mc=$G ;; esac
  [[ $LKE == true ]] || mc=$G
  if [[ $llm == codex && $LKE == true && -n $MT_LOOK[codex.logo] ]]; then case $st in input) mc=$LCA ;; review) mc=$RVF ;; esac; fi
  [[ $llm == codex && $st == working && $#MT_SPIN -gt 0 ]] && { mk=$SPIN SPIN_C=$mc; SPIN_AT+=($(( y + 1 ))); }
  [[ $llm == claude ]] || return 0
  if [[ $st == working ]]; then mk=${MT_SMALL[$FACE]:-$FACE} FACE_C=$mc; FACE_AT+=($(( y + 1 ))); return 0; fi
  mk=${MT_FACE[${st%%:*}]:-$mk}; mk=${MT_SMALL[$mk]:-$mk}
  if [[ $LKE == true ]] && (( $#MT_FACE )); then case $st in input) mc=$LCA ;; review) mc=$RVF ;; esac; fi
  true
}
typeset -A IDLE
idle_marks() {  # @idle = 1 on a Claude tab where nothing happened for a day (its title sleeps too); tmux is only told what changed
  local s r v; local -a f q
  (( $#MT_FACE )) || return 0
  for s in $BOARDS; do for r in ${(f)B_ROWS[$s]}; do
    f=("${(@ps:\t:)r}"); [[ $f[3] == claude ]] || continue
    v=0; [[ $f[4] == idle:* ]] && v=1
    [[ ${IDLE[$f[2]]} == $v ]] || { IDLE[$f[2]]=$v; q+=(set -p -t $f[2] @idle $v ";"); }
  done; done
  (( $#q )) && tmux "${q[@]}" 2>/dev/null; true
}
frame() {  # frame <width> <height> : draws the rows mt_rows chose, from the model already loaded
  local W=$1 H=$2 out=$'\e[H' i s r row kind y bg num tail name x cx pad n=$#BOARDS avail k
  local gts gb gd ga gh gm gpr gslow suf csuf lab id llm st seen sel nm mk mc NC=0; local -a gplain gcol
  local cnt; local -A R; local SW=$(( W - 10 )) ST_T ST_C ST_BG   # "  <mark> T2  " + status (less the names, when a tab has one)
  MAP=""; FACE_AT=(); SPIN_AT=(); ARROW=() SPOT=(); mt_rows $H
  for s in $BOARDS; do for r in ${(f)B_ROWS[$s]} ${(f)B_MIN[$s]}; do R[${${r#*$'\t'}%%$'\t'*}]=$r; done; done
  # a column for the names of the tabs, as wide as the longest one shown, as far as the status leaves room (none in a narrow bar)
  pad=20; for row in ${(M)ROWS:#tab\|*}; do nm=${R[${row##*|}]}; nm=${"${(@ps:\t:)nm}"[7]}; k=${(m)#nm}
    (( k > NC )) && NC=$k; done
  (( NC > W - pad )) && NC=$(( W - pad )); (( NC < 4 && W < 24 )) && NC=0
  (( NC )) && SW=$(( SW - NC - 1 ))
  for (( y = 0; y < $#ROWS; y++ )); do
    row=${ROWS[y+1]}; kind=${row%%|*}; s=${${row#*|}%%|*}; bg=""
    (( y )) && out+=$'\n'
    case $kind in
      blank) out+=$K ;;
      new) out+="${G} + New board${N}${K}" ;;
      name)   # ⌵ or > (folded), name (board-1, board-2 ... without one), ✎ ▲ ▼ on the board on screen, ✕
        if [[ $EN == true ]]; then
          if [[ $F_input == true ]] && (( B_INU[$s] > 0 )); then bg=$SH_input
          elif [[ $F_review == true ]] && (( B_RV[$s] > 0 )); then bg=$SH_review; fi
        fi
        num="⌵ " cnt=""
        if (( B_FOLD[$s] )); then gcol=(${(f)B_MIN[$s]}); num="> " cnt=" · $(( B_TABS[$s] + $#gcol ))"; fi      # how many tabs are inside, minimized ones too
        tail="" x=0 k="" cx=0
        if (( n > 1 )); then
          if [[ ${B_ARMED[$s]} == 1 ]]; then tail=" ✕ Close? " x=10; else tail=" ✕ " x=3; fi
        fi
        if [[ $s == $HERE ]] && (( x < 10 )); then      # packed in a narrow bar
          if (( W >= 20 )); then k=" ✎ ▲ ▼" cx=6 r=2; elif (( W >= 14 )); then k=" ✎▲▼" cx=4 r=1; fi
          (( cx && n == 1 )) && { k=" ✎ " cx=3; }
          (( cx )) && MAP+="$y|ctl|$s|$(( W - x - cx + 1 ))|$r"$'\n'
        fi
        avail=$(( W - ${#num} - x - cx - ${#cnt} )); name=${B_NAME[$s]}
        (( avail < 4 )) && { (( avail += ${#cnt} )); cnt=""; }      # no room: the name goes first
        (( ${(m)#name} > avail )) && { fit "$name" $avail; name=$REPLY; }
        pad=$(( avail - ${(m)#name} )); (( pad < 0 )) && pad=0
        [[ $s == $HERE ]] && out+="${bg}${G}${num}${HI}${name}${N}${bg}" || out+="${bg}${G}${num}${N}${bg}${name}"
        [[ -n $cnt ]] && out+="${G}${cnt}${N}${bg}"
        out+="${(l:$pad:: :)}"
        # each icon with the blank before it, the same columns a click counts for it (ws.sh)
        if (( cx == 3 )); then SPOT[$y:0]="$(( W - 3 )):$(( W - 1 )):$bg:$k"; spot $y 0; out+=$REPLY
        elif (( cx )); then
          (( r == 1 )) && out+="$bg "
          for i in 0 1 2; do avail=$(( W - x - cx + 1 + r * i )); SPOT[$y:$i]="$(( avail - r + 1 )):$avail:$bg:${k[2 + r * i - r + 1,2 + r * i]}"; spot $y $i; out+=$REPLY; done
        fi
        if (( x == 10 )); then out+=$'\e[48;5;196;38;5;231;1m'"${tail}"; elif (( x == 3 )); then SPOT[$y:3]="$(( W - 3 )):$(( W - 1 )):$bg:$tail"; spot $y 3; out+=$REPLY; fi
        out+=$N ;;
      sum)
        if [[ $EN == true ]]; then
          if [[ $F_input == true ]] && (( B_INU[$s] > 0 )); then bg=$SH_input
          elif [[ $F_review == true ]] && (( B_RV[$s] > 0 )); then bg=$SH_review; fi
        fi
        summary $s $W; out+="${bg}${REPLY}${N}" ;;
      minhead) gcol=(${(f)B_MIN[$s]}); nm="minimized · $#gcol"; k=$(( W - 7 - ${#nm} )); (( k < 0 )) && k=0; out+=$'  \e[38;5;240m── '"${G}${nm}"$' \e[38;5;240m'"${(l:$k::─:)}${N}${K}" ;;
      min)    # its face and its name, on the whole row: no number, no status (the colour of the face tells)
        IFS=$'\t' read -r lab id llm st seen sel nm <<< "${R[${row##*|}]}"
        mark; fit "$nm" $(( W > 9 ? W - 9 : 0 ))
        out+="  ${mc}${(mr:3:)mk}${N} ${REPLY}"
        ARROW[$y]=""; arrow $y ""; out+=$REPLY; MAP+="$y|min|${row##*|}|$(( W - 3 ))"$'\n' ;;
      tab)
        IFS=$'\t' read -r lab id llm st seen sel nm <<< "${R[${row##*|}]}"
        status "$st" $seen; bg=$ST_BG
        mark; name=""
        [[ $s == $HERE && $sel == 1 ]] && name=$'\e[1m'      # the selected tab
        (( NC )) && { fit "$nm" $NC; nm=" $REPLY"; } || nm=""
        fit "$ST_T" $SW
        out+="${bg}  ${mc}${(mr:3:)mk}${N}${bg} ${name}${(r:2:)lab}${nm}${N}${bg}  ${ST_C}${REPLY}${N}" ;;
      git)    # branch ●changed ↑ahead ↓behind +other repositories #pull request
        IFS='|' read -r gts gb gd ga gh gm gpr gslow <<< "${B_GIT[$s]}"
        suf=""; csuf=""
        [[ $gd == '?' || ( $gd == <-> && $gd != 0 ) ]] && { suf+=" ●$gd"; csuf+=" ${YL}●$gd${G}"; }
        local dsuf=$suf dcsuf=$csuf
        [[ $ga == <-> && $ga != 0 ]] && { suf+=" ↑$ga"; csuf+=" ↑$ga"; }
        [[ $gh == <-> && $gh != 0 ]] && { suf+=" ↓$gh"; csuf+=" ↓$gh"; }
        [[ $gm == <-> && $gm != 0 ]] && gm=" +$gm" || gm=""
        [[ -n $gpr ]] && gpr=" $gpr"
        gplain=("$suf$gm$gpr" "$suf$gm" "$suf" "$dsuf" ""); gcol=("$csuf$gm$gpr" "$csuf$gm" "$csuf" "$dcsuf" "")
        r="   "; (( W >= 28 )) && r="   git: "
        avail=$(( W - ${#r} ))
        for k in 1 2 3 4 5; do (( avail - ${#gplain[k]} >= (${#gb} < 6 ? ${#gb} : 6) )) && break; done
        x=$(( avail - ${#gplain[k]} )); (( x < 1 )) && x=1
        (( ${#gb} > x )) && gb="${gb[1,x-1]}…"
        pad=$(( avail - ${#gb} - ${#gplain[k]} )); (( pad < 0 )) && pad=0
        out+="${G}${r}${DIM}${gb}${G}${gcol[k]}${N}${(l:$pad:: :)}" ;;
      date)   # ──── 17:12 Mon 28 Dec ────
        strftime -s name '%H:%M %a %d %b' $EPOCHSECONDS; (( W < 22 )) && name=${name%% *}
        x=$(( W - ${#name} - 4 )); (( x < 0 )) && x=0; k=$(( x / 2 ))
        out+=$' \e[38;5;240m'"${(l:$k::─:)} ${DIM}${name}"$' \e[38;5;240m'"${(l:$(( x - k ))::─:)}${N}${K}" ;;
      use) usage_row "$USE[$s]" $W; out+="${REPLY}${N}" ;;
    esac
  done
  save_map
  print -rn -- "$out"$'\e[J'
}

if [[ $1 == frame ]]; then load; load2; mt_model; frame ${2:-22} ${3:-40}; print; exit 0; fi

# the alternate screen has no history: else a pane that grows gets old rows back on top, and until the next frame every click is a row off
printf '\e[?1049h\e[?25l\e[?7l'; trap 'printf "\e[?25h\e[?7h\e[?1049l"' EXIT; clear
SELF=${0:A}; mt_stamp "$SELF"; BORN=$REPLY; mt_lib_stamp "$R/mt.zsh"; LIB=$REPLY; seen=""
# the helper that sees the mouse over the title-bar icons and the ↗ of minimized tabs (app/hover, optional): one per server, ends with this script
HV=${MT_HOVER:-$HOME/Library/Application Support/MultitaskTmux/hover}
if [[ -x $HV ]]; then
  a=""; [[ -r $SD/hover.pid ]] && a=$(<$SD/hover.pid); [[ $a == <-> && "$(ps -o command= -p $a 2>/dev/null)" == *"hover watch "* ]] && kill $a
  "$HV" watch $$ </dev/null >/dev/null 2>&1 &!
  print $! >| $SD/hover.pid
fi
while true; do
  mt_stamp "$SELF"; a=$REPLY; mt_lib_stamp "$R/mt.zsh"
  [[ $a == "$BORN" && $REPLY == "$LIB" ]] || exec "$SELF"   # the board was updated: restart with the new code
  mt_stamp "$SETTINGS"; now=$REPLY; mt_stamp "$R/defaults.json"; now+="/$REPLY"; [[ $now == "$seen" ]] || { load; load2; seen=$now; }
  mt_model "$TMUX_PANE"; idle_marks
  forced=0; [[ $key == r ]] && forced=1; key=""   # `r` = ws.sh woke the bar (a switch): the board on screen is asked again
  git_refresh $forced
  frame $OWN_W $OWN_H; tell_arrows
  # 2 s while something works or you were here in the last minute, else 5 s; a key (ws.sh sends one) redraws at once
  if (( ANY_WORKING || EPOCHSECONDS - LAST_ACT < ${MT_ACTIVE_WINDOW:-60} )); then wait=2; else wait=5; fi
  until=$(( EPOCHREALTIME + wait ))
  while (( (left = until - EPOCHREALTIME) > 0 )); do
    face
    if (( $#MT_ANIM && $#FACE_AT )); then t=$(( FACE_END - EPOCHREALTIME )); (( t < 0.05 )) && t=0.05; (( t < left )) && left=$t; fi
    if (( $#MT_SPIN && $#SPIN_AT )); then t=$(( SPIN_END - EPOCHREALTIME )); (( t < 0.05 )) && t=0.05; (( t < left )) && left=$t; fi
    read -t $left -k 1 -s key && { [[ $key == h ]] || break; arrows; key=""; }     # h = from the hover helper
  done
done
