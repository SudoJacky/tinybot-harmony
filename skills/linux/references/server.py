"""A self-contained web app. Only the generated page is served."""
from http.server import BaseHTTPRequestHandler, HTTPServer
import math
import os
from string import Template
from urllib.parse import parse_qs, urlsplit

PAGE = Template("""<!doctype html>
<html lang="$lang"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<link rel="icon" href="data:,">
<title>$title</title>
<style>
:root{color-scheme:light dark;--bg:#f5f4ef;--paper:#fff;--ink:#183931;--tint:#deeee6}
@media(prefers-color-scheme:dark){
  :root{--bg:#151918;--paper:#242a29;--ink:#e4f4ed;--tint:#344b44}
}
body{margin:0;background:var(--bg);color:var(--ink);font:17px system-ui}
main{max-width:24rem;margin:clamp(1rem,10vh,6rem) auto;padding:1.25rem}
h1{font-size:1.3rem;font-weight:550}
output{display:block;font-size:clamp(2.25rem,12vw,4rem);font-weight:650;
  font-variant-numeric:tabular-nums;overflow-wrap:anywhere;margin:.4em 0}
form,nav,label{display:flex;gap:8px}
label,button,a{border:none;border-radius:14px;font:inherit;padding:14px}
label{background:var(--paper);align-items:center;min-width:0;flex:1}
input{border:none;min-width:0;flex:1;background:transparent;color:inherit;font:inherit}
button{background:#186553;color:white;cursor:pointer}
nav{margin-top:12px;flex-wrap:wrap}
a{color:inherit;background:var(--tint);text-decoration:none;font-size:.9rem}
</style>
<main>
<h1>$title</h1>
<output>$result</output>
<form>
  <label><input type="number" min="-1000000" max="1000000"
    step="any" name="c" value="$value" required>°C</label>
  <button>$convert</button>
</form>
<nav><a href="?c=-40">−40 °C</a><a href="?c=0">0 °C</a>
  <a href="?c=37">37 °C</a><a href="?c=100">100 °C</a></nav>
</main></html>""")


class App(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlsplit(self.path)
        if url.path == "/favicon.ico":
            self.send_response(204)
            return self.end_headers()
        if url.path != "/":
            return self.send_error(404)
        zh = self.headers.get("Accept-Language", "zh").lower().startswith("zh")
        try:
            value = float(parse_qs(url.query, max_num_fields=4).get("c", ["20"])[0])
            if not math.isfinite(value) or abs(value) > 1e6:
                raise ValueError()
            status, result = 200, f"{value * 1.8 + 32:.1f} °F"
        except ValueError:
            status, value = 400, ""
            result = "请输入有效温度" if zh else "Invalid temperature"
        data = PAGE.substitute(
            lang="zh" if zh else "en", title="摄氏度转华氏度" if zh else "Celsius to Fahrenheit",
            convert="换算" if zh else "Convert", value=value, result=result
        ).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    with HTTPServer(("0.0.0.0", int(os.environ["PORT"])), App) as server:
        print("Listening on", server.server_port)
        server.serve_forever()
