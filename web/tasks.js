// The phone's Tasks (docs/tasks.md, docs/phone.md "Tasks"): a tab with what the person asked their agents to do, the last
// change first, by state or by project; a page per task (`#task=<id>`); and the old ones one at a time (`#old=<kind>`). The
// engine keeps the ledger and sends it as `tasks` lines (every task, then those that changed; those outside the board's
// profile are marked, and only their chats show them); lib.js `tasksView` decides the list. A chat's own tasks open in a
// sheet from its pill (chat.js). Each correction is an intent, and shows when the engine sends the task back. The
// phone keeps the last tasks (saved.js) to read without a connection, and what the person picked: the view, the filters
// and what is folded.
import { place } from './update.js'
import { cutRecord, linkState as linkWords, resumeChat, taskRecord, TASKS_DONE_DAYS, TASKS_HIDDEN, TASKS_OLD_DAYS, TASK_STATES, TASK_STATE_NAME, applyTasks, chatTasks, inboxAge, mergeTargets, safeHref, shortWhen, taskChanged, taskCommentWords, taskEventWords, taskOld, taskShown, taskIn, taskTwin, tasksView } from './lib.js'
import { keepTasks, loadTasks } from './saved.js'
import { addTaskCard, chatKey, chatTakes, keepReading, removeTaskCard, tasksOnMessage } from './chat.js'

let ui = null
const tasks = new Map()
/** The board's profile's tasks: the tab's, its badge's and what can be merged. */
const listed = () => [...tasks.values()].filter((x) => !x.outside)
/** Where the tasks come from when the computer has a task service (`{host, updatedAt, trouble, commentMax}`), else null: there the agents keep them, and
 *  nothing is changed here by hand. */
let source = null
/** The tasks are a service's, also the saved ones before the first line. */
const served = () => !!source || [...tasks.values()].some((x) => x.number)
/** `on`: the computer's switch (null before the first line). `live`: the engine's own tasks came, not the saved ones. */
const T = { drafts: new Map(place?.tasks || []), sending: false, said: null, on: null, live: false, savedAt: 0, query: '', page: null, scroll: null, history: false, old: null,
  // What changed a moment ago (id → its state before, and when), and a finger or a moving list, which a change waits for.
  changed: new Map(), marked: new Set(), touch: false, scrolledAt: 0, wait: null }
const CHANGED_MS = 6000
/** The longest comment the engine takes (Tasks.commentChars). */
const COMMENT_MAX = 2000
const $ = (sel, el = document) => el.querySelector(sel)
/** The comments not sent, for when the page loads new screens (update.js). */
export const tasksPlace = () => [...T.drafts]

/** What app.js lends: act, strings, icons, sheets, grouped rows, the chat's route and the tab store. */
export function initTasks(u) { ui = u }

/** A `tasks` line. */
export function ledgerLine(m) {
  if (T.live && !m.full) {
    const now = Date.now()
    for (const x of m.tasks) {
      const was = tasks.get(x.id)
      if (!was || taskChanged(was) !== taskChanged(x) || taskShown(was) !== taskShown(x)) T.changed.set(x.id, { was: was && taskShown(was) !== taskShown(x) ? taskShown(was) : null, at: now })
    }
    if (T.changed.size) setTimeout(() => { for (const [id, c] of T.changed) if (Date.now() - c.at >= CHANGED_MS) T.changed.delete(id); renderTasks() }, CHANGED_MS + 50)
  }
  applyTasks(tasks, m)
  source = m.source || null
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
/** Tasks shows, also before the first line, as it was the last time. */
export const tasksShow = () => T.on ?? ui.store.get('tasksOn', false)
/** The badge: the tasks that wait on the person (the board's profile). */
export const tasksWaiting = () => tasksView(listed()).waiting

const STATE = { ask: ['hand-palm', 'c-waiting'], stopped: ['stop', 'c-waiting'], you: ['hand-palm', 'c-waiting'], doing: ['circle-notch', 'c-working'], todo: ['circle', 'c-done'], parked: ['pause-circle', 'c-merged'], done: ['check-circle', 'c-passing'], dropped: ['prohibit', 'c-done'] }
const COUNT = { ask: 'Asks you · %d', stopped: 'Stopped · %d', you: 'Waiting on you · %d', doing: 'In progress · %d', todo: 'To do · %d', parked: 'Parked · %d', done: 'Done · %d', dropped: 'Dropped · %d' }
const RECENT = { done: 'Done in the last %d days · %d', dropped: 'Dropped in the last %d days · %d' }
const VIEWS = [['recent', 'Recent'], ['state', 'By state'], ['project', 'By project']]
const ORDER = { recent: 'The last change first.', state: 'The last change first. Older: no change for %d days.', project: 'The project you last acted in first; in each, the last change first.' }
const stateIcon = (s) => { const [ic, tone] = STATE[s]; return ui.icon(ic, tone) }
const set = (el, html) => { if (el._html !== html) { el._html = html; el.innerHTML = html } }

const progress = (x) => x.steps.length ? ui.t('%d of %d steps', x.steps.filter((s) => s.done).length, x.steps.length) : ''
const quietFor = (x) => x.quiet ? ui.t('Quiet for %d days', Math.floor((Date.now() - x.touchedAt) / 86_400_000)) : ''
const PR_ICON = { draft: 'circle-dashed', merged: 'git-merge' }
const prMark = (l) => `<span class="pr c-${l.state === 'closed' ? 'failed' : l.state} ${l.state}">${ui.icon(PR_ICON[l.state] || 'git-pull-request')}<span class="n">${ui.esc(l.ref)}</span>${l.state ? `<span class="sr-only"> ${ui.esc(linkState(l))}</span>` : ''}</span>`
const linkState = (l) => linkWords(l, ui.t)

/** The service did not answer: what shows is its last copy, since when, and which of the two it is. */
const troubleLine = () => {
  const { t, esc, icon, S } = ui
  if (!source?.trouble) return ''
  const at = source.updatedAt, since = at && shortWhen(at, S.locale), away = source.trouble === 'unreachable'
  const said = !at ? t(away ? 'The task service can\'t be reached.' : 'The task service refuses this computer\'s token.')
    : t(away ? 'The task service can\'t be reached. Last copy: %@.' : 'The task service refuses this computer\'s token: nothing updates until it is replaced on the computer. Last copy: %@.', since)
  return `<div class="banner notice tk-trouble" role="status" data-trouble="${source.trouble}">${icon(away ? 'link-break' : 'prohibit')}<span>${esc(said)}</span></div>`
}

// MARK: The list

/** The states hidden here; a choice from before Dropped existed hides it too. */
const hiddenNow = () => ui.store.get('tasksHide', null) ?? [...ui.store.get('tasksHidden', ['done']), 'dropped']

/** What the phone shows now: the view, the filters and the folds it remembers. */
const viewNow = (view = ui.store.get('tasksView', 'recent')) => tasksView(listed(), { view, query: T.query, hidden: hiddenNow(), projects: ui.store.get('tasksProjects', []), folds: ui.store.get('tasksFolds', {}) })

/** What the tab is searching for, and a new search. */
export const tasksQuery = () => T.query
export function searchTasks(q) { T.query = q; draw() }

/** Something came from the computer: drawn at once, or when the finger is off the list and it stopped moving. */
export function renderTasks() {
  clearTimeout(T.wait)
  if ($('#tk-body')?._html && (T.touch || Date.now() - T.scrolledAt < 200)) { T.wait = setTimeout(renderTasks, 200); return }
  draw(true)
}

/** Draws the Tasks tab: its header (the title, the profile, Settings, the three views, the filters) and the rows.
 *  `live`: not from a tap, so what is on screen stays where it is. */
function draw(live = false) {
  const { t, esc, icon, S, store } = ui
  const box = $('#tasks')
  if (!box._built) {
    box._built = true
    box.innerHTML = `<header class="top" id="tk-top"><div class="bar"><h1>${esc(t('Tasks'))}</h1><span class="grow"></span>
        <button class="ctl" data-act="profiles">${icon('push-pin')}<span class="label" id="tk-profile"></span>${icon('caret-down')}</button>
        <button class="icon-btn" data-act="usage" aria-label="${esc(t('Account usage'))}">${icon('gauge')}</button>
        <button class="icon-btn" data-act="settings" aria-label="${esc(t('Settings'))}">${icon('gear')}</button></div>
        <div class="seg" role="group" aria-label="${esc(t('Group'))}">${VIEWS.map(([k, l]) => `<button data-act="tk-by" data-by="${k}">${esc(t(l))}</button>`).join('')}</div>
        <div class="pills" id="tk-filters" role="group" aria-label="${esc(t('Filters'))}"></div><div id="tk-filtered"></div>
        <button class="btn" id="tk-news" data-act="tk-top" hidden></button></header>
      <div class="ib-body" id="tk-body"></div>`
    box.addEventListener('touchstart', () => { T.touch = true }, { passive: true })
    for (const e of ['touchend', 'touchcancel']) box.addEventListener(e, (ev) => { T.touch = ev.touches.length > 0 }, { passive: true })
    addEventListener('scroll', () => { T.scrolledAt = Date.now(); if (scrollY < 40) $('#tk-news').hidden = true }, { passive: true })
  }
  $('#tk-profile').textContent = S.header?.profile?.title || t('All')
  const by = store.get('tasksView', 'recent')
  for (const b of box.querySelectorAll('.seg button')) {
    const on = b.dataset.by === by
    b.classList.toggle('on', on)
    b.setAttribute('aria-pressed', on)
  }
  const v = viewNow(), picked = v.projects.filter((p) => p.on)
  const filters = $('#tk-filters')
  filters.hidden = !listed().length
  set(filters, `<button class="pill ${picked.length ? 'set' : ''}" data-act="tk-projects" aria-haspopup="dialog">${icon('folder')}<span class="tk-cut">${esc(!picked.length ? t('Projects') : picked.length === 1 ? picked[0].project || t('No project') : t('%d projects', picked.length))}</span>${icon('caret-down')}</button>` +
    v.states.map((s) => `<button class="pill ${s.on ? '' : 'off'}" aria-pressed="${s.on}" data-act="tk-hide" data-kind="${s.kind}">${stateIcon(s.kind)}<span>${esc(t(COUNT[s.kind], s.count))}</span></button>`).join(''))
  set($('#tk-filtered'), v.filtered ? `<span>${esc(t('Filtered: %d of %d tasks', v.shown, v.total))}</span><button class="quiet" data-act="tk-clear">${icon('x')}${esc(t('Clear filters'))}</button>` : '')
  const list = by === 'recent' ? `<div class="tk-cards">${v.rows.map((x) => cardHtml(x, true)).join('')}</div>` : v.groups.map(by === 'state' ? stateSection : projectSection).join('')
  drawRows($('#tk-body'), ui.banner() + ui.offlineLine(T.live, T.savedAt) + troubleLine() + (v.shown ? `<p class="tk-order">${esc(t(ORDER[by === 'project' && served() ? 'recent' : by], TASKS_OLD_DAYS))}</p>${list}` : emptyHtml(v)), live, by)
}

/** Puts the rows on screen. A `live` change keeps the rows being read where they are; the ones on screen slide to their new
 *  place, those that changed are marked for a moment, and a change above the screen is told by a button that goes up. */
function drawRows(body, html, live, by) {
  if (body._html === html) return
  const same = live && body._by === by && !document.documentElement.classList.contains('in-task') && body.offsetParent
  const place = () => new Map([...body.querySelectorAll('[data-task]')].map((el) => [el.dataset.task, { el, ...(({ top, height: h }) => ({ top, h }))(el.getBoundingClientRect()) }]))
  const before = same ? place() : null
  body._by = by
  set(body, html)
  if (!same) return
  for (const el of body.querySelectorAll('[data-task]')) {
    const id = el.dataset.task, h = before.get(id)?.h
    // A row that changed, or was marked as changed until now, has a new height: it is laid out at once.
    if (T.changed.has(id) || T.marked.has(id)) el.style.contentVisibility = 'visible'
    else if (h) el.style.setProperty('--h', `${h}px`)
  }
  T.marked = new Set(T.changed.keys())
  const head = $('#tk-top').getBoundingClientRect().bottom
  let after = place()
  if (scrollY > 40) {
    const stay = [...before].find(([id, r]) => r.top + r.h > head && !T.changed.has(id) && after.has(id))
    // Not rounded: the row being read would creep with each redraw.
    const by = stay ? after.get(stay[0]).top - stay[1].top : 0
    if (by) { scrollBy({ top: by, behavior: 'instant' }); after = place() }
  }
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches, seen = (r) => r.top + r.h > 0 && r.top < innerHeight
  let above = 0
  for (const [id, r] of after) {
    const old = before.get(id), c = T.changed.get(id)
    if (old && old.top !== r.top && !still && (seen(r) || seen(old))) {
      const dy = Math.max(-innerHeight, Math.min(innerHeight, old.top - r.top))
      r.el.animate([{ transform: `translateY(${dy}px)`, zIndex: c ? 1 : 0 }, { transform: 'none', zIndex: c ? 1 : 0 }], { duration: 380, easing: 'cubic-bezier(.2,.8,.2,1)' })
    }
    if (!c) continue
    r.el.animate([{ boxShadow: 'inset 0 0 0 2px var(--unread)' }, { boxShadow: 'inset 0 0 0 2px var(--unread)', offset: 0.6 }, { boxShadow: 'inset 0 0 0 2px transparent' }], { duration: 2500 }).currentTime = Date.now() - c.at
    if (r.top + r.h <= head) above++
  }
  if (above) { const n = $('#tk-news'); n.innerHTML = `${ui.icon('arrow-up')}${ui.esc(ui.t('%d changed', above))}`; n.hidden = false }
}

function emptyHtml(v) {
  const { t, esc, icon, S } = ui
  const say = (text, button = '') => `<div class="empty">${icon('list-checks')}<span>${esc(t(text))}</span>${button}</div>`
  if (v.filtered && v.total) return say('No task passes the filters.', `<button class="btn" data-act="tk-clear">${esc(t('Clear filters'))}</button>`)
  if (T.query.trim()) return say('No task matches.')
  if (listed().length) return say('Nothing open.')
  if (!T.live) return ui.offline() ? '' : `<div class="empty">${icon('circle-notch', 'spin')}<span>${esc(t('loading…'))}</span></div>`
  if (S.profiles?.active) return say('No task in this profile.', `<button class="btn" data-act="profile" data-id="">${esc(t('Show all'))}</button>`)
  if (source) return source.trouble && !source.updatedAt ? '' : say('Nothing here yet. The tasks your agents keep at the task service show here.')
  return say('Nothing here yet. What you ask your agents from now on shows here once a chat ends a turn.', `<button class="btn" data-act="set-go" data-screen="tasks">${esc(t('Start with old chats…'))}</button>`)
}

/** A state's section. Waiting on you has two parts: what asks something, then what stopped, under its own heading. */
function stateSection(g) {
  const { t, esc, icon } = ui
  const name = esc(RECENT[g.state] && !T.query.trim() ? t(RECENT[g.state], TASKS_DONE_DAYS, g.count) : t(COUNT[g.state], g.count))
  const head = g.fold ? `<button class="ifold ${STATE[g.state][1]}" data-act="tk-fold" data-key="${g.state}" data-shut="${g.shut}" aria-expanded="${!g.shut}">${stateIcon(g.state)}<span>${name}</span>${icon(g.shut ? 'caret-right' : 'caret-down', 'mark')}</button>` : name
  const part = (p) => (p.kind === 'stopped' ? `<h3 class="tk-kind">${stateIcon('stopped')}${esc(t('Stopped, your move · %d', p.count))}</h3>` : '') +
    (p.rows.length ? `<div class="tk-cards">${p.rows.map((x) => cardHtml(x)).join('')}</div>` : '') +
    (p.older.length ? `<div class="tk-older"><button class="ifold" data-act="tk-older" data-key="older:${p.kind}" data-open="${p.open}" aria-expanded="${p.open}">${icon(p.open ? 'caret-down' : 'caret-right')}<span>${esc(t('%d older', p.older.length))}</span></button>
      ${served() ? '' : `<button class="btn" data-act="tk-old" data-kind="${p.kind}">${esc(t('Go through them'))}</button>`}</div>${p.open ? `<div class="tk-cards">${p.older.map((x) => cardHtml(x)).join('')}</div>` : ''}` : '')
  return `<section data-state="${g.state}" aria-label="${name}"><h2 class="eyebrow ${STATE[g.state][1]}">${head}</h2>${g.shut ? '' : g.parts.map(part).join('')}</section>`
}

/** Its state in words; for a moment after it changed, also what it was. */
function stateWord(x) {
  const { t, esc } = ui, kind = taskShown(x), was = T.changed.get(x.id)?.was
  const word = (k) => esc(t(TASK_STATE_NAME[k]))
  return `<span class="tk-word ${STATE[kind][1]}">${was ? `<s>${word(was)}</s> → ` : ''}${word(kind)}</span>`
}

/** A row: the board's card. `flat`: no section says its state. */
function cardHtml(x, flat = false) {
  const { t, esc, icon } = ui
  const text = x.expects || x.status, done = x.steps.filter((s) => s.done).length, quiet = quietFor(x)
  return `<button class="card" data-act="tk-open" data-task="${esc(x.id)}"><span class="row1"><span class="st">${stateIcon(taskShown(x))}</span><span class="title strong">${esc(x.title)}</span><span class="time">${esc(inboxAge(t, taskChanged(x)))}</span></span>
    ${text ? `<span class="msg ind ${x.expects ? 'asks' : ''}">${esc(text)}</span>` : ''}
    ${x.steps.length ? `<span class="tk-steps ind">${x.steps.length > 10 ? '' : `<span class="tk-bar" aria-hidden="true">${x.steps.map((_, i) => `<i class="${i < done ? 'ok' : ''}"></i>`).join('')}</span>`}<span>${esc(progress(x))}</span></span>` : ''}
    <span class="where ind">${flat || T.changed.get(x.id)?.was ? stateWord(x) : ''}${x.number ? `<span class="tk-n">#${x.number}</span>` : ''}${x.project ? `<span class="proj">${esc(x.project)}</span>` : ''}${x.number && !x.chats.length ? '' : `<span class="tk-n">${icon('chats')} ${esc(t(x.chats.length === 1 ? '%d chat' : '%d chats', x.chats.length))}</span>`}${x.links.filter((l) => l.kind === 'pr').slice(-3).map(prMark).join('')}${quiet ? `<span class="c-waiting">${esc(quiet)}</span>` : ''}</span></button>`
}

/** A project: its header folds it and counts its tasks by state; a line per task. */
function projectSection(g) {
  const { t, esc, icon } = ui
  const name = esc(g.project || t('No project'))
  return `<section data-project="${esc(g.project)}" aria-label="${name}"><h2 class="tk-proj"><button data-act="tk-fold" data-key="${esc(`project:${g.project}`)}" data-shut="${g.shut}" aria-expanded="${!g.shut}">${icon(g.shut ? 'caret-right' : 'caret-down')}<span class="tk-cut">${name}</span>
    <span class="tk-counts">${g.counts.map((c) => `<span class="${STATE[c.kind][1]}">${stateIcon(c.kind)}<span class="sr-only">${esc(t(TASK_STATE_NAME[c.kind]))}: </span>${c.count}</span>`).join('')}</span></button></h2>${g.shut ? '' : `<div class="list">${g.rows.map((x) => {
    const kind = taskShown(x), parts = [x.number ? `#${x.number}` : '', progress(x), quietFor(x)].filter(Boolean).join(' · '), sub = x.number ? [parts, x.expects || x.status].filter(Boolean).join(' · ') : parts || x.expects || x.status
    return `<button class="opt has-icon tk-mini" data-act="tk-open" data-task="${esc(x.id)}"><span class="lead">${stateIcon(kind)}</span>
      <span class="grow"><span class="label">${esc(x.title)}</span><span class="sub">${stateWord(x)}${sub ? ` · ${esc(sub)}` : ''}</span></span><span class="when">${esc(inboxAge(t, taskChanged(x)))}</span></button>`
  }).join('')}</div>`}</section>`
}

/** The projects to show, several at once; none picked: all. */
const projectRows = () => {
  const { t, row, group } = ui, all = viewNow().projects
  return group([row(t('All projects'), { act: 'tk-project', checked: !all.some((p) => p.on), many: true }),
    ...all.map((p) => row(p.project || t('No project'), { act: 'tk-project', data: { project: p.project }, sub: t(p.count === 1 ? '%d task' : '%d tasks', p.count), checked: p.on, many: true }))])
}

// MARK: The old ones, one at a time (`#old=<kind>`)

const ANSWERS = { keep: ['Still matters', 'Kept: %@'], park: ['Park', 'Parked: %@'], done: ['Done', 'Done: %@'], drop: ['Drop', 'Dropped: %@'], discard: ['Not a task', 'Not a task: %@'] }

export const oldOpen = () => (T.old && !$('#old').hidden ? T.old.kind : null)

export function showOld(kind) {
  const { t, esc, icon } = ui
  let v = $('#old')
  if (!v) {
    v = document.createElement('section')
    v.id = 'old'
    v.innerHTML = `<div class="set-head"><button class="icon-btn" data-act="tk-back" aria-label="${esc(t('Back'))}">${icon('arrow-left')}</button><h1></h1></div>
      <div class="set-scroll"><div class="set-body"></div></div><div class="tk-answers"></div>`
    document.body.append(v)
  }
  if (T.old?.kind !== kind) T.old = { kind, ids: null, last: null, busy: false }
  v.hidden = false
  document.documentElement.classList.add('in-old')
  renderOld()
}

/** Leaves it; `keep`: a task or a chat opens over it, and Back goes on from the same one. */
export function hideOld(keep = false) {
  if ($('#old')) $('#old').hidden = true
  document.documentElement.classList.remove('in-old')
  if (!keep) T.old = null
}

/** The first of the list that is still old: an answer, here or on another phone, takes one off it. */
function renderOld() {
  if (!oldOpen()) return
  const { t, esc, icon, S } = ui, o = T.old, v = $('#old')
  if (served()) o.ids = [] // an old address: the agents keep these
  if (!o.ids && tasks.size) o.ids = viewNow('state').groups.flatMap((g) => g.parts).find((p) => p.kind === o.kind)?.older.map((x) => x.id) ?? []
  const left = (o.ids || []).map((id) => tasks.get(id)).filter((x) => x && taskOld(x)), x = left[0], total = o.ids?.length || 0
  $('h1', v).textContent = x ? t('%d of %d', total - left.length + 1, total) : t('Older tasks')
  const undo = o.last ? `<div class="tk-undo"><span>${esc(t(ANSWERS[o.last.answer][1], o.last.title))}</span><button class="btn" data-act="tk-unsort">${esc(t('Undo'))}</button></div>` : ''
  if (!x) {
    set($('.set-body', v), ui.offlineLine(T.live, T.savedAt) + (o.ids ? `<div class="empty">${icon('check-circle')}<span>${esc(t('No old task left here.'))}</span><button class="btn primary" data-act="tk-back">${esc(t('Back to the list'))}</button></div>` : ''))
    return set($('.tk-answers', v), undo)
  }
  const e = x.history.find((h) => h.text && ['person', 'agent', 'mail'].includes(h.by)), w = e && taskEventWords(e, t), chat = e && x.chats.find((c) => c.id === e.chat)
  set($('.set-body', v), `${ui.offlineLine(T.live, T.savedAt)}<div class="tk-state"><span class="tk-word ${STATE[taskShown(x)][1]}">${stateIcon(taskShown(x))} ${esc(t(TASK_STATE_NAME[taskShown(x)]))}</span>${x.project ? `<span class="chip mono">${esc(x.project)}</span>` : ''}</div>
    <h2 class="tk-title">${esc(x.title)}</h2>
    ${x.expects ? `<p class="tk-text">${esc(x.expects)}</p>` : ''}${x.status ? `<p class="tk-text ${x.expects ? 'dim' : ''}">${esc(x.status)}</p>` : ''}
    ${e ? `<div class="eyebrow">${esc(t('Last words'))}</div><blockquote class="tk-last"><p>${esc(w.quote ? w.main : `“${e.text}”`)}</p><footer>${esc([t({ person: 'You', agent: 'Agent', mail: 'Another agent' }[e.by]), shortWhen(e.at, S.locale), chat?.title].filter(Boolean).join(' · '))}</footer></blockquote>` : ''}
    <p class="note">${esc(t('Asked on %@, last change on %@.', shortWhen(x.askedAt, S.locale), shortWhen(taskChanged(x), S.locale)))}</p>
    <button class="quiet" data-act="tk-open" data-task="${esc(x.id)}">${esc(t('Open the task'))}${icon('caret-right')}</button>`)
  set($('.tk-answers', v), undo + `<div class="tk-five">${Object.entries(ANSWERS).map(([k, [label]]) => `<button class="btn ${k === 'keep' ? 'primary' : ''}" data-act="tk-answer" data-answer="${k}" data-task="${esc(x.id)}"${o.busy ? ' disabled' : ''}>${esc(t(label))}</button>`).join('')}</div>`)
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
      <div class="set-scroll"><div class="set-body"></div></div>
      <form class="tk-say"><textarea rows="1" maxlength="${COMMENT_MAX}" placeholder="${esc(t('Comment on this task…'))}" aria-label="${esc(t('Comment on this task…'))}"></textarea><button class="btn primary" aria-label="${esc(t('Send'))}">${icon('paper-plane-right')}</button></form>`
    document.body.append(v)
    $('.tk-say', v).addEventListener('submit', (e) => { e.preventDefault(); sendComment() })
    $('.tk-say textarea', v).addEventListener('input', (e) => { T.drafts.set(T.page, e.target.value); fitComment() })
  }
  T.page = id
  T.from = history.state?.from ? { key: history.state.from, under: !history.state.moved } : null
  T.history = false
  v.hidden = false
  document.documentElement.classList.add('in-task')
  renderTask()
  $('.tk-say textarea', v).value = T.drafts.get(id) || ''
  fitComment()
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

/** The field grows with its words, up to a third of the screen. */
function fitComment() {
  const f = $('#task .tk-say textarea')
  f.style.height = 'auto'
  f.style.height = `${Math.min(f.scrollHeight + 2, innerHeight / 3)}px`
  $('#task .tk-say button').disabled = T.sending || !f.value.trim()
}

/** Sends the comment: it stays in the field until the computer has it, then shows on the history with what becomes of it. */
async function sendComment() {
  const id = T.page, text = $('#task .tk-say textarea').value.trim()
  if (!text || T.sending) return
  T.sending = true
  fitComment()
  const r = await ui.act('tasks.comment', { task: id, text })
  T.sending = false
  if (r.ok) T.drafts.delete(id)
  if (T.page !== id) return
  if (r.ok) $('#task .tk-say textarea').value = ''
  fitComment()
  if (r.ok) { T.said = text; renderTask() }
}

export function renderTask() {
  renderOld()
  if (!T.page) return
  const { t, esc, icon, group, S } = ui
  const v = $('#task'), x = tasks.get(T.page)
  $('.tk-say', v).hidden = !x
  $('[data-act="tk-menu"]', v).hidden = !x || !!x.number // nothing in it is for a service's
  $('.tk-say textarea', v).maxLength = source?.commentMax || COMMENT_MAX
  if (!x) {
    return set($('.set-body', v), ui.offlineLine(T.live, T.savedAt) + troubleLine() + `<div class="empty">${T.live || ui.offline() ? `${icon('list-checks')}<span>${esc(t('This task is no longer in the list.'))}</span>` : icon('circle-notch', 'spin')}</div>`)
  }
  const twin = taskTwin(listed(), x), quiet = quietFor(x)
  // A service's task with no chat on the board starts a new one here, or under the comment that found none (commentRow).
  const fresh = x.number && x.state !== 'done' && x.newChat && x.history.find((h) => h.comment)?.comment.outcome !== 'closed'
  const resume = x.state !== 'done' && (T.from || resumeChat(x))
  const chats = new Map(x.chats.map((c) => [c.id, c]))
  const events = T.history ? x.history : x.history.slice(0, 12)
  const section = (title, rows) => rows.length ? `<section aria-label="${esc(title)}">${group(rows, { title })}</section>` : ''
  set($('.set-body', v), `${ui.offlineLine(T.live, T.savedAt)}${troubleLine()}<h1 class="tk-title">${esc(x.title)}</h1>
    <div class="tk-state">${x.number ? `<span class="tk-n">#${x.number}</span><span class="tk-word ${STATE[taskShown(x)][1]}">${stateIcon(taskShown(x))} ${esc(t(TASK_STATE_NAME[taskShown(x)]))}</span>` : `<button class="pill" data-act="tk-state" aria-label="${esc(`${t('State')}: ${t(TASK_STATE_NAME[taskShown(x)])}`)}">${stateIcon(taskShown(x))}<span>${esc(t(TASK_STATE_NAME[taskShown(x)]))}</span>${icon('caret-down')}</button>`}
      ${x.project ? `<span class="chip mono">${esc(x.project)}</span>` : ''}${quiet ? `<span class="c-waiting small">${esc(quiet)}</span>` : ''}</div>
    ${x.expects ? `<p class="tk-text">${esc(x.expects)}</p>` : ''}${x.status ? `<p class="tk-text ${x.expects ? 'dim' : ''}">${esc(x.status)}</p>` : ''}
    ${resume || (x.state !== 'done' && !x.number) ? `<div class="tk-acts">${resume ? `<button class="btn primary" data-act="tk-resume">${esc(t('Resume in the chat'))}</button>` : ''}${x.state !== 'done' && !x.number ? `<button class="btn" data-act="tk-set" data-state="done">${esc(t('Mark done'))}</button>` : ''}</div>` : ''}
    ${fresh ? `<p class="tk-text dim">${esc(t('None of its chats is on the board.'))}</p><div class="tk-acts"><button class="btn primary" data-act="tk-new-chat">${esc(t('New chat in this project with the task\'s context'))}</button></div>` : ''}
    ${twin ? `<div class="banner notice"><div>${esc(t('“%@” may be the same task.', twin.task.title))}</div><div class="acts"><button class="btn" data-act="tk-apart">${esc(t('Keep apart'))}</button><button class="btn primary" data-act="tk-merge-pick" data-other="${esc(twin.task.id)}">${esc(t('Merge…'))}</button></div></div>` : ''}
    ${section(t('Steps · %d of %d', x.steps.filter((s) => s.done).length, x.steps.length), x.steps.map((s, i) => `<button class="opt has-icon tk-row" role="checkbox" aria-checked="${s.done}" data-act="tk-step" data-step="${i + 1}"><span class="lead">${icon(s.done ? 'check-circle' : 'circle', s.done ? 'c-passing' : 'c-done')}</span><span class="grow"><span class="label">${esc(s.title)}</span>${s.proof ? `<span class="sub">${esc(s.proof)}</span>` : ''}</span></button>`))}
    ${section(t('Chats · %d', x.chats.length), x.chats.map(chatRow))}
    ${section(t('Links'), x.links.map((l) => linkRow(l, x.number && l.kind === 'pr' ? `PR ${l.ref}` : l.ref)))}
    ${section(t('History'), [...events.map((e) => e.comment ? commentRow(e, chats, x, S.locale) : eventRow(e, chats, S.locale)), events.length < x.history.length ? `<button class="opt link" data-act="tk-more">${esc(t('Show %d more', x.history.length - events.length))}</button>` : ''])}`)
  // The comment just sent is on the page: it and what becomes of it are what he waits to see.
  if (T.said === null || x.history.find((h) => h.comment)?.text !== T.said) return
  T.said = null
  $('[data-comment]', v)?.scrollIntoView({ block: 'center', behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'instant' : 'smooth' })
}

/** A chat of the task: its part, where it runs and how it is doing now. One that left the board is its title alone. */
function chatRow(c) {
  const { t, esc, icon } = ui
  const opens = c.chat || !!c.mobile
  const now = !c.cardId ? t('not on the board') : c.asking ? t('waiting on you') : c.working ? t('working') : t('idle')
  const sub = [c.role === 'worked' ? '' : t({ asked: 'asked here', works: 'works on it' }[c.role] || 'was asked about it'), c.machine, now, !c.waiting ? '' : Date.now() - c.waiting < 60_000 ? t('asked just now') : t('no answer yet, asked %@ ago', inboxAge(t, c.waiting)), !c.chat && c.mobile ? t('opens in Orca mobile') : ''].filter(Boolean).join(' · ')
  const tag = opens ? 'button' : 'div'
  return `<${tag} class="opt has-icon tk-row"${opens ? ` data-act="tk-chat" data-chat="${esc(c.id)}"` : ''}><span class="lead ${c.asking ? 'c-waiting' : c.working ? 'c-working' : ''}">${icon(c.asking ? 'hand-palm' : c.working ? 'circle-notch' : 'chat-circle', c.working && !c.asking ? 'spin' : '')}</span>
    <span class="grow"><span class="label">${esc(c.title || t('Chat'))}</span><span class="sub">${esc(sub)}</span></span>${opens ? icon('caret-right', 'mark') : ''}</${tag}>`
}

function linkRow(l, name) {
  const { t, esc, icon } = ui, href = safeHref(l.url), sub = [linkState(l), l.step ? t('step %d', l.step) : ''].filter(Boolean).join(' · ')
  const tone = { open: 'c-open', merged: 'c-merged', closed: 'c-failed', published: 'c-passing' }[l.state] || 'c-done'
  return `<${href ? `a href="${esc(href)}" target="_blank" rel="noopener noreferrer" data-act="link"` : 'div'} class="opt has-icon tk-row"><span class="lead ${tone}">${icon(l.kind === 'release' ? 'seal-check' : l.kind === 'link' ? 'signpost' : PR_ICON[l.state] || 'git-pull-request')}</span>
    <span class="grow"><span class="label">${esc(name)}</span>${sub ? `<span class="sub">${esc(sub)}</span>` : ''}</span>${href ? icon('arrow-square-out', 'mark') : ''}</${href ? 'a' : 'div'}>`
}

const EVENT_ICON = { step: 'check', handoff: 'arrow-up-right', answered: 'arrow-bend-up-left', failed: 'x-circle', stopped: 'stop', merged: 'git-merge', released: 'seal-check', renamed: 'pencil-simple', joined: 'flow-arrow', imported: 'download-simple', note: 'quotes', reply: 'arrow-bend-up-left',
  created: 'plus', noted: 'quotes', linked: 'arrow-square-out' }
/** The lines of a task service that moved the task show its new state. */
const MOVES = ['state', 'took', 'waits', 'finished', 'parked', 'dropped', 'reopened']

const COMMENT_ICON = { reading: 'circle-notch', sending: 'circle-notch', read: 'check', asked: 'paper-plane-right', closed: 'warning-circle', unread: 'warning-circle', unsent: 'warning-circle' }
/** The person's comment, and right under it what became of it: Retry, or a new chat when the task's are closed. */
function commentRow(e, chats, x, locale) {
  const { t, esc, icon } = ui, c = e.comment, o = taskCommentWords(e, t, chats.get(c.chat)?.title), bad = COMMENT_ICON[c.outcome] === 'warning-circle'
  const newest = x.history.find((h) => h.comment) === e
  const button = ['unread', 'unsent'].includes(c.outcome) ? `<button class="btn" data-act="tk-retry" data-comment-ref="${esc(c.ref)}">${esc(t('Retry'))}</button>`
    : newest && x.newChat && c.outcome === 'closed' ? `<button class="btn" data-act="tk-new-chat">${esc(t('New chat in this project with the task\'s context'))}</button>` : ''
  return `<div class="opt has-icon tk-row tk-event tk-comment" data-comment="${esc(c.outcome)}"><span class="lead">${icon('chat-circle')}</span>
    <span class="grow"><span class="label">${esc(e.text)}</span><span class="sub">${esc(t('You'))}</span>
      <span class="tk-became ${bad ? 'c-waiting' : ''}" role="status">${icon(COMMENT_ICON[c.outcome], ['reading', 'sending'].includes(c.outcome) ? 'spin' : '')}<span>${o.map((l) => `<span>${esc(l)}</span>`).join('')}</span></span>${button}</span>
    <span class="when">${esc(shortWhen(e.at, locale))}</span></div>`
}
/** A line of the history: the quote or the fact, who and what it changed, when; it opens the chat at its message. */
function eventRow(e, chats, locale) {
  const { t, esc, icon } = ui
  const w = taskEventWords(e, t), c = (e.item || e.agent) && chats.get(e.chat), opens = !!c?.chat, moved = MOVES.includes(e.what) && STATE[taskIn(e)]
  const tag = opens ? 'button' : 'div'
  return `<${tag} class="opt has-icon tk-row tk-event"${opens ? ` data-act="tk-at" data-chat="${esc(e.chat)}" data-item="${esc(e.item || '')}"` : ''}><span class="lead ${moved ? moved[1] : e.what === 'failed' ? 'c-failed' : ''}">${moved ? stateIcon(taskIn(e)) : icon(EVENT_ICON[e.what] || 'quotes')}</span>
    <span class="grow"><span class="label ${w.quote ? 'said' : ''}">${esc(w.main)}</span>${w.sub ? `<span class="sub">${esc(w.sub)}</span>` : ''}</span><span class="when">${esc(shortWhen(e.at, locale))}</span></${tag}>`
}

// MARK: Sheets

/** The open chat's tasks, for its pill (chat.js); none with Tasks off. */
export const tasksOfChat = (key) => chatTasks(tasksShow() ? tasks.values() : [], key)

// A task on a message (chat.js; docs/phone.md, "Tasks on a message"): what goes is its record as the list has it now.
const cardFor = (x, fresh = false) => ({ task: x.id, name: x.title, text: taskRecord(x, ui.t, { locale: ui.S.locale, fresh }), ...(fresh ? { fresh } : {}) })
/** The record of `a`, a task on a message; of one that left the list, the text it had. `o`: lib.js `taskRecord`'s. */
export const cardRecord = (a, o) => { const x = tasks.get(a.task); return x ? taskRecord(x, ui.t, { locale: ui.S.locale, fresh: a.fresh, ...o }) : cutRecord(a.text, o.max) }
/** A task as a card shows it: its title and state now, else (`known` false) the title and state its record says. */
export function taskCard({ task, name, state = '' }) {
  const x = tasks.get(task), { t, icon } = ui, kind = x && taskShown(x)
  return { known: !!x, title: x?.title || name || t('Task'), word: x ? t(TASK_STATE_NAME[kind]) : state, icon: x ? stateIcon(kind) : icon('list-checks'), tone: x ? STATE[kind][1] : '' }
}

let chatSheet = null, chatDone = false
export function chatTasksSheet(key) {
  chatDone = false
  const takes = chatTakes()
  const fill = (box) => {
    const { t, esc, icon, note } = ui, { open, done } = tasksOfChat(key), gone = done.filter((x) => x.dropped).length
    const over = [done.length > gone && t('%d done', done.length - gone), gone && t('%d dropped', gone)].filter(Boolean).join(' · ')
    const on = tasksOnMessage(key), label = (x) => esc(`${t(on.has(x.id) ? 'On your message' : 'Add to your message')}: ${x.title}`)
    const add = (x) => (takes ? `<button class="icon-btn tk-add" data-act="tk-add" data-task="${esc(x.id)}" aria-pressed="${on.has(x.id)}" aria-label="${label(x)}">${icon(on.has(x.id) ? 'check' : 'plus')}</button>` : '')
    const cards = (rows) => `<div class="tk-cards">${rows.map((x) => `<div class="tk-pickable">${cardHtml(x, true)}${add(x)}</div>`).join('')}</div>`
    set($('.tk-chat', box), (open.length ? cards(open) : note(t('Nothing open.'))) + (done.length
      ? `<button class="ifold" data-act="tk-chat-done" aria-expanded="${chatDone}">${icon(chatDone ? 'caret-down' : 'caret-right')}<span>${esc(over)}</span></button>${chatDone ? cards(done) : ''}` : ''))
  }
  chatSheet = ui.openSheet(ui.t('Tasks of this chat'), (box) => { box.insertAdjacentHTML('beforeend', '<div class="tk-chat"></div>'); fill(box) }, fill, takes ? ui.t('A tap opens a task; + adds it to your message.') : '')
}
export function redrawChatTasks() { if (chatSheet && ui.currentSheet() === chatSheet) chatSheet.refresh() }

function menuSheet(x) {
  const { t, row, group } = ui
  ui.openSheet(x.title, (box) => box.insertAdjacentHTML('beforeend', group([
    row(t('Rename…'), { icon: 'pencil-simple', act: 'tk-rename' }), row(t('Merge with another task…'), { icon: 'flow-arrow', act: 'tk-merge' }),
  ]) + group(row(t('This is not a task…'), { icon: 'trash', act: 'tk-discard', danger: true }))))
}

function stateSheet(x) {
  const { t, row, group } = ui
  ui.openSheet(t('State'), (box) => box.insertAdjacentHTML('beforeend', group(TASK_STATES.map((s) => row(t(TASK_STATE_NAME[s]), { act: 'tk-set', data: { state: s }, checked: s === taskIn(x) && !x.stopped, lead: `<span class="lead ${STATE[s][1]}">${stateIcon(s)}</span>` })))), null, x.title)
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
  const twin = taskTwin(listed(), x), all = mergeTargets(listed(), x).filter((o) => o.id !== twin?.task.id)
  const pick = (o) => row(o.title, { act: 'tk-merge-pick', data: { other: o.id }, sub: [t(TASK_STATE_NAME[taskShown(o)]), o.project === x.project ? '' : o.project].filter(Boolean).join(' · '), lead: `<span class="lead ${STATE[taskShown(o)][1]}">${stateIcon(taskShown(o))}</span>` })
  ui.openSheet(t('Merge with another task'), (box) => box.insertAdjacentHTML('beforeend',
    (twin ? group([pick(twin.task), row(t('Keep apart'), { icon: 'x', act: 'tk-apart' })], { title: t('May be the same') }) : '') +
    group(all.filter((o) => o.project === x.project).map(pick), { title: t('Same project') }) + group(all.filter((o) => o.project !== x.project).map(pick), { title: t('Other projects') }) +
    (listed().length < 2 ? note(t('No other task.')) : '')), null, t('The one you pick joins this task and leaves the list.'))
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
    case 'tk-by': store.set('tasksView', d.by); draw(); scrollTo(0, 0); return true
    case 'tk-hide': {
      const hidden = hiddenNow()
      store.set('tasksHide', hidden.includes(d.kind) ? hidden.filter((k) => k !== d.kind) : [...hidden, d.kind])
      draw(); return true
    }
    case 'tk-clear': store.set('tasksHide', TASKS_HIDDEN); store.set('tasksProjects', []); draw(); return true
    case 'tk-projects': ui.openSheet(t('Projects'), (box) => box.insertAdjacentHTML('beforeend', `<div class="tk-pick">${projectRows()}</div>`), null, t('Pick one or more; the three views show only those.')); return true
    case 'tk-project': {
      const on = store.get('tasksProjects', [])
      store.set('tasksProjects', d.project === undefined ? [] : on.includes(d.project) ? on.filter((p) => p !== d.project) : [...on, d.project])
      draw()
      const list = $('.sheet .tk-pick')
      list.innerHTML = projectRows();
      [...list.querySelectorAll('button')].find((b) => b.dataset.project === d.project)?.focus({ preventScroll: true })
      return true
    }
    case 'tk-fold': store.set('tasksFolds', { ...store.get('tasksFolds', {}), [d.key]: d.shut !== 'true' }); draw(); return true
    case 'tk-older': store.set('tasksFolds', { ...store.get('tasksFolds', {}), [d.key]: d.open !== 'true' }); draw(); return true
    case 'tk-top': scrollTo({ top: 0, behavior: 'smooth' }); $('#tk-news').hidden = true; return true
    case 'tk-old': location.hash = `#old=${d.kind}`; return true
    case 'tk-answer': case 'tk-unsort': {
      const o = T.old, undo = act === 'tk-unsort', task = tasks.get(undo ? o.last.id : d.task)
      if (o.busy || (!undo && !task)) return true
      o.busy = true
      renderOld()
      const r = await ui.act(undo ? 'tasks.unsort' : 'tasks.sort', undo ? { task: o.last.id } : { task: d.task, answer: d.answer })
      if (r.ok) o.last = undo ? null : { id: task.id, title: task.title, answer: d.answer }
      o.busy = false
      if (!r.ok || undo) renderOld() // an answer shows with the task the computer sends back
      return true
    }
    case 'tk-open': {
      const from = chatTakes() ? chatKey() : null
      if (chatKey()) { keepReading(); ui.closeSheet() }
      ui.whenSettled(() => ui.goTask(d.task, from))
      return true
    }
    case 'tk-add': {
      const key = chatKey(), it = tasks.get(d.task)
      if (!key || !it) return true
      if (tasksOnMessage(key).has(it.id)) removeTaskCard(key, it.id); else addTaskCard(key, cardFor(it))
      redrawChatTasks();
      [...document.querySelectorAll('.sheet .tk-add')].find((b) => b.dataset.task === it.id)?.focus({ preventScroll: true })
      return true
    }
    case 'tk-chat-done': chatDone = !chatDone; redrawChatTasks(); return true
    case 'tk-back': leave(); return true
    case 'tk-more': T.history = true; renderTask(); return true
  }
  if (!x) return act.startsWith('tk-')
  switch (act) {
    case 'tk-menu': menuSheet(x); return true
    case 'tk-state': stateSheet(x); return true
    case 'tk-set': ui.closeSheet(); if (d.state !== taskIn(x) || x.stopped) await ui.act('tasks.setState', { task: x.id, state: d.state }); return true
    case 'tk-step': await ui.act('tasks.setStep', { task: x.id, step: +d.step, done: !x.steps[d.step - 1]?.done }); return true
    case 'tk-retry': await ui.act('tasks.retryComment', { task: x.id, comment: d.commentRef }); return true
    case 'tk-new-chat': {
      const r = await ui.act('chat.create', { workspaceId: x.newChat })
      if (!r.ok) return true
      addTaskCard(r.result.key, cardFor(x, true))
      ui.openChat(r.result.key, {})
      return true
    }
    case 'tk-rename': renameSheet(x); return true
    case 'tk-merge': mergeSheet(x); return true
    case 'tk-merge-pick': {
      const o = tasks.get(d.other)
      if (o) confirmSheet(t('Merge the two?'), t('“%@” joins “%@”: its steps, chats, links and history move there, and it leaves the list. This can\'t be undone.', o.title, x.title), t('Merge'), 'tk-merge-yes', ` data-other="${esc(o.id)}"`)
      return true
    }
    case 'tk-merge-yes': ui.closeSheet(); await ui.act('tasks.merge', { task: x.id, other: d.other }); return true
    case 'tk-apart': ui.closeSheet(); { const twin = taskTwin(listed(), x); if (twin) await ui.act('tasks.keepApart', { task: twin.on }) } return true
    case 'tk-discard': confirmSheet(t('Not a task?'), t('It leaves the list on every phone and does not come back when the chat goes on. This can\'t be undone.'), t('Not a task'), 'tk-discard-yes', '', true); return true
    case 'tk-discard-yes':
      ui.closeSheet()
      if ((await ui.act('tasks.discard', { task: x.id })).ok) ui.whenSettled(leave)
      return true
    case 'tk-resume': {
      const from = T.from, key = from?.key ?? resumeChat(x)?.cardId
      if (!key) return true // it left the board meanwhile
      if (!addTaskCard(key, cardFor(x))) return true
      if (from?.under) history.back(); else if (from) ui.goChat(key, true); else ui.openChat(key, {})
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
