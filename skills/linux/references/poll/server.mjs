// Web app inputs: app.tsx and style.css from this folder.
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { createServer } from 'node:http'
import { fileURLToPath } from 'node:url'

const app = fileURLToPath(new URL('./app.tsx', import.meta.url))
execFileSync('/usr/bin/tinybot-web', [app], {
  env: { ...process.env, PORT: '0' },
  stdio: 'inherit'
})
const page = readFileSync('output')

// Shared by all visitors until the server stops.
const choices = ['鲜虾面', '咖喱饭', '沙拉碗']
const votes = choices.map(() => 0)

createServer((req, res) => {
  res.setHeader('Cache-Control', 'no-store')
  if (req.method === 'GET' && req.url === '/') {
    res.setHeader('Content-Type', 'text/html; charset=utf-8')
    return res.end(page)
  }

  const match = /^\/api\/vote\/(\d+)$/.exec(req.url)
  if (req.method === 'POST' && match && req.headers['x-poll'] === 'vote' && Number(match[1]) < choices.length) {
    req.resume()
    votes[Number(match[1])]++
  } else if (req.method !== 'GET' || req.url !== '/api/poll') {
    res.writeHead(404)
    return res.end()
  }
  res.setHeader('Content-Type', 'application/json')
  res.end(JSON.stringify({ choices, votes }))
}).listen(Number(process.env.PORT), '0.0.0.0', () => {
  console.log('Poll is ready on port ' + process.env.PORT)
})
