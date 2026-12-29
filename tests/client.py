"""A real tmux client on a pseudo-terminal, for the tests that need a window, a mouse or a key press. In a test:
    /usr/bin/python3 -I - "$ROOT/tests" <<'PYTHON'
    import sys; sys.path.insert(0, sys.argv[1]); from client import Client, tmux
As a program, client.py <session> <seconds>: a window that shows that board for so long, or until it is killed."""
import fcntl
import os
import pty
import select
import signal
import struct
import subprocess
import sys
import termios
import time


def tmux(*args):
    return subprocess.run(["tmux", *args], capture_output=True, text=True).stdout.strip()


class Client:
    def __init__(self, session="board", columns=202, rows=63):
        self.output = b""
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", rows, columns, 0, 0))
            os.environ["TERM"] = "xterm-256color"
            os.execvp("tmux", ["tmux", "attach", "-t", "=" + session])
        signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))      # the window goes with the test
        self.wait(lambda: str(self.pid) in tmux("list-clients", "-F", "#{client_pid}").split(), "no client attached")

    def __enter__(self):
        return self

    def __exit__(self, *_):
        os.kill(self.pid, signal.SIGKILL)

    def drain(self, seconds):
        """Reads what tmux draws (it waits for a client that does not read), for that long."""
        end = time.monotonic() + seconds
        while (left := end - time.monotonic()) > 0:
            if select.select([self.fd], [], [], left)[0]:
                try:
                    self.output = (self.output + os.read(self.fd, 65536))[-200000:]
                except OSError:
                    return

    def wait(self, check, what, seconds=12):
        """Until check() holds; else the test fails and says what."""
        end = time.monotonic() + seconds
        while not check():
            if time.monotonic() > end:
                raise SystemExit("    " + what)
            self.drain(0.05)

    def wait_output(self, text, seconds=5):
        self.wait(lambda: text.encode() in self.output, f"the window did not show {text!r}", seconds)

    def send(self, text, settle=0.03):
        os.write(self.fd, text.encode())
        self.drain(settle)

    def mouse(self, button, x, y, up=False):
        """0-based cell of the window. button: 0 press, 32 drag, 64 wheel up."""
        self.send(f"\033[<{button};{x + 1};{y + 1}{'m' if up else 'M'}")

    def click(self, x, y):
        self.mouse(0, x, y)
        self.mouse(0, x, y, up=True)

    def drag(self, *cells):
        self.mouse(0, *cells[0])
        for cell in cells[1:]:
            self.mouse(32, *cell)
        self.mouse(0, *cells[-1], up=True)


if __name__ == "__main__":
    with Client(sys.argv[1]) as window:
        window.drain(float(sys.argv[2]))
