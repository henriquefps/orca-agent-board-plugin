// Shared helpers for the prompt-suggestion spike. Plain Node (>= 20), no dependencies.
// The runtime auth token is read from disk and written to the socket only: never printed, logged or saved.
import { randomUUID } from 'node:crypto'
import { readFileSync, statSync } from 'node:fs'
import { createConnection } from 'node:net'
import { homedir } from 'node:os'
import { join } from 'node:path'

export function orcaUserDataDir() {
  if (process.env.ORCA_USER_DATA_DIR) return process.env.ORCA_USER_DATA_DIR
  if (process.platform === 'darwin') return join(homedir(), 'Library', 'Application Support', 'orca')
  if (process.platform === 'win32') return join(process.env.APPDATA ?? join(homedir(), 'AppData', 'Roaming'), 'orca')
  return join(process.env.XDG_CONFIG_HOME ?? join(homedir(), '.config'), 'orca')
}

/** { runtimeId, pid, endpoint, authToken } from orca-runtime.json. */
export function readRuntimeMeta(dir = orcaUserDataDir()) {
  const m = JSON.parse(readFileSync(join(dir, 'orca-runtime.json'), 'utf8'))
  const t = (m.transports ?? []).find((x) => (x.kind === 'unix' || x.kind === 'named-pipe') && typeof x.endpoint === 'string')
  if (typeof m.runtimeId !== 'string' || typeof m.authToken !== 'string' || !t) throw new Error('Orca gave no local socket')
  // The token must only ever go to a socket in a folder that only this user can write to.
  if (process.platform !== 'win32') {
    const folder = t.endpoint.slice(0, t.endpoint.lastIndexOf('/')) || '/'
    const st = statSync(folder)
    if (st.uid !== process.getuid() || (st.mode & 0o022) !== 0) throw new Error('the Orca socket folder is not private to this user')
  }
  return { runtimeId: m.runtimeId, pid: m.pid, endpoint: t.endpoint, authToken: m.authToken }
}

/**
 * Opens one request on its own connection and calls onFrame for every reply frame with that id
 * (one for a plain RPC, many for a streaming one). Returns { close, done } where done resolves when
 * the socket closes. `_keepalive` frames are passed to onKeepalive, not onFrame.
 */
export function openRequest(meta, method, params, { onFrame, onKeepalive, onClose } = {}) {
  const id = randomUUID()
  const socket = createConnection(meta.endpoint)
  let buf = ''
  let bytes = 0
  socket.setEncoding('utf8')
  const done = new Promise((resolve) => {
    socket.on('close', () => { onClose?.(); resolve() })
  })
  socket.on('error', (e) => console.error(`socket error: ${e.code ?? e.message}`))
  socket.on('connect', () => socket.write(`${JSON.stringify({ id, authToken: meta.authToken, method, params })}\n`))
  socket.on('data', (chunk) => {
    bytes += Buffer.byteLength(chunk)
    buf += chunk
    let nl
    while ((nl = buf.indexOf('\n')) !== -1) {
      const line = buf.slice(0, nl).trim()
      buf = buf.slice(nl + 1)
      if (!line) continue
      let frame
      try { frame = JSON.parse(line) } catch { console.error('unreadable frame'); continue }
      if (frame && '_keepalive' in frame) { onKeepalive?.(frame); continue }
      onFrame?.(frame, Buffer.byteLength(line))
    }
  })
  return { id, close: () => socket.end(), destroy: () => socket.destroy(), done, bytes: () => bytes }
}

/** One plain RPC; resolves with the first reply frame. */
export function call(meta, method, params, timeoutMs = 15_000) {
  return new Promise((resolve, reject) => {
    let settled = false
    const req = openRequest(meta, method, params, {
      onFrame: (f) => { if (!settled) { settled = true; clearTimeout(timer); req.destroy(); resolve(f) } },
      onClose: () => { if (!settled) { settled = true; clearTimeout(timer); reject(new Error('closed before reply')) } },
    })
    const timer = setTimeout(() => { if (!settled) { settled = true; req.destroy(); reject(new Error('timeout')) } }, timeoutMs)
  })
}

/** First `words` words of a string, for redacted output. */
export function firstWords(s, words = 4) {
  if (typeof s !== 'string') return s
  const parts = s.trim().split(/\s+/)
  return parts.length <= words ? s : `${parts.slice(0, words).join(' ')} …[${s.length} chars]`
}

/** Deep copy with every long string cut to its first words; arrays shortened to 2 entries. */
export function redact(v, depth = 0) {
  if (typeof v === 'string') return v.length > 48 ? firstWords(v) : v
  if (Array.isArray(v)) {
    const head = v.slice(0, 2).map((x) => redact(x, depth + 1))
    return v.length > 2 ? [...head, `…+${v.length - 2} more`] : head
  }
  if (v && typeof v === 'object') {
    if (depth > 6) return '{…}'
    return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, k === 'authToken' ? '[never]' : redact(x, depth + 1)]))
  }
  return v
}

export function parseArgs(argv) {
  const out = { _: [] }
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i]
    if (a.startsWith('--')) {
      const k = a.slice(2)
      const next = argv[i + 1]
      if (next === undefined || next.startsWith('--')) out[k] = true
      else { out[k] = next; i++ }
    } else out._.push(a)
  }
  return out
}
