// The phone's Tasks (docs/tasks.md, docs/phone.md "Tasks"): a tab with what the person asked their agents to do, by state
// or by project, and a page per task (`#task=<id>`). The engine keeps the ledger and sends it as `tasks` lines (every task
// of the board's profile, then those that changed); lib.js `tasksView` decides the list. Each correction is an intent, and
// shows when the engine sends the task back. The phone keeps the last tasks (saved.js) to read without a connection, and
// what the person picked: the grouping, the state and which sections are folded.
import { TASKS_DONE_DAYS, TASK_STATES, TASK_STATE_NAME, applyTasks, inboxAge, mergeTargets, safeHref, shortWhen, taskEventWords, taskTwin, tasksView } from './lib.js'
import { keepTasks, loadTasks } from './saved.js'
import { addToDraft, draftHas } from './chat.js'

let ui = null
const tasks = new Map()
/** `on`: the computer's switch (null before the first line). `live`: the engine's own tasks came, not the saved ones. */
const T = { on: null, live: false, savedAt: 0, query: '', searching: false, page: null, scroll: null, history: false }
const $ = (sel, el = document) => el.querySelector(sel)

/** What app.js lends: act, strings, icons, sheets, grouped rows, the chat's route and the tab store. */
export function initTasks(u) { ui = u }

/** A `tasks` line. */
export function ledgerLine(m) {
  applyTasks(tasks, m)
  T.on = !!m.on
  T.live = true
  T.savedAt = Date.now()
  keepTasks([...tasks.values()])
}

/** The last tasks this phone saw, until the engine's come. */
export async function showSavedTasks() {
  const last = await loadTasks()
  if (T.live || !last?.tasks?.length) return
  applyTasks(tasks, { full: true, tasks: last.tasks })
  T.savedAt = last.savedAt
}

/** The computer's switch (Settings › Tasks); null before the first line. Off, no task comes. */
export const tasksOn = () => T.on
/** The badge: the tasks that wait on the person (the board's profile). */
export const tasksWaiting = () => tasksView(tasks.values()).waiting

const STATE = { you: ['hand-palm', 'c-waiting'], doing: ['circle-notch', 'c-working'], todo: ['circle', 'c-done'], parked: ['pause-circle', 'c-merged'], done: ['check-circle', 'c-passing'] }
const COUNT = { open: 'Open · %d', you: 'Waiting on you · %d', doing: 'In progress · %d', todo: 'To do · %d', parked: 'Parked · %d', done: 'Done · %d' }
const stateIcon = (s) => { const [ic, tone] = STATE[s]; return ui.icon(ic, tone) }
const set = (el, html) => { if (el._html !== html) { el._html = html; el.innerHTML = html } }

const progress = (x) => x.steps.length ? ui.t('%d of %d steps', x.steps.filter((s) => s.done).length, x.steps.length) : ''
const quietFor = (x) => x.quiet ? ui.t('Quiet for %d days', Math.floor((Date.now() - x.touchedAt) / 86_400_000)) : ''
const PR_ICON = { draft: 'circle-dashed', merged: 'git-merge' }
const prMark = (l) => `<span class="pr c-${l.state === 'closed' ? 'failed' : l.state} ${l.state}">${ui.icon(PR_ICON[l.state] || 'git-pull-request')}<span class="n">${ui.esc(l.ref)}</span><span class="sr-only"> ${ui.esc(linkState(l))}</span></span>`
const linkState = (l) => ui.t({ open: 'open pull request', draft: 'draft', merged: 'merged', closed: 'closed', pending: 'not released yet', published: 'released' }[l.state] || 'unknown')

// MARK: The list

/** Draws the Tasks tab: its header (the title, the profile, search, Settings, by state or by project, the chips) and the
 *  rows. */
export function renderTasks() {
  const { t, esc, icon, S, store } = ui
  const box = $('#tasks')
  if (!box._built) {
    box._built = true
    box.innerHTML = `<header class="top" id="tk-top"><div class="bar"><h1>${esc(t('Tasks'))}</h1><span class="grow"></span>
        <button class="ctl" data-act="profiles">${icon('push-pin')}<span class="label" id="tk-profile"></span>${icon('caret-down')}</button>
        <button class="icon-btn" data-act="tk-search" aria-label="${esc(t('Search tasks'))}">${icon('magnifying-glass')}</button>
        <button class="icon-btn" data-act="settings" aria-label="${esc(t('Settings'))}">${icon('gear')}</button></div>
        <div class="search" id="tk-find" hidden>${icon('magnifying-glass')}<input type="search" enterkeyhint="search" autocomplete="off" placeholder="${esc(t('Search tasks'))}" aria-label="${esc(t('Search tasks'))}"><button class="icon-btn clear" data-act="tk-search" aria-label="${esc(t('Close search'))}">${icon('x')}</button></div>
        <div class="seg" role="group" aria-label="${esc(t('Group'))}">${[['state', 'By state'], ['project', 'By project']].map(([k, l]) => `<button data-act="tk-by" data-by="${k}">${esc(t(l))}</button>`).join('')}</div>
        <div class="pills" id="tk-chips"></div></header>
      <div class="ib-body" id="tk-body"></div>`
    $('#tk-find input').addEventListener('input', (e) => { T.query = e.target.value; renderTasks() })
  }
  $('#tk-profile').textContent = S.header?.profile?.title || t('All')
  $('#tk-find').hidden = !T.searching
  $('.bar [data-act="tk-search"]', box).setAttribute('aria-pressed', T.searching)
  const byProject = store.get('tasksBy', 'state') === 'project'
  for (const b of box.querySelectorAll('.seg button')) {
    const on = (b.dataset.by === 'project') === byProject
    b.classList.toggle('on', on)
    b.setAttribute('aria-pressed', on)
  }
  const v = tasksView(tasks.values(), { chip: store.get('tasksChip', null), byProject, query: T.query, folds: store.get('tasksFolds', {}) })
  const chips = $('#tk-chips')
  set(chips, v.chips.map((c) => `<button class="pill ${c.on ? 'on' : ''}" aria-pressed="${c.on}" data-act="tk-chip" data-chip="${c.key}">${c.key === 'open' ? '' : stateIcon(c.key)}<span>${esc(t(COUNT[c.key], c.count))}</span></button>`).join(''))
  chips.hidden = !tasks.size
  set($('#tk-body'), ui.banner() + ui.offlineLine(T.live, T.savedAt) + (v.groups.length ? v.groups.map((g) => g.state ? stateSection(g, v.chip) : projectSection(g)).join('') : emptyHtml(v)))
}

function emptyHtml(v) {
  const { t, esc, icon, S } = ui
  const say = (text, button = '') => `<div class="empty">${icon('list-checks')}<span>${esc(t(text))}</span>${button}</div>`
  if (T.query.trim()) return say('No task matches.')
  if (tasks.size) return say('Nothing open.')
  if (!T.live) return ui.offline() ? '' : `<div class="empty">${icon('circle-notch', 'spin')}<span>${esc(t('loading…'))}</span></div>`
  if (S.profiles?.active) return say('No task in this profile.', `<button class="btn" data-act="profile" data-id="">${esc(t('Show all'))}</button>`)
  return say('Nothing here yet. What you ask your agents from now on shows here once a chat ends a turn.', `<button class="btn" data-act="set-go" data-screen="tasks">${esc(t('Start with old chats…'))}</button>`)
}

function stateSection(g, chip) {
  const { t, esc, icon } = ui
  const recent = g.state === 'done' && !T.query.trim()
  const name = esc(recent ? t('Done in the last %d days · %d', TASKS_DONE_DAYS, g.rows.length) : t(COUNT[g.state], g.rows.length))
  const head = g.fold ? `<h2 class="eyebrow"><button class="ifold ${STATE[g.state][1]}" data-act="tk-fold" data-state="${g.state}" aria-expanded="${!g.shut}">${stateIcon(g.state)}<span>${name}</span>${icon(g.shut ? 'caret-right' : 'caret-down', 'mark')}</button></h2>`
    : chip === g.state && !recent ? '' : `<h2 class="eyebrow ${STATE[g.state][1]}">${name}</h2>` // the picked chip already says it
  return `<section data-state="${g.state}" aria-label="${name}">${head}${g.shut ? '' : `<div class="tk-cards">${g.rows.map(cardHtml).join('')}</div>`}</section>`
}

/** A row by state: the board's card. */
function cardHtml(x) {
  const { t, esc, icon } = ui
  const text = x.expects || x.status, done = x.steps.filter((s) => s.done).length, quiet = quietFor(x)
  return `<button class="card" data-act="tk-open" data-task="${esc(x.id)}"><span class="row1"><span class="st">${stateIcon(x.state)}</span><span class="title strong">${esc(x.title)}</span><span class="time">${esc(inboxAge(t, x.touchedAt))}</span></span>
    ${text ? `<span class="msg ind ${x.expects ? 'asks' : ''}">${esc(text)}</span>` : ''}
    ${x.steps.length ? `<span class="tk-steps ind">${x.steps.length > 10 ? '' : `<span class="tk-bar" aria-hidden="true">${x.steps.map((_, i) => `<i class="${i < done ? 'ok' : ''}"></i>`).join('')}</span>`}<span>${esc(progress(x))}</span></span>` : ''}
    <span class="where ind">${x.project ? `<span class="proj">${esc(x.project)}</span>` : ''}<span class="tk-n">${icon('chats')} ${esc(t(x.chats.length === 1 ? '%d chat' : '%d chats', x.chats.length))}</span>${x.links.filter((l) => l.kind === 'pr').slice(-3).map(prMark).join('')}${quiet ? `<span class="c-waiting">${esc(quiet)}</span>` : ''}</span></button>`
}

/** The same rows by project: one line each in the project's group. */
function projectSection(g) {
  const { t, esc, icon, S } = ui
  const name = esc(g.project || t('No project'))
  return `<section data-project="${esc(g.project)}" aria-label="${name}"><h2 class="tk-proj">${icon('folder')}<span>${name}</span><span class="n dim">${g.rows.length}</span></h2><div class="list">${g.rows.map((x) => {
    const parts = [progress(x), quietFor(x)].filter(Boolean).join(' · ')
    return `<button class="opt has-icon tk-mini" data-act="tk-open" data-task="${esc(x.id)}"><span class="lead">${stateIcon(x.state)}</span><span class="sr-only">${esc(t(TASK_STATE_NAME[x.state]))}: </span>
      <span class="grow"><span class="label">${esc(x.title)}</span>${parts || x.expects || x.status ? `<span class="sub ${x.quiet ? 'c-waiting' : ''}">${esc(parts || x.expects || x.status)}</span>` : ''}</span><span class="when">${esc(shortWhen(x.touchedAt, S.locale))}</span></button>`
  }).join('')}</div></section>`
}

// MARK: A task's page (`#task=<id>`), over the tab like Settings

export const taskOpen = () => T.page

export function showTask(id) {
  const { t, esc, icon } = ui
  let v = $('#task')
  if (!v) {
    v = document.createElement('section')
    v.id = 'task'
    v.innerHTML = `<div class="set-head"><button class="icon-btn" data-act="tk-back" aria-label="${esc(t('Back'))}">${icon('arrow-left')}</button><span class="grow"></span><button class="icon-btn" data-act="tk-menu" aria-label="${esc(t('Actions'))}">${icon('dots-three')}</button></div>
      <div class="set-scroll"><div class="set-body"></div></div>`
    document.body.append(v)
  }
  T.page = id
  T.history = false
  v.hidden = false
  document.documentElement.classList.add('in-task')
  renderTask()
  $('.set-scroll', v).scrollTop = T.scroll?.id === id ? T.scroll.top : 0
  T.scroll = null
}

/** Leaves the page; `keep`: a chat or Settings opens over it, and Back finds it where it was scrolled. */
export function hideTask(keep = false) {
  if (!T.page) return
  const v = $('#task')
  T.scroll = keep ? { id: T.page, top: $('.set-scroll', v).scrollTop } : null
  T.page = null
  v.hidden = true
  document.documentElement.classList.remove('in-task')
}

export function renderTask() {
  if (!T.page) return
  const { t, esc, icon, group, S } = ui
  const v = $('#task'), x = tasks.get(T.page)
  $('[data-act="tk-menu"]', v).hidden = !x
  if (!x) {
    return set($('.set-body', v), ui.offlineLine(T.live, T.savedAt) + `<div class="empty">${T.live || ui.offline() ? `${icon('list-checks')}<span>${esc(t('This task is no longer in the list.'))}</span>` : icon('circle-notch', 'spin')}</div>`)
  }
  const twin = taskTwin(tasks.values(), x), first = x.chats[0], quiet = quietFor(x)
  const resume = x.state !== 'done' && first?.chat
  const chats = new Map(x.chats.map((c) => [c.id, c]))
  const events = T.history ? x.history : x.history.slice(0, 12)
  const section = (title, rows) => rows.length ? `<section aria-label="${esc(title)}">${group(rows, { title })}</section>` : ''
  set($('.set-body', v), `${ui.offlineLine(T.live, T.savedAt)}<h1 class="tk-title">${esc(x.title)}</h1>
    <div class="tk-state"><button class="pill" data-act="tk-state" aria-label="${esc(`${t('State')}: ${t(TASK_STATE_NAME[x.state])}`)}">${stateIcon(x.state)}<span>${esc(t(TASK_STATE_NAME[x.state]))}</span>${icon('caret-down')}</button>
      ${x.project ? `<span class="chip mono">${esc(x.project)}</span>` : ''}${quiet ? `<span class="c-waiting small">${esc(quiet)}</span>` : ''}</div>
    ${x.expects ? `<p class="tk-text">${esc(x.expects)}</p>` : ''}${x.status ? `<p class="tk-text ${x.expects ? 'dim' : ''}">${esc(x.status)}</p>` : ''}
    ${resume || x.state !== 'done' ? `<div class="tk-acts">${resume ? `<button class="btn primary" data-act="tk-resume">${esc(t('Resume in the chat'))}</button>` : ''}${x.state !== 'done' ? `<button class="btn" data-act="tk-set" data-state="done">${esc(t('Mark done'))}</button>` : ''}</div>` : ''}
    ${twin ? `<div class="banner notice"><div>${esc(t('“%@” may be the same task.', twin.task.title))}</div><div class="acts"><button class="btn" data-act="tk-apart">${esc(t('Keep apart'))}</button><button class="btn primary" data-act="tk-merge-pick" data-other="${esc(twin.task.id)}">${esc(t('Merge…'))}</button></div></div>` : ''}
    ${section(t('Steps · %d of %d', x.steps.filter((s) => s.done).length, x.steps.length), x.steps.map((s, i) => `<button class="opt has-icon tk-row" role="checkbox" aria-checked="${s.done}" data-act="tk-step" data-step="${i + 1}"><span class="lead">${icon(s.done ? 'check-circle' : 'circle', s.done ? 'c-passing' : 'c-done')}</span><span class="grow"><span class="label">${esc(s.title)}</span>${s.proof ? `<span class="sub">${esc(s.proof)}</span>` : ''}</span></button>`))}
    ${section(t('Chats · %d', x.chats.length), x.chats.map(chatRow))}
    ${section(t('Links'), x.links.map(linkRow))}
    ${section(t('History'), [...events.map((e) => eventRow(e, chats, S.locale)), events.length < x.history.length ? `<button class="opt link" data-act="tk-more">${esc(t('Show %d more', x.history.length - events.length))}</button>` : ''])}`)
}

/** A chat of the task: its part, where it runs and how it is doing now. One that left the board is its title alone. */
function chatRow(c) {
  const { t, esc, icon } = ui
  const opens = c.chat || !!c.mobile
  const now = !c.cardId ? t('not on the board') : c.asking ? t('waiting on you') : c.working ? t('working') : t('idle')
  const sub = [t({ asked: 'asked here', works: 'works on it' }[c.role] || 'was asked about it'), c.machine, now, c.waiting ? t('no answer yet, asked %@ ago', inboxAge(t, c.waiting)) : '', !c.chat && c.mobile ? t('opens in Orca mobile') : ''].filter(Boolean).join(' · ')
  const tag = opens ? 'button' : 'div'
  return `<${tag} class="opt has-icon tk-row"${opens ? ` data-act="tk-chat" data-chat="${esc(c.id)}"` : ''}><span class="lead ${c.asking ? 'c-waiting' : c.working ? 'c-working' : ''}">${icon(c.asking ? 'hand-palm' : c.working ? 'circle-notch' : 'chat-circle', c.working && !c.asking ? 'spin' : '')}</span>
    <span class="grow"><span class="label">${esc(c.title || t('Chat'))}</span><span class="sub">${esc(sub)}</span></span>${opens ? icon('caret-right', 'mark') : ''}</${tag}>`
}

function linkRow(l) {
  const { t, esc, icon } = ui, href = safeHref(l.url)
  const tone = { open: 'c-open', merged: 'c-merged', closed: 'c-failed', published: 'c-passing' }[l.state] || 'c-done'
  return `<${href ? `a href="${esc(href)}" target="_blank" rel="noopener noreferrer" data-act="link"` : 'div'} class="opt has-icon tk-row"><span class="lead ${tone}">${icon(l.kind === 'release' ? 'seal-check' : PR_ICON[l.state] || 'git-pull-request')}</span>
    <span class="grow"><span class="label">${esc(l.ref)}</span><span class="sub">${esc([linkState(l), l.step ? t('step %d', l.step) : ''].filter(Boolean).join(' · '))}</span></span>${href ? icon('arrow-square-out', 'mark') : ''}</${href ? 'a' : 'div'}>`
}

const EVENT_ICON = { step: 'check', handoff: 'arrow-up-right', answered: 'arrow-bend-up-left', merged: 'git-merge', released: 'seal-check', renamed: 'pencil-simple', joined: 'flow-arrow', imported: 'download-simple', note: 'quotes' }
/** A line of the history: the quote or the fact, who and what it changed, when; it opens the chat at its message. */
function eventRow(e, chats, locale) {
  const { t, esc, icon } = ui
  const w = taskEventWords(e, t), c = e.item && chats.get(e.chat), opens = !!c?.chat
  const tag = opens ? 'button' : 'div'
  return `<${tag} class="opt has-icon tk-row tk-event"${opens ? ` data-act="tk-at" data-chat="${esc(e.chat)}" data-item="${esc(e.item)}"` : ''}><span class="lead ${e.what === 'state' ? STATE[e.state]?.[1] || '' : ''}">${e.what === 'state' && STATE[e.state] ? stateIcon(e.state) : icon(EVENT_ICON[e.what] || 'quotes')}</span>
    <span class="grow"><span class="label ${w.quote ? 'said' : ''}">${esc(w.main)}</span>${w.sub ? `<span class="sub">${esc(w.sub)}</span>` : ''}</span><span class="when">${esc(shortWhen(e.at, locale))}</span></${tag}>`
}

// MARK: Sheets

function menuSheet(x) {
  const { t, row, group } = ui
  ui.openSheet(x.title, (box) => box.insertAdjacentHTML('beforeend', group([
    row(t('Rename…'), { icon: 'pencil-simple', act: 'tk-rename' }), row(t('Merge with another task…'), { icon: 'flow-arrow', act: 'tk-merge' }),
  ]) + group(row(t('This is not a task…'), { icon: 'trash', act: 'tk-discard', danger: true }))))
}

function stateSheet(x) {
  const { t, row, group } = ui
  ui.openSheet(t('State'), (box) => box.insertAdjacentHTML('beforeend', group(TASK_STATES.map((s) => row(t(TASK_STATE_NAME[s]), { act: 'tk-set', data: { state: s }, checked: s === x.state, lead: `<span class="lead ${STATE[s][1]}">${stateIcon(s)}</span>` })))), null, x.title)
}

function renameSheet(x) {
  const { t, esc } = ui
  ui.openSheet(t('Rename'), (box) => {
    box.insertAdjacentHTML('beforeend', `<form><div class="list"><div class="field tk-name"><label for="tk-name">${esc(t('Task title'))}</label><input id="tk-name" maxlength="200" autocomplete="off" enterkeyhint="done" value="${esc(x.title)}"></div></div>
      <div class="acts"><button type="button" class="btn" data-act="sheet-cancel">${esc(t('Cancel'))}</button><button class="btn primary">${esc(t('Save'))}</button></div></form>`)
    $('form', box).addEventListener('submit', async (e) => {
      e.preventDefault()
      const title = $('#tk-name').value.trim()
      if (!title || (title !== x.title && !(await ui.act('tasks.rename', { task: x.id, title })).ok)) return
      ui.closeSheet()
    })
    $('#tk-name').focus()
  })
}

function mergeSheet(x) {
  const { t, row, group, note } = ui
  const twin = taskTwin(tasks.values(), x), all = mergeTargets(tasks.values(), x).filter((o) => o.id !== twin?.task.id)
  const pick = (o) => row(o.title, { act: 'tk-merge-pick', data: { other: o.id }, sub: [t(TASK_STATE_NAME[o.state]), o.project === x.project ? '' : o.project].filter(Boolean).join(' · '), lead: `<span class="lead ${STATE[o.state][1]}">${stateIcon(o.state)}</span>` })
  ui.openSheet(t('Merge with another task'), (box) => box.insertAdjacentHTML('beforeend',
    (twin ? group([pick(twin.task), row(t('Keep apart'), { icon: 'x', act: 'tk-apart' })], { title: t('May be the same') }) : '') +
    group(all.filter((o) => o.project === x.project).map(pick), { title: t('Same project') }) + group(all.filter((o) => o.project !== x.project).map(pick), { title: t('Other projects') }) +
    (tasks.size < 2 ? note(t('No other task.')) : '')), null, t('The one you pick joins this task and leaves the list.'))
}

function confirmSheet(title, text, label, act, data = '', danger = false) {
  const { t, esc, note } = ui
  ui.openSheet(title, (box) => box.insertAdjacentHTML('beforeend', `${note(text)}<div class="acts"><button class="btn" data-act="sheet-cancel">${esc(t('Cancel'))}</button><button class="btn ${danger ? 'danger' : 'primary'}" data-act="${act}"${data}>${esc(label)}</button></div>`))
}

// MARK: Taps

/** Back from the page: the list, also when the app was opened right here. */
const leave = () => history.back()

/** The Tasks' taps (`data-act` starting with `tk-`); true when handled. */
export async function tasksAct(act, d) {
  const { t, esc, store } = ui
  const x = tasks.get(T.page)
  switch (act) {
    case 'tk-by': store.set('tasksBy', d.by); renderTasks(); return true
    case 'tk-chip': store.set('tasksChip', d.chip === 'open' || store.get('tasksChip', null) === d.chip ? null : d.chip); renderTasks(); return true
    case 'tk-fold': {
      const v = tasksView(tasks.values(), { folds: store.get('tasksFolds', {}) })
      store.set('tasksFolds', { ...store.get('tasksFolds', {}), [d.state]: !v.groups.find((g) => g.state === d.state)?.shut })
      renderTasks(); return true
    }
    case 'tk-search': {
      const input = $('#tk-find input')
      T.searching = !T.searching
      if (!T.searching) input.value = T.query = ''
      renderTasks()
      if (T.searching) input.focus()
      return true
    }
    case 'tk-open': location.hash = `#task=${encodeURIComponent(d.task)}`; return true
    case 'tk-back': leave(); return true
    case 'tk-more': T.history = true; renderTask(); return true
  }
  if (!x) return act.startsWith('tk-')
  switch (act) {
    case 'tk-menu': menuSheet(x); return true
    case 'tk-state': stateSheet(x); return true
    case 'tk-set': ui.closeSheet(); if (d.state !== x.state) await ui.act('tasks.setState', { task: x.id, state: d.state }); return true
    case 'tk-step': await ui.act('tasks.setStep', { task: x.id, step: +d.step, done: !x.steps[d.step - 1]?.done }); return true
    case 'tk-rename': renameSheet(x); return true
    case 'tk-merge': mergeSheet(x); return true
    case 'tk-merge-pick': {
      const o = tasks.get(d.other)
      if (o) confirmSheet(t('Merge the two?'), t('“%@” joins “%@”: its steps, chats, links and history move there, and it leaves the list. This can\'t be undone.', o.title, x.title), t('Merge'), 'tk-merge-yes', ` data-other="${esc(o.id)}"`)
      return true
    }
    case 'tk-merge-yes': ui.closeSheet(); await ui.act('tasks.merge', { task: x.id, other: d.other }); return true
    case 'tk-apart': ui.closeSheet(); { const twin = taskTwin(tasks.values(), x); if (twin) await ui.act('tasks.keepApart', { task: twin.on }) } return true
    case 'tk-discard': confirmSheet(t('Not a task?'), t('It leaves the list on every phone and does not come back when the chat goes on. This can\'t be undone.'), t('Not a task'), 'tk-discard-yes', '', true); return true
    case 'tk-discard-yes':
      ui.closeSheet()
      if ((await ui.act('tasks.discard', { task: x.id })).ok) ui.whenSettled(leave)
      return true
    case 'tk-resume': {
      const key = x.chats[0].cardId, text = t('Let\'s go back to the task “%@”. Where does it stand, and what is the next step?', x.title)
      if (!draftHas(key, text)) addToDraft(key, { text })
      ui.openChat(key, {})
      return true
    }
    case 'tk-chat': case 'tk-at': {
      const c = x.chats.find((y) => y.id === d.chat)
      if (c?.chat) ui.openChat(c.cardId, { at: d.item || null }); else if (c?.mobile) ui.openOrca(c.mobile)
      return true
    }
  }
  return false
}
