"""One isolated STDIO server per namespace, with a private request socket."""
import json
import os
import select
import socket
import subprocess
import time

MAX_RESULT = 2 * 1024 * 1024


class ProtocolError(Exception):
    def __init__(self, reason, code=None):
        self.reason, self.code = reason, code


def send(child, message):
    message["jsonrpc"] = "2.0"
    child.stdin.write(json.dumps(message, separators=(",", ":"), allow_nan=False).encode() + b"\n")
    child.stdin.flush()


def incoming(child, data):
    if not data:
        raise ProtocolError("closed", child.poll())
    if len(data) > MAX_RESULT:
        raise ProtocolError("size")
    message = json.loads(data)
    if not isinstance(message, dict) or message.get("jsonrpc") != "2.0":
        raise ProtocolError("response")
    if "method" not in message:
        return message
    if "id" in message:
        reply = {"id": message["id"]}
        if message["method"] == "ping":
            reply["result"] = {}
        else:
            reply["error"] = {"code": -32601, "message": "Method not supported"}
        send(child, reply)
    return None


class Server:
    def __init__(self, config, environment):
        env = {name: environment[name] for name in ("HOME", "LANG", "PATH", "TMPDIR", "PYTHONPATH")
               if name in environment}
        for index, name in enumerate(config["envPassthrough"]):
            if name == "TINYBOT_ARGS" or name not in environment:
                raise ProtocolError("env", index)
            env[name] = environment[name]
        env.update(config["env"])
        cwd = config["cwd"] or os.getcwd()
        if not os.path.isdir(cwd):
            raise ProtocolError("cwd")
        self.child = subprocess.Popen([config["command"], *config["args"]], cwd=cwd, env=env,
                                      stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        self.sequence = 0
        self.buffer = bytearray()

    def receive(self, control=None, deadline=None):
        # Service pings and drain notifications even between calls, without
        # letting a partial line block cancellation or the idle deadline.
        while True:
            end = self.buffer.find(b"\n")
            if end >= 0:
                line = self.buffer[:end + 1]
                del self.buffer[:end + 1]
                return incoming(self.child, line)
            if len(self.buffer) > MAX_RESULT:
                raise ProtocolError("size")
            if control is not None:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise TimeoutError()
                ready = select.select([control, self.child.stdout], [], [], remaining)[0]
                if not ready:
                    raise TimeoutError()
                if control in ready:
                    return control
            chunk = self.child.stdout.read1(65536)
            if not chunk:
                raise ProtocolError("closed", self.child.poll())
            self.buffer.extend(chunk)

    def request(self, method, params):
        self.sequence += 1
        send(self.child, {"id": self.sequence, "method": method, "params": params})
        while True:
            message = self.receive()
            if message is None:
                continue
            if message.get("id") != self.sequence:
                raise ProtocolError("response")
            if isinstance(message.get("error"), dict):
                raise ProtocolError("rpc", message["error"].get("code"))
            if not isinstance(message.get("result"), dict):
                raise ProtocolError("response")
            return message["result"]

    def initialize(self):
        hello = self.request("initialize", {
            "protocolVersion": "2025-06-18", "capabilities": {},
            "clientInfo": {"name": "tinybot-harmony", "version": "0.2.0"}})
        if hello.get("protocolVersion") not in ("2025-03-26", "2025-06-18", "2025-11-25"):
            raise ProtocolError("protocol")
        send(self.child, {"method": "notifications/initialized"})

    def perform(self, job):
        if job["method"] == "tools/call":
            return self.request("tools/call", job["params"])
        if job["method"] != "tools/list":
            raise ProtocolError("response")
        tools, cursors, params = [], set(), {}
        for _ in range(10):
            page = self.request("tools/list", params)
            if not isinstance(page.get("tools"), list):
                raise ProtocolError("response")
            tools.extend(page["tools"])
            if len(tools) > 200:
                raise ProtocolError("count")
            cursor = page.get("nextCursor")
            if not cursor:
                return tools
            if not isinstance(cursor, str) or cursor in cursors:
                raise ProtocolError("cursor")
            cursors.add(cursor)
            params = {"cursor": cursor}
        raise ProtocolError("pages")

    def close(self):
        try:
            self.child.stdin.close()
        except BrokenPipeError:
            pass
        self.child.stdout.close()
        try:
            self.child.wait(timeout=0.5)
        except subprocess.TimeoutExpired:
            self.child.terminate()
            try:
                self.child.wait(timeout=0.5)
            except subprocess.TimeoutExpired:
                self.child.kill()
                self.child.wait()


IDLE_SECONDS = 300


def environment(request, task):
    from linux_job import drop_privileges, job_environment, mount, mount_packages, prepare_workspace

    os.unshare(os.CLONE_NEWNS)
    mount("proc", "/proc", "proc")
    prepare_workspace(False)
    os.chdir("/work")
    env = job_environment(request)
    if task:
        with open("/dev/vdb", "rb") as disk:
            from linux_job import TREE_OFFSET
            disk.seek(TREE_OFFSET)
            mount_packages(request, disk, env, task)
    # No guest code or protocol parsing runs with the supervisor's privileges.
    drop_privileges()
    return env


def serve(control, task):
    from linux_protocol import encode_result, write_all

    server = None
    try:
        while True:
            command, fds, flags, _ = socket.recv_fds(control, 1, 1)
            if not command or not fds:
                return
            keep = False
            with os.fdopen(fds[0], "r+b", buffering=0) as packet:
                try:
                    request = json.load(packet)
                    job = request["args"]
                    if server is None:
                        env = environment(request, task)
                        server = Server(job["config"], env)
                        server.initialize()
                    keep = True
                    result = {"result": server.perform(job)}
                except ProtocolError as error:
                    keep = keep and error.reason == "rpc"
                    result = {"error": error.reason, "code": error.code if type(error.code) is int else None}
                except OSError as error:
                    keep = False
                    result = {"error": "os", "code": error.errno}
                except (ValueError, RecursionError):
                    keep = False
                    result = {"error": "response"}
                except subprocess.CalledProcessError:
                    keep = False
                    result = {"error": "packages"}
                try:
                    data = encode_result({"mcp": result})
                except (ValueError, RecursionError):
                    data = encode_result({"mcp": {"error": "size"}})
                packet.seek(0)
                packet.truncate()
                write_all(packet, data)
            control.sendall(b"K" if keep else b"D")
            if not keep:
                return
            deadline = time.monotonic() + IDLE_SECONDS
            while True:
                message = server.receive(control, deadline)
                if message is control:
                    break
                if message is not None:
                    return
    except (OSError, ValueError, ProtocolError, RecursionError):
        # EOF/timeout while idle retires this namespace. A mid-request exit is
        # reported to the host by the supervisor and is never replayed.
        return
    finally:
        if server is not None:
            server.close()
