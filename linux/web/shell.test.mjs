// The Android app's detection and its update offer: shell.js. node --test linux/web
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { isNewer, shell, shellOf } from './shell.js'
import { pushIsOn } from './push.js'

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
