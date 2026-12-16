// Settings on the phone (docs/phone.md, "Settings"): full-screen pages, never a sheet. `#settings` is the list
// (grouped rows: icon, label, current value, chevron), `#settings/<screen>` each screen (a top bar with back and the
// title, one sentence saying what it covers, its controls in groups). app.js routes the hash here; Back goes
// screen → list → board, and the list comes back where it was scrolled. Everything saves on change.
import { parseHostId } from './lib.js'
import { pushIsOn, pushScreen } from './push.js'
import { inboxAI, inboxBranches } from './inbox.js'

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
  inbox: { group: 'Board', icon: 'tray', title: 'Inbox', lead: 'Which conversations the Inbox tab gathers, and whether AI reads them.' },
  machines: { group: 'Devices and apps', icon: 'desktop', title: 'Machines', lead: 'The computers this board reads, and how each one is doing now.' },
  'orca-mobile': { group: 'Devices and apps', icon: 'device-mobile', title: 'Orca mobile ids', lead: 'Lets Open in Orca mobile land on the right computer and workspace.' },
  about: { group: 'Help', icon: 'info', title: 'About', lead: 'What runs this board, and in which language.' },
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
    case 'inbox': return inboxBranches() ? t('All branches') : t('Main only')
    case 'machines': return hosts.length ? t(hosts.length === 1 ? '%d machine' : '%d machines', hosts.length) : t('None')
    case 'orca-mobile': {
      const ids = ui.hostIds()
      return hosts.length ? t('%d of %d', hosts.filter((h) => ids[h.label]).length, hosts.length) : t('None')
    }
    case 'about': return ui.S.engine || ''
  }
  return ''
}

/** Inbox › AI analysis: the computer's switch (every phone), the keys it lacks, today's counts (never any text). */
function aiGroup() {
  const { t, row, group } = ui
  const ai = inboxAI()
  if (!ai) return ''
  const none = ai.missing.length === 2
  return group(row(t('AI analysis'), { on: ai.on && !none, act: 'inbox-ai', disabled: none,
    sub: t('Sorts each new turn end into a decision, plan, question, blocked or finished, and summarizes long messages with the replies the agent offered. Off, nothing is sent to the models.') }),
  { note: [ai.missing.length ? t('Missing on the computer: %@', ai.missing.join(', ')) : '',
    t('Today: analysed %d · failed calls %d', ai.analysed, ai.failed)] })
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
  view.addEventListener('change', (e) => {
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
    if (screen !== id) { screen = id; drawScreen(); $('.set-scroll', scr).scrollTop = 0 }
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
  else if (screen === 'machines' || screen === 'about' || screen === 'inbox') drawScreen()
}

/** Redraws after a change made here (theme, text size, tap). */
export function redrawSettings() { if (settingsOpen()) { if (screen) drawScreen(); else drawList() } }

function drawList() {
  const { t, row, group } = ui
  const groups = new Map()
  for (const [id, s] of Object.entries(SCREENS)) {
    if (!groups.has(s.group)) groups.set(s.group, [])
    groups.get(s.group).push(row(t(s.title), { icon: s.icon, to: id, value: valueOf(id), valueKey: id }))
    if (id === 'orca-mobile' && ui.canInstall()) groups.get(s.group).push(row(t('Install app'), { icon: 'download-simple', act: 'install', link: true }))
  }
  const body = $('[data-pane="list"] .set-body', view)
  const top = $('[data-pane="list"] .set-scroll', view).scrollTop
  // Last, alone: what the phone keeps (saved.js) and the destructive row that removes it, after a confirmation.
  body.innerHTML = [...groups].map(([title, rows]) => `<section aria-label="${ui.esc(t(title))}">${group(rows, { title: t(title) })}</section>`).join('') +
    `<section aria-label="${ui.esc(t('Saved data'))}">${group(row(t('Clear saved data'), { icon: 'trash', act: 'clear-saved', danger: true }), { title: t('Saved data'),
      note: t('This phone keeps the last board, the recent chats as text and your drafts, so the app opens at once and reads without a connection. Settings and notifications are not touched.') })}</section>`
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
  const lead = `<p class="intro">${esc(t(s.lead))}</p>`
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
    case 'notifications': body.innerHTML = lead; pushScreen(body, ui); break
    case 'card-tap': {
      const v = store.get('tapOpens', 'chat')
      body.innerHTML = lead + group([
        row(t('Orca Agents chat'), { act: 'tap-opens', data: { v: 'chat' }, checked: v === 'chat', sub: t('Structured chats open here; terminal agents open in Orca mobile.') }),
        row(t('Orca mobile'), { act: 'tap-opens', data: { v: 'orca' }, checked: v === 'orca', sub: t('Every card opens its workspace in Orca mobile.') }),
      ], { note: t('A card\'s ⋯ menu always offers both.') })
      break
    }
    case 'inbox':
      body.innerHTML = lead + group(row(t('All branches'), { on: inboxBranches(), act: 'inbox-branches',
        sub: t('Adds the conversations of every workspace. Off, only those on main: main checkouts, the floating workspace and the bots.') }),
      { note: t('The computer keeps the inbox, so this applies to every phone. A conversation shows once it ends a turn.') }) + aiGroup()
      break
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
    case 'about': {
      const loc = ui.S.locale || 'en'
      let lang = loc
      try { lang = new Intl.DisplayNames([loc], { type: 'language' }).of(loc) || loc } catch { /* the code itself */ }
      body.innerHTML = lead + group([
        row(t('Version'), { value: ui.S.engine || '—' }),
        row(t('Engine protocol'), { value: ui.S.protocol != null ? String(ui.S.protocol) : '—' }),
        row(t('Computer\'s language'), { value: lang }),
      ], { note: t('The board, its words and its data come from the engine on the computer; this app shows them. Its language follows the computer\'s.') })
      break
    }
  }
}
