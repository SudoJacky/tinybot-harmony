#!/usr/bin/python3 -IB
"""Report the guest environment without dumping private file names or secrets."""
import importlib.metadata
import json
import os
import platform
import shutil
import sqlite3
import sys


def installed():
    versions = {}
    for name in ("beautifulsoup4", "feedparser", "Flask", "openpyxl", "Pillow", "pip", "pypdf", "requests", "PyYAML"):
        try:
            versions[name] = importlib.metadata.version(name)
        except importlib.metadata.PackageNotFoundError:
            versions[name] = None
    return versions


def capabilities():
    return {
        "architecture": platform.machine(), "python": sys.version.split()[0], "sqlite": sqlite3.sqlite_version,
        "packages": installed(), "commands": [name for name in
            ("sh", "sqlite3", "curl", "git", "node", "npm", "npx", "esbuild", "pip", "uv", "apk") if shutil.which(name)],
        "project": "TINYBOT_PROJECT_DIR" in os.environ, "mounts": "TINYBOT_MOUNTS_DIR" in os.environ,
        "rootWritable": False, "terminalOverlay": os.environ.get("TINYBOT_TERMINAL") == "1",
        "workspacePackages": "TINYBOT_PACKAGES" in os.environ,
        "browserReact": os.path.isfile("/usr/lib/tinybot-web/react/runtime.js"),
        "browserVue": os.path.isfile("/usr/lib/tinybot-web/vue/runtime.js"),
    }


if __name__ == "__main__":
    print(json.dumps(capabilities(), separators=(",", ":")))
