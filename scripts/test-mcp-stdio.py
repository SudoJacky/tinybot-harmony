"""Exercise the persistent guest adapter against a local line-delimited MCP server."""
import json
import os
from pathlib import Path
import runpy
import sys
import tempfile
import unittest


def fixture():
    def read():
        return json.loads(sys.stdin.readline())

    def send(**data):
        print(json.dumps({"jsonrpc": "2.0", **data}), flush=True)

    assert sys.argv[2:] == ["a b", ";this-is-one-argument", ""]
    assert os.environ["FIXTURE"] == "specified"
    assert os.environ["PASS_ME"] == "visible"
    assert "DO_NOT_PASS" not in os.environ and "TINYBOT_ARGS" not in os.environ
    assert Path.cwd().name == "fixture cwd"
    hello = read()
    assert hello["method"] == "initialize" and hello["jsonrpc"] == "2.0"
    send(id=hello["id"], result={"protocolVersion": "2025-06-18"})
    assert read() == {"jsonrpc": "2.0", "method": "notifications/initialized"}
    message = read()
    send(method="notifications/message", params={"data": "irrelevant"})
    send(id=1, method="ping")
    assert read() == {"jsonrpc": "2.0", "id": 1, "result": {}}
    if message["method"] == "tools/list":
        send(id=message["id"], result={"tools": [{"name": "echo", "inputSchema": {"type": "object"}}], "nextCursor": "2"})
        second = read()
        assert second["params"] == {"cursor": "2"}
        send(id=second["id"], result={"tools": [{"name": "two", "inputSchema": {"type": "object"}}]})
    else:
        assert message["method"] == "tools/call"
        if message["params"]["name"] == "fail":
            send(id=message["id"], error={"code": -32602, "message": "sensitive service message"})
        else:
            send(id=message["id"], result={"content": [message["params"]["arguments"]], "extra": "x" * 20000})
    assert not sys.stdin.read()


class StdioTests(unittest.TestCase):
    def invoke(self, name=None, **settings):
        bridge = runpy.run_path(str(Path(__file__).parent / "linux-runtime/guest-mcp.py"))
        with tempfile.TemporaryDirectory() as folder:
            Path(folder, "fixture cwd").mkdir()
            config = dict(command=sys.executable, args=["-I", str(Path(__file__).resolve()), "fixture", "a b",
                          ";this-is-one-argument", ""], env={"FIXTURE": "specified"}, cwd=str(Path(folder, "fixture cwd")),
                          envPassthrough=["PASS_ME"])
            config.update(settings)
            request = dict(config=config, method="tools/call" if name else "tools/list",
                           params={"name": name, "arguments": {"text": "你好"}})
            env = dict(os.environ, TINYBOT_ARGS=json.dumps(request), PASS_ME="visible", DO_NOT_PASS="private")
            try:
                server = bridge["Server"](config, env)
                try:
                    server.initialize()
                    return {"result": server.perform(request)}
                finally:
                    server.close()
            except bridge["ProtocolError"] as error:
                return {"error": error.reason, "code": error.code}
            except OSError as error:
                return {"error": "os", "code": error.errno}
            except ValueError:
                return {"error": "response"}

    def test_paginated_discovery(self):
        self.assertEqual([tool["name"] for tool in self.invoke()["result"]], ["echo", "two"])

    def test_invoke(self):
        result = self.invoke("echo")["result"]
        self.assertEqual(result["content"], [{"text": "你好"}])
        self.assertEqual(len(result["extra"]), 20000)

    def test_missing_environment(self):
        for missing in ("TINYBOT_ARGS", "TINYBOT_FIXTURE_ABSENT"):
            self.assertEqual(self.invoke(envPassthrough=["PASS_ME", missing]), {"error": "env", "code": 1})

    def test_failure(self):
        self.assertEqual(self.invoke("fail"), {"error": "rpc", "code": -32602})
        self.assertEqual(self.invoke(cwd="missing")["error"], "cwd")
        self.assertEqual(self.invoke(command="missing-tinybot-stdio-fixture")["error"], "os")
        self.assertEqual(self.invoke(args=["-c", "print('invalid')"])["error"], "response")
        self.assertEqual(self.invoke(args=["-c", "pass"])["error"], "closed")


if __name__ == "__main__":
    if sys.argv[1:2] == ["fixture"]:
        fixture()
    else:
        unittest.main()
