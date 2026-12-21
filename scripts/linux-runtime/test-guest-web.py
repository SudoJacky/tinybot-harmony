"""Boot the actual guest with the production arguments using desktop QEMU."""
import argparse
import gzip
from contextlib import contextmanager
import json
import os
from pathlib import Path
import socket
import struct
import subprocess
import tempfile
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / "entry/src/main/resources/rawfile/linux"
HEADER = struct.Struct("<BH")
OFFSET = 4 * 1024 * 1024
SAMPLES = ROOT / "skills/linux/references"


def connect(path, process):
    stream = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    stream.settimeout(90)
    for _ in range(300):
        if process.poll() is not None:
            raise RuntimeError("QEMU exited before opening " + path.name)
        try:
            stream.connect(str(path))
            return stream
        except (FileNotFoundError, ConnectionRefusedError):
            time.sleep(0.05)
    raise TimeoutError(path)


def arguments(directory, ram):
    # Compile the header instead of maintaining a second list of devices here.
    source = """
#include "linux_engine.h"
#include <cstdio>
int print_args(int argc, char **argv) {
    for (int i = 1; i < argc; ++i) puts(argv[i]);
    return 0;
}
int main(int, char **argv) {
    return RunLinuxEngine(print_args, argv[1], std::atoi(argv[2]));
}
"""
    program = directory / "args"
    subprocess.run(["c++", "-std=c++17", "-I", ROOT / "entry/src/main/cpp", "-x", "c++", "-", "-o", program],
                   input=source, text=True, check=True)
    options = subprocess.check_output([program, directory, str(ram)], text=True).splitlines()
    options[options.index("-append") + 1] += " console=ttyAMA0"
    return options + ["-serial", "file:" + str(directory / "boot")]


class Guest:
    def __init__(self, directory, monitor, tty):
        self.disk = directory / "exchange"
        self.qmp = monitor.makefile("rwb", buffering=0)
        self.tty = tty
        assert "QMP" in json.loads(self.qmp.readline())
        self.control("qmp_capabilities")
        self.network(False)
        self.control("cont")
        assert self.read(4) == b"TBC6"

    def control(self, command, **args):
        self.qmp.write(json.dumps({"execute": command, "arguments": args}).encode() + b"\n")
        while True:
            response = json.loads(self.qmp.readline())
            if "event" not in response:
                assert "return" in response, response
                return response["return"]

    def network(self, up):
        self.control("set_link", **{"name": "tinybot-net", "up": up})

    def forward(self, port, start):
        endpoint = f"tcp:127.0.0.1:{port}"
        command = (f"hostfwd_add tinybot-local {endpoint}-192.0.2.15:8000" if start else
                   f"hostfwd_remove tinybot-local {endpoint}")
        reply = self.control("human-monitor-command", **{"command-line": command}).strip()
        assert reply == ("" if start else f"host forwarding rule for {endpoint} removed"), reply

    def read(self, count):
        data = bytearray()
        while len(data) < count:
            piece = self.tty.recv(count - len(data))
            if not piece:
                raise EOFError("Guest disconnected")
            data.extend(piece)
        return bytes(data)

    def frame(self, kind, body):
        self.tty.sendall(HEADER.pack(kind, len(body)) + body)

    def start(self, request, terminal=False):
        data = json.dumps(request).encode()
        for index in range(0, len(data), 16384):
            self.frame(8, data[index:index + 16384])
        if "webPort" in request:
            self.frame(7, struct.pack("<H", request["webPort"]))
        else:
            self.frame(5 if terminal else 3, b"\0")

    def result(self, status=0, serving=False):
        result = bytearray()
        logs = bytearray()
        while True:
            kind, length = HEADER.unpack(self.read(3))
            body = self.read(length)
            if kind == 1:
                if b"\x1b[6n" in body:
                    self.frame(1, b"\x1b[1;1R")
            elif kind == 6:
                logs.extend(body)
            elif kind == 8:
                result.extend(body)
            elif kind == 7 and serving and body == b"\1":
                return
            else:
                assert kind == 3 and body == bytes([status]), (kind, body, logs)
                if status == 0:
                    receipt = json.loads(result)
                    assert not serving, receipt
                    return receipt
                return

    def run(self, source, language="shell", terminal=False, clean=False, **kwargs):
        self.start(dict(source=source, language=language, **kwargs), terminal)
        receipt = self.result()
        assert receipt.get("exitCode") == 0 and (not clean or not receipt["stderr"]), receipt
        print(f"{language} ({receipt.get('guestRunMs', 'terminal')})", receipt["stdout"].strip()[:600], flush=True)
        return receipt["stdout"]

    def compile(self, source, **kwargs):
        self.start(dict(language="tsx", source=source, outputs=["output"], **kwargs))
        receipt = self.result()
        assert receipt["exitCode"] == 0, receipt
        with self.disk.open("rb") as file:
            file.seek(OFFSET)
            html = file.read(receipt["sizes"][0]).decode()
        assert html.startswith("<!doctype html>") and '<div id="root">' in html
        return html

    @contextmanager
    def site(self, language, source, **kwargs):
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            port = listener.getsockname()[1]
        self.start(dict(language=language, source=source, webPort=8000, **kwargs))
        self.result(serving=True)
        self.forward(port, True)
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))

        def get(path, post=False):
            req = urllib.request.Request(f"http://127.0.0.1:{port}{path}")
            if post:
                req.data = b""
                req.add_header("X-Poll", "vote")
            with opener.open(req, timeout=15) as response:
                return response.read().decode()

        try:
            yield get
        finally:
            self.forward(port, False)
            self.frame(4, b"\0")
            self.result(status=1)
        with socket.socket() as check:
            assert check.connect_ex(("127.0.0.1", port)) != 0


@contextmanager
def boot(ram):
    with tempfile.TemporaryDirectory() as folder:
        directory = Path(folder) / "vm"
        directory.mkdir()
        (directory.parent / "tinybot-linux-assets-v13-mcp").symlink_to(ASSETS)
        for name in ("exchange", "workspace", "terminal"):
            with (directory / name).open("wb") as disk:
                disk.truncate(1024 ** 3)
        with subprocess.Popen(["qemu-system-aarch64", *arguments(directory, ram)]) as process:
            try:
                with connect(directory / "qmp", process) as monitor, connect(directory / "tty", process) as tty:
                    yield Guest(directory, monitor, tty)
            except BaseException:
                if (directory / "boot").exists():
                    print((directory / "boot").read_text(errors="replace")[-2500:])
                raise
            finally:
                process.terminate()
                process.wait(timeout=15)


def check_mcp(guest, idle=False):
    # The counter is in process memory. Neither a fresh Python process nor a
    # cached tools/list response can impersonate the second invocation.
    source = """
import json, os, sys, time
count = 0
seen = set()
for line in sys.stdin:
    r = json.loads(line)
    if "id" not in r:
        continue
    assert r["id"] not in seen
    seen.add(r["id"])
    method = r["method"]
    if method == "initialize":
        assert count == 0 and os.getuid() == 65534
        count = 1
        result = {"protocolVersion": "2025-06-18"}
    elif method == "tools/list":
        count += 1
        result = {"tools": [{"name": "count", "inputSchema": {}, "description": str(count)}]}
    else:
        if r["params"]["name"] == "wait":
            time.sleep(60)
        count += 1
        result = {"count": count, "package": os.path.isfile("/work/python/example.py")}
    print(json.dumps({"jsonrpc":"2.0","id":r["id"],"result":result}), flush=True)
"""
    config = dict(command="python3", args=["-u", "-c", source], env={}, envPassthrough=["LANG"], cwd="/work")
    def start(scope="one", method="tools/call", name="count", **extra):
        guest.start(dict(language="python", source="", mcpId="counter", mcpScope=scope, **extra,
                         args=dict(method=method, config=config, params={"name": name, "arguments": {}})))

    def result():
        receipt = guest.result()
        assert "result" in receipt.get("mcp", {}), receipt
        return receipt["mcp"]["result"]

    start(method="tools/list")
    assert result()[0]["description"] == "2"
    assert "independent" in guest.run("echo independent")
    start()
    assert result()["count"] == 3
    start("two")
    assert result()["count"] == 2
    start()
    assert result()["count"] == 4
    start(name="wait")
    time.sleep(0.3)
    guest.frame(4, b"\0")
    guest.result(status=1)
    start()
    assert result()["count"] == 2
    start("two")
    assert result()["count"] == 3
    guest.start({"mcpClose": "counter"})
    assert guest.result() == {"closed": True}
    start("two")
    assert result()["count"] == 2
    guest.start({"mcpClose": ""})
    assert guest.result() == {"closed": True}
    for scope, expected in [("one", 2), ("two", 2), ("three", 2), ("one", 3),
                            ("four", 2), ("one", 4), ("two", 2)]:
        start(scope)
        assert result()["count"] == expected, scope

    import io
    import tarfile
    archive = io.BytesIO()
    with tarfile.open(fileobj=archive, mode="w") as tar:
        for folder in ("node_modules", "python"):
            info = tarfile.TarInfo(folder)
            info.type = tarfile.DIRTYPE
            info.mode = 0o755
            tar.addfile(info)
        tar.addfile(tarfile.TarInfo("python/example.py"))
    with guest.disk.open("r+b") as file:
        file.seek(OFFSET)
        file.write(archive.getvalue())
    start(packageKey="lib", packageBytes=len(archive.getvalue()))
    assert result() == {"count": 2, "package": True}
    guest.run("test -f python/example.py", packageKey="lib")
    start(packageKey="lib")
    assert result() == {"count": 3, "package": True}
    start(packageKey="other", packageBytes=len(archive.getvalue()))
    assert result()["count"] == 2
    print("MCP reuse, interleaving, isolation, cancellation, shutdown, LRU and packages passed", flush=True)
    if idle:
        print("Checking automatic five-minute idle shutdown", flush=True)
        time.sleep(305)
        start(packageKey="other")
        assert result()["count"] == 2
        print("MCP idle expiry passed", flush=True)
    guest.start({"mcpClose": ""})
    assert guest.result() == {"closed": True}


def install_from_mirror(guest, name, roots):
    guest.tty.settimeout(300)
    guest.network(True)
    print("Checking", name, flush=True)
    assert roots["alpine"] in guest.run("apk update && apk search -x jq", terminal=True)
    pip = guest.run("python3 -m pip install --disable-pip-version-check --no-cache-dir --no-deps "
                    "--dry-run --target /work/test --only-binary=:all: humanize==4.12.3", terminal=True)
    assert "Would install humanize-4.12.3" in pip, pip
    pins = {"npm": ["is-number@7.0.0"], "pip": ["humanize==4.12.3"]}
    guest.start(dict(language="shell", source="exec /usr/bin/tinybot-pack", args=pins, outputs=["output"]))
    receipt = guest.result()
    assert receipt.get("exitCode") == 0 and json.loads(receipt["stdout"]) == pins, receipt
    guest.network(False)
    installed = guest.run("""node -e 'if (!require("is-number")(42)) process.exit(1)' &&
                           python3 -c 'import humanize' && grep resolved node_modules/.package-lock.json""",
                          packageKey=name, packageBytes=receipt["sizes"][0])
    assert roots["npm"] in installed, installed


def mirrors(guest, minimal, online):
    profiles = json.loads((ASSETS.parent / "linux-mirrors.json").read_text())
    # Use the same running terminal across switches. Configuration changes
    # must not require a shell restart or a network connection.
    guest.run("touch /tmp/terminal-stays-open", terminal=True)
    for name in (None, "tencent", "official", "aliyun"):
        if name:
            guest.start({"packageMirror": name})
            assert guest.result() == {"packageMirror": name}
        if name == "tencent":
            guest.start({"packageMirror": "../official"})
            assert "unknown Linux package mirror" in guest.result()["error"]
        roots = profiles[name or "aliyun"]
        command = "set -e; test -f /tmp/terminal-stays-open; cat /etc/apk/repositories"
        if not minimal:
            command += "; npm config get registry; python3 -m pip config list; cat /etc/uv/uv.toml"
        config = guest.run(command, terminal=True)
        assert config.count(roots["alpine"]) == 2, config
        if not minimal:
            assert roots["npm"] in config and config.count(roots["pip"]) == 2, config
        if online and name != "aliyun":  # The initial profile already covers Aliyun.
            install_from_mirror(guest, name or "aliyun", roots)
    if not minimal:
        assert guest.run("npm config get registry").strip() == profiles["aliyun"]["npm"]


def bundled_react(guest):
    # Starts with networking disabled, using the full Node distributions.
    pins = ["react@19.3.1", "react-dom@19.3.1"]
    starter = gzip.decompress((ASSETS / "react-starter.tar.gz").read_bytes())
    with guest.disk.open("r+b") as file:
        file.seek(OFFSET)
        file.write(starter)
    guest.run("import {createElement} from 'react'; import {renderToString} from 'react-dom/server';"
              "import fs from 'node:fs';const lock=JSON.parse(fs.readFileSync('node_modules/.package-lock.json'));"
              "if (!lock.packages['node_modules/react-dom'].dependencies.scheduler || "
              "renderToString(createElement('b',null,'test'))!=='<b>test</b>') throw new Error('offline React');",
              language="javascript", packageKey="bundled", packageBytes=len(starter))

    def combine(specs):
        with guest.disk.open("r+b") as disk:
            disk.seek(OFFSET)
            disk.write(starter)
        guest.start({"language": "shell", "source": "exec /usr/bin/tinybot-pack", "outputs": ["output"],
                     "inputs": [{"path": "inputs/react.tar", "bytes": len(starter)}],
                     "args": {"npm": specs, "npmMode": "bundled", "pip": []}})
        return guest.result()

    receipt = combine(pins)
    assert receipt["exitCode"] == 0 and json.loads(receipt["stdout"])["npm"] == pins, receipt
    assert "+ offline " in receipt["stderr"] and "GET #" not in receipt["stderr"], receipt
    failure = combine(["react@18.0.0", pins[1]])
    assert failure["exitCode"] and "do not match" in failure["stderr"], failure


def packages(guest):
    guest.tty.settimeout(300)
    guest.start({"language": "shell", "source": "exec /usr/bin/tinybot-pack", "outputs": ["output"],
                 "args": {"npm": ["react@19.1.0", "react-dom@19.1.0", "is-number@^7.0.0"], "pip": ["humanize==4.12.3"]}})
    receipt = guest.result()
    assert receipt["exitCode"] == 0, receipt
    assert '+ uv pip install' in receipt['stderr'] and '+ npm install' in receipt['stderr'], receipt
    pins = json.loads(receipt["stdout"])
    assert pins["npm"][:2] == ["react@19.1.0", "react-dom@19.1.0"] and pins["npm"][2].startswith("is-number@7.")
    assert pins["pip"] == ["humanize==4.12.3"]
    with guest.disk.open("rb") as file:
        file.seek(OFFSET)
        archive = file.read(receipt["sizes"][0])
    guest.network(False)
    guest.run("import humanize; assert humanize.__version__=='4.12.3'", language="python",
              packageKey="example", packageBytes=len(archive))
    roots = json.loads((ASSETS.parent / "linux-mirrors.json").read_text())["aliyun"]
    assert roots["npm"] in guest.run("grep resolved node_modules/.package-lock.json", packageKey="example")
    guest.run("import React from 'react';import fs from 'node:fs'; import isNumber from 'is-number';"
              "if(!isNumber(42)) throw new Error('missing package'); console.log(React.version);"
              "fs.writeFileSync('node_modules/residue', 'x')", language="javascript", packageKey="example")
    guest.run("test ! -e node_modules/residue && test ! -e python/.lock && test -s node_modules/.package-lock.json "
              "&& python3 -c 'import humanize'", packageKey="example")
    guest.run("test ! -e node_modules && ! python3 -c 'import humanize'")
    page = guest.compile((SAMPLES / "split.tsx").read_text(), packageKey="example")
    assert "一起分账" in page and "19.1.0" in page and len(page) < 400_000
    assert "Evan) You" in guest.compile((SAMPLES / "packing.tsx").read_text(), packageKey="example")
    def change(previous, args):
        inputs = [{"path": "input", "bytes": len(previous)}]
        with guest.disk.open("r+b") as file:
            file.seek(OFFSET)
            file.write(previous)
            if args.get("npmMode") == "bundled":
                starter = gzip.decompress((ASSETS / "react-starter.tar.gz").read_bytes())
                inputs.append({"path": "inputs/react.tar", "bytes": len(starter)})
                file.write(starter)
        guest.start({"language": "shell", "source": "exec /usr/bin/tinybot-pack", "args": args,
                     "inputs": inputs, "outputs": ["output"]})
        result = guest.result()
        assert result["exitCode"] == 0, result
        return result

    # Prune in a disposable copy without registry access. The nested scheduler
    # and the independent Python tree must remain usable.
    smaller = change(archive, {**pins, "npm": pins["npm"][:2], "npmMode": "prune", "keep": "pip"})
    assert "GET #" not in smaller["stderr"] and "pip install" not in smaller["stderr"]
    with guest.disk.open("rb") as file:
        file.seek(OFFSET)
        pruned = file.read(smaller["sizes"][0])
    guest.run("test ! -e node_modules/is-number && test -f node_modules/scheduler/package.json && python3 -c 'import humanize'",
              packageKey="pruned", packageBytes=len(pruned))
    guest.network(True)
    added = change(pruned, {**pins, "npmMode": "update", "keep": "pip"})
    assert json.loads(added["stdout"]) == pins
    assert "pip install" not in added["stderr"] and "react-dom-" not in added["stderr"], added
    guest.network(False)
    guest.run("test -f node_modules/is-number/package.json && python3 -c 'import humanize'",
              packageKey="updated", packageBytes=added["sizes"][0])

    # Add to a populated Python tree, then drop a direct pin still required
    # through Jinja2. uv must prune the orphan when Jinja2 itself goes away.
    guest.network(True)
    extra = change(archive, {**pins, "pip": pins["pip"] + ["jinja2==3.1.6", "markupsafe"],
                             "pipMode": "update", "keep": "npm"})
    assert "+ npm install" not in extra["stderr"] and "humanize==" not in extra["stderr"].split("\n", 1)[1], extra
    with guest.disk.open("rb") as file:
        file.seek(OFFSET)
        extended = file.read(extra["sizes"][0])
    guest.network(False)
    selection = {**pins, "pipMode": "prune", "keep": "npm"}
    shared = change(extended, {**selection, "pip": ["jinja2==3.1.6"]})
    guest.run("import json, pathlib, jinja2, markupsafe; p = pathlib.Path('python');"
              "assert not (p/'humanize').exists() and 'work/python/' in markupsafe.__file__;"
              "assert json.loads((p/'.tinybot-wheels.json').read_text())['jinja2']['dependencies'] == ['markupsafe']",
              language="python", packageKey="shared", packageBytes=shared["sizes"][0])
    restored = change(extended, selection)
    guest.run("test ! -e python/markupsafe && test ! -e python/jinja2 && test -s node_modules/react/package.json "
              "&& python3 -c 'import humanize'", packageKey="orphan", packageBytes=restored["sizes"][0])

    # Drop one complete tree offline without starting either package manager.
    for manager in ("npm", "pip"):
        args = {"npm": [], "pip": [], "keep": manager}
        args[manager] = pins[manager]
        result = change(archive, args)
        assert not result["stderr"], result
        if manager == "npm":
            guest.run("test ! -e python/humanize && test -f node_modules/scheduler/package.json",
                      packageKey=manager, packageBytes=result["sizes"][0])
        else:
            with guest.disk.open("rb") as file:
                file.seek(OFFSET)
                python_only = file.read(result["sizes"][0])
            guest.run("test ! -e node_modules/react && python3 -c 'import humanize'",
                      packageKey=manager, packageBytes=result["sizes"][0])
            # The editor reuses this exact Python tree when adding React offline.
            combined = change(python_only, {**args, "npm": ["react@19.3.1", "react-dom@19.3.1"], "npmMode": "bundled"})
            assert "+ offline " in combined["stderr"] and "pip install" not in combined["stderr"], combined
            guest.run("python3 -c 'import humanize; assert humanize.__version__==\"4.12.3\"' && "
                      "node -e 'if (require(\"react-dom\").version!==\"19.3.1\") process.exit(1)'",
                      packageKey="combined", packageBytes=combined["sizes"][0])
    return archive


def project_files(guest):
    with guest.disk.open("r+b") as file:
        file.seek(OFFSET)
        for i in range(300):
            path = f"inputs/demo/items/{i}.txt".encode()
            body = str(i).encode()
            file.write(struct.pack("<IBQ", len(path), 1, len(body)) + path + body)
        size = file.tell() - OFFSET
    result = guest.run("from pathlib import Path\nfiles = list(Path('items').glob('*.txt'))\n"
                       "print(len(files), sum(int(p.read_text()) for p in files))",
                       language="python", entry="demo/main.py", projectFiles=True, inputBytes=size, inputCount=300)
    assert result.strip() == "300 44850", result
    for language, name, source in [
        ("python", "run.py", "import helper; print(helper.label, open('assets/data.txt').read())"),
        ("shell", "run.sh", "printf 'hello '; cat assets/data.txt"),
        ("javascript", "run.mjs", "import fs from 'node:fs'; console.log('hello', fs.readFileSync('assets/data.txt','utf8'))"),
    ]:
        helper = b"label = 'hello'"
        with guest.disk.open("r+b") as file:
            file.seek(OFFSET)
            file.write(helper + b"world")
        result = guest.run(source, language=language, entry="demo/" + name, projectFiles=True,
                           inputs=[{"path": "inputs/demo/helper.py", "bytes": len(helper)},
                                   {"path": "inputs/demo/assets/data.txt", "bytes": 5}])
        assert result.strip() == "hello world", result
    assert guest.run("pwd; test ! -e inputs/demo").strip() == "/work"


def poll(guest):
    project = SAMPLES / "poll"
    inputs = []
    with guest.disk.open("r+b") as file:
        file.seek(OFFSET)
        for name in ("app.tsx", "style.css"):
            content = (project / name).read_bytes()
            file.write(content)
            inputs.append({"path": "inputs/web-poll/" + name, "bytes": len(content)})
    with guest.site("javascript", (project / "server.mjs").read_text(),
                    entry="web-poll/server.mjs", projectFiles=True, inputs=inputs) as get:
        html = get("/")
        assert "中午吃什么" in html and ".choice" in html and "/api/poll" in html
        assert json.loads(get("/api/poll"))["votes"] == [0, 0, 0]
        assert json.loads(get("/api/vote/1", post=True))["votes"] == [0, 1, 0]
        assert json.loads(get("/api/poll"))["votes"] == [0, 1, 0]
        for path in ("/api/vote/0", "/server.mjs", "/app.tsx"):
            try:
                get(path)
                raise AssertionError("Unexpected response to " + path)
            except urllib.error.HTTPError as error:
                assert error.code == 404


def check_links(guest, online):
    # Use an ephemeral test listener as a positive control. The extra device
    # must not permit a connection back to the host, even when NAT is up.
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        port = listener.getsockname()[1]
        for address, allowed in (("192.0.2.2", False), ("10.0.2.2", online)):
            guest.run(f"import socket\nwith socket.socket() as s:\n"
                      f"    s.settimeout(2)\n    assert (s.connect_ex(('{address}', {port})) == 0) == {allowed}",
                      language="python", clean=True)


def sites(guest):
    poll(guest)
    with guest.site("javascript", (SAMPLES / "server.js").read_text(), entry="status.mjs") as get:
        assert "Linux 运行状态" in get("/")
        assert json.loads(get("/api/status"))["requests"] == 1
        assert json.loads(get("/api/status"))["requests"] == 2
    with guest.site("tsx", (SAMPLES / "palette.tsx").read_text()) as get:
        assert "配色实验室" in get("/")
    with guest.site("shell", "mkdir site; echo hi >site/index.html; touch site/.env; "
                    "ln -s /etc/passwd site/file; exec tinybot-web site") as get:
        assert get("/") == "hi\n"
        for path in ("/.env", "/file", "/%2eenv", "/task"):
            try:
                get(path)
                raise AssertionError("Unexpected response to " + path)
            except urllib.error.HTTPError as error:
                assert error.code == 404


def main():
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--online", action="store_true", help="Include outbound network and package registry checks")
    mode.add_argument("--mirrors", action="store_true", help="Test live installs from each package mirror")
    mode.add_argument("--minimal", action="store_true", help="Check the minimal Python and SQLite profile")
    parser.add_argument("--mcp-idle", action="store_true", help="Also check real five-minute MCP idle expiry")
    parser.add_argument("--ram", type=int, default=192)
    options = parser.parse_args()
    with boot(options.ram) as guest:
        check_mcp(guest, options.mcp_idle)
        mirrors(guest, options.minimal, options.mirrors)
        if options.mirrors:
            print("All package mirror checks passed")
            return
        if options.minimal:
            info = json.loads(guest.run("tinybot-info"))
            assert not info["browserReact"] and not info["browserVue"]
            assert "npm" not in info["commands"] and "pip" not in info["commands"]
            guest.run("import sqlite3; assert sqlite3.connect(':memory:').execute('select 6*7').fetchone()==(42,)",
                      language="python")
            assert "apk-tools" in guest.run("apk --version && test -w /usr/bin", terminal=True)
            for language in ("javascript", "tsx"):
                guest.start(dict(language=language, source="console.log(1)"))
                receipt = guest.result()
                assert receipt["exitCode"] and "not in this Linux image" in receipt["stderr"], receipt
            print("Minimal profile checks passed")
            return
        guest.run("set -e; id; node --version; npm --version; esbuild --version; git --version; uv --version; tinybot-info")
        target = json.loads((ASSETS / "wheel-target.json").read_text())
        # Compare the cross-build result against pip's actual in-guest tag discovery.
        observed = guest.run("import platform, json; from pip._vendor.packaging.tags import sys_tags; "
                             "print(json.dumps(dict(version=platform.python_version(),tags=list(map(str,sys_tags())))))",
                             language="python", clean=True)
        assert json.loads(observed) == target, "Packaged wheel metadata does not match the Linux image"
        bundled_react(guest)
        guest.run("id; /sbin/apk --version; echo isolated > /usr/bin/terminal-only && cat /usr/bin/terminal-only",
                  terminal=True)
        guest.run("test ! -e /usr/bin/terminal-only && ! touch /usr/bin/script-only")
        guest.run("console.log(process.arch)", language="javascript")
        project_files(guest)
        palette = guest.compile((SAMPLES / "palette.tsx").read_text(), entry="src/main.ts", projectFiles=True)
        assert "配色实验室" in palette and "__tinybotReact" not in palette and "__tinybotVue" not in palette
        packing = guest.compile((SAMPLES / "packing.tsx").read_text(), entry="src/list.tsx")
        assert "行李清单" in packing and "Evan) You" in packing and "__tinybotReact" not in packing
        assert "Evan) You" in guest.compile("import {ref} from 'vue'; document.title=ref('ok').value")
        starter = guest.compile((SAMPLES / "split.tsx").read_text(), entry="app.jsx")
        assert "一起分账" in starter and "Copyright (c) Meta Platforms" in starter and "__tinybotVue" not in starter
        print("Offline React", len(starter), flush=True)
        code = b"export const title = 'relative import'"
        style = b"body {color: #f04; background: url('./img/test.svg')}"
        icon = b'<svg xmlns="http://www.w3.org/2000/svg" width="12" height="12"/>'
        with guest.disk.open("r+b") as file:
            file.seek(OFFSET)
            file.write(code + style + icon)
        page = guest.compile("import {title} from './title'; import '../style.css'; document.title=title",
                             entry="src/app.tsx", inputs=[{"path":"inputs/src/title.ts", "bytes":len(code)},
                                                          {"path":"inputs/style.css", "bytes":len(style)},
                                                          {"path":"inputs/img/test.svg", "bytes":len(icon)}])
        assert "relative import" in page and "#f04" in page and "data:image/svg+xml" in page
        with guest.disk.open("r+b") as file:
            file.seek(OFFSET)
            file.write(code)
        assert "relative import" in guest.run("import {title} from './title.mjs'; console.log(title)",
                                              language="javascript", entry="src/index.mjs",
                                              inputs=[{"path":"inputs/src/title.mjs", "bytes":len(code)}])
        guest.start({"language": "tsx", "source": "const missing = ;", "outputs": ["output"]})
        failure = guest.result()
        assert failure.get("exitCode") and "app.tsx" in failure["stderr"], failure
        check_links(guest, False)
        sites(guest)
        if options.online:
            guest.run("! curl -fsS --max-time 5 https://dl-cdn.alpinelinux.org/")
            guest.network(True)
            assert "jq-" in guest.run("apk update && apk search -x jq", terminal=True)
            guest.run('test -z "$(find /var/cache/apk -name \'APKINDEX*\')"', clean=True)
            assert "fetch " not in guest.run("apk add jq && jq --version", terminal=True, clean=True)
            guest.run("! command -v jq")
            guest.network(False)
            removed = guest.run("apk search --no-network -x jq && apk del --no-network jq && test ! -e /usr/bin/jq",
                                terminal=True, clean=True)
            assert "jq-" in removed and "fetch " not in removed
            guest.network(True)
            check_links(guest, True)
            archive = packages(guest)
            check_links(guest, False)
            guest.run("! curl -fsS --max-time 5 https://dl-cdn.alpinelinux.org/")
    if options.online:
        with boot(options.ram) as guest:
            with guest.disk.open("r+b") as file:
                file.seek(OFFSET)
                file.write(archive)
                file.flush()
                os.fsync(file.fileno())
            # Even failed jobs and cancelled servers leave the read-only base
            # usable. Their private writes must disappear before the next run.
            guest.start(dict(language="shell", source="touch node_modules/failed; exit 3",
                             packageKey="example", packageBytes=len(archive)))
            assert guest.result()["exitCode"] == 3
            script = "set -e; test ! -f node_modules/failed; touch node_modules/serving; " \
                     "mkdir site; echo ready >site/index.html; exec tinybot-web site"
            with guest.site("shell", script, packageKey="example") as get:
                assert get("/") == "ready\n"
            guest.run("test ! -f node_modules/serving", packageKey="example")
            assert "一起分账" in guest.compile((SAMPLES / "split.tsx").read_text(), packageKey="example")
            guest.run("! test -e /usr/bin/terminal-only", terminal=True)
    print("Guest web checks passed")


if __name__ == "__main__":
    main()
