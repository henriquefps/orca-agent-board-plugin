// Notifications silenced (docs/phone.md, "Silencing"): the computer's, for every phone it notifies. The engine sends a
// `silence` line (`end`: ms, 0 with no end in sight, null when nothing is silenced; `periods`) and takes `silence.*`
// (`Silence.swift`). Here: the notice at the top of every tab, its sheet, and the top of Settings › Notifications.

let ui = null
let state = { end: null, periods: [] }
/** Settings › Notifications' part, while that screen is there. */
let box = null

/** `ui`: the page's `S`, `t`, `esc`, `icon`, `act`, `row`, `group`, `note`, the sheets, `goSettings`, and `offline`. */
export function initSilence(u) { ui = u }

export function silenceLine({ end, periods }) {
  state = { end, periods }
  if (box?.isConnected) draw()
}

/** Whether nothing notifies now; without a connection, until the end the computer last said. */
const silenced = () => state.end != null && (!ui.offline() || !state.end || state.end > Date.now())

/** 24 hours or am/pm: the phone's own. */
const phoneCycle = () => new Intl.DateTimeFormat(undefined, { hour: 'numeric' }).resolvedOptions().hourCycle
export function clock(date, locale, hourCycle = phoneCycle()) {
  return new Intl.DateTimeFormat(locale, { hour: hourCycle === 'h23' ? '2-digit' : 'numeric', minute: '2-digit', hourCycle }).format(date)
}

/** The hour it ends, with its day when that is not today, and its date when that is a week away. */
export function endLabel(end, now, locale, hourCycle) {
  const d = new Date(end), time = clock(d, locale, hourCycle)
  if (d.toDateString() === new Date(now).toDateString()) return time
  const day = new Intl.DateTimeFormat(locale, end - now < 6 * 86400000 ? { weekday: 'long' } : { weekday: 'short', day: 'numeric', month: 'short' }).format(d)
  return `${day}, ${time}`
}

/** "Notifications are silenced until 15:30", or '' when nothing is. */
export function silenceText() {
  if (!silenced()) return ''
  return state.end ? ui.t('Notifications are silenced until %@', endLabel(state.end, Date.now(), ui.S.locale)) : ui.t('Notifications are silenced')
}

/** The notice, first on every tab. */
export function silenceBanner() {
  const text = silenceText()
  return text && `<button class="banner notice silence" data-act="silence-open">${ui.icon('bell-simple-slash')}<span class="grow">${ui.esc(text)}</span>${ui.icon('caret-right', 'mark')}</button>`
}

const stopRow = () => ui.row(ui.t('Turn back on now'), { icon: 'bell-simple', act: 'silence-stop', link: true })

function openNotice() {
  const fill = (el) => {
    if (!silenced()) return ui.closeSheet() // over, or turned back on from another phone
    el.querySelector('h2').textContent = silenceText()
  }
  ui.openSheet(silenceText(), (el) => el.insertAdjacentHTML('beforeend', ui.group([stopRow(), ui.row(ui.t('Notification settings'), { icon: 'gear', act: 'silence-settings' })],
    { note: ui.t('Silencing is the computer\'s: it holds for every phone it notifies.') })), fill)
}

// MARK: Settings › Notifications

export function silenceScreen(body) {
  box = document.createElement('div')
  body.append(box)
  draw()
}

const minutes = (hhmm) => { const [h, m] = hhmm.split(':').map(Number); return h * 60 + m }
const clockOf = (min) => clock(new Date(2000, 0, 1, Math.floor(min / 60), min % 60), ui.S.locale)
const zone = () => Intl.DateTimeFormat().resolvedOptions().timeZone
/** Sunday is 0; 2 January 2000 was one. */
const dayName = (d, weekday) => new Intl.DateTimeFormat(ui.S.locale, { weekday }).format(new Date(2000, 0, 2 + d))

function draw() {
  const { t, esc, icon, row, group } = ui
  const on = silenced()
  const hours = `<div class="opt stack"><span class="label" id="sil-for">${esc(t('Silence for'))}</span><div class="seg" role="group" aria-labelledby="sil-for">${
    [1, 2, 4, 8].map((h) => `<button data-act="silence-for" data-hours="${h}">${esc(t(h === 1 ? '%d hour' : '%d hours', h))}</button>`).join('')}</div></div>`
  const until = `<div class="opt sil-until"><label for="sil-until" class="grow">${esc(t('Until'))}</label><input id="sil-until" type="time"><button class="btn" data-act="silence-until">${esc(t('Silence'))}</button></div>`
  const periods = state.periods.map((p) => {
    const span = `${clockOf(p.from)} – ${clockOf(p.to)}`
    const days = p.days.length === 7 ? t('Every day') : p.days.map((d) => dayName(d, 'short')).join(', ')
    return `<div class="opt sil-period"><button role="switch" aria-checked="${p.on}" data-act="silence-period" data-period="${esc(p.id)}"><span class="grow"><span class="label">${esc(span)}</span><span class="sub">${esc([days, p.zone === zone() ? '' : p.zone].filter(Boolean).join(' · '))}</span></span><span class="switch" aria-hidden="true"></span></button>
      <button class="icon-btn" data-act="silence-delete" data-period="${esc(p.id)}" aria-label="${esc(t('Delete %@', span))}">${icon('trash')}</button></div>`
  })
  box.innerHTML = group(on ? [`<div class="opt has-icon" role="status">${icon('bell-simple-slash', 'lead')}<span class="grow sil-now">${esc(silenceText())}</span></div>`, stopRow()] : [hours, until],
    { title: t('Silence'), note: t('Silencing is the computer\'s: it holds for every phone it notifies.') }) +
    group([...periods, row(t('Add a period'), { icon: 'plus', act: 'silence-add', link: true })], { title: t('Periods of silence') })
}

function addSheet() {
  const { t, esc, note } = ui
  const time = (id, label, value) => `<div class="field"><label for="${id}">${esc(t(label))}</label><input id="${id}" type="time" value="${value}"></div>`
  ui.openSheet(t('Period of silence'), (el) => el.insertAdjacentHTML('beforeend',
    `<div class="list sil-hours">${time('sil-from', 'Starts at', '23:00')}${time('sil-to', 'Ends at', '08:00')}</div>
    <div class="eyebrow" id="sil-days">${esc(t('Days it starts on'))}</div><div class="sil-days" role="group" aria-labelledby="sil-days">${
      [0, 1, 2, 3, 4, 5, 6].map((d) => `<button aria-pressed="true" data-act="silence-day" data-day="${d}" aria-label="${esc(dayName(d, 'long'))}">${esc(dayName(d, 'narrow'))}</button>`).join('')}</div>` +
    note(t('When it ends at or before the hour it starts, it ends on the next day.')) +
    `<div class="acts"><button class="btn" data-act="sheet-cancel">${esc(t('Cancel'))}</button><button class="btn primary" data-act="silence-save">${esc(t('Save'))}</button></div>`))
}

/** The taps (`silence-…`). */
export async function silenceAct(what, d, el) {
  const { act, closeSheet } = ui, sheet = el.closest('.sheet')
  switch (what) {
    case 'silence-open': return openNotice()
    case 'silence-settings': closeSheet(); return ui.whenSettled(() => ui.goSettings('notifications'))
    case 'silence-stop': if (sheet) closeSheet(); return act('silence.stop')
    case 'silence-for': return act('silence.start', { minutes: d.hours * 60 })
    case 'silence-until': {
      const v = box.querySelector('#sil-until').value, at = new Date()
      if (v) { at.setHours(0, minutes(v), 0, 0); if (at <= Date.now()) at.setDate(at.getDate() + 1) }
      return act('silence.start', { until: v ? at.getTime() : null })
    }
    case 'silence-period': return act('silence.setPeriod', { period: d.period, on: el.getAttribute('aria-checked') !== 'true' })
    case 'silence-delete': return act('silence.deletePeriod', { period: d.period })
    case 'silence-add': return addSheet()
    case 'silence-day': return el.setAttribute('aria-pressed', el.getAttribute('aria-pressed') !== 'true')
    case 'silence-save': {
      const of = (id) => { const v = sheet.querySelector(id).value; return v ? minutes(v) : null }
      const days = [...sheet.querySelectorAll('[data-day][aria-pressed="true"]')].map((b) => +b.dataset.day)
      if ((await act('silence.addPeriod', { from: of('#sil-from'), to: of('#sil-to'), days, zone: zone() })).ok) closeSheet()
    }
  }
}
