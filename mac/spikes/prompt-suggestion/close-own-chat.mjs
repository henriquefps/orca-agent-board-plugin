#!/usr/bin/env node
// Closes a throwaway chat the spike itself created (its tab, then its session), the way the Orca
// window does. `orca terminal close` does not take chat tabs. Never point this at a real chat.
//
//   node close-own-chat.mjs <worktreeId> <sessionId>                              # this computer
//   "/Applications/Orca.app/Contents/Helpers/Orca Agents.app/Contents/MacOS/Orca Agents" \
//       close-own-chat.mjs --environment Winboat <worktreeId> <sessionId>          # paired host
import { createRequire } from 'node:module'
import { homedir } from 'node:os'
import { join } from 'node:path'
import { call, parseArgs, readRuntimeMeta } from './lib.mjs'

const args = parseArgs(process.argv.slice(2))
const [worktreeId, rawSession] = args._
if (!worktreeId || !rawSession) {
  console.error('usage: close-own-chat.mjs [--environment <host>] <worktreeId> <sessionId>')
  process.exit(2)
}
const sessionId = rawSession.replace(/^orca_session_id:/, '')
const steps = [
  ['session.tabs.close', { worktree: `id:${worktreeId}`, tabId: `structured-agent-session-${sessionId}`, reason: 'user' }],
  ['agentSession.close', { sessionId }],
]

let send
if (args.environment) {
  const require = createRequire(import.meta.url)
  const OUT = '/Applications/Orca.app/Contents/Resources/app.asar.unpacked/out'
  require(join(OUT, 'shared/remote-runtime/host-store/runtime-environment-store-execution.js')).useInlineEnvironmentStoreForCli()
  const { resolveRemoteConnection } = require(join(OUT, 'cli/runtime/pairing/runtime-remote-pairing.js'))
  const { sendRemoteRuntimeRequestOnOwnSocket } = require(join(OUT, 'shared/remote-runtime/requests/remote-runtime-request-own-socket.js'))
  const connection = await resolveRemoteConnection(join(homedir(), 'Library', 'Application Support', 'orca'), null, args.environment)
  const caps = ['agent-session.structured.v1', 'agent-session.turn-item.v1', 'session-tabs.close-intent.v1']
  send = (m, p) => sendRemoteRuntimeRequestOnOwnSocket(connection, m, p, 30_000, undefined, undefined, undefined, caps)
} else {
  const meta = readRuntimeMeta()
  send = (m, p) => call(meta, m, p, 30_000)
}
for (const [method, params] of steps) {
  try {
    const r = await send(method, params)
    console.log(method, r.ok === false ? `refused: ${r.error?.code} ${r.error?.message}` : 'ok')
  } catch (e) {
    console.log(method, `failed: ${e.code ?? ''} ${e.message}`)
  }
}
process.exit(0)
