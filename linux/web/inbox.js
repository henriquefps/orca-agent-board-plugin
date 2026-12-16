// The phone's Inbox (docs/inbox.md, docs/phone.md "The Inbox"): the second tab, what waits on you across every
// conversation on main. The engine keeps the rows (one per conversation, its turn ends newest first) and sends them as
// `inbox` lines (all of them, then the rows that changed); this page groups and filters them (lib.js `inboxView`), and
// shows a row's detail at `#inbox=<row key>`. Answered is the engine's: a message of yours after the turn end. With the
// AI analysis, a long message shows its summary (marked with a sparkle) and the replies the agent offered are buttons that
// fill the reply field (the detail's, or the chat's composer from the list) without sending.
import { applyInbox, inboxAge, inboxOptions, inboxShownState, inboxView, markdown, plainText, waitsOnYou } from './lib.js'

let ui = null
const rows = new Map()
const I = { loaded: false, allBranches: false, ai: null, open: null, earlier: null, expanded: new Set() }
const $ = (sel, el = document) => el.querySelector(sel)

/** What app.js lends: send, strings, icons, toasts, sheets, grouped rows, the chat's routes and the tab store. */
export function initInbox(u) { ui = u }

/** An `inbox` line. */
export function inboxLine(m) {
  applyInbox(rows, m)
  I.loaded = true
  I.allBranches = !!m.allBranches
  I.ai = m.ai || null
  if (I.open && (m.full || (m.rows || []).some((r) => r.key === I.open))) { if (rows.get(I.open)?.count !== I.earlier?.count) loadEarlier(); drawDetail() }
}

export const inboxBranches = () => I.allBranches
/** The AI analysis: `{on, missing, analysed, failed}` (today's counts), or null before the first line. */
export const inboxAI = () => I.ai
export const inboxRow = (key) => rows.get(key)
/** The badge: rows waiting on you (the board's profile). */
export const inboxWaiting = () => [...rows.values()].filter(waitsOnYou).length

const STATE = {
  question: ['hand-palm', 'c-waiting', 'question'], blocked: ['warning-circle', 'c-failed', 'blocked'], finished: ['check-circle', 'c-done', 'finished'],
  decision: ['signpost', 'c-waiting', 'decision'], plan: ['lightbulb', 'c-unread', 'plan'],
}
const CHIP = {
  waiting: ['hand-palm', 'c-waiting', 'Waiting on you · %d'], unanswered: ['circle-dashed', 'c-unread', 'Not answered · %d'], decision: ['signpost', 'c-waiting', 'Decisions · %d'], plan: ['lightbulb', 'c-unread', 'Plans · %d'],
  finished: ['check-circle', 'c-done', 'Finished · %d'], archived: ['archive', 'c-done', 'Archived · %d'],
}
const GROUP = { waiting: 'Waiting on you', fyi: 'For your information', decision: 'Decisions', plan: 'Plans', finished: 'Finished', unanswered: 'Not answered', archived: 'Archived' }

/** The state pill. An answered turn end no longer has that state: "Answered", or "Working" when the board shows the
 *  conversation going again (the old state stays in the data). */
function pill(turn, working = false) {
  const shown = inboxShownState(turn, working)
  const [ic, tone, label] = shown === 'working' ? ['circle-notch', 'c-working', 'Working'] : shown === 'answered' ? ['check', 'c-done', 'Answered']
    : STATE[shown] || STATE.finished
  return `<span class="ipill ${tone}">${ui.icon(ic)}${ui.esc(ui.t(label))}</span>`
}

/** The summary, marked as one, or nothing. */
const summary = (turn) => turn.summary ? `${ui.icon('sparkle', 'isum-ic')}<span class="sr-only">${ui.esc(ui.t('Summary'))}: </span>` : ''

/** The replies the agent offered, as buttons (only where a reply can be sent). */
const options = (r) => r.chat && inboxOptions(r.turn).length
  ? `<div class="iopts">${inboxOptions(r.turn).map((o) => `<button class="sugg" data-act="ib-option" data-text="${ui.esc(o)}">↳ <span>${ui.esc(o)}</span></button>`).join('')}</div>` : ''

const when = (turn) => `<span class="time">${ui.esc(inboxAge(ui.t, turn.at))}</span>`

// MARK: The list

/** Draws the Inbox tab: its header (the profile picker, Settings, the chips) and the groups of rows. */
export function renderInbox() {
  const { t, esc, icon, S, store } = ui
  const box = $('#inbox')
  if (!box._built) {
    box._built = true
    box.innerHTML = `<header class="top" id="ib-top"><div class="bar">
        <button class="ctl" data-act="profiles">${icon('push-pin')}<span class="label" id="ib-profile"></span>${icon('caret-down')}</button>
        <span class="grow"></span>
        <button class="icon-btn" data-act="settings" aria-label="${esc(t('Settings'))}">${icon('gear')}</button></div>
        <div class="pills" id="ib-chips"></div></header>
      <div class="ib-body" id="ib-body"></div>`
    initSwipe($('#ib-body', box))
  }
  $('#ib-profile').textContent = S.header?.profile?.title || t('All')
  const v = inboxView(rows.values(), store.get('inboxChip', null))
  const set = (el, html) => { if (el._html !== html) { el._html = html; el.innerHTML = html } } // a redraw mid-swipe would drop it
  set($('#ib-chips'), v.chips.map((c) => {
    const [ic, tone, label] = CHIP[c.key]
    return `<button class="pill ${c.on ? 'on' : ''}" aria-pressed="${c.on}" data-act="ib-chip" data-chip="${c.key}">${icon(ic, tone)}<span>${esc(t(label, c.count))}</span></button>`
  }).join(''))
  $('#ib-chips').hidden = !v.chips.length
  set($('#ib-body'), !I.loaded ? `<div class="empty">${icon('circle-notch', 'spin')}<span>${esc(t('loading…'))}</span></div>`
    : !v.groups.length ? `<div class="empty">${icon('tray')}<span>${esc(t(I.allBranches ? 'Nothing here yet: each conversation shows once it ends a turn.' : 'Nothing here yet: each conversation on main shows once it ends a turn.'))}</span></div>`
    : v.groups.map((g) => `<section aria-label="${esc(t(GROUP[g.key]))}"><div class="eyebrow">${esc(t(GROUP[g.key]))}</div><div class="list">${g.rows.map(rowHtml).join('')}</div></section>`).join(''))
}

function rowHtml(r) {
  const { esc, icon, t } = ui
  const text = r.turn.summary || plainText(r.turn.text)
  return `<div class="irow ${waitsOnYou(r) ? 'waits' : ''}" data-row="${esc(r.key)}" data-act="ib-open">
    <div class="ir1">${pill(r.turn, r.working)}<span class="ititle">${esc(r.title)}</span>${when(r.turn)}</div>
    <div class="iwhere">${esc([r.project, r.branch].filter(Boolean).join(' · '))}</div>
    ${text ? `<div class="imsg ${r.turn.summary ? 'isum' : ''} ${r.turn.answeredAt ? 'dim' : ''}">${summary(r.turn)}${esc(text)}</div>` : ''}
    ${options(r)}
    <div class="iacts">${r.chat ? `<button class="quiet" data-act="ib-reply">${icon('arrow-bend-up-left')}${esc(t('Reply'))}</button>` : ''}
      <button class="quiet" data-act="ib-chat">${icon('chat-circle')}${esc(t('Open chat'))}</button><span class="grow"></span>
      <button class="icon-btn more" data-act="ib-menu" aria-label="${esc(t('Actions'))}">${icon('dots-three')}</button></div></div>`
}

/** A swipe to the left past a third of the row archives it (back from Archived: unarchives). */
function initSwipe(body) {
  let s = null
  body.addEventListener('touchstart', (e) => {
    const row = e.target.closest('.irow')
    s = row && !e.target.closest('button') ? { row, x: e.touches[0].clientX, y: e.touches[0].clientY, dx: 0, on: false } : null
  }, { passive: true })
  body.addEventListener('touchmove', (e) => {
    if (!s) return
    const dx = e.touches[0].clientX - s.x, dy = e.touches[0].clientY - s.y
    if (!s.on && Math.abs(dx) > 12 && Math.abs(dx) > Math.abs(dy) * 1.5) s.on = true
    else if (!s.on && Math.abs(dy) > 12) { s = null; return }
    if (!s.on) return
    s.dx = Math.min(0, dx)
    s.row.style.transform = `translateX(${s.dx}px)`
    s.row.classList.add('swiping')
  }, { passive: true })
  body.addEventListener('touchend', () => {
    if (!s?.on) { s = null; return }
    const { row, dx } = s
    s = null
    row.classList.remove('swiping')
    row._swiped = true
    setTimeout(() => { row._swiped = false }, 400)
    if (-dx > row.offsetWidth / 3) { row.style.transform = 'translateX(-100%)'; archive(row.dataset.row) } else row.style.transform = ''
  })
}

async function archive(key, on = !rows.get(key)?.archived) {
  const r = await ui.act(on ? 'inbox.archive' : 'inbox.unarchive', { row: key })
  if (r.ok) ui.toast(ui.t(on ? 'Archived' : 'Back in the inbox'), 'success', 2)
  else renderInbox()
}

function rowMenu(r) {
  const { t, row, group } = ui
  ui.openSheet(r.title, (box) => box.insertAdjacentHTML('beforeend', group([
    row(t('Open conversation'), { icon: 'chat-circle', act: 'ib-chat', data: { row: r.key } }),
    r.mobile ? row(t('Open in Orca mobile'), { icon: 'arrow-square-out', act: 'ib-orca', data: { row: r.key } }) : '',
    row(t(r.archived ? 'Unarchive' : 'Archive'), { icon: 'archive', act: 'ib-archive', data: { row: r.key } }),
  ])), null, [r.project, r.branch, r.machine].filter(Boolean).join(' · '))
}

/** Opens the row's conversation: the phone's chat at the message (`focus`: the composer, for a reply; `fill`: a reply
 *  put in it, not sent), else Orca mobile. */
function openConversation(r, focus = false, fill = null) {
  if (r.chat) return ui.openChat(r.cardId, { at: r.turn.itemId || null, focus, fill })
  ui.openOrca(r.mobile)
}

/** An offered reply: into the detail's reply field when the row is open, else the chat's composer. Never sent. */
function optionReply(r, text) {
  const ta = inboxRowOpen() && $('#ib-text', view)
  if (!ta) return openConversation(r, true, text)
  ta.value = text
  ta.focus()
  ta.select()
}

/** The Inbox's taps (`data-act` starting with `ib-`); true when handled. */
export async function inboxAct(act, d, target) {
  const r = rows.get(d.row || target.closest('[data-row]')?.dataset.row || I.open)
  switch (act) {
    case 'ib-chip': ui.store.set('inboxChip', ui.store.get('inboxChip', null) === d.chip ? null : d.chip); renderInbox(); return true
    case 'ib-open': if (r && !target.closest('.irow')?._swiped) ui.goInbox(r.key); return true
    case 'ib-reply': if (r) openConversation(r, true); return true
    case 'ib-option': if (r) optionReply(r, d.text); return true
    case 'ib-chat': ui.closeSheet(); if (r) ui.whenSettled(() => openConversation(r)); return true
    case 'ib-orca': ui.closeSheet(); if (r) ui.openOrca(r.mobile); return true
    case 'ib-menu': if (r) rowMenu(r); return true
    case 'ib-archive': ui.closeSheet(); if (r) await archive(r.key); return true
    case 'ib-back': history.back(); return true
    case 'ib-send': return sendReply(), true
    case 'ib-earlier': I.expanded.has(d.id) ? I.expanded.delete(d.id) : I.expanded.add(d.id); drawDetail(); return true
  }
  return false
}

// MARK: A row's detail (`#inbox=<key>`): the whole message, the earlier turn ends, a reply field, the conversation.

let view = null
export const inboxRowOpen = () => !!view && !view.hidden

export function showInboxRow(key) {
  if (!view) {
    view = document.createElement('section')
    view.id = 'ib-detail'
    view.innerHTML = `<div class="set-head"><button class="icon-btn" data-act="ib-back" aria-label="${ui.esc(ui.t('Back'))}">${ui.icon('arrow-left')}</button>
      <div class="ct"><h1 tabindex="-1"></h1><div class="sub"></div></div>
      <button class="icon-btn" data-act="ib-menu" aria-label="${ui.esc(ui.t('Actions'))}">${ui.icon('dots-three')}</button></div>
      <div class="set-scroll"><div class="set-body"></div></div>`
    document.body.append(view)
  }
  const fresh = I.open !== key
  I.open = key
  view.hidden = false
  document.documentElement.classList.add('in-detail')
  if (fresh) { I.earlier = null; I.expanded.clear(); $('.set-scroll', view).scrollTop = 0; drawDetail(true); loadEarlier() }
}

export function hideInboxRow() {
  if (!view) return
  view.hidden = true
  I.open = null
  document.documentElement.classList.remove('in-detail')
}

async function loadEarlier() {
  const key = I.open
  const r = rows.get(key)
  if (!r || r.count < 2) { I.earlier = { count: r?.count, turns: [] }; return }
  const got = await ui.send('inbox.turns', { row: key })
  if (I.open !== key) return
  I.earlier = { count: r.count, turns: got.ok ? (got.result.turns || []).slice(1) : [] }
  drawDetail()
}

/** Draws the detail. The reply field is built once per row and kept, so an update never takes its text or the keyboard. */
function drawDetail(first = false) {
  if (!inboxRowOpen()) return
  const { t, esc, icon } = ui
  const r = rows.get(I.open)
  const body = $('.set-body', view)
  $('h1', view).textContent = r?.title || t('Inbox')
  $('.sub', view).textContent = r ? [r.project, r.branch, r.machine].filter(Boolean).join(' · ') : ''
  $('[data-act="ib-menu"]', view).hidden = !r
  if (first || !r) {
    body.innerHTML = `<div class="ib-msg"></div><div class="list ireply" hidden><textarea id="ib-text" rows="3" enterkeyhint="enter"></textarea>
      <div class="acts"><button class="btn primary" data-act="ib-send">${icon('paper-plane-right')}${esc(t('Send'))}</button></div></div><div class="ib-rest"></div>`
    $('#ib-text', view).placeholder = t('Reply')
  }
  if (!r) { $('.ib-msg', body).innerHTML = `<div class="empty"><span>${esc(t(I.loaded ? 'This row is no longer in the inbox.' : 'loading…'))}</span></div>`; return }
  const turn = r.turn
  const earlier = I.earlier?.turns || []
  $('.ib-msg', body).innerHTML = `<div class="ihead">${pill(turn, r.working)}${when(turn)}</div>
    ${turn.summary ? `<div class="list isum-box"><div class="imsg isum ${turn.answeredAt ? 'dim' : ''}">${summary(turn)}${esc(turn.summary)}</div>${options(r)}</div>` : options(r)}
    <div class="list imain"><div class="md">${turn.text ? markdown(turn.text) : `<span class="dim">${esc(t('No text.'))}</span>`}</div></div>`
  $('.ireply', body).hidden = !r.chat
  $('.ib-rest', body).innerHTML = `<div class="acts ib-acts"><button class="btn" data-act="ib-chat">${icon('chat-circle')}${esc(t('Open conversation'))}</button>
      <button class="btn" data-act="ib-archive">${icon('archive')}${esc(t(r.archived ? 'Unarchive' : 'Archive'))}</button></div>
    ${earlier.length ? `<div class="eyebrow">${esc(t('Earlier'))}</div><div class="list">${earlier.map((e) => {
      const open = I.expanded.has(e.id), text = plainText(e.text)
      return `<button class="irow early ${open ? 'open' : ''}" data-act="ib-earlier" data-id="${esc(e.id)}" aria-expanded="${open}">
        <span class="ir1">${pill({ ...e, answeredAt: null })}<span class="grow"></span>${when(e)}</span>
        ${open ? `<span class="md">${markdown(e.text)}</span>` : text ? `<span class="imsg">${esc(text)}</span>` : ''}</button>`
    }).join('')}</div>` : ''}`
}

/** The detail's Send: `chat.send` to the row's chat (the engine reads its fence when the chat is not open). */
async function sendReply() {
  const r = rows.get(I.open), ta = $('#ib-text', view)
  const text = ta?.value.trim()
  if (!r || !text) return
  ta.disabled = true
  const res = await ui.act('chat.send', { key: r.cardId, text })
  ta.disabled = false
  if (res.ok) { ta.value = ''; ui.toast(ui.t('Sent'), 'success', 2) }
}
