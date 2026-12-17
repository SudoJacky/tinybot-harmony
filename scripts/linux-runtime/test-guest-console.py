"""Exercise terminal input and bounded pipe capture on Linux or WSL."""
import io
import itertools
import json
import select
import socket
import subprocess
import sys
import tempfile
import types
from contextlib import chdir
from unittest.mock import patch
import os
from pathlib import Path
import re
import runpy
import unittest


last_input_key = runpy.run_path(str(Path(__file__).with_name("guest-console.py")))["last_input_key"]


class ConsoleInputTest(unittest.TestCase):
    def test_reject_mirror_paths_before_touching_disk(self):
        select_mirror = runpy.run_path(str(Path(__file__).with_name("guest-console.py")))["select_mirror"]
        for value in ("", None, 4, "../official", "https://example.com", ["aliyun"], {"key": "official"}):
            with self.assertRaisesRegex(ValueError, "unknown Linux package mirror"):
                select_mirror(value)

    def test_cursor_replies_mixed_with_edits(self):
        report = re.compile(rb"\x1b\[\d+;\d+R")
        pieces = (b"abc", b"\0", b"\r", b"\x03", b"R", b"\x1b[24;80R",
                  b"\x1b[1;xR", b"\x1b[", b"1;2R")
        for count in range(4):
            for parts in itertools.product(pieces, repeat=count):
                data = b"".join(parts)
                keys = report.sub(b"", data)
                self.assertEqual(last_input_key(data), keys[-1] if keys else None, data)


class FileExchangeTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        root = Path(__file__).parent
        protocol = types.ModuleType("linux_protocol")
        protocol.__dict__.update(runpy.run_path(str(root / "guest-protocol.py")))
        with patch.dict(sys.modules, {"linux_protocol": protocol}):
            cls.job = runpy.run_path(str(root / "guest-job.py"))

    def test_file_records(self):
        def record(name, body=b"", kind=1):
            path = name.encode()
            return self.job["ENTRY"].pack(len(path), kind, len(body)) + path + body

        with tempfile.TemporaryDirectory() as folder, chdir(folder):
            data = b"".join(record(f"inputs/示例/{i}", b"x" * (i % 2)) for i in range(400))
            self.job["restore_inputs"]({"inputBytes": len(data)}, io.BytesIO(data))
            self.assertEqual(len(list(Path("inputs/示例").iterdir())), 400)
            self.assertEqual(Path("inputs/示例/0").read_bytes(), b"")
            self.assertEqual(Path("inputs/示例/399").read_bytes(), b"x")
            for invalid in [data[:8], record("inputs/x", b"x")[:-1], record("inputs/../x"),
                            record("inputs/x", kind=0), record("project/y")]:
                with self.assertRaises(ValueError):
                    self.job["restore_inputs"]({"inputBytes": len(invalid)}, io.BytesIO(invalid))
            with patch.dict(self.job["restore_inputs"].__globals__, FILE_LIMIT=1):
                oversized = record("inputs/a", b"a") + record("inputs/b", b"b")
                with self.assertRaisesRegex(ValueError, "invalid input file record"):
                    self.job["restore_inputs"]({"inputBytes": len(oversized)}, io.BytesIO(oversized))
                self.assertFalse(Path("inputs/b").exists())

    def test_streams_nested_large_and_empty_files(self):
        with tempfile.TemporaryDirectory() as folder, chdir(folder):
            body = b"x" * (2 * 1024 * 1024 + 13)
            self.job["restore_inputs"]({"inputs": [{"path": "inputs/a/b", "bytes": len(body)},
                                                   {"path": "inputs/empty", "bytes": 0}]}, io.BytesIO(body))
            self.assertEqual(Path("inputs/a/b").stat().st_mode & 0o777, 0o444)
            Path("inputs").rename("outputs")
            output = io.BytesIO()
            paths = ["outputs/a/b", "outputs/empty"]
            self.assertEqual(self.job["collect_outputs"](paths, output, len(body)), [len(body), 0])
            self.assertEqual(output.getvalue(), body)
            with self.assertRaisesRegex(ValueError, "budget"):
                self.job["collect_outputs"](paths, io.BytesIO(), len(body) - 1)

    def test_refuses_symlink_parents_files_pipes_and_traversal(self):
        with tempfile.TemporaryDirectory() as folder, chdir(folder):
            Path("outputs").mkdir()
            Path("other").mkdir()
            Path("other/item").write_text("private")
            Path("outputs/parent").symlink_to("../other")
            Path("outputs/file").symlink_to("../other/item")
            os.mkfifo("outputs/pipe")
            for name in ("parent/item", "file", "pipe", "../other/item"):
                with self.subTest(name=name), self.assertRaises((ValueError, OSError)):
                    self.job["collect_outputs"](["outputs/" + name], io.BytesIO(), 100)


class WorkerTest(unittest.TestCase):
    def test_fresh_interpreter_cancel_and_resume(self):
        # Real exec, SCM_RIGHTS, memfd, pidfd, capture and cancellation. Only
        # mount/PID namespaces and UID changes require the guest's privileges.
        root = Path(__file__).resolve().parent
        protocol = types.ModuleType("linux_protocol")
        protocol.__dict__.update(runpy.run_path(str(root / "guest-protocol.py")))
        console = runpy.run_path(str(root / "guest-console.py"))
        script = """
import os, socket, sys, time
import linux_job, linux_runner
os.CLONE_NEWPID = os.CLONE_NEWNS = 0
os.unshare = os.setns = linux_runner.mount = lambda *args: None
linux_job.drop_privileges = lambda: None

def run(request, output, packet):
    if request.get("wait"):
        output.write(b"ready")
        time.sleep(60)
        raise AssertionError("cancellation lost")
    with open("task", "w") as file:
        file.write(request["source"])
    result = linux_job.run_captured(request["language"], linux_job.job_environment(request), output)
    packet.write(linux_runner.encode_result(result))

linux_runner.run_job = run
with socket.socket(fileno=int(sys.argv[1])) as control:
    linux_runner.serve(control)
"""
        with tempfile.TemporaryDirectory() as directory, patch.dict(sys.modules, {"linux_protocol": protocol}):
            for module in ("runner", "job", "protocol"):
                Path(directory, "linux_" + module + ".py").write_bytes((root / ("guest-" + module + ".py")).read_bytes())
            Path(directory, "test.py").write_text(script)
            runner = console["Runner"].__new__(console["Runner"])
            runner.channel, child = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
            with child:
                runner.process = subprocess.Popen([sys.executable, "-B", "-s", "-u", "test.py", str(child.fileno())],
                    pass_fds=(child.fileno(),), stdin=subprocess.DEVNULL, cwd=directory)
            self.addCleanup(runner.process.wait)
            self.addCleanup(runner.process.kill)
            self.addCleanup(runner.channel.close)

            def execute(source, wait=False):
                read_fd, write_fd = os.pipe()
                data = {"language": "python", "source": source, "wait": wait}
                with (os.fdopen(os.memfd_create("test"), "w+b", buffering=0) as packet,
                      os.fdopen(read_fd, "rb", buffering=0) as reader):
                    with os.fdopen(write_fd, "wb", buffering=0):
                        runner.start(data, json.dumps(data).encode(), write_fd, packet)
                    if wait:
                        self.assertTrue(select.select([reader], [], [], 10)[0])
                        self.assertEqual(reader.read(5), b"ready")
                        runner.cancel()
                    self.assertTrue(select.select([runner.channel], [], [], 10)[0])
                    status = runner.result()
                    if wait:
                        self.assertEqual(status, b"\1")
                        return
                    self.assertEqual(status, b"\0")
                    packet.seek(0)
                    result = json.load(packet)
                    self.assertEqual(reader.read().decode(), result["stdout"])
                    self.assertEqual(result["stderr"], "")
                    return result

            self.assertEqual(execute("import sqlite3; sqlite3.private = True; print(42)")["stdout"], "42\n")
            execute("", wait=True)
            runner.cancel()  # Late cancel cannot abort the next job.
            self.assertEqual(execute("import sqlite3; assert not hasattr(sqlite3,'private'); exit(7)")["exitCode"], 7)
            runner.channel.close()
            self.assertEqual(runner.process.wait(timeout=5), 0)


class CaptureTest(unittest.TestCase):
    def test_discard_preserves_exact_limit_and_eof(self):
        protocol = runpy.run_path(str(Path(__file__).with_name("guest-protocol.py")))
        limit = protocol["LOG_LIMIT"]
        for extra in (b"", b"x"):
            read_fd, write_fd = os.pipe()
            with (os.fdopen(read_fd, "rb", buffering=0) as reader,
                  os.fdopen(write_fd, "wb", buffering=0) as writer,
                  open(os.devnull, "wb", buffering=0) as discard):
                capture = protocol["CapturedOutput"](discard.fileno())
                for _ in range(limit // 1024):
                    writer.write(b"a" * 1024)
                    self.assertEqual(capture.drain(reader.fileno(), "stdout"), (1024, b"a" * 1024))
                writer.write(extra)
                writer.close()
                self.assertEqual(capture.drain(reader.fileno(), "stdout"), (len(extra), b""))
                self.assertEqual(capture.drain(reader.fileno(), "stdout"), (0, b""))
                self.assertEqual(capture.receipt(0), {
                    "exitCode": 0, "stdout": "a" * limit, "stderr": "", "truncated": bool(extra)})


if __name__ == "__main__":
    unittest.main()
