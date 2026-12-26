// The phone's Bots tab (docs/phone.md "The Bots"): the bots that need the person first, then every bot of every
// computer in Orca's groups. The engine sends them as the `bots` section of its state; this page searches and folds.
import { plainText } from './lib.js'

let ui = null, query = ''
const $ = (sel, el = document) => el.querySelector(sel)

/** What app.js lends: the state, strings, icons, `sync`, a bot's picture, the store and a card's tap. */
export function initBots(u) { ui = u }

const all = () => ui.S.bots?.bots || []
/** The tab shows while some computer has a bot. */
export const hasBots = () => all().length > 0
/** The badge: bots with a chat that waits on the person. */
export const botsWaiting = () => all().filter((b) => b.ask).length

const STATE = { needsYou: ['hand-palm', 'Needs you'], working: ['circle-notch', 'Working'], paused: ['pause-circle', 'Paused'], idle: [null, 'Idle'] }

/** Draws the tab: its header once (the search keeps its focus), then the rows, each kept by its bot so a live change
 *  leaves the page where it is. */
export function renderBots() {
  const { t, esc, icon, S, store, sync } = ui
  const box = $('#bots')
  if (!box._built) {
    box._built = true
    box.innerHTML = `<header class="top" id="bt-top"><div class="bar"><h1>${esc(t('Bots'))}</h1><span class="grow"></span>
        <button class="icon-btn" data-act="usage" aria-label="${esc(t('Account usage'))}">${icon('gauge')}</button>
        <button class="icon-btn" data-act="settings" aria-label="${esc(t('Settings'))}">${icon('gear')}</button></div>
        <div class="search">${icon('magnifying-glass')}<input type="search" enterkeyhint="search" autocomplete="off" placeholder="${esc(t('Search bots'))}" aria-label="${esc(t('Search bots'))}"></div></header>
      <div class="ib-body"><div id="bt-note"></div><div id="bt-body"></div><div id="bt-none"></div></div>`
    $('input', box).addEventListener('input', (e) => { query = e.target.value; renderBots() })
  }
  const groups = new Map((S.bots?.groups || []).map((g) => [g.key, g.name]))
  const hosts = new Set(all().map((b) => b.host)).size > 1
  const words = query.toLowerCase().split(/\s+/).filter(Boolean)
  const match = (b, ...shown) => { const text = [b.name, groups.get(b.group), hosts ? b.host : '', ...shown].join(' ').toLowerCase(); return words.every((w) => text.includes(w)) }
  const need = all().filter((b) => b.ask && match(b, plainText(b.ask.text)))
  const rest = all().filter((b) => match(b, plainText(b.line || '')))
  const folds = store.get('botFolds', [])
  const lists = [...groups].map(([key, name]) => ({ key, name, bots: rest.filter((b) => b.group === key), shut: !words.length && folds.includes(key) }))
  lists.push({ key: 'loose', bots: rest.filter((b) => !groups.has(b.group)) })
  const row = (b, ask) => ({ key: b.id, b, ask, hosts })
  const sections = [
    ...(need.length ? [{ key: 'need', title: t('Need you · %d', need.length), rows: need.map((b) => row(b, b.ask)) }] : []),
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
  Object.assign(x.dataset, { act: 'bt-open', id: b.id, ask: ask ? '1' : '' })
  set(x, `<span class="bpic">${avatar(b.avatar || {})}${ic ? `<span class="bstate s-${b.state}">${icon(ic, b.state === 'working' ? 'spin' : '')}</span>` : ''}</span>
    <span class="btext"><span class="b1"><span class="bname">${esc(b.name)}</span><span class="sr-only">, ${esc(t(label))}</span>${hosts ? `<span class="bhost">${b.stale ? icon('wifi-slash') : ''}${esc(b.host)}</span>` : ''}</span>
    <span class="b2"><span class="bline">${esc(plainText(ask ? ask.text : b.line || '') || t(label))}</span>${ask?.more ? `<span class="bmore">+${ask.more}</span>` : ''}<span class="time">${esc(ask ? ask.time : b.time)}</span></span></span>`)
}

/** A tap in the tab (`bt-*`); true when it was one. */
export function botsAct(act, d) {
  if (act === 'bt-open') {
    const b = all().find((x) => x.id === d.id)
    if (b) ui.openCard(d.ask && b.ask ? b.ask.open : b.home)
  } else if (act === 'bt-fold') {
    const folds = ui.store.get('botFolds', [])
    ui.store.set('botFolds', folds.includes(d.key) ? folds.filter((k) => k !== d.key) : [...folds, d.key])
    renderBots()
  } else return false
  return true
}
