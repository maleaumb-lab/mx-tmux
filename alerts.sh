#!/bin/zsh
# alerts.sh apply [pane]   style panes whose @state is input/review (fill / outline / blink), per settings
# alerts.sh ack <pane>     focus acknowledges: stop fill/outline/blink (review also hides its badge)
# alerts.sh dismiss <pane>   a click on the ✋: this question needs no answer, the tab is plain again (ready)
# A blink lasts 10 s (MT_BLINK_SECS), then the colour stays: blue (review) until you click or type in the tab, red (input) until it is answered.
# In the tab you are in, a red one has its title row only (@lit = the title's colour): its frame shows that it is the selected tab.
# alerts.sh blink          one loop for all boards; toggles outlines every 0.5 s, exits when nothing blinks
# Model look (llm_look, strength full): a Claude / ChatGPT tab keeps its product's background while no alert fills it;
# an alert always wins. Borders stay the alerts' own channel.
# One scan = one tmux listing in, one batched tmux call out (it runs every 2 s from each dashboard).
# The outline is the pane's own border, and a strip over the line it shares with a neighbour (strips); the row under the tabs takes the colour of each frame by itself (style.sh).
# The window's outer left and right edges have no line: tmux draws none there.
export PATH=/opt/homebrew/bin:/usr/bin:/bin
zmodload zsh/datetime
R=${0:A:h}; ST=${MT_STATE:-$HOME/.config/tmux-board/state}; source "$R/mt.zsh"
load() {   # the settings, from state/alerts.conf while neither settings file changed (a scan runs every 2 s, twice a second while something blinks)
  local v key f=$ST/alerts.conf; local -a c
  mt_stamp "${MT_SETTINGS:-$HOME/.config/multitasktmux/settings.json}"; key=$REPLY; mt_stamp "$R/defaults.json"; key+="/$REPLY"; mt_stamp "$R/alerts.sh"; key+="/$REPLY"
  [[ -r $f ]] && c=("${(@f)$(<$f)}")
  if [[ $#c -eq 14 && $c[1] == "$key" ]]; then v=("${(@)c[2,12]}") SH_input=$c[13] SH_review=$c[14]; vars; return; fi
  v=($("$R/settings.sh" get-many alerts.enabled alerts.input.fill alerts.input.outline alerts.input.blink colours.input \
                 alerts.review.fill alerts.review.outline alerts.review.blink colours.review llm_look.enabled llm_look.strength))
  SH_input=$("$R/settings.sh" shade input); SH_review=$("$R/settings.sh" shade review); vars
  if (( $#v == 11 )) && [[ -n $SH_input && -n $SH_review ]]; then print -rl -- "$key" "${(@)v}" $SH_input $SH_review > $f.$$ && mv -f $f.$$ $f; fi 2>/dev/null
}
vars() {   # v (of load) -> the variables of a scan
  EN=$v[1]; F_input=$v[2] O_input=$v[3] B_input=$v[4] C_input=$v[5]; F_review=$v[6] O_review=$v[7] B_review=$v[8] C_review=$v[9]
  LK=0; [[ $v[10] == true && $v[11] == full ]] && LK=1
}
typeset -a Q
STRIP='printf "\033[?25l%s" "$1"; i=$2; while [ $((i-=1)) -gt 0 ]; do printf "\n│"; done; exec sleep 2147483'      # what a strip runs: its first character, then a line down
# Tabs side by side share one line, and tmux gives it one colour: the selected tab's, else that of the tab on its left. So a lit tab would miss a side,
# and that colour cannot change without the neighbour's other lines. A strip lies over the shared line instead while the tab is lit: a floating
# pane without a border, one column wide, titled "mt-strip:<lit tab>:<neighbour>:<x>:<y>:<height>:<its first character>"; it has the lit tab's colour, or the
# neighbour's on the dark beat. Whatever changes the layout takes the strips away first (mt_strips_off, mt.zsh).
strips() {  # BOX, BS, OWNC, on -> WANT[title]=style
  local id n x y0 y1 txt; local -a b e
  for id in $on; do
    b=(${=BOX[$id]}); [[ -n $b && -z ${NOPE[$b[5]]} && $b[6] != 1 ]] || continue      # the selected tab has both its sides
    for n in ${(k)BOX}; do
      e=(${=BOX[$n]}); [[ $n != $id && $e[5] == $b[5] && -z ${BS[$n]} ]] && (( e[3] < b[4] && b[3] < e[4] )) || continue
      if (( e[2] + 1 == b[1] )); then x=$(( b[1] - 1 )); elif (( b[2] + 1 == e[1] && e[6] )); then x=$b[2]; else continue; fi
      y0=$(( (e[3] > b[3] ? e[3] : b[3]) - 1 )) y1=$(( e[4] < b[4] ? e[4] : b[4] ))      # from the title row to the last row they share
      if (( y0 == 0 )); then txt=┬; elif (( e[3] == b[3] )); then txt=┼; elif (( (b[3] > e[3]) == (x < b[1]) )); then txt=├; else txt=┤; fi
      WANT[mt-strip:$id:$n:$x:$y0:$(( y1 - y0 )):$txt]=${${BS[$id]:#dark}:-$OWNC[$n]}
    done
  done
}
q() { Q+=("$@" ";"); }
opt() {  # opt <pane> <option> <value|""> : queue set or unset
  if [[ -z $3 ]]; then q set -p -u -t $1 $2; else q set -p -t $1 $2 "$3"; fi
}
# scan <phase> : phase 1 = blinking outlines lit, 0 = dark. Sets BLINKING=1 if any pane blinks (no subshell).
scan() {
  local phase=$1 sep=$'\x1f' blinking=0
  local id s fl st ack cmd lab act wact att al l t w h W H since sact fat slot llm lrun shared has lk
  local fill out blink c sh ws bs vis key lit here old=$(( EPOCHSECONDS - ${MT_BLINK_SECS:-10} ))
  local own zoom hold busy title x k; local -a e; local -A BOX BS OWNC HAVE NOPE WANT; local -a on
  Q=()
  while IFS=$sep read -r id s fl st ack cmd lab act wact att al l t w h W H since sact fat slot llm lrun shared has own zoom hold busy title; do
    if [[ $title == mt-strip* ]]; then
      if [[ -n ${HAVE[$title]} ]]; then q kill-pane -t $id; else HAVE[$title]="$id $has"; fi
      continue
    fi
    if [[ $s == board* && $wact == 1 ]]; then   # where every tab of a board on screen is; no strips under a pop-up or a zoomed tab, nor while the layout changes
      if [[ $fl == 1 || $zoom == 1 || $busy == 1 || ( ${att:-0} == 0 && -z $MT_ASSUME_ATTACHED ) ]] || (( ${hold:-0} > EPOCHSECONDS )); then NOPE[$s]=1
      else BOX[$id]="$l $((l + w)) $t $((t + h)) $s $act" OWNC[$id]=$own; fi
    fi
    [[ $s == board* && $lab != DASHBOARD && $lab != SIDEBAR && -z $slot ]] || continue   # never the boards bar or a placeholder
    # model look: the tab runs Claude or Codex (mt_llm); never the CRM box
    lk=""
    if (( LK )) && [[ -z $shared ]]; then
      mt_llm "$llm" "$cmd" "$lrun"; [[ -n $REPLY ]] && lk="bg=$MT_LOOK[$REPLY.bg],fg=$MT_LOOK[$REPLY.fg]"
    fi
    if [[ $fl != 0 ]]; then   # a floating (popped-out) tab has no alert styles; it only keeps or drops its look
      if [[ -n $al && $al != "$lk||" ]]; then   # popped out while lit: take the alert's colours off, else they stay
        opt $id window-style "$lk"; opt $id pane-border-style ""; opt $id pane-active-border-style ""; opt $id @lit ""; q set -p -t $id @al "$lk||"; continue
      fi
      if [[ -n $lk ]]; then [[ $has == "$lk" ]] || q set -p -t $id window-style "$lk"
      elif [[ $has == "bg=$MT_LOOK[claude.bg],fg=$MT_LOOK[claude.fg]" || $has == "bg=$MT_LOOK[codex.bg],fg=$MT_LOOK[codex.fg]" ]]; then q set -p -u -t $id window-style; fi
      continue
    fi
    ws="" bs="" lit="" fill=false out=false blink=false
    if [[ $EN == true && ( $st == input || ( $st == review && $ack != 1 ) ) && ( $cmd != (zsh|bash|sh) || -n $lrun ) ]]; then   # (a CLI started by ▷ runs under llm.sh, a zsh)
      # @since = "<state>:<epoch>" when this alert began; it is seen only once you press a key or click
      # in this tab after that. session_activity also moves when the window regains focus, so input must
      # also be later than @focus_at (stamped by the client-focus-in hook in style.sh)
      [[ $ack == 1 || ${since%%:*} == $st ]] || { since=$st:$EPOCHSECONDS; q set -p -t $id @since "$since"; }
      here=0; [[ $act == 1 && $wact == 1 && ( ${att:-0} -gt 0 || -n $MT_ASSUME_ATTACHED ) ]] && here=1
      if [[ $ack != 1 ]] && (( here && sact > ${since#*:} && sact > ${fat:-0} )); then
        q set -p -t $id @ack 1; ack=1
      fi
      if [[ $ack != 1 || $st == input ]]; then
        out=${(P)${:-O_$st}} blink=${(P)${:-B_$st}}; c=${(P)${:-C_$st}}; sh=${(P)${:-SH_$st}}
        [[ $ack == 1 ]] || fill=${(P)${:-F_$st}}
        if [[ $blink == true ]] && [[ $ack == 1 || ${since#*:} -le $old ]]; then blink=false out=true; fi      # blinked long enough, or seen: the colour stays
        if [[ $out == true && $blink != true && $st == input ]] && (( here )); then out=false lit=$c; fi
      fi
    fi
    [[ -n $since && $ack != 1 && ( $st == input || $st == review ) ]] || { [[ -n $since ]] && q set -p -u -t $id @since; }
    [[ $fill == true ]] && ws="bg=$sh"
    [[ -z $ws ]] && ws=$lk   # an alert's fill wins over the look
    if [[ $out == true || $blink == true ]]; then
      vis=1; [[ $blink == true ]] && { blinking=1; vis=$phase; }
      (( vis )) && bs="fg=$c" lit=$c
    fi
    # (both beats of a blink: the strips stay, only their colour changes)
    [[ $out == true || $blink == true ]] && { BS[$id]=${bs:-dark}; on+=($id); }
    key="$ws|$bs|$lit"
    [[ $key == "$al" && ( -z $lk || $ws != "$lk" || $has == "$lk" ) ]] && continue   # (a look that something else removed is put back)
    opt $id window-style "$ws"; opt $id pane-border-style "$bs"; opt $id pane-active-border-style "$bs"; opt $id @lit "$lit"
    q set -p -t $id @al "$key"
  done < <(tmux list-panes -a -F "#{pane_id}$sep#{session_name}$sep#{pane_floating_flag}$sep#{@state}$sep#{@ack}$sep#{pane_current_command}$sep#{@label}$sep#{pane_active}$sep#{window_active}$sep#{session_attached}$sep#{@al}$sep#{pane_left}$sep#{pane_top}$sep#{pane_width}$sep#{pane_height}$sep#{window_width}$sep#{window_height}$sep#{@since}$sep#{session_activity}$sep#{@focus_at}$sep#{@slot}$sep#{@llm}$sep#{@llm_run}$sep#{@shared}$sep#{window-style}$sep#{?pane_active,#{pane-active-border-style},#{pane-border-style}}$sep#{window_zoomed_flag}$sep#{@strip_hold}$sep#{@lock_busy}$sep#{pane_title}" 2>/dev/null)
  strips
  for x k in ${(kv)HAVE}; do [[ -n ${WANT[$x]} ]] || q kill-pane -t ${k%% *}; done
  for x k in ${(kv)WANT}; do   # last: should one fail, everything else is done
    if [[ -n ${HAVE[$x]} ]]; then [[ ${HAVE[$x]#* } == "$k" ]] || q set -p -t ${HAVE[$x]%% *} window-style "$k"
    else      # tmux itself looks whether it is there already: two scans at once lay one
      e=(${(s.:.)x}); q if-shell -F -t $e[2] "#{m:*$x*,#{P:#{pane_title} }}" '' "new-pane -d -B none -T '$x' -s '$k' -t $e[2] -x 1 -y $e[6] -X $e[4] -Y $e[5] /bin/sh -c '$STRIP' strip $e[7] $e[6]"
    fi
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
  dismiss)
    [[ $(tmux display -p -t $2 '#{@state}') == input ]] && tmux set -p -t $2 @state review \; set -p -t $2 @ack 1
    load; scan 1; tmux send-keys -t "$(tmux list-panes -a -f '#{==:#{@shared},SIDEBAR}' -F '#{pane_id}' | head -1)" r 2>/dev/null; true ;;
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
