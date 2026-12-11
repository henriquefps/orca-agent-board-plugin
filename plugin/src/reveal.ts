// Showing an agent's tab in THIS computer's Orca window, also when the agent lives on a paired Orca
// server: Orca's local runtime has an RPC `terminal.reveal` (not a CLI command) that the CLI itself
// uses as a fallback. The worker talks to the local runtime's socket directly (node:net): one JSON
// line out, one back. That is simpler and sturdier than spawning Orca with ELECTRON_RUN_AS_NODE and
// loading the CLI's internal RuntimeClient from the app bundle, whose paths change between releases.
// The runtime refuses this RPC to anything but a local caller; the socket is the local caller.
import { randomUUID } from 'node:crypto'
import { readFile, stat } from 'node:fs/promises'
import { createConnection } from 'node:net'
import { join } from 'node:path'
import { orcaUserDataDir } from './cli.ts'

export type RevealParams = {
  /** The worktree id on the host that owns it (`worktree ps` `worktreeId`). */
  worktreeId: string
  /** The part of the pane key before `:`. */
  tabId: string
  /** The part of the pane key after `:`. */
  leafId: string
  /** `runtime:<environment id>` for a paired server; `local` for this computer. */
  executionHostId: string
}

export type RevealAnswer =
  | { ok: true; navigated: boolean; runtimeId: string | null }
  | { ok: false; error: string }

export type Revealer = (params: RevealParams) => Promise<RevealAnswer>

/** `<tabId>:<leafId>` → its parts, null when it is not that shape. */
export function splitPaneKey(paneKey: string | null | undefined): { tabId: string; leafId: string } | null {
  if (!paneKey) return null
  const i = paneKey.indexOf(':')
  if (i <= 0 || i === paneKey.length - 1) return null
  return { tabId: paneKey.slice(0, i), leafId: paneKey.slice(i + 1) }
}

type RuntimeMeta = { runtimeId: string; endpoint: string; authToken: string }

async function readMeta(dir: string): Promise<RuntimeMeta> {
  let raw: unknown
  try {
    raw = JSON.parse(await readFile(join(dir, 'orca-runtime.json'), 'utf8'))
  } catch {
    throw new Error('Orca is not running on this computer')
  }
  const m = (raw ?? {}) as { runtimeId?: unknown; authToken?: unknown; transports?: { kind?: unknown; endpoint?: unknown }[] }
  const t = (m.transports ?? []).find((x) => (x.kind === 'unix' || x.kind === 'named-pipe') && typeof x.endpoint === 'string')
  if (typeof m.runtimeId !== 'string' || typeof m.authToken !== 'string' || !t) throw new Error('Orca gave no local socket')
  return { runtimeId: m.runtimeId, endpoint: t.endpoint as string, authToken: m.authToken }
}

/** The socket must sit in a folder only this user can write to: the token is never sent to a planted listener. */
async function assertPrivate(endpoint: string): Promise<void> {
  if (process.platform === 'win32' || typeof process.getuid !== 'function') return
  const dir = endpoint.slice(0, endpoint.lastIndexOf('/')) || '/'
  const st = await stat(dir)
  if (st.uid !== process.getuid() || (st.mode & 0o022) !== 0) throw new Error('the Orca socket folder is not private to this user')
}

/** One request to the local runtime; resolves with the reply frame. The token is never logged. */
function call(meta: RuntimeMeta, method: string, params: unknown, timeoutMs: number): Promise<Record<string, unknown>> {
  return new Promise((resolve, reject) => {
    const id = randomUUID()
    const socket = createConnection(meta.endpoint)
    let buf = ''
    let done = false
    const end = (err: Error | null, v?: Record<string, unknown>): void => {
      if (done) return
      done = true
      clearTimeout(timer)
      socket.destroy()
      if (err) reject(err)
      else resolve(v ?? {})
    }
    const timer = setTimeout(() => end(new Error('Orca did not answer in time')), timeoutMs)
    socket.setEncoding('utf8')
    socket.on('error', () => end(new Error('could not connect to Orca on this computer')))
    socket.on('close', () => end(new Error('Orca closed the connection')))
    socket.on('connect', () => socket.write(`${JSON.stringify({ id, authToken: meta.authToken, method, params })}\n`))
    socket.on('data', (chunk: string) => {
      buf += chunk
      let nl: number
      while ((nl = buf.indexOf('\n')) !== -1) {
        const line = buf.slice(0, nl).trim()
        buf = buf.slice(nl + 1)
        if (!line) continue
        let frame: Record<string, unknown>
        try {
          frame = JSON.parse(line) as Record<string, unknown>
        } catch {
          return end(new Error('Orca sent an unreadable reply'))
        }
        if ('_keepalive' in frame) {
          timer.refresh()
          continue
        }
        if (frame.id !== id) return end(new Error('Orca sent a reply for another request'))
        return end(null, frame)
      }
    })
  })
}

/** `terminal.reveal` on this computer's own runtime. Success means `navigated: true` from that runtime. */
export function localRevealer(env: NodeJS.ProcessEnv = process.env, platform: NodeJS.Platform = process.platform): Revealer {
  return async (params) => {
    try {
      const meta = await readMeta(orcaUserDataDir(env, platform))
      await assertPrivate(meta.endpoint)
      const frame = await call(meta, 'terminal.reveal', params, 15_000)
      const runtimeId = ((frame._meta as { runtimeId?: unknown } | undefined)?.runtimeId as string | undefined) ?? null
      if (runtimeId && runtimeId !== meta.runtimeId) return { ok: false, error: 'Orca restarted while the request was in flight' }
      if (frame.ok === false) {
        const e = frame.error as { message?: unknown } | undefined
        return { ok: false, error: typeof e?.message === 'string' ? e.message.slice(0, 200) : 'Orca refused to show it' }
      }
      const reveal = ((frame.result as { reveal?: { navigated?: unknown } } | undefined)?.reveal) ?? {}
      return { ok: true, navigated: reveal.navigated === true, runtimeId }
    } catch (e) {
      return { ok: false, error: (e as Error).message }
    }
  }
}
