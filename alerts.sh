#!/bin/zsh
# alerts.sh apply [pane]   style panes whose @state is input/review (fill / outline / blink), per settings
# alerts.sh ack <pane>     focus acknowledges: stop fill/outline/blink (review also hides its badge)
# alerts.sh blink          one loop for all boards; toggles outlines every 0.5 s, exits when nothing blinks
# Model look (llm_look, strength full): a Claude / ChatGPT tab keeps its product's background while no alert fills it;
# an alert always wins. Borders stay the alerts' own channel.
# One scan = one tmux listing in, one batched tmux call out (it runs every 2 s from each dashboard).
# The outline goes all the way round: tmux draws no border on the window edge, so a box touching the
# left/right edge gets a 1-column strip there (pane scrollbar in the alert colour), and a box touching
# the bottom gets a ▔ line in the frame row above the status line (session option @frame).
export PATH=/opt/homebrew/bin:/usr/bin:/bin
zmodload zsh/datetime
R=${0:A:h}; ST=${MT_STATE:-$HOME/.config/tmux-board/state}; source "$R/mt.zsh"
load() {   # one settings read for everything
  local v; v=($("$R/settings.sh" get-many alerts.enabled alerts.input.fill alerts.input.outline alerts.input.blink colours.input \
                 alerts.review.fill alerts.review.outline alerts.review.blink colours.review llm_look.enabled llm_look.strength))
  EN=$v[1]; F_input=$v[2] O_input=$v[3] B_input=$v[4] C_input=$v[5]; F_review=$v[6] O_review=$v[7] B_review=$v[8] C_review=$v[9]
  LK=0; [[ $v[10] == true && $v[11] == full ]] && LK=1
  SH_input=$("$R/settings.sh" shade input); SH_review=$("$R/settings.sh" shade review)
}
typeset -a Q
q() { Q+=("$@" ";"); }
opt() {  # opt <pane> <option> <value|""> : queue set or unset
  if [[ -z $3 ]]; then q set -p -u -t $1 $2; else q set -p -t $1 $2 "$3"; fi
}
# scan <phase> : phase 1 = blinking outlines lit, 0 = dark. Sets BLINKING=1 if any pane blinks (no subshell).
scan() {
  local phase=$1 sep=$'\x1f' blinking=0
  local id s fl st ack cmd lab act wact att al l t w h W H since sact fat slot llm lrun shared has lk
  local fill out blink c sh ws bs sb sbs vis key
  typeset -A FW FSEG
  Q=()
  while IFS=$sep read -r id s fl st ack cmd lab act wact att al l t w h W H since sact fat slot llm lrun shared has; do
    [[ $s == board* && $lab != DASHBOARD && $lab != SIDEBAR && -z $slot ]] || continue   # never the boards bar or a placeholder
    # model look: the tab runs Claude or Codex (mt_llm); never the CRM box
    lk=""
    if (( LK )) && [[ -z $shared ]]; then
      mt_llm "$llm" "$cmd" "$lrun"; [[ -n $REPLY ]] && lk="bg=$MT_LOOK[$REPLY.bg],fg=$MT_LOOK[$REPLY.fg]"
    fi
    if [[ $fl != 0 ]]; then   # a floating (popped-out) tab has no alert styles; it only keeps or drops its look
      if [[ -n $lk ]]; then [[ $has == "$lk" ]] || q set -p -t $id window-style "$lk"
      elif [[ $has == "bg=$MT_LOOK[claude.bg],fg=$MT_LOOK[claude.fg]" || $has == "bg=$MT_LOOK[codex.bg],fg=$MT_LOOK[codex.fg]" ]]; then q set -p -u -t $id window-style; fi
      continue
    fi
    FW[$s]=$W
    ws="" bs="" sb="" sbs="" fill=false out=false blink=false
    if [[ $EN == true && ( $st == input || $st == review ) && $ack != 1 && ( $cmd != (zsh|bash|sh) || -n $lrun ) ]]; then   # (a CLI started by ▷ runs under llm.sh, a zsh)
      # @since = "<state>:<epoch>" when this alert began; it is seen only once you press a key or click
      # in this tab after that. session_activity also moves when the window regains focus, so input must
      # also be later than @focus_at (stamped by the client-focus-in hook in style.sh)
      [[ ${since%%:*} == $st ]] || { since=$st:$EPOCHSECONDS; q set -p -t $id @since "$since"; }
      if [[ $act == 1 && $wact == 1 && ( ${att:-0} -gt 0 || -n $MT_ASSUME_ATTACHED ) ]] && (( sact > ${since#*:} && sact > ${fat:-0} )); then
        q set -p -t $id @ack 1
      else
        fill=${(P)${:-F_$st}} out=${(P)${:-O_$st}} blink=${(P)${:-B_$st}}; c=${(P)${:-C_$st}}; sh=${(P)${:-SH_$st}}
      fi
    fi
    [[ -n $since && $ack != 1 && ( $st == input || $st == review ) ]] || { [[ -n $since ]] && q set -p -u -t $id @since; }
    [[ $fill == true ]] && ws="bg=$sh"
    [[ -z $ws ]] && ws=$lk   # an alert's fill wins over the look
    if [[ $out == true || $blink == true ]]; then
      vis=1; [[ $blink == true ]] && { blinking=1; vis=$phase; }
      (( vis )) && bs="fg=$c"
      if (( l == 0 )); then sb=left; elif (( l + w >= W )); then sb=right; fi   # only a tab that really touches the window edge (next to the boards bar it has a real border)
      [[ -n $sb ]] && { (( vis )) && sbs="bg=$c,fg=$c,width=1,pad=0" || sbs="bg=default,fg=default,width=1,pad=0"; }
      (( vis && t + h >= H )) && FSEG[$s]+="$(( l > 0 ? l - 1 : 0 )):$(( l + w < W ? l + w : W - 1 )):$c "
    fi
    key="$ws|$bs|$sb|$sbs"
    [[ $key == "$al" && ( -z $lk || $ws != "$lk" || $has == "$lk" ) ]] && continue   # (a look that something else removed is put back)
    opt $id window-style "$ws"; opt $id pane-border-style "$bs"; opt $id pane-active-border-style "$bs"
    if [[ -n $sb ]]; then q set -p -t $id pane-scrollbars on; q set -p -t $id pane-scrollbars-position $sb; q set -p -t $id pane-scrollbars-style "$sbs"
    else opt $id pane-scrollbars ""; opt $id pane-scrollbars-position ""; opt $id pane-scrollbars-style ""; fi
    q set -p -t $id @al "$key"
  done < <(tmux list-panes -a -F "#{pane_id}$sep#{session_name}$sep#{pane_floating_flag}$sep#{@state}$sep#{@ack}$sep#{pane_current_command}$sep#{@label}$sep#{pane_active}$sep#{window_active}$sep#{session_attached}$sep#{@al}$sep#{pane_left}$sep#{pane_top}$sep#{pane_width}$sep#{pane_height}$sep#{window_width}$sep#{window_height}$sep#{@since}$sep#{session_activity}$sep#{@focus_at}$sep#{@slot}$sep#{@llm}$sep#{@llm_run}$sep#{@shared}$sep#{window-style}" 2>/dev/null)
  # frame row: one string per board, ▔ under each outlined box that touches the bottom
  local f cur seg a b col i prev
  local -a cells
  for s in ${(k)FW}; do
    W=$FW[$s]; cells=(); for (( i = 1; i <= W; i++ )); do cells[i]=""; done
    for seg in ${=FSEG[$s]}; do
      a=${seg%%:*}; seg=${seg#*:}; b=${seg%%:*}; col=${seg#*:}
      for (( i = a + 1; i <= b + 1; i++ )); do cells[i]=$col; done
    done
    f="" prev="-"
    for (( i = 1; i <= W; i++ )); do
      if [[ ${cells[i]} != $prev ]]; then [[ -n ${cells[i]} ]] && f+="#[fg=${cells[i]}]" || f+="#[default]"; prev=${cells[i]}; fi
      [[ -n ${cells[i]} ]] && f+="▔" || f+=" "
    done
    [[ $f == *▔* ]] || f=""
    cur=$(tmux show -v -t "$s" @frame 2>/dev/null)
    [[ $cur == "$f" ]] || q set -t "$s" @frame "$f"
  done
  (( ${#Q} )) && tmux "${Q[@]}" 2>/dev/null
  BLINKING=$blinking
}
start_blink() {
  [[ -f $ST/blink.pid ]] && kill -0 $(<$ST/blink.pid) 2>/dev/null && return
  ( "$R/alerts.sh" blink "$ST" </dev/null >/dev/null 2>&1 & )   # state dir on the command line: tells boards' loops apart
}
case $1 in
  apply)
    load; scan 1; (( BLINKING )) && start_blink; true ;;
  ack)
    tmux set -p -t $2 @ack 1; load; scan 1; true ;;
  blink)
    [[ -n $2 ]] && ST=$2
    mkdir -p $ST
    # one loop only: mkdir is atomic; a lock left by a dead loop is taken over
    if ! mkdir $ST/blink.lock 2>/dev/null; then
      old=$(<$ST/blink.lock/pid 2>/dev/null); [[ -n $old ]] && kill -0 $old 2>/dev/null && exit 0
      sleep 0.2; old=$(<$ST/blink.lock/pid 2>/dev/null); [[ -n $old ]] && kill -0 $old 2>/dev/null && exit 0
      rm -rf $ST/blink.lock; mkdir $ST/blink.lock 2>/dev/null || exit 0
    fi
    print $$ > $ST/blink.lock/pid; print $$ > $ST/blink.pid
    trap 'rm -rf $ST/blink.lock $ST/blink.pid $ST/blink.phase' EXIT
    phase=0
    while true; do
      load; scan $phase; (( BLINKING )) || { scan 1; break; }
      print $phase > $ST/blink.phase   # the boards bar blinks its badges on the same beat
      phase=$(( 1 - phase )); sleep 0.5
    done ;;
esac
