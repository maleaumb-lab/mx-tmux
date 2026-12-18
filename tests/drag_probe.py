import os, pty, sys, time, subprocess, select, fcntl, termios, struct
sock = sys.argv[1]; coords = sys.argv[2:]   # "x,y" 1-based list: press, drag..., release
pid, fd = pty.fork()
if pid == 0:
    os.environ["TERM"] = "xterm-256color"
    os.execvp("tmux", ["tmux", "-S", sock, "attach", "-t", "board"])
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 61, 202, 0, 0))
def pump(t=0.4):
    end = time.time() + t
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.05)
        if r:
            try: os.read(fd, 65536)
            except OSError: return
pump(1.0)
def sz(): return subprocess.run(["tmux","-S",sock,"list-panes","-t","board:","-F","#{@label}=#{pane_width}x#{pane_height}@#{pane_left},#{pane_top}"],capture_output=True,text=True).stdout.split()
print("START", [a for a in sz() if a.startswith(("T1","T2"))])
def send(s): os.write(fd, s.encode()); pump(0.25)
x, y = map(int, coords[0].split(","))
send(f"\x1b[<0;{x};{y}M")
for c in coords[1:-1]:
    x, y = map(int, c.split(",")); send(f"\x1b[<32;{x};{y}M")
x, y = map(int, coords[-1].split(",")); send(f"\x1b[<32;{x};{y}M")
print("MID", [a for a in sz() if a.startswith(("T1","T2"))], subprocess.run(["tmux","-S",sock,"display","-p","-t","board:","#{pane_id} mode=#{pane_in_mode} sel=#{selection_present}"],capture_output=True,text=True).stdout.strip())
send(f"\x1b[<0;{x};{y}m")
os.kill(pid, 15)
