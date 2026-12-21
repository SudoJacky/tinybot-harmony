"""Run one unprivileged Linux job and stream its optional directory snapshots."""
import ctypes
from functools import cache
import json
import os
import resource
import select
import signal
import stat
import struct
import subprocess
import sys
import time

if __name__ == "__main__":
    sys.path.insert(0, "/")  # Allow direct isolated invocation on the guest.

from linux_protocol import (CapturedOutput, GUEST_USER, encode_result, needs_scratch, pending_bytes, read_exact,
                            uses_exchange, write_all)


@cache
def linux_mount():
    call = ctypes.CDLL(None, use_errno=True).mount
    call.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_ulong, ctypes.c_char_p]
    call.restype = ctypes.c_int
    return call


TREE_OFFSET = 4 * 1024 * 1024
FILE_LIMIT = 128 * 1024 * 1024
CHUNK = 1024 * 1024
DISK_BUFFER = 128 * 1024
ENTRY = struct.Struct("<IBQ")


def safe_parts(path):
    parts = path.split("/")
    if (len(path.encode()) >= 4096 or
            any(not part or part in (".", "..") or "\\" in part or
                any(ord(char) < 32 or ord(char) == 127 for char in part) for part in parts)):
        raise ValueError("invalid sandbox directory path")
    return parts


def copy_exact(source, destination, size):
    if not size:
        return
    data = memoryview(bytearray(min(CHUNK, size)))
    while size > 0:
        count = source.readinto(data[:size])
        if not count:
            raise ValueError("truncated Linux file")
        write_all(destination, data[:count])
        size -= count


def records(stream, size):
    # The caller consumes each file body before requesting the next header.
    remaining = size
    while remaining:
        if remaining < ENTRY.size:
            raise ValueError("invalid Linux directory record")
        path_size, kind, file_size = ENTRY.unpack(read_exact(stream, ENTRY.size))
        remaining -= ENTRY.size
        if not 0 < path_size < 4096 or path_size + file_size > remaining:
            raise ValueError("invalid Linux directory record size")
        yield read_exact(stream, path_size).decode("utf-8"), kind, file_size
        remaining -= path_size + file_size


def restore_tree(stream, size, root, writable):
    def owned(path, mode):
        os.chmod(path, mode)
        if writable:
            os.chown(path, GUEST_USER, GUEST_USER)

    os.mkdir(root)
    owned(root, 0o700 if writable else 0o555)
    for name, kind, file_size in records(stream, size):
        path = os.path.join(root, *safe_parts(name))
        if kind == 0 and file_size == 0:
            os.mkdir(path)
            owned(path, 0o700 if writable else 0o555)
        elif kind == 1:
            with open(path, "xb", buffering=0) as file:
                copy_exact(stream, file, file_size)
            owned(path, 0o600 if writable else 0o444)
        else:
            raise ValueError("invalid Linux directory entry type")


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


def remove_private_tree(root):
    # Never enumerate previous users' file names in the long-lived Python
    # parent or in the address space inherited by the next program.
    subprocess.run(["/bin/busybox", "rm", "-r", root], check=True)


class ScratchVolume:
    """One guest-owned volume, never truncated underneath the mounted filesystem."""

    def __init__(self):
        self.mounted = False
        self.active = False

    def acquire(self):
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
            remove_private_tree(TASK)
            self.active = False


def prepare_workspace(on_disk):
    if on_disk:
        mount(TASK + "/work", "/work", None, MS_BIND)
    else:
        mount("tmpfs", "/work", "tmpfs", MS_NOSUID | MS_NODEV, "size=24m")
    os.chmod("/work", 0o1777)


def mount_project(request, stream):
    size, key = request.get("projectBytes"), request.get("projectKey")
    if key is not None and (not isinstance(key, str) or not 1 <= len(key) <= 64 or not key.isascii()):
        raise ValueError("invalid Linux project token")
    base, marker = SCRATCH + "/base", SCRATCH + "/version"
    if size is not None:
        # Clear the token first. A cancelled import never identifies a partial base.
        if os.path.exists(marker):
            os.unlink(marker)
        if os.path.exists(base):
            remove_private_tree(base)
        if key is None:
            # New projects and legacy JSON imports must produce a canonical tree.
            restore_tree(stream, size, "project", writable=True)
            return
        restore_tree(stream, size, base, writable=True)
        with open(marker, "x", encoding="ascii") as version:
            version.write(key)
    else:
        with open(marker, encoding="ascii") as version:
            if version.read() != key:
                raise ValueError("Linux project snapshot no longer matches")
    # All backing paths live behind a root-only directory. The user sees
    # only this job's copy-on-write view. An empty upper means no writes.
    upper, work = TASK + "/upper", TASK + "/overlay-work"
    os.mkdir(upper, 0o700)
    os.chown(upper, GUEST_USER, GUEST_USER)
    os.mkdir(work, 0o700)
    os.mkdir("project", 0o700)
    mount("overlay", "project", "overlay", MS_NOSUID | MS_NODEV | MS_NOATIME,
          f"lowerdir={base},upperdir={upper},workdir={work},redirect_dir=on")


def project_unchanged(request):
    if "projectKey" not in request:
        return False
    with os.scandir(TASK + "/upper") as changes:
        return next(changes, None) is None


def mount_packages(request, stream, env, task=TASK):
    key = request.get("packageKey")
    if not isinstance(key, str) or not 1 <= len(key) <= 64 or not key.isascii():
        raise ValueError("invalid Linux package token")
    base, marker = SCRATCH + "/packages", SCRATCH + "/packages-version"
    if "packageBytes" in request:
        import tempfile
        size = request["packageBytes"]
        if type(size) is not int or not 0 < size <= FILE_LIMIT:
            raise ValueError("invalid Linux package archive size")
        if os.path.exists(marker):
            os.unlink(marker)
        if os.path.exists(base):
            remove_private_tree(base)
        os.mkdir(base, 0o700)
        os.chown(base, GUEST_USER, GUEST_USER)
        # SCRATCH itself stays root-only. Unpack with exactly the privileges of
        # the eventual user program, never in init or in a host filesystem.
        with tempfile.TemporaryFile(dir=task) as archive:
            copy_exact(stream, archive, size)
            archive.seek(0)
            subprocess.run(["/bin/busybox", "tar", "-xf", "-"], stdin=archive,
                           cwd=base, check=True, preexec_fn=drop_privileges)
        for name in ("node_modules", "python"):
            if not stat.S_ISDIR(os.lstat(base + "/" + name).st_mode):
                raise ValueError("invalid Linux package directory")
        with open(marker, "x", encoding="ascii") as version:
            version.write(key)
    else:
        with open(marker, encoding="ascii") as version:
            if version.read() != key:
                raise ValueError("Linux package snapshot no longer matches")
    # Build tools may write caches under node_modules. These writes are
    # disposable and must not change the installed copy for the next task.
    for name in ("node_modules", "python"):
        upper, work = task + "/" + name, task + "/" + name + "-work"
        os.mkdir(upper, 0o700)
        os.chown(upper, GUEST_USER, GUEST_USER)
        os.mkdir(work, 0o700)
        os.mkdir(name)
        mount("overlay", name, "overlay", MS_NOSUID | MS_NODEV | MS_NOATIME,
              f"lowerdir={base}/{name},upperdir={upper},workdir={work},redirect_dir=on")
    env["TINYBOT_PACKAGES"] = "/work"
    env["PYTHONPATH"] = "/work/python"
    env["PATH"] = "/work/node_modules/.bin:/work/python/bin:" + env["PATH"]


def drop_privileges():
    os.setgroups([])
    os.setgid(GUEST_USER)
    os.setuid(GUEST_USER)
    resource.setrlimit(resource.RLIMIT_NOFILE, (512, 512))


def run_python(env, web=False):
    import types

    os.environ.clear()
    os.environ.update(env)
    if web:
        # Reuse the warm interpreter without putting user modules on the
        # compiler's import path. Only esbuild resolves workspace packages.
        sys.argv = ["/usr/bin/tinybot-web", env["TINYBOT_ENTRY"]]
    else:
        sys.path[0] = os.getcwd()
        if "PYTHONPATH" in env:
            sys.path.insert(1, env["PYTHONPATH"])
        sys.argv = [env.get("TINYBOT_ENTRY", "task")]
    path = os.path.abspath(sys.argv[0])
    sys.orig_argv = [sys.executable, "-B", "-u", *sys.argv]
    main = types.ModuleType("__main__")
    main.__file__ = path
    main.__builtins__ = sys.modules["builtins"]
    sys.modules["__main__"] = main
    sys.modules.pop("linux_job", None)
    sys.modules.pop("linux_protocol", None)

    # Finalize CPython in the one-shot child, including non-daemon threads,
    # atexit handlers and buffered streams. Never run them in the parent.
    finish = ctypes.pythonapi.Py_Exit
    code = 0
    try:
        with open(path, "rb") as script:
            source = compile(script.read(), path, "exec", dont_inherit=True)
        exec(source, main.__dict__)
    except SystemExit as exit_request:
        status = exit_request.code
        if isinstance(status, int):
            code = status & 255
        elif status is not None:
            print(status, file=sys.stderr)
            code = 1
    except BaseException:
        kind, value, trace = sys.exc_info()
        sys.excepthook(kind, value, trace.tb_next or trace)
        code = 1
    finish(code)


def run_child(language, env, stdout, stderr):
    try:
        os.setsid()
        os.dup2(stdout, 1)
        os.dup2(stderr, 2)
        os.closerange(3, os.sysconf("SC_OPEN_MAX"))
        drop_privileges()
        if "TINYBOT_SCRIPT_DIR" in env:
            os.chdir(env["TINYBOT_SCRIPT_DIR"])
        if language in ("python", "tsx"):
            run_python(env, web=language == "tsx")
        elif language in ("shell", "javascript"):
            signal.signal(signal.SIGPIPE, signal.SIG_DFL)
            signal.signal(signal.SIGXFSZ, signal.SIG_DFL)
            if language == "javascript":
                if not os.path.isfile("/usr/bin/node"):
                    raise RuntimeError("Node.js is not in this Linux image")
                os.execve("/usr/bin/node", ["node", env["TINYBOT_ENTRY"]], env)
            os.execve("/bin/sh", ["/bin/sh", env.get("TINYBOT_ENTRY", "task")], env)
        else:
            raise ValueError("unsupported Linux job language")
    except BaseException:
        sys.excepthook(*sys.exc_info())
    finally:
        os._exit(125)


def run_captured(language, env, output=None):
    # The launcher starts with /dev/null on stdin. Only the two capture pipes
    # go to the script. The pidfd also wakes us for detached/background writers.
    stdout, out = os.pipe()
    stderr, err = os.pipe()
    with (os.fdopen(stdout, "rb", buffering=0), os.fdopen(stderr, "rb", buffering=0),
          open(os.devnull, "wb", buffering=0) as discard):
        try:
            pid = os.fork()
            if pid == 0:
                run_child(language, env, out, err)
        finally:
            os.close(out)
            os.close(err)
        capture = CapturedOutput(discard.fileno())
        pipes = {stdout: "stdout", stderr: "stderr"}

        def drain(fd, name, limit=65536):
            count, sample = capture.drain(fd, name, limit)
            if output is not None and sample:
                write_all(output, sample)
            return count

        try:
            done = os.pidfd_open(pid)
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
                os.killpg(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        # A detached writer must not hold the receipt open after the command exits.
        for fd, name in pipes.items():
            remaining = pending_bytes(fd)
            while remaining:
                count = drain(fd, name, remaining)
                remaining -= count
        return capture.receipt(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))


def restore_inputs(request, stream):
    if "inputBytes" in request:
        if "inputs" in request:
            raise ValueError("conflicting input formats")
        files = records(stream, request["inputBytes"])
    else:
        # The package installer sends fixed archive names in its request.
        files = ((item["path"], 1, item["bytes"]) for item in request.get("inputs", []))
    remaining = FILE_LIMIT
    for path, kind, size in files:
        if kind != 1 or type(size) is not int or not 0 <= size <= remaining:
            raise ValueError("invalid input file record")
        remaining -= size
        parts = safe_parts(path)
        if path != "input" and (len(parts) < 2 or parts[0] != "inputs"):
            raise ValueError("invalid input path")
        if len(parts) > 1:
            os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "xb", buffering=0) as target:
            copy_exact(stream, target, size)
        os.chmod(path, 0o444)


def script_path(request, env):
    language = request["language"]
    project = request.get("projectFiles") is True
    if not project and language not in ("javascript", "tsx"):
        return "task"
    entry = request.get("entry", "app.tsx" if language == "tsx" else "task.js")
    path = os.path.join("inputs", *safe_parts(entry))
    if project and "/" not in entry:
        raise ValueError("a project entry needs its own directory")
    if any(item["path"] == path for item in request.get("inputs", [])):
        raise ValueError("the entry script cannot also be an input file")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    # esbuild already resolves imports from its entry. Keep its internal
    # output in /work/output, independent of the user's project directory.
    if project and language != "tsx":
        path = os.path.abspath(path)
        env["TINYBOT_SCRIPT_DIR"] = os.path.dirname(path)
    env["TINYBOT_ENTRY"] = path
    return path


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
    project = request.get("projectBytes")
    mounts = request.get("mountBytes")
    inputs, outputs = request.get("inputs", []), request.get("outputs", [])
    if len(outputs) > 24:
        raise ValueError("too many output files")
    lengths = [item["bytes"] for item in inputs]
    if any(type(size) is not int or size < 0 for size in lengths) or sum(lengths) > FILE_LIMIT:
        raise ValueError("invalid input file sizes")
    packages = request.get("packageBytes")
    input_bytes = request.get("inputBytes", 0)
    if type(input_bytes) is not int or input_bytes < 0:
        raise ValueError("invalid input stream length")
    for length in (project, mounts, packages):
        if length is not None and (type(length) is not int or length < 0):
            raise ValueError("invalid Linux directory stream length")
    if disk is not None:
        capacity = disk.seek(0, os.SEEK_END)
        if TREE_OFFSET + (project or 0) + (mounts or 0) + (packages or 0) + sum(lengths) + input_bytes > capacity:
            raise ValueError("Linux directory stream exceeds the exchange disk")
        disk.seek(TREE_OFFSET)
    on_disk = needs_scratch(request)
    prepare_workspace(on_disk)
    os.chdir("/work")
    env = job_environment(request)
    persistent = project is not None or "projectKey" in request
    if persistent:
        mount_project(request, disk)
        env["TINYBOT_PROJECT_DIR"] = "/work/project"
    if mounts is not None:
        restore_tree(disk, mounts, "mounts", writable=False)
        env["TINYBOT_MOUNTS_DIR"] = "/work/mounts"
    if packages is not None or "packageKey" in request:
        mount_packages(request, disk, env)
    filename = script_path(request, env)
    with open(filename, "x", encoding="utf-8") as script:
        script.write(request["source"])
    restore_inputs(request, disk)
    if "TINYBOT_SCRIPT_DIR" in env:
        # Only the task's temporary directory, never the host workspace.
        os.chown(env["TINYBOT_SCRIPT_DIR"], GUEST_USER, GUEST_USER)
    prepare_outputs(outputs)
    running = time.monotonic_ns()
    receipt = run_captured(request["language"], env, output)
    collecting = time.monotonic_ns()
    if receipt["exitCode"] == 0 and disk is not None:
        disk.seek(TREE_OFFSET)
        if persistent:
            if project_unchanged(request):
                receipt["projectUnchanged"] = True
            else:
                receipt["projectBytes"] = collect_tree("project", disk)
        if outputs:
            receipt["sizes"] = collect_outputs(outputs, disk, min(FILE_LIMIT, capacity - disk.tell()))
    receipt.update(guestSetupMs=(running - started) // 1_000_000, guestRunMs=(collecting - running) // 1_000_000,
                   guestCollectMs=(time.monotonic_ns() - collecting) // 1_000_000, scratchDisk=on_disk)
    return receipt


def main(request, output, response):
    try:
        mount("proc", "/proc", "proc")
        if uses_exchange(request):
            # Coalesce directory headers, names and small files on the raw disk.
            with open("/dev/vdb", "r+b", buffering=DISK_BUFFER) as disk:
                result = run_job(request, disk, output)
                if "sizes" in result or "projectBytes" in result:
                    disk.flush()
                    os.fsync(disk.fileno())
        else:
            result = run_job(request, None, output)
    except Exception as error:
        result = {"error": str(error)}
    write_all(response, encode_result(result))
