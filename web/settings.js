// Settings on the phone (docs/phone.md, "Settings"): full-screen pages, never a sheet. `#settings` is the list
// (grouped rows: icon, label, current value, chevron), `#settings/<screen>` each screen (a top bar with back and the
// title, one sentence saying what it covers, its controls in groups). app.js routes the hash here; Back goes
// screen → list → board, and the list comes back where it was scrolled. Everything saves on change. A screen marked
// `under` is reached from another screen, not the list (AI costs, from Inbox).
import { niceCeil, parseHostId, parseUsd, shortWhen, usdNumber } from './lib.js'
import { pushIsOn, pushScreen } from './push.js'
import { silenceScreen } from './silence.js'
import { shellApp, shellUpdate } from './shell.js'
import { inboxAI, inboxBranches } from './inbox.js'

/** The tasks' ledger's settings: an engine `tasks` line without its tasks (docs/tasks.md), or null before the first. */
let ledger = null
export function tasksLine({ tasks, removed, ...settings }) { ledger = settings; refreshSettings() }

let ui = null
let view = null, screen = null, listScroll = 0, pushLabel = ''

export function initSettings(u) {
  ui = u
}

const $ = (sel, el = document) => el.querySelector(sel)

/** The screens, in the list's order; `group` names the list group a screen's row sits in. */
const SCREENS = {
  appearance: { group: 'Preferences', icon: 'circle-half', title: 'Appearance', lead: 'Light, dark, or the same as the phone, for this app on this phone.' },
  'text-size': { group: 'Preferences', icon: 'text-aa', title: 'Text size', lead: 'How big the board, the chats and the sheets read on this phone.' },
  notifications: { group: 'Board', icon: 'bell-simple', title: 'Notifications', lead: 'What this phone is told about while you are away from the board.' },
  'card-tap': { group: 'Board', icon: 'hand-tap', title: 'Tapping a card opens', lead: 'Where a tap on a card takes you.' },
  inbox: { group: 'Board', icon: 'tray', title: 'Inbox', lead: 'Whether there is an Inbox tab, which conversations it gathers and whether AI reads them.' },
  tasks: { group: 'Board', icon: 'list-checks', title: 'Tasks', lead: 'Whether the computer keeps a list of what you asked your agents to do, across every chat you type in.' },
  machines: { group: 'Devices and apps', icon: 'desktop', title: 'Machines', lead: 'The computers this board reads, and how each one is doing now.' },
  'orca-mobile': { group: 'Devices and apps', icon: 'device-mobile', title: 'Orca mobile ids', lead: 'Lets Open in Orca mobile land on the right computer and workspace.' },
  about: { group: 'Help', icon: 'info', title: 'About', lead: 'What runs this board, and in which language.' },
  'ai-costs': { under: 'inbox', title: 'AI costs', lead: 'What the Inbox\'s AI analysis and Tasks spend on the computer\'s API keys, from each call\'s tokens. Amounts in US dollars.' },
}
export const isScreen = (id) => Object.hasOwn(SCREENS, id)
export const settingsOpen = () => !!view && !view.hidden

const themeName = (x) => ui.t(x[0].toUpperCase() + x.slice(1))

/** Each screen's value on the list (the one value that sums it up). */
function valueOf(id) {
  const { t, store } = ui
  const hosts = ui.S.machines?.hosts || []
  switch (id) {
    case 'appearance': return themeName(store.get('theme', 'system'))
    case 'text-size': return `${store.get('zoom', 100)}%`
    case 'notifications': return pushLabel
    case 'card-tap': return store.get('tapOpens', 'chat') === 'chat' ? t('Chat') : t('Orca mobile')
    case 'inbox': return store.get('inboxOff', false) ? t('Off') : inboxBranches() ? t('All branches') : t('Main only')
    case 'tasks': return !ledger ? '' : ledger.source ? t('Task service') : ledger.on ? t('On') : t('Off')
    case 'machines': return hosts.length ? t(hosts.length === 1 ? '%d machine' : '%d machines', hosts.length) : t('None')
    case 'orca-mobile': {
      const ids = ui.hostIds()
      return hosts.length ? t('%d of %d', hosts.filter((h) => ids[h.label]).length, hosts.length) : t('None')
    }
    case 'about': return ui.S.engine || ''
  }
  return ''
}

const usd = (v) => ui.t('US$%@', usdNumber(v, ui.S.locale || 'en'))
/** A total with its calls of unknown cost (a model missing from the computer's price table). */
const money = (x) => usd(x.usd) + (x.unknown ? ` + ${ui.t('%d unknown', x.unknown)}` : '')

/** Inbox › AI analysis: the computer's switch (every phone; the monthly limit can turn it off), the keys it lacks,
 *  today's spend and counts, which open AI costs (never any text), and the brief's and the order's models. */
function aiGroup() {
  const { t, row, group } = ui
  const ai = inboxAI()
  if (!ai) return ''
  const none = ai.missing.length === 2
  const counts = [t('%d analysed', ai.analysed), ai.failed ? t(ai.failed === 1 ? '%d failed call' : '%d failed calls', ai.failed) : ''].filter(Boolean).join(' · ')
  const models = (part, title, note) => group(INBOX_MODELS.map(([id, name]) => row(name, { act: 'inbox-model', data: { part, model: id },
    checked: (ai.models?.[part] || INBOX_MODELS[0][0]) === id, disabled: none || ai.missing.includes('ANTHROPIC_API_KEY') })), { title: t(title), note })
  return group([row(t('AI analysis'), { on: ai.on && !none, act: 'inbox-ai', disabled: none,
    sub: ai.offByLimit ? t('Off: monthly limit of %@ reached', usd(ai.limit)) : t('Sorts each new turn end into a decision, plan, question, action, blocked or finished, keeps a brief of each conversation (what it is for, where it stands, what it needs from you) and orders what waits on you. Off, nothing is sent to the models.') }),
  row(t('Today %@', money(ai)), { to: 'ai-costs', sub: counts })],
  { note: ai.missing.length ? t('Missing on the computer: %@', ai.missing.join(', ')) : '' }) +
    models('brief', 'Briefs') + models('plan', 'Order', t('Sonnet 5.5 writes a little better and costs about 20× more than Haiku 5.5.'))
}

/** Settings › Tasks: the computer's switch, today's spend (it opens AI costs) and the model that reads the turns. */
function tasksGroups() {
  const { t, row, group } = ui, l = ledger, none = !!l.missing.length
  if (l.source) { // the agents keep them there: nothing to switch here
    const at = l.source.updatedAt
    return group([row(t('Task service'), { sub: l.source.host }), row(t('Last updated'), { value: at ? shortWhen(at, ui.S.locale) : t('Not yet'),
      sub: l.source.trouble && t(l.source.trouble === 'refused' ? 'The task service refuses this computer\'s token.' : 'The task service can\'t be reached.') })],
      { note: t('Your agents keep the tasks there; this computer shows a copy and reads no chat for them. To change one, comment on it or tell an agent.') })
  }
  return group([row(t('Tasks'), { on: l.on && !none, act: 'tasks-on', disabled: none,
    sub: l.offByLimit ? t('Off: monthly limit of %@ reached', usd(l.limit)) : t('Keeps each task\'s state, steps and pull requests as your chats go on.') }),
  row(t('Today %@', money(l)), { to: 'ai-costs', sub: t(l.calls === 1 ? '%d call' : '%d calls', l.calls) })],
  { note: none ? t('Missing on the computer: %@', l.missing.join(', ')) : t('Off, no chat is read and nothing is sent to a model. On, a turn that ends goes to Anthropic with its chat\'s tasks, and a comment you write on a task with that task; when you or another agent sends a message to a chat with open tasks, that message, the end of the agent\'s last one and those tasks\' titles and status go to TypeSafe, to know which task it is about. Applies to every phone and browser; the monthly limit covers it and the Inbox.') }) +
    (l.on ? group(TASKS_MODELS.map(([id, name]) => row(name, { act: 'tasks-model', data: { model: id }, checked: l.model === id })),
      { title: t('Model'), note: t('Haiku 5.5 is enough for most chats; either Sonnet costs about 20× more.') }) + oldChats() : '')
}

/** Settings › Tasks › Old chats: how much there is to read (the engine's plan), then the reading, started and stopped by
 *  the person. */
const old = { days: 7, plan: null, busy: false }
const ENDED = { stopped: 'Stopped: what was read stays, and starting again goes on from there.', limit: 'Stopped by the monthly limit.', failed: 'Stopped: a call to the model failed. Start again to go on from there.' }
function oldChats() {
  const { t, esc, icon, row, group } = ui, h = ledger.history, p = old.plan
  const btn = (what, label, extra = {}) => row(t(label), { act: 'tasks-history', data: { do: what }, link: true, ...extra })
  const title = t('Old chats')
  if (h?.running) {
    // The engine counts a chat's parts as it opens it; the plan asked here has them all.
    const total = Math.max(h.pieces, p?.pieces || 0)
    return group([`<div class="opt uwin"><span class="grow"><span class="label">${esc(t('Reading old chats'))}</span><progress max="${total || 1}" value="${h.done}"></progress><span class="sub">${esc(p ? t('%d of %d parts read', h.done, total) : t('%d parts read', h.done))}</span></span></div>`,
      btn('stop', 'Stop reading', { link: false, danger: true })], { title })
  }
  const days = `<div class="opt stack"><div class="seg">${[7, 30, 90].map((d) => `<button class="${d === old.days ? 'on' : ''}" aria-pressed="${d === old.days}" data-act="tasks-history" data-do="days" data-days="${d}"${old.busy ? ' disabled' : ''}>${esc(t('%d days', d))}</button>`).join('')}</div></div>`
  return group([days, ...(old.busy ? [`<div class="opt has-icon"><span class="lead">${icon('circle-notch', 'spin')}</span><span class="grow">${esc(t('Looking at the chats…'))}</span></div>`]
    : !p ? [btn('plan', 'See how much there is')]
    : !p.chats.length ? [row(t('There is nothing left to read in this period.'))]
    : [row(t('Chats'), { value: String(p.chats.length) }), row(t('Messages'), { value: p.messages.toLocaleString(ui.S.locale || 'en') }), row(t('Estimated cost'), { value: t('about %@', usd(p.usd)) }), btn('start', 'Start reading')])],
  { title, note: [h ? t(ENDED[h.ended] || 'The old chats were read.') : '', t('Tasks starts with what your chats say from now on. It can also read what they already said: first see how much there is and about how much it costs, then start it.')] })
}
/** Its taps: the period, the plan, start and stop. */
export async function tasksHistory(what, d) {
  if (what === 'days') { old.days = +d.days; old.plan = null }
  if (what === 'plan') {
    old.busy = true
    redrawSettings()
    const r = await ui.act('tasks.planHistory', { days: old.days })
    old.busy = false
    if (r.ok) old.plan = r.result
  }
  if (what === 'start') await ui.act('tasks.startHistory', { chats: old.plan.chats.map((c) => c.chat) })
  if (what === 'stop') { await ui.act('tasks.stopHistory'); old.plan = null }
  redrawSettings()
}

/** The models the computer offers, the default first. */
const INBOX_MODELS = [['claude-haiku-5-5', 'Haiku 5.5'], ['claude-sonnet-5-5', 'Sonnet 5.5']]
const TASKS_MODELS = [...INBOX_MODELS, ['claude-sonnet-5-6', 'Sonnet 5.6']]

// MARK: AI costs (`#settings/ai-costs`): the engine's totals for a period (`inbox.costs`), never the records.

const costs = { period: 'month', data: null, usd: null, day: null, stale: true }
const PERIODS = [['7d', 'Last 7 days'], ['month', 'This month'], ['lastMonth', 'Last month']]
const PROVIDERS = [['typesafe', 'TypeSafe Jev', 's1'], ['anthropic', 'Claude Haiku', 's2']]
/** The bars' height (style.css `.cbars`). */
const PLOT_PX = 128

const spentToday = () => (inboxAI()?.usd || 0) + (ledger?.usd || 0)

async function loadCosts() {
  const period = costs.period
  costs.stale = false
  const r = await ui.send('inbox.costs', { period })
  if (!r.ok || period !== costs.period) return
  costs.data = r.result
  costs.usd = spentToday()
  if (screen === 'ai-costs') drawScreen()
}

/** The chips' period; a bar's day (its amounts under the chart). */
export function costsPeriod(p) { costs.period = p; drawScreen(); loadCosts() }
export function costsDay(i) { costs.day = +i; drawScreen() }

const dayDate = (d) => { const [y, m, dd] = d.split('-').map(Number); return new Date(y, m - 1, dd) }
const dayLabel = (d, opts = { day: 'numeric', month: 'short' }) => new Intl.DateTimeFormat(ui.S.locale || 'en', opts).format(dayDate(d))

/** The last 30 days as bars stacked by provider (Jev below, Haiku above); a tap shows that day's amounts in the legend. */
function chart(days) {
  const { t, esc } = ui
  const total = (d) => PROVIDERS.reduce((s, [p]) => s + (d.usd[p] || 0), 0)
  const top = niceCeil(Math.max(0, ...days.map(total)))
  const sel = costs.day != null && days[costs.day] ? costs.day : days.length - 1
  const bars = days.map((d, i) => {
    const sum = total(d), h = top ? Math.max(sum > 0 ? 2 : 0, (sum / top) * PLOT_PX) : 0
    const segs = [...PROVIDERS].reverse().filter(([p]) => d.usd[p] > 0).map(([p, , cls]) => `<span class="${cls}" data-g="${(d.usd[p] / sum).toFixed(4)}"></span>`).join('')
    return `<button class="cday ${i === sel ? 'on' : ''}" data-act="costs-day" data-i="${i}" aria-pressed="${i === sel}" aria-label="${esc(`${dayLabel(d.day)}: ${usd(sum)}`)}">` +
      `<span class="cstack" data-h="${h.toFixed(1)}">${segs}</span></button>`
  }).join('')
  const d = days[sel]
  return `<div class="cchart">
    <div class="ccap"><span class="cwhen">${esc(sel === days.length - 1 ? t('Today') : dayLabel(d.day, { weekday: 'short', day: 'numeric', month: 'short' }))}</span><b>${esc(usd(total(d)))}</b></div>
    <div class="clegend">${PROVIDERS.map(([p, name, cls]) => `<span><i class="sw ${cls}"></i>${esc(name)} <b>${esc(usd(d.usd[p] || 0))}</b></span>`).join('')}</div>
    <div class="cplot"><span class="ctop">${esc(usd(top))}</span><div class="cbars">${bars}</div></div>
    <div class="caxis"><span>${esc(dayLabel(days[0].day))}</span><span>${esc(dayLabel(days[14].day))}</span><span>${esc(t('Today'))}</span></div>
    <details class="ctable"><summary>${esc(t('Show as a table'))}</summary><table><thead><tr><th>${esc(t('Day'))}</th>${PROVIDERS.map(([, n]) => `<th>${esc(n)}</th>`).join('')}<th>${esc(t('Total'))}</th></tr></thead>
      <tbody>${[...days].reverse().map((x) => `<tr><td>${esc(dayLabel(x.day))}</td>${PROVIDERS.map(([p]) => `<td>${esc(usdNumber(x.usd[p] || 0, ui.S.locale || 'en'))}</td>`).join('')}<td>${esc(usdNumber(total(x), ui.S.locale || 'en'))}</td></tr>`).join('')}</tbody></table></details>
  </div>`
}

function costsScreen(lead) {
  const { t, esc, row, group, icon } = ui
  const c = costs.data, ai = inboxAI()
  if (!c) return lead + `<div class="empty">${icon('circle-notch', 'spin')}<span>${esc(t('loading…'))}</span></div>`
  const p = c.period
  const tokens = (g) => t('%d calls · %@ in · %@ out', g.calls, g.input.toLocaleString(ui.S.locale || 'en'), g.output.toLocaleString(ui.S.locale || 'en'))
  const groups = (rows, empty) => rows.length ? rows.map((g) => row(g.name, { value: money(g), sub: tokens(g) })) : row(t(empty))
  return lead + `<section aria-label="${esc(t('Spent'))}">` + group([
    row(t('Today'), { value: money(c.today) }), row(t('Last 7 days'), { value: money(c.week) }),
    row(t('This month'), { value: money(c.month) }), row(t('Last month'), { value: money(c.lastMonth) }),
  ], { title: t('Spent'), note: c.today.unknown + c.month.unknown + c.lastMonth.unknown ? t('Unknown: calls to a model missing from the computer\'s price table; their tokens are kept, their cost is not guessed.') : '' }) + '</section>' +
    `<section aria-label="${esc(t('Last 30 days'))}"><div class="eyebrow">${esc(t('Last 30 days'))}</div><div class="list">${chart(c.days)}</div></section>` +
    `<section aria-label="${esc(t('Period'))}"><div class="pills cperiod">${PERIODS.map(([k, label]) => `<button class="pill ${p.period === k ? 'on' : ''}" aria-pressed="${p.period === k}" data-act="costs-period" data-period="${k}">${esc(t(label))}</button>`).join('')}</div>` +
    group([row(t('Spent'), { value: money(p.total) }), row(t('Analyses'), { value: String(p.analyses) }),
      row(t('Average per analysis'), { value: p.avg == null ? '—' : usd(p.avg) }),
      row(t('Calls'), { value: String(p.total.calls) }), row(t('Failed calls'), { value: String(p.failed) })],
    { note: t('Counts the calls the APIs answered. A failed call that got no answer (an error or a timeout) is not billed and is not here.') }) +
    group(groups((p.byFeature || []).map((g) => ({ ...g, name: t(g.name === 'tasks' ? 'Tasks' : 'Inbox') })), 'No calls in this period.'), { title: t('By feature') }) +
    group(groups(p.byModel, 'No calls in this period.'), { title: t('By model') }) +
    group(groups(p.byProject, 'No calls in this period.'), { title: t('By project') }) + '</section>' +
    (ui.store.get('inboxOff', false) && !ledger?.on && !ledger?.offByLimit ? '' : `<section aria-label="${esc(t('Monthly limit'))}">` + group(`<div class="field"><label for="costs-limit">${esc(t('Monthly limit (US$)'))}</label>
      <input id="costs-limit" inputmode="decimal" autocomplete="off" placeholder="${esc(t('None'))}" value="${esc(ai?.limit ? ai.limit.toLocaleString(ui.S.locale || 'en', { useGrouping: false, maximumFractionDigits: 6 }) : '')}"></div>`,
    { title: t('Monthly limit'), note: [t('When this month\'s spend reaches it, the computer turns AI analysis and Tasks off. Turned back on by hand, each stays on until next month or a new limit. Empty: no limit.'),
      ai?.offByLimit ? t('Off: monthly limit of %@ reached', usd(ai.limit)) : ''] }) + '</section>')
}

function build() {
  const { t, esc, icon } = ui
  view = document.createElement('section')
  view.id = 'settings'
  view.hidden = true
  const pane = (kind) => `<div class="pane" data-pane="${kind}" ${kind === 'screen' ? 'hidden' : ''}>
    <div class="set-head"><button class="icon-btn" data-act="set-back" aria-label="${esc(t('Back'))}">${icon('arrow-left')}</button><h1 tabindex="-1"></h1></div>
    <div class="set-scroll"><div class="set-body"></div></div></div>`
  view.innerHTML = pane('list') + pane('screen')
  $('[data-pane="list"] h1', view).textContent = t('Settings')
  $('[data-pane="list"] .set-body', view).outerHTML = `<nav class="set-body" aria-label="${esc(t('Settings'))}"></nav>`
  // Orca mobile ids: saved when the field is left.
  view.addEventListener('change', async (e) => {
    if (e.target.id === 'costs-limit') {
      const v = parseUsd(e.target.value)
      if (Number.isNaN(v)) { ui.toast(t('That is not an amount.'), 'danger'); return }
      if ((await ui.act('inbox.setLimit', { usd: v })).ok) ui.toast(t('Saved'), 'success', 2)
      return
    }
    const input = e.target.closest('input[data-machine]')
    if (!input) return
    const next = ui.hostIds()
    const id = parseHostId(input.value)
    if (input.value.trim() && !id) { ui.toast(t('That is not an Orca mobile id or link.'), 'danger'); return }
    if (id) next[input.dataset.machine] = id; else delete next[input.dataset.machine]
    input.value = id || ''
    ui.store.set('hosts', next)
    ui.toast(t('Saved'), 'success', 2)
  })
  document.body.append(view)
}

/** Shows the list (`id` null) or a screen. `focus`: move focus to the title (not on the app's first load). */
export function showSettings(id, { focus = true } = {}) {
  if (!view) build()
  const list = $('[data-pane="list"]', view), scr = $('[data-pane="screen"]', view)
  view.hidden = false
  document.documentElement.classList.add('in-settings')
  if (id) {
    if (!list.hidden) listScroll = $('.set-scroll', list).scrollTop
    list.hidden = true
    scr.hidden = false
    if (screen !== id) { screen = id; costs.stale = true; drawScreen(); $('.set-scroll', scr).scrollTop = 0 }
    if (focus) $('h1', scr).focus({ preventScroll: true })
  } else {
    screen = null
    scr.hidden = true
    list.hidden = false
    drawList()
    $('.set-scroll', list).scrollTop = listScroll
    if (focus) $('h1', list).focus({ preventScroll: true })
  }
}

export function hideSettings() {
  if (!view) return
  view.hidden = true
  screen = null
  listScroll = 0
  document.documentElement.classList.remove('in-settings')
}

/** The board's state changed: values on the list, the machines on their screens. */
export function refreshSettings() {
  if (!settingsOpen()) return
  if (!screen) drawList()
  else if (screen === 'tasks' || screen === 'machines' || screen === 'about' || screen === 'inbox') drawScreen()
  else if (screen === 'ai-costs') {
    if (spentToday() !== costs.usd) loadCosts() // a new call: fresh totals
    else if (document.activeElement?.id !== 'costs-limit') drawScreen()
  }
}

/** Redraws after a change made here (theme, text size, tap). */
export function redrawSettings() { if (settingsOpen()) { if (screen) drawScreen(); else drawList() } }

function drawList() {
  const { t, row, group } = ui
  const groups = new Map()
  for (const [id, s] of Object.entries(SCREENS)) {
    if (s.under) continue
    if (!groups.has(s.group)) groups.set(s.group, [])
    groups.get(s.group).push(row(t(s.title), { icon: s.icon, to: id, value: valueOf(id), valueKey: id }))
    if (id === 'orca-mobile' && ui.canInstall()) groups.get(s.group).push(row(t('Install app'), { icon: 'download-simple', act: 'install', link: true }))
  }
  const body = $('[data-pane="list"] .set-body', view)
  const top = $('[data-pane="list"] .set-scroll', view).scrollTop
  // Last, alone: what the phone keeps (saved.js) and the destructive row that removes it, after a confirmation.
  body.innerHTML = [...groups].map(([title, rows]) => `<section aria-label="${ui.esc(t(title))}">${group(rows, { title: t(title) })}</section>`).join('') +
    `<section aria-label="${ui.esc(t('Saved data'))}">${group(row(t('Clear saved data'), { icon: 'trash', act: 'clear-saved', danger: true }), { title: t('Saved data'),
      note: t('This phone keeps the last board and tasks, the recent chats with the images and visuals they showed, your drafts and the messages saved for later, so the app opens at once and reads without a connection. Settings and notifications are not touched.') })}</section>`
  $('[data-pane="list"] .set-scroll', view).scrollTop = top
  pushIsOn().then((on) => {
    pushLabel = on == null ? '' : on ? t('On') : t('Off')
    const v = body.querySelector('[data-value="notifications"]')
    if (v) v.textContent = pushLabel
  })
}

function drawScreen() {
  const { t, esc, store, row, group, note } = ui
  const s = SCREENS[screen]
  const scr = $('[data-pane="screen"]', view)
  $('h1', scr).textContent = t(s.title)
  const body = $('.set-body', scr)
  const lead = `<p class="intro">${esc(t(screen === 'tasks' && ledger?.source ? 'Where the tasks come from, and when this computer last read them.' : s.lead))}</p>`
  const hosts = ui.S.machines?.hosts || []
  switch (screen) {
    case 'appearance': {
      const theme = store.get('theme', 'system')
      body.innerHTML = lead + group([
        row(themeName('system'), { act: 'theme', data: { theme: 'system' }, checked: theme === 'system', sub: t('Follows the phone\'s light or dark mode, and changes with it.') }),
        row(themeName('light'), { act: 'theme', data: { theme: 'light' }, checked: theme === 'light', sub: t('Stays light whatever the phone does.') }),
        row(themeName('dark'), { act: 'theme', data: { theme: 'dark' }, checked: theme === 'dark', sub: t('Stays dark whatever the phone does.') }),
      ], { note: t('Applies at once, on this phone only. The computer\'s board keeps its own.') })
      break
    }
    case 'text-size': {
      const zoom = store.get('zoom', 100)
      body.innerHTML = lead + group(`<div class="opt stack"><span class="grow"><span class="label">${esc(t('Size'))}</span><span class="sub">${esc(t('All text in this app, on this phone only.'))}</span></span>
        <div class="seg">${[90, 100, 110, 125].map((z) => `<button class="${z === zoom ? 'on' : ''}" aria-pressed="${z === zoom}" data-act="zoom" data-zoom="${z}">${z}%</button>`).join('')}</div></div>`,
      { note: t('100% is the board\'s normal size. The computer\'s board keeps its own.') })
      break
    }
    case 'notifications': body.innerHTML = lead; silenceScreen(body); pushScreen(body, ui); break
    case 'card-tap': {
      const v = store.get('tapOpens', 'chat')
      body.innerHTML = lead + group([
        row(t('Orca Agents chat'), { act: 'tap-opens', data: { v: 'chat' }, checked: v === 'chat', sub: t('Structured chats open here; terminal agents open in Orca mobile.') }),
        row(t('Orca mobile'), { act: 'tap-opens', data: { v: 'orca' }, checked: v === 'orca', sub: t('Every card opens its workspace in Orca mobile.') }),
      ], { note: t('A card\'s ⋯ menu always offers both.') })
      break
    }
    case 'inbox':
      // The computer's switch for the whole Inbox; off, only what the AI analysis already spent is left to see.
      body.innerHTML = lead + group(row(t('Inbox'), { on: !store.get('inboxOff', false), act: 'inbox-on',
        sub: t('A tab with what waits on you first.') }),
      { note: t('Off, there is no Inbox and no AI analysis, so nothing is spent; notifications come from the board. Applies to every phone and browser.') })
      if (store.get('inboxOff', false)) { body.innerHTML += group(row(t('AI costs'), { to: 'ai-costs', sub: t('What the AI analysis already spent.') })); break }
      body.innerHTML += group(row(t('All branches'), { on: inboxBranches(), act: 'inbox-branches',
        sub: t('Adds the conversations of every workspace. Off, only those on main: main checkouts, the floating workspace and the bots.') }),
      { note: t('The computer keeps the inbox, so this applies to every phone. A conversation shows once it ends a turn.') }) + aiGroup()
      break
    case 'tasks': body.innerHTML = lead + (ledger ? tasksGroups() : ''); break
    case 'machines':
      body.innerHTML = lead + group(hosts.map((h) => row(h.display || h.label, { lead: `<span class="lead"><span class="dot ${esc(h.state)}"></span></span>`, sub: [h.line, h.statusText].filter(Boolean).join(' · ') })),
        { note: [ui.S.machines?.linked, ui.S.machines?.suggestions] }) + (hosts.length ? '' : note(ui.S.machines?.suggestions)) +
        note(t('Profiles, card elements and machines come from Orca Agents on the computer.'))
      break
    case 'orca-mobile': {
      const ids = ui.hostIds()
      body.innerHTML = lead + group(hosts.map((h) => `<div class="field"><label for="hid-${esc(h.key)}">${esc(h.label)}</label>
          <div class="bar"><input class="grow" id="hid-${esc(h.key)}" data-machine="${esc(h.label)}" value="${esc(ids[h.label] || '')}" placeholder="host-…" autocomplete="off" autocapitalize="off" spellcheck="false">
          <button class="btn" data-act="host-test" data-machine="${esc(h.label)}">${esc(t('Test'))}</button></div></div>`),
      { note: t('Optional. Orca mobile names each computer with its own id (host-…), which the board cannot read. Paste each machine\'s id or an orca://h/… link once, and Open in Orca mobile lands on the right workspace. Empty, it opens Orca mobile\'s home; a bot\'s card opens its bot either way.') }) +
        (hosts.length ? '' : note(ui.S.machines?.suggestions)) + note(t('The ids stay on this phone. Test opens that computer in Orca mobile.'))
      break
    }
    case 'ai-costs':
      body.innerHTML = costsScreen(lead)
      // The bars' sizes (the page's CSP allows no inline style attributes).
      for (const e of body.querySelectorAll('.cstack')) e.style.height = `${e.dataset.h}px`
      for (const e of body.querySelectorAll('.cstack > [data-g]')) e.style.flexGrow = e.dataset.g
      if (costs.stale) loadCosts()
      break
    case 'about': {
      const loc = ui.S.locale || 'en'
      let lang = loc
      try { lang = new Intl.DisplayNames([loc], { type: 'language' }).of(loc) || loc } catch { /* the code itself */ }
      body.innerHTML = lead + group([
        row(t('Version'), { value: ui.S.engine || '—' }),
        row(t('Engine protocol'), { value: ui.S.protocol != null ? String(ui.S.protocol) : '—' }),
        row(t('Computer\'s language'), { value: lang }),
      ], { note: t('The board, its words and its data come from the engine on the computer; this app shows them. Its language follows the computer\'s.') })
      const app = shellApp(), next = shellUpdate()
      if (app) {
        body.innerHTML += group([
          row(t('Version'), { value: app.version }),
          next ? row(t('Update to %@', next.versionName), { act: 'shell-update', link: true }) : '',
          row(t('Computer'), { value: location.host }),
          row(t('Change computer…'), { act: 'shell-computer', link: true }),
        ], { title: t('Android app'), note: t('The computer offers new versions of the app; Android asks before it installs one. The screens update by themselves.') })
      }
      break
    }
  }
}
