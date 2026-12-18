#!/bin/zsh
# Opens the live CRM box as a pop-up on the board once a Terminal window is attached to it.
export PATH=/opt/homebrew/bin:/usr/bin:/bin
for i in {1..40}; do
  c=$(tmux list-clients -t board -F '#{client_name}' 2>/dev/null | tail -1)
  [[ -n $c ]] && break; sleep 0.5
done
[[ -z $c ]] && exit 1
sleep 1
tmux display-popup -c "$c" -E -w 74 -h 38 -T ' Panels ' "${0:A:h}/crmdash.sh -w"
