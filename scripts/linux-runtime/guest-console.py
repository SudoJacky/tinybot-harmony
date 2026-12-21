"""Expose the sandbox root shell on the private QEMU serial connection."""
import errno
import fcntl
import os
import select
import _signal  # CPython signal primitives, without loading the enum wrappers at boot.
import struct
import sys
import time
import termios

HEADER = struct.Struct("<BH")
SIZE = struct.Struct("<HH")
WINDOW = struct.Struct("HHHH")
RUN_SHELL = 5
RUN_JOB = 3
JOB_OUTPUT = 6
RUN_WEB = 7
ENVELOPE = 8
CANCEL_JOB = 4
INPUT = 1
RESIZE = 2
CHUNK = 16384
QUEUE = 256 * 1024


def handle_frames(pending, input_data, resize, control):
    while len(pending) >= HEADER.size:
        kind, size = HEADER.unpack_from(pending)
        if not ((kind in (INPUT, ENVELOPE) and 0 < size <= CHUNK) or (kind == RESIZE and size == SIZE.size)
                or (kind in (RUN_JOB, CANCEL_JOB, RUN_SHELL) and size == 1) or (kind == RUN_WEB and size == 2)):
            raise ValueError("invalid Linux console frame")
        end = HEADER.size + size
        if len(pending) < end:
            return
        if kind == INPUT:
            input_data(pending[HEADER.size:end])
        elif kind == ENVELOPE:
            control(kind, pending[HEADER.size:end])
        elif kind == RESIZE:
            columns, rows = SIZE.unpack_from(pending, HEADER.size)
            if not 2 <= columns <= 500 or not 2 <= rows <= 300:
                raise ValueError("invalid Linux console dimensions")
            resize(columns, rows)
        elif kind == RUN_WEB:
            port = int.from_bytes(pending[HEADER.size:end], 'little')
            if port < 1024:
                raise ValueError('invalid Linux app port')
            control(kind, port)
        else:
            control(kind)
        del pending[:end]


def web_listener(lines, port, owner):
    # Only expose a listener from the unprivileged workspace namespace. Shell
    # UIDs are disjoint. /proc/net/tcp uses little-endian IPv4 on our ARM guest.
    endpoints = {f'{address}:{port:04X}' for address in ('00000000', '0F02000A')}
    listeners = [row[7] for row in map(str.split, lines)
                 if len(row) > 7 and row[1] in endpoints and row[3] == '0A']
    return bool(listeners) and all(uid == str(owner) for uid in listeners)


def shell(serial, mapped):
    os.close(serial)
    # Only this fork sees the terminal's system packages. The trusted PID 1,
    # its Python modules, device nodes and per-job scratch disk stay separate.
    from linux_job import MS_BIND, MS_PRIVATE, MS_REC, mount
    os.unshare(os.CLONE_NEWNS)
    mount(None, "/", None, MS_PRIVATE | MS_REC)
    base = "/run/tinybot/terminal"
    for path in ("/bin", "/etc", "/home", "/lib", "/opt", "/root", "/sbin", "/tmp", "/usr", "/var"):
        mount(base + "/merged" + path, path, None, MS_BIND)
    mount(base + "/home", "/work", None, MS_BIND)
    os.setgroups([])
    os.unshare(os.CLONE_NEWUSER | os.CLONE_NEWNS)
    # The PTY is still private here. Tell init the namespaces exist before
    # it writes their maps, and wait for explicit acknowledgement.
    os.write(1, b"N")
    if os.read(mapped, 1) != b"M":
        raise RuntimeError("Sandbox shell ID mapping failed")
    os.close(mapped)
    os.setresgid(0, 0, 0)
    os.setresuid(0, 0, 0)
    # CPython ignores broken pipes. Interactive pipelines need the normal
    # UNIX disposition so writers terminate when their last reader exits.
    _signal.signal(_signal.SIGPIPE, _signal.SIG_DFL)
    _signal.signal(_signal.SIGXFSZ, _signal.SIG_DFL)
    os.chdir("/work")
    os.execve("/bin/sh", ["sh", "-i"], {
        "PATH": "/usr/sbin:/usr/bin:/sbin:/bin", "HOME": "/work", "TMPDIR": "/work",
        "USER": "root", "LOGNAME": "root", "TERM": "xterm-256color", "LANG": "C.UTF-8",
        "TINYBOT_TERMINAL": "1",
        "PS1": rf"\[\033[32m\]{os.uname().sysname}:\w#\[\033[0m\] ",
    })


def start_shell(serial, window):
    mapped, ack = os.pipe()
    try:
        pid, master = os.forkpty()
    except OSError:
        os.close(mapped)
        os.close(ack)
        raise
    if pid == 0:
        os.close(ack)
        try:
            shell(serial, mapped)
        finally:
            os._exit(127)
    os.close(mapped)
    try:
        if os.read(master, 1) != b"N":
            raise RuntimeError("Shell exited before creating its namespaces")
        # Inner root owns /work and the capture files as VM ID 65533.
        # Other shell IDs use a range disjoint from init and workspace jobs.
        for name in ("uid_map", "gid_map"):
            with open(f"/proc/{pid}/{name}", "w", encoding="ascii") as mapping:
                mapping.write("0 65533 1\n1 100000 65535\n")
        fcntl.ioctl(master, termios.TIOCSWINSZ, window)
        os.set_blocking(master, False)
        os.write(ack, b"M")
    except BaseException:
        os.close(master)
        os.close(ack)  # Release a child still waiting for its mapping.
        os.waitpid(pid, 0)
        raise
    os.close(ack)
    return pid, master


def kill_process(pid):
    os.kill(pid, _signal.SIGKILL)


class Runner:
    def __init__(self):
        import socket
        import subprocess
        self.channel, worker = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        with worker:
            # exec a clean parent so forked scripts cannot inspect the console's
            # terminal history or prior requests through inherited Python memory.
            self.process = subprocess.Popen(
                ["/usr/bin/python3", "-s", "-B", "-u", "/linux_runner.py", str(worker.fileno())],
                stdin=subprocess.DEVNULL, pass_fds=(worker.fileno(),),
                env={"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8", "HOME": "/work"})

    def start(self, request, data, output, packet):
        import socket
        from linux_protocol import needs_scratch, write_all
        write_all(packet, data)
        packet.seek(0)
        command = b"D" if needs_scratch(request) else b"M"
        # Only opaque routing keys enter the clean fork parent.
        if "mcpClose" in request or "mcpId" in request:
            import hashlib
            if "mcpClose" in request:
                target = request["mcpClose"]
                command = b"X" + (hashlib.sha256(target.encode()).digest() if target else b"")
            else:
                scope = request["mcpScope"] + "/" + request.get("packageKey", "")
                command = (b"S" + hashlib.sha256(request["mcpId"].encode()).digest() +
                           hashlib.sha256(scope.encode()).digest() + (b"P" if "packageKey" in request else b"M"))
        if "packageBytes" in request:
            command = b"R" + command
        if socket.send_fds(self.channel, [command], [output, packet.fileno()]) != len(command):
            raise OSError("failed to submit Linux worker request")
        return self.channel.fileno()

    def cancel(self):
        self.channel.sendall(b"C")

    def result(self):
        status = self.channel.recv(1)
        if status not in (b"\0", b"\1"):
            raise RuntimeError("Linux worker supervisor disconnected")
        return status


def flush_disk(path):
    with open(path, "rb", buffering=0) as disk:
        fcntl.ioctl(disk, 0x1261)  # BLKFLSBUF, drop block cache before host access


def read_pty(master):
    data = os.read(master, CHUNK)
    if len(data) < 1024 or len(data) == CHUNK:
        return data
    # A PTY may return only one line-discipline buffer per read. Drain up to
    # one transport frame without waiting for more data or delaying keystrokes.
    batch = bytearray(data)
    while len(batch) < CHUNK:
        try:
            part = os.read(master, CHUNK - len(batch))
        except BlockingIOError:
            break
        except OSError as error:
            if error.errno != errno.EIO:
                raise
            break  # Deliver the last bytes before the next read reports shell exit.
        if not part:
            break
        batch.extend(part)
    return batch


def last_input_key(data):
    # Only the final editing key matters. Skip any complete cursor reports
    # following it without changing the bytes forwarded to the PTY.
    end = len(data)
    while end and data[end - 1] == ord("R"):
        start = data.rfind(b"\x1b[", 0, end)
        if start < 0:
            break
        row, _, col = data[start + 2:end - 1].partition(b";")
        if not row.isdigit() or not col.isdigit():
            break
        end = start
    return data[end - 1] if end else None


def select_mirror(name):
    # Only fixed, build-time profiles are reachable. Never write through a
    # symlink or a path in the terminal's writable overlay.
    if name not in ("aliyun", "tencent", "official"):
        raise ValueError("unknown Linux package mirror")
    path = "/run/tinybot/mirror"
    target = "/tinybot-mirrors/" + name
    if not os.path.isdir(target):
        raise ValueError("missing Linux package mirror configuration")
    os.symlink(target, path + ".new")
    try:
        os.replace(path + ".new", path)
    except OSError:
        os.unlink(path + ".new")
        raise


def main():
    serial = os.open(sys.argv[1], os.O_RDWR | os.O_NONBLOCK)
    discard_fd = os.open(os.devnull, os.O_WRONLY)
    window = WINDOW.pack(24, 80, 0, 0)
    sys.path.insert(0, "/")  # Only init's read-only image contains these modules.
    select_mirror("aliyun")
    shell_pid, master = start_shell(serial, window)
    frames, to_shell, to_host = bytearray(), bytearray(), bytearray()
    job_done = job_output = shared = runner = None
    packet = bytearray()
    reply = None
    exchange = False
    web_port = 0
    web_ready = False
    next_web_check = 0.0
    background = set()
    ready = editing = False
    last_input = 0.0
    next_pty_read = 0.0

    # At startup the exchange disk is private to init. The host submits its first
    # command only after our ready frame. Prewarm launches no user code.
    with open("/dev/vdb", "rb", buffering=0) as disk:
        if disk.read(4) == b"TBW1":
            runner = Runner()
            import linux_shell_task

    def resize(columns, rows):
        nonlocal window
        window = WINDOW.pack(rows, columns, 0, 0)
        fcntl.ioctl(master, termios.TIOCSWINSZ, window)

    def input_data(data):
        nonlocal editing, last_input, next_pty_read
        next_pty_read = 0.0  # Deliver the response to new keyboard input immediately.
        if shared is not None and data == b"\x03":
            shared.stop(shell_pid)
            return
        # ash asks for the cursor position at each prompt. A terminal's CSI
        # row;col R reply does not edit the current input line.
        key = last_input_key(data)
        if key is not None:
            editing = key not in (3, 4, 10, 13)
            last_input = time.monotonic()
        to_shell.extend(data)

    def idle_prompt():
        return (not to_shell and not editing and os.tcgetpgrp(master) == shell_pid
                and not termios.tcgetattr(master)[3] & termios.ICANON)

    def output(data, kind=INPUT):
        for offset in range(0, len(data), CHUNK):
            part = data[offset:offset + CHUNK]
            to_host.extend(HEADER.pack(kind, len(part)) + part)

    def task_output(data):
        output(data, JOB_OUTPUT)

    def finish_shared(shell_exit=None):
        nonlocal shared
        try:
            result = shared.result(task_output, shell_exit)
            if not result:
                return
            finish(result)
        except (ValueError, OSError) as error:
            task_error(error)
        shared.close(background)
        shared = None

    def finish(result):
        from linux_protocol import encode_result
        output(encode_result(result), ENVELOPE)
        output(b"\0", RUN_JOB)

    def task_error(error):
        finish({"error": str(error)})

    def control(kind, value=0):
        nonlocal job_done, job_output, shared, web_port, web_ready, next_web_check, reply, exchange, runner
        if kind == ENVELOPE:
            from linux_protocol import MAX_ENVELOPE
            if job_done is not None or shared is not None or len(packet) + len(value) > MAX_ENVELOPE:
                raise ValueError("unexpected Linux request fragment")
            packet.extend(value)
            return
        if kind == CANCEL_JOB:
            web_port = 0
            if job_done is not None:
                runner.cancel()
            elif shared is not None:
                shared.stop(shell_pid)
            return
        if job_done is not None or shared is not None:
            raise RuntimeError("job already active")
        import json
        from linux_protocol import uses_exchange
        data = bytes(packet)
        packet.clear()
        request = json.loads(data)
        if kind == RUN_JOB and set(request) == {"packageMirror"}:
            try:
                select_mirror(request["packageMirror"])
                finish(request)
            except (ValueError, OSError) as error:
                task_error(error)
            return
        exchange = uses_exchange(request)
        if kind in (RUN_JOB, RUN_WEB):
            try:
                if runner is None:
                    runner = Runner()
                if exchange:
                    flush_disk("/dev/vdb")
                # Only the trusted supervisor and isolated PID 1 share this
                # anonymous in-memory file. User stdout can never forge a receipt.
                reply = os.fdopen(os.memfd_create("linux-packet"), "w+b", buffering=0)
                reader, writer = os.pipe()
                try:
                    job_done = runner.start(request, data, writer, reply)
                    job_output = reader
                    web_port, web_ready, next_web_check = value, False, 0.0
                except BaseException:
                    os.close(reader)
                    raise
                finally:
                    os.close(writer)
            except OSError as error:
                if reply is not None:
                    reply.close()
                    reply = None
                task_error(error)
        elif not idle_prompt() or time.monotonic() - last_input < 0.12:
            reason = 2 if editing else (3 if to_shell or time.monotonic() - last_input < 0.12 else 4)
            to_host.extend(HEADER.pack(RUN_JOB, 1) + bytes([reason]))
        else:
            from linux_shell_task import ShellTask
            try:
                shared = ShellTask(discard_fd, request)
                to_shell.extend(shared.command)
            except (ValueError, OSError, KeyError) as error:
                task_error(error)

    while True:
        if not ready and idle_prompt():
            to_host[:0] = b"TBC6"
            ready = True
        reads = [serial] if len(to_shell) < QUEUE else []
        delay = max(0.0, next_pty_read - time.monotonic()) if next_pty_read else 0.0
        if not delay:
            next_pty_read = 0.0
            if len(to_host) < QUEUE:
                reads.append(master)
        if shared is not None:
            reads.extend(shared.pipes)
            reads.append(shared.status_fd)
        if job_output is not None:
            reads.append(job_output)
        elif job_done is not None:
            # EOF on the private output pipe precedes the completion frame.
            reads.append(job_done)
        reads.extend(background)
        writes = ([serial] if ready and to_host else []) + ([master] if to_shell else [])
        check_exit = not ready or (shared is not None and shared.cancelled_at is not None)
        timeout = delay or (0.05 if check_exit else None)
        if web_port:
            now = time.monotonic()
            if now >= next_web_check:
                from linux_protocol import GUEST_USER
                try:
                    with open('/proc/net/tcp', encoding='ascii') as table:
                        listening = web_listener(table, web_port, GUEST_USER)
                    if listening != web_ready:
                        web_ready = listening
                        output(bytes([1 if listening else 2]), RUN_WEB)
                        if not listening:
                            web_port = 0
                except OSError:
                    output(bytes([3]), RUN_WEB)
                    web_port = 0
                next_web_check = now + (1.0 if web_ready else 0.2)
            timeout = min(timeout if timeout is not None else 1.0, max(0.0, next_web_check - now))
        readable, writable, _ = select.select(reads, writes, [], timeout)
        for fd in writable:
            target = to_host if fd == serial else to_shell
            try:
                del target[:os.write(fd, target)]
            except BlockingIOError:
                pass
            except OSError as error:
                if fd != master or error.errno != errno.EIO:
                    raise
                to_shell.clear()
        for fd in readable:
            if fd == job_output:
                data = os.read(fd, CHUNK)
                if data:
                    task_output(data)
                else:
                    os.close(fd)
                    job_output = None
                continue
            if fd == job_done:
                status = runner.result()
                job_done = None
                web_port = 0
                with reply:
                    try:
                        if exchange:
                            flush_disk("/dev/vdb")
                    except OSError as error:
                        task_error(error)
                        reply = None
                        continue
                    if status == b"\0":
                        reply.seek(0)
                        output(reply.read(), ENVELOPE)
                reply = None
                output(status, RUN_JOB)
                continue
            if fd in background:
                if not os.splice(fd, discard_fd, 65536):
                    os.close(fd)
                    background.remove(fd)
                continue
            if fd not in (serial, master):
                # Reading the PTY may already have completed and closed this task.
                if shared is not None and fd in shared.pipes:
                    shared.drain(fd, task_output)
                elif shared is not None and fd == shared.status_fd:
                    finish_shared()
                continue
            try:
                data = read_pty(master) if fd == master else os.read(fd, CHUNK)
            except BlockingIOError:
                continue
            except OSError as error:
                if fd != master or error.errno != errno.EIO:
                    raise
                data = b""
            if fd == serial:
                if not data:
                    raise EOFError("Linux serial disconnected")
                frames.extend(data)
                handle_frames(frames, input_data, resize, control)
            elif data:
                if shared is not None:
                    finish_shared()
                output(data)
                # Line-buffered programs often write once per line. Let the PTY
                # collect the next lines while input and task control stay live.
                if len(data) < CHUNK and b"\n" in data:
                    next_pty_read = time.monotonic() + 0.012
            else:
                os.close(master)
                _, status = os.waitpid(shell_pid, 0)
                if shared is not None:
                    finish_shared(os.waitstatus_to_exitcode(status))
                editing = False
                to_shell.clear()
                shell_pid, master = start_shell(serial, window)
        if shared is not None and shared.cancelled_at is not None:
            if idle_prompt():
                finish_shared(130)
            elif time.monotonic() - shared.cancelled_at > 2:
                kill_process(shell_pid)
        # As init, also reap orphaned interactive subprocesses.
        while True:
            child = os.waitid(os.P_ALL, 0, os.WEXITED | os.WNOHANG | os.WNOWAIT)
            if not child or child.si_pid == shell_pid:
                break
            if runner is not None and child.si_pid == runner.process.pid:
                raise RuntimeError(f"Linux worker supervisor exited: {runner.process.wait()}")
            os.waitpid(child.si_pid, 0)


if __name__ == "__main__":
    main()
