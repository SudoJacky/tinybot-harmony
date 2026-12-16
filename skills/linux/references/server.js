// One local page and a JSON API, using only Node.js.
const http = process.getBuiltinModule('http')
const port = Number(process.env.PORT || 8000)
const page = `<!doctype html>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<link rel="icon" href="data:,">
<title>Linux · Node.js</title>
<style>
body { font: 16px system-ui; color: #183758; background: #f1f5fc; margin: 0 }
main { max-width: 480px; padding: 26px 20px; margin: auto }
small { color: #4468a3; font: 14px monospace }
h1 { font-size: 24px; margin: 8px 0 24px }
pre { font-size: 14px; line-height: 1.9; white-space: pre-wrap; overflow-wrap: anywhere;
  padding: 18px; border-radius: 16px; background: white }
button { padding: 12px 20px; border-radius: 24px; border: none; font-size: 16px;
  color: white; background: #2b5eaa }
</style>
<main>
  <small>GET /api/status</small>
  <h1>Linux 运行状态</h1>
  <pre></pre>
  <button>刷新数据</button>
</main>
<script>
async function refresh() {
  const view = document.querySelector('pre')
  try {
    const response = await fetch('/api/status')
    view.textContent = JSON.stringify(await response.json(), null, 2)
  } catch (error) { view.textContent = error.message }
}
document.querySelector('button').onclick = refresh
refresh()
</script>`

let requests = 0
http.createServer((req, res) => {
  res.setHeader('Cache-Control', 'no-store')
  if (req.url === '/api/status') {
    res.setHeader('Content-Type', 'application/json')
    res.end(JSON.stringify({
      node: process.version,
      arch: process.arch,
      seconds: Math.floor(process.uptime()),
      requests: ++requests
    }))
  } else if (req.url === '/') {
    res.setHeader('Content-Type', 'text/html; charset=utf-8')
    res.end(page)
  } else {
    res.writeHead(404).end()
  }
}).listen(port, '0.0.0.0', () => console.log('Listening on', port))
