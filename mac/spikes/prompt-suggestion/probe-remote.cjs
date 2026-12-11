#!/usr/bin/env node
// Read-only probe for a chat on a PAIRED Orca host (e.g. Winboat), or for a local chat through
// any host this Mac is paired with. Runs inside Orca's own Electron as Node, because the paired
// transport is an end-to-end-encrypted WebSocket whose code (handshake, sealed frames, device
// credential) ships only inside Orca:
//
//   ELECTRON_RUN_AS_NODE=1 /Applications/Orca.app/Contents/MacOS/Orca probe-remote.cjs \
//       --environment Winboat <sessionId> [--seconds 60] [--no-suggestions] [--raw-sample]
//   ELECTRON_RUN_AS_NODE=1 /Applications/Orca.app/Contents/MacOS/Orca probe-remote.cjs \
//       --environment Winboat --status [--seconds 60]        # agentSession.subscribeStatus
//
// It reuses Orca's one-shot request function (sendRemoteRuntimeRequestOnOwnSocket) and hooks the
// response router so that every frame of the streaming reply is reported instead of only the first.
// That hook touches private, unversioned internals: expect it to break on Orca updates (see README).
// The device token stays inside Orca's modules; this script never prints it.
'use strict'
const path = require('node:path')
const os = require('node:os')

const OUT = '/Applications/Orca.app/Contents/Resources/app.asar.unpacked/out'
// The CLI reads the paired-host store in-process instead of in a worker thread; do the same.
require(path.join(OUT, 'shared/remote-runtime/host-store/runtime-environment-store-execution.js')).useInlineEnvironmentStoreForCli()
const { resolveRemoteConnection } = require(path.join(OUT, 'cli/runtime/pairing/runtime-remote-pairing.js'))
const { sendRemoteRuntimeRequestOnOwnSocket } = require(path.join(OUT, 'shared/remote-runtime/requests/remote-runtime-request-own-socket.js'))
const { RemoteRuntimeRequestResponseRouter } = require(path.join(OUT, 'shared/remote-runtime/requests/remote-runtime-request-response-router.js'))
const { parseRemoteRuntimeReplyText } = require(path.join(OUT, 'shared/remote-runtime/requests/remote-runtime-request-frames.js'))
const { isKeepaliveFrame } = require(path.join(OUT, 'shared/remote-runtime/rpc/runtime-rpc-envelope.js'))

function parseArgs(argv) {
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
function firstWords(s, words = 4) {
  if (typeof s !== 'string') return s
  const parts = s.trim().split(/\s+/)
  return parts.length <= words ? s : `${parts.slice(0, words).join(' ')} …[${s.length} chars]`
}
function redact(v, depth = 0) {
  if (typeof v === 'string') return v.length > 48 ? firstWords(v) : v
  if (Array.isArray(v)) {
    const head = v.slice(0, 2).map((x) => redact(x, depth + 1))
    return v.length > 2 ? [...head, `…+${v.length - 2} more`] : head
  }
  if (v && typeof v === 'object') {
    if (depth > 6) return '{…}'
    return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, /token/i.test(k) ? '[never]' : redact(x, depth + 1)]))
  }
  return v
}

const args = parseArgs(process.argv.slice(2))
const env = args.environment
const seconds = Number(args.seconds ?? 60)
const sessionId = args._[0]?.replace(/^orca_session_id:/, '')
if (!env || (!sessionId && !args.status)) {
  console.error('usage: probe-remote.cjs --environment <name|id> (<sessionId> | --status) [--seconds 60] [--no-suggestions] [--raw-sample]')
  process.exit(2)
}
// A paired caller has a clientKind, so the host gates agentSession.* on declared client capabilities.
// These are the ones the stream needs; the probe reads frames generically, so claiming them is safe here.
const CLIENT_CAPABILITIES = [
  'agent-session.structured.v1',
  'agent-session.turn-item.v1',
  'agent-session.current-requests.v1',
  'agent-session.queued-image-cards.v1',
]
const method = args.status ? 'agentSession.subscribeStatus' : 'agentSession.subscribe'
const params = args.status ? {} : { sessionId, ...(args['no-suggestions'] ? {} : { capabilities: { promptSuggestions: 1 } }) }

// Stream hook: frames of the streaming reply go to onStreamFrame and never settle the request.
let onStreamFrame = null
const origHandleRpcFrame = RemoteRuntimeRequestResponseRouter.prototype.handleRpcFrame
RemoteRuntimeRequestResponseRouter.prototype.handleRpcFrame = function (plaintext) {
  if (!onStreamFrame || this.awaitingStatus) return origHandleRpcFrame.call(this, plaintext)
  let raw
  try { raw = parseRemoteRuntimeReplyText(plaintext) } catch { return origHandleRpcFrame.call(this, plaintext) }
  if (isKeepaliveFrame(raw)) { this.options.refreshTimeout(); onStreamFrame(null, 0); return }
  this.options.refreshTimeout()
  onStreamFrame(raw, Buffer.byteLength(plaintext))
}

const t0 = Date.now()
const cpu0 = process.cpuUsage()
const stats = { frames: 0, bytes: 0, keepalives: 0, byKind: {}, suggestions: [] }
const seen = new Set()
onStreamFrame = (frame, size) => {
  if (!frame) { stats.keepalives++; return }
  stats.frames++
  stats.bytes += size
  const t = ((Date.now() - t0) / 1000).toFixed(2)
  if (frame.ok === false) { console.log(`[${t}s] error`, JSON.stringify(redact(frame.error))); return }
  const r = frame.result ?? {}
  const kind = `${r.type ?? '?'}${'promptSuggestion' in r ? '+promptSuggestion' : ''}${r.contextUsage ? '+contextUsage' : ''}${r.activity !== undefined ? '+activity' : ''}${frame.staged || r.staged ? '+staged' : ''}`
  stats.byKind[kind] = (stats.byKind[kind] ?? 0) + 1
  if ('promptSuggestion' in r) {
    const s = r.promptSuggestion
    stats.suggestions.push(s ? { at: t, id: s.id, text: firstWords(s.text) } : { at: t, cleared: true })
    console.log(`[${t}s] promptSuggestion ${s ? `id=${s.id} text="${firstWords(s.text)}"` : 'null (cleared / none)'}`)
  } else {
    const n = r.batch?.items?.length ?? r.page?.items?.length ?? r.sessions?.length
    console.log(`[${t}s] ${kind} ${size}B${n !== undefined ? ` n=${n}` : ''}`)
  }
  if (args['raw-sample'] && !seen.has(kind)) {
    seen.add(kind)
    console.log(JSON.stringify(redact({ envelopeKeys: Object.keys(frame), ok: frame.ok, streaming: frame.streaming, result: r, _meta: frame._meta }), null, 2))
  }
}

async function main() {
  const userData = path.join(os.homedir(), 'Library', 'Application Support', 'orca')
  const connection = await resolveRemoteConnection(userData, null, env)
  console.log(`${method} on ${env} for ${seconds}s ${sessionId ? `session=${sessionId} promptSuggestions=${params.capabilities ? 1 : 0}` : ''}`)
  const ac = new AbortController()
  setTimeout(() => ac.abort(new Error('probe time is up')), seconds * 1000)
  try {
    await sendRemoteRuntimeRequestOnOwnSocket(connection, method, params, 20_000, undefined, undefined, ac.signal, CLIENT_CAPABILITIES, undefined, undefined, undefined, undefined, (seconds + 30) * 1000)
  } catch (e) {
    if (!ac.signal.aborted) console.log(`request ended: ${e.code ?? ''} ${e.message}`)
  }
  const secs = (Date.now() - t0) / 1000
  const cpu = process.cpuUsage(cpu0)
  console.log('\n--- summary ---')
  console.log(JSON.stringify({
    seconds: Number(secs.toFixed(1)), frames: stats.frames, framesPerSecond: Number((stats.frames / secs).toFixed(2)),
    bytes: stats.bytes, keepalives: stats.keepalives, byKind: stats.byKind, suggestions: stats.suggestions,
    probeCpuMs: Math.round((cpu.user + cpu.system) / 1000),
  }, null, 2))
  process.exit(0)
}
main().catch((e) => { console.error(`failed: ${e.code ?? ''} ${e.message}`); process.exit(1) })
