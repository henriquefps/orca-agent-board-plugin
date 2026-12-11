#!/usr/bin/env node
// Read-only probe: opens agentSession.subscribe on THIS computer's Orca runtime for one chat and
// reports what arrives, with every message text cut to its first words.
//
// Orca 1.4.305: the local unix socket serves unary RPCs only, so this ends at once with
// `method_not_supported` ("Method agentSession.subscribe requires a streaming transport"). Streams are
// served only to the Orca window (IPC) and to paired clients (E2EE WebSocket); see probe-remote.cjs.
// The frame handling below is what a streaming local transport would need, if Orca adds one.
//
//   node probe-local.mjs <orca_session_id:...|sessionId> [--seconds 60] [--no-suggestions]
//                        [--raw-sample] [--json-out frames.jsonl]
//
// --no-suggestions  subscribe without capabilities.promptSuggestions (control run: no interest)
// --raw-sample      print the first frame of each kind, redacted, in full
// --json-out        append one redacted line per frame (for later analysis)
//
// It never sends anything to the chat. Subscribing WITH the capability counts as a suggestion
// reader: for Claude it unpauses Claude Code's own suggestion; for Codex it may start one
// `thread/sample` model call for the last completed turn. See README.md.
import { appendFileSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import { openRequest, parseArgs, readRuntimeMeta, redact, firstWords } from './lib.mjs'

const args = parseArgs(process.argv.slice(2))
const raw = args._[0]
if (!raw) {
  console.error('usage: node probe-local.mjs <orca_session_id:...> [--seconds 60] [--no-suggestions] [--raw-sample] [--json-out f]')
  process.exit(2)
}
const sessionId = raw.replace(/^orca_session_id:/, '')
const seconds = Number(args.seconds ?? 60)
const meta = readRuntimeMeta()

const params = { sessionId, ...(args['no-suggestions'] ? {} : { capabilities: { promptSuggestions: 1 } }) }
const t0 = Date.now()
const cpu0 = process.cpuUsage()
const orcaCpu0 = orcaCpuSeconds(meta.pid)
const stats = { frames: 0, bytes: 0, keepalives: 0, byKind: {}, suggestions: [] }
const seenKinds = new Set()

console.log(`subscribing to ${sessionId} for ${seconds}s, promptSuggestions=${params.capabilities ? 1 : 0}`)
const req = openRequest(meta, 'agentSession.subscribe', params, {
  onKeepalive: () => { stats.keepalives++ },
  onFrame: (frame, size) => {
    stats.frames++
    stats.bytes += size
    const t = ((Date.now() - t0) / 1000).toFixed(2)
    if (frame.ok === false) {
      console.log(`[${t}s] error`, JSON.stringify(redact(frame.error)))
      return
    }
    const r = frame.result ?? {}
    const kind = `${r.type ?? '?'}${'promptSuggestion' in r ? '+promptSuggestion' : ''}${r.contextUsage ? '+contextUsage' : ''}${r.activity !== undefined ? '+activity' : ''}`
    stats.byKind[kind] = (stats.byKind[kind] ?? 0) + 1
    if ('promptSuggestion' in r) {
      const s = r.promptSuggestion
      stats.suggestions.push(s ? { at: t, id: s.id, text: firstWords(s.text) } : { at: t, cleared: true })
      console.log(`[${t}s] promptSuggestion ${s ? `id=${s.id} text="${firstWords(s.text)}"` : 'null (cleared / none)'}`)
    } else {
      const items = r.batch?.items?.length ?? r.page?.items?.length
      console.log(`[${t}s] ${kind} ${size}B${items !== undefined ? ` items=${items}` : ''}`)
    }
    if (args['raw-sample'] && !seenKinds.has(kind)) {
      seenKinds.add(kind)
      console.log(JSON.stringify(redact({ envelopeKeys: Object.keys(frame), id: '[request id]', ok: frame.ok, result: r, _meta: frame._meta }), null, 2))
    }
    if (args['json-out']) appendFileSync(args['json-out'], `${JSON.stringify({ t: Number(t), size, result: redact(r) })}\n`)
  },
  onClose: () => console.log('stream closed by runtime'),
})

const finish = () => {
  req.close()
  const secs = (Date.now() - t0) / 1000
  const cpu = process.cpuUsage(cpu0)
  const orcaCpu1 = orcaCpuSeconds(meta.pid)
  console.log('\n--- summary ---')
  console.log(JSON.stringify({
    seconds: Number(secs.toFixed(1)),
    frames: stats.frames,
    framesPerSecond: Number((stats.frames / secs).toFixed(2)),
    bytes: stats.bytes,
    keepalives: stats.keepalives,
    byKind: stats.byKind,
    suggestions: stats.suggestions,
    probeCpuMs: Math.round((cpu.user + cpu.system) / 1000),
    orcaMainCpuSecondsDuringRun: orcaCpu0 !== null && orcaCpu1 !== null ? Number((orcaCpu1 - orcaCpu0).toFixed(2)) : null,
  }, null, 2))
  setTimeout(() => process.exit(0), 200)
}
setTimeout(finish, seconds * 1000)
process.on('SIGINT', finish)

/** Total CPU seconds used so far by Orca's main process (whole app, not just this stream). */
function orcaCpuSeconds(pid) {
  if (!pid || process.platform === 'win32') return null
  try {
    const out = execFileSync('ps', ['-o', 'time=', '-p', String(pid)], { encoding: 'utf8' }).trim()
    const parts = out.split(/[:-]/).map(Number)
    return parts.reduce((acc, n) => acc * 60 + n, 0)
  } catch { return null }
}
