# mt.zsh : helpers shared by the board scripts (source it, never run it).
#   mt_x0 <session>      left edge of the content area: 0 without a sidebar, sidebar width + 1 with one
#   mt_idle <secs>       REPLY="idle 1d 3h" once something has been idle for more than 24 h, else "". Whole hours only,
#                        so the text changes at most once an hour (no timer needed). mt_idle_text prints it.
#   mt_stamp <file>      REPLY = a value that changes whenever the file is rewritten (no process started)
#   mt_model             one `tmux list-panes -a` -> what every board holds (sidebar.sh and `ws.sh list`)
#   MT_LOOK / MT_LOOK_ON model look: the colours and mark each product's tabs wear, and the tmux test for "this tab runs it"
#   mt_rows <height>     which row of the bar shows what (sidebar.sh draws from it, `ws.sh click` reads it)
zmodload zsh/datetime 2>/dev/null; zmodload -F zsh/stat b:zstat 2>/dev/null
MT_TILE='#{==:#{pane_floating_flag},0}'
MT_PARK=mt-park        # hidden session that holds the live CRM box while no grid board shows it
MT_MIN=mt-min          # hidden session that holds minimized tabs (pane option @min_board = their board)

# ---- one script at a time moves panes between cells: ws.sh (switch, new, close ...) and layout.sh (grid <-> banner, +).
# A lock left by a dead run is taken over. What the holder starts (layout.sh -> `ws.sh settle`) finds MT_WS_OWNER and
# works inside the holder's lock; only the holder removes it.
LOCKED=0
lock() {
  (( LOCKED )) && { (( LOCKED++ )); return 0; }
  local d=${MT_STATE:-$HOME/.config/tmux-board/state}/ws.lock i old
  mkdir -p ${d:h}
  [[ -n $MT_WS_OWNER && "$(cat $d/pid 2>/dev/null)" == $MT_WS_OWNER ]] && { LOCKED=1; return 0; }
  for i in {1..300}; do
    mkdir $d 2>/dev/null && break
    old=$(cat $d/pid 2>/dev/null)
    [[ -n $old ]] && ! kill -0 $old 2>/dev/null && rm -rf $d
    sleep 0.1
    (( i == 300 )) && { rm -rf $d; mkdir $d 2>/dev/null; }   # 30 s: longer than any layout change
  done
  print $$ > $d/pid 2>/dev/null; LOCKED=1; export MT_WS_OWNER=$$
}
unlock() {
  (( LOCKED > 1 )) && { (( LOCKED-- )); return 0; }
  local d=${MT_STATE:-$HOME/.config/tmux-board/state}/ws.lock
  [[ "$(cat $d/pid 2>/dev/null)" == $$ ]] && { rm -rf $d; unset MT_WS_OWNER; }
  LOCKED=0
}

# ---- one tmux call = one redraw: what a change of the board needs besides the change itself
mt_strips_off() {  # the strips over the lines of a blinking tab (alerts.sh) go before the layout changes; the next beat puts them back
  local -a k=($(tmux list-panes -a -f '#{m:mt-strip*,#{pane_title}}' -F 'kill-pane -t #{pane_id} ;' 2>/dev/null))
  (( $#k )) || return 0
  zmodload zsh/datetime; tmux set -g @strip_hold $(( EPOCHSECONDS + 2 )) ';' "${k[@]}" 2>/dev/null; true
}
mt_lock_cmds() {  # mt_lock_cmds <session> <a pane of its window> : LOCKQ = the commands by which lock.sh remembers the layout as it is then
  local g='#{pane_left}#,#{pane_top}#,#{pane_width}#,#{pane_height}'
  typeset -ga LOCKQ=(set -F -t $2 @lock_layout '#{window_layout}' ';' set -F -t $2 @lock_win '#{window_width}x#{window_height}' ';'
    set -F -t $2 @lock_n '#{w:#{P:#{?pane_floating_flag,,x}}}' ';' set -F -t $2 @lock_dash "#{P:#{?#{==:#{@label},DASHBOARD},$g,}}" ';'
    set -F -t $2 @lock_sb "#{P:#{?#{==:#{@label},SIDEBAR},$g,}}" ';' set -t $1 @lock_busy 0)
}
mt_swap() {  # mt_swap <pane> <other> <session> : two tabs change places (labels belong to places), the first one is selected
  local a b x y
  IFS='|' read -r a x <<< "$(tmux display -p -t $1 '#{@label}|#{@closable}')"; IFS='|' read -r b y <<< "$(tmux display -p -t $2 '#{@label}|#{@closable}')"
  mt_lock_cmds $3 $1
  tmux set -t $3 @lock_busy 1 ';' swap-pane -d -s $1 -t $2 ';' select-pane -t $1 ';' set -p -t $1 @label "$b" ';' set -p -t $2 @label "$a" ';' \
    set -p -t $1 @closable "${y:-0}" ';' set -p -t $2 @closable "${x:-0}" ';' "${LOCKQ[@]}"
}

# ---- model look (settings llm_look.enabled, llm_look.strength = subtle | full)
# A Claude tab wears Claude Code's colours, a ChatGPT (Codex) tab ChatGPT's; shells, the boards bar, the dashboard,
# the CRM box and placeholders never do. tmux colours: a terminal without 24-bit colour gets the nearest of the 256.
#   acc/ink = the mark in the title bar (ink = text on a filled mark)   bg/fg = the tab itself (strength full)
typeset -gA MT_LOOK=(
  claude.acc '#d97757' claude.ink '#1f1a17' claude.bg 'default' claude.fg 'default' claude.mark '✻'  claude.name 'Claude'  claude.ask '#ff3b30'
  codex.acc  'colour255' codex.ink 'colour16' codex.bg  '#131619' codex.fg  '#ececec' codex.mark  '>_' codex.name  'ChatGPT'
  perplexity.acc '#20b8cd' perplexity.ink '#08191c' perplexity.bg 'default' perplexity.fg 'default' perplexity.mark '◈' perplexity.name 'Perplexity'
  gemini.acc '#3b6fe0' gemini.ink 'colour231' gemini.bg 'default' gemini.fg 'default' gemini.mark '✦' gemini.name "${MT_GEMINI_NAME:-Antigravity}"   # MT_GEMINI_NAME=Gemini: for films and screenshots
)
MT_LOOK+=(
  mistral.acc '#ff8205' mistral.ink '#1a0d00' mistral.mark '▆' mistral.name 'Mistral'
  grok.acc '#a7adb5' grok.ink '#0b0d0f' grok.mark '⊘' grok.name 'Grok'
  ollama.acc '#ffffff' ollama.ink '#101214' ollama.mark '⌂' ollama.name 'Ollama'
  deepseek.acc '#4d6bfe' deepseek.ink 'colour231' deepseek.mark '≈' deepseek.name 'DeepSeek'
  jev.acc '#e551ba' jev.ink '#161616' jev.mark '⬡' jev.name 'Jev'
)
# Every model a tab can run, in the order of the ▷ menu and of the counts. MT_CHATS = our own chat programs (webchat.py), known by
# the tag of their tab only. A new model: here, its look above, its program in llm.sh (binary), agent.py (NAMES) and defaults.json.
typeset -ga MT_CHATS=(perplexity gemini mistral grok ollama deepseek jev) MT_LLMS=(claude codex perplexity gemini mistral grok ollama deepseek jev)
typeset -g MT_ANY="(${(j:|:)MT_LLMS})"      # as a pattern: [[ $llm == $~MT_ANY ]]
for m in $MT_CHATS; do : ${MT_LOOK[$m.bg]:=default} ${MT_LOOK[$m.fg]:=default}; done; unset m
# The real logos, two characters each, when their font is installed (app/logos, installed by build-app.sh). Without it the
# plain marks above: these characters would show as empty boxes. MT_LOGOS=0|1 decides instead of the font file (tests).
if [[ ${MT_LOGOS:-auto} == 1 || ( ${MT_LOGOS:-auto} == auto && -f $HOME/Library/Fonts/MXTmuxLogos.ttf ) ]]; then
  MT_LOOK[claude.mark]=$'\U1CE1A\U1CE1B' MT_LOOK[codex.mark]=$'\U1CE1C\U1CE1D' MT_LOOK[gemini.mark]=$'\U1CE1E\U1CE1F' MT_LOOK[perplexity.mark]=$'\U1CE20\U1CE21'
  MT_LOOK[mistral.mark]=$'\U1CE22\U1CE23' MT_LOOK[deepseek.mark]=$'\U1CE24\U1CE25' MT_LOOK[ollama.mark]=$'\U1CE26\U1CE27' MT_LOOK[jev.mark]=$'\U1CE28\U1CE29' MT_LOOK[grok.mark]=$'\U1CE2A\U1CE2B'
  MT_LOOK[gemini.acc]='#5b8cff' MT_LOOK[logos]=1   # logos stand on the bar without a box (style.sh); this blue reads on a dark bar
fi
# Claude's mascot, three characters wide, drawn by app/font/MultitaskTmuxMark.ttf (installed in ~/Library/Fonts); without it: its logo, or ✻
typeset -g MT_MASCOT=0
[[ -e ${MT_FONT:-$HOME/Library/Fonts/MultitaskTmuxMark.ttf} ]] && MT_MASCOT=1 MT_LOOK[claude.mark]=$'\U10CA40\U10CA41\U10CA42'
# Codex has the OpenAI logo, as wide (app/font/MultitaskTmuxCodex.ttf); without it: the small logo above, or >_. It turns while Codex works (MT_SPIN, played by sidebar.sh; needs MultitaskTmuxSpin.ttf, else it is still). It takes the colours of the mascot: red = needs input, blue = to review
[[ -e ${MT_CODEX_FONT:-$HOME/Library/Fonts/MultitaskTmuxCodex.ttf} ]] && MT_LOOK[codex.mark]=$'\U10CA90\U10CA91\U10CA92' MT_LOOK[codex.logo]=1
typeset -ga MT_SPIN=()
[[ -n $MT_LOOK[codex.logo] && -e ${MT_SPIN_FONT:-$HOME/Library/Fonts/MultitaskTmuxSpin.ttf} ]] && MT_SPIN=("$MT_LOOK[codex.mark]" $'\U10CA93\U10CA94\U10CA95' $'\U10CA96\U10CA97\U10CA98' $'\U10CA99\U10CA9A\U10CA9B')
# While Claude works its mascot walks, looking left and right, winks, and whistles now and then: "face:seconds" steps, played by sidebar.sh, which also
# puts the face in its own pane title ("face <the logo of Codex><the face>"), where the tab titles (style.sh) read it. Needs MultitaskTmuxFaces.ttf; else it is still.
# In the other states it has one still face each (MT_FACE): dizzy, in red (claude.ask) = needs input, sunglasses, in blue (mt_review) = to review, smile = ready, asleep = idle.
typeset -ga MT_ANIM=() MT_WHISTLE=(); typeset -gA MT_FACE=()
[[ $MT_MASCOT == 1 && -e ${MT_FACES:-$HOME/Library/Fonts/MultitaskTmuxFaces.ttf} ]] && {
  MT_FACE=(input $'\U10CA71\U10CA72\U10CA73' review $'\U10CA77\U10CA78\U10CA79' ready $'\U10CA5C\U10CA5D\U10CA5E' idle $'\U10CA7A\U10CA7B\U10CA7C')
  MT_ANIM=(  # walks looking left, walks looking right, winks
    $'\U10CA7D\U10CA7E\U10CA7F:0.25' $'\U10CA80\U10CA81\U10CA82:0.25' $'\U10CA7D\U10CA7E\U10CA7F:0.25' $'\U10CA80\U10CA81\U10CA82:0.25' "$MT_LOOK[claude.mark]:0.4"
    $'\U10CA83\U10CA84\U10CA85:0.25' $'\U10CA86\U10CA87\U10CA88:0.25' $'\U10CA83\U10CA84\U10CA85:0.25' $'\U10CA86\U10CA87\U10CA88:0.25' "$MT_LOOK[claude.mark]:0.9"
    $'\U10CA56\U10CA57\U10CA58:0.4' "$MT_LOOK[claude.mark]:0.8" )
  MT_WHISTLE=( $'\U10CA89\U10CA8A\U10CA8B:0.45' $'\U10CA8C\U10CA8D\U10CA8E:0.45' $'\U10CA89\U10CA8A\U10CA8B:0.45' $'\U10CA8C\U10CA8D\U10CA8E:0.45' $'\U10CA89\U10CA8A\U10CA8B:0.45' $'\U10CA8C\U10CA8D\U10CA8E:0.45' $'\U10CA89\U10CA8A\U10CA8B:0.45' $'\U10CA8C\U10CA8D\U10CA8E:0.45' "$MT_LOOK[claude.mark]:0.6" )   # now and then after a round: one time in ten (about once a minute)
}
# The boards bar draws the same faces smaller, next to the logo of Codex: MT_SMALL[<face>] = that face at three quarters (MultitaskTmuxSmall.ttf; without it: as large as in the titles)
typeset -gA MT_SMALL=()
(( $#MT_FACE )) && [[ -e ${MT_SMALL_FONT:-$HOME/Library/Fonts/MultitaskTmuxSmall.ttf} ]] && MT_SMALL=(
  "$MT_LOOK[claude.mark]" $'\U10CAA0\U10CAA1\U10CAA2' $'\U10CA56\U10CA57\U10CA58' $'\U10CAA6\U10CAA7\U10CAA8'      # still, winks
  "$MT_FACE[ready]" $'\U10CAAC\U10CAAD\U10CAAE' "$MT_FACE[input]" $'\U10CAC1\U10CAC2\U10CAC3' "$MT_FACE[review]" $'\U10CAC7\U10CAC8\U10CAC9' "$MT_FACE[idle]" $'\U10CACA\U10CACB\U10CACC'
  $'\U10CA7D\U10CA7E\U10CA7F' $'\U10CACD\U10CACE\U10CACF' $'\U10CA80\U10CA81\U10CA82' $'\U10CAD0\U10CAD1\U10CAD2' $'\U10CA83\U10CA84\U10CA85' $'\U10CAD3\U10CAD4\U10CAD5' $'\U10CA86\U10CA87\U10CA88' $'\U10CAD6\U10CAD7\U10CAD8'      # walks
  $'\U10CA89\U10CA8A\U10CA8B' $'\U10CAD9\U10CADA\U10CADB' $'\U10CA8C\U10CA8D\U10CA8E' $'\U10CADC\U10CADD\U10CADE' )      # whistles
# Which model runs in a tab, one rule for the title bar, the tab colours, the dashboard and the boards bar:
#   tagged (@llm = one of MT_LLMS, set by ▷ and by the hooks): yes while ▷ owns the tab (@llm_run) or anything but a shell
#   prompt is in front; not tagged (a Claude typed by hand whose tag was lost): by the name of the program in front.
# mt_llm <@llm> <pane_current_command> <@llm_run> : REPLY = one of MT_LLMS, or ""
mt_llm() {
  REPLY=$1
  if [[ $1 != $~MT_ANY ]]; then case $2 in claude|[0-9]*.[0-9]*) REPLY=claude ;; codex) REPLY=codex ;; vibe|vibe-rs) REPLY=mistral ;; gemini|agy) REPLY=gemini ;; grok) REPLY=grok ;; *) REPLY="" ;; esac
  elif [[ -z $3 && $2 == (zsh|bash|sh|fish) ]]; then REPLY=""; fi
}
mt_look_on() {  # mt_look_on <model> : the same rule as a tmux format (title bar)
  local byname='#{==:#{pane_current_command},codex}'
  [[ $1 == claude ]] && byname='#{m/r:^(claude|[0-9]+[.][0-9]+.*)$,#{pane_current_command}}'
  [[ $1 == gemini ]] && byname='#{m/r:^(gemini|agy)$,#{pane_current_command}}'
  [[ $1 == grok ]] && byname='#{==:#{pane_current_command},grok}'
  if [[ $1 == (perplexity|mistral|ollama|deepseek|jev) ]]; then   # a Python program: only its tag tells
    print -r -- "#{&&:#{==:#{@shared},},#{&&:#{==:#{@llm},$1},#{||:#{@llm_run},#{!=:#{m/r:^(zsh|bash|fish|sh)\$,#{pane_current_command}},1}}}}"; return
  fi
  print -r -- "#{&&:#{==:#{@shared},},#{?#{m/r:^$MT_ANY\$,#{@llm}},#{&&:#{==:#{@llm},$1},#{||:#{@llm_run},#{!=:#{m/r:^(zsh|bash|fish|sh)\$,#{pane_current_command}},1}}},$byname}}"
}

mt_x0() {
  tmux list-panes -t "$1" -f "$MT_TILE" -F '#{@label} #{pane_left} #{pane_width}' 2>/dev/null |
    awk '$1=="SIDEBAR"{print $2 + $3 + 1; f=1; exit} END{if(!f) print 0}'
}

mt_idle() {
  REPLY=""; (( ${1:-0} > 86400 )) || return 0
  local hrs=$(( $1 / 3600 ))
  REPLY="idle $(( hrs / 24 ))d $(( hrs % 24 ))h"
}
mt_idle_text() { mt_idle "$1"; [[ -n $REPLY ]] && print -r -- "$REPLY"; true; }
mt_stamp() { local -a zt; REPLY=0; zstat -A zt "$1" 2>/dev/null && REPLY="$zt[2].$zt[8].$zt[10]"; true; }
mt_lib_stamp() {  # REPLY = the stamp of this file and of the fonts it looks for: the bar and the dashboard start again when it changes
  local f s=""
  for f in "$1" "$HOME/Library/Fonts/MXTmuxLogos.ttf" "${MT_FONT:-$HOME/Library/Fonts/MultitaskTmuxMark.ttf}" "${MT_FACES:-$HOME/Library/Fonts/MultitaskTmuxFaces.ttf}" "${MT_CODEX_FONT:-$HOME/Library/Fonts/MultitaskTmuxCodex.ttf}" "${MT_SPIN_FONT:-$HOME/Library/Fonts/MultitaskTmuxSpin.ttf}" "${MT_SMALL_FONT:-$HOME/Library/Fonts/MultitaskTmuxSmall.ttf}"; do mt_stamp "$f"; s+="$REPLY/"; done
  REPLY=$s
}
mt_tty_time() { local -a zt; REPLY=0; [[ -n $1 ]] && zstat -A zt +mtime "$1" 2>/dev/null && REPLY=$zt[1]; true; }   # last read/write on a pane's terminal

mt_review() {  # mt_review <colours.review> : REPLY = that colour for text and for the mascot; the default (a dark blue, made for backgrounds) lighter
  REPLY='#4d9fff'; [[ $1 != colour27 && $1 =~ '^(colour[0-9]{1,3}|#[0-9a-fA-F]{6})$' ]] && REPLY=$1; true
}
mt_sgr() {  # mt_sgr <colour setting> <fallback "5;N"> : colour part of an SGR sequence ("5;160" or "2;r;g;b")
  local c=$1
  if [[ $c == colour<-> ]]; then print -r -- "5;${c#colour}"
  elif [[ $c == \#[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F] ]]; then print -r -- "2;$((16#${c[2,3]}));$((16#${c[4,5]}));$((16#${c[6,7]}))"
  else print -r -- "$2"; fi
}

# mt_model [own pane id] : fills
#   BOARDS (ordered: by @order when set (ws.sh move), then board, board-2, ...)  HERE (board that holds the live sidebar)
#   B_FOLD 1 = folded (@folded, ws.sh fold): only its name is shown
#   B_NAME B_IN B_INU B_RV B_WK B_TABS B_SHELLS B_IDLE B_ARMED   (per board)   B_LLM[<board>.<model>] = its tabs running that model
#   B_ROWS  one line per tab, by number: "label<TAB>pane<TAB><model>|shell<TAB>status<TAB>seen 0|1<TAB>selected 0|1"
#           status = input review working ready shell run:<program> idle:<seconds>;  B_MIN the same for minimized tabs
#   USE     the usage and machine lines at the bottom, "kind|..." (state/usage.bar, written by dashboard.sh)
#   B_DIR   folder of its most recently used tab, B_DIRS every tab folder (one per line): what the git refresher is asked about
#   B_GIT   "ts|branch|changed|ahead|behind|other repos|pr|slow" from state/git.<board> (gitbar.py), B_GITB its branch, B_GITDIR the folder it was made for
#   ANY_WORKING  LAST_ACT (latest key/click on any board)  OWN_W OWN_H (size of the pane given)
# A tab = a T-labelled pane that is not a slot placeholder, not the CRM box, not a pop-out placeholder.
mt_model() {
  local own=$1 sep=$'\x1f' SD=${MT_STATE:-$HOME/.config/tmux-board/state} now=$EPOCHSECONDS
  local id s lab shared slot vof cmd llm st ack tn sact tty arm w h lrun ts f line; local -a zt
  local ord fold pa wa pl dir mb ml nm kind stat p k n; local -A dirp; local -a keyed gl
  typeset -gA B_FOLD B_NAME B_IN B_INU B_RV B_WK B_TABS B_SHELLS B_IDLE B_ARMED B_LLM B_ORDER B_DIR B_DIRS B_GIT B_GITB B_GITDIR B_MIN B_ROWS
  B_FOLD=() B_MIN=() B_ROWS=() B_ORDER=() B_DIR=() B_DIRS=() B_GIT=() B_GITB=() B_GITDIR=()
  typeset -ga BOARDS USE; typeset -g HERE="" ANY_WORKING=0 LAST_ACT=0 OWN_W=0 OWN_H=0
  typeset -A last busy
  B_NAME=() B_IN=() B_INU=() B_RV=() B_WK=() B_TABS=() B_SHELLS=() B_IDLE=() B_ARMED=() B_LLM=() BOARDS=() USE=()
  while IFS=$sep read -r id s lab shared slot vof cmd llm st ack tn sact tty arm w h lrun ord fold pa wa pl dir mb ml nm; do
    [[ $id == $own ]] && { OWN_W=$w OWN_H=$h; }
    nm=${nm//[[:cntrl:]]/ }      # the name you gave the tab (✎), else its folder, as in its title; last field of its row
    [[ -n $nm ]] || { [[ $dir == $HOME ]] && nm=home || nm=${${dir:t}//[[:cntrl:]]/ }; }
    if [[ -n $mb || $lab == T<-> ]]; then
      mt_llm "$llm" "$cmd" "$lrun"; kind=${REPLY:-shell}
    fi
    if [[ -n $mb ]]; then   # a minimized tab (tabs.sh minimize): listed under its board, by name (its folder without one): it has no T number now
      [[ $st == working ]] && ANY_WORKING=1
      case $st in input|working) stat=$st ;; review) stat=review; [[ $ack == 1 ]] && stat=ready ;; *) stat=ready; [[ $kind == shell ]] && stat=shell ;; esac
      B_MIN[$mb]+="${ml:-T}"$'\t'"$id"$'\t'"$kind"$'\t'"$stat"$'\t'"$(( ack == 1 ))"$'\t0\t'"$nm"$'\n'
      continue
    fi
    [[ $s == board* ]] || continue
    (( sact > LAST_ACT )) && LAST_ACT=$sact
    if [[ -z ${B_TABS[$s]} ]]; then
      BOARDS+=($s); B_TABS[$s]=0 B_IN[$s]=0 B_INU[$s]=0 B_RV[$s]=0 B_WK[$s]=0 B_SHELLS[$s]=0 last[$s]=0 busy[$s]=0
      B_NAME[$s]=${tn:-${s/%board/board-1}} B_ARMED[$s]=$arm B_ORDER[$s]=$ord B_FOLD[$s]=$(( ${fold:-0} == 1 ))
    fi
    [[ $shared == SIDEBAR ]] && HERE=$s
    [[ $lab == T<-> && -z $slot && -z $shared && -z $vof ]] || continue
    (( B_TABS[$s]++ ))
    mt_llm "$llm" "$cmd" "$lrun"
    [[ -n $REPLY ]] && B_LLM[$s.$REPLY]=$(( ${B_LLM[$s.$REPLY]:-0} + 1 ))
    p=1; [[ $pl == 1 ]] && p=2; [[ $pa == 1 && $wa == 1 ]] && p=3      # the tab used last decides which repository the bar shows
    (( p > ${dirp[$s]:-0} )) && { dirp[$s]=$p; B_DIR[$s]=$dir; }
    [[ $'\n'${B_DIRS[$s]}$'\n' == *$'\n'"$dir"$'\n'* ]] || B_DIRS[$s]+="${B_DIRS[$s]:+$'\n'}$dir"
    if [[ $llm != $~MT_ANY ]]; then
      case $cmd in claude|[0-9]*.[0-9]*) llm=claude ;; codex) llm=codex ;; gemini|agy) llm=gemini ;; grok) llm=grok ;; *) llm="" ;; esac
    fi
    ts=0 stat=ready
    if [[ -z $llm && $cmd == (zsh|bash|sh|fish) ]]; then      # plain shell: its terminal's last read/write
      (( B_SHELLS[$s]++ ))
      mt_tty_time "$tty"; ts=$REPLY stat=shell
    else
      [[ -z $llm ]] && stat=run:$cmd
      case $st in input|working) stat=$st ;; review) [[ $ack == 1 ]] && stat=ready || stat=review ;; esac
      case $st in
        input)   (( B_IN[$s]++ )); [[ $ack == 1 ]] || (( B_INU[$s]++ )); busy[$s]=1 ;;
        working) (( B_WK[$s]++ )); ANY_WORKING=1; busy[$s]=1 ;;
        review)  [[ $ack == 1 ]] || (( B_RV[$s]++ )) ;;
      esac
      if [[ $st != (input|working) ]]; then
        f=$SD/${id#%}; line=""; [[ -r $f ]] && line=$(<$f)
        ts=${${line#*\|}%%\|*}; [[ $ts == <-> ]] || ts=0
      fi
    fi
    (( ts == 0 )) && busy[$s]=1            # unknown age: never called idle
    (( ts > last[$s] )) && last[$s]=$ts
    [[ $stat != (input|working) ]] && (( ts > 0 && now - ts > 86400 )) && stat=idle:$(( now - ts ))
    B_ROWS[$s]+="$lab"$'\t'"$id"$'\t'"$kind"$'\t'"$stat"$'\t'"$(( ack == 1 ))"$'\t'"$(( pa == 1 && wa == 1 ))"$'\t'"$nm"$'\n'
  done < <(tmux list-panes -a -F "#{pane_id}$sep#{session_name}$sep#{@label}$sep#{@shared}$sep#{@slot}$sep#{@view_of}$sep#{pane_current_command}$sep#{@llm}$sep#{@state}$sep#{@ack}$sep#{@task_name}$sep#{session_activity}$sep#{pane_tty}$sep#{@ws_armed}$sep#{pane_width}$sep#{pane_height}$sep#{@llm_run}$sep#{@order}$sep#{@folded}$sep#{pane_active}$sep#{window_active}$sep#{pane_last}$sep#{pane_current_path}$sep#{@min_board}$sep#{@min_label}$sep#{@name}" 2>/dev/null)
  # the order of the bar: @order where ws.sh move set one, then board, board-2, board-3 ... (numeric)
  for s in $BOARDS; do
    k=${B_ORDER[$s]}
    if [[ $k != <-> ]]; then n=${${s#board}#-}; [[ $n == <-> ]] || n=1; k=$(( 100000 + n )); fi
    keyed+=("${(l:9::0:)k}|$s")
  done
  BOARDS=(${${(o)keyed}#*|})
  [[ -r $SD/usage.bar ]] && { USE=("${(@f)$(<$SD/usage.bar)}"); USE=(${USE:#}); }
  for s in $BOARDS; do
    B_ROWS[$s]=${(pj:\n:)${(on)${(f)B_ROWS[$s]}}}
    B_MIN[$s]=${(pj:\n:)${(on)${(f)B_MIN[$s]}}}
    B_IDLE[$s]=0
    (( B_TABS[$s] > 0 && ! busy[$s] && last[$s] > 0 )) && B_IDLE[$s]=$(( now - last[$s] ))
    f=$SD/git.$s
    if [[ -r $f ]]; then                                               # git line: only ever read here (gitbar.py writes it)
      gl=("${(@f)$(<$f)}"); k=${gl[1]%%|*}
      if [[ $k == <-> ]] && (( now - k < 600 )); then B_GIT[$s]=$gl[1] B_GITDIR[$s]=$gl[2]; k=${gl[1]#*|}; B_GITB[$s]=${k%%|*}; fi
    fi
  done
}

# mt_rows <height> : ROWS[y+1] = "<kind>|<board>[|<pane>]" for row y of the bar:
#   name|b  tab|b|pane  minhead|b  min|b|pane  git|b  sum|b (one row of counts instead of the tabs)  blank  new  date  use|n
# When the bar is too short for everything it gives up, in this order: the wide spacing (a blank row under the name of a
# board, two between boards), the blank rows, the git lines, the tabs of the other
# boards (sum), the usage lines, the tabs of the board on screen (sum). What still does not fit is cut.
mt_rows() {
  local H=$1 s r level nuse; typeset -ga ROWS
  for level in {-1..5}; do
    ROWS=(); nuse=0; (( level < 4 )) && nuse=$(( $#USE ? $#USE + 2 : 1 ))      # the date line, a blank row, the usage lines
    for s in $BOARDS; do
      (( $#ROWS )) && { (( level < 1 )) && ROWS+=("blank|"); (( level < 0 )) && ROWS+=("blank|"); }
      ROWS+=("name|$s"); (( B_FOLD[$s] )) && continue      # folded: its name alone
      (( level < 0 )) && ROWS+=("blank|")
      if (( level < 3 || (level < 5) && ${#HERE} )) && [[ $level -lt 3 || $s == $HERE ]]; then
        for r in ${(f)B_ROWS[$s]}; do ROWS+=("tab|$s|${${r#*$'\t'}%%$'\t'*}"); done
        if [[ -n $B_MIN[$s] ]]; then (( level < 1 )) && ROWS+=("blank|"); ROWS+=("minhead|$s"); fi
        for r in ${(f)B_MIN[$s]}; do ROWS+=("min|$s|${${r#*$'\t'}%%$'\t'*}"); done   # minimized tabs: click = restore
      else
        ROWS+=("sum|$s")
      fi
      (( level < 2 )) && [[ -n ${B_GITB[$s]} ]] && ROWS+=("git|$s")
    done
    (( $#ROWS + (level < 5 ? 2 : 0) + (nuse ? nuse + 1 : 0) <= H )) && break
  done
  (( $#ROWS + 2 <= H )) && ROWS+=("blank|" "new|")
  if (( nuse && $#ROWS + nuse + 1 <= H )); then      # at the very bottom of the bar
    while (( $#ROWS < H - nuse )); do ROWS+=("blank|"); done
    ROWS+=("date|"); (( $#USE )) && ROWS+=("blank|"); for (( r = 1; r <= $#USE; r++ )); do ROWS+=("use|$r"); done
  fi
  ROWS=("${(@)ROWS[1,H]}")
}
