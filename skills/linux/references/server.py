"""A self-contained web app. Only the generated page is served."""
from http.server import BaseHTTPRequestHandler, HTTPServer
import math
import os
from urllib.parse import parse_qs, urlsplit

PAGE = """<!doctype html>
<html lang="zh"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>温度换算</title>
<style>
body{margin:0;background:#edf3ef;color:#183931;font:17px system-ui}
main{max-width:24rem;margin:10vh auto;padding:2rem}
h1{font-size:1.4rem}form{display:flex;gap:8px;margin:24px 0}
input,button{border-radius:12px;border:1px solid #b9cac3;font:inherit;padding:12px}
input{min-width:0;flex:1}button{background:#145f4e;color:white}
output{font-size:3rem;font-weight:650}
</style>
<main><h1>摄氏度转华氏度</h1>
<form><input aria-label="摄氏度" type="number" step="any" name="c" value="%s" required>
<button>换算</button></form><output>%.1f °F</output></main></html>"""


class App(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlsplit(self.path)
        if url.path != "/":
            return self.send_error(404)
        try:
            value = float(parse_qs(url.query, max_num_fields=4).get("c", ["20"])[0])
            if not math.isfinite(value) or abs(value) > 1e6:
                raise ValueError()
        except ValueError:
            return self.send_error(400)
        data = (PAGE % (value, value * 1.8 + 32)).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    with HTTPServer(("0.0.0.0", int(os.environ["PORT"])), App) as server:
        print("Listening on", server.server_port)
        server.serve_forever()
