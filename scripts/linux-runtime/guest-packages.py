#!/usr/bin/python3 -IB
"""Build the two workspace dependency trees as an unprivileged, isolated job."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

NPM = re.compile(r"((?:@[a-z0-9][a-z0-9._-]*/)?[a-z0-9][a-z0-9._-]*)(?:@([~^]?\d+\.\d+\.\d+(?:-[0-9a-zA-Z.-]+)?))?")
PIP = re.compile(r"([a-zA-Z0-9](?:[a-zA-Z0-9._-]*[a-zA-Z0-9])?)(?:==[0-9][0-9a-zA-Z.+!-]*)?")
NPM_FETCH = re.compile(rb"npm http fetch GET 200 https://[^/\s]+/(\S+) ([0-9]+ms)\b( attempt #\d+)?")


def normalized(name):
    return re.sub(r"[-_.]+", "-", name).lower()


def validate(plan):
    if not isinstance(plan, dict) or set(plan) != {"npm", "pip"}:
        raise ValueError("expected npm and pip package lists")
    names = {}
    for manager, pattern in (("npm", NPM), ("pip", PIP)):
        specs = plan[manager]
        if not isinstance(specs, list) or len(specs) > 32:
            raise ValueError("invalid package count")
        names[manager] = []
        for spec in specs:
            match = pattern.fullmatch(spec) if isinstance(spec, str) and len(spec) <= 160 else None
            if not match or (manager == "npm" and match[2] and match[2][0] in "^~" and "-" in match[2]):
                raise ValueError(f"invalid {manager} package name or version")
            name = match[1] if manager == "npm" else normalized(match[1])
            if name in names[manager]:
                raise ValueError(f"duplicate {manager} package: {name}")
            names[manager].append(name)
    if not names["npm"] and not names["pip"]:
        raise ValueError("empty package list")
    return names


def progress(manager, stream):
    # npm may log hundreds of fetches. Keep successful downloads readable on
    # a phone and leave space for late progress. Preserve errors verbatim.
    count = 0
    while line := stream.readline(4096):
        fetch = NPM_FETCH.match(line) if manager == "npm" else None
        if not fetch:
            if manager == "npm" and line.startswith(b"npm http cache ") and line.endswith(b"(cache hit)\n"):
                continue
            yield line
            continue
        count += 1
        if count <= 10 or count % 5 == 0 or fetch[3]:
            name = fetch[1].removeprefix(b"npm/").split(b"/-/")[-1].replace(b"%2f", b"/").replace(b"%2F", b"/")
            if name.endswith(b".tgz"):
                name = name.rsplit(b"/", 1)[-1]
            yield b"GET #%d  %s  %s%s\n" % (count, name, fetch[2], fetch[3] or b"")


def install(manager, specs, command):
    installer = "uv" if manager == "pip" else "npm"
    if not shutil.which(installer):
        sys.exit(f"{installer} is not in this Linux image")
    # Leave room in the 16 KiB stderr receipt for the next manager and the
    # actual cause of a failure after a long list of HTTP requests.
    print("+", "uv pip" if manager == "pip" else manager, "install", " ".join(specs)[:512], file=sys.stderr, flush=True)
    remaining, tail = 4096, b""
    env = dict(os.environ, NODE_COMPILE_CACHE="/usr/lib/tinybot-web/npm-cache") if manager == "npm" else None
    with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env) as process:
        for chunk in progress(manager, process.stdout):
            if remaining:
                part = chunk[:remaining]
                sys.stderr.buffer.write(part)
                sys.stderr.buffer.flush()
                remaining -= len(part)
                chunk = chunk[len(part):]
            tail = (tail + chunk)[-4096:]
        status = process.wait()
    if tail:
        print("\n…", file=sys.stderr, flush=True)
        if status:
            sys.stderr.buffer.write(tail)
            sys.stderr.buffer.flush()
    if status:
        sys.exit(f"\n{manager} exited with status {status}")


def restore(tree, archive="input"):
    subprocess.run(["/bin/busybox", "tar", "-xf", str(Path(archive).absolute()),
                    "-C", str(tree.parent), tree.name], check=True)


def wheel_index(tree, roots):
    # Never import an installed distribution. Evaluate environment markers
    # here, where the interpreter and platform match the actual wheel target.
    import importlib.metadata

    installed = {normalized(d.name): d for d in importlib.metadata.distributions(path=[str(tree)])}
    index = {name: {"version": dist.version, "dependencies": []} for name, dist in installed.items()}
    pending = [(name, "") for name in roots]
    seen = set()
    while pending:
        name, extra = pending.pop()
        if (name, extra) in seen:
            continue
        seen.add((name, extra))
        dependencies = index[name]["dependencies"]
        for spec in installed[name].requires or ():
            match = re.match(r"[a-zA-Z0-9._-]+", spec.lstrip())
            if not match or (child := normalized(match[0])) not in installed:
                continue
            from pip._vendor.packaging.requirements import Requirement
            req = Requirement(spec)
            if req.marker and not req.marker.evaluate({"extra": extra}):
                continue
            if child not in dependencies:
                dependencies.append(child)
                pending.append((child, ""))
            pending.extend((child, value) for value in req.extras)
    path = tree / ".tinybot-wheels.json"
    path.unlink(missing_ok=True)
    with path.open("x", encoding="ascii") as file:
        json.dump(index, file, separators=(",", ":"))
    return [name + "==" + index[name]["version"] for name in roots]


def build(plan):
    if not isinstance(plan, dict):
        raise ValueError("expected package plan")
    keep = plan.pop("keep", None)
    npm_mode = plan.pop("npmMode", None)
    pip_mode = plan.pop("pipMode", None)
    names = validate(plan)
    if keep is not None and (keep not in ("npm", "pip") or not names[keep]):
        raise ValueError("invalid package tree selection")
    if npm_mode is not None and (npm_mode not in ("prune", "update", "bundled") or keep == "npm" or not names["npm"]):
        raise ValueError("invalid npm update mode")
    if pip_mode is not None and (pip_mode not in ("prune", "update") or keep == "pip" or not names["pip"]):
        raise ValueError("invalid pip update mode")
    stage = Path("bundle")
    js, py = stage / "node_modules", stage / "python"
    stage.mkdir()
    pinned = {"npm": plan["npm"], "pip": plan["pip"]}
    if npm_mode == "bundled":
        # The native editor sends the verified tree when a Python tree
        # also needs to be installed or preserved in this transaction.
        if set(names["npm"]) != {"react", "react-dom"}:
            raise ValueError("invalid offline React package list")
        restore(js, "inputs/react.tar")
        actual = [name + "@" + json.loads((js / name / "package.json").read_bytes())["version"]
                  for name in names["npm"]]
        if actual != plan["npm"]:
            raise ValueError("React package versions do not match this Linux image")
        print("+ offline " + " ".join(actual), file=sys.stderr, flush=True)
    elif npm_mode:
        # Reconcile a disposable copy. Neither its .bin links nor Python
        # modules are on the installer's search paths.
        restore(js)
    elif keep != "npm":
        js.mkdir()
    if names["npm"] and keep != "npm" and npm_mode != "bundled":
        # Always generate a private manifest from validated specs. Listing the
        # full desired set lets npm prune removed packages and reuse other pins.
        deps = {name: spec[len(name) + 1:] or "latest" for name, spec in zip(names["npm"], plan["npm"])}
        manifest = {"private": True, "dependencies": deps}
        (stage / "package.json").write_text(json.dumps(manifest), encoding="ascii")
        # One emulated core also has to decrypt and unpack every active
        # download. Limit per-origin sockets to keep large installs moving.
        command = ["npm", "install", "--prefix", str(stage.absolute()), "--globalconfig=/run/tinybot/mirror/npmrc",
                   "--ignore-scripts", "--no-audit",
                   "--no-fund", "--no-progress", "--loglevel=http", "--save-exact", "--maxsockets=4",
                   "--fetch-retries=1", "--fetch-retry-mintimeout=1000", "--fetch-timeout=180000"]
        if npm_mode == "prune":
            command.append("--offline")
        install("npm", plan["npm"], command)
        pinned["npm"] = [name + "@" + json.loads((js / name / "package.json").read_bytes())["version"]
                         for name in names["npm"]]
    if names["pip"] and keep != "pip":
        # Reconcile only a disposable target, outside the interpreter's import
        # path. --exact prunes orphaned wheels while keeping shared dependencies.
        if pip_mode:
            restore(py)
        else:
            py.mkdir()
        command = ["uv", "pip", "install", "--exact", "--no-cache", "--config-file", "/run/tinybot/mirror/uv.toml",
                   "--no-python-downloads",
                   "--python", "/usr/bin/python3", "--only-binary", ":all:", "--no-progress",
                   "--link-mode", "copy", "--target", str(py.absolute())]
        if pip_mode == "prune":
            command.append("--offline")
        install("pip", plan["pip"], [*command, "--", *plan["pip"]])
        (py / ".lock").unlink(missing_ok=True)
        pinned["pip"] = wheel_index(py, names["pip"])
    elif keep != "pip":
        py.mkdir()
    if keep:
        # Restore only the unchanged manager after installers have finished.
        # Its executables never enter the installer's PATH or PYTHONPATH.
        restore(js if keep == "npm" else py)
    validate(pinned)
    # Only this opaque tar crosses the exchange disk. Keep executable modes and
    # npm's relative .bin links, without snapshotting caches or a user's project.
    subprocess.run(["/bin/busybox", "tar", "-cf", "output", "-C", str(stage), "node_modules", "python"], check=True)
    print(json.dumps(pinned, separators=(",", ":")))


if __name__ == "__main__":
    try:
        build(json.loads(os.environ["TINYBOT_ARGS"]))
    except subprocess.CalledProcessError as error:
        print(f"{error.cmd[0]} exited with status {error.returncode}", file=sys.stderr)
        sys.exit(1)
