-- MultitaskTmux: pull the latest board and open it in ONE Terminal window (every board is in its left bar).
-- If a window already shows a board, Terminal just comes to the front: no second window.
-- Every Apple event is guarded: a slow Finder/Terminal or an unanswered dialog never shows an error alert.
on run
	set repo to (POSIX path of (path to home folder)) & ".config/tmux-board" -- the link build-app.sh makes to the clone, wherever it lives
	try
		do shell script "cd " & quoted form of repo & " && GIT_TERMINAL_PROMPT=0 /usr/bin/git -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=5 pull --ff-only -q 2>&1"
	end try -- offline or diverged: keep the local version
	set attached to "0"
	try
		set attached to do shell script "/opt/homebrew/bin/tmux list-clients -F '#{session_name}' 2>/dev/null | /usr/bin/grep -c '^board' || true"
	end try
	if attached is not "0" and attached is not "" then
		try
			with timeout of 10 seconds
				tell application "Terminal" to activate
			end timeout
		end try
		return
	end if
	set sb to {0, 0, 1700, 1050}
	try
		with timeout of 10 seconds
			tell application "Finder" to set sb to bounds of window of desktop
		end timeout
	end try
	try
		with timeout of 30 seconds
			tell application "Terminal"
				activate
				do script "/opt/homebrew/bin/board"
				delay 0.3
				set bounds of front window to {0, 25, item 3 of sb, item 4 of sb}
			end tell
		end timeout
	end try
end run
