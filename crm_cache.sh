#!/bin/zsh
# Keeps $MT_STATE/crm_compact.txt (the banner's panels box) fresh (every 15 s; panels.py caches per panel) while a banner dashboard exists; one loop for all boards.
export PATH=/opt/homebrew/bin:/usr/bin:/bin
R=${0:A:h}; ST=${MT_STATE:-$HOME/.config/tmux-board/state}
[[ -f $ST/crm_cache.pid ]] && kill -0 $(<$ST/crm_cache.pid) 2>/dev/null && exit 0
print $$ > $ST/crm_cache.pid; trap 'rm -f $ST/crm_cache.pid' EXIT
banner_alive() { local s; for s in ${(f)"$(tmux ls -F '#{session_name}' 2>/dev/null | grep '^board')"}; do [[ $(tmux show -v -t $s @layout 2>/dev/null) == banner ]] && return 0; done; return 1; }
while banner_alive; do
  if [[ -n $MT_CRM_CMD ]]; then out=$($MT_CRM_CMD 2>/dev/null)
  else out=$(MT_LINES=$(( ${$("$R/settings.sh" get layout.banner_height 2>/dev/null):-12} - 3 )) /usr/bin/python3 -I "$R/panels.py" --compact 2>/dev/null); fi
  [[ -n $out ]] || out=" Panels offline"
  print -r -- "$out" > $ST/.crm.tmp && mv -f $ST/.crm.tmp $ST/crm_compact.txt
  sleep 15
done
