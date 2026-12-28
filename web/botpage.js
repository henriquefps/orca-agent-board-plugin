// A page of a bot's own that is its whole app (docs/bot-apps.md, "A page as the whole app"): the frame, what goes to it and what it
// may ask. The page is the bot's and runs in a sandboxed frame; everything here takes its words as those of a stranger: a
// screen's name, a title, two buttons, a small memory, a part of the data, a request the app declares or an address to open. An action and an address need a touch in the page.
// With no connection the last version kept on the phone (saved.js) opens in the same frame, by way of the service worker.
import { addressIn, appHash } from './lib.js'
import { loadApp, saveApp } from './saved.js'

const SLOW = 8000, DEEP = 20, MEMORY = 4096, ONLINE = 10_000, TOUCH = 5000
/** What a page may put on its two buttons (format.md). */
const ICONS = new Set(['bell-simple', 'bookmark-simple', 'check', 'check-circle', 'circle-notch', 'clock', 'eye', 'file-text', 'folder', 'gear', 'hand-palm', 'house', 'image', 'info',
  'lightbulb', 'list-checks', 'magnifying-glass', 'paper-plane-right', 'pencil-simple', 'plus', 'question', 'sparkle', 'warning-circle', 'x'])

let ui = null, A = null, hooks = null
/** `parts`: what was asked for or kept, by name (`{hash, json, asked}`); `ran`: the version the frame has; `opened`: when a touch that may still count was spent on an address. */
const P = { bot: null, frame: null, ran: null, live: false, bar: {}, parts: new Map(), sent: '', syncing: Promise.resolve(), again: false, off: false, doc: null, timer: 0, late: 0, opened: -TOUCH, typed: false, tall: 0, wide: 0 }
const $ = (sel, el = document) => el.querySelector(sel)

/** `u`: what app.js lends; `state`: botapp.js's; `h`: `{ask, draw, loading, stuck, freed, onList}`. */
export function initPage(u, state, h) {
  ui = u; A = state; hooks = h
  addEventListener('message', (e) => { if (P.frame && e.source === P.frame.contentWindow && e.data) from(e.data) })
  const fit = () => {
    // Without `interactive-widget` (iOS) the keyboard covers the page: the app ends where it starts.
    const v = window.visualViewport, box = $('#botapp')
    if (!v || !box || !P.frame) return
    const covered = innerHeight - v.height - v.offsetTop
    box.style.bottom = covered > 100 ? `${covered}px` : ''
    box.style.top = covered > 100 ? `${v.offsetTop}px` : ''
    if (P.wide !== innerWidth) { P.wide = innerWidth; P.tall = 0 }
    P.tall = Math.max(P.tall, v.height)
    look()
  }
  window.visualViewport?.addEventListener('resize', fit)
  // While its page runs the app is marked, and not when the phone leaves it: one that froze the app is not opened again by itself.
  const mark = () => { if (P.live) hooks.loading(key(), !document.hidden) }
  document.addEventListener('visibilitychange', () => { mark(); if (document.hidden) save() })
  addEventListener('pagehide', () => { if (P.live) hooks.loading(key(), false); save() })
}

const root = () => A.app?.screen.find((c) => c.id === 'root' && c.component === 'Page')
/** Whether the open app is a page of the bot's own. */
export const pageApp = () => !!root()
export const hasList = () => !!root()?.list
/** The page says it shows itself what waits there, and it is up. */
export const showsList = () => root()?.showsList === true && !P.off
/** What the app can do by itself, in the bot's words. */
export const requests = () => Object.values(root()?.requests || {})
export const broken = () => P.off
/** Something was written in the page since it was loaded. */
export const typedIn = () => !!P.frame && P.typed
export const barOf = () => P.bar
const version = () => A.app.screens?.find((s) => s.used)?.id || ''
const key = () => `${A.bot}|root|${version()}`
const dark = () => document.documentElement.classList.contains('dark')
const post = (m) => P.frame?.contentWindow?.postMessage(m, '*')

// MARK: The frame

/** Draws the page's part of the app: its frame once per version, then what changed. */
export function drawPage() {
  const box = $('#ba-own')
  if (P.bot !== A.bot) { closePage(); P.bot = A.bot }
  if (P.ran !== version()) { drop(); P.ran = version(); P.off = hooks.stuck(key()); P.bar = {} }
  if (P.off) {
    if (!$('.ba-off', box)) box.innerHTML = `<div class="ba-off"><span class="grow">${ui.esc(ui.t('This page did not load.'))}</span><button class="btn" data-act="ba-again-page">${ui.esc(ui.t('Try again'))}</button></div>`
    return
  }
  if (!P.frame) {
    const f = document.createElement('iframe'), kept = !!A.savedAt && !ui.connected()
    // The kept copy comes through the service worker, which a frame of an opaque origin does not reach: there the copy's own policy
    // (`sandbox allow-scripts`, as the engine sent it) makes the origin opaque.
    f.setAttribute('sandbox', kept ? 'allow-scripts allow-same-origin' : 'allow-scripts')
    f.referrerPolicy = 'no-referrer'
    f.title = A.app.name
    f.src = `${source()}&dark=${dark() ? 1 : 0}${kept ? '&kept=1' : ''}`
    P.frame = f; P.live = false; P.sent = ''
    hooks.loading(key(), true)
    P.late = setTimeout(failed, SLOW)
    box.replaceChildren(f)
  } else if (P.live) { look(); sync() }
}
const source = () => `/chat/app?bot=${encodeURIComponent(A.bot)}&page=${encodeURIComponent(root().page)}`

function drop() {
  clearTimeout(P.late)
  if (P.frame) hooks.loading(`${P.bot}|root|${P.ran}`, false)
  P.frame?.remove()
  Object.assign(P, { frame: null, live: false, sent: '', typed: false })
  $('#ba-own')?.replaceChildren()
}
function failed() { drop(); P.off = true; P.bar = {}; hooks.draw() }
export function retry() { P.off = false; hooks.freed(key()); hooks.draw() }

/** The app closed, or another one opens. */
export function closePage() {
  if (!P.bot) return
  save()
  drop()
  clearTimeout(P.timer)
  Object.assign(P, { bot: null, ran: null, off: false, bar: {}, parts: new Map(), doc: null, timer: 0 })
  const box = $('#botapp')
  if (box) box.style.top = box.style.bottom = ''
}

/** The theme, the room the phone's own bar takes at the bottom, and whether the keyboard is up. */
function look() {
  if (P.live) post({ type: 'bot-page-look', ...looks() })
}
function looks() {
  const v = window.visualViewport, keyboard = document.activeElement === P.frame && !!v && P.tall - v.height > 120
  return { dark: dark(), safe: keyboard ? 0 : $('#ba-safe').offsetHeight, keyboard }
}

/** What `data` binds, as a Custom block's. */
const bound = () => Object.fromEntries(Object.entries(root().data || {}).map(([k, v]) => [k, hooks.value(v) ?? null]))

/** What the owner decided and the bot has not dealt with, by item, as a list's line says it (`decisionOf`: the first one counts). */
const decided = () => Object.fromEntries(A.app.decisions.filter((d) => d.kind === 'item').reverse().map((d) => [d.target, { label: d.label, done: d.done || '', reason: d.text || '', undo: d.stage === 'pending' }]))
const given = () => ({ data: bound(), parts: Object.keys(A.app.parts || {}), decided: decided() })

let fonts = null
const inter = () => fonts ??= Promise.all([[400, 'Regular'], [500, 'Medium'], [600, 'SemiBold']].map(async ([w, n]) => { const r = await fetch(`/fonts/Inter-${n}.ttf`); if (!r.ok) throw new Error('font'); return [String(w), await r.arrayBuffer()] }))
  .catch(() => { fonts = null; return [] })

async function start() {
  const f = P.frame
  clearTimeout(P.late)
  P.late = setTimeout(failed, SLOW)
  const bytes = await inter()
  if (P.frame !== f) return
  const now = given()
  P.sent = JSON.stringify(now)
  P.live = true
  post({ type: 'bot-page-start', ...now, screen: A.screen, memory: ui.store.get('baMemory', {})[A.bot] || {}, fonts: bytes, lang: document.documentElement.lang, ...looks() })
  sync()
}

// MARK: Its data and its parts

/** Brings the page what changed: the parts it uses first read whole, then all of it in one step. */
function sync() {
  if (P.again) return
  P.again = true
  P.syncing = P.syncing.then(async () => {
    P.again = false
    const bot = A.bot, now = A.app?.parts || {}, changed = []
    for (const [name, p] of [...P.parts]) {
      if (now[name] === p.hash) continue
      const fresh = now[name] ? await read(name) : null
      if (A.bot !== bot) return
      if (now[name] && !fresh) continue // away for a moment: with the next line
      if (fresh) P.parts.set(name, { ...fresh, asked: p.asked }); else P.parts.delete(name)
      if (p.asked) changed.push([name, fresh ? JSON.parse(fresh.json) : null])
    }
    if (!P.live || !A.app || !root()) return
    const all = given(), sent = JSON.stringify(all)
    if (changed.length || sent !== P.sent) { P.sent = sent; post({ type: 'bot-page-data', ...all, changed }) }
    later()
  }).catch(() => {})
}
async function read(name) {
  try {
    const r = await fetch(`/chat/app?bot=${encodeURIComponent(A.bot)}&part=${encodeURIComponent(name)}`)
    return r.ok ? { hash: r.headers.get('x-part'), json: await r.text() } : null
  } catch { return null }
}

/** The app as it is now, for a day without a connection: soon after a change, and when it is left. */
const later = () => { if (!P.timer && !A.savedAt) P.timer = setTimeout(save, 1000) }
async function save() {
  clearTimeout(P.timer)
  P.timer = 0
  if (!A.app || A.savedAt || !root() || P.bot !== A.bot || P.off) return
  const at = version(), entry = { bot: A.bot, savedAt: Date.now(), line: A.app, parts: [...P.parts].map(([name, p]) => [name, p.hash, p.json]) }
  let doc = P.doc
  if (doc?.at !== at) {
    const r = await fetch(source()).catch(() => null), csp = r?.headers.get('content-security-policy')
    if (!r?.ok || !csp?.startsWith('sandbox allow-scripts;')) return
    doc = { at, html: await r.text(), csp }
    if (P.bot === entry.bot) P.doc = doc
  }
  saveApp({ ...entry, doc })
}

/** The kept version, until the engine's arrives; nothing when there is none. */
export async function openKept(bot) {
  const k = await loadApp(bot)
  if (!k || A.bot !== bot || A.app) return
  P.parts = new Map(k.parts.map(([name, hash, json]) => [name, { hash, json, asked: false }]))
  P.bot = bot
  P.doc = k.doc
  A.app = { ...k.line, left: 0 }
  A.savedAt = k.savedAt
  hooks.draw()
}

// MARK: What the page says

function from(m) {
  switch (m.type) {
    case 'bot-page-failed': return failed()
    case 'bot-page-ready': return P.live ? undefined : start()
    case 'bot-page-live': clearTimeout(P.late); if (document.hidden) hooks.loading(key(), false); return
    case 'bot-page-bar': {
      const words = (s, n) => typeof s === 'string' ? s.slice(0, n) : ''
      P.bar = { title: words(m.title, 60), buttons: (Array.isArray(m.buttons) ? m.buttons : []).filter((b) => ICONS.has(b?.icon) && words(b.label, 40)).slice(0, 2).map((b) => ({ id: words(b.id, 40), icon: b.icon, label: words(b.label, 40), dot: b.dot === true })) }
      return hooks.draw()
    }
    case 'bot-page-memory': {
      const all = ui.store.get('baMemory', {}), s = JSON.stringify(m.memory)
      if (s?.length <= MEMORY) { delete all[A.bot]; ui.store.set('baMemory', Object.fromEntries([...Object.entries(all).slice(-19), [A.bot, m.memory]])) }
      return
    }
    case 'bot-page-go': return ui.whenSettled(() => go(String(m.screen ?? '').slice(0, 200), m.replace === true || !touched()))
    case 'bot-page-typed': P.typed = true; return
    case 'bot-page-back': // A screen opened by its address may have nothing under it: the first one takes its place.
      if (A.list) return
      if (history.state?.deep) return history.back()
      history.replaceState(history.state, '', appHash(A.bot))
      return atScreen('')
    case 'bot-page-list': if (touched() && hasList()) hooks.onList(); return
    case 'bot-page-ask': if (touched()) hooks.ask(P.frame, m.item, root().actions); return
    case 'bot-page-call': {
      const answer = (r) => post({ type: 'bot-page-answer', call: m.call, ...r })
      ;(m.kind === 'part' ? part(String(m.name)) : m.kind === 'open' ? open(String(m.name)) : request(String(m.name), m.params)).then((value) => answer({ value }), (e) => answer({ error: { code: e.code || 'failed', message: e.message } }))
    }
  }
}

/** The owner touched the page a moment ago, and is in it. */
const touched = () => document.activeElement === P.frame && navigator.userActivation?.isActive === true && !$('.sheet') && !A.list

/** The page is at another screen: a step the phone's back takes, up to some; without a touch, or past those, in place of the last. */
function go(screen, replace) {
  if (A.list || !P.frame || screen === A.screen) return
  A.screen = screen
  const deep = history.state?.deep || 0
  if (replace || deep >= DEEP) history.replaceState(history.state, '', appHash(A.bot, screen)); else history.pushState({ deep: deep + 1 }, '', appHash(A.bot, screen))
}
/** Back, a link or a notification: the page is told where it is. */
export function atScreen(screen) {
  if (A.screen === screen) return
  A.screen = screen
  if (P.live && P.bot === A.bot) post({ type: 'bot-page-screen', screen })
}
/** How many steps leave the app. */
export const deep = () => (history.state?.deep || 0) + 1
/** One of the page's buttons in the bar: a touch in the page, for what it asks next. */
export const press = (id) => { P.frame?.focus(); post({ type: 'bot-page-button', button: id }) }

const fault = (code, message) => Object.assign(new Error(message), { code })
const offline = () => fault('offline', ui.t('This needs a connection to the computer.'))

async function part(name) {
  await P.syncing
  let p = P.parts.get(name)
  if (!p) {
    if (!ui.connected()) throw offline()
    p = await read(name)
    if (!p) throw offline()
  }
  P.parts.set(name, { ...p, asked: true })
  later()
  return JSON.parse(p.json)
}

/** Opens an address the bot wrote, as the app's own buttons do. A page can choose among those it was given and make none up, so what it
 *  knows can't leave in one: not even through an action whose words the bot's program put in the data (`typed`). */
async function open(url) {
  if (!touched() || performance.now() - P.opened < TOUCH) throw fault('touch', 'An address needs a touch in the page just before it, and each touch opens one.')
  const texts = [bound(), ...[...P.parts.values()].filter((p) => p.asked).map((p) => JSON.parse(p.json))], href = addressIn(url, texts, A.app.typed || [])
  if (!href) throw fault('address', 'Only an https address that is, whole, a text of what "data" binds or of a part the page asked for opens, and none that the page sent in an action.')
  window.open(href, '_blank', 'noopener,noreferrer')
  // The browser takes the touch with it; where it does not (Android's WebView), the touch counts until it is old.
  P.opened = navigator.userActivation.isActive ? performance.now() : -TOUCH
}

/** Waits for the connection, some seconds at most. */
async function online(ms) {
  for (const end = Date.now() + ms; !ui.connected(); await new Promise((r) => setTimeout(r, 250))) if (Date.now() > end) return false
  return true
}

/** A query waits a little for the connection and may be asked twice. An action is done now or not at all: when its answer was lost, the engine
 *  is asked what came of it. */
async function request(name, params) {
  const r = root().requests?.[name], bot = A.bot, frame = P.frame
  if (!r) throw fault('undeclared', 'The app declares no such request.')
  if (r.kind === 'query') {
    for (let i = 0; i < 2; i++) {
      if (!(await online(ONLINE))) break
      const a = await ui.send('app.request', { bot, name, params })
      if (a.ok) return a.result.result
      if (a.error && a.error.code !== 'offline') throw fault(a.error.code, a.error.message)
    }
    throw offline()
  }
  if (!touched()) throw fault('touch', 'An action needs a touch in the page just before it.')
  if (!ui.connected()) throw offline()
  const run = crypto.randomUUID()
  let a = await ui.send('app.request', { bot, name, params, run })
  if (!a.ok && a.error?.code === 'offline' && await online(3 * ONLINE)) a = await ui.send('app.request', { bot, name, params, run, again: true })
  if (!a.ok) throw a.error?.code === 'offline' || !a.error ? fault('unknown', ui.t('It may not have been done. Look before you try again.')) : fault(a.error.code, a.error.message)
  const { said, undo, result } = a.result
  if (undo) ui.toast(said || r.label, 'success', 8, () => takeBack(bot, run, frame)); else if (said) ui.toast(said, 'success')
  done(frame, a.result)
  return result
}
const done = (frame, r) => { if (P.frame === frame) post({ type: 'bot-page-done', name: r.name, params: r.params, result: r.result }) }
async function takeBack(bot, run, frame) {
  const a = await ui.act('app.unrequest', { bot, run })
  if (!a.ok) return
  ui.toast(ui.t('Undone'), 'success')
  done(frame, a.result)
}
