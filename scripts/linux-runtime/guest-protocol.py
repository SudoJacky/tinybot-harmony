"""Request framing and bounded output used by both guest execution modes."""
import fcntl
import json
import os
import struct
import termios

MAX_ENVELOPE = 2 * 1024 * 1024
LOG_LIMIT = 16 * 1024
GUEST_USER = 65534


class CapturedOutput:
    def __init__(self, discard_fd):
        self.discard_fd = discard_fd
        self.streams = {"stdout": bytearray(), "stderr": bytearray()}
        self.truncated = False

    def drain(self, fd, name, limit=65536):
        capture = self.streams[name]
        remaining = LOG_LIMIT - len(capture)
        if not remaining:
            # Keep the writer running without copying discarded pages into Python.
            count = os.splice(fd, self.discard_fd, limit)
            self.truncated |= count > 0
            return count, b""
        data = os.read(fd, limit)
        sample = data[:remaining]
        capture.extend(sample)
        self.truncated |= len(sample) < len(data)
        return len(data), sample

    def receipt(self, code):
        result = {name: data.decode("utf-8", "replace") for name, data in self.streams.items()}
        result.update(exitCode=code, truncated=self.truncated)
        return result


def pending_bytes(fd):
    return struct.unpack("i", fcntl.ioctl(fd, termios.FIONREAD, bytes(4)))[0]


def read_exact(stream, size):
    data = bytearray()
    while len(data) < size:
        chunk = stream.read(size - len(data))
        if not chunk:
            raise ValueError("truncated Linux directory stream")
        data.extend(chunk)
    return data


def write_all(stream, data):
    pending = memoryview(data)
    while pending:
        written = stream.write(pending)
        if not written:
            raise OSError("incomplete Linux directory stream")
        pending = pending[written:]


def needs_scratch(request):
    # Reserve one page of overhead per file so small files cannot fill tmpfs.
    storage = request.get("inputBytes", 0) + request.get("inputCount", 0) * 4096
    return ("projectBytes" in request or "projectKey" in request or "mountBytes" in request or
            "packageKey" in request or "packageBytes" in request or
            bool(request.get("outputs")) or
            storage + sum(item["bytes"] for item in request.get("inputs", ())) > 8 * 1024 * 1024)


def uses_exchange(request):
    return any(key in request for key in ("projectBytes", "projectKey", "mountBytes", "packageBytes",
                                          "inputs", "inputBytes", "outputs"))


def encode_result(result):
    data = json.dumps(result, ensure_ascii=False, separators=(",", ":")).encode()
    if len(data) > MAX_ENVELOPE:
        raise ValueError("Linux receipt too large")
    return data
