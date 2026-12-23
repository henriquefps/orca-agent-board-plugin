// Sharing into a chat from any app (docs/phone.md, "Sharing into a chat"). Only in the Android app: it keeps what was
// shared (android/, Shares.kt) and opens the page at `#share`; this page puts it in a chat's draft (chat.js
// `addToDraft`), where it waits for Send. A direct target in Android's share sheet names the chat; else this lists them.
//
// The app forgets a share only when the draft holding it is safe: `ab.landed` (`{share id: ['t' its text, a file's
// number…]}`) is written with the drafts, in the same storage, so a phone that dies in between shows it neither twice
// nor never.
import { findTargets, shareRest } from './lib.js'
import { shell } from './shell.js'
import { addToDraft, uncover } from './chat.js'

let ui = null
/** The shares waiting for a chat, the list's chats (null while they load) and what the list says when it has none. */
let waiting = [], chats = null, problem = '', why = ''
const LANDED = 'landed'
/** The browser writes its storage to disk within seconds: after this the app may forget what landed. */
const SAFE_MS = 10_000

const $ = (sel) => document.querySelector(sel)
const t = (...a) => ui.t(...a)
export const shareOpen = () => !!$('#share') && !$('#share').hidden

export function initShare(u) {
  ui = u
  // An image from the keyboard, which the app takes for the page (Android gives the page no paste then).
  addEventListener('orca-paste', (e) => land(e.detail, e.detail.card))
}

// MARK: What the app holds

const landed = () => ui.store.get(LANDED, {})
function mark(id, what) {
  const all = landed()
  ui.store.set(LANDED, { ...all, [id]: [...(all[id] || []), what] })
  setTimeout(() => settle(id, what), SAFE_MS)
}
const settle = (id, what) => shell()?.shareDone({ id, what: String(what) }).catch(() => {})

/** A file the app holds, over the page's own address (the app answers it; it never reaches the computer). */
export async function sharedFile({ id, n }) {
  const r = await fetch(`/_share/${id}/${n}`)
  if (!r.ok) throw new Error(t('The shared file is no longer on this phone.'))
  return r.blob()
}
/** It is in the draft; the person took it away before. */
export const sharedLanded = (s) => mark(s.id, s.n)
export const sharedRemoved = sharedLanded

/** Whatever the app holds: a share that names its chat goes there, and `open` (it was just shared) shows that chat; the
 *  others wait for the person to choose one. */
export async function takeShares({ open = false } = {}) {
  const all = (await shell()?.shares().catch(() => null))?.shares || []
  const done = landed(), ids = new Set(all.map((s) => s.id))
  ui.store.set(LANDED, Object.fromEntries(Object.entries(done).filter(([id]) => ids.has(id))))
  for (const s of all) for (const what of done[s.id] || []) settle(s.id, what)
  const left = all.map((s) => ({ ...s, ...shareRest(s, done[s.id]) })).filter((s) => !busy.has(s.id) && (s.text || s.files.length))
  const rest = left.filter((s) => !s.card), named = left.filter((s) => s.card)
  const last = open && !rest.length ? named.at(-1) : null
  let gone = ''
  if (last) ui.goChat(last.card, true)
  // A chat that closed, or takes no messages: Android's share sheet may still offer it. Offline, its draft takes it.
  const known = named.length ? await loadTargets(3000) : null
  for (const s of named) {
    if (!known || known.some((c) => c.id === s.card)) land(s, s.card)
    else { rest.push(s); gone = t('That chat takes no messages now. Choose another.') }
  }
  // An address that changes calls this twice (`popstate` and `hashchange`), so nothing is kept before here.
  waiting = rest
  why = gone
  if (waiting.length) return show()
  if (!last && ui.atShare()) ui.leaveShare()
}
/** Shares landing now: their files may still be uploading. */
const busy = new Set()

/** Puts a share in `key`'s draft. */
function land(s, key) {
  if (busy.has(s.id)) return
  busy.add(s.id)
  shell()?.shareTo({ id: s.id, card: key }).catch(() => {})
  const files = s.files.map((f) => ({ name: f.name, share: { id: s.id, n: f.n }, ...(f.problem ? { why: f.problem === 'large' ? t('%@ is larger than 20 MB.', f.name) : t('Could not read %@.', f.name) } : {}) }))
  addToDraft(key, { text: s.text, files })
  if (s.text) mark(s.id, 't')
  for (const f of s.files) if (f.problem) mark(s.id, f.n)
  const cut = limits([s])
  if (cut) ui.toast(cut, 'danger', 6)
}

/** What the app left out of a share, in words. */
const limits = (list) => [list.some((s) => s.more) ? t('Only the first %d files were taken.', list.find((s) => s.more).taken) : '', list.some((s) => s.cut) ? t('The shared text was too long: only its start was taken.') : ''].filter(Boolean).join(' ')

// MARK: The list to choose a chat

/** The engine's list; null when it does not answer within `ms`, or has not read the board yet. */
async function loadTargets(ms) {
  const end = Date.now() + ms
  while (!ui.connected() && Date.now() < end) await new Promise((r) => setTimeout(r, 100))
  if (!ui.connected()) return null
  const r = await ui.send('chat.targets', {}, { quietly: true })
  problem = r.ok ? '' : r.error?.message || ''
  if (r.ok) chats = r.result.chats
  return r.ok && r.result.loaded ? chats : null
}

async function show() {
  const { esc, icon } = ui
  uncover()
  let v = $('#share')
  if (!v) {
    v = document.createElement('section')
    v.id = 'share'
    v.setAttribute('role', 'dialog')
    v.setAttribute('aria-modal', 'true')
    v.addEventListener('input', draw)
    // Not an image the page can show: its icon.
    v.addEventListener('error', (e) => { if (e.target.closest?.('.att')) e.target.outerHTML = icon('file-text') }, true)
    document.body.append(v)
  }
  v.setAttribute('aria-label', t('Share to a chat'))
  v.innerHTML = `<header class="set-head"><button class="icon-btn" data-act="share-cancel" aria-label="${esc(t('Cancel'))}">${icon('x')}</button><h1>${esc(t('Share to a chat'))}</h1></header>
    <div class="share-what"></div>
    <div class="search">${icon('magnifying-glass')}<input type="search" enterkeyhint="search" autocomplete="off" placeholder="${esc(t('Search chats'))}" aria-label="${esc(t('Search chats'))}"></div>
    <div class="set-scroll"><div class="set-body"></div></div>`
  v.hidden = false
  document.documentElement.classList.add('in-share')
  ui.openShare()
  const files = waiting.flatMap((s) => s.files.map((f) => ({ ...f, id: s.id }))), text = waiting.map((s) => s.text).filter(Boolean).join('\n\n')
  v.querySelector('.share-what').innerHTML = (files.length ? `<div class="attached">${files.map((f) => `<span class="att${f.problem ? ' failed' : ''}">${f.problem ? icon('warning-circle', 'c-failed') : `<img alt="" src="/_share/${f.id}/${f.n}">`}<span class="nm">${esc(f.name)}</span></span>`).join('')}</div>` : '') +
    (text ? `<div class="share-text"><p>${esc(text.slice(0, 400))}</p></div>` : '') + [why, limits(waiting)].filter(Boolean).map((n) => `<p class="note warn">${esc(n)}</p>`).join('')
  draw()
  const mine = v._shown = {}
  while (shareOpen() && v._shown === mine && !(await loadTargets(3000))) { draw(); await new Promise((r) => setTimeout(r, 1000)) }
  if (shareOpen() && v._shown === mine) draw()
}

function draw() {
  const { esc, icon, row, group } = ui, body = $('#share .set-body')
  if (!body) return
  const list = findTargets(chats, $('#share input').value)
  const line = (c) => row(c.title, { act: 'share-to', data: { id: c.id }, value: c.time, sub: `${c.place} · ${c.machine}`,
    lead: `<span class="lead c-${esc(c.status)}">${c.avatar ? ui.avatar(c.avatar) : ui.statusIcon(c.status)}</span>` })
  body.innerHTML = group(list.map(line), { title: t('Recent first') }) ||
    `<div class="empty">${chats ? `<span>${esc(t('No chat matches.'))}</span>` : `${icon('circle-notch', 'spin')}<span>${esc(problem || t(ui.connected() ? 'loading…' : 'This needs a connection to the computer.'))}</span>`}</div>`
}

/** Leaves the list. What waits stays with the app until a chat takes it or the person cancels. */
export function hideShare() {
  if (!shareOpen()) return
  $('#share').hidden = true
  $('#share').replaceChildren()
  document.documentElement.classList.remove('in-share')
}

/** Back or ✕ on the list: nothing was shared, and the app forgets it. */
export function cancelShare() {
  for (const s of waiting.splice(0)) shell()?.shareDone({ id: s.id }).catch(() => {})
}

/** Clear saved data: what no draft has yet goes with the drafts. */
export async function clearShares() {
  for (const s of (await shell()?.shares().catch(() => null))?.shares || []) await shell().shareDone({ id: s.id }).catch(() => {})
}

/** A row of the list: the shares go to that chat's draft, and it opens. */
export function shareTo(key) {
  const all = waiting.splice(0)
  if (!all.length) return
  for (const s of all) land(s, key)
  ui.goChat(key, true)
}

// MARK: Android's share sheet

/** The chat just opened (its header) is one of its direct targets from now on. */
export const suggestTarget = (h) => suggest({ ...h, id: h.key })
const suggest = (c) => c.about?.takes ? shell()?.suggest({ chat: { ...c.about, id: c.id, title: c.title } }).catch(() => {}) : null

/** Once, before the person opened any chat in this app: the most recent ones. */
export async function suggestFirst() {
  if (!shell() || ui.store.get('suggested', false) || !(await loadTargets(10_000))) return
  ui.store.set('suggested', true)
  for (const c of chats.slice(0, 4).reverse()) await suggest(c)
}
