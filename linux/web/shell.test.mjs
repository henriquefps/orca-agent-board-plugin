// The Android app's detection and its update offer: shell.js. node --test linux/web
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { checkShell, isNewer, shell, shellApp, shellOf } from './shell.js'
import { answerLost, pushIsOn, refreshPush } from './push.js'

const plugin = (o = {}) => ({ status: async () => ({ on: true, blocked: false, reason: '', ...o }) })
const win = (p) => ({ Capacitor: { isNativePlatform: () => true, Plugins: p ? { OrcaShell: p } : {} } })

test('the app is there only with its plugin', () => {
  const p = plugin()
  assert.equal(shellOf(win(p)), p)
  assert.equal(shellOf(undefined), null)
  assert.equal(shellOf({}), null)
  assert.equal(shellOf(win(null)), null, 'another Capacitor app')
  assert.equal(shellOf({ Capacitor: { isNativePlatform: () => false, Plugins: { OrcaShell: p } } }), null)
  assert.equal(shell(), null, 'no window here')
})

test('only a newer app is offered, never to a debug build', () => {
  const app = { versionCode: 7, debug: false }
  assert.equal(isNewer(app, { versionCode: 8 }), true)
  assert.equal(isNewer(app, { versionCode: 7 }), false)
  assert.equal(isNewer(app, null), false)
  assert.equal(isNewer(app, { versionCode: '8' }), false)
  assert.equal(isNewer(null, { versionCode: 8 }), false)
  assert.equal(isNewer({ ...app, debug: true }, { versionCode: 8 }), false)
})

test('inside the app, notifications are the app\'s own', async () => {
  globalThis.window = win(plugin())
  try {
    assert.equal(await pushIsOn(), true)
    globalThis.window = win(plugin({ on: false, blocked: true }))
    assert.equal(await pushIsOn(), false)
    globalThis.window = win(plugin({ on: false, reason: 'no Firebase' }))
    assert.equal(await pushIsOn(), null)
  } finally { delete globalThis.window }
})

test('the app hears whether the live notification is on, and says when the computer forgot the phone', async () => {
  const kept = new Map(), sent = []
  globalThis.localStorage = { getItem: (k) => kept.get(k) ?? null, setItem: (k, v) => kept.set(k, v) }
  globalThis.window = win(plugin({ on: false, lost: true }))
  Object.assign(window.Capacitor.Plugins.OrcaShell, {
    setPrefs: async (m) => { sent.push(m); return { on: false, lost: true } },
    enable: async (m) => { sent.push(m); return { on: true, lost: false } },
    disable: async () => ({ on: false, lost: false }),
  })
  globalThis.fetch = async () => ({ ok: false })
  try {
    await checkShell()
    await refreshPush()
    assert.equal(sent[0].live, true, 'on until it is turned off')
    assert.equal(shellApp().lost, true)
    kept.set('ab.live', 'false')
    await answerLost(true)
    assert.equal(sent[1].live, false)
    assert.equal(shellApp().lost, false)
  } finally { delete globalThis.window; delete globalThis.localStorage }
})
