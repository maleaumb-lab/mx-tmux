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

# ---- model look (settings llm_look.enabled, llm_look.strength = subtle | full)
# A Claude tab wears Claude Code's colours, a ChatGPT (Codex) tab ChatGPT's; shells, the boards bar, the dashboard,
# the CRM box and placeholders never do. tmux colours: a terminal without 24-bit colour gets the nearest of the 256.
#   acc/ink = the mark in the title bar (ink = text on a filled mark)   bg/fg = the tab itself (strength full)
typeset -gA MT_LOOK=(
  claude.acc '#d97757' claude.ink '#1f1a17' claude.bg 'default' claude.fg 'default' claude.mark '✻'  claude.name 'Claude'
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
mt_tty_time() { local -a zt; REPLY=0; [[ -n $1 ]] && zstat -A zt +mtime "$1" 2>/dev/null && REPLY=$zt[1]; true; }   # last read/write on a pane's terminal

mt_sgr() {  # mt_sgr <colour setting> <fallback "5;N"> : colour part of an SGR sequence ("5;160" or "2;r;g;b")
  local c=$1
  if [[ $c == colour<-> ]]; then print -r -- "5;${c#colour}"
  elif [[ $c == \#[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F] ]]; then print -r -- "2;$((16#${c[2,3]}));$((16#${c[4,5]}));$((16#${c[6,7]}))"
  else print -r -- "$2"; fi
}

# mt_model [own pane id] : fills
#   BOARDS (ordered: by @order when set (ws.sh move), then board, board-2, ...)  HERE (board that holds the live sidebar)
#   B_NAME B_IN B_INU B_RV B_WK B_TABS B_SHELLS B_IDLE B_ARMED   (per board)   B_LLM[<board>.<model>] = its tabs running that model
#   B_ACT   "<pane>\t<id>\t<kind>\t<text>": the line of the board's most urgent waiting tab (state/<pane>.last; input before review)
#   B_DIR   folder of its most recently used tab, B_DIRS every tab folder (one per line): what the git refresher is asked about
#   B_GIT   "ts|branch|changed|ahead|behind|other repos|pr|slow" from state/git.<board> (gitbar.py), B_GITB its branch, B_GITDIR the folder it was made for
#   ANY_WORKING  LAST_ACT (latest key/click on any board)  OWN_W OWN_H (size of the pane given)
# A tab = a T-labelled pane that is not a slot placeholder, not the CRM box, not a pop-out placeholder.
mt_model() {
  local own=$1 sep=$'\x1f' SD=${MT_STATE:-$HOME/.config/tmux-board/state} now=$EPOCHSECONDS
  local id s lab shared slot vof cmd llm st ack tn sact tty arm w h lrun ts f line; local -a zt
  local ord pa wa pl dir lid lkind ltext lprobe p k n; local -A actp dirp; local -a keyed gl
  typeset -gA B_NAME B_IN B_INU B_RV B_WK B_TABS B_SHELLS B_IDLE B_ARMED B_LLM B_ORDER B_ACT B_DIR B_DIRS B_GIT B_GITB B_GITDIR
  B_ORDER=() B_ACT=() B_DIR=() B_DIRS=() B_GIT=() B_GITB=() B_GITDIR=()
  typeset -ga BOARDS; typeset -g HERE="" ANY_WORKING=0 LAST_ACT=0 OWN_W=0 OWN_H=0
  typeset -A last busy
  B_NAME=() B_IN=() B_INU=() B_RV=() B_WK=() B_TABS=() B_SHELLS=() B_IDLE=() B_ARMED=() B_LLM=() BOARDS=()
  while IFS=$sep read -r id s lab shared slot vof cmd llm st ack tn sact tty arm w h lrun ord pa wa pl dir; do
    [[ $id == $own ]] && { OWN_W=$w OWN_H=$h; }
    [[ $s == board* ]] || continue
    (( sact > LAST_ACT )) && LAST_ACT=$sact
    if [[ -z ${B_TABS[$s]} ]]; then
      BOARDS+=($s); B_TABS[$s]=0 B_IN[$s]=0 B_INU[$s]=0 B_RV[$s]=0 B_WK[$s]=0 B_SHELLS[$s]=0 last[$s]=0 busy[$s]=0
      B_NAME[$s]=${tn:-$s} B_ARMED[$s]=$arm B_ORDER[$s]=$ord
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
    ts=0
    if [[ -z $llm && $cmd == (zsh|bash|sh|fish) ]]; then      # plain shell: its terminal's last read/write
      (( B_SHELLS[$s]++ ))
      mt_tty_time "$tty"; ts=$REPLY
    else
      case $st in
        input)   (( B_IN[$s]++ )); [[ $ack == 1 ]] || (( B_INU[$s]++ )); busy[$s]=1 ;;
        working) (( B_WK[$s]++ )); ANY_WORKING=1; busy[$s]=1 ;;
        review)  [[ $ack == 1 ]] || (( B_RV[$s]++ )) ;;
      esac
      if [[ $st != (input|working) ]]; then
        f=$SD/${id#%}; line=""; [[ -r $f ]] && line=$(<$f)
        ts=${${line#*\|}%%\|*}; [[ $ts == <-> ]] || ts=0
      fi
      if [[ $st == (input|review) && -r $SD/${id#%}.last ]]; then      # what it wants, in one line (hooks, mt_last.py)
        p=0; lid="" lkind="" ltext=""
        if [[ $st == input ]]; then [[ $ack == 1 ]] && p=3 || p=4; elif [[ $ack != 1 ]]; then p=2; fi
        IFS=$'\t' read -r lid lkind ltext lprobe < $SD/${id#%}.last
        [[ $p == 0 && $lkind == git ]] && p=1                           # a seen answer keeps its line only while a command waits
        (( p > ${actp[$s]:-0} )) && [[ -n $ltext ]] && { actp[$s]=$p; B_ACT[$s]="$id"$'\t'"$lid"$'\t'"$lkind"$'\t'"$ltext"; }
      fi
    fi
    (( ts == 0 )) && busy[$s]=1            # unknown age: never called idle
    (( ts > last[$s] )) && last[$s]=$ts
  done < <(tmux list-panes -a -F "#{pane_id}$sep#{session_name}$sep#{@label}$sep#{@shared}$sep#{@slot}$sep#{@view_of}$sep#{pane_current_command}$sep#{@llm}$sep#{@state}$sep#{@ack}$sep#{@task_name}$sep#{session_activity}$sep#{pane_tty}$sep#{@ws_armed}$sep#{pane_width}$sep#{pane_height}$sep#{@llm_run}$sep#{@order}$sep#{pane_active}$sep#{window_active}$sep#{pane_last}$sep#{pane_current_path}" 2>/dev/null)
  # the order of the bar: @order where ws.sh move set one, then board, board-2, board-3 ... (numeric)
  for s in $BOARDS; do
    k=${B_ORDER[$s]}
    if [[ $k != <-> ]]; then n=${${s#board}#-}; [[ $n == <-> ]] || n=1; k=$(( 100000 + n )); fi
    keyed+=("${(l:9::0:)k}|$s")
  done
  BOARDS=(${${(o)keyed}#*|})
  for s in $BOARDS; do
    B_IDLE[$s]=0
    (( B_TABS[$s] > 0 && ! busy[$s] && last[$s] > 0 )) && B_IDLE[$s]=$(( now - last[$s] ))
    f=$SD/git.$s
    if [[ -r $f ]]; then                                               # git line: only ever read here (gitbar.py writes it)
      gl=("${(@f)$(<$f)}"); k=${gl[1]%%|*}
      if [[ $k == <-> ]] && (( now - k < 600 )); then B_GIT[$s]=$gl[1] B_GITDIR[$s]=$gl[2]; k=${gl[1]#*|}; B_GITB[$s]=${k%%|*}; fi
    fi
  done
}

# mt_rows <height> : ROWS[y+1] = "<kind>|<board>" for row y of the bar (head, name, status, act, git, blank, new) and,
# per board, R_SHOW / R_ACT / R_GIT; R_NEW = the "+ New board" row fits. When the bar is too short for everything,
# the git lines go first, then the action lines (priority: name, badges, action line, git).
mt_rows() {
  local H=$1 s need git=1 act=1
  typeset -ga ROWS; typeset -gA R_SHOW R_ACT R_GIT; typeset -g R_NEW=0
  ROWS=(head) R_SHOW=() R_ACT=() R_GIT=()
  need=1; for s in $BOARDS; do (( need += 2 + (${#B_ACT[$s]} > 0) + (${#B_GITB[$s]} > 0) )); done
  if (( need > H )); then
    git=0; need=1; for s in $BOARDS; do (( need += 2 + (${#B_ACT[$s]} > 0) )); done
    (( need > H )) && act=0
  fi
  for s in $BOARDS; do
    (( $#ROWS + 2 > H )) && break
    ROWS+=("name|$s" "status|$s"); R_SHOW[$s]=1
    (( act )) && [[ -n ${B_ACT[$s]} ]] && (( $#ROWS < H )) && { ROWS+=("act|$s"); R_ACT[$s]=1; }
    (( git )) && [[ -n ${B_GITB[$s]} ]] && (( $#ROWS < H )) && { ROWS+=("git|$s"); R_GIT[$s]=1; }
  done
  (( $#ROWS + 2 <= H )) && { ROWS+=("blank|" "new|"); R_NEW=1; }
  true
}
