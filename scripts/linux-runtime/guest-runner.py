"""A clean, single-threaded Python parent for isolated workspace jobs."""
# Warm common standard-library extensions before forking. No user imports here.
import csv
import json
import math
import os
import select
import signal
import socket
import sqlite3
import subprocess
import sys
import tempfile

from linux_job import MS_PRIVATE, MS_REC, SCRATCH, ScratchVolume, main as run_job, mount, remove_private_tree
from linux_protocol import encode_result, write_all


def report_error(packet, error):
    packet.seek(0)
    packet.truncate()
    write_all(packet, encode_result({"error": str(error)}))


def run_worker(output, exchange):
    # The parent never reads a request, a result, or terminal data. Only this
    # one-shot namespace sees the packet. The script inherits no supervisor FDs.
    try:
        os.dup2(output, 3)
        os.dup2(exchange, 4)
        os.closerange(5, os.sysconf("SC_OPEN_MAX"))
        with os.fdopen(3, "wb", buffering=0) as stream, os.fdopen(4, "r+b", buffering=0) as packet:
            try:
                os.unshare(os.CLONE_NEWNS)
                request = json.load(packet)
                packet.seek(0)
                packet.truncate()
                run_job(request, stream, packet)
            except Exception as error:
                report_error(packet, error)
        os._exit(0)
    except BaseException:
        sys.excepthook(*sys.exc_info())
    finally:
        os._exit(125)


def fork_namespace():
    original = os.open("/proc/self/ns/pid", os.O_RDONLY)
    try:
        os.unshare(os.CLONE_NEWPID)
        pid = -1
        try:
            pid = os.fork()
        finally:
            if pid != 0:
                os.setns(original, os.CLONE_NEWPID)
        return pid
    finally:
        os.close(original)


def supervise(channel, output, packet):
    # PID 1 owns the whole process tree, even if a script calls setsid().
    pid = fork_namespace()
    if not pid:
        run_worker(output, packet)
    try:
        done = os.pidfd_open(pid)
        try:
            ready, _, _ = select.select([channel, done], [], [])
            if channel in ready:
                if channel.recv(1) != b"C":
                    raise RuntimeError("unexpected Linux worker control")
                os.kill(pid, signal.SIGKILL)
        finally:
            os.close(done)
    except BaseException:
        if pid > 0:
            os.kill(pid, signal.SIGKILL)
            os.waitpid(pid, 0)
        raise
    return os.waitpid(pid, 0)[1] == 0


class McpWorker:
    def __init__(self, packages):
        self.task = tempfile.mkdtemp(dir=SCRATCH) if packages else None
        self.control, child = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        with child:
            self.pid = fork_namespace()
            if not self.pid:
                try:
                    os.dup2(child.fileno(), 3)
                    os.closerange(4, os.sysconf("SC_OPEN_MAX"))
                    import linux_mcp
                    with socket.socket(fileno=3) as control:
                        linux_mcp.serve(control, self.task)
                finally:
                    os._exit(0)

    def close(self, cancel=False):
        self.control.close()
        # Allow a normal stop to close stdin first. On cancellation kill PID 1
        # immediately, including any helpers detached by the MCP subprocess.
        with os.fdopen(os.pidfd_open(self.pid), "rb", buffering=0) as done:
            if cancel or not select.select([done], [], [], 1.5)[0]:
                os.kill(self.pid, signal.SIGKILL)
        os.waitpid(self.pid, 0)
        if self.task:
            remove_private_tree(self.task)


def dispatch_mcp(channel, workers, key, packet):
    # Insertion order is LRU. Bound resident processes in the mobile guest,
    # independent of how many services the user configures.
    worker = workers.pop(key, None)
    if worker is None:
        if len(workers) >= 3:
            workers.pop(next(iter(workers))).close()
        worker = McpWorker(key.endswith(b"P"))
    status = b""
    try:
        socket.send_fds(worker.control, [b"Q"], [packet.fileno()])
        ready = select.select([channel, worker.control], [], [])[0]
        if channel in ready:
            if channel.recv(1) != b"C":
                raise RuntimeError("unexpected MCP worker control")
            return False
        status = worker.control.recv(1)
        if status == b"K":
            workers[key] = worker
        if not status:
            report_error(packet, "MCP worker stopped during request")
        return True
    finally:
        if status != b"K":
            worker.close(cancel=not status)


def serve(channel):
    os.unshare(os.CLONE_NEWNS)
    mount(None, "/", None, MS_REC | MS_PRIVATE)
    volume = ScratchVolume()
    workers = {}
    while True:
        ready = select.select([channel, *(worker.control for worker in workers.values())], [], [])[0]
        for key, worker in list(workers.items()):
            if worker.control in ready:
                workers.pop(key).close()
        if channel not in ready:
            continue
        command, fds, flags, _ = socket.recv_fds(channel, 80, 2)
        if not command:
            for worker in workers.values():
                worker.close()
            return
        if command == b"C" and not fds:
            continue  # Cancellation crossed the completion notification.
        if len(fds) != 2 or flags & (socket.MSG_TRUNC | socket.MSG_CTRUNC):
            raise ValueError("invalid Linux worker request")
        with os.fdopen(fds[0], "wb", buffering=0) as output, os.fdopen(fds[1], "r+b", buffering=0) as packet:
            try:
                try:
                    if command.startswith(b"R"):
                        # Never replace the lower directory of a mounted overlay.
                        for key in list(workers):
                            if workers[key].task:
                                workers.pop(key).close()
                        command = command[1:]
                    if command.startswith(b"X"):
                        for key in list(workers):
                            if key.startswith(command[1:]):
                                workers.pop(key).close()
                        packet.truncate(0)
                        write_all(packet, encode_result({"closed": True}))
                        success = True
                    elif command.startswith(b"S") and len(command) == 66:
                        if command.endswith(b"P"):
                            volume.acquire()
                        success = dispatch_mcp(channel, workers, command[1:], packet)
                    elif command in (b"D", b"M"):
                        if command == b"D":
                            volume.acquire()
                        success = supervise(channel, output.fileno(), packet.fileno())
                    else:
                        raise ValueError("invalid Linux worker command")
                finally:
                    volume.release()
            except (OSError, subprocess.CalledProcessError) as error:
                report_error(packet, error)
                success = True  # The error itself is the response.
        channel.sendall(b"\0" if success else b"\1")


if __name__ == "__main__":
    with socket.socket(fileno=int(sys.argv[1])) as control:
        serve(control)
