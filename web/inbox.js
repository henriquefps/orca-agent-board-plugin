// The phone's Inbox (docs/inbox.md, docs/phone.md "The Inbox"): a tab with what waits on you across every
// conversation on main. The engine keeps the rows (one per conversation, its turn ends newest first) and sends them as
// `inbox` lines (all of them, then the rows that changed); this page groups and filters them (lib.js `inboxView`). A
// row's tap opens its conversation: the phone's chat at the message, else Orca mobile, else (the agent is gone) the
// whole message in place. Answered is the engine's: a message of yours after the turn end. With the AI analysis, a
// row shows its conversation's brief (what it is for, what it needs from you now, the effort), the plan orders the
// rows into Now, Later and No pending ask with a reason each, and a turn a plain yes answers offers Go ahead. The open
// chat shows the same row as a card after its last message (chat.js).
import { applyInbox, effortLabel, inboxAge, inboxShownState, inboxView, markdown, offersGoAhead, plainText, rowBrief, waitsOnYou } from './lib.js'

let ui = null
const rows = new Map()
const I = { loaded: false, on: null, allBranches: false, ai: null, plan: null, expanded: new Set() }
const $ = (sel, el = document) => el.querySelector(sel)

/** What app.js lends: send, strings, icons, toasts, sheets, grouped rows, the chat's route and the tab store. */
export function initInbox(u) { ui = u }

/** An `inbox` line. */
export function inboxLine(m) {
  applyInbox(rows, m)
  I.loaded = true
  I.on = m.on !== false
  I.allBranches = !!m.allBranches
  I.ai = m.ai || null
  I.plan = m.plan || null
}

/** The computer's switch (Settings › Inbox); null before the first line. Off, no rows come. */
export const inboxOn = () => I.on
export const inboxBranches = () => I.allBranches
/** The AI analysis: `{on, missing, analysed, failed, usd, unknown, limit, offByLimit, models}` (today's counts and
 *  spend, the brief's and the plan's models), or null before the first line. */
export const inboxAI = () => I.ai
/** The row of a card's conversation (the chat's card), or undefined. */
export const inboxRowOfCard = (cardId) => [...rows.values()].find((r) => r.cardId === cardId)
/** The badge: rows waiting on you (the board's profile). */
export const inboxWaiting = () => [...rows.values()].filter(waitsOnYou).length

const STATE = {
  question: ['hand-palm', 'c-waiting', 'question'], action: ['hand-tap', 'c-waiting', 'action'], blocked: ['warning-circle', 'c-failed', 'blocked'],
  finished: ['check-circle', 'c-done', 'finished'], decision: ['signpost', 'c-waiting', 'decision'], plan: ['lightbulb', 'c-unread', 'plan'],
}
const CHIP = {
  waiting: ['hand-palm', 'c-waiting', 'Waiting on you · %d'], unanswered: ['circle-dashed', 'c-unread', 'Not answered · %d'], decision: ['signpost', 'c-waiting', 'Decisions · %d'], plan: ['lightbulb', 'c-unread', 'Plans · %d'],
  finished: ['check-circle', 'c-done', 'Finished · %d'], archived: ['archive', 'c-done', 'Archived · %d'],
}
const GROUP = { waiting: 'Waiting on you', fyi: 'For your information', now: 'Now', later: 'Later', clear: 'No pending ask',
  decision: 'Decisions', plan: 'Plans', finished: 'Finished', unanswered: 'Not answered', archived: 'Archived' }

/** The state pill. An answered turn end no longer has that state: "Answered", or "Working" when the board shows the
 *  conversation going again (the old state stays in the data). */
export function inboxPill(turn, working = false) {
  const shown = inboxShownState(turn, working)
  const [ic, tone, label] = shown === 'working' ? ['circle-notch', 'c-working', 'Working'] : shown === 'answered' ? ['check', 'c-done', 'Answered']
    : STATE[shown] || STATE.finished
  return `<span class="ipill ${tone}">${ui.icon(ic)}${ui.esc(ui.t(label))}</span>`
}

/** The AI's mark (its words for a screen reader: `label`). */
export const sparkle = (label) => `${ui.icon('sparkle', 'isum-ic')}<span class="sr-only">${ui.esc(ui.t(label))}: </span>`
/** v3's summary's mark, or nothing. */
export const inboxSparkle = (turn) => turn.summary ? sparkle('Summary') : ''
/** A brief's effort chip ("Quick · 1 min"), or nothing. */
export const effortChip = (b) => { const l = effortLabel(ui.t, b); return l ? `<span class="ieffort">${ui.esc(l)}</span>` : '' }

export const inboxWhen = (turn) => `<span class="time">${ui.esc(inboxAge(ui.t, turn.at))}</span>`

/** "Go ahead": a quiet button that sends it to the row's chat (`attr` names the tap: the list's or the chat's). */
export const goAheadButton = (attr) => `<button class="quiet igo" ${attr}>${ui.icon('check')}${ui.esc(ui.t('Go ahead'))}</button>`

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
        <button class="icon-btn" data-act="usage" aria-label="${esc(t('Account usage'))}">${icon('gauge')}</button>
        <button class="icon-btn" data-act="settings" aria-label="${esc(t('Settings'))}">${icon('gear')}</button></div>
        <div class="pills" id="ib-chips"></div></header>
      <div class="ib-body" id="ib-body"></div>`
    initSwipe($('#ib-body', box))
  }
  $('#ib-profile').textContent = S.header?.profile?.title || t('All')
  // The plan orders the groups while AI is on.
  const v = inboxView(rows.values(), store.get('inboxChip', null), I.ai?.on ? I.plan : null)
  const open = store.get('inboxClearOpen', false)
  const set = (el, html) => { if (el._html !== html) { el._html = html; el.innerHTML = html } } // a redraw mid-swipe would drop it
  set($('#ib-chips'), v.chips.map((c) => {
    const [ic, tone, label] = CHIP[c.key]
    return `<button class="pill ${c.on ? 'on' : ''}" aria-pressed="${c.on}" data-act="ib-chip" data-chip="${c.key}">${icon(ic, tone)}<span>${esc(t(label, c.count))}</span></button>`
  }).join(''))
  $('#ib-chips').hidden = !v.chips.length
  set($('#ib-body'), ui.banner() + (!I.loaded ? `<div class="empty">${icon('circle-notch', 'spin')}<span>${esc(t('loading…'))}</span></div>`
    : !v.groups.length ? `<div class="empty">${icon('tray')}<span>${esc(t(I.allBranches ? 'Nothing here yet: each conversation shows once it ends a turn.' : 'Nothing here yet: each conversation on main shows once it ends a turn.'))}</span></div>`
    : v.groups.map((g) => {
      const name = esc(t(GROUP[g.key])), shut = g.collapsed && !open
      // No pending ask folds away (its count on the heading), open or shut per phone.
      const head = g.collapsed ? `<button class="eyebrow ifold" data-act="ib-fold" aria-expanded="${!shut}">${name} · ${g.rows.length}${icon(shut ? 'caret-down' : 'caret-up')}</button>`
        : `<div class="eyebrow">${name}</div>`
      return `<section aria-label="${name}">${head}${shut ? '' : `<div class="list">${g.rows.map((r) => rowHtml(r, v.reasons.get(r.key))).join('')}</div>`}</section>`
    }).join('')))
}

/** A row: the state, title, age and ⋯, where it lives, then its brief (what it is for, dimmed; what it needs from you
 *  now; the effort) and the plan's reason; without a brief, its message (or v3's summary), dimmed once answered. */
function rowHtml(r, reason) {
  const { esc, icon, t } = ui
  const open = I.expanded.has(r.key) && !r.chat && !r.mobile
  const b = !open && rowBrief(r)
  const text = r.turn.summary || plainText(r.turn.text)
  const chip = b ? effortChip(b) : ''
  return `<div class="irow ${waitsOnYou(r) ? 'waits' : ''}" data-row="${esc(r.key)}" data-act="ib-open"${!r.chat && !r.mobile ? ` aria-expanded="${open}"` : ''}>
    <div class="ir1">${inboxPill(r.turn, r.working)}<span class="ititle">${esc(r.title)}</span>${inboxWhen(r.turn)}
      <button class="icon-btn more" data-act="ib-menu" aria-label="${esc(t('Actions'))}">${icon('dots-three')}</button></div>
    <div class="iwhere">${esc([r.project, r.branch].filter(Boolean).join(' · '))}</div>
    ${open ? `<div class="md imd">${r.turn.text ? markdown(r.turn.text) : `<span class="dim">${esc(t('No text.'))}</span>`}</div>`
      : b ? `${b.ask && b.about ? `<div class="iabout">${esc(b.about)}</div>` : ''}<div class="iask">${esc(b.ask || b.about)}</div>`
      : text ? `<div class="imsg ${r.turn.summary ? 'isum' : ''} ${r.turn.answeredAt ? 'dim' : ''}">${inboxSparkle(r.turn)}${esc(text)}</div>` : ''}
    ${chip || reason ? `<div class="inote">${chip}${reason ? `<span class="ireason">${sparkle('Why')}${esc(reason)}</span>` : ''}</div>` : ''}
    ${offersGoAhead(r) ? `<div class="iacts">${goAheadButton('data-act="ib-go"')}</div>` : ''}</div>`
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
    r.mobile ? row(t('Open in Orca mobile'), { icon: 'arrow-square-out', act: 'ib-orca', data: { row: r.key } }) : '',
    row(t(r.archived ? 'Unarchive' : 'Archive'), { icon: 'archive', act: 'ib-archive', data: { row: r.key } }),
  ])), null, [r.project, r.branch, r.machine].filter(Boolean).join(' · '))
}

/** A row's tap: the phone's chat at the message, else Orca mobile, else (the agent is gone) the whole message in place. */
function openRow(r) {
  if (r.chat) return ui.openChat(r.cardId, { at: r.turn.itemId || null })
  if (r.mobile) return ui.openOrca(r.mobile)
  if (!I.expanded.delete(r.key)) I.expanded.add(r.key)
  renderInbox()
}

/** Go ahead from the list: `chat.send` to the row's chat (the engine reads its fence when the chat is not open). */
async function goAhead(r, b) {
  b.disabled = true
  const res = await ui.act('chat.send', { key: r.cardId, text: ui.t('Go ahead') })
  b.disabled = false
  if (res.ok) ui.toast(ui.t('Sent'), 'success', 2)
}

/** The Inbox's taps (`data-act` starting with `ib-`); true when handled. */
export async function inboxAct(act, d, target) {
  const r = rows.get(d.row || target.closest('[data-row]')?.dataset.row)
  switch (act) {
    case 'ib-chip': ui.store.set('inboxChip', ui.store.get('inboxChip', null) === d.chip ? null : d.chip); renderInbox(); return true
    case 'ib-fold': ui.store.set('inboxClearOpen', !ui.store.get('inboxClearOpen', false)); renderInbox(); return true
    case 'ib-open': if (r && !target.closest('.irow')?._swiped) openRow(r); return true
    case 'ib-go': if (r) await goAhead(r, target); return true
    case 'ib-orca': ui.closeSheet(); if (r) ui.openOrca(r.mobile); return true
    case 'ib-menu': if (r) rowMenu(r); return true
    case 'ib-archive': ui.closeSheet(); if (r) await archive(r.key); return true
  }
  return false
}
