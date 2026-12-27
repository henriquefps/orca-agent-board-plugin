// The notifications' pure parts: push.js (the page) and push-sw.js (the service worker). node --test web
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import vm from 'node:vm'
import { CHILD_CHOICES, DEFAULT_PREFS, chatOfHash, keyBytes, prefsOf, pushState } from './push.js'

const DEFAULTS = { needsYou: true, finished: false, failed: true, apps: true, topLevel: true, bots: true, children: 'failed', onlyProfile: false, profile: '' }

test('prefs: defaults, and only booleans from what was saved', () => {
  assert.deepEqual(prefsOf(null), DEFAULTS)
  assert.deepEqual(prefsOf({ finished: true, failed: 'no', other: 1 }), { ...DEFAULTS, finished: true })
  assert.deepEqual(DEFAULT_PREFS, prefsOf(undefined))
})

test('prefs: which chats, children and the profile', () => {
  // Saved before "Which chats" existed: the defaults (top-level and bots on, children only when they fail).
  assert.deepEqual(prefsOf({ needsYou: false, finished: true, failed: true }), { ...DEFAULTS, needsYou: false, finished: true })
  assert.deepEqual(prefsOf({ topLevel: false, bots: false, onlyProfile: true, profile: 'p1', children: 'never' }),
    { ...DEFAULTS, topLevel: false, bots: false, onlyProfile: true, profile: 'p1', children: 'never' })
  for (const c of CHILD_CHOICES) assert.equal(prefsOf({ children: c }).children, c)
  for (const bad of ['sometimes', true, 1, null]) assert.equal(prefsOf({ children: bad }).children, 'failed', String(bad))
  assert.equal(prefsOf({ topLevel: 'no', onlyProfile: 1 }).topLevel, true)
  assert.equal(prefsOf({ onlyProfile: 1 }).onlyProfile, false)
  assert.equal(prefsOf({ profile: 7 }).profile, '')
  assert.equal(prefsOf({ profile: 'x'.repeat(500) }).profile.length, 200)
})

test('the VAPID key as bytes', () => {
  const k = keyBytes('BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8')
  assert.equal(k.length, 65)
  assert.equal(k[0], 4)
  assert.deepEqual([...keyBytes('-_8')], [0xfb, 0xff])
})

test('#chat=<id>', () => {
  assert.equal(chatOfHash('#chat=' + encodeURIComponent('Mac Mini|wt|s1')), 'Mac Mini|wt|s1')
  assert.equal(chatOfHash('#other'), null)
  assert.equal(chatOfHash(''), null)
  assert.equal(chatOfHash('#chat=%E0%A4%A'), null)
})

test('what Settings offers', () => {
  const ok = { serviceWorker: true, pushManager: true, notification: true, secure: true, permission: 'default' }
  assert.equal(pushState(ok), 'ok')
  assert.equal(pushState({ ...ok, permission: 'denied' }), 'blocked')
  assert.equal(pushState({ ...ok, pushManager: false }), 'unsupported')
  assert.equal(pushState({ ...ok, secure: false }), 'unsupported')
})

function sw() {
  const listeners = {}
  const ctx = { self: { addEventListener: (k, f) => { listeners[k] = f }, location: { origin: 'https://box' } }, URL }
  vm.runInNewContext(readFileSync(new URL('./push-sw.js', import.meta.url), 'utf8'), ctx)
  return { ctx, listeners }
}

test('service worker: tag per card, the chat address, skipped on an open chat', () => {
  const { ctx, listeners } = sw()
  assert.ok(listeners.push && listeners.notificationclick)
  const id = 'Mac Mini|wt|s1'
  const [title, opts] = ctx.notificationOf({ title: 'Fix it', body: 'needs you', id })
  assert.equal(title, 'Fix it')
  assert.equal(opts.tag, 'card:' + id)
  assert.equal(opts.data.id, id)
  assert.equal(opts.badge, '/icons/badge-96.png', 'our glyph in the status bar, not the bell')
  assert.equal(opts.icon, '/icons/icon-192.png')
  assert.equal(ctx.notificationOf({}).at(1).tag, 'agent-board')
  assert.equal(ctx.chatPath(id), '/#chat=Mac%20Mini%7Cwt%7Cs1')
  assert.equal(ctx.chatPath(''), '/')
  const win = (hash, visibilityState = 'visible') => ({ url: 'https://box/' + hash, visibilityState })
  assert.equal(ctx.onChat([win('#chat=' + encodeURIComponent(id))], id), true)
  assert.equal(ctx.onChat([win('#chat=' + encodeURIComponent(id), 'hidden')], id), false)
  assert.equal(ctx.onChat([win('')], id), false)
  assert.equal(ctx.onChat([win('#chat=x')], ''), false)
  // An Inbox row's note: its own tag stays the card's (it replaces the board's), a tap opens the chat, or the Inbox
  // tab when the chat does not open on the phone.
  const row = 'Mac Mini|s1'
  assert.equal(ctx.notificationOf({ id, inbox: row, chat: true }).at(1).data.tab, '')
  assert.equal(ctx.notificationOf({ id, inbox: row, chat: false }).at(1).data.tab, 'inbox')
  assert.equal(ctx.notificationOf({ id, inbox: row }).at(1).tag, 'card:' + id)
  assert.equal(ctx.chatPath(id, 'inbox'), '/#inbox')
  assert.equal(ctx.onChat([win('#inbox')], id), false)
})

test('service worker: a notice opens its https url, nothing else', async () => {
  const { ctx, listeners } = sw()
  assert.equal(ctx.safeUrl('https://github.com/o/r/pull/1'), 'https://github.com/o/r/pull/1')
  for (const bad of ['http://example.com/', 'javascript:alert(1)', 'data:text/html,x', 'file:///etc/passwd', '/relative', '', null, 42, 'https://' + 'a'.repeat(2050)])
    assert.equal(ctx.safeUrl(bad), '', String(bad))
  assert.equal(ctx.notificationOf({ title: 'Orca watch', body: 'shipped', url: 'https://github.com/o/r/pull/1' })[1].data.url, 'https://github.com/o/r/pull/1')
  assert.equal(ctx.notificationOf({ title: 'Orca watch', url: 'javascript:alert(1)' })[1].data.url, '')
  const opened = []
  ctx.self.clients = { openWindow: async (u) => { opened.push(u) }, matchAll: async () => [] }
  const click = (data) => { let p; listeners.notificationclick({ notification: { data, close() {} }, waitUntil: (x) => { p = x } }); return p }
  await click({ id: '', url: 'https://github.com/o/r/pull/1' })
  await click({ id: '', url: 'javascript:alert(1)' })
  assert.deepEqual(opened, ['https://github.com/o/r/pull/1', '/'])
})
