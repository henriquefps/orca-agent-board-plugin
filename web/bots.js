// The phone's Bots tab (docs/phone.md "The Bots"): the bots that need the person first, then every bot of every
// computer in Orca's groups. The engine sends them as the `bots` section of its state; this page
// filters them by the search's words (app.js has the field) and folds them.
import { plainText, silentReply } from './lib.js'

let ui = null, query = ''
const $ = (sel, el = document) => el.querySelector(sel)

/** What app.js lends: the state, strings, icons, `sync`, a bot's picture, the store and a card's tap. */
export function initBots(u) { ui = u }

const all = () => ui.S.bots?.bots || []
/** The tab shows while some computer has a bot. */
export const hasBots = () => all().length > 0
/** What a bot's app has for the person to decide. */
const decides = (b) => b.app?.count > 0
/** The badge: bots with a chat that waits on the person, or an app with something to decide. */
export const botsWaiting = () => all().filter((b) => b.ask || decides(b)).length

const STATE = { needsYou: ['hand-palm', 'Needs you'], working: ['circle-notch', 'Working'], paused: ['pause-circle', 'Paused'], idle: [null, 'Idle'] }

/** What the tab is searching for, and a new search. */
export const botsQuery = () => query
export function searchBots(q) { query = q; renderBots() }

/** Draws the tab: its header once, then the rows, each kept by its bot so a live change
 *  leaves the page where it is. */
export function renderBots() {
  const { t, esc, icon, S, store, sync } = ui
  const box = $('#bots')
  if (!box._built) {
    box._built = true
    box.innerHTML = `<header class="top" id="bt-top"><div class="bar"><h1>${esc(t('Bots'))}</h1><span class="grow"></span>
        <button class="icon-btn" data-act="usage" aria-label="${esc(t('Account usage'))}">${icon('gauge')}</button>
        <button class="icon-btn" data-act="settings" aria-label="${esc(t('Settings'))}">${icon('gear')}</button></div></header>
      <div class="ib-body"><div id="bt-note"></div><div id="bt-body"></div><div id="bt-none"></div></div>`
  }
  const groups = new Map((S.bots?.groups || []).map((g) => [g.key, g.name]))
  const hosts = new Set(all().map((b) => b.host)).size > 1
  const words = query.toLowerCase().split(/\s+/).filter(Boolean)
  const match = (b, ...shown) => { const text = [b.name, groups.get(b.group), hosts ? b.host : '', ...shown].join(' ').toLowerCase(); return words.every((w) => text.includes(w)) }
  const need = all().filter((b) => b.ask && match(b, plainText(b.ask.text)))
  const apps = all().filter((b) => decides(b) && match(b, b.app.text))
  const rest = all().filter((b) => match(b, plainText(b.line || ''), decides(b) ? b.app.text : ''))
  const folds = store.get('botFolds', [])
  const lists = [...groups].map(([key, name]) => ({ key, name, bots: rest.filter((b) => b.group === key), shut: !words.length && folds.includes(key) }))
  lists.push({ key: 'loose', bots: rest.filter((b) => !groups.has(b.group)) })
  const row = (b, ask) => ({ key: b.id, b, ask, hosts })
  const sections = [
    ...(need.length || apps.length ? [{ key: 'need', title: t('Need you · %d', new Set([...need, ...apps]).size),
      rows: [...need.map((b) => row(b, b.ask)), ...apps.map((b) => ({ ...row(b, { text: b.app.text, time: b.time }), key: `app:${b.id}` }))] }] : []),
    ...lists.filter((l) => l.bots.length).map((l, i) => ({ key: `list:${l.key}`, title: i ? '' : t('All bots'),
      rows: [...(l.name ? [{ key: 'head', group: l }] : []), ...(l.shut ? [] : l.bots.map((b) => row(b)))] })),
  ]
  set($('#bt-note'), ui.banner() + ui.offlineLine(!S.saved, S.saved))
  sync($('#bt-body'), sections, (s) => s.key, makeSection, (e, s) => {
    set(e.firstChild, esc(s.title))
    e.firstChild.hidden = !s.title
    sync(e.lastChild, s.rows, (r) => r.key, () => document.createElement('button'), (x, r) => r.group ? headRow(x, r.group) : botRow(x, r))
  })
  set($('#bt-none'), sections.length ? '' : `<div class="empty">${icon('robot')}<span>${esc(t(words.length ? 'No bot matches.' : 'No bots.'))}</span></div>`)
}

const set = (el, html) => { if (el._html !== html) { el._html = html; el.innerHTML = html } }

function makeSection() {
  const s = document.createElement('section')
  s.innerHTML = '<h2 class="eyebrow"></h2><div class="list"></div>'
  return s
}

/** A group's first row: its name and how many bots; a tap folds it. */
function headRow(x, g) {
  const { t, esc, icon } = ui
  x.className = 'brow bhead'
  Object.assign(x.dataset, { act: 'bt-fold', key: g.key })
  x.setAttribute('aria-expanded', !g.shut)
  set(x, `<span class="bpic btile">${icon('folder')}</span><span class="btext"><span class="b1"><span class="bname">${esc(g.name)}</span></span>
    <span class="b2">${esc(t(g.bots.length === 1 ? '%d bot' : '%d bots', g.bots.length))}</span></span>${icon(g.shut ? 'caret-down' : 'caret-up')}`)
}

/** A bot: its picture with its state, its name (and computer), what it asks or last said, and when. */
function botRow(x, { b, ask, hosts }) {
  const { t, esc, icon, avatar } = ui
  const [ic, label] = STATE[b.state] || STATE.idle
  x.className = `brow ${ask ? 'asks' : ''} ${b.stale || b.state === 'paused' ? 'off' : ''} ${b.group && !ask ? 'in' : ''}`
  Object.assign(x.dataset, { act: 'bt-open', id: b.id, ask: ask && ask === b.ask ? '1' : '' })
  set(x, `<span class="bpic">${avatar(b.avatar || {})}${ic ? `<span class="bstate s-${b.state}">${icon(ic, b.state === 'working' ? 'spin' : '')}</span>` : ''}</span>
    <span class="btext"><span class="b1"><span class="bname">${esc(b.name)}</span><span class="sr-only">, ${esc(t(label))}</span>${hosts ? `<span class="bhost">${b.stale ? icon('wifi-slash') : ''}${esc(b.host)}</span>` : ''}</span>
    <span class="b2"><span class="bline">${esc(plainText(ask ? ask.text : (decides(b) ? b.app.text : silentReply(b.line, false, true) ? '' : b.line) || '') || t(label))}</span>${ask?.more ? `<span class="bmore">+${ask.more}</span>` : ''}<span class="time">${esc(ask ? ask.time : b.time)}</span></span></span>`)
}

/** A tap in the tab (`bt-*`); true when it was one. */
export function botsAct(act, d) {
  if (act === 'bt-open') {
    const b = all().find((x) => x.id === d.id)
    if (b?.app && !d.ask) ui.openApp(b.id)
    else if (b) ui.openCard(d.ask && b.ask ? b.ask.open : b.home)
  } else if (act === 'bt-fold') {
    const folds = ui.store.get('botFolds', [])
    ui.store.set('botFolds', folds.includes(d.key) ? folds.filter((k) => k !== d.key) : [...folds, d.key])
    renderBots()
  } else return false
  return true
}
