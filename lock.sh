#!/bin/zsh
# Keeps the DASHBOARD in its place; its size is yours to change (drag a border or Ctrl-b r).
#   lock.sh save    remember the current layout as the allowed one
#   lock.sh check   if the dashboard left its place (grid: middle column with a tab above and below;
#                   banner: bottom row, full width) or got smaller than 20x3, restore the saved layout
export PATH=/opt/homebrew/bin:/usr/bin:/bin
S=${BOARD:-$(tmux display -p "#{session_name}" 2>/dev/null)}; S=${S:-board}
tmux has-session -t $S 2>/dev/null || exit 0
[[ $(tmux display -p -t $S "#{window_zoomed_flag}") == 1 ]] && exit 0
[[ $1 == check && $(tmux show -v -t $S @lock_busy 2>/dev/null) == 1 ]] && exit 0   # a layout change is in progress   # zoom is temporary, never a resize
geo=$(tmux list-panes -t $S -f '#{==:#{pane_floating_flag},0}' -F '#{@label} #{pane_left},#{pane_top},#{pane_width},#{pane_height} #{pane_id}')
dash=$(print -r -- "$geo" | awk '$1=="DASHBOARD"{print $2}')
sbar=$(print -r -- "$geo" | awk '$1=="SIDEBAR"{print $2}')   # boards bar: full-height column on the left, never resized by hand
X0=0; [[ -n $sbar ]] && { IFS=, read -r l t w h <<< "$sbar"; X0=$(( l + w + 1 )); }
win=$(tmux display -p -t $S '#{window_width}x#{window_height}')
n=$(print -r -- "$geo" | grep -c .)
STRIPS='#{P:#{?#{m:mt-strip*,#{pane_title}},1,}}'
save() {
  [[ -z $(tmux display -p -t $S "$STRIPS") ]] || return 0      # a tab blinks (alerts.sh): its strips would be in the saved layout
  # nothing new: nothing is written (tmux redraws the whole window for every option that is set)
  [[ "$(tmux display -p -t $S '#{==:#{@lock_layout},#{window_layout}}|#{@lock_dash}|#{@lock_win}|#{@lock_n}|#{@lock_sb}')" == "1|$dash|$win|$n|$sbar" ]] && return 0
  tmux set -t $S @lock_layout "$(tmux display -p -t $S '#{window_layout}')" \; set -t $S @lock_dash "$dash" \; \
    set -t $S @lock_win "$win" \; set -t $S @lock_n "$n" \; set -t $S @lock_sb "$sbar"
}
case $1 in
  save) save ;;
  check)
    [[ "$(tmux show -v -t $S @lock_win 2>/dev/null)" != "$win" || "$(tmux show -v -t $S @lock_n 2>/dev/null)" != "$n" ]] && { save; exit; }
    IFS=, read -r l t w h <<< "$dash"; WW=${win%x*} WH=${win#*x}
    if [[ $(tmux show -v -t $S @layout 2>/dev/null) == banner ]]; then (( l == X0 && l + w == WW && t + h == WH )); else (( l > X0 && l + w < WW )); fi   # grid: anywhere in the middle column (T4 closed = dashboard reaches the bottom)
    placed=$(( ! $? )); [[ -n $dash ]] || placed=1 w=99 h=99      # hidden dashboard: only the bar is guarded
    sbok=1; saved=$(tmux show -v -t $S @lock_sb 2>/dev/null) && { [[ $saved == "$sbar" ]] || sbok=0; }   # never saved with a bar yet: nothing to compare
    # the saved layout only helps if it is about the panes that are here now (same count is not enough:
    # after a swap or a migration it would put every pane in another pane's cell)
    lay=$(tmux show -v -t $S @lock_layout 2>/dev/null); same=1
    if [[ $lay == *'"I":"%'* ]]; then
      for id in $(print -r -- "$geo" | awk '{print $NF}'); do [[ $lay == *"\"I\":\"$id\""* ]] || same=0; done
    fi
    if [[ -n $dash$sbar ]] && (( same )) && (( ! placed || w < 20 || h < 3 || ! sbok )); then
      source "${0:A:h}/mt.zsh"; mt_strips_off
      act=$(tmux display -p -t $S '#{pane_id}')   # the saved layout names its own active pane: put focus back where you were
      tmux select-layout -t $S "$lay"
      tmux select-pane -t "$act" 2>/dev/null
      if (( sbok )); then tmux display-message -t $S "The dashboard stays in its place (min 20x3): resize it, don't move it"
      else tmux display-message -t $S "The boards bar keeps its width (change it in Settings > Layout)"; fi
    else
      save
    fi ;;
esac
