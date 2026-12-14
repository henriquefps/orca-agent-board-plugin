// Notifications on the phone (docs/phone.md, "Notifications"): Settings › Notifications subscribes this browser with
// Web Push and sends the subscription and what it wants to the engine (`/push/…`, linux/engine `Push.swift`), which
// pushes a card's state change. The service worker shows it (`push-sw.js`); a tap opens `#chat=<card id>`.
// Kept per phone: what to notify (`ab.push`).

export const DEFAULT_PREFS = { needsYou: true, finished: false, failed: true }

/** What this phone wants notified, from what it saved (missing keys take the defaults). */
export function prefsOf(saved) {
  const p = { ...DEFAULT_PREFS }
  for (const k of Object.keys(DEFAULT_PREFS)) if (typeof saved?.[k] === 'boolean') p[k] = saved[k]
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
const savedPrefs = () => { try { return prefsOf(JSON.parse(localStorage.getItem(KEY))) } catch { return prefsOf(null) } }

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

/** Settings › Notifications, added to the settings sheet `box`. `ui` is the page's `t`, `esc`, `icon` and `toast`. */
export function pushSection(box, ui) {
  const { t, esc, icon, toast } = ui
  const sec = document.createElement('div')
  sec.className = 'push-settings'
  box.append(sec)
  const opt = (label, sub, data, checked, disabled) =>
    `<button class="opt" ${data} ${disabled ? 'disabled' : ''}><span class="grow">${esc(label)}${sub ? `<span class="sub">${esc(sub)}</span>` : ''}</span>${checked ? icon('check', 'check') : ''}</button>`

  async function draw() {
    const state = pushState(env())
    const sub = state === 'unsupported' ? null : (await current().catch(() => ({}))).sub
    const on = !!sub && env().permission === 'granted'
    const p = savedPrefs()
    const kinds = [
      ['needsYou', t('Needs you'), t('A permission or a question waits for you.')],
      ['finished', t('Finished'), t('A chat finished with a message you have not read.')],
      ['failed', t('Failed'), t('A chat failed or was interrupted.')],
    ]
    sec.innerHTML = `<div class="eyebrow">${esc(t('Notifications'))}</div>` + (
      state === 'unsupported' ? `<p class="help">${esc(t('This browser cannot show notifications from the board. Open it as the installed app in Chrome.'))}</p>`
      : (state === 'blocked' ? `<p class="help warn">${esc(t('Notifications are blocked for Agent Board. Allow them in Android Settings › Apps › Agent Board › Notifications, then turn them on here.'))}</p>` : '') +
        opt(t('Notifications on this phone'), t('The computer sends them while Agent Board runs there.'), 'data-push="on"', on, state === 'blocked') +
        (on ? kinds.map(([k, label, sub]) => opt(label, sub, `data-push-kind="${k}"`, p[k])).join('') +
          `<div class="bar push-test"><button class="btn" data-push="test">${esc(t('Send test notification'))}</button></div>` : ''))
  }

  sec.addEventListener('click', async (e) => {
    const b = e.target.closest('[data-push], [data-push-kind]')
    if (!b || b.disabled) return
    b.disabled = true
    try {
      if (b.dataset.pushKind) {
        const p = savedPrefs()
        p[b.dataset.pushKind] = !p[b.dataset.pushKind]
        localStorage.setItem(KEY, JSON.stringify(p))
        const { sub } = await current()
        if (sub) await post('/push/subscribe', { subscription: sub.toJSON(), prefs: p })
      } else if (b.dataset.push === 'on') {
        const { sub } = await current()
        if (sub && Notification.permission === 'granted') await unsubscribe()
        else if (!await subscribe()) toast(t('Notifications are blocked for Agent Board. Allow them in Android Settings › Apps › Agent Board › Notifications, then turn them on here.'), 'danger', 6)
      } else if (b.dataset.push === 'test') {
        const { sub } = await current()
        const r = sub && await post('/push/test', { endpoint: sub.endpoint })
        toast(r?.ok ? t('Sent. It shows in a few seconds.') : t('The push service did not take it (%@).', String(r?.status ?? '-')), r?.ok ? 'success' : 'danger', 4)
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
  if (pushState(env()) !== 'ok' || Notification.permission !== 'granted') return
  const { sub } = await current().catch(() => ({}))
  if (sub) post('/push/subscribe', { subscription: sub.toJSON(), prefs: savedPrefs() }).catch(() => {})
}

/** A tap on a notification while the app is open: the service worker asks for the card's chat. */
export function listenForOpen() {
  navigator.serviceWorker?.addEventListener('message', (e) => {
    if (e.data?.type !== 'open-chat' || !e.data.id) return
    const hash = '#chat=' + encodeURIComponent(e.data.id)
    if (location.hash === hash) dispatchEvent(new HashChangeEvent('hashchange'))
    else location.hash = hash
  })
}

/** Until the app has its own chat (`#chat=<id>`): scroll to that card and flash it. Remove when the chat route lands. */
export function followChatHash() {
  const go = () => {
    const id = chatOfHash(location.hash)
    if (!id) return
    let tries = 0
    const find = () => {
      const card = [...document.querySelectorAll('.card')].find((c) => c.dataset.id === id)
      if (!card) { if (++tries < 40) setTimeout(find, 250); return }
      card.scrollIntoView({ block: 'center', behavior: 'smooth' })
      card.classList.add('flash')
      setTimeout(() => card.classList.remove('flash'), 2200)
    }
    find()
  }
  addEventListener('hashchange', go)
  go()
}
