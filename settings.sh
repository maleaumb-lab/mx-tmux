#!/bin/zsh
# settings.sh get <dotted.key>          value from ~/.config/multitasktmux/settings.json, else defaults.json
# settings.sh set <dotted.key> <json>   atomic write; exit 1 if <json> is not valid JSON
# settings.sh look full|subtle|off|on   model look of Claude / ChatGPT tabs (llm_look.enabled, llm_look.strength)
export PATH=/opt/homebrew/bin:/usr/bin:/bin
setopt extendedglob
R=${0:A:h}
F=${MT_SETTINGS:-$HOME/.config/multitasktmux/settings.json}
# the user file, keeping only values whose type matches the default's (a hand-edited wrong shape never blocks anything)
user_json() {
  local u; u=$(jq -ec --slurpfile d "$R/defaults.json" '
    def clean($d): if type == "object" and ($d | type) == "object"
      then with_entries(.key as $k | if ($d | has($k)) then (if (.value | type) == ($d[$k] | type) then .value |= clean($d[$k]) else empty end) else . end)
      else . end;
    if type == "object" then clean($d[0]) else error end' "$F" 2>/dev/null) && print -r -- "$u" || print '{}'
}
SW=(colour220 colour214 colour196 colour160 colour41 colour34 colour39 colour27 colour135 colour211 colour245 colour255)
typeset -A LABEL=(colours.highlight "Highlight (focused border)" colours.input "Input badge" colours.review "Review badge"
  colours.working "Working" colours.title_active "Title text (focused)" colours.title "Title text (others)" colours.path "Folder name (worktree)")
show_menu() {  # show_menu <title> <client> name key command ...
  local title=$1 client=$2; shift 2
  local -a args=(display-menu); [[ -n $client ]] && args+=(-c "$client")   # two separate words
  args+=(-T "#[align=centre] $title " "$@")
  if [[ -n $MT_DRYRUN ]]; then print -r -- "tmux ${(qq)args[@]}"; else tmux "${args[@]}"; fi
}
run() { print -r -- "run-shell \"'$R/settings.sh' $* >/dev/null 2>&1 || true\""; }   # never opens view mode
menu() {  # menu main|colours|colour <key>|alerts|layout [client]   (inside a function $0 is the function's name: call the script by its path)
  local what=$1; shift
  case $what in
    main) show_menu "⚙ Settings" "$1" \
            "Colours ▸" c "$(run menu colours "'$1'")" \
            "Action alerts ▸" a "$(run menu alerts "'$1'")" \
            "Notifications ▸" n "$(run menu notifications "'$1'")" \
            "Model look ▸" m "$(run menu look "'$1'")" \
            "Actions and git ▸" g "$(run menu actions "'$1'")" \
            "Layout ▸" l "$(run menu layout "'$1'")" \
            "App icon ▸" i "$(run menu icon "'$1'")" "" \
            "Reset to defaults" r "$(run reset)" ;;
    colours) local items=() k i=1
      for k in colours.highlight colours.title_active colours.title colours.path colours.input colours.review colours.working; do
        items+=("#[fg=$("$R/settings.sh" get $k)]██#[default] ${LABEL[$k]}" $i "$(run menu colour $k "'$1'")"); ((i++))
      done
      show_menu "Colours" "$1" "${items[@]}" ;;
    colour) local key=$1 client=$2 items=() c i=0 cur=$("$R/settings.sh" get $1)
      for c in $SW; do items+=("#[fg=$c]██#[default] $c$([[ $c == $cur ]] && print ' ✓')" ${(l:1::0:)$(( i % 10 ))} "$(run pick $key $c)"); ((i++)); done
      show_menu "${LABEL[$key]}" "$client" "${items[@]}" "" "Custom…" x "$(run custom $key "'$client'")" ;;
    icon) local items=() n cur=$("$R/settings.sh" get app.icon)
      items=("Current$([[ $cur == current ]] && print ' ✓')" c "run-shell -b \"'$R/icon.sh' current\"")
      for n in {1..20}; do [[ -f $R/app/icon-options/make_icon_option_$n.py ]] && items+=("Option $n$([[ $cur == $n ]] && print ' ✓')" $n "run-shell -b \"'$R/icon.sh' $n\""); done
      show_menu "App icon" "$1" "${items[@]}" "" "Show all options" s "run-shell -b \"open '$R/app/icon-options/contact_sheet.png'\"" ;;
    layout) local m=$("$R/settings.sh" get layout.mode) h=$("$R/settings.sh" get layout.banner_height) items=() n
      items=("Grid (dashboard in the centre)$([[ $m == grid ]] && print ' ✓')" g "$(run layout grid)"
             "Banner (dashboard at the bottom)$([[ $m == banner ]] && print ' ✓')" b "$(run layout banner)" "")
      local -A hk=(0 h 4 v 10 x 12 y 14 z)
      items+=("Dashboard hidden$([[ $h == 0 ]] && print ' ✓')" h "$(run height 0)")
      for n in 4 10 12 14; do items+=("Banner height $n rows$([[ $h == $n ]] && print ' ✓')" ${hk[$n]} "$(run height $n)"); done
      local sw=$("$R/settings.sh" get sidebar.width); local -A sk=(18 n 22 m 30 w); items+=("")
      for n in 18 22 30; do items+=("Boards bar $n columns$([[ $sw == $n ]] && print ' ✓')" ${sk[$n]} "$(run sidebar $n)"); done
      show_menu "Layout" "$1" "${items[@]}" ;;
    alerts) local items=() st opt i=1 on
      [[ $("$R/settings.sh" get alerts.enabled) == true ]] && on="on ✓" || on="off"
      items=("Alerts: $on" e "$(run toggle alerts.enabled)" "" "Preset: All" a "$(run preset all)"
             "Preset: Badge only" b "$(run preset badge)" "Preset: None" n "$(run preset none)" "")
      for st in input review; do
        for opt in badge fill outline blink; do
          [[ $st == review && $opt == badge ]] && continue      # a review has no sign in the title bar
          [[ $("$R/settings.sh" get alerts.$st.$opt) == true ]] && on="✓" || on=" "
          items+=("${(C)st}: ${(C)opt} $on" $i "$(run toggle alerts.$st.$opt)"); ((i = i % 9 + 1))
        done
      done
      show_menu "Action alerts" "$1" "${items[@]}" ;;
    notifications) local items=() k on i=1 lab
      for k in enabled input review done sound; do
        [[ $("$R/settings.sh" get notifications.$k) == true ]] && on="✓" || on=" "
        case $k in enabled) lab="Notifications";; input) lab="Needs your input";; review) lab="Ready for review";; done) lab="Done (answer)";; sound) lab="Sound";; esac
        items+=("$lab $on" $i "$(run toggle notifications.$k)"); ((i++))
      done
      show_menu "Mac notifications" "$1" "${items[@]}" ;;
    look) local on st=$("$R/settings.sh" get llm_look.strength)   # Claude tabs in Claude's colours, ChatGPT tabs in ChatGPT's
      [[ $("$R/settings.sh" get llm_look.enabled) == true ]] && on="on ✓" || on="off"
      show_menu "Model look" "$1" "Model look: $on" e "$(run toggle llm_look.enabled)" "" \
        "Full: mark, name and tab colours$([[ $st == full ]] && print ' ✓')" f "$(run look full)" \
        "Subtle: mark in the title bar only$([[ $st == subtle ]] && print ' ✓')" s "$(run look subtle)" ;;
    actions) local items=() k on i=1 lab
      for k in actions.enabled actions.auto_git git.enabled git.pr; do
        [[ $("$0" get $k) == true ]] && on="✓" || on=" "
        case $k in actions.enabled) lab="Buttons: ✓ allow / ▶ run git command";; actions.auto_git) lab="Run a lone git command by itself";;
          git.enabled) lab="Git line in the boards bar";; git.pr) lab="Pull request status (gh)";; esac
        items+=("$lab $on" $i "$(run toggle $k)"); ((i++))
      done
      show_menu "Actions and git" "$1" "${items[@]}" ;;
    *) tmux display-message "Coming soon: $what" ;;
  esac
}
path_of() { print -r -- "[\"${1//./\",\"}\"]"; }
case $1 in
  get)
    v=$(jq -r --argjson u "$(user_json)" --argjson p "$(path_of $2)" '(. * $u) | getpath($p) | if . == null then empty else tostring end' "$R/defaults.json" 2>/dev/null)
    [[ -n $v ]] || v=$(jq -r --argjson p "$(path_of $2)" 'getpath($p) | if . == null then empty else tostring end' "$R/defaults.json" 2>/dev/null)
    print -r -- "$v" ;;
  shade)      # shade input|review : background tint used by the "fill" alert (single source for alerts.sh and the window)
    c=$("$0" get colours.$2); d=$(jq -r ".colours.$2" "$R/defaults.json")
    if [[ $c == $d ]]; then [[ $2 == input ]] && print colour52 || print colour17; else print colour235; fi ;;
  resolve)    # everything the board really uses, as one JSON document (for the settings window)
    local -a icons=(current); local f n
    for f in "$R"/app/icon-options/option_<->.png(N); do n=${${f:t:r}#option_}; icons+=($n); done
    icons=(current ${(on)icons:#current})
    jq -c --argjson u "$(user_json)" --arg si "$("$0" shade input)" --arg sr "$("$0" shade review)" \
      --argjson ic "$(print -rl -- $icons | jq -R . | jq -sc .)" \
      '(try (. * $u) catch .) + {shades: {input: $si, review: $sr}, icons: $ic}' "$R/defaults.json" ;;
  get-many)   # one value per line, one jq call (wrong-shaped user values fall back to defaults)
    shift; ps=$(print -rl -- "$@" | jq -R 'split(".")' | jq -sc .)
    jq -r --argjson u "$(user_json)" --argjson ps "$ps" '. as $d | (try ($d * $u) catch $d) as $m
      | $ps[] | . as $p | (try ($m | getpath($p)) catch null) as $x | (if $x == null then ($d | getpath($p)) else $x end) | tostring' "$R/defaults.json" ;;
  set)
    print -r -- "$3" | jq . >/dev/null 2>&1 || { print -u2 "settings: not valid JSON: $3"; exit 1; }
    mkdir -p "${F:h}"
    if user_json | jq --argjson p "$(path_of $2)" --argjson v "$3" 'setpath($p; $v)' > "$F.tmp"; then mv -f "$F.tmp" "$F"
    else rm -f "$F.tmp"; exit 1; fi ;;
  validate)   # tmux colour: name, colourN (0-255) or #rrggbb
    c=$2
    [[ $c == colour<0-255> || $c == \#[0-9a-fA-F](#c6) ]] && exit 0
    [[ $c =~ '^(bright)?(black|red|green|yellow|blue|magenta|cyan|white)$' || $c == default ]] && exit 0
    exit 1 ;;
  pick)       # pick <key> <colour> : validate, save, apply
    "$0" validate "$3" || { tmux display-message "Invalid colour: $3" 2>/dev/null; exit 0; }
    "$0" set "$2" "\"$3\"" && "$0" apply ;;
  toggle)     # toggle <key> : flip a boolean, apply
    v=$("$0" get "$2"); [[ $v == true ]] && v=false || v=true
    "$0" set "$2" $v || exit 1
    [[ $2 == (notifications|actions|git|view).* ]] || "$0" apply ;;   # notifications are read at send time: nothing to restyle
  reset) rm -f "$F"; "$0" apply ;;
  llm) source "${0:A:h}/mt.zsh"; [[ $2 == shell || $2 == $~MT_ANY ]] || exit 2
       "$0" set llm.default "\"$2\"" ;;
  look)       # look full|subtle|off|on|cycle : how much of its product's look a Claude / ChatGPT tab wears
    case $2 in
      full|subtle) "$0" set llm_look.strength "\"$2\"" && "$0" set llm_look.enabled true ;;
      off) "$0" set llm_look.enabled false ;;
      on) "$0" set llm_look.enabled true ;;
      cycle) if [[ $("$0" get llm_look.enabled) != true ]]; then exec "$0" look full
             elif [[ $("$0" get llm_look.strength) == full ]]; then exec "$0" look subtle
             else exec "$0" look off; fi ;;
      *) exit 2 ;;
    esac
    "$0" apply ;;
  layout) [[ $2 == grid || $2 == banner ]] || exit 2; "$0" set layout.mode "\"$2\"" && "$R/layout.sh" to $2 ;;
  height) [[ $2 == 0 || $2 == 4 || $2 == 10 || $2 == 12 || $2 == 14 ]] || exit 2; "$0" set layout.banner_height $2
          for s in ${(f)"$(tmux ls -F '#{session_name}' 2>/dev/null | grep '^board')"}; do "$R/layout.sh" resize $s; done ;;
  sidebar)    # sidebar <16..40> : width of the boards bar on the left, applied to every board
    [[ $2 == <16-40> ]] || exit 2; "$0" set sidebar.width $2
    for s in ${(f)"$(tmux ls -F '#{session_name}' 2>/dev/null | grep '^board')"}; do "$R/layout.sh" resize $s; done ;;
  preset)     # preset all|badge|none
    case $2 in
      all)   v='{"badge":true,"fill":true,"outline":true,"blink":true}'; "$0" set alerts.enabled true ;;
      badge) v='{"badge":true,"fill":false,"outline":false,"blink":false}'; "$0" set alerts.enabled true ;;
      none)  v='{"badge":false,"fill":false,"outline":false,"blink":false}'; "$0" set alerts.enabled false ;;
      *) exit 2 ;;
    esac
    "$0" set alerts.input "$v" && "$0" set alerts.review "$v" && "$0" apply ;;
  apply)
    for s in ${(f)"$(tmux ls -F '#{session_name}' 2>/dev/null | grep '^board')"}; do
      BOARD=$s "$R/style.sh" &   # boards are styled in parallel
    done; wait
    [[ -x "$R/alerts.sh" ]] && "$R/alerts.sh" apply
    true ;;
  custom)     # custom <key> [client] : prompt for any colour
    # the answer goes into a tmux option (%%% = escaped for tmux), never into a shell command line
    args=(command-prompt); [[ -n $3 ]] && args+=(-c "$3"); args+=(-p "Colour - name or colourN or #rrggbb:" "set -g @mt_input \"%%%\" ; run-shell \"'$R/settings.sh' pick-input $2 >/dev/null 2>&1 || true\"")
    if [[ -n $MT_DRYRUN ]]; then print -r -- "tmux ${(qq)args[@]}"; else tmux "${args[@]}"; fi ;;
  pick-input) "$0" pick "$2" "$(tmux show -gv @mt_input 2>/dev/null)" ;;
  menu) shift; menu "$@" ;;
  *) print -u2 "usage: settings.sh get|set|validate|pick|toggle|reset|apply|custom|menu"; exit 2 ;;
esac
