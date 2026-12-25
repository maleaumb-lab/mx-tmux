#!/bin/zsh
# sidebar.sh : the left bar. Lists the boards, their state badges in the colours from Settings, idle time;
# the board on screen is highlighted. One `tmux list-panes -a` per refresh, no jq / python in the loop.
#   BOARDS            row 0
#  ▶1 Sales       ✕   rows 1,3,5..  name (click = switch, ✕ twice = close)
#     ✋1 ✔2 ●1  ✎ ▲ ▼  badges, or "○ 3 shells" / "○ ready" / "idle 2d 3h"; on the board on screen: rename, move up / down
#   ✓ git push origin   only while a tab waits: what its most urgent tab wants. ✓ = allow that permission once,
#                       ▶ = type the one git command its answer asked for (act.py); else the plain line
#     main ●3 ↑2 ↓1 +1  only in a git repository: branch, changed files, ahead / behind, other repositories, pull request
#                       where the badge row has room: how many tabs run Claude / ChatGPT / Perplexity / Gemini, in their product's colour (model look)
#                     blank
#   + New board
# mt_rows (mt.zsh) decides which row shows what; `ws.sh click` reads the same map, and state/bar.map (written here) for
# what was really drawn (buttons). `sidebar.sh frame` prints one frame and exits (tests).
# Git never runs here: gitbar.py refreshes state/git.<board> in the background (30 s per repository, and after a switch).
export PATH=/opt/homebrew/bin:/usr/bin:/bin
R=${0:A:h}; source "$R/mt.zsh"
(( $+functions[mt_stamp] )) || { sleep 1; exec "${0:A}"; }   # update in progress (mt.zsh not written yet): try again, never run half-loaded
SD=${MT_STATE:-$HOME/.config/tmux-board/state}
SETTINGS=${MT_SETTINGS:-$HOME/.config/multitasktmux/settings.json}
N=$'\e[0m'; G=$'\e[38;5;245m'; K=$'\e[K'
OK=$'\e[48;5;28;38;5;231;1m'; YL=$'\e[38;5;220m'; DIM=$'\e[38;5;250m'
zmodload -F zsh/files b:zf_mv b:zf_rm 2>/dev/null
typeset -A GIT_ASKED; ACT_ON=true; GIT_ON=true; MAP=""; LASTMAP=$'\x00'
load2() {  # the bar's own switches (one more settings read, only when the settings change)
  local -a v; v=("${(@f)$("$R/settings.sh" get-many actions.enabled git.enabled)}")
  ACT_ON=$v[1] GIT_ON=$v[2]
  [[ $GIT_ON == false ]] && zf_rm -f $SD/git.board*(N) 2>/dev/null
  true
}
save_map() {  # state/bar.map: the buttons of the frame just drawn ("row|ctl|board", "row|act|pane|id|last column")
  [[ $MAP == "$LASTMAP" ]] && return 0
  print -rn -- "$MAP" >| $SD/bar.map.tmp 2>/dev/null && zf_mv -f $SD/bar.map.tmp $SD/bar.map 2>/dev/null && LASTMAP=$MAP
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
  local -a v; v=("${(@f)$("$R/settings.sh" get-many colours.highlight colours.input colours.review colours.working alerts.enabled alerts.input.fill alerts.input.blink alerts.review.fill alerts.review.blink llm_look.enabled)}")
  HI=$'\e[1;38;'"$(mt_sgr "$v[1]" '5;220')m"
  IN=$'\e[48;'"$(mt_sgr "$v[2]" '5;160');38;5;231;1m"; RV=$'\e[48;'"$(mt_sgr "$v[3]" '5;27');38;5;231;1m"; WK=$'\e[38;'"$(mt_sgr "$v[4]" '5;41')m"
  EN=$v[5] F_input=$v[6] B_input=$v[7] F_review=$v[8] B_review=$v[9] LKE=$v[10]
  LCL=$'\e[38;'"$(mt_sgr "$MT_LOOK[claude.acc]" '5;173')m"; LCX=$'\e[38;'"$(mt_sgr "$MT_LOOK[codex.acc]" '5;255')m"; LCP=$'\e[38;'"$(mt_sgr "$MT_LOOK[perplexity.acc]" '5;44')m"; LCG=$'\e[38;'"$(mt_sgr "$MT_LOOK[gemini.acc]" '5;69')m"
  SH_input=$'\e['"$(bgcode "$("$R/settings.sh" shade input)")m"; SH_review=$'\e['"$(bgcode "$("$R/settings.sh" shade review)")m"
}
frame() {  # frame <width> <height> <blink phase> : draws from the model already loaded
  local W=$1 H=$2 phase=$3 out=$'\e[H' rows=0 i=0 s name bg mark num tail line2 plain pad n=$#BOARDS x marks mlen
  local ctl ap aid ak at badge avail gts gb gd ga gh gm gpr gslow suf csuf k; local -a gplain gcol
  BLINKING=0; MAP=""; mt_rows $H
  out+="${G} BOARDS${N}${K}"; rows=1
  for s in $BOARDS; do
    ((i++)); (( R_SHOW[$s] )) || break
    bg=""
    if [[ $EN == true ]]; then
      if [[ $F_input == true ]] && (( B_INU[$s] > 0 )); then bg=$SH_input
      elif [[ $F_review == true ]] && (( B_RV[$s] > 0 )); then bg=$SH_review; fi
    fi
    # row 1: marker, number, name, ✕
    [[ $s == $HERE ]] && mark="▶" || mark=" "
    num="$mark$i "; tail=""; x=0
    if (( n > 1 )); then
      if [[ ${B_ARMED[$s]} == 1 ]]; then tail=" ✕ Close? "; x=10; else tail=" ✕ "; x=3; fi
    fi
    name=${B_NAME[$s]}; name=${name[1,$(( W - ${#num} - x ))]}
    pad=$(( W - ${#num} - ${#name} - x )); (( pad < 0 )) && pad=0
    out+=$'\n'"${bg}"
    if [[ $s == $HERE ]]; then out+="${HI}${num}${name}${N}${bg}"; else out+="${num}${name}"; fi
    out+="${(l:$pad:: :)}"
    if (( x == 10 )); then out+=$'\e[48;5;196;38;5;231;1m'"${tail}${N}"; elif (( x == 3 )); then out+=$'\e[38;5;241m'"${tail}${N}"; fi
    out+="${N}"
    # row 2: badges, else what the board is doing
    line2="   "; plain=3
    if (( B_IN[$s] > 0 )); then
      if [[ $EN == true && $B_input == true ]] && (( B_INU[$s] > 0 )); then BLINKING=1; fi
      if [[ $EN == true && $B_input == true ]] && (( B_INU[$s] > 0 && phase == 0 )); then line2+="${bg} ✋${B_IN[$s]} "
      else line2+="${IN} ✋${B_IN[$s]} ${N}${bg}"; fi
      line2+=" "; (( plain += 5 + ${#B_IN[$s]} ))   # ✋ is two columns wide
    fi
    if (( B_RV[$s] > 0 )); then
      [[ $EN == true && $B_review == true ]] && BLINKING=1
      if [[ $EN == true && $B_review == true ]] && (( phase == 0 )); then line2+="${bg} ✔${B_RV[$s]} "
      else line2+="${RV} ✔${B_RV[$s]} ${N}${bg}"; fi
      line2+=" "; (( plain += 4 + ${#B_RV[$s]} ))
    fi
    if (( B_WK[$s] > 0 )); then line2+="${WK}●${B_WK[$s]}${N}${bg}"; (( plain += 1 + ${#B_WK[$s]} )); fi
    if (( plain == 3 )); then
      mt_idle ${B_IDLE[$s]}; local t=$REPLY
      if [[ -n $t ]]; then :
      elif (( B_TABS[$s] > 0 && B_SHELLS[$s] == B_TABS[$s] )); then t="○ ${B_TABS[$s]} shell"; (( B_TABS[$s] > 1 )) && t+="s"
      else t="○ ready"; fi
      t=${t[1,$(( W - 3 ))]}; line2+="${G}${t}${N}${bg}"; (( plain += ${#t} ))
    fi
    pad=$(( W - plain )); (( pad < 0 )) && pad=0
    ctl=""
    if [[ $s == $HERE ]] && (( pad >= 7 )); then   # the board on screen: ✎ rename, ▲ ▼ move (ws.sh click reads the same 7 columns)
      (( pad -= 7 )); MAP+="$(( rows + 1 ))|ctl|$s"$'\n'
      if (( n > 1 )); then ctl="${G} ✎ ▲ ▼ ${N}"; else ctl="${G} ✎     ${N}"; fi
    elif [[ $s == $HERE ]] && (( pad >= 4 )); then   # little room left by the badges: the same three, packed in the last 3 columns
      (( pad -= 4 )); MAP+="$(( rows + 1 ))|ctc|$s"$'\n'
      if (( n > 1 )); then ctl="${G} ✎▲▼${N}"; else ctl="${G} ✎  ${N}"; fi
    fi
    marks="" mlen=0   # model look: ✻n >_n at the right end, only when the row has room for them
    if [[ $LKE == true ]]; then
      (( B_CL[$s] > 0 )) && { marks+="${LCL}${MT_LOOK[claude.mark]}${B_CL[$s]}${N}${bg}"; (( mlen += ${#MT_LOOK[claude.mark]} + ${#B_CL[$s]} )); }
      (( B_CL[$s] > 0 && B_CX[$s] > 0 )) && { marks+=" "; (( mlen++ )); }
      (( B_CX[$s] > 0 )) && { marks+="${LCX}${MT_LOOK[codex.mark]}${B_CX[$s]}${N}${bg}"; (( mlen += ${#MT_LOOK[codex.mark]} + ${#B_CX[$s]} )); }
      (( mlen > 0 && B_CP[$s] > 0 )) && { marks+=" "; (( mlen++ )); }
      (( B_CP[$s] > 0 )) && { marks+="${LCP}${MT_LOOK[perplexity.mark]}${B_CP[$s]}${N}${bg}"; (( mlen += ${#MT_LOOK[perplexity.mark]} + ${#B_CP[$s]} )); }
      (( mlen > 0 && B_CG[$s] > 0 )) && { marks+=" "; (( mlen++ )); }
      (( B_CG[$s] > 0 )) && { marks+="${LCG}${MT_LOOK[gemini.mark]}${B_CG[$s]}${N}${bg}"; (( mlen += ${#MT_LOOK[gemini.mark]} + ${#B_CG[$s]} )); }
      (( mlen > 0 && pad >= mlen + 2 )) && { (( pad -= mlen + 1 )); marks+=" "; } || marks=""
    fi
    out+=$'\n'"${bg}${line2}${(l:$pad:: :)}${marks}${ctl}${N}"
    (( rows += 2 ))
    if (( R_ACT[$s] )); then    # what the most urgent waiting tab wants; a button when it can be applied from here
      IFS=$'\t' read -r ap aid ak at <<< "${B_ACT[$s]}"
      badge=""
      if [[ $ACT_ON != false ]]; then
        case $ak in permission) badge="✓"; (( W >= 30 )) && badge="✓ allow" ;; git) badge="▶"; (( W >= 30 )) && badge="▶ run" ;; esac
      fi
      if [[ -n $badge ]]; then
        avail=$(( W - ${#badge} - 4 )); MAP+="$rows|act|$ap|$aid|$(( ${#badge} + 3 ))"$'\n'
        line2="${bg} ${OK} ${badge} ${N}${bg} "
      else
        [[ $ak == (permission|ask) ]] && at="permission: $at"
        avail=$(( W - 3 )); line2="${bg}   "
        [[ $ak == (answer|sent) ]] && line2+=$G
      fi
      (( ${(m)#at} > avail )) && at="${(mr:$(( avail - 1 )):)at}…"
      out+=$'\n'"${line2}${(mr:$avail:)at}${N}"
      (( rows++ ))
    fi
    if (( R_GIT[$s] )); then    # branch ●changed ↑ahead ↓behind +other repositories #pull request
      IFS='|' read -r gts gb gd ga gh gm gpr gslow <<< "${B_GIT[$s]}"
      suf=""; csuf=""
      [[ $gd == '?' || ( $gd == <-> && $gd != 0 ) ]] && { suf+=" ●$gd"; csuf+=" ${YL}●$gd${G}"; }
      local dsuf=$suf dcsuf=$csuf
      [[ $ga == <-> && $ga != 0 ]] && { suf+=" ↑$ga"; csuf+=" ↑$ga"; }
      [[ $gh == <-> && $gh != 0 ]] && { suf+=" ↓$gh"; csuf+=" ↓$gh"; }
      [[ $gm == <-> && $gm != 0 ]] && gm=" +$gm" || gm=""
      [[ -n $gpr ]] && gpr=" $gpr"
      gplain=("$suf$gm$gpr" "$suf$gm" "$suf" "$dsuf" ""); gcol=("$csuf$gm$gpr" "$csuf$gm" "$csuf" "$dcsuf" "")
      avail=$(( W - 3 ))
      for k in 1 2 3 4 5; do (( avail - ${#gplain[k]} >= (${#gb} < 6 ? ${#gb} : 6) )) && break; done
      x=$(( avail - ${#gplain[k]} )); (( x < 1 )) && x=1
      (( ${#gb} > x )) && gb="${gb[1,x-1]}…"
      pad=$(( avail - ${#gb} - ${#gplain[k]} )); (( pad < 0 )) && pad=0
      out+=$'\n'"${bg}   ${DIM}${gb}${G}${gcol[k]}${N}${bg}${(l:$pad:: :)}${N}"
      (( rows++ ))
    fi
  done
  (( R_NEW )) && { out+=$'\n'"${K}"$'\n'"${G} + New board${N}${K}"; }
  save_map
  out+=$'\e[J'
  print -rn -- "$out"
}

if [[ $1 == frame ]]; then load; load2; mt_model; frame ${2:-22} ${3:-40} ${4:-1}; print; exit 0; fi

printf '\e[?25l\e[?7l'; trap 'printf "\e[?25h\e[?7h"' EXIT; clear
SELF=${0:A}; mt_stamp "$SELF"; BORN=$REPLY; mt_stamp "$R/mt.zsh"; LIB=$REPLY; seen=""
while true; do
  mt_stamp "$SELF"; a=$REPLY; mt_stamp "$R/mt.zsh"
  [[ $a == "$BORN" && $REPLY == "$LIB" ]] || exec "$SELF"   # the board was updated: restart with the new code
  mt_stamp "$SETTINGS"; now=$REPLY; mt_stamp "$R/defaults.json"; now+="/$REPLY"; [[ $now == "$seen" ]] || { load; load2; seen=$now; }
  mt_model "$TMUX_PANE"
  forced=0; [[ $key == r ]] && forced=1; key=""   # `r` = ws.sh woke the bar (a switch): the board on screen is asked again
  git_refresh $forced
  phase=1; [[ -r $SD/blink.phase ]] && phase=$(<$SD/blink.phase); [[ $phase == 0 ]] || phase=1   # a half-written file counts as lit
  frame $OWN_W $OWN_H $phase
  # 2 s while something works or you were here in the last minute, else 5 s; a key (ws.sh sends one) redraws at once
  if (( ANY_WORKING || EPOCHSECONDS - LAST_ACT < ${MT_ACTIVE_WINDOW:-60} )); then wait=2; else wait=5; fi
  if (( BLINKING )) && [[ -r $SD/blink.phase ]]; then
    for (( k = 0; k < wait * 2; k++ )); do
      read -t 0.5 -k 1 -s key && break
      p2=1; [[ -r $SD/blink.phase ]] && p2=$(<$SD/blink.phase); [[ $p2 == [01] ]] || p2=$phase
      [[ $p2 == $phase ]] || { phase=$p2; frame $OWN_W $OWN_H $phase; }
    done
  else
    read -t $wait -k 1 -s key
  fi
done
