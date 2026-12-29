// A bot's app (docs/bot-apps.md): the page at `#app=<bot>` that draws the screen the bot declared (a subset of A2UI 1.0)
// over the data it keeps, and sends what the owner decides. The engine checked both files and owns the decisions and the
// countdown; it sends the whole app as an `app` line and takes `app.*`. Everything the bot wrote is drawn as text, but a
// Custom block's page, which runs in a sandboxed frame and can only ask this page to show an item with its buttons.
import { appHash, bindingOf, linkOf } from './lib.js'
import { atScreen, barOf, broken as pageBroken, closePage, deep, drawPage, hasList, initPage, openKept, pageApp, press, requests, retry, showsList, typedIn } from './botpage.js'
import { place } from './update.js'
import { botWindow, shell, shellApp, stepBack } from './shell.js'

let ui = null
/** The app on screen: its bot, the engine's last line, and what is only this page's (`why`: the item decided last, which
 *  asks for a reason; `other`: in the owner's own words; `show`: the item just decided from a Custom page). Of an app that is a page of the bot's own
 *  (botpage.js): `screen`, where that page is; `list`, whether its list of things to decide is over it; `savedAt`, of the version kept here, until the engine's comes. */
const A = { screen: '', list: false, savedAt: 0, opened: false, bot: null, app: null, open: null, filter: null, why: null, other: false, endsAt: 0, tappedAt: 0, timer: 0, tick: 0, again: 0, error: '', show: null }
/** Where each app was left: its filter and scroll. */
const left = new Map(place?.app ? [place.app] : [])
/** The mark of the pages that run (each window's own: one that starts says nothing about another's). */
const LOADING = botWindow ? `baLoading:${botWindow}` : 'baLoading'
const $ = (sel, el = document) => el.querySelector(sel)
const set = (el, html) => { if (el._html !== html) { el._html = html; el.innerHTML = html } }
const TONE = { attention: 'c-waiting', progress: 'c-working', good: 'c-passing', bad: 'c-failed', quiet: 'dim' }

/** What app.js lends: strings, icons, `act`, `sync`, rows, sheets, a bot's picture and the ways to other pages. */
export function initBotApp(u) {
  ui = u
  // Pages that were loading when this page last ended: one of them may be what froze it, so they wait for a tap.
  stuck = new Set(ui.store.get(LOADING, []))
  ui.store.set(LOADING, [])
  // One that froze the app never gets here: a page still loading when the app reloads or closes did nothing wrong.
  addEventListener('pagehide', () => ui.store.set(LOADING, []))
  initPage(u, A, { draw, value, loading, stuck: (key) => stuck.has(key), freed: (key) => stuck.delete(key), onList: () => openList(), ask: (f, id, actions) => askFor(f, id, part(actions)) })
  addEventListener('message', (e) => {
    const f = [...document.querySelectorAll('#botapp .ba-page')].find((x) => x.contentWindow === e.source)
    if (f && A.app) fromPage(f, e.data)
  })
}
export const appOpen = () => A.bot
/** For when the page loads new screens (update.js): where the open app is, and whether that would lose words written in the bot's page or the reasons just offered. */
export const appPlace = () => A.bot && [A.bot, { filter: A.filter, top: $('#botapp .set-scroll').scrollTop }]
export const appBusy = () => !!A.bot && (typedIn() || !!A.app?.decisions.some((d) => d.stage === 'pending' && d.target === A.why))

/** Shows the app of `bot`. `item`: opened at one of its items; `note`: from its notification, at what that opens. */
export function showApp({ bot, item, note, screen = '', list = false }) {
  const { t, esc, icon } = ui
  let v = $('#botapp')
  if (!v) {
    v = document.createElement('section')
    v.id = 'botapp'
    v.innerHTML = `<div class="set-head"><button class="icon-btn" data-act="ba-back" aria-label="${esc(t('Back'))}">${icon('arrow-left')}</button><span id="ba-pic"></span>
        <div class="ba-name"><h1></h1><div class="sub"></div></div><span id="ba-btns"></span><button class="icon-btn" data-act="ba-chat" aria-label="${esc(t('Open the chat'))}">${icon('chat-circle')}</button>
        <button class="icon-btn" data-act="ba-menu" aria-label="${esc(t('Actions'))}">${icon('dots-three')}</button></div>
      <div id="ba-filters" role="group" aria-label="${esc(t('Filters'))}"></div><div class="set-scroll"><div class="set-body" id="ba-body"></div></div><div id="ba-bar" hidden></div><div id="ba-lines"></div><div id="ba-own"></div><div id="ba-safe"></div>`
    document.body.append(v)
    v.addEventListener('input', (e) => { if (e.target.id === 'ba-other') { clearTimeout(A.timer); A.timer = setTimeout(sendOther, 400) } })
    v.addEventListener('focusout', (e) => { if (e.target.id === 'ba-other') { clearTimeout(A.timer); sendOther() } })
  }
  const same = A.bot === bot
  if (!same) Object.assign(A, { bot, app: null, why: null, other: false, error: '', filter: left.get(bot)?.filter ?? null, screen: '', savedAt: 0, opened: false })
  A.list = list
  // Opened at a screen of its page: the first one sits under it, for back.
  if (!same && screen && !history.state?.deep) { history.replaceState(null, '', appHash(bot)); history.pushState({ deep: 1 }, '', appHash(bot, screen)) }
  atScreen(screen)
  // A step in the page's history is told twice, the second time without what it was for.
  if (item || note || !same) A.open = item ? { item } : note ? 'note' : null
  v.hidden = false
  document.documentElement.classList.add('in-app')
  draw()
  if (!A.app && !ui.connected()) openKept(bot)
  if ((!same || !A.app) && ui.connected()) ask()
  else if (A.app) arrive()
  clearInterval(A.tick)
  A.tick = setInterval(bar, 1000)
}

export function hideApp() {
  if (!A.bot) return
  closePage()
  left.set(A.bot, { filter: A.filter, top: $('#botapp .set-scroll').scrollTop })
  clearInterval(A.tick)
  Object.assign(A, { bot: null, app: null, show: null })
  for (const f of document.querySelectorAll('#botapp .ba-page')) clearTimeout(f._late)
  ui.store.set(LOADING, [])
  $('#botapp').hidden = true
  document.documentElement.classList.remove('in-app')
  ui.quietly('app.close')
}

async function ask() {
  clearTimeout(A.again)
  const bot = A.bot, r = await ui.send('app.open', { bot })
  if (A.bot !== bot || r.ok || r.error?.code === 'offline') return
  // The engine just started and has not read its bots: until it says yes the open app would hear nothing more, also one that is on screen.
  // Opened by its icon or an old link: the best place there is, once the board says which.
  if (r.error?.code === 'not_ready' || (!A.app && !ui.appGone(bot))) return void (A.again = setTimeout(() => { if (A.bot === bot && ui.connected()) ask() }, 1000))
  A.app = null
  A.error = r.error?.message || ''
  draw()
}
/** The connection came back: the engine forgot which app is open. */
export const appReconnected = () => { if (A.bot) ask() }

/** An `app` line: the whole app now. */
export function appLine(m) {
  if (m.bot !== A.bot) return
  if (m.gone) { A.app = null; A.error = ui.t('This bot has no app.'); return draw() }
  const was = A.savedAt ? null : A.app
  A.app = m
  A.savedAt = 0
  A.error = ''
  A.endsAt = Date.now() + m.left
  // What just reached the bot: delivered, or already dealt with.
  const now = new Map(m.decisions.map((d) => [d.id, d.stage]))
  const n = (was?.decisions || []).filter((d) => d.stage !== 'sent' && (now.get(d.id) === 'sent' || (d.stage === 'sending' && !now.has(d.id)))).length
  if (A.show) showDecided()
  else draw()
  if (n) ui.toast(n === 1 ? ui.t('Decision sent to %@', m.name) : ui.t('%d decisions sent to %@', n, m.name), 'success')
  if (!A.opened) { A.opened = true; $('#botapp .set-scroll').scrollTop = left.get(A.bot)?.top || 0; arrive() }
}

/** Opens what the address or the notification named, once. */
function arrive() {
  const to = A.open === 'note' ? A.app.open : A.open
  A.open = null
  if (to) go(to)
}
function go(to) {
  if (to.chat) return ui.openCard(A.app.home)
  if (to.screen) { if (pageApp()) { history.pushState({ deep: deep() }, '', appHash(A.bot, to.screen)); A.list = false; atScreen(to.screen); draw() } return }
  if (pageApp() && !A.list) openList()
  if (to.filter) { A.filter = to.filter; draw(); $('#botapp .set-scroll').scrollTop = 0 }
  if (to.item && item(to.item)) {
    A.filter = filterOf(item(to.item))?.id ?? A.filter
    draw()
    detail(to.item)
  }
}

// MARK: The screen

/** The things to decide of an app that is a page: a step over the page, which stays as it is. */
function openList() {
  if (A.list || !hasList()) return
  history.pushState({ list: true, deep: deep() }, '', appHash(A.bot, A.screen))
  A.list = true
  draw()
}

const part = (id) => A.app.screen.find((c) => c.id === id)
const list = () => A.app.screen.find((c) => c.component === 'List')
/** The Column of the blocks: the root, or the one a Page leads to. */
const column = () => { const r = part('root'); return r.component === 'Page' ? part(r.list) : r }
const items = () => A.app.data.items || []
const item = (id) => items().find((x) => x.id === id)
const value = (v, x) => bindingOf(v, A.app.data, x)
const text = (v, x) => { const s = value(v, x); return s == null || typeof s === 'object' ? '' : String(s) }
const decisionOf = (kind, target, component) => A.app.decisions.find((d) => d.kind === kind && d.target === target && (!component || d.component === component))
/** An item as the owner left it: once the bot has the decision, in the state that action leads to. */
const stateOf = (x) => { const d = decisionOf('item', x.id); return d?.stage === 'sent' && d.to ? d.to : x.state }
const filterOf = (x) => list()?.filters.find((f) => f.states.includes(stateOf(x)))
const shownIn = (c, x) => !c.states || c.states.includes(stateOf(x))

export function draw() {
  if (!A.bot) return
  const { t, esc, icon, avatar } = ui, v = $('#botapp'), a = A.app
  const own = !!a && pageApp() && !(A.list && hasList())
  v.classList.toggle('own', own)
  $('#ba-filters').hidden = !a || !list() || own
  for (const act of ['ba-chat', 'ba-menu']) $(`[data-act="${act}"]`, v).hidden = !a
  if (!a) {
    $('#ba-bar').hidden = true
    ui.sync($('#ba-body'), [{ id: 'none' }], (x) => x.id, () => document.createElement('div'), (e) => set(e, ui.offline() ? ui.offlineLine(true) : A.error ? `<div class="empty">${icon('robot')}<span>${esc(A.error)}</span></div>` : `<div class="empty">${icon('circle-notch', 'spin')}</div>`))
    return
  }
  if (own) return drawOwn(v, a)
  set($('#ba-lines'), '')
  set($('#ba-btns'), '')
  set($('#ba-pic'), avatar(a.avatar))
  $('h1', v).textContent = a.name
  $('.ba-name .sub', v).textContent = a.working ? t('Working') : a.data.status || ''
  const filters = list()?.filters || []
  if (!filters.some((f) => f.id === A.filter)) A.filter = filters[0]?.id ?? null
  const bySt = (f) => items().filter((x) => f.states.includes(stateOf(x)))
  set($('#ba-filters'), filters.map((f) => {
    const mine = bySt(f), n = f.decide ? mine.filter((x) => !decisionOf('item', x.id)).length : mine.length
    const mark = mine.some((x) => f.mark?.includes(stateOf(x)) && !decisionOf('item', x.id))
    return `<button aria-pressed="${f.id === A.filter}" data-act="ba-filter" data-v="${esc(f.id)}">${mark ? `<span class="ba-dot"></span><span class="sr-only">${esc(t('Needs you'))}</span>` : ''}${esc(f.label)} <span>${n}</span></button>`
  }).join(''))
  // The blocks in order, under a line when the bot's computer is away; what is not the list or an editable list belongs to the first filter.
  const blocks = column().children.map(part).filter((c) => ['List', 'EditableList'].includes(c.component) || A.filter === (filters[0]?.id ?? null))
  const first = A.filter === (filters[0]?.id ?? null), leads = (c) => c.component === 'Message' && value(c.value)?.open
  // While the bot's change of the screen waits for the owner's answer, its questions wait too.
  const now = blocks.filter((c) => !(a.change && c.component === 'Message' && c.answers && !leads(c)))
  const rows = now.flatMap((c) => c.component === 'List' ? listRows(c, bySt) : [{ id: `block:${c.id}`, html: () => block(c) }])
  if (A.savedAt) rows.unshift({ id: 'kept', html: () => ui.offlineLine(false, A.savedAt) })
  if (a.away) rows.unshift({ id: 'away', html: () => `<div class="ba-away">${icon('wifi-slash')}<span>${esc(t('%@ is away. What you decide waits until it is back.', a.away))}</span></div>` })
  if (first) {
    if (a.change) rows.splice(Math.max(0, now.findIndex((c) => !leads(c))) + (a.away ? 1 : 0), 0, { id: 'change', html: changed })
    // A decision not sent yet whose block this screen does not have still shows, with its Undo.
    rows.push(...a.decisions.filter((d) => d.stage === 'pending' && d.kind !== 'item' && !blocks.some((c) => c.id === d.component)).map((d) => ({ id: `decision:${d.id}`, html: () => doneHtml(d, d.title || d.text) })))
  }
  ui.sync($('#ba-body'), rows, (r) => r.id, () => document.createElement('div'), (e, r) => {
    const field = $('#ba-other', e)
    if (field && field === document.activeElement && A.other) { // the owner is typing a reason: only the line above it follows
      const now = document.createElement('div')
      now.innerHTML = r.html()
      if ($('#ba-other', now)) { $('.l', e).textContent = $('.l', now).textContent; e._html = null; return }
    }
    const at = $('.ba-reasons', e)?.scrollLeft
    set(e, r.html())
    if (at && $('.ba-reasons', e)) $('.ba-reasons', e).scrollLeft = at
  })
  pages()
  bar()
}

/** What the bar over a bot's own page has, and the lines between them: what the app must say whatever the page does. */
function drawOwn(v, a) {
  const { t, esc, icon } = ui
  drawPage()
  const bar = barOf(), n = waiting()
  set($('#ba-pic'), '')
  $('h1', v).textContent = bar.title || text(part('root').title) || a.name
  $('.ba-name .sub', v).textContent = ''
  set($('#ba-btns'), (bar.buttons || []).map((b) => `<button class="icon-btn" data-act="ba-press" data-v="${esc(b.id)}" aria-label="${esc(b.label)}">${icon(b.icon)}${b.dot ? '<i class="ba-dot"></i>' : ''}</button>`).join(''))
  set($('#ba-lines'), [A.savedAt ? ui.offlineLine(false, A.savedAt) : '', a.away ? `<div class="ba-away">${icon('wifi-slash')}<span>${esc(t('%@ is away. This is the last it had.', a.away))}</span></div>` : '', a.change ? changedLine() : '',
    n && !showsList() ? `<button class="ba-line ba-todo" data-act="ba-list-open"><span class="ba-dot"></span><span class="grow">${esc(t('%d %@ to decide', n, a.data.noun?.[n === 1 ? 'one' : 'other'] || ''))}</span>${icon('caret-right')}</button>` : ''].join(''))
}
/** The items that wait for the owner. */
const waiting = () => items().filter((x) => filterOf(x)?.decide && !decisionOf('item', x.id)).length

/** The bot changed the screen: said once, until the owner answers. */
function changed() {
  const { t, esc, icon } = ui, c = A.app.change
  return `<div class="ba-box ba-note"><div class="who">${icon('sparkle')}${esc(t('I changed the screen'))}</div><p>${esc(c.why || c.title)}</p><div class="ba-acts">${changedActs(c)}</div></div>`
}
const changedActs = (c) => `<button class="btn" data-act="ba-use" data-v="${ui.esc(c.back)}">${ui.esc(ui.t('Go back to how it was'))}</button><button class="btn" data-act="ba-keep">${ui.esc(ui.t('OK'))}</button>`
/** The same over a page, which keeps its room: one line, and the whole of it a tap away. */
function changedLine() {
  const { t, esc, icon } = ui, c = A.app.change
  return `<button class="ba-line" data-act="ba-changed">${icon('sparkle')}<span class="grow">${esc(t('I changed the screen'))}${c.why ? ` <span class="dim">${esc(c.title)}</span>` : ''}</span>${icon('caret-right')}</button>`
}
function changedSheet() {
  const { t, esc } = ui, c = A.app.change
  if (!c) return
  ui.openSheet(t('I changed the screen'), (box) => {
    box.classList.add('ba-detail')
    box.insertAdjacentHTML('beforeend', `${c.why ? `<h4>${esc(c.title)}</h4>` : ''}<div class="bx">${esc(c.why || c.title)}</div><div class="ba-acts ba-foot">${changedActs(c)}</div>`)
  }, () => { if (A.app && !A.app.change) ui.closeSheet() })
}

/** Lands on the line of what was just decided from a Custom page, where Undo is. */
function showDecided() {
  const x = item(A.show), d = x && decisionOf('item', x.id)
  if (d) { A.filter = filterOf(x)?.id ?? A.filter; A.show = null }
  if (d && pageApp() && !A.list) { // asked by the page, which stays
    draw()
    return ui.toast(d.label, 'success', 8, () => ui.act('app.undo', { bot: A.bot, decision: d.id }))
  }
  draw()
  if (d) $(`#ba-body [data-act="ba-undo"][data-v="${CSS.escape(d.id)}"]`)?.closest('.ba-done').scrollIntoView({ block: 'center' })
}

// MARK: Custom pages

const SLOW = 8000, TALL = 900
/** The pages that did not load (`broken`) or may have frozen the app last time (`stuck`): a line in their place. */
const broken = new Set()
let stuck = new Set()
const pageKey = (c) => `${A.bot}|${c.id}|${A.app.screens?.find((s) => s.used)?.id}`
const loading = (key, on) => ui.store.set(LOADING, [...ui.store.get(LOADING, []).filter((k) => k !== key), ...(on ? [key] : [])])

function pageHtml(c) {
  const { t, esc } = ui, title = text(c.title), key = pageKey(c)
  const src = `/chat/app?bot=${encodeURIComponent(A.bot)}&page=${encodeURIComponent(c.page)}&dark=${document.documentElement.classList.contains('dark') ? 1 : 0}`
  return `<section class="ba-box"><h3 class="ba-h">${esc(title)}</h3>${broken.has(key) || stuck.has(key)
    ? `<div class="ba-off"><span class="grow">${esc(t('This block did not load.'))}</span><button class="btn quiet" data-act="ba-again" data-v="${esc(key)}">${esc(t('Try again'))}</button></div>`
    : `<iframe class="ba-page" sandbox="allow-scripts" referrerpolicy="no-referrer" title="${esc(title)}" data-c="${esc(c.id)}" data-key="${esc(key)}" src="${esc(src)}"></iframe>`}</section>`
}

/** Each frame drawn: a new one has some seconds to load; a loaded one gets its data when it changed. */
function pages() {
  for (const f of document.querySelectorAll('#ba-body .ba-page')) {
    if (!f._late) { loading(f.dataset.key, true); f._late = setTimeout(() => pageOff(f), SLOW) }
    if (!f._loaded) continue
    const data = Object.fromEntries(Object.entries(part(f.dataset.c)?.data || {}).map(([k, v]) => [k, value(v) ?? null])), now = JSON.stringify(data)
    if (f._data !== now) { f._data = now; f.contentWindow.postMessage({ type: 'bot-page-data', data }, '*') }
  }
}
function pageOff(f) {
  clearTimeout(f._late)
  if (!f.isConnected || !A.app) return
  loading(f.dataset.key, false)
  broken.add(f.dataset.key)
  draw()
}

/** What a page may say: its height, that it broke, and which item was touched in it. */
function fromPage(f, m) {
  if (m?.type === 'bot-page-failed') return pageOff(f)
  if (m?.type === 'bot-page-size') {
    f.style.height = `${Math.max(40, Math.min(TALL, +m.height || 0))}px`
    if (f._loaded) return
    f._loaded = true
    clearTimeout(f._late)
    loading(f.dataset.key, false)
    return pages()
  }
  if (m?.type !== 'bot-page-ask' || $('.sheet')) return
  // Only after a touch in the page itself, and once for each: the frame gives the focus back. Whatever it asks, it only
  // opens the sheet below; what decides is the owner's tap there, on the app's own buttons.
  if (document.activeElement !== f || navigator.userActivation?.isActive === false) return
  askFor(f, m.item, part(part(f.dataset.c)?.actions))
}
function askFor(f, id, c) {
  f.blur()
  const x = item(id), of = x && filterOf(x)
  if (!of || c?.component !== 'Actions') return
  if (decisionOf('item', x.id)) { A.show = x.id; if (pageApp()) openList(); return showDecided() }
  const buttons = (c.states || of.decide) && shownIn(c, x) ? actionsHtml(c, x) : '', card = part(of.componentId || list().children.componentId)
  // Its detail, when that has the same buttons or there are none to show; else its title and the card's words over them.
  if (card.detail && (!buttons || part(card.detail).actions === c.id)) detail(x.id)
  else heldSheet(x.title, (box) => {
    box.classList.add('ba-detail')
    box.insertAdjacentHTML('beforeend', `${texts(card.children.filter((id) => part(id).variant !== 'title'), x)}${buttons ? `<div class="ba-acts ba-foot">${buttons}</div>` : ''}`)
  })
  $('.sheet').classList.add('ba-asked')
  A.tappedAt = Date.now() + 200 // a tap meant for the page must not land on a button that just appeared
}

function listRows(c, bySt) {
  const f = c.filters.find((x) => x.id === A.filter), card = part(f.componentId || c.children.componentId), mine = bySt(f)
  if (!mine.length) return [{ id: 'none', html: () => `<div class="ba-box ba-note">${ui.esc(f.empty || ui.t('Nothing here.'))}</div>` }]
  if (card.variant === 'row') return [{ id: `rows:${f.id}`, html: () => `<div class="ba-box">${mine.map((x) => itemRow(card, x)).join('')}</div>` }]
  return mine.map((x) => ({ id: `item:${x.id}`, html: () => itemCard(card, x) }))
}

function block(c) {
  const { t, esc, icon } = ui
  if (c.component === 'Text') return textHtml(c)
  if (c.component === 'Custom') return pageHtml(c)
  if (c.component === 'EditableList') {
    if (!value(c.value)) return ''
    return `<div class="ba-box ba-learned"><button class="ba-row" data-act="ba-list" data-c="${esc(c.id)}">${c.icon ? icon(c.icon) : ''}<span class="grow"><span class="t">${esc(text(c.title))}</span><span class="l">${esc(text(c.text))}</span></span>${icon('caret-right')}</button></div>`
  }
  const m = value(c.value)
  if (!m) return ''
  const d = decisionOf('message', m.id, c.id), title = m.title || text(c.title)
  if (d?.stage === 'sent') return ''
  if (m.open) {
    return `<div class="ba-box"><button class="ba-row" data-act="ba-go" data-c="${esc(c.id)}">${m.icon ? icon(m.icon, TONE[m.tone]) : ''}<span class="grow"><span class="t">${esc(title)}</span><span class="l">${esc(m.text)}</span></span>${icon('caret-right')}</button></div>`
  }
  if (d) return doneHtml(d, m.text)
  return `<div class="ba-box ba-note">${title ? `<div class="who">${m.icon ? icon(m.icon, TONE[m.tone]) : ''}${esc(title)}</div>` : ''}<p>${esc(m.text)}</p>
    ${c.answers ? `<div class="ba-acts">${c.answers.map((b) => `<button class="btn ${b.variant === 'primary' ? 'primary' : ''}" data-act="ba-do" data-c="${esc(c.id)}" data-e="${esc(b.action.event.name)}" data-v="${esc(m.id)}">${esc(b.label)}</button>`).join('')}</div>` : ''}</div>`
}

/** One Text: its words, then `detail` in the quiet colour; nothing without words, unless `empty` says what to put. */
function textHtml(c, x) {
  const { esc, icon } = ui, s = text(c.text, x), more = text(c.detail, x), none = !s && text(c.empty, x)
  if (!s && !none) return ''
  const words = none ? `<span class="dim">${esc(none)}</span>` : esc(s)
  const line = `${words}${more ? `<span class="${c.variant === 'strong' || none ? 'dim more' : 'more'}">, ${esc(more)}</span>` : ''}`
  return `${c.label ? `<h4>${esc(text(c.label, x))}</h4>` : ''}<div class="bx v-${c.icon ? 'mark' : c.variant || 'body'} ${TONE[c.tone] || ''}">${c.icon ? `${icon(c.icon)}<span>${line}</span>` : line}</div>`
}

/** The buttons of an Actions block. What the owner decided, or already sent, has no more buttons that decide. */
function actionsHtml(c, x) {
  const { esc, icon } = ui, d = decisionOf('item', x.id)
  return c.buttons.map((b) => {
    const cls = `btn ${b.variant || ''}`, call = b.action.functionCall
    if (call?.['@call'] === 'openChat') return `<button class="${cls}" data-act="ba-chat">${esc(b.label)}</button>`
    if (call) { const url = linkOf(text(call.args.url, x)); return url ? `<a class="${cls}" href="${esc(url)}" target="_blank" rel="noopener noreferrer" data-act="link">${icon('arrow-square-out')}${esc(b.label)}</a>` : '' }
    return d ? '' : `<button class="${cls}" data-act="ba-do" data-c="${esc(c.id)}" data-e="${esc(b.action.event.name)}" data-v="${esc(x.id)}">${esc(b.label)}</button>`
  }).join('')
}
const actions = (ids, x) => ids.map(part).filter((c) => c.component === 'Actions' && shownIn(c, x)).map((c) => actionsHtml(c, x)).join('')
const texts = (ids, x) => ids.map(part).filter((c) => c.component === 'Text' && shownIn(c, x)).map((c) => textHtml(c, x)).join('')
/** Under an item the bot has and has not dealt with yet: that it was sent, and why. */
const sentLine = (d) => d?.stage === 'sent' ? `<div class="bx v-caption">${ui.esc([ui.t('Sent to %@', A.app.name), d.text].filter(Boolean).join(' · '))}</div>` : ''

function itemCard(card, x) {
  const { esc } = ui, d = decisionOf('item', x.id)
  if (d && (d.stage !== 'sent' || !d.to)) return doneHtml(d, x.title)
  const main = (texts(card.children, x) || esc(x.title)) + sentLine(d), acts = actions(card.children, x)
  return `<article class="ba-box ba-card">${card.detail ? `<button class="ba-main" data-act="ba-open" data-v="${esc(x.id)}">${main}</button>` : `<div class="ba-main">${main}</div>`}${acts ? `<div class="ba-acts">${acts}</div>` : ''}</article>`
}

function itemRow(card, x) {
  const { esc } = ui, d = decisionOf('item', x.id)
  if (d && (d.stage !== 'sent' || !d.to)) return doneHtml(d, x.title, true)
  const main = (texts(card.children, x) || esc(x.title)) + sentLine(d)
  return `<div class="ba-row">${card.detail ? `<button class="grow" data-act="ba-open" data-v="${esc(x.id)}">${main}</button>` : `<div class="grow">${main}</div>`}${actions(card.children, x)}</div>`
}

/** What the owner decided, until the bot deals with it: Undo until it goes out; the last one asks why. */
function doneHtml(d, title, inRow = false) {
  const { t, esc, icon } = ui
  const says = d.stage === 'sending' ? t('Sending…') : d.stage === 'sent' ? t('Sent to %@', A.app.name) : d.done ? `${d.label}. ${d.done}` : d.label
  const reasons = d.stage === 'pending' && d.kind === 'item' && d.target === A.why && part(d.component)?.buttons?.find((b) => b.action.event?.name === d.event)?.reasons
  const other = reasons && (A.other || (d.text && !reasons.includes(d.text)))
  return `<article class="${inRow ? '' : 'ba-box '}ba-done"><div class="r">${d.icon ? icon(d.icon, TONE[d.tone]) : ''}<div class="grow"><div class="t">${esc(title)}</div><div class="l">${esc(d.text ? `${says}: ${d.text}` : says)}</div></div>
    ${d.stage === 'pending' ? `<button class="btn quiet" data-act="ba-undo" data-v="${esc(d.id)}">${esc(t('Undo'))}</button>` : ''}</div>
    ${reasons ? `<div class="q">${esc(t('Why? (optional)'))}</div><div class="ba-reasons">${reasons.map((r) => `<button aria-pressed="${!other && d.text === r}" data-act="ba-why" data-v="${esc(d.id)}" data-w="${esc(r)}">${esc(r)}</button>`).join('')}<button aria-pressed="${!!other}" data-act="ba-other" data-v="${esc(d.id)}">${esc(t('Other'))}</button></div>
      ${other ? `<input id="ba-other" maxlength="500" autocomplete="off" enterkeyhint="done" placeholder="${esc(t('Another reason'))}" aria-label="${esc(t('Another reason'))}" value="${esc(reasons.includes(d.text) ? '' : d.text || '')}">` : ''}` : ''}</article>`
}

/** The decisions not sent yet, and when the bot gets them. */
function bar() {
  const { t, esc } = ui, el = $('#ba-bar'), a = A.app
  const n = a ? a.decisions.filter((d) => d.stage === 'pending').length : 0
  el.hidden = !n
  if (!n) return
  const s = Math.max(0, Math.ceil((A.endsAt - Date.now()) / 1000)), clock = `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`
  const says = a.away ? t('%@ gets them when %@ is back', a.name, a.away) : a.late ? t('%@ gets them as soon as Orca answers', a.name) : a.held ? t('%@ gets them once you finish here', a.name) : t('%@ gets them in %@', a.name, clock)
  if (!el._built) { el._built = true; el.innerHTML = `<div class="grow"><b></b><div class="sub"></div></div><button class="btn primary" data-act="ba-send">${esc(t('Tell it now'))}</button>` }
  $('b', el).textContent = t(n === 1 ? '%d decision' : '%d decisions', n)
  $('.sub', el).textContent = says
  $('button', el).hidden = !!a.away
}

// MARK: Sheets. While one is open the engine's countdown waits.

function heldSheet(...args) {
  const bot = A.bot, s = ui.openSheet(...args)
  ui.quietly('app.hold', { bot, on: true })
  s.onClose = () => ui.quietly('app.hold', { bot, on: false })
}

function detail(id) {
  const x = item(id), f = x && filterOf(x), card = f && part(f.componentId || list().children.componentId), c = card?.detail && part(card.detail)
  if (!c) return
  const { esc } = ui, title = text(c.title, x) || x.title
  heldSheet(title, (box) => {
    const facts = (c.facts || []).map((y) => [text(y.label, x), text(y.value, x)]).filter(([, v]) => v)
    const body = (c.children || []).map(part).filter((p) => shownIn(p, x)).map((p) => p.component === 'Text' ? textHtml(p, x) : `<div class="ba-inline">${actionsHtml(p, x)}</div>`).join('')
    const foot = c.actions && shownIn(part(c.actions), x) ? actionsHtml(part(c.actions), x) : ''
    box.classList.add('ba-detail')
    box.insertAdjacentHTML('beforeend', `${facts.length ? `<dl>${facts.map(([k, v]) => `<dt>${esc(k)}</dt><dd>${esc(v)}</dd>`).join('')}</dl>` : ''}${body}${foot ? `<div class="ba-acts ba-foot">${foot}</div>` : ''}`)
  }, null, text(c.subtitle, x))
}

/** An editable list: the bot's entries with what the owner changed over them. */
function listSheet(id) {
  const { t, esc, icon } = ui, c = part(id)
  let edit = null, drawn = ''
  const paint = (box) => {
    if (!A.app || $('textarea', box)) return
    const mine = A.app.decisions.filter((d) => d.kind === 'entry' && d.component === id)
    const undo = (d) => d.stage === 'pending' ? `<button class="btn quiet" data-act="ba-undo" data-v="${esc(d.id)}">${esc(t('Undo'))}</button>` : ''
    const field = (key, words) => `<form class="ba-edit" data-key="${esc(key)}"><textarea rows="3" maxlength="500" aria-label="${esc(text(c.title))}">${esc(words)}</textarea><div class="ba-acts"><button class="btn primary">${esc(t('Save'))}</button><button type="button" class="btn quiet" data-act="ba-cancel">${esc(t('Cancel'))}</button></div></form>`
    const rows = (value(c.value) || []).map((e) => {
      const d = mine.find((y) => y.target === e.id)
      if (edit === e.id) return field(e.id, d?.text ?? e.text)
      const words = d?.event === 'edit' ? d.text : e.text
      return `<div class="ba-row"><div class="grow"><div class="${d?.event === 'delete' ? 'gone' : ''}">${esc(words)}</div><div class="l">${esc(d ? `${d.label}${d.stage === 'pending' ? '' : ` · ${t('Sent to %@', A.app.name)}`}` : e.note || '')}</div></div>${d ? undo(d)
        : `<button class="icon-btn" data-act="ba-edit" data-v="${esc(e.id)}" aria-label="${esc(t('Edit “%@”', e.text))}">${icon('pencil-simple')}</button><button class="icon-btn" data-act="ba-delete" data-v="${esc(e.id)}" aria-label="${esc(t('Delete “%@”', e.text))}">${icon('trash')}</button>`}</div>`
    }).concat(mine.filter((d) => d.event === 'add').map((d) => `<div class="ba-row"><div class="grow"><div>${esc(d.text)}</div><div class="l">${esc(t('Written by you'))}</div></div>${undo(d)}</div>`))
    if (edit === '') rows.push(field('', ''))
    const html = `${rows.length ? `<div class="ba-box">${rows.join('')}</div>` : ''}${c.add && edit === null ? `<button class="btn quiet ba-add" data-act="ba-add">${icon('plus')}${esc(c.add)}</button>` : ''}`
    if (html === drawn) return
    drawn = html
    $('.ba-list', box).innerHTML = html
    $('textarea', box)?.focus()
  }
  heldSheet(text(c.title), (box) => {
    box.insertAdjacentHTML('beforeend', '<div class="ba-list"></div>')
    const again = (key) => { edit = key; $('.ba-list', box).innerHTML = ''; drawn = ''; paint(box) }
    box.addEventListener('click', (e) => {
      const b = e.target.closest('[data-act]'), v = b?.dataset.v
      switch (b?.dataset.act) {
        case 'ba-edit': again(v); break
        case 'ba-add': again(''); break
        case 'ba-cancel': again(null); break
        case 'ba-delete': decide({ component: id, event: 'delete', target: v }); break
      }
    })
    box.addEventListener('submit', async (e) => {
      e.preventDefault()
      const key = e.target.dataset.key, words = $('textarea', e.target).value.trim()
      if (words && !(await decide(key ? { component: id, event: 'edit', target: key, text: words } : { component: id, event: 'add', text: words })).ok) return // his words stay
      again(null)
    })
    paint(box)
  }, paint, text(c.description))
}

/** A bot's picture as the Android app takes it (as the engine's notes have it). */
export const picture = (v) => v.kind === 'image' ? { img: v.path?.split('/').pop() } : v.kind === 'emoji' ? { emoji: v.text } : v.mascot ? { mascot: v.mascot, tile: v.tile, rim: v.rim } : {}

function menu() {
  const { t, icon } = ui
  const rows = (box) => {
    for (const e of box.querySelectorAll('.list')) e.remove()
    box.insertAdjacentHTML('beforeend', ui.group([
      shellApp()?.pins ? ui.row(t('Pin to home screen'), { icon: 'push-pin', act: 'ba-pin' }) : '',
      ui.row(t('Notifications of this app'), { icon: 'bell-simple', on: !A.app.muted, act: 'ba-mute' }),
      pageApp() && hasList() ? ui.row(t('Things to decide'), { icon: 'hand-palm', act: 'ba-list-open', value: String(waiting() || ''), end: icon('caret-right', 'mark') }) : '',
      requests().length ? ui.row(t('What this app does directly'), { icon: 'hand-tap', act: 'ba-direct', end: icon('caret-right', 'mark') }) : '',
      A.app.screens?.length > 1 ? ui.row(t('Earlier screens'), { icon: 'clock-counter-clockwise', act: 'ba-screens', end: icon('caret-right', 'mark') }) : '',
    ]))
  }
  ui.openSheet(t("%@'s app", A.app.name), rows, (box) => { if (A.app && $('[role="switch"]', box)?.getAttribute('aria-checked') !== String(!A.app.muted)) rows(box) })
}

/** What a page may have the bot's program do, in the words of the app's declaration. */
function directSheet() {
  const { t, esc, icon } = ui, rows = (kind, ic) => requests().filter((r) => r.kind === kind).map((r) => `<div class="ba-row">${icon(ic)}<span class="grow">${esc(r.label)}</span></div>`).join('')
  ui.openSheet(t('What this app does directly'), (box) => box.insertAdjacentHTML('beforeend', `<div class="ba-list"><div class="ba-box">${rows('action', 'pencil-simple')}${rows('query', 'magnifying-glass')}</div></div>`), null,
    A.app.direct === false ? t('Not available here: this bot lives on another computer.') : t('A tap in the app does these at once, without asking the bot. Each change is written down for it.'))
}

/** The last screens: the one in use marked, the others a tap away. */
function screensSheet() {
  const { t, esc } = ui
  const day = (at) => new Date(at).toDateString() === new Date().toDateString() ? t('Today') : new Date(at).toLocaleDateString(document.documentElement.lang, { day: 'numeric', month: 'long' })
  let drawn = ''
  const paint = (box) => {
    if (!A.app) return
    const html = A.app.screens.map((s) => `<div class="ba-row"><div class="grow"><div class="t">${esc(s.title)}</div><div class="l">${esc(day(s.at))}</div></div>${s.used ? `<span class="ba-used">${esc(t('In use'))}</span>`
      : `<button class="btn" data-act="ba-use" data-v="${esc(s.id)}" aria-label="${esc(`${t('Use this one')}: ${s.title}`)}">${esc(t('Use this one'))}</button>`}</div>`).join('')
    if (html !== drawn) { drawn = html; $('.ba-box', box).innerHTML = html }
  }
  ui.openSheet(t('Earlier screens'), (box) => { box.insertAdjacentHTML('beforeend', '<div class="ba-list"><div class="ba-box"></div></div>'); paint(box) }, paint,
    t('Going back changes only the screen. Items and decisions stay as they are.'))
}

// MARK: Taps

const decide = (m) => ui.act('app.decide', { bot: A.bot, ...m })
/** The same decision with another reason, or none. */
const reason = (d, words) => decide({ component: d.component, event: d.event, target: d.target, ...(words ? { text: words } : {}) })
function sendOther() {
  const d = A.app?.decisions.find((x) => x.target === A.why && x.stage === 'pending'), field = $('#ba-other')
  if (d && field && field.value.trim() !== (d.text || '')) reason(d, field.value.trim())
}

/** A tap in the app (`ba-*`); true when it was one. */
export async function appAct(act, d) {
  // From a page that broke, out of the app at once, however many steps it took.
  if (act === 'ba-back') { stepBack(A.app && pageApp() && !A.list && pageBroken() ? deep() : 1); return true }
  const a = A.app
  if (!a) return true
  switch (act) {
    case 'ba-chat': ui.closeSheet(); ui.whenSettled(() => ui.openCard(a.home)); break
    case 'ba-menu': menu(); break
    case 'ba-screens': screensSheet(); break
    case 'ba-direct': directSheet(); break
    case 'ba-press': press(d.v); break
    case 'ba-list-open': ui.closeSheet(); ui.whenSettled(openList); break
    case 'ba-again-page': retry(); break
    case 'ba-use': {
      const s = a.screens.find((x) => x.id === d.v), r = await ui.act('app.use', { bot: A.bot, screen: d.v })
      if (r.ok) { ui.closeSheet(); ui.toast(ui.t('Screen in use: %@', s?.title || ''), 'success') }
      break
    }
    case 'ba-changed': changedSheet(); break
    case 'ba-keep': ui.closeSheet(); ui.act('app.keep', { bot: A.bot }); break
    case 'ba-pin': ui.closeSheet(); shell()?.pin({ bot: A.bot, name: a.name, ...picture(a.avatar) }).catch((e) => ui.toast(e.message, 'danger')); break
    case 'ba-again': broken.delete(d.v); stuck.delete(d.v); draw(); break
    case 'ba-mute': ui.act('app.mute', { bot: A.bot, on: !a.muted }); break
    case 'ba-filter': A.filter = d.v; draw(); $('#botapp .set-scroll').scrollTop = 0; break
    case 'ba-go': go(value(part(d.c).value).open); break
    case 'ba-open': detail(d.v); break
    case 'ba-list': listSheet(d.c); break
    case 'ba-undo': ui.act('app.undo', { bot: A.bot, decision: d.v }); break
    case 'ba-send': ui.act('app.send', { bot: A.bot }); break
    case 'ba-do': {
      // The card just became one line: a second tap of the same finger would land on the next card.
      if (Date.now() - A.tappedAt < 300) break
      A.tappedAt = Date.now()
      if ($('.ba-asked')) A.show = d.v
      ui.closeSheet()
      A.why = d.v
      A.other = false
      decide({ component: d.c, event: d.e, target: d.v })
      break
    }
    case 'ba-why': { const x = a.decisions.find((y) => y.id === d.v); A.other = false; if (x) reason(x, x.text === d.w ? '' : d.w); break }
    case 'ba-other': {
      const x = a.decisions.find((y) => y.id === d.v), on = !A.other
      A.other = on
      if (x?.text) await reason(x, '')
      draw()
      if (on) $('#ba-other')?.focus()
      break
    }
  }
  return true
}