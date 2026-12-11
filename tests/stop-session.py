from contextlib import ExitStack
import os
import shutil
import signal
import stat
import subprocess
import sys
import time

session = int(sys.argv[1])
mode = sys.argv[2]


def read_mark(descriptor):
    if not stat.S_ISREG(os.fstat(descriptor).st_mode):
        return None
    line, newline, _ = os.read(descriptor, 256).partition(b'\n')
    fields = line.split()
    if not newline or len(fields) != 4 or not all(field.isdigit() for field in fields):
        return None
    return tuple(int(field) for field in fields)


def open_and_signal(path, pid):
    descriptor = None
    sent = False
    try:
        try:
            descriptor = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
            mark = read_mark(descriptor)
        except OSError:
            mark = None
        if mark is None or mark[0] != pid or mark[3] != session:
            print(f'送らなかった {pid} マークが合わない', flush=True)
            return None
        try:
            actual = (pid, parent_of(pid), os.getpgid(pid), os.getsid(pid))
            if actual != mark:
                raise ProcessLookupError
            if not os.fstat(descriptor).st_nlink:
                raise ProcessLookupError
            os.kill(pid, signal.SIGUSR2)
        except OSError:
            print(f'送らなかった {pid} プロセスが合わない', flush=True)
            return None
        sent = True
        return descriptor
    finally:
        if descriptor is not None and not sent:
            os.close(descriptor)


def parent_of(pid):
    result = subprocess.run(['ps', '-p', str(pid), '-o', 'ppid='], capture_output=True, text=True)
    fields = result.stdout.split()
    return int(fields[0]) if result.returncode == 0 and len(fields) == 1 and fields[0].isdigit() else None


def send_stacks(directory):
    sent = []
    with ExitStack() as files:
        for name in sorted((n for n in os.listdir(directory) if n.isascii() and n.isdigit() and int(n) > 0), key=int):
            pid = int(name)
            descriptor = open_and_signal(os.path.join(directory, name), pid)
            if descriptor is None:
                continue
            files.callback(os.close, descriptor)
            sent.append((pid, descriptor))
            print(f'送った {pid}', flush=True)
        if not sent:
            return False
        time.sleep(1)
        for pid, descriptor in sent:
            with open(descriptor, 'rb', closefd=False) as stream:
                stream.seek(0)
                mark = stream.readline(256)
                first = stream.read(8192)
                if first:
                    print(f'-- PID {pid} のスタック', flush=True)
                    sys.stdout.buffer.write(mark)
                    sys.stdout.buffer.write(first)
                    shutil.copyfileobj(stream, sys.stdout.buffer)
                    sys.stdout.buffer.flush()
    return True


if mode == 'STACKS':
    sys.exit(0 if send_stacks(sys.argv[3]) else 1)
listed = mode == 'LIST'
sig = None if mode in ('ALIVE', 'LIST') else getattr(signal, 'SIG' + mode)
found = False
columns = 'pid=,ppid=,pgid=,stat=,etime=,command=' if listed else 'pid=,stat='
listing = subprocess.run(['ps', '-A', '-o', columns], capture_output=True, text=True).stdout
for line in listing.splitlines():
    fields = line.split(maxsplit=5)
    stat_at = 3 if listed else 1
    if len(fields) <= stat_at or (fields[stat_at].startswith('Z') and not listed):
        continue
    pid = int(fields[0])
    try:
        if os.getsid(pid) != session:
            continue
        found = True
        if listed:
            print(' '.join(fields), flush=True)
        if sig is not None:
            os.kill(pid, sig)
    except OSError:
        pass
sys.exit(0 if found else 1)
