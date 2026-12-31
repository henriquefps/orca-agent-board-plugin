// Orca Agents on the phone. The engine (`agent-board-engine --serve`) computes the whole board; this page draws what
// it sends over /ws and sends back what the person does (engine/docs/engine-protocol.md, docs/phone.md). It holds no
// board rules. Floating tabs switch between the board, the Tasks (tasks.js), the Bots (bots.js) and the Inbox (inbox.js). Kept here, per device: the open tab,
// the view (the engine sends it as `client.view`), theme, text size and each
// machine's Orca mobile host id; and, to open at once and read offline, the last board and the recent chats (saved.js).
import { paths } from './phosphor.js'
import { silentReply, agentName, agoLabel, usageAccountLabel, usageNote, usageRows, cardIds, format, mascotHtml, machinesLabel, offlineLabel, showsAll, mobileOfWorkspace, navHiding, orcaUrl as orcaLink, parseHostId, settingsOfHash, shortCount, oldOfHash, taskOfHash, appHash, appOfHash } from './lib.js'
import { initSheetDrag } from './sheet.js'
import { initToastSwipe } from './toast.js'
import { answerLost, chatOfHash, listenForOpen, refreshPush, syncPushProfile } from './push.js'
import { costsDay, costsPeriod, hideSettings, initSettings, isScreen, redrawSettings, refreshSettings, settingsOpen, showSettings, tasksHistory, tasksLine } from './settings.js'
import { tapBesideGlides } from './glide.js'
import { chatAct, chatInboxCard, chatPlace, chatTasksPill, chatKey, chatLine, chatReconnected, chatRedraw, chatSending, hideChat, initChat, showChat } from './chat.js'
import { clearSaved, flushBoard, keepBoard, loadBoard, pruneChats } from './saved.js'
import { botWindow, checkShell, shell, shellApp, shellTheme, shellUpdate } from './shell.js'
import { cancelShare, clearShares, hideShare, initShare, shareOpen, shareTo, suggestFirst, takeShares } from './share.js'
import { appAct, appBusy, appLine, appOpen, appPlace, appReconnected, draw as drawApp, hideApp, initBotApp, picture, showApp } from './botapp.js'
import { botsAct, botsQuery, botsWaiting, hasBots, initBots, renderBots, searchBots } from './bots.js'
import { initSilence, silenceAct, silenceBanner, silenceLine } from './silence.js'
import { initUpdate, place, update, updateOffered, webNow } from './update.js'
import { inboxAct, inboxLine, inboxOn, inboxWaiting, initInbox, renderInbox } from './inbox.js'
import { hideOld, hideTask, initTasks, ledgerLine, redrawChatTasks, renderTask, renderTasks, searchTasks, oldOpen, showOld, showSavedTasks, showTask, taskOpen, tasksAct, tasksOn, tasksPlace, tasksQuery, tasksWaiting } from './tasks.js'

const SECTIONS = ['header', 'board', 'machines', 'profiles', 'settings', 'tray', 'close', 'bots']
/** What the board draws from, as the phone saves it. */
const KEPT = ['header', 'board', 'machines', 'profiles', 'bots']
/** What is on screen. `saved`: the time of the saved board shown until the engine's first loaded board. */
const S = { locale: 'en', saved: null }
/** The engine's latest sections, held back while the saved board shows and the live one has not loaded yet. */
const L = {}
let TABLE = {}

// MARK: Small helpers

const $ = (sel, el = document) => el.querySelector(sel)
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]))
/** An icon with a diagonal line across it, with a gap behind the line (the Linux app's PIcon `slashed`). */
const slashed = (svg) => svg.replace('</svg>', '<path class="gap" d="M31 31L225 225"/><path class="line" d="M31 31L225 225"/></svg>')
const icon = (name, cls = '') => paths[name] ? `<svg class="i ${cls}" viewBox="0 0 256 256" aria-hidden="true"><path d="${paths[name]}"/></svg>` : ''
const el = (tag, cls, html) => { const e = document.createElement(tag); if (cls) e.className = cls; if (html != null) e.innerHTML = html; return e }

/** The shared strings table (mac/scripts/gen-strings.py), English keys. */
const t = (key, ...args) => format(TABLE[key] ?? key, args)

const store = {
  get(k, d) { try { return JSON.parse(localStorage.getItem('ab.' + k)) ?? d } catch { return d } },
  set(k, v) { localStorage.setItem('ab.' + k, JSON.stringify(v)) },
}

const STATUS_ICON = { waiting: 'hand-palm', failed: 'warning-circle', working: 'circle-notch', unread: 'bell-simple', done: 'check-circle' }
const PILL_LOOK = {
  needsMe: ['hand-palm', 'c-waiting'], running: ['circle-notch', 'c-working'], unread: ['bell-simple', 'c-unread'], review: ['eye', 'c-unread'],
  main: ['house', 'c-done'], recent: ['clock', 'c-done'], hideChildren: ['git-branch', 'c-done'], hideIdle: ['moon', 'c-done'],
  hideBotHomes: ['robot', 'c-done'],
}
const AVATAR_TINT = ['unread', 'merged', 'passing', 'working', 'waiting', 'failed']
/** Views that fit a phone (Tree's indentation does not). */
const PHONE_VIEWS = ['list', 'projects', 'runs']

// MARK: Theme and text size

function applyTheme() {
  const pick = store.get('theme', 'system')
  const dark = pick === 'dark' || (pick === 'system' && matchMedia('(prefers-color-scheme: dark)').matches)
  document.documentElement.classList.toggle('dark', dark)
  // The status bar takes the page's colour (Settings' page is a step darker in light).
  $('meta[name="theme-color"]').setAttribute('content', dark ? '#0a0a0a' : settingsOpen() ? '#f0f0f0' : '#f5f5f5')
  shellTheme(dark)
  document.documentElement.style.fontSize = `${16 * store.get('zoom', 100) / 100}px`
}

// MARK: Orca mobile

/** The phone's own id for each machine (Orca mobile picks `host-<time>` when it pairs), by the board's machine label. */
const hostIds = () => store.get('hosts', {})

/** A card's tap: its chat here (Settings › Tapping a card opens), or Orca mobile when it has no chat here. */
function openCard(c) {
  if (c?.chat && store.get('tapOpens', 'chat') === 'chat') return goChat(c.id)
  openOrca(c?.mobile)
}

/** The app of `bot` was opened and has none: goes to its chat, or the Bots tab when that bot is gone too. False while the
 *  board can't tell yet (it is not here, or says there is one). */
function appGone(bot) {
  const all = S.bots?.bots, b = all?.find((x) => x.id === bot)
  if (!S.board || S.saved || b?.app) return false
  if (!botWindow || !b?.home?.chat) setTab(all?.length ? 'bots' : 'agents') // the main window shares the tab
  if (b?.home?.chat) goChat(b.home.id, true)
  else { history.replaceState(null, '', location.pathname + location.search); route() }
  toast(t('This bot has no app.'))
  return true
}

/** The chat route: `#chat=<card id>` (push notifications open this exact URL). */
const CHAT_HASH = '#chat='
function goChat(key, replace = false) {
  const url = CHAT_HASH + encodeURIComponent(key)
  if (replace) { history.replaceState(null, '', url); route() } else location.hash = url
}
/** From the Inbox or a task: the chat at a message (`showChat`'s options, taken by the route). */
let chatIntent = null
/** A task's page; `from`: the chat under it, where Resume returns (kept in the entry, so a reload knows it too). */
function goTask(id, from) { history.pushState(from ? { from } : null, '', `#task=${encodeURIComponent(id)}`); route() }
function openChat(key, opts) { chatIntent = { key, ...opts }; goChat(key) }

/** `#inbox`: the Inbox tab (a notification whose chat does not open on the phone); the address goes back to the tab's. */
const INBOX_HASH = '#inbox'

/** `#share`: what another app shared, for the person to choose its chat (share.js); over whatever is on screen. */
const SHARE_HASH = '#share'

let boardScroll = 0, firstRoute = true, noteTapped = false
/** A chat, a bot's app, a task or Settings is over the tab. */
const covered = () => !!chatKey() || !!appOpen() || !!taskOpen() || !!oldOpen() || settingsOpen()
/** Shows what the URL names: a chat, a task (`#task=<id>`), the old tasks one at a time (`#old=<kind>`), a bot's app (`#app=<bot>`), Settings (`#settings`, `#settings/<screen>`), the Inbox tab, or
 *  the tab at the scroll it had. */
function route() {
  closeFind()
  if (location.hash === SHARE_HASH) {
    if (sheet) closeSheet(true)
    return void takeShares({ open: true })
  }
  if (shareOpen()) { cancelShare(); hideShare() }
  if (location.hash === INBOX_HASH) {
    history.replaceState(null, '', location.pathname + location.search)
    setTab(inboxOn() === false ? 'agents' : 'inbox')
  }
  // A notification of a bot's app opens `#chat=app:<bot>`, the one address the installed Android app knows how to open.
  const app = appOfHash(location.hash)
  if (app?.note) {
    if (sheet) closeSheet(true)
    // Already on that app: back to its own entry, so Back does not stop on it twice.
    if (noteTapped) return // the same step, told twice (popstate, hashchange)
    if (appOpen() === app.bot) { noteTapped = true; return history.back() }
    history.replaceState(history.state, '', appHash(app.bot))
  } else if (app && noteTapped) app.note = true
  noteTapped = false
  const set = settingsOfHash(location.hash)
  const key = chatOfHash(location.hash)
  const task = taskOfHash(location.hash), old = oldOfHash(location.hash)
  const was = covered()
  const first = firstRoute
  firstRoute = false
  if (set) {
    if (set.screen && !isScreen(set.screen)) { history.replaceState(history.state, '', SET_HASH); return route() }
    if (!was) boardScroll = scrollY
    if (chatKey()) hideChat()
    hideTask(true); hideOld(true); hideApp()
    showSettings(set.screen, { focus: !first })
    applyTheme()
    return
  }
  if (settingsOpen()) { hideSettings(); applyTheme() }
  if (!was && (key || task || old || app)) boardScroll = scrollY
  if (!app) hideApp()
  if (!task) hideTask(!!key)
  if (!old) hideOld(!!(key || task))
  if (key && chatKey() !== key) {
    const intent = chatIntent?.key === key ? chatIntent : { back: true }
    chatIntent = null
    showChat(key, intent)
  } else if (!key && chatKey()) hideChat()
  if (task && taskOpen() !== task) showTask(task)
  if (old && oldOpen() !== old) showOld(old)
  if (app) showApp({ ...app, list: !!history.state?.list })
  if (was) showTabs()
  if (was && !covered()) requestAnimationFrame(() => scrollTo(0, boardScroll))
}

/** Settings' routes. Each step forward is a history entry, so Android's back goes screen → list → board. */
const SET_HASH = '#settings'
function goSettings(screen) {
  history.pushState({ set: screen ? 2 : 1 }, '', screen ? `${SET_HASH}/${screen}` : SET_HASH)
  route()
}
/** The page's back arrow: one step back, or up a level when the app was opened right here. */
function settingsBack() {
  if (history.state?.set) return history.back()
  const set = settingsOfHash(location.hash)
  history.replaceState(null, '', set?.screen ? SET_HASH : location.pathname + location.search)
  route()
}

function openOrca(m) {
  const url = orcaLink(m, hostIds())
  if (url) { location.href = url; return }
  if (m) toast(t('Set the Orca mobile id of %@ in Settings to open its workspaces.', m.machine), 'info', 4)
  location.href = 'orca://'
}

// MARK: The connection

let ws = null
let live = 'connecting'
/** The engine could not be reached since the last state it sent (the saved board then says Offline). */
let down = false
let retry = 0
let nextId = 1
let hideTimer = null
const pending = new Map()

/** The socket is gone: nothing sent over it gets its answer any more. */
function unanswered() {
  for (const done of pending.values()) done({ ok: false, error: { code: 'offline', message: t('Not connected') } })
  pending.clear()
}

function connect() {
  if (ws || document.hidden) return
  live = 'connecting'
  renderLive()
  const s = new WebSocket(`${location.protocol === 'https:' ? 'wss' : 'ws'}://${location.host}/ws`)
  ws = s
  s.onopen = () => { retry = 0; s.send(JSON.stringify({ type: 'client.hello', view: store.get('view', null) })) }
  s.onmessage = (e) => onLine(e.data)
  s.onclose = () => {
    if (ws !== s) return
    ws = null
    live = 'offline'
    down = true
    unanswered()
    renderLive()
    chatRedraw()
    if (!document.hidden) setTimeout(connect, Math.min(15000, 500 * 2 ** retry++))
  }
}

// Hidden (Orca mobile in front, screen off): drop the socket after a while; back in front: connect at once.
document.addEventListener('visibilitychange', () => {
  clearTimeout(hideTimer)
  if (document.hidden) hideTimer = setTimeout(() => { const s = ws; ws = null; s?.close(); live = 'offline'; unanswered(); update() }, 20000)
  else connect()
})

/** Requests whose success needs no toast (the engine says it to every browser before it replies). */
const quiet = new Set()

/** Sends an intent; resolves with the engine's `reply` (`{ok, result}` or `{ok: false, error}`). `quietly`: the
 *  engine's success toasts while it runs are dropped (the screen already shows the result); errors still show. */
function send(type, params = {}, { quietly = false } = {}) {
  if (!ws || ws.readyState !== 1) { toast(t('This needs a connection to the computer.'), 'danger'); connect(); return Promise.resolve({ ok: false }) }
  const id = String(nextId++)
  ws.send(JSON.stringify({ id, type, ...params }))
  if (quietly) quiet.add(id)
  return new Promise((done) => pending.set(id, done))
}

async function act(type, params) {
  const r = await send(type, params)
  if (!r.ok && r.error && r.error.code !== 'offline') toast(r.error.message, 'danger')
  return r
}

function onLine(text) {
  let m
  try { m = JSON.parse(text) } catch { return }
  switch (m.type) {
    case 'hello': S.locale = m.locale; S.engine = m.engine; S.protocol = m.protocol; chatReconnected(); appReconnected(); refreshSettings(); webNow(m.web); break
    case 'chat.frame': chatLine(m); break
    case 'inbox': inboxLine(m); followTab('inbox', inboxOn()); chatInboxCard(); schedule(); break
    case 'silence': silenceLine(m); schedule(); break
    case 'app': appLine(m); schedule(); break
    case 'tasks': tasksLine(m); ledgerLine(m); followTab('tasks', tasksOn()); renderTask(); chatTasksPill(); redrawChatTasks(); schedule(); break
    case 'state':
      for (const k of SECTIONS) if (m[k] !== undefined) L[k] = m[k]
      if (m.profiles) syncPushProfile(m.profiles.active) // notifications can follow the board's profile
      live = 'live'
      down = false
      // The saved board stays until the engine's own has loaded: no empty board in between.
      if (S.saved && !L.board?.loaded) { renderStatus(); break }
      S.saved = null
      for (const k of SECTIONS) if (L[k] !== undefined) S[k] = L[k]
      if (S.board?.loaded) { followTab('bots', hasBots()); keep() }
      schedule()
      break
    case 'reply': quiet.delete(m.id); pending.get(m.id)?.(m); pending.delete(m.id); break
    case 'toast': if (m.tone === 'danger' || !quiet.size) toast(m.text, m.tone, m.seconds); break
    case 'client.view': store.set('view', m.view); break
  }
}

// MARK: Kept on the phone

let pruned = 0
/** Saves the board (throttled in saved.js) and, at most once a minute, drops the saved chats whose card is gone. */
function keep() {
  keepBoard(Object.fromEntries(KEPT.map((k) => [k, S[k]])))
  if (showsAll(S) && Date.now() - pruned > 60000) { pruned = Date.now(); pruneChats(cardIds(S.board)) }
}

/** Shows the saved board at once, until the engine's arrives. */
async function showSaved(saving) {
  const last = await saving
  if (!last?.state?.board || S.board) return
  for (const k of KEPT) S[k] = last.state[k]
  S.board = { ...S.board, refreshing: false, orphans: [] }
  S.saved = last.savedAt
  schedule()
}

function confirmClear() {
  openSheet(t('Clear saved data?'), (box) => box.insertAdjacentHTML('beforeend',
    note(t('The last board and tasks, the recent chats, your drafts and the messages saved for later are removed from this phone. What you have not sent is lost; the chats stay on the computer.')) +
    `<div class="acts"><button class="btn" data-act="sheet-cancel">${esc(t('Cancel'))}</button><button class="btn danger" data-act="clear-saved-confirm">${icon('trash')}${esc(t('Clear'))}</button></div>`))
}

// MARK: Rendering

let queued = false
function schedule() { if (!queued) { queued = true; requestAnimationFrame(() => { queued = false; render() }) } }

let windowNamed = ''
/** A bot's window tells Android its name and picture. */
function nameWindow() {
  const b = S.bots?.bots?.find((x) => x.id === botWindow)
  if (!b) return
  const who = { name: b.name, ...picture(b.avatar || {}) }, key = JSON.stringify(who)
  if (windowNamed !== key) { windowNamed = key; shell().window(who).catch(() => {}) }
}

function render() {
  if (botWindow) nameWindow()
  if (!S.header || !S.board) return
  if (!PHONE_VIEWS.includes(S.header.view)) { act('board.setView', { view: 'list' }); return }
  renderHeader()
  renderStatus()
  renderTop()
  sync($('#items'), S.board.pinned ? [S.board.pinned, ...S.board.items] : S.board.items, itemKey, makeItem, updateItem)
  renderTabs()
  if (tab() === 'inbox') renderInbox()
  if (tab() === 'tasks') renderTasks()
  if (tab() === 'bots') renderBots()
  syncCloseSheet()
  if (sheet?.refresh) sheet.refresh()
  refreshSettings()
}

/** Keeps `items` as `container`'s children, reusing each one's element by key so a focused reply field stays. */
function sync(container, items, key, make, update) {
  const old = container._keyed || new Map()
  const next = new Map()
  let ref = container.firstChild
  for (const it of items) {
    const k = key(it)
    let e = old.get(k)
    if (!e || e._kind !== it.kind) e = make(it)
    e._kind = it.kind
    update(e, it)
    next.set(k, e)
    if (e === ref) ref = ref.nextSibling
    else container.insertBefore(e, ref)
  }
  for (const [k, e] of old) if (next.get(k) !== e) e.remove()
  container._keyed = next
}

const itemKey = (it) => `${it.kind}:${it.id ?? it.key}`

function makeItem(it) {
  switch (it.kind) {
    case 'card': return makeCard()
    case 'group': case 'run': { const g = el('section', `group ${it.kind}`); g.append(el('div', 'ghead'), el('div', 'gbody')); return g }
    default: { const w = el('section', 'ws'); w.append(el('div', 'whead'), el('div', 'wcards')); return w }
  }
}

function updateItem(e, it) {
  switch (it.kind) {
    case 'card': return updateCard(e, it)
    case 'group': return updateGroup(e, it)
    case 'run': return updateRun(e, it)
    case 'bot': return updateBot(e, it)
    default: return updateWorkspace(e, it)
  }
}

// The header: profile, machines, settings; the views; the pills.
function renderHeader() {
  const top = $('#top')
  if (!top._built) {
    top._built = true
    top.innerHTML = `
      <div class="bar">
        <button class="ctl" data-act="profiles">${icon('push-pin')}<span class="label" id="profile-name"></span>${icon('caret-down')}</button>
        <span class="grow"></span>
        <button class="ctl" data-act="machines"><span class="dot" id="mach-dot"></span><span class="label" id="mach-text"></span></button>
        <button class="icon-btn" data-act="usage" aria-label="Account usage">${icon('gauge')}</button>
        <button class="icon-btn" data-act="settings" aria-label="Settings">${icon('gear')}</button>
      </div>
      <div class="seg" id="views" role="tablist"></div>
      <div class="pills" id="pills"></div>`
  }
  const h = S.header, b = S.board
  $('#profile-name').textContent = h.profile?.title || t('All')
  $('[data-act="usage"]').setAttribute('aria-label', t('Account usage'))
  $('[data-act="settings"]').setAttribute('aria-label', t('Settings'))
  $('#mach-dot').className = `dot ${h.machines?.tone || ''}`
  $('#mach-text').textContent = h.machines?.text || ''
  $('[data-act="machines"]').classList.toggle('on', !!h.machines?.picked)
  $('#views').innerHTML = (h.views || []).filter((v) => PHONE_VIEWS.includes(v.id))
    .map((v) => `<button role="tab" aria-selected="${v.id === h.view}" class="${v.id === h.view ? 'on' : ''}" data-act="view" data-view="${v.id}">${esc(v.title)}</button>`).join('')
  if (!finding() && !boardTimer) boardQuery = h.search || ''
  // As on the desktop: an icon with its count or value, the status ones, a divider, the scope ones.
  const pill = (p) => {
    const [ic, tone] = PILL_LOOK[p.key] || ['circle-dashed', 'c-done']
    const n = p.text ?? (p.count ?? '')
    return `<button aria-pressed="${!!p.on}" aria-label="${esc(n === '' ? p.label : `${p.label}, ${n}`)}" data-act="pill" data-key="${p.key}"><span class="pill ${p.on ? 'on' : ''}">${p.slashed ? slashed(icon(ic, tone)) : icon(ic, tone)}${n !== '' ? `<span class="n">${esc(n)}</span>` : ''}</span></button>`
  }
  $('#pills').innerHTML = [b.pills?.status, b.pills?.scope].filter((g) => g?.length).map((g) => g.map(pill).join('')).join('<span class="sep"></span>')
}

function renderStatus() {
  const s = $('#status')
  if (!s || !S.board) return
  if (S.saved) {
    // The saved board: "Updating…" while the engine answers, "Offline · saved 5 min ago" when it can't be reached.
    s.innerHTML = down || live === 'offline'
      ? `<span class="live saved-state" data-saved="offline">${icon('wifi-slash')}${esc(offlineLabel(t, S.saved))}</span>`
      : `<span class="live saved-state" data-saved="updating">${icon('circle-notch', 'spin')}${esc(t('Updating…'))}</span>`
    s.insertAdjacentHTML('beforeend', `<span>${esc(S.board.count || '')}</span>`)
    return
  }
  const state = live === 'live' ? ['ok', t('Live')] : live === 'connecting' ? ['warning', t('Connecting…')] : ['error', t('Offline: reconnecting…')]
  s.innerHTML = `<span class="live"><span class="dot ${state[0]}"></span>${esc(state[1])}</span>
    <button class="quiet" data-act="refresh">${S.board.refreshing ? icon('circle-notch', 'spin') : ''}${esc(S.board.updated || '')}</button>
    <span>${esc(S.board.count || '')}</span>`
}

/** The connection changed: the board's status line, and the Tasks' and an open task's. */
function renderLive() {
  renderStatus()
  if (tab() === 'tasks') renderTasks()
  if (tab() === 'bots') renderBots()
  renderTask()
  drawApp()
}

/** Over saved tasks (`fresh`: the engine's own came): offline since when they were saved, or being read again; else nothing. */
const offlineLine = (fresh, savedAt) => down || live === 'offline'
  ? `<div class="status-line saved-state" data-saved="offline">${icon('wifi-slash')}${esc(savedAt ? offlineLabel(t, savedAt) : t('Offline: reconnecting…'))}</div>`
  : fresh ? '' : `<div class="status-line saved-state" data-saved="updating">${icon('circle-notch', 'spin')}${esc(t('Updating…'))}</div>`

/** The Android app's computer forgot this phone: on every tab, until it is answered. */
const lostBanner = () => !shellApp()?.lost ? '' : `<div class="banner notice"><div>${esc(t('The computer no longer knows this phone, so it sends no notifications here.'))}</div>
    <div class="acts"><button class="btn" data-act="shell-lost">${esc(t('Not now'))}</button><button class="btn primary" data-act="shell-lost" data-on="1">${esc(t('Turn on again'))}</button></div></div>`

/** New screens the app could not load by itself yet. */
const updateLine = () => updateOffered() ? `<button class="banner silence" data-act="web-update"><span class="grow">${esc(t('New screens are ready.'))}</span><span class="dim">${esc(t('Load it'))}</span></button>` : ''

/** First on every tab. */
const banners = () => silenceBanner() + lostBanner() + updateLine()

// Above the cards: status, banners, replies whose chat left, Close merged, Collapse all, the empty state.
function renderTop() {
  const b = S.board
  const board = $('#board')
  if (!board._built) {
    board._built = true
    board.innerHTML = `<div class="status-line" id="status"></div><div id="banners" class="group"></div><div id="items" class="group"></div><div id="empty"></div>`
    renderStatus()
  }
  const parts = [banners()]
  for (const n of [...(b.notices || []), ...(b.staleNote ? [b.staleNote] : [])]) parts.push(`<div class="banner notice">${esc(n)}</div>`)
  if (shellUpdate()) parts.push(`<div class="banner notice"><div>${esc(t('A new version of the Android app is ready.'))}</div>
    <div class="acts"><button class="btn primary" data-act="shell-update">${esc(t('Update'))}</button></div></div>`)
  for (const e of b.errors || []) parts.push(`<div class="banner error">${esc(e)}</div>`)
  for (const o of b.orphans || []) {
    parts.push(`<div class="banner notice"><div><b>${esc(o.title)}</b></div><div>${esc(o.text)}</div>${o.error ? `<div class="c-failed">${esc(o.error)}</div>` : ''}
      <div class="acts"><button class="btn" data-act="copy" data-text="${esc(o.text)}">${esc(t('Copy text'))}</button><button class="btn" data-act="discard" data-id="${esc(o.id)}">${esc(t('Discard'))}</button></div></div>`)
  }
  const tools = []
  if (b.closeMerged) tools.push(`<button class="quiet" data-act="close-open">${icon('broom')}${esc(b.closeMerged.text)}</button>`)
  if (b.collapseAll) tools.push(`<button class="quiet" data-act="toggle-all">${icon(b.collapseAll.allCollapsed ? 'caret-right' : 'caret-down')}${esc(b.collapseAll.label)}</button>`)
  if (b.showOlder) tools.push(`<button class="quiet" data-act="show-older" data-on="${b.showOlder.on}">${icon('clock')}${esc(b.showOlder.text)}</button>`)
  if (tools.length) parts.push(`<div class="status-line">${tools.join('')}</div>`)
  $('#banners').innerHTML = parts.join('')
  $('#empty').innerHTML = !b.loaded ? `<div class="empty">${icon('circle-notch', 'spin')}<span>${esc(t('loading…'))}</span></div>`
    : b.empty ? `<div class="empty"><span>${esc(b.empty.text)}</span>${b.empty.kind !== 'plain' ? `<button class="btn" data-act="profile" data-id="">${esc(t('Show all'))}</button>` : ''}</div>`
      : group((b.unshown || []).map((c) => row(c.name, { icon: c.kind === 'bot' ? 'robot' : 'folder', act: 'file', data: { key: c.key }, end: icon('folder-dashed', 'mark') })), { title: t('Not shown in this view') })
}

// MARK: The tabs, a floating pill or a rail: Agents (the board), Tasks, Bots and Inbox, kept per phone, each tab where it was scrolled.
// Tasks and the Inbox have their switch in Settings, the computer's; Bots shows while a computer has a bot (`tasksOn`,
// `botsOn` and `inboxOff` keep them for the next start); with none of them there are no tabs and only the board.

const shownTabs = () => ['agents', ...(store.get('tasksOn', false) ? ['tasks'] : []), ...(store.get('botsOn', false) ? ['bots'] : []), ...(store.get('inboxOff', false) ? [] : ['inbox'])]
const tab = () => { const name = store.get('tab', 'agents'); return shownTabs().includes(name) ? name : 'agents' }
const tabScroll = {}
function setTab(name) {
  if (tab() === name && document.documentElement.classList.contains(`tab-${name}`)) return
  closeFind()
  if (!covered()) tabScroll[tab()] = scrollY
  store.set('tab', name)
  tabClass()
  renderTabs()
  showTabs()
  if (tab() === 'inbox') renderInbox()
  if (tab() === 'tasks') renderTasks()
  if (tab() === 'bots') renderBots()
  if (!covered()) requestAnimationFrame(() => scrollTo(0, tabScroll[name] || 0))
}

const tabClass = () => { for (const name of ['tasks', 'bots', 'inbox']) document.documentElement.classList.toggle(`tab-${name}`, tab() === name) }

/** An `inbox` or `tasks` line: that tab's switch, turned here or on another phone. A `state` line: some bot, or none. */
function followTab(name, on) {
  if (!on && store.get('tab', 'agents') === name) setTab('agents')
  if (on === shownTabs().includes(name)) return
  if (name === 'inbox') store.set('inboxOff', !on); else store.set(`${name}On`, on)
  setTab(store.get('tab', 'agents')) // `#inbox` opened before this line came
}

function renderTabs() {
  document.documentElement.classList.toggle('no-tabs', shownTabs().length < 2)
  const bar = $('#tabs')
  if (!bar._built) {
    bar._built = true
    // The pill has room for a short word: pt-BR's "Caixa de entrada" is "Entrada" here (the name read aloud stays whole).
    bar.innerHTML = [['agents', icon('kanban') + icon('kanban-fill'), t('Agents')], ['tasks', icon('list-checks') + icon('list-checks-fill'), t('Tasks')],
      ['bots', icon('robot') + icon('robot-fill'), t('Bots')], ['inbox', icon('tray') + icon('tray-fill'), t('Inbox (tab)').replace(' (tab)', '')]].map(([id, ics, label]) =>
      `<button data-act="tab" data-tab="${id}"><span class="tab-mark"><span class="tab-ic">${ics}</span>${id === 'agents' ? '' : '<span class="badge" hidden></span>'}</span><span class="tab-label">${esc(label)}</span></button>`).join('')
    bar.setAttribute('aria-label', t('Tabs'))
    buildFind()
    new ResizeObserver(placeTabs).observe($('#dock')) // back from a chat or Settings
    document.fonts.addEventListener('loadingdone', placeTabs)
  }
  for (const b of bar.querySelectorAll('button')) {
    b.hidden = !shownTabs().includes(b.dataset.tab)
    const on = b.dataset.tab === tab()
    b.classList.toggle('on', on)
    if (on) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current')
  }
  for (const [id, label, n] of [['tasks', t('Tasks'), tasksWaiting()], ['bots', t('Bots'), botsWaiting()], ['inbox', t('Inbox'), inboxWaiting()]]) {
    const b = $(`[data-tab="${id}"]`, bar), badge = $('.badge', b)
    badge.hidden = !n
    badge.textContent = shortCount(n)
    b.setAttribute('aria-label', n ? `${label}, ${t('Waiting on you · %d', n)}` : label)
  }
  renderFind()
  placeTabs()
}

// The search of the open tab: a round button beside the tabs; while the person types, its field takes their line. The words
// stay when the field closes, and the button shows that they filter the list.

let boardQuery = '', boardTimer = 0
const SEARCH = {
  agents: { hint: () => S.header?.searchPlaceholder || t('Search'), query: () => boardQuery, search: (text) => {
    boardQuery = text
    clearTimeout(boardTimer)
    boardTimer = setTimeout(() => { boardTimer = 0; send('board.search', { text }) }, 150)
  } },
  tasks: { hint: () => t('Search tasks'), query: tasksQuery, search: searchTasks },
  bots: { hint: () => t('Search bots'), query: botsQuery, search: searchBots },
}
const finding = () => $('#dock').classList.contains('finding')

function buildFind() {
  $('#dock').insertAdjacentHTML('beforeend', `<button id="find" data-act="find">${icon('magnifying-glass')}</button>
    <div id="find-bar" role="search"><div class="search">${icon('magnifying-glass')}<input id="search" type="search" enterkeyhint="search" autocomplete="off"><button class="icon-btn clear" data-act="find-clear" aria-label="${esc(t('Clear'))}">${icon('x')}</button></div>
      <button class="icon-btn" data-act="find-close" aria-label="${esc(t('Close search'))}">${icon('caret-down')}</button></div>`)
  const bar = $('#find-bar'), input = $('#search')
  input.addEventListener('input', () => { $('.clear', bar).classList.toggle('hide', !input.value); SEARCH[tab()].search(input.value) })
  input.addEventListener('keydown', (e) => {
    if (e.isComposing || (e.key !== 'Enter' && e.key !== 'Escape')) return
    e.preventDefault()
    closeFind()
    if (e.key === 'Escape') $('#find').focus()
  })
  bar.addEventListener('mousedown', (e) => { if (e.target !== input) e.preventDefault() }) // its buttons keep the keyboard up
  // A tap on the list closes the field; another app coming to the front does not (the field is still the active element).
  bar.addEventListener('focusout', (e) => { if (!bar.contains(e.relatedTarget) && document.activeElement !== input) closeFind() })
}

function renderFind() {
  const s = SEARCH[tab()], button = $('#find')
  if (!s) return // the Inbox has no search: its place stays, so the tabs do not move
  const words = s.query().trim()
  button.classList.toggle('on', !!words)
  button.setAttribute('aria-label', words ? t('Searching for “%@”', words) : s.hint())
}

function openFind() {
  const s = SEARCH[tab()], input = $('#search')
  input.value = s.query()
  input.placeholder = s.hint()
  input.setAttribute('aria-label', s.hint())
  $('#find-bar .clear').classList.toggle('hide', !input.value)
  $('#dock').classList.add('finding')
  input.focus() // in the tap itself: iOS opens the keyboard only then
}

function closeFind() {
  if (!finding()) return
  $('#dock').classList.remove('finding')
  $('#search').blur()
  renderFind()
}

/** The rail or the pill; the pill's width, the same whichever tab is open (room for its longest name, in a smaller size when
 *  the phone is narrow, never under 12px); and what the tabs and the search cover. */
function placeTabs() {
  const root = document.documentElement, bar = $('#tabs'), dock = $('#dock')
  // The keyboard makes a phone's window short too: while a field has it, the pill stays.
  const typing = document.activeElement?.matches('input, textarea')
  const rail = innerWidth >= 600 || (innerHeight <= 500 && !typing)
  root.classList.toggle('rail', rail)
  if (!dock.offsetHeight) return // under a chat or Settings
  if (!rail && bar.offsetHeight) {
    const labels = [...bar.querySelectorAll('button:not([hidden]) .tab-label')]
    const widest = () => Math.max(...labels.map((l) => l.scrollWidth)) + 1
    bar.style.removeProperty('--tab-text')
    const room = dock.clientWidth - 138 - 44 * (labels.length - 1) // what style.css gives the rest of the line at its narrowest
    if (widest() > room) bar.style.setProperty('--tab-text', `${Math.max(12, Math.floor(parseFloat(getComputedStyle(labels[0]).fontSize) * room / widest() * 10) / 10)}px`)
    bar.style.setProperty('--tab-name', `${widest()}px`)
    bar.style.setProperty('--tab-n', labels.length)
  }
  root.style.setProperty('--tabs-cover', `${dock.offsetHeight + 8}px`)
}

// The pill hides while the person reads down a list. Only their own scroll counts: rows arriving above, a tab's kept place
// and TalkBack move the page too.
let nav = { hidden: false, travel: 0 }, navY = 0, navWidth = innerWidth, scrolling = false
function setNav(next) {
  nav = next
  document.documentElement.classList.toggle('nav-hidden', nav.hidden)
}
function showTabs() { scrolling = false; setNav({ hidden: false, travel: 0 }) }
const atListEnd = () => scrollY <= 0 || scrollY >= document.documentElement.scrollHeight - innerHeight - 1
for (const type of ['touchmove', 'wheel', 'keydown']) addEventListener(type, () => { scrolling = true }, { passive: true })
addEventListener('scrollend', () => { scrolling = false })
addEventListener('scroll', () => {
  const delta = scrollY - navY, end = atListEnd()
  navY = scrollY
  if (scrolling || end) setNav(navHiding(nav, delta, end))
}, { passive: true })
addEventListener('resize', () => {
  placeTabs()
  if (innerWidth !== navWidth || atListEnd()) showTabs()
  navWidth = innerWidth
})
// Rows that go or shrink can put the end where the page already is, with no scroll to say so.
new ResizeObserver(() => { if (atListEnd()) setNav({ hidden: false, travel: 0 }) }).observe(document.body)
addEventListener('focusout', () => setTimeout(placeTabs, 300)) // the keyboard has gone by then

// MARK: Cards

function makeCard() {
  const c = el('article', 'card')
  c.append(el('div', 'main'))
  return c
}

function updateCard(e, c) {
  e.dataset.id = c.id
  e.classList.toggle('stale', !!c.stale)
  const { draft, ...rest } = c
  const sig = JSON.stringify(rest)
  if (e._sig !== sig) { e._sig = sig; e._item = c; e.firstChild.innerHTML = cardHtml(c) }
  e._item = c
  syncReply(e, c)
}

function cardHtml(c) {
  const st = c.status || 'done'
  let h = `<div class="row1"><span class="st c-${st}">${icon(STATUS_ICON[st] || 'check-circle', st === 'working' ? 'spin' : '')}</span>
    <div class="title ${c.strong || st === 'working' ? 'strong' : ''} ${st === 'done' ? 'done' : ''}">${c.homeChat ? icon('house') : ''}${c.forked ? icon('git-fork') : ''}${esc(c.title)}</div>
    ${c.time ? `<span class="time">${esc(c.time)}</span>` : ''}${noProfileMark(c)}
    <button class="icon-btn more" data-act="card-menu" aria-label="${esc(t('Actions'))}">${icon('dots-three')}</button></div>`
  if (c.message && !silentReply(c.message)) h += `<div class="msg ind">${esc(c.message)}</div>`
  // Text only: a tap on it opens the chat like the rest of the card (a full-width button here caught taps meant for the
  // card). Reply… fills the field with it.
  if (c.suggestion) h += `<div class="sugg ind" aria-label="${esc(t('Suggested reply: %@', c.suggestion))}">↳ <span>${esc(c.suggestion.replace(/\n/g, ' '))}</span></div>`
  const where = []
  if (c.avatar) where.push(avatarHtml(c.avatar))
  if (c.projectLine) where.push(`<span class="proj">${esc(c.projectLine)}</span>`)
  if (c.host) where.push(`<span class="chip">${c.stale ? icon('wifi-slash', 'c-failed') : ''}${esc(c.host)}</span>`)
  where.push(...(c.prs || []).map(prHtml))
  if (where.length) h += `<div class="where ind">${where.join('')}</div>`
  const how = []
  if (c.showStatus) how.push(`<span class="label c-${st}">${esc(c.statusLabel)}</span>`)
  if (c.tail) how.push(`<span>${esc(c.tail)}</span>`)
  if (c.children) {
    const k = c.children
    let s = `${icon('git-branch')} ${esc(t(k.count > 1 ? '%d children' : '%d child', k.count))}`
    for (const [tone, n, key] of [['waiting', k.waiting, k.waiting > 1 ? '%d need you' : '%d needs you'], ['failed', k.failed, '%d failed'], ['working', k.working, '%d running'], ['unread', k.unread, '%d unread']]) {
      if (n > 0) s += ` <span class="label c-${tone}">· ${esc(t(key, n))}</span>`
    }
    how.push(`<span>${s}</span>`)
  }
  if (c.mark) how.push(`<span class="mark ${c.mark.queued ? 'queued' : ''}" title="${esc(c.mark.tooltip)}">${icon('check')} ${esc(c.mark.text)}</span>`)
  if (c.replyButton) how.push(`<button class="quiet" data-act="reply">${icon('arrow-bend-up-left')}${esc(t('Reply'))}</button>`)
  if (c.answerInOrca) how.push(`<button class="quiet c-waiting" data-act="open">${icon('arrow-up-right')}${esc(t('Answer in Orca'))}</button>`)
  if (how.length) h += `<div class="how ind">${how.join('')}</div>`
  const lines = []
  if (c.parent) lines.push(`<span>${esc(c.parent.before)}<b>${esc(c.parent.label)}</b>${esc(c.parent.after)}</span>`)
  if (c.fork) lines.push(`<span>${icon('git-fork')} ${esc(c.fork)}</span>`)
  if (c.stale) lines.push(`<span>${esc(c.stale)}</span>`)
  if (lines.length) h += `<div class="lines ind">${lines.join('')}</div>`
  return h
}

/** The mark of a project or bot that is in no profile (the engine says so): a tap opens the profiles to file it in. */
const noProfileMark = (it) => !it.noProfile ? ''
  : `<button class="icon-btn np" data-act="file" data-key="${esc(it.profileKey ?? it.key)}" aria-label="${esc(t('In no profile'))}">${icon('folder-dashed')}</button>`

function avatarHtml(a) {
  if (a.kind === 'image' && a.path) return `<img class="avatar" alt="" src="/avatars/${esc(a.path.split('/').pop())}">`
  if (a.mascot) return mascotHtml(a, 'avatar')
  if (a.kind === 'emoji') return `<span class="avatar">${esc(a.text)}</span>`
  return `<span class="avatar avatar-${AVATAR_TINT[(a.color || 0) % 6]}">${esc(a.text)}</span>`
}

function prHtml(p) {
  const ic = p.state === 'draft' ? 'circle-dashed' : p.state === 'merged' ? 'git-merge' : 'git-pull-request'
  const final = p.state === 'merged' || p.state === 'closed'
  let h = `<a class="pr c-${p.state === 'closed' ? 'failed' : p.state} ${p.state}" href="${esc(p.url)}" target="_blank" rel="noopener noreferrer" data-act="link">${icon(ic)}<span class="n">#${p.number}</span>`
  if (p.state !== 'unknown' && !final && p.ci !== 'none') h += icon(p.ci === 'passing' ? 'check' : p.ci === 'failing' ? 'x' : 'clock', p.ci === 'passing' ? 'c-passing' : p.ci === 'failing' ? 'c-failed' : 'c-working')
  if (p.state !== 'unknown' && !final && p.review !== 'none') h += icon(p.review === 'approved' ? 'seal-check' : p.review === 'changesRequested' ? 'chat-circle-dots' : 'eye', p.review === 'approved' ? 'c-passing' : p.review === 'changesRequested' ? 'c-waiting' : 'c-done')
  return h + '</a>'
}

// MARK: The reply field (kept across states, so typing and the keyboard survive every update)

const wantFocus = new Set()

function syncReply(card, c) {
  let box = card._reply
  if (!c.draft) { if (box) { box.remove(); card._reply = null } return }
  if (!box) { box = makeReply(c.id); card.append(box); card._reply = box }
  const d = c.draft
  const ta = box._ta
  if (box._rev !== d.rev) {
    box._rev = d.rev; ta.value = d.text || ''
    if (box._pick) { box._pick = false; ta.focus(); ta.select() }
  }
  ta.placeholder = d.placeholder || ''
  ta.disabled = !d.editable
  const ghost = box._ghost
  ghost.classList.toggle('hide', !(d.ghost && !ta.value))
  ghost.innerHTML = d.ghost ? `↳ <span>${esc(d.ghost.replace(/\n/g, ' '))}</span>` : ''
  box._notes.innerHTML = [d.queueNote && `<div class="note">${esc(d.queueNote)}</div>`, d.outdated && `<div class="note err">${esc(d.outdated)}</div>`,
    d.error && `<div class="note err">${esc(d.error)}</div>`].filter(Boolean).join('')
  box._send.innerHTML = `${icon('paper-plane-right')}${esc(d.send || t('Send'))}`
  box._send.disabled = !(d.canSend || (d.editable && !d.sending && ta.value.trim()))
  box._cancel.disabled = !!d.sending
  if (wantFocus.has(c.id)) {
    wantFocus.delete(c.id)
    ta.focus()
    if (d.selectAll) ta.select()
    box.scrollIntoView({ block: 'nearest' })
  }
}

function makeReply(agentId) {
  const box = el('div', 'reply')
  box.innerHTML = `<textarea rows="3" enterkeyhint="enter"></textarea><button class="quiet ghost hide" data-act="ghost"></button><div class="notes"></div>
    <div class="acts"><button class="btn" data-act="reply-cancel">${esc(t('Cancel'))}</button><button class="btn primary" data-act="reply-send"></button></div>`
  box._ta = $('textarea', box); box._ghost = $('.ghost', box); box._notes = $('.notes', box)
  box._send = $('[data-act="reply-send"]', box); box._cancel = $('[data-act="reply-cancel"]', box)
  let timer
  const flush = () => { clearTimeout(timer); timer = null; send('reply.setText', { agentId, text: box._ta.value }) }
  box._flush = () => { if (timer) flush() }
  box._ta.addEventListener('input', () => {
    box._ghost.classList.add('hide')
    box._send.disabled = !box._ta.value.trim()
    clearTimeout(timer)
    timer = setTimeout(flush, 150)
  })
  box._ta.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) { e.preventDefault(); sendReply(box, agentId) }
    if (e.key === 'Escape') act('reply.cancel', { agentId })
  })
  return box
}

function sendReply(box, agentId) {
  box._flush()
  send('reply.setText', { agentId, text: box._ta.value })
  act('reply.send', { agentId })
}

// MARK: Projects, Runs, bots

/** A workspace's header: icon, the name on one line (ellipsis), time and ⋯; under the name the machine, pull requests and
 *  notes (these may wrap onto a second line, the name never does). */
function wsHead(w) {
  const ic = w.icon === 'main' ? 'house' : w.icon === 'bot' ? 'folder' : 'git-branch'
  const sub = [`<span class="chip">${w.stale ? icon('wifi-slash', 'c-failed') : ''}${esc(w.host)}</span>`, ...(w.prs || []).map(prHtml),
    w.kanban ? `<span class="chip">${icon('kanban')}${esc(w.kanban)}</span>` : '', w.foreignParent ? `<span>${esc(w.foreignParent)}</span>` : '',
    w.empty ? `<span>${esc(w.empty)}</span>` : ''].join('')
  return `${icon(ic)}<span class="wtext"><span class="name">${esc(w.name)}</span><span class="sub">${sub}</span></span>
    <span class="time">${esc(w.time || '')}</span>${noProfileMark(w)}
    <button class="icon-btn more" data-act="ws-menu" aria-label="${esc(t('Actions'))}">${icon('dots-three')}</button>`
}

function updateWorkspace(e, w) {
  e.dataset.ws = w.id
  e._item = w
  const head = e.firstChild
  head.className = `whead ${w.unread ? 'unread' : ''}`
  head.dataset.act = 'ws-open'
  head.innerHTML = wsHead(w)
  sync(e.lastChild, w.cards || [], itemKey, makeCard, updateCard)
}

/** Status counts as small tokens (icon and number); the engine's full phrase is the tooltip and the spoken label. */
function countsHtml(counts) {
  return (counts || []).length ? `<span class="counts">${counts.map((c) => `<span class="cnt c-${c.status}" title="${esc(c.label)}" role="img" aria-label="${esc(c.label)}">${icon(STATUS_ICON[c.status] || 'check-circle')}${shortCount(c.count)}</span>`).join('')}</span>` : ''
}

/** A group's or run's header: the name on one line (ellipsis); under it the counts and one short meta line. */
function headHtml(open, name, counts, meta) {
  return `${icon(open ? 'caret-down' : 'caret-right', 'caret')}<span class="gtext"><span class="name">${esc(name)}</span>
    <span class="sub">${counts}<span class="meta">${meta}</span></span></span>`
}

function updateGroup(e, g) {
  const head = e.firstChild
  head.dataset.act = 'group'
  head.dataset.key = g.key
  head.setAttribute('aria-expanded', g.open)
  const machines = machinesLabel(g.hosts, (n) => t('%d machines', n))
  head.innerHTML = headHtml(g.open, g.name, g.open ? '' : countsHtml(g.counts), esc([machines, g.meta].filter(Boolean).join(' · '))) + noProfileMark(g)
  sync(e.lastChild, g.children || [], itemKey, makeItem, updateItem)
}

function updateBot(e, b) {
  e._item = b
  const head = e.firstChild
  head.className = `whead ${b.unread ? 'unread' : ''}`
  head.dataset.act = 'bot'
  head.dataset.key = b.key
  head.dataset.open = b.open
  head.innerHTML = `${icon(b.open ? 'caret-down' : 'caret-right', 'caret')}${avatarHtml(b.avatar || {})}<span class="wtext"><span class="name">${esc(b.name)}</span>
    <span class="sub"><span class="chip">${esc(b.host)}</span>${countsHtml(b.counts)}</span></span><span class="time">${esc(b.time || '')}</span>${noProfileMark(b)}`
  const cards = e.lastChild
  sync(cards, [...(b.cards || []), ...(b.more ? [{ kind: 'more', key: b.expandKey, more: b.more }] : [])], itemKey,
    (it) => it.kind === 'more' ? el('button', 'quiet') : makeCard(),
    (x, it) => {
      if (it.kind !== 'more') return updateCard(x, it)
      x.dataset.act = 'bot-more'; x.dataset.key = it.key; x.textContent = it.more.text
    })
}

function updateRun(e, r) {
  const head = e.firstChild
  head.dataset.act = 'group'
  head.dataset.key = r.key
  head.innerHTML = headHtml(r.open, r.title, countsHtml(r.counts), `${r.review ? `<span class="c-unread">${esc(r.review)}</span> · ` : ''}${esc(r.time || '')}`)
  const parts = []
  if (r.open && r.coordinator) parts.push(r.coordinator)
  if (r.open && r.tasksLabel) parts.push({ kind: 'label', key: r.key, text: r.tasksLabel })
  if (r.open) for (const task of r.tasks || []) parts.push({ ...task, kind: 'task' })
  if (r.open && r.more) parts.push({ kind: 'more', key: r.key, more: r.more })
  if (r.open && r.empty) parts.push({ kind: 'label', key: r.key + ':empty', text: r.empty })
  sync(e.lastChild, parts, itemKey, (it) => it.kind === 'card' ? makeCard() : el(it.kind === 'more' ? 'button' : 'div'), (x, it) => {
    if (it.kind === 'card') return updateCard(x, it)
    if (it.kind === 'label') { x.className = 'label-row'; x.textContent = it.text; return }
    if (it.kind === 'more') { x.className = 'quiet'; x.dataset.act = 'run-more'; x.dataset.key = it.key; x.textContent = it.more.text; return }
    x.className = `task ${it.muted ? 'muted' : ''}`
    x.dataset.act = 'task'
    x.dataset.ws = it.workspaceId || ''
    x.innerHTML = `<div class="t"><span class="c-${it.status}">${icon(STATUS_ICON[it.status] || 'check-circle', it.status === 'working' ? 'spin' : '')}</span>
      <span class="${it.strong ? 'strong' : ''}">${esc(it.title)}</span><span class="time mono dim">${esc(it.time || '')}</span>${noProfileMark(it)}</div>
      <div class="sub"><span class="label">${esc(it.label)}</span>${it.model ? ` · ${esc(it.model)}` : ''}${it.where ? ` · ${esc(it.where)}` : ''}</div>
      ${it.note ? `<div class="sub">${esc(it.note)}</div>` : ''}${(it.prs || []).length ? `<div class="sub where">${it.prs.map(prHtml).join('')}</div>` : ''}`
  })
}

// MARK: Sheets

let sheet = null

// Android's back closes an open sheet first: a sheet adds a history entry, which back (or closing it) takes away.
let sheetEntry = false, backPending = false, afterBack = []

/** Runs `fn` once a closed sheet's history entry is gone, so a navigation never lands on it. */
function whenSettled(fn) { if (sheetEntry || backPending) afterBack.push(fn); else fn() }

function openSheet(title, build, refresh, subtitle) {
  if (!sheetEntry) { history.pushState({ sheet: true }, '', location.href); sheetEntry = true }
  const layer = $('#sheet-layer')
  const box = el('div', 'sheet')
  box.setAttribute('role', 'dialog')
  box.setAttribute('aria-label', title)
  sheet?.off?.()
  layer.replaceChildren(box)
  layer.hidden = false
  layer.removeAttribute('style')
  sheet = { box, refresh: refresh ? () => refresh(box) : null, onClose: null }
  sheet.off = initSheetDrag(box, { backdrop: layer, onDismiss: closeSheet })
  box.innerHTML = sheetHead(title, subtitle)
  build(box)
  return sheet
}

const sheetHead = (title, subtitle) => `<div class="grab"></div><h2>${esc(title)}</h2>${subtitle ? `<p class="subtitle">${esc(subtitle)}</p>` : ''}`

function closeSheet(fromBack = false) {
  const s = sheet
  sheet = null
  if (fromBack === true) sheetEntry = false
  // Closed by a tap: take its history entry away, unless another sheet opens at once (it keeps the entry).
  else setTimeout(() => { if (!sheet && sheetEntry) { sheetEntry = false; backPending = true; history.back() } }, 0)
  s?.off?.()
  $('#sheet-layer').hidden = true
  $('#sheet-layer').removeAttribute('style')
  $('#sheet-layer').replaceChildren()
  s?.onClose?.()
}

// MARK: Grouped rows (every sheet and the settings screens; the hfps kit's settings pattern)

/** One row of a grouped list. What it gets decides its kind: `on` a switch (the whole row toggles); `checked`
 *  (true or false) one choice of a group, the selected one checked (`many`: several can be); `to` a settings screen (value, chevron);
 *  otherwise an action (leading icon, no mark), red with `danger`, in the link colour with `link`. `lead` is HTML
 *  in the icon's place (a status dot), `end` HTML after the value; a row with neither `act`, `to` nor `on` only shows (label, value). */
function row(label, { sub, act: a, data = {}, icon: ic, lead, checked, many, on, value, valueKey, to, end, danger, link, disabled } = {}) {
  const attrs = Object.entries(data).map(([k, v]) => ` data-${k}="${esc(v)}"`).join('')
  const sw = on !== undefined, choice = checked !== undefined
  const tag = a || to || sw ? 'button' : 'div'
  const cls = ['opt', ic || lead ? 'has-icon' : '', danger ? 'danger' : '', link ? 'link' : ''].filter(Boolean).join(' ')
  const role = sw ? ` role="switch" aria-checked="${!!on}"` : choice ? ` role="menuitem${many ? 'checkbox' : 'radio'}" aria-checked="${!!checked}"` : ''
  const val = value != null || valueKey ? `<span class="val"${valueKey ? ` data-value="${valueKey}"` : ''}>${esc(value ?? '')}</span>` : ''
  const trail = sw ? '<span class="switch" aria-hidden="true"></span>' : choice ? (checked ? icon('check', 'check') : '<span class="check"></span>')
    : to ? val + icon('caret-right', 'mark') : val + (end || '')
  return `<${tag} class="${cls}"${to ? ` data-act="set-go" data-screen="${to}"` : a ? ` data-act="${a}"` : ''}${attrs}${role}${disabled ? ' disabled' : ''}>` +
    `${lead || (ic ? icon(ic, 'lead') : '')}<span class="grow"><span class="label">${esc(label)}</span>${sub ? `<span class="sub">${esc(sub)}</span>` : ''}</span>${trail}</${tag}>`
}

/** A group: its eyebrow heading, the card of rows, footer notes under it. Nothing when it has no rows. */
function group(rows, { title, note, warn } = {}) {
  const html = [].concat(rows).filter(Boolean).join('')
  if (!html) return ''
  const notes = [].concat(note || []).filter(Boolean)
  return `${title ? `<div class="eyebrow">${esc(title)}</div>` : ''}<div class="list">${html}</div>${notes.map((n) => `<p class="note ${warn ? 'warn' : ''}">${esc(n)}</p>`).join('')}`
}

const note = (text, warn) => text ? `<p class="note ${warn ? 'warn' : ''}">${esc(text)}</p>` : ''

function profilesSheet() {
  const p = S.profiles || {}
  openSheet(t('Profiles'), (box) => {
    box.insertAdjacentHTML('beforeend', group([row(t('All'), { act: 'profile', data: { id: '' }, checked: !p.active }),
      ...(p.list || []).map((x) => row(x.name, { act: 'profile', data: { id: x.id }, checked: p.active === x.id })),
      p.unfiled ? row(t('No profile · %d', p.unfiled), { act: 'profile', data: { id: 'no-profile' }, checked: p.active === 'no-profile' }) : ''],
    { note: t('Here you add a project or bot to a profile, or take it out: tap its dashed folder, or Profiles in its ⋯. To create, rename or delete a profile, use Orca Agents on the computer.') }))
  })
}

/** The profiles, a switch each: which ones hold this project or bot. It follows the engine, so another phone's change shows. */
function filingSheet(key) {
  const name = (S.profiles?.candidates || []).find((c) => c.key === key)?.name || t('Profiles')
  let drawn
  const draw = (box) => {
    const html = group((S.profiles?.list || []).map((p) => row(p.name, { act: 'file-in', data: { id: p.id, key }, on: p.members.includes(key) })),
      { title: t('Put in a profile'), note: t('To create, rename or delete a profile, use Orca Agents on the computer.') })
    if (html === drawn) return
    drawn = html
    const focus = document.activeElement?.closest('.sheet [data-act="file-in"]')?.dataset.id
    box.innerHTML = sheetHead(name) + html
    if (focus) [...box.querySelectorAll('[data-act="file-in"]')].find((b) => b.dataset.id === focus)?.focus()
  }
  openSheet(name, draw, draw)
}
const profilesRow = (it) => it.profileKey && S.profiles?.list?.length ? row(t('Profiles'), { icon: 'folder', act: 'file', data: { key: it.profileKey } }) : ''

function machinesSheet() {
  openSheet(t('Machines'), (box) => {
    const m = S.machines || {}
    const picked = (m.hosts || []).find((h) => h.picked)
    box.insertAdjacentHTML('beforeend', group([row(t('All machines'), { act: 'host', data: { host: '' }, checked: !picked }),
      ...(m.hosts || []).map((h) => row(h.label, { act: 'host', data: { host: h.label }, checked: !!h.picked, lead: `<span class="lead"><span class="dot ${esc(h.state)}"></span></span>`,
        sub: [h.line, h.statusText].filter(Boolean).join(' · ') }))]))
  }, null, S.machines?.linked)
}

/** What is left of each account's plan limits, over every computer (docs/phone.md, "Usage of each account"): what the
 *  computers already have, and read again only when the person asks. */
function usageSheet() {
  readUsage(openSheet(t('Account usage'), (box) => box.insertAdjacentHTML('beforeend', `<div class="usage-all" aria-live="polite"><div class="empty">${icon('circle-notch', 'spin')}<span>${esc(t('Loading account usage…'))}</span></div></div>`)), false)
}

async function readUsage(s, refresh) {
  const box = s?.box.querySelector('.usage-all')
  if (!box || s.reading) return
  s.reading = true
  if (refresh) usageHead(box, true)
  const r = await send('usage.accounts', { refresh })
  s.reading = false
  if (sheet !== s) return
  if (r.ok) s.usage = r.result
  const u = s.usage || { accounts: [], missing: [] }
  const computers = (a) => a.computers.map((c) => c.active ? c.host : t('%@ (saved, not in use)', c.host)).join(' · ')
  const age = (a) => a.at ? t('Read %@', agoLabel(t, a.at)) : ''
  box.innerHTML = '<div class="usage-head"></div>' + (r.ok ? '' : note(r.error?.message || t('Not connected'), true)) +
    u.accounts.map((a) => group([row(usageAccountLabel(a.account, a.provider, t), { sub: [agentName(a.provider), computers(a)].join(' · ') }), ...usageRows(a.windows, t)],
      { note: a.windows.length ? [age(a), usageNote(a, t)] : [usageNote(a, t) || t('Not read yet: tap Refresh usage.')] })).join('') +
    (r.ok && !u.accounts.length ? note(t("No computer gave an account's usage.")) : '') +
    group(u.missing.map((m) => row(m.host, { sub: m.reason })), { title: t('Computers without usage') })
  usageHead(box, false)
}

/** The sheet's first row: refresh, or the refresh going on. */
function usageHead(box, busy) {
  const had = box.querySelector('.usage-head').contains(document.activeElement)
  box.querySelector('.usage-head').innerHTML = group(row(t(busy ? 'Refreshing usage…' : 'Refresh usage'), { act: 'usage-refresh', link: true, disabled: busy, lead: `<span class="lead">${icon(busy ? 'circle-notch' : 'arrow-clockwise', busy ? 'spin' : '')}</span>` }))
  if (had && !busy) box.querySelector('.usage-head button').focus()
}

function cardMenu(c) {
  openSheet(c.title, (box) => {
    box.insertAdjacentHTML('beforeend', group([
      c.chat ? row(t('Open chat'), { icon: 'chat-circle', act: 'chat-id', data: { id: c.id } }) : '',
      c.mobile ? row(t('Open in Orca mobile'), { icon: 'arrow-square-out', act: 'open-id', data: { id: c.id } }) : '',
      c.canReply ? row(t('Reply…'), { icon: 'arrow-bend-up-left', act: 'reply-id', data: { id: c.id } }) : '',
      c.agentKind === 'chat' ? renameRow(c.rename, 'rename-id', { id: c.id }) : '',
      c.canMarkRead ? row(t('Mark workspace as read'), { icon: 'envelope-simple-open', act: 'mark-read', data: { ws: c.workspaceId } }) : '',
      profilesRow(c),
      c.sessionRef ? row(t('Copy Orca session id'), { icon: 'copy', act: 'copy', data: { text: c.sessionRef } }) : '',
    ]) || note(t('Nothing to do here.')))
  }, null, [c.projectLine, c.host].filter(Boolean).join(' · '))
}

/** Rename…, off with the engine's reason when the computer can't (a card's menu and the chat's). */
const renameRow = (r, a, data) => r ? row(t('Rename…'), { icon: 'pencil-simple', act: a, data, disabled: !r.available, sub: r.available ? '' : r.help }) : ''

/** The new title, from a card or the open chat. The engine puts it on the board (and the old one back when the computer
 *  refuses); `show` does the same for the chat's header. */
function renameSheet({ id, title }, show = () => {}) {
  openSheet(t('Rename chat'), (box) => {
    box.insertAdjacentHTML('beforeend', `<form><div class="list"><div class="field tk-name"><label for="rename">${esc(t('Chat title'))}</label><input id="rename" maxlength="200" autocomplete="off" enterkeyhint="done" value="${esc(title)}"></div></div>
      <div class="acts"><button type="button" class="btn" data-act="sheet-cancel">${esc(t('Cancel'))}</button><button class="btn primary">${esc(t('Save'))}</button></div></form>`)
    $('form', box).addEventListener('submit', async (e) => {
      e.preventDefault()
      const name = $('input', box).value.trim()
      if (!name) return
      closeSheet()
      if (name === title) return
      show(name)
      if (!(await act('agent.rename', { agentId: id, title: name })).ok) show(title)
    })
    $('input', box).focus()
    $('input', box).select()
  })
}

function wsMenu(w) {
  openSheet(w.name, (box) => {
    box.insertAdjacentHTML('beforeend', (group([
      w.mobile ? row(t('Open in Orca mobile'), { icon: 'arrow-square-out', act: 'ws-open-id', data: { ws: w.id } }) : '',
      w.newChat ? row(t('New chat'), { icon: 'plus', act: 'chat-new', data: { ws: w.id } }) : '',
      w.canMarkRead ? row(t('Mark workspace as read'), { icon: 'envelope-simple-open', act: 'mark-read', data: { ws: w.id } }) : '',
      profilesRow(w),
    ]) + group(w.canClose ? row(t('Close worktree…'), { icon: 'trash', act: 'close-one', data: { ws: w.id }, danger: true }) : '')) || note(t('Nothing to do here.')))
  }, null, w.host)
}

function recentSheet() {
  openSheet(t('Recent period'), (box) => {
    const cur = S.settings?.values?.recentDays
    box.insertAdjacentHTML('beforeend', group((S.board.recentPeriods || []).map((d) => row(d === 1 ? t('1 day') : t('%d days', d), { act: 'recent-days', data: { days: d }, checked: d === cur }))))
  })
}

// Close merged worktrees: the engine's dialog (`close`), as a sheet.
let closeChecked = null
function syncCloseSheet() {
  const c = S.close
  if (!c?.open) { if (sheet?.close) closeSheet(); closeChecked = null; return }
  if (!closeChecked) closeChecked = new Set((c.ready || []).filter((r) => r.eligible).map((r) => r.id))
  if (sheet?.close) return
  const s = openSheet(c.title, () => {}, drawClose)
  s.close = true
  s.onClose = () => { if (S.close?.open && !S.close.running) send('close.dismiss') }
  drawClose(s.box)
}

function drawClose(box) {
  const c = S.close
  if (!c?.open) return
  const row = (r, ok) => `<label class="opt close-row"><input type="checkbox" data-close="${esc(r.id)}" ${ok && closeChecked.has(r.id) ? 'checked' : ''} ${!ok || c.running || c.finished ? 'disabled' : ''}>
    <span class="grow"><span class="label">${esc(r.title)}</span><span class="sub">${esc([r.host, r.prs, r.blocker, r.outcomeText].filter(Boolean).join(' · '))}</span></span>${r.current ? icon('circle-notch', 'spin') : ''}</label>`
  const n = [...closeChecked].filter((id) => (c.ready || []).some((r) => r.id === id)).length
  box.innerHTML = `${sheetHead(c.title, c.intro)}
    ${group((c.ready || []).map((r) => row(r, r.eligible)), { title: c.readyLabel })}
    ${group((c.blocked || []).map((r) => row(r, false)), { title: c.blockedLabel })}
    ${note(c.progress)}${c.summary ? `<p class="note"><b>${esc(c.summary)}</b></p>` : ''}
    <div class="acts">${c.finished ? `<button class="btn primary" data-act="close-dismiss">${esc(t('Done'))}</button>`
      : `<button class="btn" data-act="close-dismiss" ${c.running ? 'disabled' : ''}>${esc(t('Cancel'))}</button>
         <button class="btn primary" data-act="close-confirm" ${c.running || !n ? 'disabled' : ''}>${esc(t(n === 1 ? 'Close %d worktree' : 'Close %d worktrees', n))}</button>`}</div>`
}

document.addEventListener('change', (e) => {
  const box = e.target.closest('[data-close]')
  if (!box || !closeChecked) return
  if (box.checked) closeChecked.add(box.dataset.close); else closeChecked.delete(box.dataset.close)
  if (sheet?.close) drawClose(sheet.box)
})

// MARK: Toast

// Under the header, never over the composer or a sheet's buttons; swiped up or sideways it leaves (toast.js).
let toastTimer, toastSwipe = false
/** `undo`: called by an Undo button beside the text. */
function toast(text, tone = 'info', seconds = 3, undo = null) {
  const tEl = $('#toast')
  const hide = () => { tEl.hidden = true }
  const wait = () => { clearTimeout(toastTimer); toastTimer = setTimeout(hide, Math.max(2, seconds) * 1000) }
  if (!toastSwipe) { toastSwipe = true; initToastSwipe(tEl, { onDismiss: () => { clearTimeout(toastTimer); hide() }, onHold: () => clearTimeout(toastTimer), onResume: () => wait() }) }
  tEl.textContent = text
  tEl.className = tone === 'danger' ? 'danger' : ''
  if (undo) {
    const b = el('button')
    b.textContent = t('Undo')
    b.onclick = () => { clearTimeout(toastTimer); hide(); undo() }
    tEl.append(b)
  }
  const head = document.querySelector('#share:not([hidden]) .set-head') || document.querySelector('#chat:not([hidden]) .chat-head') || document.querySelector('#task:not([hidden]) .set-head, #old:not([hidden]) .set-head') || document.querySelector('#botapp:not([hidden]) .set-head') || document.querySelector('#settings:not([hidden]) .pane:not([hidden]) .set-head') || $('#top')
  tEl.style.top = `${Math.max(0, head?.getBoundingClientRect().bottom ?? 0) + 8}px`
  tEl.hidden = false
  wait()
}

// MARK: What the person does

const findCard = (id) => [...document.querySelectorAll('.card')].find((c) => c.dataset.id === id)?._item
const findWs = (id) => [...document.querySelectorAll('.ws')].find((w) => w.dataset.ws === id)?._item

document.addEventListener('click', async (e) => {
  const t0 = e.target.closest('[data-act]')
  const card = e.target.closest('.card')
  if (!t0) {
    // A card's empty parts open it, never its reply field.
    if (card && !e.target.closest('.reply')) openCard(card._item)
    return
  }
  const d = t0.dataset
  const item = card?._item
  if (d.act.startsWith('chat-') && await chatAct(d.act, d)) return
  if (d.act.startsWith('ib-') && await inboxAct(d.act, d, t0)) return
  if (d.act.startsWith('tk-') && await tasksAct(d.act, d)) return
  if (d.act.startsWith('silence-')) return silenceAct(d.act, d, t0)
  if (d.act.startsWith('bt-') && botsAct(d.act, d)) return
  if (d.act.startsWith('ba-') && await appAct(d.act, d)) return
  switch (d.act) {
    case 'tab': return d.tab === tab() ? scrollTo({ top: 0, behavior: 'smooth' }) : setTab(d.tab)
    case 'inbox-on': return act('inbox.setOn', { on: t0.getAttribute('aria-checked') !== 'true' })
    case 'inbox-branches': return act('inbox.setAllBranches', { on: t0.getAttribute('aria-checked') !== 'true' })
    case 'inbox-ai': return act('inbox.setAI', { on: t0.getAttribute('aria-checked') !== 'true' })
    case 'tasks-on': return act('tasks.setOn', { on: t0.getAttribute('aria-checked') !== 'true' })
    case 'tasks-history': return tasksHistory(d.do, d)
    case 'tasks-model': return act('tasks.setModel', { model: d.model })
    case 'inbox-model': return act('inbox.setModel', { part: d.part, model: d.model })
    case 'costs-period': return costsPeriod(d.period)
    case 'costs-day': return costsDay(d.i)
    case 'link': return
    case 'profiles': return profilesSheet()
    case 'machines': return machinesSheet()
    case 'usage': return usageSheet()
    case 'usage-refresh': return readUsage(sheet, true)
    case 'settings': return goSettings(null)
    case 'set-go': return goSettings(d.screen)
    case 'set-back': return settingsBack()
    case 'view': return act('board.setView', { view: d.view })
    case 'pill': return act('board.togglePill', { key: d.key })
    case 'find': return openFind()
    case 'find-clear': { const i = $('#search'); i.value = ''; i.dispatchEvent(new Event('input')); return i.focus() }
    case 'find-close': return closeFind()
    case 'refresh': return refresh()
    case 'profile': closeSheet(); return act('profiles.set', { profile: d.id })
    case 'file': return filingSheet(d.key)
    case 'file-in': return act('profiles.toggleMember', { profile: d.id, key: d.key, on: t0.getAttribute('aria-checked') !== 'true' })
    case 'host': closeSheet(); return act('board.setHost', { host: d.host })
    case 'theme': store.set('theme', d.theme); applyTheme(); return redrawSettings()
    case 'zoom': store.set('zoom', +d.zoom); applyTheme(); return redrawSettings()
    case 'host-test': {
      const input = t0.parentElement.querySelector('input')
      const id = parseHostId(input.value)
      if (!id) { toast(t('That is not an Orca mobile id or link.'), 'danger'); return }
      location.href = `orca://h/${encodeURIComponent(id)}`
      return
    }
    case 'shell-update':
      toast(t('Downloading the new version…'))
      return shell().update().catch((e) => toast(e.message, 'danger', 5))
    case 'web-update': if (losing()) toast(t('Still sending. Try again in a moment.')); else if (!await update(true)) toast(t('This needs a connection to the computer.'), 'danger'); return
    case 'shell-lost':
      return answerLost(!!d.on).catch((e) => toast(e.message, 'danger', 5)).finally(() => { schedule(); redrawSettings() })
    case 'shell-computer': return shell().changeComputer()
    case 'install': installEvent?.prompt(); installEvent = null; return redrawSettings()
    case 'card-menu': e.stopPropagation(); return item && cardMenu(item)
    case 'open': return openCard(item)
    case 'rename-id': { const c = findCard(d.id); return c && renameSheet(c) }
    case 'chat-id': closeSheet(); return whenSettled(() => goChat(d.id))
    case 'share-to': return shareTo(d.id)
    case 'share-cancel': return history.back()
    case 'chat-switch': closeSheet(); return whenSettled(() => goChat(d.key, true))
    case 'chat-new': {
      closeSheet()
      const r = await act('chat.create', { workspaceId: d.ws })
      if (r.ok) whenSettled(() => goChat(r.result.key, !!chatKey()))
      return
    }
    case 'tap-opens': store.set('tapOpens', d.v); return redrawSettings()
    case 'open-id': closeSheet(); return openOrca(findCard(d.id)?.mobile)
    case 'ws-open-id': closeSheet(); return openOrca(findWs(d.ws)?.mobile)
    case 'reply': wantFocus.add(item.id); return act('reply.open', { agentId: item.id, prefill: !!item.suggestion })
    case 'reply-id': closeSheet(); wantFocus.add(d.id); return act('reply.open', { agentId: d.id })
    case 'ghost': { // the field takes the suggestion, focused and selected like a prefill
      const box = card._reply
      box._pick = true
      const r = await act('reply.acceptGhost', { agentId: item.id })
      if (!r.result?.accepted) box._pick = false
      return
    }
    case 'reply-cancel': return act('reply.cancel', { agentId: item.id })
    case 'reply-send': return sendReply(card._reply, item.id)
    case 'mark-read': closeSheet(); return act('agent.markRead', { workspaceId: d.ws })
    case 'copy': closeSheet(); navigator.clipboard?.writeText(d.text).then(() => toast(t('Copied %@', d.text.length > 40 ? d.text.slice(0, 40) + '…' : d.text), 'success', 2)); return
    case 'discard': return act('reply.cancel', { agentId: d.id })
    case 'ws-open': {
      if (e.target.closest('.pr')) return
      const w = t0.closest('.ws')?._item
      return openOrca(w?.mobile)
    }
    case 'ws-menu': { e.stopPropagation(); const w = t0.closest('.ws')?._item; return w && wsMenu(w) }
    case 'group': return act('board.toggleGroup', { key: d.key })
    case 'bot': return act('board.setGroup', { key: d.key, open: d.open !== 'true' })
    case 'bot-more': return act('board.toggleBot', { key: d.key })
    case 'run-more': return act('runs.toggleTasks', { key: d.key })
    case 'show-older': return act('runs.showOlder', { on: d.on !== 'true' })
    case 'task': return d.ws && openOrca(mobileOfWorkspace(d.ws))
    case 'toggle-all': return act('board.toggleAll')
    case 'close-open': return act('close.open')
    case 'close-one': closeSheet(); return act('close.open', { workspaceId: d.ws })
    case 'close-dismiss': { const s = sheet; if (s) s.onClose = null; closeSheet(); return act('close.dismiss') }
    case 'close-confirm': {
      const ids = (S.close?.ready || []).map((r) => r.id).filter((id) => closeChecked?.has(id))
      return ids.length && act('close.confirm', { ids })
    }
    case 'recent-days': closeSheet(); return act('board.setRecentDays', { days: +d.days })
    case 'sheet-cancel': return closeSheet()
    case 'clear-saved': return confirmClear()
    case 'clear-saved-confirm': closeSheet(); await clearSaved(); await clearShares(); return toast(t('Saved data cleared from this phone.'), 'success', 3)
  }
})

// Long press on a pill says its name and what it does (the desktop's tooltip); on Recent it picks the period (the desktop's right-click).
document.addEventListener('contextmenu', (e) => {
  const key = e.target.closest('[data-act="pill"]')?.dataset.key
  if (!key) return
  e.preventDefault()
  if (key === 'recent') return recentSheet()
  const p = [...(S.board.pills.status || []), ...(S.board.pills.scope || [])].find((x) => x.key === key)
  toast([p.label, p.hint || p.detail].filter(Boolean).join(': '), 'info', p.hint ? 5 : 3)
})

function refresh() {
  if (!ws) { connect(); return }
  act('board.refresh')
}

// Pull to refresh at the top of the board.
let pullFrom = null, pullBy = 0
addEventListener('touchstart', (e) => { pullFrom = scrollY <= 0 && !sheet && !covered() && !shareOpen() ? e.touches[0].clientY : null; pullBy = 0 }, { passive: true })
addEventListener('touchmove', (e) => {
  if (pullFrom == null) return
  pullBy = Math.max(0, Math.min(110, e.touches[0].clientY - pullFrom))
  const p = $('#pull')
  p.style.opacity = String(Math.min(1, pullBy / 70))
  p.style.transform = `translateY(${pullBy - 48}px) rotate(${pullBy * 3}deg)`
}, { passive: true })
addEventListener('touchend', () => {
  if (pullFrom != null && pullBy >= 70) refresh()
  pullFrom = null
  const p = $('#pull')
  p.style.opacity = '0'
  p.style.transform = 'translateY(-48px)'
})
addEventListener('scroll', () => { for (const h of [$('#top'), $('#ib-top'), $('#tk-top'), $('#bt-top')]) h?.classList.toggle('scrolled', scrollY > 4) }, { passive: true })

// Installing: Chrome's prompt, kept for Settings › Install app.
let installEvent = null
addEventListener('beforeinstallprompt', (e) => { e.preventDefault(); installEvent = e })
addEventListener('appinstalled', () => { installEvent = null })

// MARK: New screens (update.js)

/** What a reload would lose for good; the drafts, comments and answers go with `placeNow`. */
const losing = () => pending.size > 0 || chatSending()
/** Something half done is on screen: a sheet, a file, words in a field, an Undo. A chat's draft is kept when the page goes, so with nobody looking it is not in the way. */
const busy = () => losing() || !!sheet || shareOpen() || appBusy() || !!$('.viewer, #chat:not([hidden]) .editor:not([hidden]), #toast:not([hidden]) button') ||
  [...document.querySelectorAll('input:not([type=checkbox], [type=radio], [type=file]), textarea')].some((e) => e.offsetParent && e.value !== e.defaultValue && !(document.hidden && e.id === 'chat-text'))
const scrollers = () => [...document.querySelectorAll('.set-scroll')].filter((e) => e.offsetHeight)
const placeNow = () => ({ chat: chatPlace(), tasks: tasksPlace(), app: appPlace(), top: covered() ? boardScroll : scrollY, tops: scrollers().map((e) => e.scrollTop) })
/** Back to where the lists were, once they are drawn again. */
function backTo({ top, tops }) {
  boardScroll = top
  const until = Date.now() + 3000
  const step = () => {
    const now = scrollers()
    if (!covered()) scrollTo(0, top)
    tops.forEach((y, i) => { if (now[i]) now[i].scrollTop = y })
    const there = (covered() || Math.abs(scrollY - top) < 2) && tops.every((y, i) => now[i] && Math.abs(now[i].scrollTop - y) < 2)
    if (!there && Date.now() < until) requestAnimationFrame(step)
  }
  step()
}

// MARK: Start

async function start() {
  const saving = loadBoard(), savingTasks = showSavedTasks()
  applyTheme()
  matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => { applyTheme(); drawApp() })
  $('#sheet-layer').addEventListener('click', (e) => { if (e.target.id === 'sheet-layer') closeSheet() })
  addEventListener('keydown', (e) => { if (e.key === 'Escape' && sheet) closeSheet() })
  $('#pull').innerHTML = icon('circle-notch')
  try {
    const r = await fetch('/strings.json', { cache: 'no-cache' })
    const j = await r.json()
    TABLE = j.strings || {}
    S.locale = j.locale || 'en'
    document.documentElement.lang = S.locale
  } catch { /* English keys */ }
  tapBesideGlides()
  initChat({ send, t, icon, toast, openSheet, closeSheet, row, group, note, renameRow, renameSheet, openOrca, cardOf: findCard, currentSheet: () => sheet, connected: () => ws?.readyState === 1,
    offline: () => down || live === 'offline' })
  initSettings({ S, send, act, t, esc, icon, toast, store, row, group, note, hostIds, canInstall: () => !!installEvent })
  initSilence({ S, act, t, esc, icon, row, group, note, openSheet, closeSheet, whenSettled, goSettings, offline: () => down || live === 'offline' })
  initInbox({ S, send, act, t, esc, icon, toast, store, row, group, openSheet, closeSheet, openOrca, openChat, banner: banners })
  initTasks({ S, act, t, esc, icon, store, row, group, note, openSheet, closeSheet, currentSheet: () => sheet, whenSettled, openOrca, openChat, goChat, goTask, banner: banners, offlineLine, offline: () => down || live === 'offline' })
  initBotApp({ store, appGone, t, esc, icon, act, send, sync, row, group, toast, openSheet, closeSheet, whenSettled, openCard, avatar: avatarHtml, offlineLine,
    connected: () => ws?.readyState === 1, offline: () => down || live === 'offline', quietly: (type, params) => { if (ws?.readyState === 1) send(type, params) } })
  initBots({ S, t, esc, icon, store, sync, avatar: avatarHtml, openCard, openApp: (id) => { location.hash = appHash(id) }, banner: banners, offlineLine })
  initUpdate({ busy, place: placeNow, changed: schedule })
  initShare({ send, t, esc, icon, toast, store, row, group, goChat, avatar: avatarHtml, statusIcon: (s) => icon(STATUS_ICON[s] || 'check-circle', s === 'working' ? 'spin' : ''),
    connected: () => ws?.readyState === 1, atShare: () => location.hash === SHARE_HASH, leaveShare: () => history.back(),
    openShare: () => { if (location.hash !== SHARE_HASH) history.pushState(null, '', SHARE_HASH) } })
  tabClass()
  renderTabs()
  // Back: a sheet closes first, then the chat leaves for the board.
  addEventListener('popstate', () => {
    if (sheet && sheetEntry) { sheetEntry = false; closeSheet(true) }
    backPending = false
    route()
    for (const fn of afterBack.splice(0)) fn()
  })
  addEventListener('hashchange', route)
  // Opened at a chat (a notification), a bot's app, a task or a share: the tab sits under it, so back leaves it, not the app. Opened at a Settings
  // screen: the list and the board sit under it.
  // After new screens the history is as it was.
  if (place) { /* nothing to put under it */ } else if (botWindow) {
    // The bot's app is the first screen, also under the chat this window was at when Android made it again.
    const h = location.hash
    if (appOfHash(h)?.bot !== botWindow) {
      history.replaceState(null, '', appHash(botWindow))
      if (h.startsWith(CHAT_HASH) || taskOfHash(h)) history.pushState(null, '', h)
    }
  } else if (location.hash.startsWith(CHAT_HASH) || appOfHash(location.hash) || taskOfHash(location.hash) || location.hash === SHARE_HASH) {
    const h = location.hash, from = history.state?.from
    history.replaceState(null, '', location.pathname + location.search)
    history.pushState(from ? { from, moved: true } : null, '', h)
  } else if (settingsOfHash(location.hash)) {
    const set = settingsOfHash(location.hash)
    history.replaceState(null, '', location.pathname + location.search)
    history.pushState({ set: 1 }, '', SET_HASH)
    if (isScreen(set.screen)) history.pushState({ set: 2 }, '', `${SET_HASH}/${set.screen}`)
  }
  await showSaved(saving)
  await savingTasks
  addEventListener('pagehide', flushBoard)
  connect()
  route()
  if (place) backTo(place)
  if (location.hash !== SHARE_HASH) takeShares() // left from before: a file that did not go up, a chat not chosen yet
  suggestFirst()
  if ('serviceWorker' in navigator) navigator.serviceWorker.register('/sw.js', { scope: '/' }).catch(() => {})
  listenForOpen()
  const shown = () => { schedule(); refreshSettings() }
  checkShell(shown).then(refreshPush).then(() => { if (shellApp()?.lost) { schedule(); redrawSettings() } })
}

start()
