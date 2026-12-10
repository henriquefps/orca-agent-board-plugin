// The local runtime socket client against a fake runtime on a private temp socket.
import { assert, test } from 'orca/testing'
import { mkdirSync, mkdtempSync, writeFileSync } from 'node:fs'
import { createServer } from 'node:net'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { localRevealer, splitPaneKey } from './reveal.ts'

test('splitPaneKey splits at the first colon only', () => {
  assert.deepEqual(splitPaneKey('structured-agent-session-abc:leaf-1'), { tabId: 'structured-agent-session-abc', leafId: 'leaf-1' })
  assert.equal(splitPaneKey(null), null)
  assert.equal(splitPaneKey('nocolon'), null)
  assert.equal(splitPaneKey('tab:'), null)
})

function fakeRuntime(reply: (req: Record<string, unknown>) => Record<string, unknown>) {
  const home = mkdtempSync(join(tmpdir(), 'ab-reveal-'))
  const dir = process.platform === 'darwin' ? join(home, 'Library', 'Application Support', 'orca') : process.platform === 'win32' ? join(home, 'AppData', 'Roaming', 'orca') : join(home, '.config', 'orca')
  mkdirSync(dir, { recursive: true, mode: 0o700 })
  const sock = join(home, 's.sock')
  const seen: Record<string, unknown>[] = []
  const server = createServer((c) => {
    c.on('data', (d) => {
      const req = JSON.parse(String(d).trim()) as Record<string, unknown>
      seen.push(req)
      c.write(`${JSON.stringify({ id: req.id, ...reply(req) })}\n`)
    })
  })
  const endpoint = process.platform === 'win32' ? `\\\\.\\pipe\\ab-reveal-${process.pid}` : sock
  writeFileSync(join(dir, 'orca-runtime.json'), JSON.stringify({ runtimeId: 'rt-1', authToken: 'tok', transports: [{ kind: process.platform === 'win32' ? 'named-pipe' : 'unix', endpoint }] }))
  return new Promise<{ env: NodeJS.ProcessEnv; seen: Record<string, unknown>[]; close: () => void }>((resolve) =>
    server.listen(endpoint, () => resolve({ env: { HOME: home, USERPROFILE: home, APPDATA: join(home, 'AppData', 'Roaming') }, seen, close: () => server.close() }))
  )
}

const P = { worktreeId: 'wt', tabId: 'tab', leafId: 'leaf', executionHostId: 'runtime:e1' }

test('sends terminal.reveal with the token and reads navigated and the runtime id', async () => {
  const rt = await fakeRuntime(() => ({ ok: true, result: { reveal: { navigated: true } }, _meta: { runtimeId: 'rt-1' } }))
  const r = await localRevealer(rt.env)(P)
  rt.close()
  assert.deepEqual(r, { ok: true, navigated: true, runtimeId: 'rt-1' })
  assert.equal(rt.seen[0]?.method, 'terminal.reveal')
  assert.equal(rt.seen[0]?.authToken, 'tok')
  assert.deepEqual(rt.seen[0]?.params, P)
})

test('a refusal, another runtime and a missing runtime are failures', async () => {
  const refuse = await fakeRuntime(() => ({ ok: false, error: { message: 'terminal.reveal is available only to callers on this machine' } }))
  const a = await localRevealer(refuse.env)(P)
  refuse.close()
  assert.equal(a.ok, false)
  assert.match(a.ok ? '' : a.error, /only to callers on this machine/)

  const other = await fakeRuntime(() => ({ ok: true, result: { reveal: { navigated: true } }, _meta: { runtimeId: 'rt-2' } }))
  const b = await localRevealer(other.env)(P)
  other.close()
  assert.equal(b.ok, false)

  const c = await localRevealer({ HOME: mkdtempSync(join(tmpdir(), 'ab-none-')), USERPROFILE: tmpdir() })(P)
  assert.equal(c.ok, false)
})
