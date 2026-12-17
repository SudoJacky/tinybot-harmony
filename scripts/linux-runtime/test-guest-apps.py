"""Portable checks for the Linux app contract. No VM or writable system image needed."""
from contextlib import ExitStack, chdir, redirect_stdout
from http.client import HTTPConnection
from http.server import HTTPServer
from io import BytesIO, StringIO, TextIOWrapper
from tempfile import TemporaryDirectory, TemporaryFile
from threading import Thread
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import types
import unittest
from unittest.mock import Mock, mock_open, patch


ROOT = Path(__file__).resolve().parent


def guest(name):
    with ExitStack() as stack:
        if os.name != "posix":
            stack.enter_context(patch.dict(sys.modules, {
                item: types.ModuleType(item) for item in ("resource", "fcntl", "termios")
            }))
        if name in ("job", "runner"):
            protocol = types.ModuleType("linux_protocol")
            protocol.__dict__.update(guest("protocol"))
            stack.enter_context(patch.dict(sys.modules, {"linux_protocol": protocol}))
        if name == "runner":
            job = types.ModuleType("linux_job")
            job.__dict__.update(guest("job"))
            stack.enter_context(patch.dict(sys.modules, {"linux_job": job}))
        return runpy.run_path(str(ROOT / ("guest-" + name + ".py")))


EXAMPLES = ROOT.parents[1] / 'skills' / 'linux'


class InterpreterTest(unittest.TestCase):
    @staticmethod
    def execute(source):
        # Run the real CPython finalization path in a disposable process. Only
        # namespace setup and privilege changes require a Linux host.
        command = """
import runpy, sys
driver = runpy.run_path(sys.argv[1])
job = driver["guest"]("job")
job["run_python"]({"LANG": "C.UTF-8", "TINYBOT_ARGS": "42"})
raise AssertionError("the interpreter returned to privileged code")
"""
        with TemporaryDirectory() as folder:
            (Path(folder) / "task").write_text(source, encoding="utf-8")
            return subprocess.run([sys.executable, "-I", "-B", "-u", "-c", command, str(Path(__file__).resolve())],
                                  text=True, cwd=folder, capture_output=True, timeout=60)

    def test_launcher_reports_setup_error_instead_of_echoing_request(self):
        runner = guest("runner")
        channel, ipc, volume = Mock(), Mock(), Mock()
        ipc.MSG_CTRUNC, ipc.MSG_TRUNC = 1, 2
        system = Mock(fdopen=os.fdopen)
        worker = Mock(side_effect=OSError("private namespace failed"))
        with TemporaryFile(buffering=0) as output, TemporaryFile(buffering=0) as packet:
            packet.write(b"private input" * 100)
            packet.seek(0)
            ipc.recv_fds.side_effect = [(b"C", [], 0, None),
                                        (b"D", [os.dup(output.fileno()), os.dup(packet.fileno())], 0, None),
                                        (b"", [], 0, None)]
            with patch.dict(runner["serve"].__globals__, {"socket": ipc, "os": system, "mount": Mock(),
                            "supervise": worker, "ScratchVolume": lambda: volume}):
                runner["serve"](channel)
            packet.seek(0)
            self.assertEqual(json.load(packet), {"error": "private namespace failed"})
        volume.acquire.assert_called_once_with()
        volume.release.assert_called_once_with()
        channel.sendall.assert_called_once_with(b"\0")

    def test_main_module_arguments_and_shutdown(self):
        result = self.execute("""
import __main__, atexit, os, sys, sqlite3
assert __main__.__dict__ is globals() and __name__ == '__main__'
assert __file__ == os.path.abspath('task') and sys.argv == ['task']
assert sys.path[0] == os.getcwd() and sys.dont_write_bytecode
assert os.environ['TINYBOT_ARGS'] == '42'
assert 'linux_job' not in sys.modules
print(sqlite3.connect(':memory:').execute('select 6*7').fetchone()[0])
atexit.register(print, 'done')
sys.exit(7)
""")
        self.assertEqual((result.returncode, result.stdout, result.stderr), (7, "42\ndone\n", ""))

    def test_failed_programs(self):
        for source, error in [('raise RuntimeError("bad data")', 'RuntimeError: bad data'),
                              ('raise SystemExit("stopped")', 'stopped'), ("if", "SyntaxError")]:
            result = self.execute(source)
            self.assertEqual(result.returncode, 1, result.stderr)
            self.assertIn(error, result.stderr)


class VolumeTest(unittest.TestCase):
    def test_mount_policy(self):
        job = guest("job")
        decision = job["needs_scratch"]
        self.assertTrue(job["uses_exchange"]({"inputBytes": 32}))
        self.assertFalse(decision({"inputBytes": 32, "inputCount": 1}))
        self.assertTrue(decision({"inputBytes": 100000, "inputCount": 3000}))
        self.assertFalse(decision({}))
        self.assertFalse(decision({"inputs": [{"bytes": 8 << 20}]}))
        self.assertTrue(decision({"inputs": [{"bytes": 8 << 20}, {"bytes": 1}]}))
        self.assertTrue(decision({"projectBytes": 0}))
        self.assertTrue(decision({"projectKey": "base"}))
        self.assertTrue(decision({"mountBytes": 0}))
        self.assertTrue(decision({"packageKey": "cached"}))
        self.assertFalse(job["uses_exchange"]({"packageKey": "cached"}))
        self.assertTrue(job["uses_exchange"]({"packageKey": "new", "packageBytes": 1024}))
        self.assertTrue(decision({"outputs": ["output"]}))
        mount = Mock()
        with patch.dict(job["prepare_workspace"].__globals__, {"os": Mock(), "mount": mount}):
            job["prepare_workspace"](False)
            self.assertEqual(mount.call_args.args[2], "tmpfs")
            job["prepare_workspace"](True)
            self.assertTrue(mount.call_args.args[0].endswith("/task/work"))

    def test_copy_uses_one_buffer_and_obeys_record_boundaries(self):
        job = guest("job")
        backing = []
        size = 3 * job["CHUNK"] + 19
        data = bytes(range(256)) * (size // 256 + 1)

        class ShortRead(BytesIO):
            def readinto(self, view):
                backing.append(view.obj)
                return super().readinto(view[:65537])

        stream, target = ShortRead(data), BytesIO()
        job["copy_exact"](stream, target, size)
        self.assertEqual(target.getvalue(), data[:size])
        self.assertEqual(stream.tell(), size)
        self.assertTrue(all(chunk is backing[0] for chunk in backing))
        with self.assertRaisesRegex(ValueError, "truncated"):
            job["copy_exact"](stream, target, len(data) - size + 1)

    def test_flush_coalesced_records_before_sync(self):
        job = guest("job")
        log = []

        class Disk(BytesIO):
            def flush(self):
                log.append("flush")
                super().flush()

            def fileno(self):
                return 42

        def run(request, disk, output):
            disk.write(b"payload")
            return {"projectBytes": 7}

        sync = Mock(side_effect=lambda fd: log.append(("sync", fd)))
        opening = Mock(return_value=Disk())
        with patch.dict(job["main"].__globals__, {"open": opening, "mount": Mock(), "run_job": run}), \
             patch.object(os, "fsync", sync):
            job["main"]({"projectKey": "key"}, None, BytesIO())
        opening.assert_called_once_with("/dev/vdb", "r+b", buffering=job["DISK_BUFFER"])
        self.assertEqual(log, ["flush", ("sync", 42)])

    def test_private_project_base_and_per_job_changes(self):
        job = guest("job")
        mount = Mock()
        namespace = job["mount_project"].__globals__
        original = job["ENTRY"].pack(4, 1, 5) + b"file" + b"first"
        with TemporaryDirectory() as directory, patch.object(os, "chown", create=True):
            root = Path(directory)
            task = root / "task"
            with patch.dict(namespace, {"SCRATCH": str(root), "TASK": str(task), "mount": mount,
                                        "remove_private_tree": shutil.rmtree}):
                for size in (len(original), None):
                    task.mkdir()
                    request = {"projectKey": "first-base"}
                    if size is not None:
                        request["projectBytes"] = size
                    with chdir(task):
                        job["mount_project"](request, BytesIO(original if size else b""))
                        self.assertTrue(job["project_unchanged"](request))
                        self.assertFalse(job["project_unchanged"]({}))
                        self.assertEqual(mount.call_args.args[2], "overlay")
                        self.assertIn("lowerdir=" + str(root) + "/base", mount.call_args.args[-1])
                        (task / "upper" / "file").write_text("edited")
                        self.assertFalse(job["project_unchanged"](request))
                    shutil.rmtree(task)
                    self.assertEqual((root / "base" / "file").read_bytes(), b"first")
                with self.assertRaisesRegex(ValueError, "no longer matches"):
                    job["mount_project"]({"projectKey": "another-base"}, None)
                with self.assertRaisesRegex(ValueError, "truncated"):
                    job["mount_project"]({"projectKey": "second", "projectBytes": len(original)}, BytesIO(original[:-1]))
                self.assertFalse((root / "version").exists(), "a partial import is never valid")
                self.assertEqual(mount.call_count, 2)

    def test_reuse_volume_never_reuses_a_task(self):
        job = guest("job")
        namespace = job["ScratchVolume"].acquire.__globals__
        disk, mount = Mock(), Mock()
        with TemporaryDirectory() as directory:
            root = Path(directory)/"volume"
            task = root/"task"
            def system(command, check):
                self.assertTrue(check)
                if command[0] != "/sbin/mke2fs":
                    self.assertEqual(command, ["/bin/busybox", "rm", "-r", str(task)])
                    shutil.rmtree(task)
            disk.run.side_effect = system
            with patch.dict(namespace, {"SCRATCH": str(root), "TASK": str(task), "subprocess": disk, "mount": mount}):
                volume = job["ScratchVolume"]()
                volume.release()
                disk.run.assert_not_called()
                for _ in range(3):
                    volume.acquire()
                    self.assertEqual(list((task/"work").iterdir()), [])
                    (task/"work"/"private").write_text("discard this")
                    volume.release()
                    self.assertFalse(task.exists())
                self.assertEqual(sum(call.args[0][0] == "/sbin/mke2fs" for call in disk.run.call_args_list), 1)
                self.assertEqual(disk.run.call_count, 4)
                self.assertEqual(mount.call_count, 1)
                task.mkdir()
                with self.assertRaises(FileExistsError):
                    volume.acquire()


class SerialTest(unittest.TestCase):
    def test_multipart_request(self):
        console = guest("console")
        data = json.dumps({"language": "python", "source": "猫" * 12000}, ensure_ascii=False).encode()
        frame = console["HEADER"]
        stream = b"".join(frame.pack(8, len(data[i:i+16384])) + data[i:i+16384]
                          for i in range(0, len(data), 16384)) + frame.pack(3, 1) + b"\0"
        commands, received = [], bytearray()

        def control(kind, payload=None):
            if kind == 8:
                received.extend(payload)
            else:
                commands.append(kind)

        pending = bytearray()
        for index in range(0, len(stream), 31):
            pending.extend(stream[index:index+31])
            console["handle_frames"](pending, None, None, control)
        self.assertEqual((pending, received, commands), (b"", data, [3]))
        for size in (0, 16385):
            with self.assertRaises(ValueError):
                console["handle_frames"](bytearray(frame.pack(8, size)), None, None, control)

    def test_no_control_disk(self):
        job = guest("job")
        namespace = job["main"].__globals__
        opening = mock_open()
        runner = Mock(return_value={"stdout": "猫", "stderr": "", "exitCode": 0, "truncated": False})
        response = BytesIO()
        with patch.dict(namespace, {"os": Mock(), "subprocess": Mock(), "mount": Mock(), "open": opening, "run_captured": runner}):
            job["main"]({"language": "shell", "source": "echo test"}, None, response)
        opening.assert_called_once_with("task", "x", encoding="utf-8")
        self.assertEqual(json.loads(response.getvalue())["stdout"], "猫")
        self.assertFalse(json.loads(response.getvalue())["scratchDisk"])
        for key in ("inputs", "outputs", "projectBytes", "projectKey", "mountBytes"):
            self.assertTrue(job["uses_exchange"]({key: 0}))


class ExampleTest(unittest.TestCase):
    def test_csv(self):
        with TemporaryDirectory() as directory, patch.dict(os.environ, {'TINYBOT_ARGS': '{"delimiter":";"}'}):
            previous = os.getcwd()
            try:
                os.chdir(directory)
                Path('input').write_text('a;b\n1;2\n3\n;4\n', encoding='utf-8-sig')
                with redirect_stdout(StringIO()) as result:
                    runpy.run_path(str(EXAMPLES / 'scripts' / 'csv_summary.py'))
                self.assertEqual(json.loads(result.getvalue()), {'rows': 3, 'irregular': 1,
                    'columns': [{'name': 'a', 'empty': 1}, {'name': 'b', 'empty': 1}]})
            finally:
                os.chdir(previous)

    def test_http(self):
        handler = runpy.run_path(str(EXAMPLES / 'references' / 'server.py'))['App']
        with HTTPServer(('127.0.0.1', 0), handler) as server, patch.object(handler, 'log_message'):
            worker = Thread(target=server.serve_forever, args=(0.01,), daemon=True)
            worker.start()
            try:
                for path, status in (('/?c=100', 200), ('/?c=NaN', 400), ('/?c=%3Cscript%3E', 400),
                                     ('/favicon.ico', 204), ('/task', 404)):
                    client = HTTPConnection('127.0.0.1', server.server_port, timeout=5)
                    try:
                        client.request('GET', path, headers={'Accept-Language': 'en-US,zh;q=0.9'})
                        response = client.getresponse()
                        self.assertEqual(response.status, status)
                        body = response.read().decode()
                        if status == 200:
                            self.assertIn('212.0 °F', body)
                            self.assertIn('Celsius to Fahrenheit', body)
                        elif status == 400:
                            self.assertIn('Invalid temperature', body)
                            self.assertNotIn('<script>', body)
                    finally:
                        client.close()
            finally:
                server.shutdown()
                worker.join(5)


class WebDevelopmentTest(unittest.TestCase):
    def test_browser_entry_and_embedded_html(self):
        entry = guest("job")["script_path"]
        with TemporaryDirectory() as directory, chdir(directory):
            env = {}
            name = os.path.join("inputs", "src", "page.tsx")
            self.assertEqual(entry({"language": "tsx", "entry": "src/page.tsx"}, env), name)
            self.assertEqual(env["TINYBOT_ENTRY"], name)
            self.assertTrue(Path(name).parent.is_dir())
            self.assertEqual(entry({"language": "javascript"}, {}), os.path.join("inputs", "task.js"))
            self.assertEqual(entry({"language": "python"}, {}), "task")
            for value in ("../file.js", "/etc/hosts", r"local\file", "src//app", "src/./app", ""):
                with self.assertRaises(ValueError):
                    entry({"language": "javascript", "entry": value}, {})
            with self.assertRaisesRegex(ValueError, "input file"):
                entry({"language": "tsx", "entry": "src/page.tsx", "inputs": [{"path": name}]}, {})
        inline = guest("web")["inline"]
        self.assertEqual(inline('"</ScRiPt>"', "script"), r'"<\/ScRiPt>"')
        self.assertNotIn("</style", inline("/* </STYLE> */", "style").lower())

    def test_package_validation_precedes_install(self):
        packages = guest("packages")
        check = packages["validate"]
        self.assertEqual(check({"npm": ["@org/app@~0.2.3", "vue@^3.0.0"], "pip": ["A_1.b==1.0"]}),
                         {"npm": ["@org/app", "vue"], "pip": ["a-1-b"]})
        for npm, pip in ((["--registry"], []), (["@scope/../file"], []), (["x@github:name"], []),
                         (["react@^19.1.0-rc"], []), ([], ["-r package"]), ([], ["a-b", "A_B"]),
                         ([], ["https://example.invalid/f.whl"]), ([], [])):
            with self.assertRaises(ValueError):
                check({"npm": npm, "pip": pip})
        for invalid in ("pip", "../", [], 1):
            with self.assertRaisesRegex(ValueError, "selection"):
                packages["build"]({"npm": ["x"], "pip": [], "keep": invalid})

        for plan in ({"npm": ["x"], "pip": [], "keep": "npm", "npmMode": "update"},
                     {"npm": [], "pip": ["x"], "npmMode": "prune"},
                     {"npm": ["x"], "pip": [], "npmMode": "override"}):
            with self.assertRaisesRegex(ValueError, "npm update mode"):
                packages["build"](plan)

        for plan in ({"npm": [], "pip": ["x"], "keep": "pip", "pipMode": "update"},
                     {"npm": ["x"], "pip": [], "pipMode": "prune"},
                     {"npm": [], "pip": ["x"], "pipMode": "override"}):
            with self.assertRaisesRegex(ValueError, "pip update mode"):
                packages["build"](plan)

    def test_wheel_index_resolves_environment_and_transitive_extras(self):
        packages = guest("packages")
        with TemporaryDirectory() as folder:
            tree = Path(folder)

            def distribution(name, requires=()):
                info = tree / f"{name}-1.0.dist-info"
                info.mkdir()
                header = f"Metadata-Version: 2.2\nName: {name}\nVersion: 1.0\n"
                header += "".join(f"Requires-Dist: {spec}\n" for spec in requires)
                (info / "METADATA").write_text(header, encoding="utf-8")

            distribution("Main", ["Base[http]>=1", "Other; python_version < '3.0'", "Opt; extra == 'test'"])
            distribution("Base", ["Child; extra == 'http'", "Other; python_version > '9.0'"])
            distribution("Child", ["Base[http]"])
            distribution("Other")
            distribution("Opt")
            # Never import code from the target directory to interpret markers.
            (tree / "Main.py").write_text("raise AssertionError()", encoding="utf-8")
            pins = packages["wheel_index"](tree, ["main", "other", "opt"])
            self.assertEqual(pins, ["main==1.0", "other==1.0", "opt==1.0"])
            path = tree / ".tinybot-wheels.json"
            index = json.loads(path.read_text())
            self.assertEqual(index["main"]["dependencies"], ["base"])
            self.assertEqual(index["base"]["dependencies"], ["child"])
            self.assertEqual(index["child"]["dependencies"], ["base"])
            packages["wheel_index"](tree, ["base"])
            self.assertEqual(json.loads(path.read_text())["base"]["dependencies"], [])

    def test_package_progress_keeps_late_downloads_and_errors(self):
        progress = guest("packages")["progress"]
        line = b"npm http fetch GET 200 https://registry.npmjs.org/@org%2flib 125ms (cache miss)\n"
        cache = b"npm http cache lib@https://registry.npmjs.org/lib 0ms (cache hit)\n"
        error = b"npm http fetch GET 404 https://registry.npmjs.org/other 50ms\n"
        retried = line.replace(b"125ms", b"110000ms attempt #2")
        lines = (cache + line) * 200 + retried + error
        report = b"".join(progress("npm", BytesIO(lines)))
        self.assertIn(b"GET #200  @org/lib  125ms\n", report)
        self.assertIn(b"GET #201  @org/lib  110000ms attempt #2", report)
        self.assertTrue(report.endswith(error))
        self.assertLess(len(report), 4096)
        self.assertEqual(b"".join(progress("pip", BytesIO(lines))), lines)
        cloud = line.replace(b"registry.npmjs.org", b"mirrors.cloud.tencent.com/npm")
        cdn = line.replace(b"registry.npmjs.org/@org%2flib", b"cdn.npmmirror.com/binary/lib/download/lib-1.0.0.tgz")
        self.assertEqual(b"".join(progress("npm", BytesIO(cloud + cdn))),
                         b"GET #1  @org/lib  125ms\nGET #2  lib-1.0.0.tgz  125ms\n")

    def test_long_package_logs_keep_the_final_failure(self):
        install = guest("packages")["install"]
        output = BytesIO()
        errors = TextIOWrapper(output, encoding="utf-8")
        command = [sys.executable, "-c", "print('progress'*5000); print('registry failure'); raise SystemExit(7)", "--", "demo"]
        with patch.object(sys, "stderr", errors), patch.object(shutil, "which", return_value=sys.executable):
            with self.assertRaisesRegex(SystemExit, "npm exited with status 7"):
                install("npm", ["demo"], command)
        errors.flush()
        self.assertIn(b"+ npm install demo", output.getvalue())
        self.assertIn(b"registry failure", output.getvalue())
        self.assertLess(len(output.getvalue()), 9000)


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

    def test_web_job(self):
        job = guest('job')
        environment = job['job_environment']
        self.assertNotIn('PORT', environment({}))
        self.assertEqual(environment({'webPort': 8123})['PORT'], '8123')
        for invalid in (True, 80, 65536, '8080'):
            with self.assertRaises(ValueError):
                environment({'webPort': invalid})
        console = guest('console')
        calls = []
        pending = bytearray([7, 2, 0, 0x40])
        control = lambda *args: calls.append(args)
        console['handle_frames'](pending, None, None, control)
        self.assertEqual(calls, [])
        pending.append(0x1f)
        console['handle_frames'](pending, None, None, control)
        self.assertEqual(calls, [(7, 8000)])
        row = ' 0: 00000000:1F40 00000000:0000 0A 0:0 0:0 0 65534 0 123'
        listener = console['web_listener']
        self.assertTrue(listener([row], 8000, job['GUEST_USER']))
        self.assertTrue(listener([row.replace('00000000:', '0F02000A:')], 8000, 65534))
        self.assertFalse(listener([row], 8001, 65534))
        for wrong in (row.replace('65534', '65533'), row.replace('00000000:', '0100007F:'), row.replace('0A', '01')):
            self.assertFalse(listener([wrong], 8000, 65534))
        self.assertFalse(listener([row, row.replace('65534', '65533')], 8000, 65534))

    def test_info(self):
        with patch.dict(os.environ, {"TINYBOT_PROJECT_DIR": "/private/not-for-logs", "SECRET": "not-for-logs"}):
            info = guest("info")["capabilities"]()
        self.assertTrue(info["project"])
        self.assertIn("Flask", info["packages"])
        self.assertNotIn("not-for-logs", json.dumps(info))


if __name__ == "__main__":
    unittest.main()
