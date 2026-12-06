import os
import pty
import sys

mode, stdin_path, answers_path, out_path, err_path = sys.argv[1:6]
assert sys.argv[6] == "--"
command = sys.argv[7:]
assert mode in ("tty", "notty")


def redirect():
    for fd, path, flags in (
        (0, stdin_path, os.O_RDONLY),
        (1, out_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC),
        (2, err_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC),
    ):
        opened = os.open(path, flags, 0o644)
        os.dup2(opened, fd)
        os.close(opened)


if mode == "tty":
    pid, master = pty.fork()
    if pid == 0:
        os.dup2(0, 9)
        redirect()
        os.execvp(command[0], command)
    with open(answers_path, "rb") as handle:
        os.write(master, handle.read())
    while True:
        try:
            if not os.read(master, 4096):
                break
        except OSError:
            break
else:
    pid = os.fork()
    if pid == 0:
        os.setsid()
        redirect()
        os.execvp(command[0], command)
_, status = os.waitpid(pid, 0)
if os.WIFSIGNALED(status):
    sys.exit(128 + os.WTERMSIG(status))
sys.exit(os.WEXITSTATUS(status))
