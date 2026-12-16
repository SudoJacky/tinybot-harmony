#!/usr/bin/python3 -IB
"""Build a self-contained page from a browser entry point, or serve a selected site."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory

PAGE = """<!doctype html>
<html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<link rel="icon" href="data:,">
<title>Tinybot Web</title>
<style>body{{margin:0}} {style}</style>
</head><body><div id="root"></div><script>{script}</script></body></html>
"""


def inline(text, tag):
    return re.sub("</" + tag, lambda m: r"<\/" + m[0][2:], text, flags=re.I)


def bundle(entry):
    if not Path("/usr/bin/esbuild").is_file():
        sys.exit("esbuild is not in this Linux image")
    with TemporaryDirectory() as directory:
        target = Path(directory) / "app.js"
        command = ["/usr/bin/esbuild", str(entry.absolute()), "--bundle", "--platform=browser",
                   "--target=es2020", "--jsx=automatic", '--define:process.env.NODE_ENV="production"',
                   "--charset=utf8", "--minify", "--log-level=warning", "--outfile=" + str(target)]
        command += ["--loader:." + ext + "=dataurl" for ext in ("png", "jpg", "jpeg", "gif", "webp", "svg", "woff", "woff2")]
        env = os.environ.copy()
        # Never mix a user-pinned React with a second copy in the renderer.
        libraries = Path("/usr/lib/tinybot-web")
        builtins = []
        if not any((Path("node_modules") / name).exists() for name in ("react", "react-dom")):
            builtins.append(libraries / "react")
        if not Path("node_modules/vue").exists():
            builtins.append(libraries / "vue")
        env["NODE_PATH"] = os.pathsep.join(str(base / "node_modules") for base in builtins)
        meta = target.with_suffix(".json")
        command.append("--metafile=" + str(meta))
        result = subprocess.run(command, env=env)
        if result.returncode:
            sys.exit(result.returncode)
        css = target.with_suffix(".css")
        style = css.read_text() if css.exists() else ""
        script = target.read_text()
        dependencies = [Path(os.path.abspath(path)) for path in json.loads(meta.read_bytes())["inputs"]]
        for base in builtins:
            if any(path.is_relative_to(base / "node_modules") for path in dependencies):
                runtime = (base / "runtime.js").read_text()
                license_text = (base / "LICENSE").read_text()
                script = "/*! " + license_text + " */\n(()=>{\n" + runtime + "\n" + script + "\n})();"
        return PAGE.format(style=inline(style, "style"), script=inline(script, "script")).encode()


def serve(site, port):
    from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
    from functools import partial

    class Site(SimpleHTTPRequestHandler):
        def end_headers(self):
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            super().end_headers()

        def list_directory(self, path):
            self.send_error(404)

        def send_head(self):
            root = Path(self.directory).resolve()
            path = Path(self.translate_path(self.path))
            if path.is_dir():
                path = path / "index.html"
            resolved = path.resolve()
            if (resolved != path or not resolved.is_relative_to(root) or not path.is_file() or
                    any(part.startswith(".") for part in path.relative_to(root).parts)):
                self.send_error(404)
                return
            return super().send_head()

    handler = partial(Site, directory=str(site.resolve()))
    with ThreadingHTTPServer(("0.0.0.0", port), handler) as server:
        print(f"Serving on 0.0.0.0:{port}", flush=True)
        server.serve_forever()


def main():
    if len(sys.argv) != 2:
        sys.exit("Usage: tinybot-web <entry.tsx | site-directory>")
    entry = Path(sys.argv[1])
    port = int(os.environ.get("PORT", "0"))
    if entry.is_dir():
        if not port or not (entry / "index.html").is_file():
            sys.exit("Start as a Web app and select a directory containing index.html")
        serve(entry, port)
    elif entry.is_file():
        html = bundle(entry)
        if port:
            with TemporaryDirectory() as directory:
                site = Path(directory)
                (site / "index.html").write_bytes(html)
                serve(site, port)
        else:
            Path("output").write_bytes(html)
            print(f"HTML: {len(html):,} bytes")
    else:
        sys.exit(f"Missing web entry: {entry}")


if __name__ == "__main__":
    main()
