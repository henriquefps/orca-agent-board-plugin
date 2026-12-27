// Notifications on the phone (docs/phone.md, "Notifications"): Settings › Notifications subscribes this browser with
// Web Push and sends the subscription and what it wants to the engine (`/push/…`, `Push.swift`), which
// pushes a card's state change. The service worker shows it (`push-sw.js`); a tap opens `#chat=<card id>`.
// Kept per phone: what to notify and from which chats (`ab.push`), with the profile the board shows; the engine
// applies them (Core's `PushPrefs`). Inside the Android app (shell.js) the app has them instead: no subscription here,
// the same screen and prefs, over its plugin.
import { shell, shellIs } from './shell.js'
import { silenceText } from './silence.js'

export const DEFAULT_PREFS = {
  needsYou: true, finished: false, failed: true, apps: true,
  topLevel: true, bots: true, children: 'failed', onlyProfile: false, profile: '',
}
/** What a child workspace notifies: only when it fails, like the others, or never. */
export const CHILD_CHOICES = ['failed', 'all', 'never']

/** What this phone wants notified, from what it saved (missing or odd keys take the defaults). */
export function prefsOf(saved) {
  const p = { ...DEFAULT_PREFS }
  for (const [k, v] of Object.entries(DEFAULT_PREFS)) if (typeof v === 'boolean' && typeof saved?.[k] === 'boolean') p[k] = saved[k]
  if (CHILD_CHOICES.includes(saved?.children)) p.children = saved.children
  if (typeof saved?.profile === 'string') p.profile = saved.profile.slice(0, 200)
  return p
}

/** The VAPID key (base64url) as `applicationServerKey` wants it. */
export function keyBytes(b64url) {
  const s = String(b64url).replace(/-/g, '+').replace(/_/g, '/')
  const bin = atob(s + '='.repeat((4 - s.length % 4) % 4))
  return Uint8Array.from(bin, (c) => c.charCodeAt(0))
}

/** `#chat=<id>` → the card id, or null. */
export function chatOfHash(hash) {
  const m = String(hash || '').match(/^#chat=(.+)$/)
  if (!m) return null
  try { return decodeURIComponent(m[1]) } catch { return null }
}

/** What Settings can offer here: 'unsupported', 'blocked' or 'ok'. */
export function pushState(env) {
  if (!env.serviceWorker || !env.pushManager || !env.notification || !env.secure) return 'unsupported'
  return env.permission === 'denied' ? 'blocked' : 'ok'
}

// MARK: The browser's side

const KEY = 'ab.push'
/** The Android app's live notification: on unless it was turned off on this phone. */
const LIVE = 'ab.live'
const savedLive = () => localStorage.getItem(LIVE) !== 'false'
const savedPrefs = () => { try { return prefsOf(JSON.parse(localStorage.getItem(KEY))) } catch { return prefsOf(null) } }

/** Tells the app what to notify; it says whether the computer still knows this phone. */
const toApp = async (prefs) => shellIs(await shell().setPrefs({ prefs, live: savedLive() }))

/** The board's banner when the computer forgot this phone: notifications on again, or off for good. */
export async function answerLost(on) { shellIs(on ? await shell().enable({ prefs: savedPrefs(), live: savedLive() }) : await shell().disable()) }

/** Saves `p` and, when this phone is subscribed, sends it to the engine. */
async function savePrefs(p) {
  localStorage.setItem(KEY, JSON.stringify(p))
  if (shell()) { await toApp(p); return }
  if (pushState(env()) !== 'ok' || Notification.permission !== 'granted') return
  const { sub } = await current().catch(() => ({}))
  if (sub) await post('/push/subscribe', { subscription: sub.toJSON(), prefs: p })
}

/** The board's profile changed (or arrived): "Only the current profile's projects" follows it. */
export function syncPushProfile(id) {
  if (typeof id !== 'string') return
  const p = savedPrefs()
  if (p.profile === id) return
  p.profile = id
  savePrefs(p).catch(() => {})
}

function env() {
  return {
    serviceWorker: 'serviceWorker' in navigator, pushManager: 'PushManager' in window, notification: 'Notification' in window,
    secure: window.isSecureContext, permission: 'Notification' in window ? Notification.permission : 'default',
  }
}

async function post(path, body) {
  const r = await fetch(path, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) })
  const j = await r.json().catch(() => ({}))
  if (!r.ok) throw new Error(j.error || `HTTP ${r.status}`)
  return j
}

async function current() {
  const reg = await navigator.serviceWorker.ready
  return { reg, sub: await reg.pushManager.getSubscription() }
}

/** Subscribes (asking the permission) and tells the engine; a subscription made for another key is replaced. */
async function subscribe() {
  if (await Notification.requestPermission() !== 'granted') return false
  const r = await fetch('/push/key')
  const { publicKey, error } = await r.json()
  if (!publicKey) throw new Error(error || `HTTP ${r.status}`)
  const { reg, sub: old } = await current()
  let sub = old
  const key = keyBytes(publicKey)
  const same = (a, b) => a && a.byteLength === b.length && new Uint8Array(a).every((x, i) => x === b[i])
  if (sub && !same(sub.options?.applicationServerKey, key)) { await sub.unsubscribe(); sub = null }
  sub = sub || await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key })
  await post('/push/subscribe', { subscription: sub.toJSON(), prefs: savedPrefs() })
  return true
}

async function unsubscribe() {
  const { sub } = await current()
  if (!sub) return
  await post('/push/unsubscribe', { endpoint: sub.endpoint }).catch(() => {})
  await sub.unsubscribe()
}

/** How this phone gets notifications: Web Push in a browser, the app's own inside the Android app. `state()`: `kind`
 *  ('unsupported', 'blocked' or 'ok'), `on`, and `reason`, why this build of the app has none. */
const web = {
  async state() {
    const kind = pushState(env())
    const sub = kind === 'unsupported' ? null : (await current().catch(() => ({}))).sub
    return { kind, on: !!sub && env().permission === 'granted' }
  },
  /** Turns them on (false: the phone refused) or off. */
  async set(on) { if (on) return subscribe(); await unsubscribe(); return true },
  async test() {
    const { sub } = await current()
    return sub && post('/push/test', { endpoint: sub.endpoint })
  },
}
const app = {
  async state() {
    const s = await shell().status()
    return { kind: s.reason ? 'unsupported' : s.blocked ? 'blocked' : 'ok', on: s.on, reason: s.reason, lost: s.lost }
  },
  async set(on) {
    const s = await (on ? shell().enable({ prefs: savedPrefs(), live: savedLive() }) : shell().disable())
    shellIs(s)
    return s.on === on
  },
  test: () => shell().test(),
}
const way = () => shell() ? app : web

/** Notifications on this phone now: true, false, or null where they can't be had (Settings' list value). */
export async function pushIsOn() {
  const s = await way().state().catch(() => ({ kind: 'unsupported' }))
  return s.kind === 'unsupported' ? null : s.on
}

/** Settings › Notifications, added to the screen's `box`. `ui` is the page's `t`, `toast`, `row`, `group` and `note`. */
export function pushScreen(box, ui) {
  const { t, toast, row, group, note, S } = ui
  const sec = document.createElement('div')
  sec.className = 'push-settings'
  box.append(sec)

  async function draw() {
    const { kind: state, on, reason, lost } = await way().state()
    const p = savedPrefs()
    const kinds = [
      ['needsYou', t('Needs you'), t('A permission or a question waits for you.')],
      ['finished', t('Finished'), t('A chat finished with a message you have not read.')],
      ['failed', t('Failed'), t('A chat failed or was interrupted.')],
      ['apps', t('Bot apps'), t("What a bot tells you from its app. Each app's menu mutes its own.")],
    ]
    if (state === 'unsupported') { sec.innerHTML = note(reason || t('This browser cannot show notifications from the board. Open it as the installed app in Chrome.'), true); return }
    sec.innerHTML = group(row(t('Notifications on this phone'), { on, sub: t('The computer sends them while Orca Agents runs there.'), data: { push: 'on' }, disabled: state === 'blocked' }),
      state === 'blocked' ? { note: t('Notifications are blocked for Orca Agents. Allow them in Android Settings › Apps › Orca Agents › Notifications, then turn them on here.'), warn: true }
        : lost ? { note: t('The computer no longer knows this phone, so it sends no notifications here.'), warn: true }
        : { note: on ? '' : t('Turning it on asks Android for the permission once. Off, the computer stops sending to this phone.') }) +
      (on ? group(kinds.map(([k, label, s]) => row(label, { on: p[k], sub: s, data: { 'push-kind': k } })), { title: t('Notify me when'), note: t('A card notifies once when it enters one of these states; a tap opens its chat.') }) +
        group([
          row(t('Workspaces without a parent'), { on: p.topLevel, sub: t('Main checkouts and top-level workspaces.'), data: { 'push-kind': 'topLevel' } }),
          row(t('Bots'), { on: p.bots, sub: t('The bots\' cards on the board.'), data: { 'push-kind': 'bots' } }),
          row(t('Only the current profile\'s projects'), { on: p.onlyProfile, data: { 'push-kind': 'onlyProfile' },
            sub: t('The profile the board shows on this phone: %@.', S?.profiles?.activeName || t('All')) }),
        ], { title: t('Which chats') }) +
        group([
          row(t('Only when they fail'), { checked: p.children === 'failed', act: 'push-child', data: { 'push-child': 'failed' }, sub: t('A worker or subagent failed or was interrupted.') }),
          row(t('Like the others'), { checked: p.children === 'all', act: 'push-child', data: { 'push-child': 'all' }, sub: t('The kinds chosen under Notify me when.') }),
          row(t('Never'), { checked: p.children === 'never', act: 'push-child', data: { 'push-child': 'never' } }),
        ], { title: t('Child workspaces'), note: t('Workspaces with a parent recorded: the workers and subagents a chat starts.') }) +
        (lost !== undefined ? group([ // the Android app, from the version that has them
          row(t('Live notification'), { on: savedLive(), sub: t('How many agents work and wait on you, also in the status bar.'), data: { push: 'live' } }),
          row(t('Bubbles'), { sub: t('Let a conversation open over any app. Android asks which ones.'), data: { push: 'bubbles' }, act: 'push-bubbles', link: true }),
        ], { title: t('Android app') }) : '') +
        group(row(t('Send test notification'), { sub: t('Sends one through the push service now.'), data: { push: 'test' }, act: 'push-test', link: true })) : '')
  }

  sec.addEventListener('click', async (e) => {
    const b = e.target.closest('[data-push], [data-push-kind], [data-push-child]')
    if (!b || b.disabled) return
    b.disabled = true
    try {
      if (b.dataset.pushKind || b.dataset.pushChild) {
        const p = savedPrefs()
        if (b.dataset.pushKind) p[b.dataset.pushKind] = !p[b.dataset.pushKind]
        else p.children = prefsOf({ children: b.dataset.pushChild }).children
        await savePrefs(p)
      } else if (b.dataset.push === 'on') {
        const { on } = await way().state()
        if (!await way().set(!on)) toast(t('Notifications are blocked for Orca Agents. Allow them in Android Settings › Apps › Orca Agents › Notifications, then turn them on here.'), 'danger', 6)
      } else if (b.dataset.push === 'live') {
        localStorage.setItem(LIVE, String(!savedLive()))
        await toApp(savedPrefs())
      } else if (b.dataset.push === 'bubbles') {
        await shell().bubbles()
      } else if (b.dataset.push === 'test') {
        const quiet = silenceText(), r = quiet ? null : await way().test()
        if (quiet) toast(quiet, 'info', 4)
        else toast(r?.ok ? t('Sent. It shows in a few seconds.') : t('The push service did not take it (%@).', String(r?.status ?? '-')), r?.ok ? 'success' : 'danger', 4)
      }
    } catch (err) {
      toast(t('Notifications: %@', err.message), 'danger', 5)
    }
    await draw()
  })
  draw()
}

/** Keeps the engine's copy current when the app starts (its file may be new, or the prefs changed elsewhere). */
export async function refreshPush() {
  if (shell()) { await toApp(savedPrefs()).catch(() => {}); return }
  if (pushState(env()) !== 'ok' || Notification.permission !== 'granted') return
  const { sub } = await current().catch(() => ({}))
  if (sub) post('/push/subscribe', { subscription: sub.toJSON(), prefs: savedPrefs() }).catch(() => {})
}

/** A tap on a notification while the app is open: the service worker asks for the card's chat, or the Inbox tab. */
export function listenForOpen() {
  navigator.serviceWorker?.addEventListener('message', (e) => {
    const inbox = e.data?.type === 'open-inbox'
    if (!inbox && (e.data?.type !== 'open-chat' || !e.data.id)) return
    const hash = inbox ? '#inbox' : '#chat=' + encodeURIComponent(e.data.id)
    if (location.hash === hash) dispatchEvent(new HashChangeEvent('hashchange'))
    else location.hash = hash
  })
}
