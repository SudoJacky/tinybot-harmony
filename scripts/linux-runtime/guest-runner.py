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

from linux_job import MS_PRIVATE, MS_REC, ScratchVolume, main as run_job, mount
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


def supervise(channel, output, packet):
    # PID 1 owns the whole process tree, even if a script calls setsid().
    pid = -1
    try:
        original = os.open("/proc/self/ns/pid", os.O_RDONLY)
        try:
            os.unshare(os.CLONE_NEWPID)
            try:
                pid = os.fork()
                if pid == 0:
                    run_worker(output, packet)
            finally:
                if pid != 0:
                    os.setns(original, os.CLONE_NEWPID)
        finally:
            os.close(original)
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


def serve(channel):
    os.unshare(os.CLONE_NEWNS)
    mount(None, "/", None, MS_REC | MS_PRIVATE)
    volume = ScratchVolume()
    while True:
        command, fds, flags, _ = socket.recv_fds(channel, 1, 2)
        if not command:
            return
        if command == b"C" and not fds:
            continue  # Cancellation crossed the completion notification.
        if command not in (b"D", b"M") or len(fds) != 2 or flags & (socket.MSG_TRUNC | socket.MSG_CTRUNC):
            raise ValueError("invalid Linux worker request")
        with os.fdopen(fds[0], "wb", buffering=0) as output, os.fdopen(fds[1], "r+b", buffering=0) as packet:
            try:
                try:
                    if command == b"D":
                        volume.acquire()
                    success = supervise(channel, output.fileno(), packet.fileno())
                finally:
                    volume.release()
            except (OSError, subprocess.CalledProcessError) as error:
                report_error(packet, error)
                success = True  # The error itself is the response.
        channel.sendall(b"\0" if success else b"\1")


if __name__ == "__main__":
    with socket.socket(fileno=int(sys.argv[1])) as control:
        serve(control)
