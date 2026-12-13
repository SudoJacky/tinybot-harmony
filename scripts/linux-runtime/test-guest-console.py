"""Exercise terminal input and bounded pipe capture on Linux or WSL."""
import io
import itertools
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
