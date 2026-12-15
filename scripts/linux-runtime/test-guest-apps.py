"""Portable checks for the Linux app contract. No VM or writable system image needed."""
from contextlib import ExitStack
import json
import os
from pathlib import Path
import runpy
import sys
import types
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parent


def guest(name):
    with ExitStack() as stack:
        if os.name != "posix":
            stack.enter_context(patch.dict(sys.modules, {
                item: types.ModuleType(item) for item in ("resource", "fcntl", "termios")
            }))
        if name == "job":
            protocol = types.ModuleType("linux_protocol")
            protocol.__dict__.update(guest("protocol"))
            stack.enter_context(patch.dict(sys.modules, {"linux_protocol": protocol}))
        return runpy.run_path(str(ROOT / ("guest-" + name + ".py")))


class GuestAppsTest(unittest.TestCase):
    def test_environment(self):
        environment = guest("job")["job_environment"]
        payload = {"quote": "中文\n'$(echo test)", "list": [False, 42], "PATH": "/tmp"}
        env = environment({"args": payload})
        self.assertEqual(json.loads(env["TINYBOT_ARGS"]), payload)
        self.assertEqual(env["PATH"], "/usr/bin:/bin")
        self.assertEqual(environment({})["TINYBOT_ARGS"], "{}")
        for invalid in (None, [1], "x", {"key": "中" * 6000}, {"bad": float("inf")}):
            with self.subTest(invalid=type(invalid)), self.assertRaises(ValueError):
                environment({"args": invalid})

    def test_info(self):
        with patch.dict(os.environ, {"TINYBOT_PROJECT_DIR": "/private/not-for-logs", "SECRET": "not-for-logs"}):
            info = guest("info")["capabilities"]()
        self.assertTrue(info["project"])
        self.assertIn("Flask", info["packages"])
        self.assertNotIn("not-for-logs", json.dumps(info))


if __name__ == "__main__":
    unittest.main()
