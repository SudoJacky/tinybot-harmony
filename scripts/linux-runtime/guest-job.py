"""Run one unprivileged Linux job and stream its optional directory snapshots."""
import ctypes
from functools import cache
import json
import os
import resource
import select
import shutil
import signal
import stat
import struct
import subprocess
import sys
import time

if __name__ == "__main__":
    sys.path.insert(0, "/")  # Allow direct isolated invocation on the guest.

from linux_protocol import CapturedOutput, encode_result, pending_bytes, read_exact, uses_exchange, write_all

@cache
def linux_mount():
    call = ctypes.CDLL(None, use_errno=True).mount
    call.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_ulong, ctypes.c_char_p]
    call.restype = ctypes.c_int
    return call


TREE_OFFSET = 4 * 1024 * 1024
FILE_LIMIT = 128 * 1024 * 1024
CHUNK = 1024 * 1024
GUEST_USER = 65534
ENTRY = struct.Struct("<IBQ")


def safe_parts(path):
    parts = path.split("/")
    if (len(path.encode()) >= 4096 or
            any(not part or part in (".", "..") or "\\" in part or
                any(ord(char) < 32 or ord(char) == 127 for char in part) for part in parts)):
        raise ValueError("invalid sandbox directory path")
    return parts


def copy_exact(source, destination, size):
    while size > 0:
        data = source.read(min(CHUNK, size))
        if not data:
            raise ValueError("truncated Linux file")
        write_all(destination, data)
        size -= len(data)


def restore_tree(stream, size, root, writable):
    def owned(path, mode):
        os.chmod(path, mode)
        if writable:
            os.chown(path, GUEST_USER, GUEST_USER)

    os.mkdir(root)
    owned(root, 0o700 if writable else 0o555)
    remaining = size
    while remaining:
        if remaining < ENTRY.size:
            raise ValueError("invalid Linux directory record")
        path_size, kind, file_size = ENTRY.unpack(read_exact(stream, ENTRY.size))
        remaining -= ENTRY.size
        if not 0 < path_size < 4096 or path_size + file_size > remaining:
            raise ValueError("invalid Linux directory record size")
        path = os.path.join(root, *safe_parts(read_exact(stream, path_size).decode("utf-8")))
        if kind == 0 and file_size == 0:
            os.mkdir(path)
            owned(path, 0o700 if writable else 0o555)
        elif kind == 1:
            with open(path, "xb", buffering=0) as file:
                copy_exact(stream, file, file_size)
            owned(path, 0o600 if writable else 0o444)
        else:
            raise ValueError("invalid Linux directory entry type")
        remaining -= path_size + file_size


def collect_tree(root, stream):
    def record(path, kind, size):
        safe_parts(path)
        encoded = path.encode("utf-8")
        write_all(stream, ENTRY.pack(len(encoded), kind, size))
        write_all(stream, encoded)

    def walk(parent, prefix):
        with os.scandir(parent) as children:
            for child in children:
                path = prefix + child.name
                if child.is_dir(follow_symlinks=False):
                    fd = os.open(child.name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)
                    try:
                        record(path, 0, 0)
                        walk(fd, path + "/")
                    finally:
                        os.close(fd)
                elif child.is_file(follow_symlinks=False):
                    fd = os.open(child.name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=parent)
                    with os.fdopen(fd, "rb", buffering=0) as file:
                        info = os.fstat(fd)
                        if not stat.S_ISREG(info.st_mode):
                            raise ValueError("project directory contains a non-regular file")
                        record(path, 1, info.st_size)
                        copy_exact(file, stream, info.st_size)
                        if file.read(1):
                            raise ValueError("a project file changed while being read")
                else:
                    raise ValueError("project directory accepts regular files and directories only")

    fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        start = stream.tell()
        walk(fd, "")
        return stream.tell() - start
    finally:
        os.close(fd)


# Only trusted, fixed paths cross the mount boundary. No helper processes
# are needed for the three per-job namespace mounts.
MS_NOSUID, MS_NODEV, MS_NOATIME = 2, 4, 1024
MS_BIND, MS_REC, MS_PRIVATE = 4096, 16384, 1 << 18
SCRATCH = "/run/tinybot/volume"
TASK = SCRATCH + "/task"


def mount(source, target, filesystem, flags=0, options=None):
    def encoded(value):
        return None if value is None else os.fsencode(value)

    if linux_mount()(encoded(source), encoded(target), encoded(filesystem), flags, encoded(options)) != 0:
        code = ctypes.get_errno()
        raise OSError(code, os.strerror(code), target)


def needs_scratch(request):
    return ("projectBytes" in request or "mountBytes" in request or bool(request.get("outputs")) or
            sum(item["bytes"] for item in request.get("inputs", ())) > 8 * 1024 * 1024)


class ScratchVolume:
    """One guest-owned volume, never truncated underneath the mounted filesystem."""

    def __init__(self):
        self.mounted = False
        self.active = False

    def acquire(self, request):
        if not needs_scratch(request):
            return
        if not self.mounted:
            os.makedirs(SCRATCH, mode=0o700, exist_ok=True)
            subprocess.run(["/sbin/mke2fs", "-t", "ext4", "-q", "-F", "-m", "0",
                            "-O", "^has_journal", "-E", "lazy_itable_init=1,nodiscard", "/dev/vdc"], check=True)
            mount("/dev/vdc", SCRATCH, "ext4", MS_NOSUID | MS_NODEV | MS_NOATIME, "discard")
            os.chmod(SCRATCH, 0o700)
            self.mounted = True
        # mkdir is deliberately exclusive. Even an interrupted cleanup can
        # never make the next task inherit an earlier writable directory.
        os.mkdir(TASK, 0o700)
        self.active = True
        os.mkdir(TASK + "/work", 0o700)

    def release(self):
        if self.active:
            # Only after namespace PID 1 and every detached child have exited.
            shutil.rmtree(TASK)
            self.active = False


def prepare_workspace(on_disk):
    if on_disk:
        mount(TASK + "/work", "/work", None, MS_BIND)
    else:
        mount("tmpfs", "/work", "tmpfs", MS_NOSUID | MS_NODEV, "size=24m")
    os.chmod("/work", 0o1777)


def drop_privileges():
    os.setgroups([])
    os.setgid(GUEST_USER)
    os.setuid(GUEST_USER)
    resource.setrlimit(resource.RLIMIT_NOFILE, (64, 64))


def run_captured(program, env, output=None):
    with (open(os.devnull, "wb", buffering=0) as discard,
          subprocess.Popen(program, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           env=env, preexec_fn=drop_privileges, start_new_session=True) as process):
        capture = CapturedOutput(discard.fileno())
        pipes = {process.stdout.fileno(): "stdout", process.stderr.fileno(): "stderr"}
        def drain(fd, name, limit=65536):
            count, sample = capture.drain(fd, name, limit)
            if output is not None and sample:
                write_all(output, sample)
            return count

        try:
            done = os.pidfd_open(process.pid)
            try:
                while True:
                    ready, _, _ = select.select([done, *pipes], [], [])
                    if done in ready:
                        break
                    for fd in ready:
                        count = drain(fd, pipes[fd])
                        if not count:
                            del pipes[fd]
            finally:
                os.close(done)
        finally:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        # A detached writer must not hold the receipt open after the command exits.
        for fd, name in pipes.items():
            remaining = pending_bytes(fd)
            while remaining:
                count = drain(fd, name, remaining)
                remaining -= count
        return capture.receipt(process.wait())


def restore_inputs(request, stream):
    for item in request.get("inputs", []):
        path, size = item["path"], item["bytes"]
        parts = safe_parts(path)
        if path != "input" and (len(parts) < 2 or parts[0] != "inputs"):
            raise ValueError("invalid input path")
        if len(parts) > 1:
            os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "xb", buffering=0) as target:
            copy_exact(stream, target, size)
        os.chmod(path, 0o444)


def prepare_outputs(paths):
    for path in paths:
        if path == "output":
            continue
        parts = safe_parts(path)
        if len(parts) < 2 or parts[0] != "outputs":
            raise ValueError("invalid output path")
        parent = ""
        for part in parts[:-1]:
            parent = os.path.join(parent, part)
            if not os.path.exists(parent):
                os.mkdir(parent, 0o700)
                os.chown(parent, GUEST_USER, GUEST_USER)


def collect_outputs(paths, stream, remaining):
    # Only emit requested regular files. Never follow links, including parent
    # components replaced by the program while the job was running.
    sizes = []
    for path in paths:
        parts = safe_parts(path)
        directory = os.open(".", os.O_RDONLY | os.O_DIRECTORY)
        try:
            for part in parts[:-1]:
                child = os.open(part, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=directory)
                os.close(directory)
                directory = child
            fd = os.open(parts[-1], os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
        finally:
            os.close(directory)
        with os.fdopen(fd, "rb", buffering=0) as source:
            info = os.fstat(fd)
            if not stat.S_ISREG(info.st_mode):
                raise ValueError("output must be a regular file")
            if info.st_size > remaining:
                raise ValueError("output files exceed the transfer budget")
            copy_exact(source, stream, info.st_size)
            if source.read(1):
                raise ValueError("output changed while being read")
            sizes.append(info.st_size)
            remaining -= info.st_size
    return sizes


def job_environment(request):
    arguments = request.get("args", {})
    if not isinstance(arguments, dict):
        raise ValueError("args must be a JSON object")
    encoded = json.dumps(arguments, ensure_ascii=False, separators=(",", ":"), allow_nan=False)
    if len(encoded.encode("utf-8")) > 16384:
        raise ValueError("args exceed 16 KiB")
    env = {"PATH": "/usr/bin:/bin", "HOME": "/work", "TMPDIR": "/work", "LANG": "C.UTF-8",
           "TINYBOT_ARGS": encoded}
    if "webPort" in request:
        port = request["webPort"]
        if type(port) is not int or not 1024 <= port <= 65535:
            raise ValueError("invalid web app port")
        env["PORT"] = str(port)
    return env


def run_job(request, disk, output=None):
    started = time.monotonic_ns()
    program = {"shell": ["/bin/sh"], "python": ["/usr/bin/python3", "-B", "-u"]}[request["language"]]
    project = request.get("projectBytes")
    mounts = request.get("mountBytes")
    inputs, outputs = request.get("inputs", []), request.get("outputs", [])
    if len(inputs) > 24 or len(outputs) > 24:
        raise ValueError("too many file transfers")
    lengths = [item["bytes"] for item in inputs]
    if any(type(size) is not int or size < 0 for size in lengths) or sum(lengths) > FILE_LIMIT:
        raise ValueError("invalid input file sizes")
    for length in (project, mounts):
        if length is not None and (type(length) is not int or length < 0):
            raise ValueError("invalid Linux directory stream length")
    if disk is not None:
        capacity = disk.seek(0, os.SEEK_END)
        if TREE_OFFSET + (project or 0) + (mounts or 0) + sum(lengths) > capacity:
            raise ValueError("Linux directory stream exceeds the exchange disk")
        disk.seek(TREE_OFFSET)
    on_disk = needs_scratch(request)
    prepare_workspace(on_disk)
    os.chdir("/work")
    env = job_environment(request)
    if project is not None:
        restore_tree(disk, project, "project", writable=True)
        env["TINYBOT_PROJECT_DIR"] = "/work/project"
    if mounts is not None:
        restore_tree(disk, mounts, "mounts", writable=False)
        env["TINYBOT_MOUNTS_DIR"] = "/work/mounts"
    with open("task", "x", encoding="utf-8") as script:
        script.write(request["source"])
    restore_inputs(request, disk)
    prepare_outputs(outputs)
    running = time.monotonic_ns()
    receipt = run_captured(program + ["task"], env, output)
    collecting = time.monotonic_ns()
    if receipt["exitCode"] == 0 and disk is not None:
        disk.seek(TREE_OFFSET)
        if project is not None:
            receipt["projectBytes"] = collect_tree("project", disk)
        if outputs:
            receipt["sizes"] = collect_outputs(outputs, disk, min(FILE_LIMIT, capacity - disk.tell()))
    receipt.update(guestSetupMs=(running - started) // 1_000_000, guestRunMs=(collecting - running) // 1_000_000,
                   guestCollectMs=(time.monotonic_ns() - collecting) // 1_000_000, scratchDisk=on_disk)
    return receipt


def main(request, output, response):
    try:
        mount(None, "/", None, MS_REC | MS_PRIVATE)
        mount("proc", "/proc", "proc")
        if uses_exchange(request):
            with open("/dev/vdb", "r+b", buffering=0) as disk:
                result = run_job(request, disk, output)
                if "sizes" in result or "projectBytes" in result:
                    os.fsync(disk.fileno())
        else:
            result = run_job(request, None, output)
    except Exception as error:
        result = {"error": str(error)}
    write_all(response, encode_result(result))
