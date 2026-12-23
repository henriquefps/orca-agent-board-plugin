#!/usr/bin/env node
// Runs the Android app's debug build on an emulator against a `--demo` engine (android/README.md, "On the emulator"):
// invented data only. It starts the engine, stands in for `tailscale serve` (the login and the page's https origin) on
// http://localhost:8450, which `adb reverse` gives the emulator, and stands in for Firebase, handing each message to the
// app over adb. With `--firebase` the engine uses the real one: FCM_SERVICE_ACCOUNT from the environment, and an app built
// with that project's GOOGLE_SERVICES_JSON.
//   node android/scripts/demo.mjs [--firebase] [--engine <agent-board-engine>] [--android <folder with app.json and the APK>] [--port <8450>]
// (it uses that port and the next two; ANDROID_SERIAL picks the emulator when several run).
// Then, from another terminal, make a demo chat ask something (`permission`, `permission-long`, `question`, `message` on a chat
// of the Inbox such as c-legacy, `working`, `answered`; `rest` first: nothing on the board runs or waits):
//   curl -X POST -H 'Origin: http://localhost:8450' localhost:8450/android/demo -d '{"session": "c-promo", "phase": "permission"}'
import { execFile, spawn } from 'node:child_process'
import { generateKeyPairSync } from 'node:crypto'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import http from 'node:http'
import net from 'node:net'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'

const root = resolve(import.meta.dirname, '../..')
const arg = (name) => { const i = process.argv.indexOf(name); return i < 0 ? undefined : process.argv[i + 1] }
const PORT = +(arg('--port') || 8450), ENGINE = PORT + 1, FIREBASE = PORT + 2, OWNER = 'me@example.com'
const real = process.argv.includes('--firebase')
const adb = (...a) => new Promise((done) => execFile('adb', a, (e, out) => { if (e) console.error(`adb ${a[0]}: ${e.message.split('\n')[0]}`); done(out) }))
const toApp = (key, value) => adb('shell', 'am', 'broadcast', '--include-stopped-packages', '-a', 'dev.hfps.orcaagents.DEBUG', '-n', 'dev.hfps.orcaagents/.DebugReceiver', '--es', key, value)

const env = { ...process.env, AGENT_BOARD_OWNER: OWNER }
if (arg('--android')) env.AGENT_BOARD_ANDROID = resolve(arg('--android'))
const tmp = mkdtempSync(join(tmpdir(), 'orca-agents-demo-'))
if (!real) {
  // A made-up service account, for the stand-in below.
  env.FCM_SERVICE_ACCOUNT = join(tmp, 'account.json')
  env.AGENT_BOARD_FCM_URL = `http://127.0.0.1:${FIREBASE}`
  writeFileSync(env.FCM_SERVICE_ACCOUNT, JSON.stringify({ project_id: 'demo', client_email: 'demo@example.com', token_uri: `http://127.0.0.1:${FIREBASE}/token`,
    private_key: generateKeyPairSync('rsa', { modulusLength: 2048 }).privateKey.export({ type: 'pkcs8', format: 'pem' }) }), { mode: 0o600 })
  http.createServer((req, res) => {
    let body = ''
    req.on('data', (d) => { body += d })
    req.on('end', async () => {
      res.setHeader('Content-Type', 'application/json')
      if (req.url === '/token') return res.end('{"access_token":"demo","expires_in":3600}')
      const { message } = JSON.parse(body)
      console.log(`message, ${message.android.priority.toLowerCase()} priority, ${message.data.p.length} characters of ciphertext`)
      await toApp('p', message.data.p)
      res.end('{}')
    })
  }).listen(FIREBASE, '127.0.0.1')
  await toApp('fid', 'demo-phone')
}

const engine = spawn(arg('--engine') || join(root, 'linux/engine/.build/debug/agent-board-engine'), ['--serve', String(ENGINE), '--demo', '--web', join(root, 'linux/web')], { env, stdio: 'inherit' })
const stop = () => { engine.kill(); rmSync(tmp, { recursive: true, force: true }); process.exit() }
engine.on('exit', stop)
process.on('SIGINT', stop)
process.on('SIGTERM', stop)

const own = `http://localhost:${PORT}`
const headers = (req) => ({ ...req.headers, 'tailscale-user-login': OWNER, ...(req.headers.origin === own ? { origin: `https://localhost:${PORT}` } : {}) })
http.createServer((req, res) => {
  const up = http.request({ host: '127.0.0.1', port: ENGINE, path: req.url, method: req.method, headers: headers(req) }, (r) => { res.writeHead(r.statusCode, r.headers); r.pipe(res) })
  up.on('error', () => res.writeHead(502).end())
  req.pipe(up)
}).on('upgrade', (req, socket, head) => {
  const up = net.connect(ENGINE, '127.0.0.1', () => {
    up.write(`GET ${req.url} HTTP/1.1\r\n${Object.entries(headers(req)).map(([k, v]) => `${k}: ${v}`).join('\r\n')}\r\n\r\n`)
    up.write(head)
    up.pipe(socket).pipe(up)
  })
  up.on('error', () => socket.destroy())
  socket.on('error', () => up.destroy())
}).listen(PORT, '127.0.0.1', () => console.log(`demo board on ${own}`))
await adb('reverse', `tcp:${PORT}`, `tcp:${PORT}`)
