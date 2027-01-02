// The PWA's pure parts, tested by lib.test.mjs (node --test web).

/** A string from the shared table (English keys) with `%@`, `%d`, `%1$@` and `%%` filled in. */
export function format(template, args) {
  let i = 0
  return template.replace(/%(?:(\d)\$)?([@d%])/g, (m, pos, f) => f === '%' ? '%' : String(args[pos ? +pos - 1 : i++] ?? ''))
}

/** A host id from what the person pasted: the id itself or any `orca://h/<id>/…` link; null when it is neither. */
export function parseHostId(text) {
  const s = String(text || '').trim()
  const m = s.match(/^orca:\/\/h\/([^/?#]+)/i)
  let id = s
  if (m) { try { id = decodeURIComponent(m[1]) } catch { return null } }
  return /^[A-Za-z0-9._-]{1,128}$/.test(id) ? id : null
}

/** Orca mobile's session route (`app/h/[hostId]/session/[worktreeId]`) for a card's or workspace's `mobile`, with
 *  the chat's pane key when there is one. Without the machine's host id, a bot's home opens with `orca://bot/<id>`
 *  (Orca mobile finds the bot's computer itself); anything else gives null. */
export function orcaUrl(m, ids, now = Date.now()) {
  const id = m && ids[m.machine]
  if (!id && m?.botId) return `orca://bot/${encodeURIComponent(m.botId)}`
  if (!id || !m.worktreeId) return null
  const q = new URLSearchParams({ openIntent: '1', standalone: '1' })
  if (m.paneKey) { q.set('paneKey', m.paneKey); q.set('paneIntent', `${now.toString(36)}-1`) }
  return `orca://h/${encodeURIComponent(id)}/session/${encodeURIComponent(m.worktreeId)}?${q}`
}

// shortcut: a Runs task has no `mobile`; its workspace id is `<machine>|<Orca worktree id>`. Add `mobile` to tasks if
// a machine label ever holds "|".
export function mobileOfWorkspace(id) {
  const i = id ? id.indexOf('|') : -1
  return i > 0 ? { machine: id.slice(0, i), worktreeId: id.slice(i + 1) } : null
}

// Bottom sheets that close by dragging down (sheet.js). The pure decisions, from the design kit's gesture rules.
export const SHEET_DISMISS = 0.4      // fraction of the sheet's height that dismisses
export const SHEET_FLICK = 0.5        // px/ms: a downward flick faster than this dismisses...
export const SHEET_MIN_FLICK = 12     // ...once it has moved this far (px)
export const SHEET_ELASTIC = 0.2      // fraction of the finger's movement above the resting position

/** Where the sheet sits for a finger that moved `delta` px down (negative: up): 1:1 down, rubber band up. */
export const sheetOffset = (delta) => (delta < 0 ? delta * SHEET_ELASTIC : delta)

/** How far the sheet has gone (0 to 1), which also fades the backdrop. */
export const sheetProgress = (offset, height) => (height > 0 ? Math.min(1, Math.max(0, offset) / height) : 0)

/** On release: 'dismiss' by distance (about 40% of the height) or a fast downward flick, else 'snap'. offset in px,
 *  velocity in px/ms (positive is down). */
export function sheetRelease({ offset, velocity, height }) {
  if (offset <= 0) return 'snap'
  if (offset >= height * SHEET_DISMISS) return 'dismiss'
  return velocity >= SHEET_FLICK && offset >= SHEET_MIN_FLICK ? 'dismiss' : 'snap'
}

/** Velocity (px/ms) from the samples [{ p, t }] of the last `windowMs`: a finger that rested before lifting is no flick. */
export function releaseVelocity(samples, windowMs = 100) {
  if (!samples.length) return 0
  const now = samples[samples.length - 1].t
  const recent = samples.filter((s) => now - s.t <= windowMs)
  if (recent.length < 2) return 0
  const dt = recent[recent.length - 1].t - recent[0].t
  return dt > 0 ? (recent[recent.length - 1].p - recent[0].p) / dt : 0
}

// The toast under the header (toast.js): a swipe up (the way it came in) or sideways dismisses it. The sheets' rules,
// mirrored for something that hangs from the top.
export const TOAST_MIN_DISTANCE = 48  // px: the toast is short, so 40% of its height alone would be a twitch
export const TOAST_SLOP = 6           // px before a touch becomes a drag

/** The drag's axis once the finger has moved past the slop: 'x', 'y', or null (still a tap). */
export function toastAxis({ dx, dy }) {
  if (Math.abs(dx) < TOAST_SLOP && Math.abs(dy) < TOAST_SLOP) return null
  return Math.abs(dx) > Math.abs(dy) ? 'x' : 'y'
}

/** Where the toast sits for a finger that moved `delta` px on `axis`: 1:1 up and sideways, rubber band down. */
export const toastOffset = (axis, delta) => (axis === 'y' && delta > 0 ? delta * SHEET_ELASTIC : delta)

/** On release: 'dismiss' by distance or a fast flick, up or sideways (never down), else 'snap'. offset and velocity
 *  are signed (px, px/ms) on the drag's axis; size is the toast's size on that axis. */
export function toastRelease({ axis, offset, velocity, size }) {
  if ((axis !== 'x' && axis !== 'y') || (axis === 'y' && offset >= 0)) return 'snap'
  const sign = axis === 'y' ? -1 : Math.sign(offset) || 1
  const o = offset * sign, v = velocity * sign
  if (o >= Math.max(TOAST_MIN_DISTANCE, size * SHEET_DISMISS)) return 'dismiss'
  return v >= SHEET_FLICK && o >= SHEET_MIN_FLICK ? 'dismiss' : 'snap'
}

/** Whether the floating tabs are hidden (hfps kit, "It hides while reading"): after `slop` px down the list, back after as
 *  many up. `delta` is the scroll, positive down; `travel` the way since the last turn. At an end of the list they show. */
export function navHiding({ hidden, travel }, delta, atEnd, slop = 16) {
  if (atEnd) return { hidden: false, travel: 0 }
  const way = Math.max(-slop, Math.min(slop, travel * delta < 0 ? delta : travel + delta))
  return { hidden: way === slop || (way > -slop && hidden), travel: way }
}

/** The machines part of a project row: the name for one machine, a count for several, nothing for none. */
export function machinesLabel(hosts, countText) {
  const h = hosts || []
  return h.length > 1 ? countText(h.length) : h[0] || ''
}

/** Counts shown as small tokens: 1 to 99 as is, more as "99+". */
export const shortCount = (n) => (n > 99 ? '99+' : String(n))

// MARK: The chat (docs/phone.md, "The chat")

const ESC = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }
export const escapeHtml = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ESC[c])

/** One of Orca's mascots on its tile, its light rim under it on a dark one. An SVG: the page's CSP allows no inline style for the colour. */
export const mascotHtml = ({ mascot, tile, rim }, cls) => {
  const image = (name) => `<image href="/mascots/${escapeHtml(name)}.webp" width="256" height="256"/>`
  return `<svg class="${cls}" viewBox="0 0 256 256" aria-hidden="true"><rect width="256" height="256" fill="${escapeHtml(tile)}"/>${rim ? image(`${mascot}-rim`) : ''}${image(mascot)}</svg>`
}

/** A link the chat may open: http(s) and mailto only, never `javascript:`, `data:` or a relative path. */
export function safeHref(url) {
  const u = String(url || '').trim()
  return /^(https?:\/\/|mailto:)[^\s<>"']+$/i.test(u) ? u : null
}

/** Inline Markdown on one escaped-later piece of text: code spans, links, bold, italic, strikethrough, bare URLs, and
 *  the file paths `o.files` knows (each path seen goes to `o.found`). What is already HTML (code, links, chips) is held
 *  under a mark until the emphasis has run over the whole text, which may open before one and close after it. */
export function inline(src, o) {
  const held = [], hold = (html) => `\uE000${held.push(html) - 1}\uE001`, text = String(src).replace(/[\uE000\uE001]/g, '')
  let out = '', last = 0
  // Code spans first: their text is shown as written. A picked bot's name may hold a backtick, which opens none.
  for (const m of text.matchAll(CODE_OR_BOT)) {
    if (m[6] == null) continue
    out += spans(text.slice(last, m.index), hold, o)
    last = m.index + m[0].length
    const code = m[6].replace(/^ (.*) $/, '$1')
    const p = codePath(code)
    if (p) o?.found?.add(p)
    const f = p && o?.files?.get(p)
    out += hold(f ? fileLink(f, p, `<code>${escapeHtml(code)}</code>`) : `<code>${escapeHtml(code)}</code>`)
  }
  return emphasis(escapeHtml(emoji(out + spans(text.slice(last), hold, o)))).replace(/\uE000(\d+)\uE001/g, (_, i) => held[+i])
}

// MARK: Attachments in a sent message (docs/phone.md, "Attachment chips"). Orca writes each attached file into the
// message as an `@path` token, `@"path with spaces"` when quoted; the rules for what counts as one are Orca mobile's.

const ATTACH_TOKEN = /@"(?:\\"|[^"])*"|@'[^']*'|@[^\s]+/g
/** An absolute path (POSIX, drive letter or UNC) with an extension, or any file in Orca's attachment store. */
const ATTACH_PATH = /^(?:\/|[A-Za-z]:[\\/]|\\\\)(?:.*[\\/]agent-session-attachments[\\/][0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}[\\/][^\\/]+$|.*\.[A-Za-z0-9]{1,10}$)/i

/** An unquoted `@/components/…` is an import path the person typed, not a file (Orca's list of folder names). */
const MODULE_ALIAS = /^@\/(?:components|hooks|lib|utils|types|styles|assets|features|stores?|layouts|constants|contexts|helpers|pages|services)(?![\w-])/

/** The text with code (fenced blocks and inline spans) blanked to spaces, so an `@alias` in code is never a token. */
function blankCode(text) {
  let t = text.replace(/^[ ]{0,3}(`{3,}|~{3,})[^\n]*\n[\s\S]*?(?:^[ ]{0,3}\1[`~]*[ \t]*$|(?![\s\S]))/gm, (m) => m.replace(/[^\n]/g, ' '))
  if (t.includes('`')) {
    t = t.replace(/(`+)(?!`)[\s\S]*?(?<!`)\1(?!`)/g, (m) => m.replace(/[^\n]/g, ' '))
  }
  return t
}

/** A sent message split into its prose and the files it attaches: `{text, attachments: [{path, name}]}`. Prose has the
 *  tokens dropped and the space they leave tidied; a message of tokens only has empty text. Anything else with an `@`
 *  (a handle, an e-mail, a relative path, a path in code) stays in the text. `pasted` names Orca's pasted-text files.
 *  With `images` photos on the message, the `[Image #N]` marks Orca wrote for them go too: the photos show already. */
export function splitAttachments(text, pasted = 'Pasted text', images = 0) {
  const src = String(text ?? '')
  if (!src.includes('@') && !(images && src.includes('[Image #'))) return { text: src, attachments: [] }
  const prose = blankCode(src)
  const spans = []
  for (const m of prose.matchAll(ATTACH_TOKEN)) {
    const token = m[0]
    if (token.length > 8192) continue
    const path = token[1] === '"' ? token.slice(2, -1).replace(/\\"/g, '"') : token[1] === "'" ? token.slice(2, -1) : token.slice(1)
    if (ATTACH_PATH.test(path) && !(MODULE_ALIAS.test(token) && !path.includes('/agent-session-attachments/'))) spans.push({ start: m.index, end: m.index + token.length, path })
  }
  if (images) {
    for (const m of prose.matchAll(/\[Image #(\d+)\]/g)) {
      if (+m[1] >= 1 && +m[1] <= images && !spans.some((s) => m.index >= s.start && m.index < s.end)) spans.push({ start: m.index, end: m.index + m[0].length })
    }
    spans.sort((a, b) => a.start - b.start)
  }
  if (!spans.length) return { text: src, attachments: [] }
  let out = '', pos = 0, line = 0, dropped = false
  const touched = new Set()
  const lines = (s) => s.split('\n').length - 1
  for (const sp of spans) {
    const chunk = src.slice(pos, sp.start)
    out += dropped && (out === '' || /[ \t\n]$/.test(out)) ? chunk.replace(/^[ \t]+/, '') : chunk
    line += lines(chunk)
    touched.add(line)
    dropped = true
    pos = sp.end
  }
  const rest = src.slice(pos)
  out += dropped && (out === '' || /[ \t\n]$/.test(out)) ? rest.replace(/^[ \t]+/, '') : rest
  const display = out.split('\n').flatMap((l, i) => {
    if (!touched.has(i)) return [l]
    const tidy = l.replace(/\r$/, '').trim()
    return tidy ? [tidy] : []
  }).join('\n').replace(/^(?:[ \t]*\r?\n)+|(?:\r?\n[ \t]*)+$/g, '')
  const seen = new Set()
  const attachments = []
  for (const { path } of spans) {
    if (!path || seen.has(path)) continue
    seen.add(path)
    const name = path.split(/[\\/]/).at(-1) || path
    attachments.push({ path, name: /^orca-paste-.*\.txt$/.test(name) ? pasted : name })
  }
  return { text: display, attachments }
}

// MARK: File paths an agent cites (docs/phone.md, "Files in the chat")

const SEG = String.raw`[\p{L}\p{N}_.@+%~=#$-]+`
const EXT = String.raw`\.[A-Za-z0-9]{0,9}[A-Za-z][A-Za-z0-9]{0,9}`
/** `:12`, `:12:3` or a range, `:12-20`; the date in `app.log:2026-12-29` is no range. */
const LINE = String.raw`(?::\d+(?::\d+)?(?:-\d+(?::\d+)?(?![\p{L}\p{N}_\\/-]|:\d|\.[\p{L}\p{N}_]))?)?`
/** A path in plain text: absolute (two parts at least), `~/…`, a Windows drive, or relative with a folder and an
 *  extension; never inside a URL or a longer word. */
const TEXT_PATH = new RegExp(String.raw`(?<![\p{L}\p{N}_./\\:~@-])((?:(?:~|[A-Za-z]:)[\\/]${SEG}(?:[\\/]${SEG})*|/${SEG}(?:/${SEG})+|(?:\.{1,2}/)?${SEG}(?:/${SEG})*/${SEG}${EXT}))(${LINE})`, 'gu')
/** A whole code span that is a path: as above, spaces allowed in absolute ones, or a bare file name with an extension. */
const CODE_PATH = new RegExp(String.raw`^(?:(?:~|[A-Za-z]:)[\\/][^\n\0]*|/[^\n\0]*[^/\s]|(?:\.{1,2}/)?(?:${SEG}/)*${SEG}${EXT})${LINE}$`, 'u')
const PAREN_PLACE = new RegExp(`^(.*${EXT})\\(\\d+(?:, ?\\d+)?\\)$`)
/** The clock in a name like `2026-12-28T10:30:00-0500` is no line. */
const LINE_SUFFIX = /(?<!\d{4}-\d\d-\d\d[Tt_ ]\d\d(?::\d\d)?):\d+(?::\d+)?(?:-\d+(?::\d+)?)?$/
const HAS_EXT = new RegExp(`${EXT}$`)

/** The path a code span names (without a `:line:column` suffix), or null. */
export function codePath(code) {
  // `src/app.ts(12,5)`, as tsc and MSBuild write a place; a bare `log(1)` is a call.
  const c = String(code ?? '').trim().replace(PAREN_PLACE, '$1')
  if (!c || c.length > 1024 || c.includes('://') || /^[-$>#|]/.test(c) || !CODE_PATH.test(c)) return null
  const p = c.replace(LINE_SUFFIX, '')
  return p.startsWith('/') && !p.slice(1).includes('/') && !HAS_EXT.test(p) ? null : p
}

/** The paths in a message (inline code and plain text, not fenced blocks or links' URLs), each once, in order. */
export function filePaths(text) {
  const found = new Set()
  markdown(text, { found })
  return [...found]
}

const fileLink = (f, path, inner) =>
  `<button type="button" class="flink" data-c="file" data-t="${escapeHtml(f.token)}" data-path="${escapeHtml(path)}">${inner}</button>`

/** What a Codex reply's file citation (`:codex-file-citation{path="…" purpose="source"}`) names, by Orca's rules: a file's
 *  absolute `path` or a page's `href`, and its `label`; null for one that says anything else, which stays as written. */
function citation(attrs) {
  const a = {}
  const rest = attrs.replace(/(?:^|[ \t])[ \t]*([a-z_][a-z0-9_]*)[ \t]*=[ \t]*"((?:\\"|\\(?!")|[^"\\])*)"/g, (_, k, v) => { if (k in a) return '!'; a[k] = v.replace(/\\"/g, '"'); return '' })
  const { path } = a
  if (rest.trim() || !path || 'mode' in a || !['source', 'output'].includes(a.purpose) || /^[\\/]{2}|\p{Cc}/u.test(path)) return null
  if (/^https?:/i.test(path)) {
    const url = safeHref(path) && URL.canParse(path) ? new URL(path) : null
    return url && !url.username && !url.password ? { href: url.href, label: url.host } : null
  }
  const label = path[0] === '/' ? path.split('/').at(-1) : /^[A-Za-z]:[\\/]/.test(path) ? path.split(/[\\/]/).at(-1) : ''
  return label ? { path, label } : null
}

// How an agent tags a person, a channel or a group in a chat app (Slack, Teams, Discord, Lark, a plugin's): `<@U123>`, `<@U123|Ana>`.
const APP_TAG = /<(?:@([^<>|`\\\s]+)|#[CG][A-Z0-9]+|!(here|channel|everyone)|!subteam\^[A-Z0-9]+)(?:\|([^<>|`\\]*))?>/g
const APP_PERSON = /^(?:[UW][A-Z0-9]+|ou_\w+|\d{17,19})$/

/** The people who wrote in a chat through a chat app, name by the id they are tagged with ('' when it has none): the host's list, then
 *  the messages here. Empty for any other chat, where such a tag is ordinary text. */
export function chatPeople(chat) {
  const people = new Map((chat.askers || []).map((p) => [p.id, p.name || '']))
  for (const { asker: p } of chat.items.values()) if (p && (p.name || !people.has(p.id))) people.set(p.id, p.name || '')
  return people
}

/** A chat app's tags in `text` as names, each through `hold`: `@Ana`, `#general`, `@user` when nobody said the name. */
const appTags = (text, hold, people) => text.replace(APP_TAG, (raw, id, all, label) => {
  const name = label?.trim() || (id && people.get(id))
  if (id && !name && !people.has(id) && !APP_PERSON.test(id)) return raw
  const mark = raw[1] === '#' ? '#' : '@'
  return hold(mentionChip(mark + (all || name?.replace(/^[@#]/, '') || (id ? 'user' : mark === '#' ? 'channel' : 'group'))))
})

/** The text with its links, mentions and known file paths held (`hold`) as HTML. */
function spans(text, hold, o) {
  if (o?.people?.size) text = appTags(text, hold, o.people)
  // Links before escaping (their URL is checked), everything else escaped. `www.` hosts and emails link without a scheme;
  // `icon@2x.png`, `git@host:path` and part of a longer name don't. A bot's or an agent's mention is a chip.
  const re = /!?\[([^\]\n]*)\]\(\s*<?([^)\s>]*)>?(?:\s+"[^"]*")?\s*\)|(https?:\/\/[^\s<>()]+[^\s<>().,;:!?'"]|(?<![\w.@/\\:-])www\.[\w-]+\.[^\s<>()]*[^\s<>().,;:!?'"]|(?<![\p{L}\p{N}.+/\\&=$@_-])[\w.+-]+@(?![\d.]+x\.(?:png|jpe?g|webp|gif)\b)(?:[\w-]+\.)+[a-z]{2,63}(?![\p{L}\p{N}@/\\_-]|\.[\p{L}\p{N}]|:\S))|:codex-file-citation\{((?:[^"}\r\n]|"(?:\\"|\\(?!")|[^"\\\r\n])*")*)\}/giu
  let out = '', last = 0, m
  while ((m = re.exec(text))) {
    out += paths(text.slice(last, m.index), hold, o)
    if (m[4] != null) {
      last = re.lastIndex
      const c = citation(m[4]), f = c?.path && o?.files?.get(c.path)
      if (c?.path) o?.found?.add(c.path)
      out += hold(c?.href ? `<a href="${escapeHtml(c.href)}" target="_blank" rel="noopener noreferrer">${escapeHtml(c.label)}</a>`
        : f ? fileLink(f, c.path, escapeHtml(c.label)) : escapeHtml(c ? c.label : m[0]))
      continue
    }
    const bot = !m[3] && m[1].startsWith('Bot: ') && /^bot(?:-chat)?:/.test(m[2])
    if (bot) { out += paths(m[0], hold, o); last = re.lastIndex; continue } // paths() draws its chip
    const label = m[3] ?? m[1], href = safeHref(m[3] == null ? m[2] : /^https?:/i.test(m[3]) ? m[3] : /^www\./i.test(m[3]) ? `https://${m[3]}` : `mailto:${m[3]}`)
    const shown = emphasis(escapeHtml(m[0].startsWith('!') && label === '' ? (m[2] || '') : m[3] == null ? emoji(label) : label))
    out += hold(href ? `<a href="${escapeHtml(href)}" target="_blank" rel="noopener noreferrer">${shown}</a>` : shown)
    last = re.lastIndex
  }
  return out + paths(text.slice(last), hold, o)
}

/** The text with its mentions and the known paths in it held as chips and links, so an underscore in a path never turns
 *  into italics. */
function paths(text, hold, o) {
  if (o?.command && text.startsWith(o.command)) {
    const c = o.command
    o.command = null // the message's first words only
    return hold(mentionChip(c)) + paths(text.slice(c.length), hold, o)
  }
  return text.replace(BOT_TOKEN, (m, name, bot, chatBot, chat) => hold(mentionChip(botLabel(name.replace(/\\(.)/g, '$1'), chat, chat && o?.chatTitle?.(chat)))))
    .replace(SESSION_TOKEN, (m, name, ref) => hold(mentionChip(`@${name}`, ref))).replace(TEXT_PATH, (m, p, line) => {
    const path = p.replace(/\.+$/, '') // a sentence's full stop is not the path's
    if (!/^(?:~|[A-Za-z]:)?[\\/]/.test(path) && !HAS_EXT.test(path)) return m
    o?.found?.add(path)
    const f = o?.files?.get(path)
    if (!f) return m
    return hold(fileLink(f, path, escapeHtml(path + line))) + p.slice(path.length)
  })
}

// shortcut: the shortcodes agents and chat apps write most, not all of GitHub's; any other stays as written, add it here.
const EMOJI = new Map(Object.entries({
  '+1': '👍', thumbsup: '👍', '-1': '👎', thumbsdown: '👎', ok_hand: '👌', wave: '👋', clap: '👏', pray: '🙏', muscle: '💪', raised_hands: '🙌',
  point_right: '👉', point_left: '👈', point_up: '☝️', point_down: '👇', eyes: '👀', brain: '🧠', handshake: '🤝', raised_hand: '✋',
  smile: '😄', smiley: '😃', grinning: '😀', grin: '😁', joy: '😂', rofl: '🤣', laughing: '😆', slightly_smiling_face: '🙂', wink: '😉', blush: '😊',
  heart_eyes: '😍', sunglasses: '😎', thinking: '🤔', sweat_smile: '😅', cry: '😢', sob: '😭', scream: '😱', confused: '😕', sleeping: '😴', partying_face: '🥳',
  exploding_head: '🤯', facepalm: '🤦', shrug: '🤷', robot: '🤖', ghost: '👻', skull: '💀', see_no_evil: '🙈',
  white_check_mark: '✅', heavy_check_mark: '✔️', ballot_box_with_check: '☑️', x: '❌', negative_squared_cross_mark: '❎', warning: '⚠️', no_entry: '⛔',
  no_entry_sign: '🚫', stop_sign: '🛑', rotating_light: '🚨', construction: '🚧', question: '❓', grey_question: '❔', exclamation: '❗', heavy_exclamation_mark: '❗',
  bangbang: '‼️', information_source: 'ℹ️', red_circle: '🔴', orange_circle: '🟠', yellow_circle: '🟡', green_circle: '🟢', large_blue_circle: '🔵', white_circle: '⚪',
  black_circle: '⚫', heavy_plus_sign: '➕', heavy_minus_sign: '➖', arrow_right: '➡️', arrow_left: '⬅️', arrow_up: '⬆️', arrow_down: '⬇️', recycle: '♻️',
  arrows_counterclockwise: '🔄', repeat: '🔁', new: '🆕', free: '🆓', up: '🆙', ok: '🆗', sos: '🆘', 100: '💯',
  tada: '🎉', confetti_ball: '🎊', rocket: '🚀', fire: '🔥', sparkles: '✨', star: '⭐', star2: '🌟', boom: '💥', zap: '⚡', bulb: '💡', trophy: '🏆', medal_sports: '🏅',
  dart: '🎯', gift: '🎁', heart: '❤️', broken_heart: '💔', green_heart: '💚', blue_heart: '💙', purple_heart: '💜', yellow_heart: '💛',
  bug: '🐛', wrench: '🔧', hammer: '🔨', hammer_and_wrench: '🛠️', gear: '⚙️', package: '📦', memo: '📝', pencil: '📝', pencil2: '✏️', book: '📖', books: '📚',
  bookmark: '🔖', link: '🔗', paperclip: '📎', pushpin: '📌', round_pushpin: '📍', clipboard: '📋', file_folder: '📁', open_file_folder: '📂', page_facing_up: '📄',
  mag: '🔍', mag_right: '🔎', lock: '🔒', unlock: '🔓', key: '🔑', shield: '🛡️', bell: '🔔', no_bell: '🔕', loudspeaker: '📢', mega: '📣', speech_balloon: '💬',
  email: '📧', inbox_tray: '📥', outbox_tray: '📤', calendar: '📆', date: '📅', clock1: '🕐', hourglass: '⌛', hourglass_flowing_sand: '⏳', stopwatch: '⏱️',
  alarm_clock: '⏰', chart_with_upwards_trend: '📈', chart_with_downwards_trend: '📉', bar_chart: '📊', computer: '💻', iphone: '📱', globe_with_meridians: '🌐',
  cloud: '☁️', sunny: '☀️', snowflake: '❄️', test_tube: '🧪', microscope: '🔬', art: '🎨', lipstick: '💄', truck: '🚚', ship: '🚢', wastebasket: '🗑️',
  moneybag: '💰', credit_card: '💳', coffee: '☕', beer: '🍺', pizza: '🍕', whale: '🐳', snake: '🐍', crab: '🦀', turtle: '🐢', seedling: '🌱',
}))
/** `:rocket:` in prose as its emoji, as Orca draws it; one stuck to a word, a path or a time stays as written. */
const emoji = (s) => s.replace(/(?<![\p{Script=Latin}\p{M}\d_/\\:=?+@-])(?::[a-z\d_+-]+:)+(?![\p{Script=Latin}\d_/\\:=@])/gu,
  (run) => run.replace(/:([a-z\d_+-]+):/g, (code, name) => EMOJI.get(name) ?? code))

const emphasis = (s) => s
  .replace(/\*\*(?=\S)([\s\S]*?\S)\*\*|__(?=\S)([\s\S]*?\S)__/g, (_, a, b) => `<strong>${a ?? b}</strong>`)
  .replace(/(^|[^\w*])\*(?=\S)([^*\n]*?\S)\*(?!\w)|(^|[^\w])_(?=\S)([^_\n]*?\S)_(?!\w)/g, (_, p1, a, p2, b) => `${p1 ?? p2}<em>${a ?? b}</em>`)
  .replace(/~~(?=\S)([\s\S]*?\S)~~/g, '<del>$1</del>')

const TABLE_SEP = /^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$/
const cells = (line) => line.trim().replace(/^\|/, '').replace(/\|$/, '').split(/(?<!\\)\|/).map((c) => c.trim().replace(/\\\|/g, '|'))
const LIST = /^(\s*)([-*+]|\d{1,9}[.)])\s+(.*)$/
/** The rules Claude Code's output styles draw around an insight (the opening one may still be arriving). */
const INSIGHT = /^`★ Insight(?: ─{3,}`\s*| ?─*)$/, INSIGHT_END = /^`─{3,}`\s*$/

/** The line that closes the insight opened at `lines[at]`, or -1. In a reply still being written (`live`) an open one
 *  runs to the end, for 100 lines at most, as in Orca. */
function insightEnd(lines, at, live) {
  let fenced = false
  for (let j = at + 1; j < lines.length; j++) {
    if (/^\s{0,3}(`{3,}|~{3,})/.test(lines[j])) fenced = !fenced
    else if (!fenced && INSIGHT_END.test(lines[j])) return j
    else if (!fenced && INSIGHT.test(lines[j])) return -1
  }
  return live && lines.length - at <= 100 ? lines.length : -1
}

/** The Copy button under a quote or code block, when `o.copy` (`{ label, icon }`) asks for one; `src` rides in data-src. */
const copyBlock = (o, src, code) => o?.copy
  ? `<div class="blk-acts"><button class="icon-btn" data-c="copy-block" data-src="${escapeHtml(src)}" aria-label="${escapeHtml(o.copy.label)}">${o.copy.icon}</button>${code
    ? `<button class="icon-btn" data-c="wrap-code" aria-label="${escapeHtml(o.copy.wrapLabel ?? 'Wrap lines')}" aria-pressed="${o.copy.wrapOn ? 'true' : 'false'}">${o.copy.wrapIcon ?? ''}</button>` : ''}</div>` : ''

/** Markdown to HTML for the chat, from untrusted text: everything is escaped, nothing the text holds becomes a tag or
 *  an attribute (raw HTML shows as text), links are http(s)/mailto only. Fenced code, headings, lists (nested by
 *  indentation), quotes, tables (in a box that scrolls sideways), rules and paragraphs. `o.files` (a Map of path to
 *  `{token}`) turns those paths into file links; `o.found` (a Set) collects every path the text cites. `o.chatTitle(id)` names a bot's chat a mention picked. `o.command`: what a sent message opens with (`leadingCommand`), marked as a mention is. `o.copy` (`{ label, icon }`) puts a Copy button
 *  (`data-c="copy-block"`, the source in `data-src`) under each code block and each outermost quote, and a Wrap toggle (`data-c="wrap-code"`, `aria-pressed` from `o.copy.wrapOn`,
 *  label and icon from `wrapLabel` / `wrapIcon`) beside the code block's. Claude Code's "★ Insight" block shows as a quote
 *  titled Insight; `o.live`: the text is still being written. */
export function markdown(src, o) {
  const lines = String(src ?? '').replace(/[\uE000\uE001]/g, '').replace(/\r\n?/g, '\n').split('\n')
  const out = []
  let i = 0
  while (i < lines.length) {
    const line = lines[i]
    const fence = line.match(/^\s{0,3}(`{3,}|~{3,})\s*([\w+#.-]*)/)
    if (fence) {
      const body = []
      i++
      while (i < lines.length && !lines[i].trim().startsWith(fence[1])) body.push(lines[i++])
      i++
      const code = body.join('\n')
      out.push(`<pre class="code"${fence[2] ? ` data-lang="${escapeHtml(fence[2])}"` : ''}><code>${escapeHtml(code)}</code></pre>${copyBlock(o, code, true)}`)
      continue
    }
    if (!line.trim()) { i++; continue }
    const h = line.match(/^\s{0,3}(#{1,6})\s+(.*?)\s*#*\s*$/)
    if (h) { out.push(`<p class="h h${h[1].length}">${inline(h[2], o)}</p>`); i++; continue }
    if (/^\s{0,3}([-*_])(\s*\1){2,}\s*$/.test(line)) { out.push('<hr>'); i++; continue }
    if (/^\s{0,3}>/.test(line)) {
      const q = []
      while (i < lines.length && /^\s{0,3}>/.test(lines[i])) q.push(lines[i++].replace(/^\s{0,3}> ?/, ''))
      const src = q.join('\n')
      out.push(`<blockquote>${markdown(src, o && { ...o, inQuote: true })}</blockquote>${o?.inQuote ? '' : copyBlock(o, src)}`)
      continue
    }
    const end = !o?.inQuote && INSIGHT.test(line) ? insightEnd(lines, i, o?.live) : -1
    if (end >= 0) {
      const body = lines.slice(i + 1, end)
      if (end === lines.length && /^`─*$/.test(body.at(-1))) body.pop() // the closing rule, still arriving
      const src = body.join('\n')
      out.push(`<blockquote class="insight"><p class="h">Insight</p>${markdown(src, { ...o, inQuote: true })}</blockquote>${copyBlock(o, src)}`)
      i = end + 1
      continue
    }
    if (line.includes('|') && i + 1 < lines.length && TABLE_SEP.test(lines[i + 1])) {
      const head = cells(line)
      const align = cells(lines[i + 1]).map((c) => c.startsWith(':') && c.endsWith(':') ? 'center' : c.endsWith(':') ? 'right' : '')
      i += 2
      const rows = []
      while (i < lines.length && lines[i].includes('|') && lines[i].trim()) rows.push(cells(lines[i++]))
      const td = (tag, c, k) => `<${tag}${align[k] ? ` style="text-align:${align[k]}"` : ''}>${inline(c, o)}</${tag}>`
      out.push(`<div class="table"><table><thead><tr>${head.map((c, k) => td('th', c, k)).join('')}</tr></thead><tbody>${
        rows.map((r) => `<tr>${head.map((_, k) => td('td', r[k] ?? '', k)).join('')}</tr>`).join('')}</tbody></table></div>`)
      continue
    }
    const li = line.match(LIST)
    if (li) {
      const indent = li[1].length, ordered = /\d/.test(li[2])
      const items = []
      while (i < lines.length) {
        const m = lines[i].match(LIST)
        if (m && m[1].length === indent && /\d/.test(m[2]) === ordered) { items.push([m[3]]); i++; continue }
        // A deeper item, or a continuation line indented under the item, belongs to it.
        if (items.length && lines[i].trim() && (/^\s/.test(lines[i]) && lines[i].search(/\S/) > indent)) { items[items.length - 1].push(lines[i].slice(indent + 2)); i++; continue }
        // A blank line between items, or before an indented continuation, keeps the list going.
        if (items.length && !lines[i].trim() && i + 1 < lines.length) {
          const n = lines[i + 1].match(LIST)
          if ((n && n[1].length === indent && /\d/.test(n[2]) === ordered) || lines[i + 1].search(/\S/) > indent) { i++; continue }
        }
        break
      }
      const start = ordered ? parseInt(li[2], 10) : 1
      const tag = ordered ? 'ol' : 'ul'
      out.push(`<${tag}${ordered && start !== 1 ? ` start="${start}"` : ''}>${items.map((it) => {
        const [first, ...rest] = it
        return `<li>${inline(first, o)}${rest.length ? markdown(rest.join('\n'), o) : ''}</li>`
      }).join('')}</${tag}>`)
      continue
    }
    const para = []
    while (i < lines.length && lines[i].trim() && !/^\s{0,3}(`{3,}|~{3,}|#{1,6}\s|>)/.test(lines[i]) && !LIST.test(lines[i]) && !(para.length && INSIGHT.test(lines[i])) &&
           !(lines[i].includes('|') && i + 1 < lines.length && TABLE_SEP.test(lines[i + 1]))) para.push(lines[i++])
    out.push(`<p>${para.map((l) => inline(l, o)).join('<br>')}</p>`)
  }
  return out.join('')
}

/** Splits a reply at its `::orca-visual{file="x.html" title="…"}` lines (each alone on its line): text and visuals. A
 *  file may be an image: the host answers with a page that shows it. */
export function splitVisuals(text) {
  const parts = []
  let buf = []
  for (const line of String(text ?? '').split('\n')) {
    const m = line.match(/^ {0,3}::orca-visual\{(.*)\}[ \t\r]*$/)
    const attrs = m ? Object.fromEntries([...m[1].matchAll(/([a-z]+)="([^"\\\u0000-\u001f]*)"/g)].map((a) => [a[1], a[2]])) : null
    if (attrs?.file && /^[\p{L}\p{N}][\p{L}\p{M}\p{N}._-]*\.(?:html|[pP][nN][gG]|[jJ][pP][eE]?[gG]|[gG][iI][fF]|[wW][eE][bB][pP]|[aA][vV][iI][fF]|[bB][mM][pP]|[sS][vV][gG])$/u.test(attrs.file) && !attrs.file.includes('..')) {
      if (buf.length) parts.push({ text: buf.join('\n') })
      buf = []
      parts.push({ visual: attrs.file, title: attrs.title || null })
    } else buf.push(line)
  }
  if (buf.join('').trim()) parts.push({ text: buf.join('\n') })
  return parts
}

const CARD = /\uE200genui\uE202([^\uE200\uE201]*)\uE201/g
const AUTOMATION_WIDGET = /^\s*\{\s*"widget"\s*:\s*"DisplayAutomation"\s*\}\s*$/
const AUTOMATION_CARD = /^\s*\{\s*"display_automation"\s*:\s*\{[^]*?"(?:automation_id|id)"\s*:\s*"[^"]/

/** An item as the chat keeps it: a Codex reply without the automation cards it can hold (private-use marks around raw
 *  JSON meant for Codex's own app), as Orca drops them. One written in code, and any other card, stays. */
export function withoutCards(it) {
  if (it.kind !== 'message' || it.role !== 'assistant' || it.sub || !it.text?.includes('\uE200')) return it
  let out = '', pos = 0
  for (const m of blankCode(it.text).matchAll(CARD)) {
    if (!AUTOMATION_CARD.test(m[1]) && !AUTOMATION_WIDGET.test(m[1])) continue
    out += it.text.slice(pos, m.index)
    pos = m.index + m[0].length
  }
  return pos ? { ...it, text: (out + it.text.slice(pos)).trim() } : it
}

const FORMING = /^[ \t>]*(?:(?:[-*+]|\d{1,9}[.)])[ \t]*(?:\[[ xX]?\]?)?|#{1,6})[ \t*_`~]*$/
const PIPE_ROW = /^[ \t]*\|/

/** A growing reply without the end that would show raw until its next words come, as Orca holds it back: a list item or
 *  heading with no word yet, a table before its `|---|` row, a card or a file citation still being written. Code stays as it is. */
export function withoutForming(text) {
  const card = text.lastIndexOf('\uE200')
  if (card >= 0 && !text.includes('\uE201', card)) text = text.slice(0, card)
  const cite = text.lastIndexOf(':codex-file-citation{')
  if (cite >= 0 && !/[}\n]/.test(text.slice(cite)) && blankCode(text)[cite] === ':') text = text.slice(0, cite)
  const lines = text.split('\n'), code = blankCode(text).split('\n')
  let end = lines.length
  while (end && !lines[end - 1].trim()) end--
  if (!end || !code[end - 1].trim()) return text
  if (FORMING.test(lines[end - 1])) return lines.slice(0, end - 1).join('\n')
  // A row with a blank line after it can no longer become a table.
  if (lines.length - end > 1) return text
  let top = end
  while (top && PIPE_ROW.test(lines[top - 1])) top--
  const rows = end - top, last = lines[end - 1]
  const forming = rows === 1 || (rows === 2 && /^[\s|:-]*$/.test(last) && (!TABLE_SEP.test(last) || cells(last).length < cells(lines[top]).length))
  return forming ? lines.slice(0, top).join('\n') : text
}

/** A growing reply with the bold, strikethrough, code or link its last line leaves open closed, as Orca draws it: "**bold wor"
 *  reads bold at once. Fences, rules and an Insight's own marks stay. A lone `*` or `_` stays too: it is as often no emphasis. */
export function closeOpen(text) {
  const at = text.lastIndexOf('\n') + 1
  let line = text.slice(at), code = blankCode(text).slice(at), end = ''
  if (!code.trim() || /^\s{0,3}(`{3,}|~{3,}|([-*_])(\s*\2){2,}\s*$)/.test(line) || INSIGHT.test(line) || /^`─+$/.test(line)) return text
  const cut = (i, rest = '') => { line = line.slice(0, i) + rest; code = code.slice(0, i) + rest }
  const tick = /`+/.exec(code)
  if (tick) {
    const inside = line.slice(tick.index + tick[0].length)
    if (inside.trim()) { end = tick[0]; code = code.slice(0, tick.index) } else cut(tick.index)
  } else {
    const link = /!?\[([^\]\n]*)\]\([^)\s]*$/.exec(code)
    if (link) { const label = line.indexOf('[', link.index) + 1; cut(link.index, line.slice(label, label + link[1].length)) }
  }
  for (const mark of ['~~', '**']) {
    if (code.split(mark).length % 2) continue
    const i = code.lastIndexOf(mark), after = code.slice(i + 2)
    if (!after && !end) { cut(i); continue }
    if (/^\s/.test(after)) continue
    if (!end) line = line.trimEnd()
    // The closer's first half may be here already.
    end += !end && line.endsWith(mark[0]) && after.split(mark[0]).length % 2 === 0 ? mark[0] : mark
  }
  return text.slice(0, at) + line + end
}

/** "31m 1s", "45s", "2h 5m". */
export function duration(ms) {
  const s = Math.max(0, Math.round((ms || 0) / 1000))
  if (s < 60) return `${s}s`
  const m = Math.floor(s / 60)
  if (m < 60) return `${m}m ${s % 60}s`
  return `${Math.floor(m / 60)}h ${m % 60}m`
}

const order = (a, b) => (a.seq - b.seq) || ((a.idx || 0) - (b.idx || 0))

/** Applies a `chat.frame` to the chat's items (a Map by item id): a page replaces them, a batch updates (a stream
 *  opened again sends what it missed as a `whole` batch, so items merge by id). `reconnecting`: the engine is opening an ended
 *  stream again (the items stay); `ended`: every try failed. Any other frame means the stream is live. */
export function applyFrame(chat, f) {
  chat.reconnecting = !!f.reconnecting
  chat.ended = !!f.ended
  if (f.reconnecting || f.ended) return chat
  // The engine sends the chat's current suggested reply on every frame when the host carries it in the stream.
  if ('suggestion' in f) { chat.suggests = true; chat.suggestion = f.suggestion?.text ? f.suggestion : null }
  if (f.tasks) { chat.tasks = f.tasks; chat.finished = f.finished || [] }
  if (f.workers) chat.workers = f.workers
  // The agent compacting its context or waiting on a provider retry, and the host's word on a usage limit (its automatic
  // continue, an account switch).
  if (f.compacting != null) chat.compacting = f.compacting
  if ('retry' in f) chat.retry = f.retry
  if ('limit' in f) chat.limit = f.limit
  if (f.page) {
    chat.items = new Map(f.page.items.map((it) => [it.id, withoutCards(it)]))
    chat.epoch = f.page.epoch || null
    chat.askers = f.page.askers || []
    chat.hasOlder = !!f.page.hasOlder
    chat.oldest = f.page.oldest || null
    // The newest page's bounds: what the phone saves of the chat (chatToSave) is this page and what came after it.
    chat.top = { oldest: chat.oldest, hasOlder: chat.hasOlder, minSeq: f.page.items.length ? Math.min(...f.page.items.map((it) => it.seq)) : -Infinity }
    chat.queued = f.page.queued || []
    chat.working = !!f.page.working
    chat.turns = new Map(f.turn ? [[f.turn.id, f.turn]] : [])
    return chat
  }
  if (f.turn) {
    // Only the newest turn runs: the host revises the one before it as an item of its own.
    chat.turns = new Map([...(chat.turns || [])].filter(([, x]) => x.state !== 'running'))
    chat.turns.set(f.turn.id, f.turn)
  }
  for (const it of f.items || []) {
    const was = chat.items.get(it.id)
    if (!was || it.rev >= was.rev || it.text?.length > (was.text?.length ?? -1)) chat.items.set(it.id, withoutCards(it))
  }
  for (const id of f.removed || []) chat.items.delete(id)
  // Everything from its first item on: what this phone still shows after that and the host no longer has is gone.
  if (f.whole) {
    chat.epoch = f.epoch || null
    const has = new Set(f.items.map((it) => it.id)), first = [...f.items].sort(order)[0]
    for (const [id, it] of chat.items) if (first && !has.has(id) && order(it, first) > 0) chat.items.delete(id)
  }
  if (f.queued) chat.queued = f.queued
  if (f.working != null) chat.working = f.working
  return chat
}

/** The chat's items with the record of a turn whose own is on an older page than its rows, as the host's `turn` said it: so a
 *  long turn opened far into it still reads as running, and from when. */
export function chatItems(chat) {
  const items = [...chat.items.values()], named = new Set(items.map((it) => it.turn))
  return [...[...(chat.turns?.values() || [])].filter((x) => named.has(x.id) && !chat.items.has(x.id)), ...items]
}

/** How long a finished worker stays in the list. */
export const SUBAGENT_RECENT_MS = 30 * 60_000
const SUBAGENT_ORDER = { waiting: 0, working: 1, done: 2, failed: 2 }
/** Orca's background-task kinds, in the order its summary names them. */
export const TASK_KINDS = ['agent', 'command', 'monitor', 'workflow', 'unknown']
/** A task's state as Orca words it; a host that sends none means working (a monitor: monitoring). */
export const taskState = (t) => t.state || (t.kind === 'monitor' ? 'monitoring' : 'working')
const taskKind = (k) => (TASK_KINDS.includes(k) ? k : 'unknown')

/** What the chat started that runs elsewhere, for its pill and sheet: every live background task its stream lists (the
 *  engine's `tasks`: subagents, workflows, shell commands, monitors, as Orca's roster), its workers (the engine's
 *  `workers`: dispatches, or child workspaces on older hosts) and the subagents and workflows that `finished`. A task row has
 *  `kind: 'task'`, its Orca `task` kind and `taskState`; a workflow's `run` is its `workflowRun`; a finished one has `ended`.
 *  `running` counts the tasks and the workers working or waiting for you; `rows` are those, the workers that ended in the
 *  last 30 minutes and what the host still lists as finished, the ones waiting first, then working (longest running
 *  first), then ended (newest first). */
export function backgroundWork(tasks = [], workers = [], now = Date.now(), finished = []) {
  const row = (t) => ({ id: `task:${t.id}`, kind: 'task', task: taskKind(t.kind), title: t.title, taskState: taskState(t), run: workflowRun(t),
    state: t.outcome ? 'done' : t.state === 'waiting' ? 'waiting' : 'working', startedAt: t.startedAt ?? null })
  const rows = [
    ...tasks.map(row),
    ...finished.map((t) => ({ ...row(t), ended: true, endedAt: t.endedAt, message: t.message || '', seen: !!t.seen })),
    ...workers.map((w) => ({ ...w, id: `${w.kind}:${w.id}` })),
  ].filter((r) => r.ended || SUBAGENT_ORDER[r.state] < 2 || (r.endedAt && now - r.endedAt <= SUBAGENT_RECENT_MS))
  rows.sort((a, b) => (SUBAGENT_ORDER[a.state] - SUBAGENT_ORDER[b.state]) ||
    (SUBAGENT_ORDER[a.state] < 2 ? (a.startedAt ?? now) - (b.startedAt ?? now) : (b.endedAt || 0) - (a.endedAt || 0)))
  return { running: rows.filter((r) => SUBAGENT_ORDER[r.state] < 2).length, rows }
}

const RUN_ENDED = { succeeded: 'done', failed: 'failed', cancelled: 'stopped' }
const AGENT_ORDER = ['failed', 'skipped', 'running', 'queued', 'stopped', 'unknown', 'done']
const total = (list, f) => list.reduce((n, x) => n + f(x), 0)

/** A workflow task as its sheet draws it, or null for a task without phases: the host's counts read against how the run
 *  stands, by Orca's rules. An agent still open when its run ended failed (it had started) or never ran; stopping a run
 *  fails what ran, which is no failure. `state`: `running`, `done`, `failed`, `stopped`, `unknown`. `phases`: each with its
 *  counts, state, `agents` (failed first, done last), `hidden` (counted, not listed) and whether it opens by itself. `current`:
 *  the phase a running one is at. */
export function workflowRun(task) {
  if (!task.run) return null
  const { phases, agents, unphased } = task.run
  const state = task.outcome ? RUN_ENDED[task.outcome] || 'unknown' : task.state === 'unverifiable' ? 'unknown' : 'running'
  const live = state === 'running', over = state === 'done' || state === 'failed'
  const stopped = (a) => state === 'stopped' && a.state === 'failed' && !!a.error?.startsWith('Stopped because the workflow was stopped')
  const agentState = (a) => stopped(a) ? 'stopped' : a.state === 'done' || a.state === 'failed' ? a.state
    : live ? (a.state === 'running' ? 'running' : 'queued') : !over ? state : a.state === 'running' ? 'failed' : 'skipped'
  const loose = agents.filter((a) => a.phase == null), count = (st) => loose.filter((a) => a.state === st).length
  const outside = unphased || { total: loose.length, done: count('done'), failed: count('failed'), queued: count('queued') }
  const groups = [...phases.map((p) => ({ ...p, of: agents.filter((a) => a.phase === p.index) })),
    ...(outside.total ? [{ index: null, title: '', counts: outside, of: loose }] : [])]
  const out = groups.map(({ index, title, counts: c, of }) => {
    const failed = over ? c.total - c.done - c.queued : c.failed - of.filter(stopped).length
    const working = live ? c.total - c.done - c.failed - c.queued : 0
    const st = failed > 0 && !working ? 'failed'
      : live ? (working ? 'running' : c.total && c.done === c.total ? 'done' : c.done ? 'running' : 'queued')
      : !c.total || (over && c.queued === c.total) ? 'skipped' : over || c.done === c.total ? 'done' : state
    const listed = of.map((a) => ({ ...a, state: agentState(a), error: stopped(a) ? null : a.error }))
      .sort((a, b) => AGENT_ORDER.indexOf(a.state) - AGENT_ORDER.indexOf(b.state))
    return { index, title, done: c.done, total: c.total, failed, working, state: st, agents: listed, hidden: c.total - listed.length, opens: failed > 0 || working > 0 }
  })
  const named = out.slice(0, phases.length)
  let at = named.findLastIndex((p) => p.working > 0)
  if (at < 0) at = named.findLastIndex((p) => p.total > 0)
  return { state, phases: out, done: total(out, (p) => p.done), total: total(out, (p) => p.total), failed: total(out, (p) => p.failed),
    current: live && at >= 0 ? { ...named[at], position: at + 1, count: phases.length } : null }
}

/** Why a workflow failed, without its own name before the reason or the script's stack after it. */
export function runReason(text) {
  return text.replace(/^Dynamic workflow "[^"]*" failed:\s*/, '').replace(/^Error:\s*/, '').replace(/(\s+at \S[^\n]*:\d+:\d+\)?)+\s*$/, '').trim() || text
}

/** What the pill says of finished work, by Orca's rules: `done` agents (a subagent is one, a workflow those it finished) once
 *  no workflow runs and no other task does, or while a failure is news; `failed` until the person's next message (`seen`), a
 *  running workflow's always; `runs`: the workflows that ended with nothing done. */
function finishedWork(rows) {
  const tasks = rows.filter((r) => r.kind === 'task'), ended = tasks.filter((r) => r.ended), open = tasks.filter((r) => !r.ended)
  const failed = total(tasks.filter((r) => r.run && !r.seen && r.run.state !== 'stopped'), ({ run }) => run.failed || (run.state === 'failed' ? 1 : 0))
  if (open.some((r) => r.run) || (open.length && !failed)) return { done: 0, failed, runs: 0 }
  const done = total(ended, ({ run }) => !run || (!run.total && run.state === 'done') ? 1 : run.done)
  return { done, failed, runs: done ? 0 : ended.length }
}

/** "Background command": a task's kind as its sheet row names it. */
export function taskKindLabel(kind, t) {
  switch (kind) {
    case 'agent': return t('Background agent')
    case 'workflow': return t('Background workflow')
    case 'command': return t('Background command')
    case 'monitor': return t('Background monitor')
    default: return t('Background task')
  }
}

/** "working": a task's state, or a workflow's, its phases' and agents' (`workflowRun`), in Orca's words. */
export function taskStateWord(state, t) {
  switch (state) {
    case 'monitoring': return t('monitoring')
    case 'waiting': return t('waiting')
    case 'blocked': return t('blocked')
    case 'done': return t('done')
    case 'idle': return t('stopped')
    case 'unverifiable': return t('status unavailable')
    case 'failed': return t('failed')
    case 'queued': return t('queued')
    case 'skipped': return t('not run')
    case 'stopped': return t('stopped')
    case 'unknown': return t('status unavailable')
    default: return t('working')
  }
}

function kindCount(kind, n, t) {
  switch (kind) {
    case 'agent': return t(n === 1 ? '%d agent' : '%d agents', n)
    case 'command': return t(n === 1 ? '%d shell' : '%d shells', n)
    case 'monitor': return t(n === 1 ? '%d monitor' : '%d monitors', n)
    case 'workflow': return t(n === 1 ? '%d workflow' : '%d workflows', n)
    default: return t(n === 1 ? '%d task' : '%d tasks', n)
  }
}

/** "2 working", or with `subject` "2 agents waiting": a count and its state as one phrase, as Orca's summary says it. */
function countedState(state, subject, t) {
  switch (state) {
    case 'monitoring': return t('%@ monitoring', subject)
    case 'waiting': return t('%@ waiting', subject)
    case 'blocked': return t('%@ blocked', subject)
    case 'done': return t('%@ done', subject)
    case 'idle': return t('%@ stopped', subject)
    case 'unverifiable': return t('%@ with status unavailable', subject)
    default: return t('%@ working', subject)
  }
}

const HEADER_STATES = ['working', 'monitoring', 'waiting', 'blocked', 'unverifiable', 'idle', 'done']
const ATTENTION = ['waiting', 'blocked', 'unverifiable']

/** The pill's words for the running `rows` of `backgroundWork`, by Orca's background-task summary: one segment per
 *  kind ("2 agents · 1 shell · 1 monitor"; workers count as agents), a total past three kinds ("5 background tasks").
 *  One kind adds a muted `detail`: its states ("2 working, 1 waiting"), the reason when all need you ("2 agents
 *  waiting" — "needs approval", tasks only), and for one shell command its time running (`ticks`: it changes every second).
 *  Finished work adds "7 done", alone once nothing runs, and its failures apart (`failed`: "1 failed", drawn in red). */
export function backgroundSummary(rows, t, now = Date.now()) {
  const live = liveSummary(rows, t, now), end = finishedWork(rows)
  const said = end.done ? t('%@ done', String(end.done)) : end.runs ? kindCount('workflow', end.runs, t) : null
  if (!live && !said) return null
  const sum = said ? { words: [live?.words, said].filter(Boolean).join(' · '), detail: null, ticks: false } : live
  return end.failed ? { ...sum, failed: t('%@ failed', String(end.failed)) } : sum
}

function liveSummary(rows, t, now) {
  const live = rows.filter((r) => SUBAGENT_ORDER[r.state] < 2)
    .map((r) => r.kind === 'task' ? { kind: r.task, state: r.taskState, startedAt: r.startedAt, task: true } : { kind: 'agent', state: r.state, startedAt: r.startedAt })
  if (!live.length) return null
  const groups = TASK_KINDS.map((kind) => ({ kind, items: live.filter((x) => x.kind === kind) })).filter((g) => g.items.length)
  if (groups.length > 3) return { words: t('%d background tasks', live.length), detail: null, ticks: false }
  if (groups.length > 1) return { words: groups.map((g) => kindCount(g.kind, g.items.length, t)).join(' · '), detail: null, ticks: false }
  const { kind, items } = groups[0], n = items.length
  const uniform = items.every((x) => x.state === items[0].state) ? items[0].state : null
  if (ATTENTION.includes(uniform)) {
    // Orca's reason is a task's; a worker waits for its own person or its coordinator.
    const reason = !items.every((x) => x.task) ? null : uniform === 'waiting' ? t('needs approval') : uniform === 'blocked' ? t('failed') : null
    return { words: countedState(uniform, kindCount(kind, n, t), t), detail: reason, ticks: false }
  }
  if (n === 1) {
    const clock = kind === 'command' && items[0].startedAt ? duration(now - items[0].startedAt) : null
    return { words: kind === 'command' ? t('1 shell command') : kindCount(kind, 1, t), detail: clock ?? taskStateWord(items[0].state, t), ticks: !!clock }
  }
  const states = HEADER_STATES.map((st) => [st, items.filter((x) => x.state === st).length]).filter(([, c]) => c)
  return { words: kindCount(kind, n, t), detail: states.map(([st, c]) => countedState(st, String(c), t)).join(', ') || null, ticks: false }
}

/** An older page joins the front of the items. */
export function addOlder(chat, page) {
  for (const it of page.items || []) if (!chat.items.has(it.id)) chat.items.set(it.id, withoutCards(it))
  chat.hasOlder = !!page.hasOlder
  chat.oldest = page.oldest || null
  return chat
}

/** What the chat waits on: `waiting` (a prompt is pending), `working`, or `done`. */
/** The suggested reply the chat's `↳` chip shows, or null: only in an empty field of an idle chat (not working, no
 *  pending approval or question), as Orca's composer. The chat's own stream says which (`chat.suggestion`, kept until
 *  the host clears or replaces it); the board card's is the fallback for hosts that don't send it in the stream. */
export function suggestionChip(chat, cardSuggestion, text, status = chatStatus([...chat.items.values()], chat.working)) {
  if (text || status !== 'done') return null
  return (chat.suggests ? chat.suggestion?.text : cardSuggestion) || null
}

export function chatStatus(items, working) {
  for (const it of items) if ((it.kind === 'approval' || it.kind === 'question') && it.resolution === 'pending') return 'waiting'
  return working ? 'working' : 'done'
}

/** Whether Send now on a queued message stops the running turn instead of steering into it (Orca's rule): only while the
 *  agent works, and when it can't take a message mid-turn (`steering: 'queue'`) or the message is for another agent. */
export function sendNowInterrupts(q, working, options, agent) {
  if (!working) return false
  if (options?.steering === 'queue') return true
  return !!(q?.targetAgent && agent && q.targetAgent !== agent)
}

/** Queued messages Send now steered into the running turn that it has yet to take in (the host's `steers`, or the
 *  tap's own mark until the host answers): the person's dimmed message in the transcript, not a Queued row, as Orca. */
export const steering = (chat) => (chat.queued || []).filter((q) => q.steers && (chat.working || q.sent))

/** A Queued row's words: a send of Orca's own by what it is (an automation's name, …), any other by its text. */
export function queuedLabel(q, t) {
  switch (q.orca) {
    case undefined: case null: return q.text
    case 'automation-run': return q.text ? `${t('Automation')} · ${q.text}` : t('Automation')
    case 'bot-created': return t('Bot created')
    case 'took-over': return q.text ? t('Took over %@', q.text) : 'Orca'
    default: return 'Orca'
  }
}

/** Orca's words for why Send all can't go now (its `QUEUE_BATCH_BLOCK_COPY`), by the host's or this phone's reason. */
export function sendAllWhy(block, t) {
  switch (block) {
    case 'changed': return t('The queue changed. Check the latest messages and try again.')
    case 'stopping': return t('Wait for the agent to stop before sending the queue.')
    case 'working': return t('Wait for the agent to finish before sending the queue.')
    case 'prompt': return t('Answer the pending request before sending the queue.')
    case 'editing': return t('Finish editing the queued message before sending the queue.')
    case 'held': return t('A queued message is held and must be sent on its own.')
    case 'command': return t('Queued slash commands must be sent on their own.')
    case 'separate': return t('A queued message must be delivered separately.')
    case 'settings': return t('Queued messages use different settings.')
    case 'limits': return t('The queued messages exceed the limits for one message.')
    case 'incomplete': return t('The full queue must be loaded to send all messages.')
    default: return t('Wait for the conversation to be ready before sending the queue.')
  }
}
/** A refused Send now or Send all in the phone's language: Orca's queue reason (`queueBatchBlockText`), when the
 *  host's message is one (its key or its English words), else the host's message. */
export function queueRefusal(error, t) {
  const m = error?.message
  const key = error?.code === 'agent_session_operation_invalid' && [...SEND_ALL_BLOCKS].find((k) => k === m || sendAllWhy(k, (s) => s) === m)
  return key ? sendAllWhy(key, t) : m || t('Not connected')
}
const SEND_ALL_BLOCKS = new Set(['changed', 'stopping', 'working', 'unavailable', 'prompt', 'editing', 'held', 'command', 'separate', 'settings', 'limits', 'incomplete'])

/** The running turn's own id, from its newest turn row (null when none runs, or it is a command's `compact:` turn). */
export function runningTurnId(items) {
  let last = null
  for (const it of items) if (it.kind === 'turn' && (!last || it.seq > last.seq || (it.seq === last.seq && it.idx > last.idx))) last = it
  return last?.state === 'running' && last.turnId && !last.turnId.startsWith('compact:') ? last.turnId : null
}

/** Send all, as Orca's queue header offers it (`queueBatchOffer`): null when it isn't shown (a host without
 *  `queue-batch.v1`, fewer than two queued `cards`); else `{block}` (why it waits, worded by `sendAllWhy`; the button
 *  disabled) or `{batch}` (`{revision, messageIds, liveTurnId?}`). While the agent works it joins the running turn where
 *  the host advertises `queue-batch-live.v1`, else it waits for the turn to end. `busy`: a send of this phone's is out. */
export function sendAllOffer(chat, cards, { caps = [], status, connected = true, busy = false, agent } = {}) {
  if (!caps.includes('agent-session.queue-batch.v1') || cards.length < 2) return null
  const working = status === 'working'
  const turnId = working && caps.includes('agent-session.queue-batch-live.v1') ? runningTurnId(chatItems(chat)) : null
  const head = cards[0]
  const block = !connected ? 'unavailable' : status === 'waiting' ? 'prompt' : busy || (working && !turnId) ? 'working'
    : head.batchBlock ? (SEND_ALL_BLOCKS.has(head.batchBlock) ? head.batchBlock : 'unavailable')
    : !head.batchRevision ? 'changed'
    : cards.some((q) => q.mail || q.orca) ? 'separate'
    : turnId && cards.some((q) => q.targetAgent && agent && q.targetAgent !== agent) ? 'settings' : null
  if (block) return { block }
  return { batch: { revision: head.batchRevision, messageIds: cards.map((q) => q.id), ...(turnId ? { liveTurnId: turnId } : {}) } }
}

/** The transcript item that shows a steering queued message (after everything the host holds). */
export const steerItem = (q, n = 0) => ({ id: `steer:${q.id}`, kind: 'message', role: 'user', text: q.text, pending: 'sending', seq: Number.MAX_SAFE_INTEGER, idx: n })

/** A reply or a thought of only spaces and line breaks (some agents save them): it draws no row, as in Orca. */
const blankText = (it) => it.kind === 'message' && it.role !== 'user' && !/\S/.test(it.text || '')

/** A reply that is only `NO_REPLY`, a bot's word for staying silent, as Orca reads it: with Markdown around it, a few
 *  characters stuck to it, or on several lines. `growing`: still being written, one that may yet become it. Outside a
 *  `bot`'s chat only the bare word is: `NO_REPLY.md` is an answer there. */
export function silentReply(text, growing = false, bot = false) {
  if (!bot) { const s = String(text ?? '').trim(); return s === 'NO_REPLY' || (growing && 'NO_REPLY'.startsWith(s)) }
  const lines = String(text ?? '').trim().split(/\s*\n\s*/).map((l) => l.replace(/^[`*_]+/, ''))
  const whole = (l) => /^NO_REPLY(?:[`*_.!]*|[^\s_]\S{0,15})$/u.test(l)
  const last = growing ? lines.pop() : null
  return lines.every(whole) && (last == null || whole(last) || 'NO_REPLY'.startsWith(last))
}

/** The transcript as rows: a person's messages, and per turn its steps (tool calls, reasoning, a subagent's rows and
 *  the replies before the last, collapsed as "Worked for …"), its prompts, its last reply and the files it changed.
 *  A message steered into a running turn (the host scopes it to that turn) shows where it came, as Orca: the turn's
 *  work before it reads as done, and what follows is its own part of the turn, whose first reply (the answer to a
 *  person's message) never folds into the steps. A reply that is only the silence marker (`silentReply`) is no row: a turn
 *  with nothing else is gone, unless a person asked, who reads that there is nothing to report. `bot`: a bot's chat. */
export function chatRows(itemsIn, now = Date.now(), bot = false) {
  const items = [...itemsIn].filter((it) => !blankText(it)).sort(order)
  const rows = [], cur = new Map(), recs = new Map(), steers = new Map()
  // Why the agent couldn't start, until it has run again (or the chat was cleared, or another start failed): then it is old news, as in Orca.
  const since = items.findLast((it) => it.kind === 'turn' || it.rewindFloor || it.startFailed)
  const turnOf = (id) => {
    let t = cur.get(id)
    if (!t) { const s = steers.get(id); t = { id: s ? `${id}:${s.id}` : id, tid: id, items: [], start: s?.at, answers: !!s && !agentMessage(s) }; cur.set(id, t); rows.push({ kind: 'turn', t }) }
    return t
  }
  for (const it of items) {
    if (it.kind === 'turn') { recs.set(it.id, it); turnOf(it.id); continue }
    const user = it.kind === 'message' && it.role === 'user' && !it.sub
    if (it.turn && !user) { turnOf(it.turn).items.push(it); continue }
    if (user) {
      const a = agentMessage(it)
      rows.push(a ? { kind: 'agent', id: it.id, item: it, agent: a } : { kind: 'user', id: it.id, item: it })
      if (it.turn) {
        const t = cur.get(it.turn)
        if (t) t.end = it.at
        cur.delete(it.turn); steers.set(it.turn, it)
        if (recs.get(it.turn)?.state === 'running') turnOf(it.turn)
      }
    }
    else if (it.kind === 'message' && it.role === 'assistant') rows.push({ kind: 'reply', id: it.id, item: it })
    else if (it.kind === 'approval' || it.kind === 'question') rows.push({ kind: it.kind, id: it.id, item: it })
    else if (it.startFailed && it !== since) continue
    else if (it.kind === 'status') { const n = statusRow(it); if (n) rows.push(n) }
  }
  // A person asked when their message comes right before the turn: a Claude turn names its opener by the provider's id, not the message's.
  return rows.flatMap((r, i) => r.kind === 'turn' ? turnRows({ ...r.t, turn: recs.get(r.t.tid) ?? null, asked: rows[i - 1]?.kind === 'user', bot }, now) : [r])
}

/** The tool call a question came from: nothing the agent said or did before it. */
const ASKS = /^(?:AskUserQuestion|request_user_input)$/

function turnRows(t, now) {
  const running = t.turn?.state === 'running' && t.end == null, newest = t.items.at(-1)
  const spoken = t.items.filter((it) => !(it.kind === 'message' && it.role === 'assistant' && !it.sub && silentReply(it.text, running && it === newest, t.bot)))
  const hush = !running && spoken.length < t.items.length
  t = { ...t, items: spoken }
  const replies = t.items.filter((it) => it.kind === 'message' && it.role === 'assistant' && !it.sub)
  // Claude's words between its steps show as a reply while it works; they fold with the steps once the turn has its answer.
  const said = running || !replies.length ? t.items.filter((it) => replies.includes(it) || (it.narration && !it.sub)) : replies
  const last = said[said.length - 1]
  const prompts = t.items.filter((it) => it.kind === 'approval' || it.kind === 'question')
  const narrated = (it) => it.narration && !it.sub
  // After a steered message, the first thing said to the person answers it, also as Claude's words between its steps.
  const opener = t.answers ? t.items.find((it) => replies.includes(it) || narrated(it)) : null
  const first = opener && opener !== last ? opener : null
  // And its last words before a question lead into it.
  const leads = prompts.filter((p) => p.kind === 'question').map((q) => t.items.findLast((it) => order(it, q) < 0 && !(it.kind === 'message' && it.role === 'reasoning' && !it.narration) && !ASKS.test(it.name || ''))).filter((it) => it && narrated(it))
  // A reply the agent ended before a subagent's answer woke it stays in sight, as in Orca, unless the next one repeats it.
  const ended = [...new Set([...(t.answers ? replies.slice(0, 1) : []), ...leads, ...t.items.filter((it) => it.replyEnd).map((b) => replies.findLast((it) => order(it, b) < 0)).filter((it) => it && it.text !== replies[replies.indexOf(it) + 1]?.text)])]
    .filter((it) => it !== last && it !== first).sort(order)
  const steps = t.items.filter((it) => it !== last && it !== first && !ended.includes(it) && !prompts.includes(it) && it.kind !== 'status')
  const start = t.start ?? t.turn?.startedAt ?? t.items[0]?.at
  const end = running ? now : (t.end ?? t.turn?.endedAt ?? t.items[t.items.length - 1]?.at)
  const out = []
  const head = { kind: 'steps', id: `${t.id}:steps`, items: steps, running, ms: start && end ? end - start : 0, summary: running ? null : turnSummary(steps) }
  // What a running turn is at: the call that runs, else thinking; nothing over words being written or a prompt that waits.
  if (running && steps.length && newest !== last && !prompts.some((p) => p.resolution === 'pending')) {
    const calls = steps.filter((it) => it.kind === 'tool-call' && it.state === 'running')
    head.at = calls.findLast((it) => !it.sub) ?? calls.at(-1) ?? 'thinking'
  }
  // A running turn that only answers so far says it works under its reply: the row leaves when the turn ends, and the
  // words being read must not move up then.
  const under = running && !steps.length && last
  // Above the steps unless a tool ran before it; what the agent only thought first stays in the steps.
  const tool = steps.find((it) => it.kind === 'tool-call'), early = first && (!tool || order(first, tool) < 0)
  if (early) out.push({ kind: 'reply', id: first.id, item: first })
  const silent = hush && !replies.length && [undefined, null, 'success'].includes(t.turn?.outcome)
  // What a silent turn only thought goes with it; what it did still shows.
  if (!under && (steps.length || running) && !(silent && !tool)) out.push(head)
  // Its own row, so a running turn's ticking header never reloads them.
  const images = [...new Set(steps.flatMap((it) => it.kind === 'tool-call' ? it.images || [] : []))]
  const copies = Object.fromEntries(steps.filter((it) => it.imageCopy).map((it) => [it.images[0], it.imageCopy]))
  if (images.length) out.push({ kind: 'images', id: `${t.id}:images`, images, copies })
  if (first && !early) out.push({ kind: 'reply', id: first.id, item: first })
  for (const it of ended) out.push({ kind: 'reply', id: it.id, item: it })
  // What the agent asked after its words shows after them.
  const late = prompts.filter((p) => last && order(p, last) > 0)
  for (const p of prompts) if (!late.includes(p)) out.push({ kind: p.kind, id: p.id, item: p })
  for (const s of t.items) if (s.kind === 'status') { const n = statusRow(s); if (n) out.push(n) }
  if (last) out.push({ kind: 'reply', id: last.id, item: last, live: running && last === t.items[t.items.length - 1] })
  if (under) out.push(head)
  // The turn ended on a call that failed, with nothing said after it: the call shows under the words, as in Orca, not only in the folded steps.
  const fell = steps.findLast((it) => it.kind === 'tool-call' && !it.sub)
  if (!running && t.end == null && last && fell && stepFailed(fell) && !['cancellation', 'superseded'].includes(t.turn?.outcome) &&
    !t.items.some((it) => order(it, fell) > 0 && (it === last || (it.kind === 'status' && statusRow(it))))) out.push({ kind: 'failed', id: `${t.id}:failed`, item: fell, of: head.id })
  for (const p of late) out.push({ kind: p.kind, id: p.id, item: p })
  // A running turn's changed files wait for its end, as in Orca: a card under the words being read would grow and move.
  const files = running ? [] : changedFiles(t.items)
  if (silent && t.asked && !files.length) out.push({ kind: 'silent', id: `${t.id}:silent` })
  if (files.length) out.push({ kind: 'files', id: `${t.id}:files`, files, added: files.reduce((n, f) => n + f.added, 0), removed: files.reduce((n, f) => n + f.removed, 0) })
  return out
}

/** A status item's row: a usage limit's card (`limit`), a compaction's divider (`compaction`), a switch's divider
 *  (`switched`), a plan document's card (`plan`), files a bot sent to its chat app (`sent`), a notice folded to its name
 *  (`notice`), else its text as a note. */
function statusRow(it) {
  if (it.limit) return { kind: 'limit', id: it.id, item: it }
  if (it.compaction) return { kind: 'compaction', id: it.id, item: it }
  if (it.switched) return { kind: 'switched', id: it.id, item: it }
  if (it.plan != null) return { kind: 'plan', id: it.id, item: it }
  if (it.sentFiles) return { kind: 'sent', id: it.id, item: it }
  return it.text ? { kind: it.notice ? 'notice' : 'note', id: it.id, item: it } : null
}

const MAIL_HEAD = /^──── From: .*\((\S+)\)(?: \[(?:URGENT|HIGH)\])? \(([a-z_]+)\) ────$/

/** Orca's mail as the agent reads it (`──── From: NAME (address) (type) ────`, `Subject: …`, the body, `[Reply: …]`
 *  and a rule, then Orca's note to the agent): each mail it holds, or null when the text doesn't start with that
 *  header. Hosts older than the message's `from` send agent mail only like this. */
export function parseMail(text) {
  const lines = String(text ?? '').replace(/\r\n?/g, '\n').split('\n')
  if (!MAIL_HEAD.test(lines[0])) return null
  const mail = []
  let cur = null, open = false
  for (const line of lines) {
    const h = MAIL_HEAD.exec(line)
    if (h) { cur = { from: h[1], type: h[2], subject: '', body: [] }; mail.push(cur); open = true; continue }
    if (!open) continue
    if (!cur.subject && !cur.body.length && line.startsWith('Subject: ')) { cur.subject = line.slice(9).trim(); continue }
    if (line.startsWith('[Reply: ') || /^─{20,}$/.test(line)) { open = false; continue }
    cur.body.push(line)
  }
  return mail.map((m) => ({ ...m, body: m.body.join('\n').trim() }))
}

/** A bot's own seat in a group chat: it takes messages through the group only, so its chat here is read-only. */
export const groupMember = (header) => !!header?.sessionRef?.startsWith('orca_session_id:bot-group-member-')

/** What another agent sent (mail, a Dispatch's task, an automation's run): the host's `from`, else the mail header an
 *  older host leaves in the text. null for what the person typed. */
export function agentMessage(it) {
  if (it.kind !== 'message' || it.role !== 'user') return null
  const mail = it.from?.kind === 'mail' && it.from.mail?.length ? null : parseMail(it.text)
  if (it.from) return mail ? { ...it.from, kind: 'mail', mail } : it.from
  if (!mail) return null
  return { kind: 'mail', senders: [...new Set(mail.map((m) => m.from))].map((address) => ({ address })), mail }
}

/** A sender as a row names it: the name Orca saved, else its address (a chat's id cut to 8 characters). */
export function senderName(s) {
  if (!s) return ''
  if (s.name) return s.name
  const a = s.address || ''
  return a.startsWith('orca_session_id:') ? a.slice(16, 24) : a
}

/** Who sent mail `m` of agent message `a`: the sender the host names (`m.sender`), where several share one address (a reused
 *  terminal), else the first at its address. */
const mailSender = (a, m) => {
  const named = a.senders?.[m.sender]
  return named?.address === m.from ? named : a.senders?.find((s) => s.address === m.from) ?? { address: m.from }
}

/** The first `n` characters, never half an emoji. */
const cutAt = (s, n) => s.slice(0, n).replace(/[\uD800-\uDBFF]$/, '')

/** The line that only names a GitHub alert's kind (`> [!NOTE]`). */
const ALERT = /^[ \t]{0,3}>[ \t]*\[!(?:note|tip|important|warning|caution)\][ \t]*\r?$/i

/** A message's first line with words, Markdown marks dropped, for a one-line title. */
export function firstLine(text) {
  for (const raw of String(text ?? '').split('\n')) {
    if (ALERT.test(raw)) continue
    const line = raw.replace(/^\s*(?:#{1,6}\s+|>\s*|[-*+]\s+|\d+[.)]\s+)/, '').replace(/[*_`~]/g, '').trim()
    if (/[\p{L}\p{N}]/u.test(line) && !/^─+$/.test(line)) return line.length > 200 ? `${cutAt(line, 200)}…` : line
  }
  return ''
}

/** An agent row's parts: its title (the first mail's subject, else the first line), its type (a mail's
 *  `worker_done`, `question`…, or `task`, `automation`), who sent it, how many more mails it carries, and its
 *  Markdown when opened (each mail under its sender's name when they aren't all from one). */
export function agentRow(it, a) {
  const mail = a.mail || []
  const first = mail[0]
  const several = mail.length > 1
  const from = mail.map((m) => mailSender(a, m)), mixed = new Set(from).size > 1 && new Set(from.map(senderName)).size > 1
  const plain = (s) => s.replace(/[*_`]/g, '')
  const head = (m, i) => [mixed && plain(senderName(from[i])), m.subject && `**${plain(m.subject)}**`].filter(Boolean).join('\n')
  const body = several ? mail.map((m, i) => `${head(m, i)}\n\n${m.body}`).join('\n\n---\n\n')
    : first ? first.body : (it.text || '')
  const who = a.kind === 'automation' ? (a.name || '') : `${senderName(a.senders?.[0])}${a.senders?.length > 1 ? ` +${a.senders.length - 1}` : ''}`
  return {
    title: (first && (first.subject || firstLine(first.body))) || firstLine(it.text) || who,
    type: first ? first.type || null : a.kind === 'agent' ? null : a.kind,
    who, more: Math.max(0, mail.length - 1), body,
  }
}

/** The files a turn changed, one row per path, in the order first changed. */
export function changedFiles(items) {
  const by = new Map()
  for (const it of items) for (const e of it.edits || []) {
    const f = by.get(e.path) || { path: e.path, added: 0, removed: 0, patches: [], truncated: false }
    f.added += e.added; f.removed += e.removed; f.patches.push(e.patch); f.truncated ||= !!(it.truncated || e.cut)
    by.set(e.path, f)
  }
  return [...by.values()]
}

// MARK: Steps: what each was for, and what a settled turn did (Orca mobile's step words and turn summary)

/** A step's row: the agent's own words for it (`description`), with the command under it; else the command alone. */
export const stepWords = (s) => s.description ? { title: s.description, sub: s.summary || null } : { title: s.summary || s.path || '', sub: null }

const PLAN_STEP = /^- \[([ xX~])\] (.+)$/
/** A plan document of checklist lines only, as ACP agents' plans are written (`- [x]`, `- [~]` running, `- [ ]`): its
 *  steps `{text, state}` (`done`, `running`, `pending`), as Orca's Plan card draws them; null when any line is prose
 *  (a Codex plan), which stays Markdown. */
export function planChecklist(text) {
  const steps = []
  for (const line of String(text ?? '').split('\n')) {
    if (!line.trim()) continue
    const m = PLAN_STEP.exec(line)
    if (!m) return null
    steps.push({ text: m[2], state: m[1] === '~' ? 'running' : m[1] === ' ' ? 'pending' : 'done' })
  }
  return steps.length ? steps : null
}

const CSI = /(?:\u001b\[|\u009b)[0-?]*[ -/]*[@-~]/g, ESC_SEQ = /\u001b[ -/]*[0-~]/g
/** A tool's output as the chat shows it, as Orca's: without terminal colours and other CSI and short escape sequences
 *  (an OSC or DCS string's text stays, since a cut output can split it and hide real text). Stored output is unchanged. */
export const toolOutputText = (output) => String(output ?? '').replace(CSI, '').replace(ESC_SEQ, '')

/** A step that failed by its own fault (a stop cutting it short is no failure). */
export const stepFailed = (s) => s.kind === 'tool-call' && s.state === 'failed' && s.endedAs !== 'interrupted'

const CLIPPED = /^…\s*\(\d[\d,.]*\s*\w*\)$/
const ERROR_LINE = /\b(?:FAIL|ERR!?|Error|error|fatal|failed|cannot|No such file)\b|✗|×/
/** A failed step's error, from the output the phone holds: its last line that names an error, else its last line (not
 *  when the output was cut, whose last line is only where the cut fell). */
export function failureLine(output) {
  const all = toolOutputText(output).split('\n').map((l) => l.trim()).filter(Boolean)
  const clipped = all.some((l) => CLIPPED.test(l)), lines = all.filter((l) => !CLIPPED.test(l))
  return lines.findLast((l) => ERROR_LINE.test(l)) ?? (clipped ? null : lines.at(-1) ?? null)
}

const COMMAND_TOOLS = new Set(['bash', 'shell', 'powershell', 'terminal', 'execute', 'run_command', 'run_commands', 'run_shell_command', 'shell_command',
  'exec_command', 'run_terminal_cmd', 'run_terminal_command', 'exec', 'local_shell'])
const EDIT_TOOLS = new Set(['edit', 'write', 'multiedit', 'notebookedit', 'apply_patch', 'diff', 'str_replace_based_edit_tool', 'write_file', 'replace', 'edit_file'])
const TOOL_CATEGORY = new Map([['read', 'read'], ['read_file', 'read'], ['view_file', 'read'], ['search', 'search'], ['grep', 'search'], ['glob', 'search'],
  ['grep_search', 'search'], ['find_by_name', 'search'], ['list', 'listFiles'], ['list_dir', 'listFiles'], ['task', 'agent'], ['agent', 'agent'],
  ['subagent', 'agent'], ['webfetch', 'webSearch'], ['web search', 'webSearch'], ['websearch', 'webSearch'], ['web_search', 'webSearch'],
  ['search_web', 'webSearch'], ['read_url_content', 'webSearch'], ['todowrite', 'todoList'], ['update_plan', 'todoList'], ['update_steps', 'todoList']])

/** A tool's kind as Orca counts it: `command`, `fileChange`, `read`, `search`, `listFiles`, `webSearch`, `mcp`, `agent`, `todoList` or `other`. */
export function toolCategory(name) {
  const w = String(name ?? '').trim().toLowerCase()
  if (w.startsWith('mcp__')) return 'mcp'
  if (COMMAND_TOOLS.has(w)) return 'command'
  return TOOL_CATEGORY.get(w) ?? (EDIT_TOOLS.has(w) ? 'fileChange' : 'other')
}

/** What a settled turn's steps did, Orca's way: the files it edited first (counted by path), then each other kind in the
 *  order the turn first used it, and the calls that failed. */
export function turnSummary(steps) {
  const counts = new Map(), paths = new Set()
  let edits = 0, failed = 0
  for (const s of steps) {
    if (s.kind !== 'tool-call') continue
    if (stepFailed(s)) failed++
    const c = toolCategory(s.name)
    if (c === 'fileChange') { if (!stepFailed(s)) { edits++; for (const e of s.edits || []) paths.add(e.path) } continue }
    counts.set(c, (counts.get(c) || 0) + 1)
  }
  const n = paths.size || edits
  return { clauses: [...(n ? [['fileChange', n]] : []), ...counts], failed }
}

function clauseWords([c, n], t) {
  const one = n === 1
  switch (c) {
    case 'fileChange': return one ? t('1 file edited') : t('%d files edited', n)
    case 'read': return one ? t('1 file read') : t('%d files read', n)
    case 'search': return one ? t('1 search') : t('%d searches', n)
    case 'listFiles': return one ? t('1 folder listed') : t('%d folders listed', n)
    case 'command': return one ? t('1 command') : t('%d commands', n)
    case 'webSearch': return one ? t('1 web search') : t('%d web searches', n)
    case 'mcp': return one ? t('1 integration call') : t('%d integration calls', n)
    case 'agent': return t(one ? '%d agent' : '%d agents', n)
    case 'todoList': return t('plan updated')
    default: return one ? t('1 tool') : t('%d tools', n)
  }
}

/** "1 file edited · 4 commands", and the failures apart ("1 failed") so they can show in red; null words for a turn
 *  that called no tools. */
export const turnSummaryWords = (sum, t) => ({ words: sum.clauses.map((c) => clauseWords(c, t)).join(' · ') || null, failed: sum.failed ? t('%d failed', sum.failed) : null })

// MARK: Usage limits and compaction (Orca mobile's limit card and compaction row)

/** What the agent is sent to continue a turn a usage limit ended (Orca's words: same models, or agents read the old
 *  limit as one model's and switch). */
export const LIMIT_CONTINUE_TEXT = 'Continue where you left off. Retry with the same models you were using, including for subagents.'

/** A turn a background task's notice opened that ended with nothing but notices: it answers nothing, so it leaves the
 *  limit before it standing. */
const emptyWake = (turn, items) => turn.opener === turn.id && turn.state === 'completed' && turn.outcome === 'success' &&
  !items.some((x) => x !== turn && x.turn === turn.id && !(x.kind === 'message' && x.role === 'system'))

/** The usage limit the person can act on: the latest root turn, when a usage limit ended it (its verdict is failure and
 *  it holds the limit's row) and nothing was sent since. null while the chat works. */
export function usageLimitCut(items, working) {
  if (working) return null
  const sorted = [...items].sort(order)
  for (let i = sorted.length - 1; i >= 0; i--) {
    const it = sorted[i]
    if (it.sub) continue
    if (it.kind === 'message' && it.role === 'user') { if (it.turn) continue; return null }
    if (it.kind !== 'turn' || emptyWake(it, sorted)) continue
    const failed = it.outcome ? it.outcome === 'failure' : false
    const row = failed && sorted.find((x) => x.turn === it.id && !x.sub && x.limit)
    return row ? { turnItemId: it.id, row: row.id, resetsAt: row.limit.resetsAt ?? null, window: row.limit.window ?? null } : null
  }
  return null
}

/** The rows loaded hold the usage limit that stopped the turn before an empty wake turn, but not that turn's own record: it is on
 *  an older page, and the limit's card can't offer Continue without it. */
export function cutNeedsOlder(items, working) {
  if (working) return false
  const sorted = [...items].sort(order)
  const wake = sorted.findLast((it) => it.kind === 'turn' && !it.sub)
  if (!wake || !emptyWake(wake, sorted)) return false
  const row = sorted.findLast((it) => it.limit && it.turn && !it.sub)
  return !!row && !sorted.some((it) => it.id === row.turn || (order(it, row) > 0 && (it.kind === 'turn' ? !emptyWake(it, sorted) : it.kind === 'message' && it.role === 'user' && !it.turn)))
}

/** The host's automatic continue as its status stream says it for exactly this cut (same turn, same reset), or null. */
export const limitFor = (limit, cut) => limit && cut && cut.resetsAt != null && limit.turnItemId === cut.turnItemId && limit.resetsAt === cut.resetsAt ? limit : null

/** "Session limit": the card's title, by the window the provider named. */
export function limitTitle(window, t) {
  switch (window) {
    case 'session': return t('Session limit')
    case 'weekly': return t('Weekly limit')
    case 'weeklyModel': return t('Weekly model limit')
    case 'credits': return t('Extra usage limit')
    default: return t('Usage limit')
  }
}

/** What the limit card shows and offers, Orca's way. `at`: the reset Orca waits for (the host's `continueAt`, else the
 *  cut's own); `passed`: it has come.
 *  With room on another account before the cut's own reset there is no time to name (`at` null). `switchAt`: when Orca expects to
 *  continue sooner, on another account. `auto`: the Auto-continue switch (`on`, and whether a tap may flip it: `flips`, with the host's capability for
 *  that); `continue`: Continue, from the cut's own reset on (earlier after an account switch). */
export function limitCard(cut, published, caps = [], now = Date.now()) {
  const pub = limitFor(published, cut)
  const state = pub?.state, account = pub?.limitedAccount ?? null
  const auto = state === 'scheduled' || state === 'cancelled'
  const waits = pub?.continueAt ?? cut.resetsAt, passed = waits != null && now >= waits
  const at = passed && !account && waits < (cut.resetsAt ?? Infinity) ? null : waits
  const switchAt = state === 'scheduled' && pub.switchResetAt > now ? pub.switchResetAt : null
  const resetAt = cut.resetsAt != null && pub?.continueAt != null ? (account ? pub.continueAt : Math.min(cut.resetsAt, pub.continueAt)) : cut.resetsAt
  const flips = state === 'scheduled' ? caps.includes('agent-session.usage-limit-auto-continue.phone-cancel.v1')
    : state === 'cancelled' && caps.includes('agent-session.usage-limit-auto-continue.phone-resume.v1')
  return { at, passed, account, ...(switchAt ? { switchAt } : {}), auto: auto && flips && (!passed || state === 'scheduled') ? { on: state === 'scheduled' } : null,
    continue: resetAt != null && now >= resetAt }
}

/** `18.6k`, `981.4k`, `1M`: a context size as Orca writes it. */
export function tokenCount(n) {
  const v = Math.max(0, n), trim = (x) => x.replace(/\.0$/, '')
  // Rounded before the division: 14,850 is 14.9k.
  if (Math.round(v / 100) >= 10_000) return `${trim((Math.round(v / 100_000) / 10).toFixed(1))}M`
  if (v >= 1000) return `${trim((Math.round(v / 100) / 10).toFixed(1))}k`
  return String(Math.round(v))
}

/** A compaction row's words: "Context compacted · 182.4k → 40.1k tokens" (while idle, or with one size only, Orca's
 *  other words), or why it failed. */
export function compactionLabel(c, t) {
  if (c.failed) {
    // Claude Code names some reasons with a code word: Orca's words for them.
    switch (c.detail) {
      case 'exhausted': return t('Compaction failed: it could not free enough space.')
      case 'too_few_groups': return t('Compaction failed: there are too few earlier messages to compact.')
      case 'media_unstrippable': return t('Compaction failed: the attached images or files are too large.')
      case null: case undefined: case '': case 'aborted': case 'error': return t('Compaction failed.')
      default: return t('Compaction failed: %@.', c.detail)
    }
  }
  const label = c.idle ? t('Context compacted while idle') : t('Context compacted')
  const b = c.before ? tokenCount(c.before) : null, a = c.after ? tokenCount(c.after) : null
  const sizes = b && a ? t('%@ → %@ tokens', b, a) : b ? t('from %@ tokens', b) : a ? t('now %@ tokens', a) : null
  return sizes ? `${label} · ${sizes}` : label
}

/** A folded notice's line (Orca's words): Codex's own configuration or deprecation notice, or the chat going on in a new
 *  agent session. The host's full text opens under it. */
export function noticeLabel(notice, agent, t) {
  switch (notice) {
    case 'configuration': return t('Codex configuration warning')
    case 'deprecation': return t('Codex deprecation notice')
    case 'sessionNotRestored': return `${t('New %@ session', agent)} · ${t('earlier messages weren\'t carried over')}`
    default: return t('New %@ session', agent)
  }
}

const RETRY_WHY = { rate_limited: 'Rate limited', server_error: 'Server busy', connection_error: 'Connection problem', temporary_error: 'Temporary error' }

/** A provider retry's words, as Orca's turn status says them (`describeNativeChatRetryStatus`): "Rate limited ·
 *  retrying in 8s (2/10)", "(#2)" when nobody says out of how many, a temporary error with its HTTP status; a kind this build doesn't know reads as busy. */
export function retryLabel(r, now, t) {
  const left = Number.isFinite(r.retryAt) ? Math.max(0, Math.ceil((r.retryAt - now) / 1000)) : 0
  const tries = r.attempt > 0 && r.maxAttempts >= r.attempt ? ` (${r.attempt}/${r.maxAttempts})` : ''
  const nth = r.attempt > 0 && r.maxAttempts == null ? ` (#${r.attempt})` : ''
  const http = r.kind === 'temporary_error' && r.httpStatus != null ? ` (HTTP ${r.httpStatus})` : ''
  return `${t(RETRY_WHY[r.kind] || RETRY_WHY.server_error)} · ${left ? t('retrying in %@', duration(left * 1000)) : t('retrying')}${tries}${http}${nth}`
}

/** A model the host named by id only, in Orca's words for an unlisted one (`labelFromModelId`): "claude-opus-5-5" is
 *  "Opus 5.5" (a Claude model without its vendor), "gpt-5.5-codex" "GPT 5.5 Codex"; a date stays a date. */
export function modelLabel(agent, id) {
  const label = id
    .replace(/(^|[/-])([a-z]+-)((?:[1-9]\d|\d)(?:-(?:[1-9]\d|\d))+)(?=$|[-/[])/gi, (m, start, name, v) => /^\d\d(?:-\d\d)+$/.test(v) ? m : start + name + v.replace(/-/g, '.'))
    .split(/[/-]/).filter(Boolean)
    .map((p) => /^gpt$/i.test(p) ? 'GPT' : /^(?:4o|o[134])$/.test(p) ? p : p.length <= 3 && /^\d/.test(p) ? p.toUpperCase() : p[0].toUpperCase() + p.slice(1)).join(' ')
  return agent === 'claude' ? label.replace(/^Claude /, '') : label
}

/** A switch divider's words (Orca's `harnessSwitchedWords`): its two ends, by model ("Opus 5.5 → Sonnet 5.5"; an older,
 *  agent-only row by agent), then "via CLI" when the change came from the command line, and when (`clock`). */
export function switchLabel(sw, t, clock) {
  const legacy = sw.at == null && sw.fromAgent !== sw.toAgent
  const end = (agent, model, label) => legacy || (!label && !model) ? agentName(agent) : label || modelLabel(agent, model)
  return [`${end(sw.fromAgent, sw.fromModel, sw.fromModelLabel)} → ${end(sw.toAgent, sw.toModel, sw.toModelLabel)}`,
    sw.via === 'cli' ? t('via CLI') : null, sw.at != null ? clock(sw.at) : null].filter(Boolean).join(' · ')
}

// MARK: Chat drafts (the composer's unsent text, one per chat, kept on the phone)

export const DRAFT_MAX_AGE = 30 * 24 * 3600 * 1000 // ms
export const DRAFT_MAX = 50

/** What a draft keeps of an attachment: its host reference (the file is already on the chat's computer), never bytes; of a task
 *  put on the message, its id, title and record. */
const draftAttachment = (a) => (typeof a?.task === 'string' && a.task ? { task: a.task, name: String(a.name ?? ''), text: String(a.text ?? ''), ...(a.fresh ? { fresh: true } : {}) } : a && typeof a.path === 'string' && a.path && typeof a.name === 'string' ? { path: a.path, name: a.name, image: !!a.image } : null)

/** The attachments a draft keeps from the composer's: the ones uploaded (`state` 'ready'); one still uploading is dropped. */
export const draftAttachments = (attach) => (attach || []).filter((a) => a?.state === 'ready').map(draftAttachment).filter(Boolean)

/** Two attachments are the same one: one task, or one file. */
export const sameAttach = (a, b) => (a.task || b.task ? a.task === b.task : a.path === b.path)

/** `drafts` ({ [chat key]: { text, at, attach? } }) without the entries older than 30 days or holding nothing, and
 *  without the oldest beyond 50. */
export function pruneDrafts(drafts, now = Date.now()) {
  const live = Object.entries(drafts || {}).filter(([, d]) => d && typeof d.text === 'string' && (d.text !== '' || (Array.isArray(d.attach) && d.attach.length)) && now - d.at <= DRAFT_MAX_AGE)
  live.sort((a, b) => b[1].at - a[1].at)
  return Object.fromEntries(live.slice(0, DRAFT_MAX))
}

/** A copy of `drafts` with `key`'s text and attachments saved (`attach`: host references, see draftAttachments); with
 *  neither, the entry is removed. `skill`: the one picked to lead the text (left out: the draft's own). Always pruned. */
export function saveDraft(drafts, key, text, now = Date.now(), attach = [], skill = drafts?.[key]?.skill) {
  const next = { ...drafts }
  const att = (attach || []).map(draftAttachment).filter(Boolean)
  if (text || att.length) next[key] = { text: text || '', at: now, ...(att.length ? { attach: att } : {}), ...(leadsWith(text, skill) ? { skill } : {}) }; else delete next[key]
  return pruneDrafts(next, now)
}

/** `key`'s saved text, or ''. */
export const draftOf = (drafts, key, now = Date.now()) => {
  const d = drafts?.[key]
  return d && typeof d.text === 'string' && now - d.at <= DRAFT_MAX_AGE ? d.text : ''
}

/** `key`'s saved attachments: `[{path, name, image}]`, or []. */
export const draftAttachOf = (drafts, key, now = Date.now()) => {
  const d = drafts?.[key]
  return d && Array.isArray(d.attach) && now - d.at <= DRAFT_MAX_AGE ? d.attach.map(draftAttachment).filter(Boolean) : []
}

// MARK: Sharing into a chat (docs/phone.md, "Sharing into a chat"): what another app handed over becomes a chat's draft.

/** Shared text put after what the draft already says, a blank line between; hidden characters leave it, as in a paste.
 *  `{text, removed}`. */
export function sharedText(draft, shared) {
  const kept = String(draft ?? ''), { text, removed } = stripHidden(shared)
  const add = text.trim()
  return { text: !add ? kept : kept.trim() ? `${kept.trimEnd()}\n\n${add}` : add, removed }
}

/** What of a share is still to land: `done` lists what this phone's drafts already hold of it ('t' its text, a file's
 *  number). Files the app could not take (`problem`) land too, to say so. `{text, files}`. */
export function shareRest(share, done = []) {
  return { text: done.includes('t') ? '' : String(share?.text ?? ''), files: (share?.files || []).filter((f) => !done.includes(f.n)) }
}

/** The chats a search finds, in their order: every word of it in the title, the place or the machine, in any case and
 *  without accents. */
export function findTargets(chats, query) {
  const q = words(query)
  return q.length ? (chats || []).filter((c) => { const s = fold(`${c.title} ${c.place} ${c.machine}`); return q.every((w) => s.includes(w)) }) : chats || []
}

const IMAGE_KINDS = [['png', ['png'], [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]], ['jpeg', ['jpg', 'jpeg'], [0xff, 0xd8, 0xff]], ['gif', ['gif'], [0x47, 0x49, 0x46, 0x38]]]
/** An image the agents read, by its first 12 bytes (never by its name or the type it came with): 'png', 'jpeg', 'gif',
 *  'webp', or null for anything else, which goes as a file. */
export function imageKind(bytes) {
  const has = (sig, at = 0) => sig.every((b, i) => bytes[at + i] === b)
  if (has([0x52, 0x49, 0x46, 0x46]) && has([0x57, 0x45, 0x42, 0x50], 8)) return 'webp'
  return IMAGE_KINDS.find(([, , sig]) => has(sig))?.[0] ?? null
}

/** A file's name with the ending its bytes call for: the agent's computer tells an image's type by it. */
export function imageName(name, kind) {
  if (!kind) return name
  const ends = IMAGE_KINDS.find(([k]) => k === kind)?.[1] ?? [kind], ext = /\.([A-Za-z0-9]{1,5})$/.exec(name)?.[1]
  return ext && ends.includes(ext.toLowerCase()) ? name : `${name}.${ends[0]}`
}

/** The files a paste attaches: those on the clipboard, unless it holds text of its own (a spreadsheet's cells come with
 *  a picture of them; a file copied in a file manager, with its name). */
export function pastedFiles(files, text) {
  const list = [...(files || [])], s = String(text ?? '').trim()
  return list.length && (!s || s === list.map((f) => f.name).join('\n')) ? list : []
}

// MARK: Kept on the phone (saved.js stores the last board and the recent chats; these decide what and when)

export const SAVED_CHATS = 20
export const SAVED_MAX_AGE = 30 * 24 * 3600 * 1000 // ms

/** Every card id on a board, at any depth (cards sit in workspaces, groups, bots and runs). */
export function cardIds(board) {
  const ids = new Set()
  const walk = (x) => {
    if (Array.isArray(x)) { for (const y of x) walk(y); return }
    if (!x || typeof x !== 'object') return
    if (x.kind === 'card' && x.id) ids.add(x.id)
    for (const y of Object.values(x)) if (y && typeof y === 'object') walk(y)
  }
  walk(board)
  return ids
}

/** Whether the engine's state shows every card (List or Projects, loaded, no pill on, no search, every machine and
 *  profile): only then does a card missing from it mean the card is gone. */
export function showsAll(state) {
  const h = state?.header, b = state?.board
  if (!h || !b?.loaded || !['list', 'projects'].includes(b.view)) return false
  const pills = [...(b.pills?.status || []), ...(b.pills?.scope || [])]
  return !h.search && !h.machines?.picked && !state.profiles?.active && !pills.some((p) => p.on)
}

/** The saved chats to drop (`saved`: `[{ key, openedAt }]`): not opened for 30 days, no longer on the board (`cards`,
 *  a Set of card ids, or null when the board can't tell), and the oldest beyond the 20 most recently opened. */
export function chatsToDrop(saved, { now = Date.now(), cards = null, max = SAVED_CHATS, maxAge = SAVED_MAX_AGE } = {}) {
  const drop = [], keep = []
  for (const s of saved) { if (now - s.openedAt <= maxAge && (!cards || cards.has(s.key))) keep.push(s); else drop.push(s.key) }
  keep.sort((a, b) => b.openedAt - a.openedAt)
  for (const s of keep.slice(max)) drop.push(s.key)
  return drop
}

/** What the phone keeps of an open chat: the newest page the stream sent and what came after it (not the older pages
 *  scrolled in), as text: no tool output or diffs (file contents); images stay as the paths they load from. */
export function chatToSave(chat) {
  const min = chat.top?.minSeq ?? -Infinity
  const items = [...chat.items.values()].filter((it) => !(it.seq < min)).map((it) => {
    const { output, ...rest } = it
    if (output != null) rest.truncated = true // Show full output fetches it, once connected
    if (rest.edits) rest.edits = rest.edits.map((e) => ({ ...e, patch: '' }))
    return rest
  })
  return { items, askers: chat.askers, epoch: chat.epoch ?? null, oldest: chat.top?.oldest ?? chat.oldest ?? null, hasOlder: !!(chat.top?.hasOlder ?? chat.hasOlder), minSeq: Number.isFinite(min) ? min : null }
}

/** A saved chat as the open chat's items, on screen until the stream's first frame joins them (merged by id). */
export function restoreChat(chat, saved) {
  chat.items = new Map(saved.items.map((it) => [it.id, it]))
  chat.askers = saved.askers || []
  chat.epoch = saved.epoch ?? saved.oldest?.epoch ?? null
  chat.oldest = saved.oldest
  chat.hasOlder = saved.hasOlder
  chat.top = { oldest: saved.oldest, hasOlder: saved.hasOlder, minSeq: saved.minSeq ?? -Infinity }
  return chat
}

/** "Offline · saved 5 min ago": the board or chat on screen is the saved copy from `savedAt`. `t` translates. */
export const offlineLabel = (t, savedAt, now = Date.now()) => t('Offline · saved %@', agoLabel(t, savedAt, now))

/** "just now", "5 min ago", "3 h ago", "2 d ago". */
export function agoLabel(t, at, now = Date.now()) {
  const m = Math.floor(Math.max(0, now - at) / 60000)
  return m < 1 ? t('just now') : m < 60 ? t('%d min ago', m) : m < 1440 ? t('%d h ago', Math.floor(m / 60)) : t('%d d ago', Math.floor(m / 1440))
}

// MARK: The full-screen editor

/** Whether the composer offers the full-screen editor: its text takes more than 3 lines (`contentHeight` is the field's
 *  scrollHeight, `padding` its vertical padding, `lineHeight` in px). */
export const wantsExpand = (contentHeight, lineHeight, padding = 0, lines = 3) =>
  lineHeight > 0 && contentHeight - padding > lineHeight * (lines + 0.5)

/** The editor's box over the visual viewport (what the on-screen keyboard leaves), in whole px. */
export const editorBox = (vv) => ({ top: Math.round(vv?.offsetTop || 0), height: Math.round(vv?.height || 0) })

// MARK: The file viewer's image (viewer.js): a scale `s` (1 to 6), then a translation in px, from the stage's corner.

/** `st` zoomed to `s` about the point `at` of a w×h stage (that point stays under the finger), kept covering the stage. */
export function viewerZoom(st, s, at, w, h) {
  const k = Math.min(6, Math.max(1, s))
  const cx = (at.x - st.x) / st.s, cy = (at.y - st.y) / st.s
  return viewerClamp({ s: k, x: at.x - cx * k, y: at.y - cy * k }, w, h)
}

/** `st` moved by dx, dy, kept covering the stage (an unzoomed image doesn't move). */
export const viewerPan = (st, dx, dy, w, h) => viewerClamp({ s: st.s, x: st.x + dx, y: st.y + dy }, w, h)

export const viewerClamp = (st, w, h) => ({ s: st.s, x: Math.min(0, Math.max(w - w * st.s, st.x)), y: Math.min(0, Math.max(h - h * st.s, st.y)) })

/** Where a sideways swipe on an image at fit (`s` 1) goes in the chat's set: 1 the next image, -1 the one before, 0
 *  stays (too short and slow, more down than sideways, or zoomed in, where a drag pans). `ms`: how long it took. */
export function viewerSwipe(dx, dy, ms, s) {
  if (s > 1 || Math.abs(dx) < Math.abs(dy) * 1.5) return 0
  return Math.abs(dx) >= 80 || (Math.abs(dx) >= 30 && ms < 250) ? (dx < 0 ? 1 : -1) : 0
}

/** The image `step` away from `i` in a set of `n`, or -1 past either end (no wrapping, as in Orca). */
export const viewerStep = (i, n, step) => (i + step >= 0 && i + step < n ? i + step : -1)

/** Whether the host would refuse to send queued message `q` now: a usage limit holds it (`limitHeld`) until a time the host names
 *  for this very cut. One for another agent isn't held back by this agent's limit. */
export function limitHolds(q, cut, published, agent, now = Date.now()) {
  const pub = limitFor(published, cut)
  return !!(q.limitHeld && pub && now < (pub.continueAt ?? cut.resetsAt) && !(q.targetAgent && agent && q.targetAgent !== agent))
}

/** When the limit card next changes by itself (ms), or null. */
export const limitNext = (cut, published, now = Date.now()) => {
  const pub = limitFor(published, cut), next = [cut?.resetsAt, pub?.continueAt, pub?.switchResetAt].filter((at) => at > now)
  return next.length ? Math.min(...next) : null
}

// MARK: The composer's two states (as Orca mobile's): collapsed, one row (+, the field, Send), while it is empty and
// unfocused; expanded, the field over a toolbar (+, the model chip, Copy all, Clear, Send), while it is focused or
// holds anything (text, attachments, a quote on offer).

/** Whether the composer shows expanded. */
export const composerOpen = ({ focused = false, text = '', attachments = 0, quoting = false } = {}) =>
  !!(focused || text || attachments > 0 || quoting)

// MARK: Quotes in the composer (as Orca's Quote: the selected text after the draft, every line `> `)

/** `selected` appended to `draft` as a Markdown quote: a blank line after the draft's text (its trailing blanks
 *  dropped), every line prefixed with `> ` (a blank line is `>`), then an empty line for the caret, so what is typed
 *  next is not part of the quote. Returns the new text and the caret (its end); null when nothing is selected. */
export function appendQuote(draft, selected) {
  const sel = String(selected ?? '').trim()
  if (!sel) return null
  const quote = sel.split(/\r\n|[\r\n\u2028\u2029]/).map((l) => (l.trim() ? `> ${l}` : '>')).join('\n') + '\n\n'
  const kept = String(draft ?? '').trimEnd()
  const text = kept ? `${kept}\n\n${quote}` : quote
  return { text, caret: text.length }
}

/** Whether a line of the composer reads as a quote (Markdown's `>`, up to 3 spaces in). */
export const isQuoteLine = (line) => /^ {0,3}>/.test(line)

/** The composer's backdrop: the text one line per `div`, quote lines marked and the picked mentions (`hits`, from
 *  mentionHits) drawn as chips, so it wraps as the field does; null when there is neither (the field then draws its own
 *  text). */
export function quoteMarks(text, hits = []) {
  const src = String(text ?? ''), lines = src.split('\n')
  if (!hits.length && !lines.some(isQuoteLine)) return null
  let pos = 0, h = 0
  return lines.map((l) => {
    const end = pos + l.length
    let html = '', at = pos
    for (; h < hits.length && hits[h].start < end; h++) {
      html += `${escapeHtml(src.slice(at, hits[h].start))}<span class="mention">${escapeHtml(src.slice(hits[h].start, hits[h].end))}</span>`
      at = hits[h].end
    }
    html += escapeHtml(src.slice(at, end))
    pos = end + 1
    return `<div${isQuoteLine(l) ? ' class="q"' : ''}>${html || '<br>'}</div>`
  }).join('')
}

// MARK: @ mentions (docs/phone.md, "Mentions"). The field shows each pick as its label ("@MCP Developer") and edits it
// as one unit; what is sent (and kept in the draft) is the pick's text: an agent session as
// `@<title> (orca_session_id:<id>)`, which the receiving agent reads as that session's address, a bot as Orca's own
// `[Bot: <name>](bot:<id>)` and one of its chats as `[Bot: <name>](bot-chat:<bot>/<chat>)`, which the bot's host
// explains to the agent.

/** An agent's title as its mention holds it: one line, without the brackets and `@` that end the mention. */
const mentionName = (s) => cutAt(String(s ?? '').replace(/[()[\]@\s]+/g, ' ').trim(), 80)
const BOT_TOKEN = /\[Bot: ((?:\\[\\[\]]|[^\\[\]\n])+)\]\((?:bot:([\w-]+)(?:@(?:client:[\w-]+|[\w.~%-]+))?|bot-chat:([\w-]+)\/([\w-]+))\)/g
/** A code span (its text in group 6) or a picked bot, whichever opens first. */
const CODE_OR_BOT = new RegExp(`${BOT_TOKEN.source}|(\`+)([^\`]|[^\`][\\s\\S]*?[^\`])\\5(?!\`)`, 'g')
const SESSION_TOKEN = /(?<=^|\s)@([^\s@()[\]](?:[^@()[\]\n]{0,78}[^\s@()[\]])?) \((orca_session_id:[\w-]+)\)/g
const botLabel = (name, chatId, chatTitle) => `@${name}${chatId ? ` › ${chatTitle || `chat ${chatId.slice(0, 6)}`}` : ''}`

/** A picked row as `{label, text}`: what the field shows and what the message carries. Rows: `{kind: 'agent', name,
 *  ref}`, `{kind: 'bot', id, name, address?, chat?: {id, title}}` (`address`: another computer's bot, as Orca names it from
 *  this chat). null for a row it can't address. */
export function mentionPick(row) {
  if (row?.kind === 'agent') {
    const name = mentionName(row.name)
    return name && /^orca_session_id:[\w-]+$/.test(row.ref || '') ? { label: `@${name}`, text: `@${name} (${row.ref})` } : null
  }
  if (row?.kind !== 'bot' || !/^[\w-]+$/.test(row.id || '') || (row.chat && !/^[\w-]+$/.test(row.chat.id || ''))) return null
  const name = String(row.name ?? '').replace(/\n/g, ' ')
  const target = row.chat ? `bot-chat:${row.id}/${row.chat.id}` : row.address || `bot:${row.id}`
  if (!/^bot(-chat)?:[\w/-]+(@(client:[\w-]+|[\w.~%-]+))?$/.test(target)) return null
  return { label: botLabel(name, row.chat?.id, row.chat?.title), text: `[Bot: ${name.replace(/[\\[\]]/g, '\\$&')}](${target})` }
}

/** Where the picks' labels sit in `text`: `[{start, end, pick}]` in order, each pick used once (the first label in the
 *  text takes the first pick with that label); longer labels first, so "@MCP Developer" is not "@MCP". */
export function mentionHits(text, picks = []) {
  if (!picks.length) return []
  const byLabel = new Map()
  for (const p of picks) byLabel.set(p.label, [...(byLabel.get(p.label) || []), p])
  const re = new RegExp([...byLabel.keys()].sort((a, b) => b.length - a.length).map((l) => l.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|'), 'g')
  const hits = []
  for (const m of String(text ?? '').matchAll(re)) {
    const pick = byLabel.get(m[0])?.shift()
    if (pick) hits.push({ start: m.index, end: m.index + m[0].length, pick })
  }
  return hits
}

/** The message `text` stands for: each picked label replaced by its pick's text. */
export function expandMentions(text, picks = []) {
  let out = '', at = 0
  for (const h of mentionHits(text, picks)) { out += text.slice(at, h.start) + h.pick.text; at = h.end }
  return out + String(text ?? '').slice(at)
}

/** The picks whose labels are still in `text` (an edit that removed one drops it). */
export const livePicks = (text, picks = []) => mentionHits(text, picks).map((h) => h.pick)

/** A message (a draft, a failed send given back) as the field shows it: each mention as its label, and the picks.
 *  `chatTitle(id)`: a bot's chat's title when known (else Orca's "chat <id>"). */
export function collapseMentions(text, chatTitle) {
  const picks = []
  const out = String(text ?? '').replace(BOT_TOKEN, (m, name, bot, chatBot, chat) => {
    picks.push({ label: botLabel(name.replace(/\\(.)/g, '$1'), chat, chat && chatTitle?.(chat)), text: m })
    return picks.at(-1).label
  }).replace(SESSION_TOKEN, (m, name) => { picks.push({ label: `@${name}`, text: m }); return `@${name}` })
  // The bot tokens were collapsed first: put the picks back in the text's order.
  return { text: out, picks: mentionHits(out, picks).map((h) => h.pick) }
}

/** An edit (`prev` → `next`) that cut into a picked label removes the whole label: the new text and caret, else null. */
export function mentionEdit(prev, next, picks = []) {
  let a = 0
  const max = Math.min(prev.length, next.length)
  while (a < max && prev[a] === next[a]) a++
  let b = 0
  while (b < max - a && prev[prev.length - 1 - b] === next[next.length - 1 - b]) b++
  const cut = prev.length - b
  if (cut <= a) return null
  const hit = mentionHits(prev, picks).filter((h) => h.start < cut && h.end > a && (h.start < a || h.end > cut))
  if (!hit.length) return null
  const lo = Math.min(a, hit[0].start), hi = Math.max(cut, hit.at(-1).end), typed = next.slice(a, next.length - b)
  return { text: prev.slice(0, lo) + typed + prev.slice(hi), caret: lo + typed.length }
}

/** The `@` being typed at the caret (at the start or after a space, on one line, not a pick already): `{start, query}`. */
export function mentionAt(text, caret, picks = []) {
  const before = String(text ?? '').slice(0, caret), at = before.lastIndexOf('@')
  if (at < 0 || (at > 0 && !/\s/.test(before[at - 1]))) return null
  const query = before.slice(at + 1)
  if (query.length > 60 || query.includes('\n') || /^\s/.test(query)) return null
  return mentionHits(text, picks).some((h) => at >= h.start && at < h.end) ? null : { start: at, query }
}

const fold = (s) => String(s ?? '').toLowerCase().normalize('NFD').replace(/\p{M}/gu, '')
const words = (s) => fold(s).split(/[^\p{L}\p{N}]+/u).filter(Boolean)

/** Whether every word typed starts a word of `text` ("mcp dev" finds "MCP Developer"). */
export function mentionMatch(text, query) {
  const typed = words(query)
  if (!typed.length) return true
  const has = words(text)
  return typed.every((w) => has.some((h) => h.startsWith(w)))
}

/** The `@` list for `query`: `[{kind, rows}]` for Agents (picked lately first, then the latest activity), Bots (by name
 *  before by purpose, then picked lately, then the host's order) and Files (the host's order; none for a query with a
 *  space), agents and files at most `max` rows; empty groups left out. `recent`: the rows' keys picked lately, newest first. */
export function mentionGroups(m, query, recent = [], files = [], max = 8) {
  const seen = (key) => { const i = recent.indexOf(key); return i < 0 ? recent.length : i }
  const agents = (m?.agents || []).filter((a) => mentionMatch(a.name, query))
    .sort((a, b) => seen(`agent:${a.ref}`) - seen(`agent:${b.ref}`) || b.at - a.at)
  const bots = (m?.bots || []).map((b, i) => ({ b, i, byName: mentionMatch(b.name, query) }))
    .filter((x) => x.byName || (x.b.purpose && mentionMatch(x.b.purpose, query)))
    .sort((x, y) => (y.byName - x.byName) || seen(`bot:${x.b.id}`) - seen(`bot:${y.b.id}`) || x.i - y.i).map((x) => x.b)
  return [
    { kind: 'agent', rows: agents.slice(0, max).map((a) => ({ kind: 'agent', ...a })) },
    { kind: 'bot', rows: bots.map((b) => ({ kind: 'bot', ...b })) },
    { kind: 'file', rows: /\s/.test(query) ? [] : files.slice(0, max).map((path) => ({ kind: 'file', path })) },
  ].filter((g) => g.rows.length)
}

/** A picked key in front of the recent ones (at most 30). */
export const rememberMention = (recent, key) => [key, ...(recent || []).filter((k) => k !== key)].slice(0, 30)

/** The chip a sent message shows for a mention's text (`spans()`, below). */
/** The command or skill a person's message opens with (`/review the diff`; Codex's `$skill` too), or null: a path isn't one.
 *  shortcut: Orca also marks the chat's skills named further on; that needs the chat's list, read only when its sheet opens. */
export const leadingCommand = (text, agent) => /^(?:\/\p{L}|\$\p{Ll})[\p{L}\p{N}_:.-]{0,199}(?![^\s,;!?)])/u.exec(String(text ?? ''))?.[0]
  .replace(/[.:]+$/, '').replace(/^\$.*/, (s) => (agent === 'codex' ? s : '')) || null

const mentionChip = (label, title) => `<span class="mention"${title ? ` title="${escapeHtml(title)}"` : ''}>${escapeHtml(label)}</span>`

/** `#settings` → `{ screen: null }`, `#settings/<screen>` → `{ screen }`, anything else null. */
export function settingsOfHash(hash) {
  const m = String(hash || '').match(/^#settings(?:\/([\w-]+))?\/?$/)
  return m ? { screen: m[1] || null } : null
}

// MARK: Pending sends: a message shows in the transcript the moment Send is tapped, dimmed, until the host's copy arrives.

/** Orca's reference to a file in a message (`@path`, quoted when the path has spaces). Mirrors the engine's fileReference. */
export const fileRef = (path) => (!/\s/.test(path) && !path.includes('@') && !/^["']/.test(path) ? `@${path}` : path.includes('"') ? `@'${path}'` : `@"${path}"`)

/** The message the engine sends for `text` and the picked files (the same text the host echoes back). */
export const sentText = (text, files = []) => files.length ? (text.trim() ? `${text}\n` : '') + files.map(fileRef).join(' ') : text

/** A send in flight: what Send took (`text`, `files`, `images`, the `attach` objects to give back on failure) and the
 *  user messages and queued ids the chat held then (`known`), so only a newer copy settles it. */
export function newPending(id, chat, { text, files = [], images = [], attach = [] }, now = Date.now()) {
  const known = new Set([...chat.items.values()].filter((it) => it.kind === 'message' && it.role === 'user').map((it) => it.id))
  for (const q of chat.queued || []) known.add(q.id)
  return { id, text, files, images, attach, known, at: now, state: 'sending' }
}

/** The transcript item that shows a pending send (it sorts after everything the host holds). */
export const pendingItem = (p, n = 0) => ({ id: p.id, kind: 'message', role: 'user', text: sentText(p.text, p.files), images: p.images, pending: p.state, seq: Number.MAX_SAFE_INTEGER, idx: n, at: p.at })

const same = (sent, got) => {
  const a = String(sent).trim(), b = String(got ?? '').trim()
  return a === b || (!!a && b.startsWith(a))
}

/** The pendings still waiting once `chat`'s items and queue are read: each sending one is settled by the first newer
 *  user message (or queued one) that carries its text (a send of files only, or of images the host accepted: any newer one); a failed one stays. */
export const PENDING_TTL = 120_000 // ms an accepted send waits for its copy before the dimmed one goes away
export function settlePending(pending, chat, now = Date.now()) {
  const taken = new Set()
  const fresh = [...chat.items.values(), ...(chat.queued || [])].filter((it) => (it.kind === 'message' ? it.role === 'user' : !it.kind))
  return pending.filter((p) => {
    if (p.state !== 'sending') return true
    if (p.ok && now - p.at > PENDING_TTL) return false
    const hit = fresh.find((it) => !p.known.has(it.id) && !taken.has(it.id) && (!p.text.trim() || same(p.text, it.text) || (p.ok && p.images.length)))
    if (hit) taken.add(hit.id)
    return !hit
  })
}

/** After a failed send: put the text back when the field is empty (`restore`), otherwise the failure stays on the
 *  transcript with a Restore button (`keep`), so what was typed since is never overwritten. */
export const failedSend = (field) => (String(field ?? '').trim() ? 'keep' : 'restore')

/** The field after Restore: the failed text first, then what was typed meanwhile. */
export const restoredText = (failed, field) => (String(field ?? '').trim() ? `${failed}\n${field}` : failed)

// MARK: Edit and resend (docs/phone.md): the chat goes back to before one of the person's messages, whose text returns to
// the field. The rules and the words are Orca mobile's.

export const REWIND_CAP = 'agent-session.rewind.phone.v1', REWIND_FILES_CAP = 'agent-session.rewind-files.v1'

/** The ids of the messages that offer Edit: the person's own that opened their turn (one steered into a running turn
 *  would take the turn's opener with it), after the last `/clear` or the end of a fork's copied history. Empty where the
 *  host or the agent can't rewind, and in a group member's chat. */
export function rewindTargets(chat) {
  const ids = new Set()
  if (!chat.header?.caps?.includes(REWIND_CAP) || !chat.options?.rewind || groupMember(chat.header)) return ids
  const items = [...chat.items.values()]
  const floor = items.filter((it) => it.rewindFloor).sort(order).at(-1)
  // Messages that came along from another computer (`inheritedThrough`) were never in this agent's session.
  for (const it of items) if (it.rewindable && !(it.seq <= chat.options.inheritedThrough) && (!it.turn || chat.items.get(it.turn)?.opener === it.id) && (!floor || order(it, floor) > 0)) ids.add(it.id)
  return ids
}

/** Why Edit waits, as a `rewindWords` reason, or null: the host refuses a rewind while anything runs, asks or is queued (a
 *  queued message that waits for the person, `held`, stays through one). */
export function rewindBlock(chat) {
  if (chat.rewinding) return 'pending'
  if (!chat.live || chat.reconnecting || chat.ended || !chat.epoch) return 'unavailable'
  return chatStatus([...chat.items.values()], chat.working) !== 'done' || chat.tasks?.length || chat.queued?.some((q) => !q.held) ||
    chat.pending?.some((p) => p.state === 'sending') ? 'busy' : null
}

/** What a rewind says, by Orca's reason (the host's refusal, or this phone's own). `left`: the folder a restore left partly
 *  done and its backup, where the host says. */
export function rewindWords(reason, t, left) {
  switch (reason) {
    case 'unsupported': return t("This chat can't go back to an earlier message.")
    case 'history-not-paginated': return t("This older Codex chat can't go back to an earlier message. Start a new chat to use Rewind to here.")
    case 'busy': return t('Available when chat is idle')
    case 'stale-epoch': return t('The conversation changed. Review the latest messages and try again.')
    case 'invalid-target': return t("The conversation can't go back to this message. Nothing was changed.")
    case 'history-limit': return t('This conversation is too long to go back in. Nothing was changed.')
    case 'provider-refused': return t("The agent couldn't go back to this message.")
    case 'proof-mismatch': return t("The agent's history didn't match this chat. Check the conversation before continuing.")
    case 'outcome-unknown': return t("Orca couldn't confirm whether the conversation went back to this message. Your message is back in the composer, and Orca checks the conversation before your next message is sent.")
    case 'unavailable': return t('Wait for the chat to finish connecting.')
    case 'timeout': return t("The chat didn't update after going back to this message. Reopen it to see the latest.")
    case 'pending': return t('Wait for the conversation to go back to the earlier message.')
    case 'checkpoint-unavailable': return t('The file snapshot for this message is no longer available. Nothing was changed.')
    case 'workspace-busy': return t('Another chat is active in this workspace. Stop it first to rewind files, or keep file changes.')
    case 'git-index-locked': return t('Git is busy in this workspace (.git/index.lock is held). Wait for the other Git operation to finish and try again.')
    case 'file-restore-failed': return t('Orca could not restore the workspace files for this message. Nothing was changed.')
    case 'files-failed': return t('Chat was rewound, but workspace files could not be restored. File changes on disk were kept.')
    case 'files-kept': return t("Some files were kept because Orca couldn't tell whether they were there before this message.")
    case 'folder-changed': return t("Orca can't confirm this path still leads to the folder the snapshot was taken in. Nothing was changed.")
    case 'folder-unverified': return t("Orca couldn't check where this drive leads. Nothing was changed. Try again. If this keeps happening, restart or update Orca.")
    case 'files-partial': return left ? t('Chat was rewound, but the files in %@ may be only partly restored. A backup of your previous files was kept in %@.', left.folder, left.backupDir) : t('Chat was rewound, but workspace file restore and rollback did not finish cleanly. A backup of your previous files was kept on disk.')
    default: return t("Orca couldn't go back to this message. Check the conversation before continuing.")
  }
}

/** Why the files can't go back with the chat, under the switch (`chat.rewindCheck`'s reason). */
export function rewindFilesWords(reason, t) {
  switch (reason) {
    case 'non-git': return t('This folder is not a Git repository.')
    case 'folder-changed': return t("Orca can't confirm this path still leads to the folder the snapshot was taken in.")
    case 'folder-unverified': return t("Orca couldn't check where this drive leads. Try again. If this keeps happening, restart or update Orca.")
    case 'workspace-busy': return t('Another chat is active in this workspace. Stop it first to rewind files.')
    case 'capture-failed': return t('The file snapshot for this message could not be saved.')
    case 'no-checkpoint': return t('No file snapshot was saved for this message.')
    default: return t('The file snapshot for this message is no longer available.')
  }
}

/** The field once a message comes back to it: after what is typed there, never twice, and in the place of a lone
 *  `/clear`, `/compact` or `/new` (words after one would read as its own). */
export function returnedText(draft, text) {
  const kept = String(draft ?? '').trimEnd(), back = text.trimEnd()
  if (!back.trim()) return draft
  if (!kept || /^\/(clear|compact|new)$/i.test(kept.trim())) return text
  return kept === back || kept.endsWith(`\n\n${back}`) ? draft : `${kept}\n\n${text}`
}

/** What a sent message gives back: its words without the marks and paths of its attachments, and those as the composer
 *  holds them (already on the chat's computer). `cards`: the tasks whose records it carries are attachments too. */
export function returnedMessage(it, pasted, cards = false) {
  const { text: said, records } = cards ? splitRecords(it.text) : { text: it.text, records: [] }
  const { text, attachments } = splitAttachments(said, pasted, it.images?.length)
  return { text, attach: [...records.map((r) => ({ task: r.id, name: r.title, text: r.text })), ...(it.images || []).map((path) => ({ path, name: path.split(/[\\/]/).at(-1), image: true })), ...attachments.map((a) => ({ ...a, image: false }))] }
}

// MARK: The Inbox (inbox.js; docs/inbox.md)

/** Markdown as plain text for a row's few lines: fences, headings, quotes, list markers, table rules, emphasis and
 *  link targets go; a table row reads its cells joined with " · "; blank lines fold. */
export function plainText(src) {
  return String(src ?? '').replace(/\r\n?/g, '\n')
    .replace(new RegExp(ALERT, 'gim'), '')
    .replace(/^[ \t]{0,3}(`{3,}|~{3,}).*$/gm, '')
    .replace(/!\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
    .replace(/^[ \t]{0,3}#{1,6}[ \t]+/gm, '')
    .replace(/^[ \t]{0,3}>[ \t]?/gm, '')
    .replace(/^[ \t]*([-*_])([ \t]*\1){2,}[ \t]*$/gm, '')
    .replace(/^[ \t]*([-*+]|\d{1,9}[.)])[ \t]+/gm, '')
    .replace(/^[ \t]*\|?[ \t]*:?-{2,}:?[ \t]*(\|[ \t]*:?-{2,}:?[ \t]*)*\|?[ \t]*$/gm, '')
    .replace(/^[ \t]*\|(.*)\|[ \t]*$/gm, (_, r) => r.split('|').map((c) => c.trim()).filter(Boolean).join(' · '))
    .replace(/(\*\*|__)(\S(?:.*?\S)?)\1/g, '$2')
    .replace(/\*(\S(?:.*?\S)?)\*/g, '$1')
    .replace(/(^|\W)_(\S(?:.*?\S)?)_(?=\W|$)/g, '$1$2')
    .replace(/`([^`\n]+)`/g, '$1')
    .replace(/\n\s*\n+/g, '\n').trim()
}

/** The rows after an `inbox` line: `full` replaces them all, else `rows` replace theirs and `removed` go. */
export function applyInbox(rows, m) {
  if (m.full) rows.clear()
  for (const r of m.rows || []) rows.set(r.key, r)
  for (const k of m.removed || []) rows.delete(k)
  return rows
}

/** The chips, in order: Waiting on you, Not answered, Decisions, Plans, Finished, Archived. */
export const INBOX_CHIPS = ['waiting', 'unanswered', 'decision', 'plan', 'finished', 'archived']
/** A row in Waiting on you: its newest turn end is not finished (one state decides the group) and nothing of the
 *  person's followed it. */
export const waitsOnYou = (r) => !r.archived && !!r.turn && r.turn.state !== 'finished' && !r.turn.answeredAt
// An answered decision is no longer a decision to make: Decisions, Plans and Finished count only unanswered rows.
const open = (f) => (r) => !r.turn.answeredAt && f(r)
const CHIP_MATCH = { waiting: waitsOnYou, unanswered: open(() => true), decision: open((r) => r.turn.state === 'decision'),
  plan: open((r) => r.turn.state === 'plan'), finished: open((r) => r.turn.state === 'finished') }

/** The state a row's turn end shows: the AI/Orca state, or, once answered, `answered` (`working` when the board shows
 *  the conversation going again). The old state stays in the data. */
export const inboxShownState = (turn, working = false) => turn.answeredAt ? (working ? 'working' : 'answered') : turn.state
/** The Go ahead button: the AI analysis says a plain yes answers it, the row waits and its chat opens here. */
export const offersGoAhead = (r) => !!r?.chat && !!r.turn?.goAhead && waitsOnYou({ ...r, archived: false })
/** The AI card at the end of a chat: its row's newest turn end is not answered and the chat is not working (the
 *  board's or the chat's own state), the same rule that keeps the row's state pill. */
export const inboxCardShown = (r, chatWorking = false) => !!r?.turn && !r.turn.answeredAt && !r.working && !chatWorking

/** The brief a row shows: the conversation's (the engine sends it when it reflects the newest turn end), while the row
 *  is not answered (an answered row shows its message, dimmed). */
export const rowBrief = (r) => (r?.brief && r.turn && !r.turn.answeredAt ? r.brief : null)

/** A brief's effort, as its chip says it (through `t`). */
export const INBOX_EFFORT = { quick: 'Quick', decide: 'Decide', review: 'Review', outside: 'Outside the chat' }
/** "Quick · 1 min", "Outside the chat · 5 min", "Decide"; '' for no effort. */
export function effortLabel(t, b) {
  if (!b || !INBOX_EFFORT[b.effort]) return ''
  return [t(INBOX_EFFORT[b.effort]), b.minutes > 0 ? t('%d min', b.minutes) : ''].filter(Boolean).join(' · ')
}

/** What the Inbox shows: its chips (only those with rows, `on` the picked one), its groups and the badge's count.
 *  With a `plan` (the AI analysis's order; the caller passes it only while AI is on): Now (the rows that wait but the
 *  plan doesn't rank yet, newest first, then the plan's `now` in its order), Later, and No pending ask (`clear`,
 *  collapsed: the plan's `clear` rows, then every row that doesn't wait, newest first); `reasons` has the plan's reason
 *  per row. Without one: Waiting on you and For your information. A picked chip shows its rows alone, newest first;
 *  archived rows show only under Archived. */
export function inboxView(rows, chip = null, plan = null) {
  const newest = (a, b) => b.turn.at - a.turn.at
  const all = [...rows].filter((r) => r.turn).sort(newest)
  const live = all.filter((r) => !r.archived), archived = all.filter((r) => r.archived)
  const counts = Object.fromEntries(Object.entries(CHIP_MATCH).map(([k, f]) => [k, live.filter(f).length]))
  counts.archived = archived.length
  const chips = INBOX_CHIPS.filter((k) => counts[k] > 0).map((k) => ({ key: k, count: counts[k], on: k === chip }))
  const on = chips.some((c) => c.on) ? chip : null
  const reasons = new Map()
  let groups
  if (on) groups = [{ key: on, rows: on === 'archived' ? archived : live.filter(CHIP_MATCH[on]) }]
  else if (plan) {
    const waiting = new Map(live.filter(waitsOnYou).map((r) => [r.key, r]))
    const ranked = { now: [], later: [], clear: [] }
    for (const e of plan.order || []) {
      const r = waiting.get(e.row)
      if (!r || reasons.has(r.key) || !ranked[e.group]) continue
      reasons.set(r.key, e.reason || '')
      ranked[e.group].push(r)
    }
    groups = [{ key: 'now', rows: [...[...waiting.values()].filter((r) => !reasons.has(r.key)), ...ranked.now] },
      { key: 'later', rows: ranked.later },
      { key: 'clear', rows: [...ranked.clear, ...live.filter((r) => !waitsOnYou(r))], collapsed: true }].filter((g) => g.rows.length)
  } else groups = [{ key: 'waiting', rows: live.filter(waitsOnYou) }, { key: 'fyi', rows: live.filter((r) => !waitsOnYou(r)) }].filter((g) => g.rows.length)
  return { chips, groups, chip: on, waiting: counts.waiting, reasons }
}

/** "now", "5m", "3h", "2d" (the board's own short ages, through `t`). */
export function inboxAge(t, at, now = Date.now()) {
  const s = Math.max(0, (now - at) / 1000)
  return s < 60 ? t('now') : s < 3600 ? t('%dm', Math.floor(s / 60)) : s < 86400 ? t('%dh', Math.floor(s / 3600)) : t('%dd', Math.floor(s / 86400))
}

// MARK: Tasks (tasks.js; docs/tasks.md, docs/phone.md "Tasks")

/** The ledger's states, in the order a state is picked by hand. */
export const TASK_STATES = ['you', 'doing', 'todo', 'parked', 'done', 'dropped']
/** The states a row shows and the filter hides, in the list's order: `you` is two, `ask` (it asks the person something)
 *  and `stopped` (nobody works on it: the person's move). */
export const TASK_KINDS_SHOWN = ['ask', 'stopped', 'doing', 'todo', 'parked', 'done', 'dropped']
/** The state of a task, a history line or a comment: one given up comes as `done` with `dropped`, so a page that does not
 *  know it shows Done. Whatever asks if a task is over reads `state` alone. */
export const taskIn = (x) => (x.dropped ? 'dropped' : x.state)
export const taskShown = (x) => (x.state === 'you' ? (x.stopped ? 'stopped' : 'ask') : taskIn(x))
/** Finished tasks, done or dropped, stay in the list this long; a search finds the older ones too. */
export const TASKS_DONE_DAYS = 7
/** Without a change for this long, a task folds under its section's "older" line. */
export const TASKS_OLD_DAYS = 3
/** What a phone hides until the person picks. */
export const TASKS_HIDDEN = ['done', 'dropped']
const FOLDED = ['todo', 'parked', 'done', 'dropped']

/** The last change of any kind (an engine from before `changedAt`: when it was last mentioned). */
export const taskChanged = (x) => x.changedAt ?? x.touchedAt
/** Newest change first; the id breaks a tie, so the order is the same every time. */
const byChange = (a, b) => taskChanged(b) - taskChanged(a) || (a.id < b.id ? -1 : 1)
/** Left behind: nobody works on it and nothing changed for `TASKS_OLD_DAYS`. A task service's stopped ones are that by definition,
 *  so they stay in sight. */
export const taskOld = (x, now = Date.now()) => !(x.number && x.stopped) && x.state !== 'done' && x.state !== 'doing' && now - taskChanged(x) >= TASKS_OLD_DAYS * 86_400_000

/** `#task=<id>` → the task's id, else null. */
export const taskOfHash = (hash) => { try { return String(hash || '').startsWith('#task=') ? decodeURIComponent(hash.slice(6)) || null : null } catch { return null } }
/** `#old=<kind>` → which old tasks to go through (`ask`, `stopped`, `todo`, `parked`), else null. */
export const oldOfHash = (hash) => { const k = String(hash || '').startsWith('#old=') ? hash.slice(5) : ''; return TASK_KINDS_SHOWN.includes(k) ? k : null }

/** The tasks after a `tasks` line: `full` replaces them all, else `tasks` replace theirs and `removed` go. */
export function applyTasks(tasks, m) {
  if (m.full) tasks.clear()
  for (const x of m.tasks || []) tasks.set(x.id, x)
  for (const id of m.removed || []) tasks.delete(id)
  return tasks
}

/** A chat's tasks (`key`: its card), whatever its part in them: the `open` ones, in progress first, then the last change
 *  first; the `done` ones, dropped too; `asks`: one of the open waits on the person's answer. */
export function chatTasks(tasks, key) {
  const all = [...tasks].filter((x) => x.chats.some((c) => c.cardId === key)).sort(byChange)
  const open = all.filter((x) => x.state !== 'done').sort((a, b) => (b.state === 'doing') - (a.state === 'doing'))
  return { open, done: all.filter((x) => x.state === 'done'), asks: open.some((x) => taskShown(x) === 'ask') }
}

/** What the Tasks tab shows of the engine's tasks (already the board's profile's), the last change first everywhere.
 *  - `view`: `recent`, one flat list (`rows`); `state`, a section per state; `project`, a group per project, the one the
 *    person last acted in first.
 *  - Filters, the same in the three: `hidden` (the states left out, of `TASK_KINDS_SHOWN`), `projects` (only these; none:
 *    all) and `query` (every word in the title, the project, what is expected or the status; it also finds finished
 *    tasks, hidden or older than `TASKS_DONE_DAYS`).
 *  - `states` and `projects`: each choice with its count under the other filters. `filtered`: a filter is set (not the
 *    search). `shown` of `total` tasks.
 *  - `groups`: by state, `{state, count, parts, fold, shut}`: a part per kind (Waiting on you has two, the asks first),
 *    `{kind, count, rows, older, open}`, `older` folded unless `open`; by project, `{project, count, counts, rows, shut}`.
 *    `folds` is what the person folded or opened: a state, `older:<kind>`, `project:<name>`. A search folds nothing.
 *  - `waiting`: the tab's badge, the asks alone, whatever is filtered. */
export function tasksView(tasks, { view = 'recent', hidden = TASKS_HIDDEN, projects = [], query = '', folds = {}, now = Date.now() } = {}) {
  const plain = (s) => String(s ?? '').normalize('NFD').replace(/\p{M}/gu, '').toLowerCase()
  const words = plain(query).split(/\s+/).filter(Boolean), search = words.length > 0
  const all = [...tasks].sort(byChange)
  const found = search ? all.filter((x) => { const s = plain([x.title, x.project, x.expects, x.status].join(' ')); return words.every((w) => s.includes(w)) })
    : all.filter((x) => x.state !== 'done' || now - x.stateAt < TASKS_DONE_DAYS * 86_400_000)
  const off = new Set(search ? hidden.filter((k) => !TASKS_HIDDEN.includes(k)) : hidden), only = new Set(projects)
  const inState = (x) => !off.has(taskShown(x)), inProject = (x) => !only.size || only.has(x.project)
  const tally = (rows, key) => rows.reduce((m, x) => m.set(key(x), (m.get(key(x)) || 0) + 1), new Map())
  const perKind = tally(found.filter(inProject), taskShown), perProject = tally(found.filter(inState), (x) => x.project)
  const rows = found.filter((x) => inState(x) && inProject(x))
  let groups = []
  if (view === 'state') {
    groups = TASK_STATES.map((state) => {
      const parts = TASK_KINDS_SHOWN.map((kind) => ({ kind, all: rows.filter((x) => taskIn(x) === state && taskShown(x) === kind) })).filter((p) => p.all.length)
        .map(({ kind, all }) => {
          const old = (x) => !search && taskOld(x, now)
          return { kind, count: all.length, rows: all.filter((x) => !old(x)), older: all.filter(old), open: !!folds[`older:${kind}`] }
        })
      return { state, count: parts.reduce((n, p) => n + p.count, 0), parts, fold: !search, shut: !search && (folds[state] ?? FOLDED.includes(state)) }
    }).filter((g) => g.count)
  } else if (view === 'project') {
    const by = new Map()
    for (const x of rows) by.has(x.project) ? by.get(x.project).push(x) : by.set(x.project, [x])
    const last = new Map([...by].map(([p, r]) => [p, Math.max(...r.map((x) => x.actedAt ?? x.askedAt ?? 0))]))
    groups = [...by].map(([project, rows]) => {
      const n = tally(rows, taskShown)
      return { project, count: rows.length, counts: TASK_KINDS_SHOWN.filter((k) => n.has(k)).map((kind) => ({ kind, count: n.get(kind) })), rows, shut: !search && !!folds[`project:${project}`] }
    }).sort((a, b) => last.get(b.project) - last.get(a.project) || (a.project < b.project ? -1 : 1))
  }
  return {
    rows, groups, total: found.length, shown: rows.length,
    states: TASK_KINDS_SHOWN.map((kind) => ({ kind, count: perKind.get(kind) || 0, on: !off.has(kind) })),
    // A picked project stays on the list with nothing in it, so it can be unpicked.
    projects: [...new Set([...found.map((x) => x.project), ...projects])].sort((a, b) => (perProject.get(b) || 0) - (perProject.get(a) || 0) || (a < b ? -1 : 1))
      .map((project) => ({ project, count: perProject.get(project) || 0, on: only.has(project) })),
    filtered: only.size > 0 || TASK_KINDS_SHOWN.some((k) => hidden.includes(k) !== TASKS_HIDDEN.includes(k)),
    waiting: all.filter((x) => taskShown(x) === 'ask').length,
  }
}

/** The task that may be the same as `x`: the engine marks the newer of the two. `{task, on}`: the other one, and the id
 *  of the one that carries the mark (`tasks.keepApart` takes it). */
export function taskTwin(tasks, x) {
  const all = [...tasks], other = all.find((o) => o.id === x.suggest)
  if (other) return { task: other, on: x.id }
  const from = all.find((o) => o.suggest === x.id)
  return from ? { task: from, on: from.id } : null
}

/** The tasks another can be merged with: its project's first, then the rest, open before finished, last touched first. */
export function mergeTargets(tasks, x) {
  const rank = (o) => (o.project === x.project ? 0 : 2) + (o.state === 'done' ? 1 : 0)
  return [...tasks].filter((o) => o.id !== x.id).sort((a, b) => rank(a) - rank(b) || b.touchedAt - a.touchedAt)
}

/** Each state's name, as one task's state; the two kinds of Waiting on you apart. */
export const TASK_STATE_NAME = { ask: 'Asks you something', stopped: 'Stopped, your move', you: 'Waiting on you', doing: 'In progress', todo: 'To do', parked: 'Parked', done: 'All done', dropped: 'Dropped' }
const TASK_MOVED = { you: 'Moved to Waiting on you', doing: 'Moved to In progress', todo: 'Moved to To do', parked: 'Moved to Parked', done: 'Moved to Done', dropped: 'Moved to Dropped' }

/** What a history line of a task service did, by its `what`. */
const SERVICE_DID = { created: 'Created', took: 'Taken up', noted: 'Noted', waits: 'Moved to Waiting on you', finished: 'Moved to Done', parked: 'Moved to Parked', dropped: 'Moved to Dropped', reopened: 'Reopened', renamed: 'Renamed', linked: 'Link added' }

/** One history line in words: `main` (the quote, or the fact) and `sub` (who, and what it changed). */
export function taskEventWords(e, t) {
  if (e.agent || e.what === 'noted') { // a task service's: the text, then what it did, who and where; without an agent, the person's comment
    const did = t(SERVICE_DID[e.what] || 'Noted')
    const text = e.what === 'linked' ? e.text.replace(/^https:\/\/github\.com\/[^/]+\/[^/]+\/pull\/(\d+).*$/, 'PR #$1').replace(/^https?:\/\//, '') : e.text
    return { main: text || did, quote: false, sub: e.agent ? [e.text && did, e.agent, e.computer].filter(Boolean).join(' · ') : t('You') }
  }
  const who = { person: 'You', agent: 'Agent', mail: 'Another agent', app: 'You, by hand', import: 'Imported' }[e.by]
  const quoted = ['person', 'agent', 'mail'].includes(e.by) && e.text ? `“${e.text}”` : ''
  const own = { merged: '%@ merged', released: '%@ released', handoff: 'Handed to “%@”', answered: '“%@” answered', failed: 'Worker “%@” failed', stopped: 'Worker “%@” was stopped', renamed: 'Renamed; it was “%@”', joined: '“%@” joined this task' }[e.what]
  const did = e.what === 'state' && e.state ? t(TASK_MOVED[taskIn(e)])
    : e.what === 'step' && e.step ? t(e.state === 'todo' ? 'Step reopened: %@' : 'Step done: %@', e.step) : ''
  // A worker Orca never titled.
  const bare = { failed: 'A worker failed', stopped: 'A worker was stopped' }[e.what]
  const main = own && e.text ? t(own, e.text) : bare ? t(bare) : quoted || (e.by !== 'app' && e.text) || did || (e.what === 'imported' ? t('Added from a list') : '')
  return { main, quote: !own && !!quoted, sub: [who && t(who), main === did ? '' : did].filter(Boolean).join(' · ') }
}

/** What became of the comment of history line `e`, a line each: what it changed, then whom it asked and what (`chat`: the
 *  asked chat's title). */
export function taskCommentWords(e, t, chat) {
  const c = e.comment
  if (e.what === 'noted') { // on a task service's: sent word for word, read by no model
    return [c.outcome === 'asked' ? t('Sent to “%@”', chat || t('Chat')) : t({ sending: 'Sending to the chat…', closed: 'Kept in the history. No chat of this task is open to get it.' }[c.outcome] || 'Kept in the history. The chat did not take it.')]
  }
  if (c.outcome === 'reading') return [t('Reading…')]
  if (c.outcome === 'sending') return [c.ask ? t('Asking the chat…') : t('Reading…')]
  if (c.outcome === 'unread') return [t({ key: 'Not read: the computer has no model key.', limit: 'Not read: the monthly limit was reached.' }[c.why] || 'Not read: the model did not answer.')]
  if (c.outcome === 'unsent') return [t('Not sent: the chat did not take the question. Nothing changed yet.')]
  const did = [c.state && t(TASK_MOVED[taskIn(c)]), ...c.steps.map((s) => t(!s.n ? 'Step added: %@' : s.done ? 'Step done: %@' : 'Step reopened: %@', s.title)),
    c.expects && t('Expected of you: %@', c.expects), c.status && t('Where it stands: %@', c.status)].filter(Boolean)
  if (c.outcome === 'asked') did.push(t('Asked “%@”: %@', chat || t('Chat'), c.ask))
  if (c.outcome === 'closed') did.push(t('Not asked: the chat is closed. The question was: %@', c.ask))
  return did.length ? did : [c.why ? t('Nothing changed: %@', c.why) : t('Nothing changed.')]
}

/** A link's state, in words; "" when a task service's has none known. */
export const linkState = (l, t) => l.state === '' ? '' : t({ open: 'open pull request', draft: 'draft', merged: 'merged', closed: 'closed', pending: 'not released yet', published: 'released' }[l.state] || 'unknown')

/** The chat Resume goes to, of those that open here: the one other chat at work on `x` now, else the one that last moved it, else
 *  one that worked on it, else the one it was asked in. undefined: none is on the board. */
export function resumeChat(x) {
  const here = x.chats.filter((c) => c.chat), works = here.filter((c) => c.role === 'works'), busy = works.filter((c) => c.waiting || c.working)
  const moved = x.history.map((e) => here.find((c) => c.id === e.chat)).find(Boolean)
  return busy.length === 1 ? busy[0] : moved ?? works.at(-1) ?? here[0]
}

/** The longest record: a screen or two on the phone, under 1,000 tokens for the agent. */
export const RECORD_MAX = 3000
/** The states as the person tells them to an agent. */
const RECORD_STATE = { ask: 'Waiting on me', stopped: 'Stopped', you: 'Waiting on me', doing: 'In progress', todo: 'To do', parked: 'Parked', done: 'All done', dropped: 'Dropped' }
/** The first line of task `x`'s record; the engine ties the turn to the task by it (`isTaskRecord`, TasksComment.swift). */
export const recordMark = (x, t) => `[${t('Tasks')} · tr-${x.id}]`

/** At most `max` characters, cut between words; a quote the engine had cut loses the piece of a word it ended in. */
export function cutWords(s, max) {
  const one = String(s ?? '').replace(/\s+/g, ' ').trim(), was = one.endsWith('…')
  if (!was && one.length <= max) return one
  const head = one.slice(0, max - 1).replace(/…$/, '')
  const whole = one.length > max && one[max - 1] === ' ' ? head : head.replace(/\s\S*$/, '')
  return `${whole.replace(/[\s,;:.]+$/, '')}…`
}

/** What the list has of task `x`, for the agent that goes on with it: the card of Resume, or (`fresh`) of a new chat, which
 *  also names the task's chats. Only data on its page; over `max` the older events, then his lines, the steps
 *  and the links between the first and the last are left out, and it says how many steps and links; then what is left is cut
 *  shorter. `n` of `of`: its place among the message's tasks; the first says what the records are, for all. */
export function taskRecord(x, t, { locale = 'en', fresh = false, max: most = RECORD_MAX, n: nth = 0, of = 1 } = {}) {
  if (x.number) return serviceRecord(x, t, { locale, fresh, max: most, nth, of })
  let wide = 1
  const cut = (s, max) => cutWords(s, Math.round(max * wide))
  const when = (at) => new Intl.DateTimeFormat(locale, { dateStyle: 'medium', timeStyle: 'short' }).format(at)
  const quote = (s, max) => `“${cut(s, max)}”`
  const past = [...x.history].reverse(), his = past.filter((e) => e.text && (e.by === 'person' || e.comment)), first = his[0] ?? past.find((e) => e.text)
  const line = (e) => {
    const who = { person: 'Me', app: 'Me', agent: 'Agent', mail: 'Another agent' }[e.by], state = e.comment ? taskIn(e.comment) : e.what === 'state' && taskIn(e)
    const said = e.comment || ['state', 'note', 'reply'].includes(e.what) ? e.text && quote(e.text, 300)
      : e.what === 'step' ? t(e.state === 'todo' ? 'Step reopened: %@' : 'Step done: %@', cut(e.step, 120)) + (e.text ? ` (${cut(e.text, 80)})` : '')
      : taskEventWords({ ...e, text: cut(e.text, 120) }, t).main
    return `- ${[when(e.at), who && t(who)].filter(Boolean).join(' · ')}${state ? ` → ${t(RECORD_STATE[state])}` : ''}${said ? `: ${said}` : ''}`
  }
  const more = (n) => (n > 0 ? [`- ${t('and %d more', n)}`] : [])
  const part = (title, rows) => (rows.length ? `${title}\n${rows.join('\n')}` : '')
  const open = x.steps.filter((s) => !s.done), done = x.steps.filter((s) => s.done), rest = past.filter((e) => e !== first && !his.includes(e))
  const build = (n) => {
    const keep = new Set([...done.slice(done.length - n.done), ...open.slice(0, n.open)])
    return [
      recordMark(x, t),
      `${t(fresh ? 'Let\'s go on with this task in a new chat.' : 'Let\'s go back to this task.')} ${nth ? '' : of > 1 ? t('This message has what my Tasks list knows of each of %d tasks. The list is kept from outside the chats and may be wrong or old: first tell me, task by task, whether it is right and what is really left. Then continue, and only with these tasks.', of) : t('Below is what my Tasks list has about it. The list is kept from outside the chats and may be wrong or old: first tell me whether it is right and what is really left. Then continue, and only with this task.')}`.trim(),
      `${t('Task: %@', cut(x.title, 200))}\n${t('State: %@', t(RECORD_STATE[taskShown(x)]))}`,
      part(t('What I asked:'), [first, ...his.slice(1).slice(Math.max(0, his.length - 1 - n.his))].filter(Boolean).map(line)),
      part(t('Steps, %d of %d done:', done.length, x.steps.length), [...x.steps.filter((s) => keep.has(s)).map((s) => `- [${s.done ? 'x' : ' '}] ${cut(s.title, 120)}${s.done && s.proof ? ` (${cut(s.proof, 80)})` : ''}`), ...more(x.steps.length - keep.size)]),
      part(t('Links:'), [...x.links.slice(x.links.length - n.links).map((l) => `- ${[l.ref, linkState(l, t), l.step && t('step %d', l.step)].filter(Boolean).join(', ')}${safeHref(l.url) && l.url.length <= 160 * wide ? `: ${l.url}` : ''}`.slice(0, Math.round(260 * wide))), ...more(x.links.length - n.links)]),
      [x.status && t('Where it stands: %@', cut(x.status, 300)), x.expects && t('Expected of me: %@', cut(x.expects, 400))].filter(Boolean).join('\n'),
      part(t('Last events:'), rest.slice(Math.max(0, rest.length - n.events)).map(line)),
      fresh && part(t('Its chats, which may be closed:'), [...x.chats.slice(0, 4).map((c) => `- ${[cut(c.title || t('Chat'), 80), cut(c.machine, 40)].filter(Boolean).join(' · ')}`), ...more(x.chats.length - 4)]),
      `[tr-${x.id}]`,
    ].filter(Boolean).join('\n\n')
  }
  const n = { events: 4, his: 3, done: Math.min(8, done.length), open: Math.min(12, open.length), links: Math.min(5, x.links.length) }
  const least = [['events', 2], ['done', 3], ['his', 1], ['links', 2], ['open', 4], ['events', 0], ['done', 0], ['his', 0], ['links', 1], ['open', 2]]
  let text = build(n)
  for (const [k, min] of least) while (text.length > most && n[k] > min) { n[k]--; text = build(n) }
  for (const w of [0.6, 0.35, 0.2]) if (text.length > most) { wide = w; text = build(n) }
  for (const k of ['links', 'open']) while (text.length > most && n[k] > 0) { n[k]--; text = build(n) }
  return text
}

/** The record of a task service's task: the agents keep it themselves, so the one that gets it takes it by its number. Over `max`
 *  the older entries and links are left out, then what is left is cut shorter. */
function serviceRecord(x, t, { locale, fresh, max, nth, of }) {
  const when = (at) => new Intl.DateTimeFormat(locale, { dateStyle: 'medium', timeStyle: 'short' }).format(at)
  const build = (events, links, wide) => {
    const cut = (s, n) => cutWords(s, Math.round(n * wide)), old = [...x.history.slice(0, events)].reverse(), more = x.links.length - links
    const line = (e) => { const w = taskEventWords(e, t); return `- ${[when(e.at), e.agent ? w.sub : t('Me')].filter(Boolean).join(' · ')}${e.text ? `: ${cut(e.text, 400)}` : ''}` }
    const part = (title, rows) => (rows.length ? `${title}\n${rows.join('\n')}` : '')
    return [
      recordMark(x, t),
      `${t(fresh ? 'Let\'s go on with this task in a new chat.' : 'Let\'s go back to this task.')} ${nth ? '' : of > 1 ? t('This message has %d tasks of the task service. Take each by its number there before you start, and keep it updated yourself: what you did, what you need from me, and when it is done. Work only on these tasks.', of)
        : t('Take it by its number, #%d, in the task service before you start, and keep it updated there yourself: what you did, what you need from me, and when it is done. Work only on this task.', x.number)}`.trim(),
      `${t('Task #%d', x.number)}: ${cut(x.title, 200)}\n${t('State: %@', t(RECORD_STATE[taskShown(x)]))}${x.project ? `\n${t('Project: %@', cut(x.project, 50))}` : ''}`,
      [x.status && t('Where it stands: %@', cut(x.status, 300)), x.expects && t('Expected of me: %@', cut(x.expects, 400))].filter(Boolean).join('\n'),
      part(t('Last events:'), old.map(line)),
      part(t('Links:'), [...x.links.slice(more).filter((l) => safeHref(l.url) && l.url.length <= 500 * wide).map((l) => `- ${l.url}`), ...(more ? [`- ${t('and %d more', more)}`] : [])]),
      `[tr-${x.id}]`,
    ].filter(Boolean).join('\n\n')
  }
  let events = Math.min(6, x.history.length), links = Math.min(5, x.links.length), text = build(events, links, 1)
  while (text.length > max && (events > 2 || links > 1)) text = build(events > 2 ? --events : events, links > 1 ? --links : links, 1)
  for (const wide of [0.6, 0.35, 0.2]) if (text.length > max) text = build(events, links, wide)
  while (text.length > max && events > 0) text = build(--events, links, 0.2)
  return text
}

// MARK: Tasks on a message (docs/phone.md, "Tasks on a message"): his words, then each task's record. On screen a record is a
// card: its two marked lines say which task it is, and its third paragraph the title and the state.

/** The most characters of a message with several tasks, and the least each record is worth sending with. */
export const TASKS_MESSAGE_MAX = 9000, RECORD_MIN = 1000

const RECORD_PART = /(?:^|\n)(\[[^\]\n]{1,40} · tr-([A-Za-z0-9-]{1,60})\]\n(?:[\s\S]*?\n\[tr-\2\](?=\n|$)|[\s\S]*$))/g

/** A message's own words and the records it carries: `{text, records: [{id, title, state, text}]}`. */
export function splitRecords(text) {
  const src = String(text ?? ''), records = [], said = []
  let at = 0
  for (const m of src.includes(' · tr-') ? src.matchAll(RECORD_PART) : []) {
    const [title, state] = (m[1].split('\n\n')[2] ?? '').split('\n').map((l) => l.replace(/^.*?: /, '').trim())
    records.push({ id: m[2], title: title || '', state: state || '', text: m[1] })
    said.push(src.slice(at, m.index))
    at = m.index + m[0].length
  }
  if (!records.length) return { text: src, records }
  return { text: [...said, src.slice(at)].map((s) => s.replace(/^\s*\n|\s+$/g, '')).filter(Boolean).join('\n\n'), records }
}

/** Several messages (`{text, attach}`, in order) as one: each its own paragraphs, then all they carry, a file or a task once,
 *  also a task whose record lies in the words. */
export function joinMessages(list) {
  const said = [], attach = [], told = new Set()
  for (const m of list) {
    let { text } = m
    for (const r of splitRecords(text).records) { if (told.has(r.id)) text = text.replace(r.text, () => ''); told.add(r.id) }
    if (text.trim()) said.push(text.trimEnd().replace(/^\s*\n/, ''))
    for (const a of m.attach || []) if (!attach.some((h) => sameAttach(h, a))) attach.push(a)
  }
  return { text: said.join('\n\n'), attach: attach.filter((a) => !told.has(a.task)) }
}

/** The records of `n` tasks that go with `words` in one message, or null when they do not fit. `record(i, max)`: the i-th's, in
 *  at most `max` characters. One alone has all of its room, whatever the words; several share what the words leave, and what
 *  a short one does not use goes to the others. */
export function fitRecords(words, n, record) {
  if (n < 2) return n ? [record(0, RECORD_MAX)] : []
  let room = TASKS_MESSAGE_MAX - words.trimEnd().length - 2 * n
  if (room < n * RECORD_MIN) return null
  const out = [], order = Array.from({ length: n }, (_, i) => ({ i, long: record(i, RECORD_MAX).length })).sort((a, b) => a.long - b.long)
  order.forEach(({ i }, k) => {
    out[i] = record(i, Math.min(RECORD_MAX, Math.floor(room / (n - k))))
    room -= out[i].length
  })
  return room < 0 ? null : out
}

/** A record kept as text (its task left the list), in at most `max` characters, its last line kept. */
export function cutRecord(text, max) {
  if (text.length <= max) return text
  const end = `\n\n${text.slice(text.lastIndexOf('\n') + 1)}`
  return `${text.slice(0, max - end.length - 1).trimEnd()}…${end}`
}

/** When something happened, short: the time today, else the day ("21 Dec"). */
export function shortWhen(at, locale = 'en', now = Date.now()) {
  const d = new Date(at)
  return new Intl.DateTimeFormat(locale, d.toDateString() === new Date(now).toDateString() ? { hour: '2-digit', minute: '2-digit' } : { day: 'numeric', month: 'short' }).format(d)
    .replace(' de ', ' ').replace(/\.$/, '') // Portuguese's "21 de dez."
}

// MARK: AI costs (settings.js; docs/inbox.md "Costs")

/** A USD amount with enough decimals to mean something when small: 2 from a dollar up, else 3 significant digits (at
 *  least 2 decimals, at most 6, trailing zeros past the second dropped), in the computer's locale. */
export function usdNumber(v, locale = 'en') {
  const n = Math.abs(v)
  const max = n >= 1 || n === 0 ? 2 : Math.min(6, Math.max(2, 2 - Math.floor(Math.log10(n))))
  return new Intl.NumberFormat(locale, { minimumFractionDigits: 2, maximumFractionDigits: max }).format(v)
}

/** The chart's top: the smallest 1, 2 or 5 times a power of ten at or above `v` (0 stays 0). */
export function niceCeil(v) {
  if (!(v > 0)) return 0
  const p = 10 ** Math.floor(Math.log10(v))
  return [1, 2, 5, 10].map((m) => m * p).find((x) => x >= v * (1 - 1e-9))
}

/** The monthly limit as typed ("1,50", "US$ 2", ""): a positive number, null for none, NaN when it is not an amount. */
export function parseUsd(s) {
  const t = String(s ?? '').replace(/us\$|\$|\s/gi, '').replace(',', '.')
  if (!t) return null
  const v = Number(t)
  return Number.isFinite(v) && v > 0 ? v : NaN
}

// MARK: /usage (the chat's account usage)

export const USAGE_CAP = 'agent-session.account-usage.phone.v1'

/** Whether the chat offers `/usage`, as Orca mobile decides: its host serves the call to paired devices and the chat's
 *  options say this chat has usage. */
export const usageOffered = (chat) => !!(chat?.header?.caps?.includes(USAGE_CAP) && chat.options?.accountUsage)

/** The `/` list with Orca's own `/usage` first where offered (it replaces the agent's own `/usage`). */
export const withUsageCommand = (commands, offered, description) =>
  offered ? [{ name: 'usage', kind: 'command', description }, ...commands.filter((c) => c.name !== 'usage')] : commands

/** A draft that opens the usage sheet instead of going to the agent: `/usage` alone (with text after it, it is sent). */
export const isUsageCommand = (text, offered) => !!offered && /^\/usage$/i.test(String(text).trim())

const AGENT_NAMES = { claude: 'Claude', codex: 'Codex', antigravity: 'Antigravity', gemini: 'Gemini', opencode: 'OpenCode', muse: 'Muse', 'minimax-code': 'MiniMax Code', zcode: 'ZCode', dsh: 'DeepSeek Harness' }
/** An agent's name; one this build doesn't know (an agent added on the computer, `custom-my-agent`) by its id's words, as Orca. */
export const agentName = (id) => AGENT_NAMES[id] ||
  String(id || 'claude').replace(/^custom-(?=.)/, '').split(/[-_]+/).filter(Boolean).map((p) => /^(?:acp|ai|cli|glm|mcp|sdk)$/.test(p) ? p.toUpperCase() : p[0].toUpperCase() + p.slice(1)).join(' ')

/** The account a chat's usage is for, in Orca mobile's words (`agentSessionUsageAccountLabel`). */
export function usageAccountLabel(a, provider, t) {
  const named = (fallback) => {
    const name = a.displayName?.trim()
    return name ? (a.email && a.email !== name ? `${name} (${a.email})` : name) : a.email || fallback
  }
  switch (a?.kind) {
    case 'system': return a.email ? `${t('System default')} · ${a.email}` : t('System default')
    case 'managed': return named(provider === 'antigravity' ? t('Saved Google account') : t('%@ account', agentName(provider)))
    case 'shared': return a.email || t('Current shared account')
    case 'billing':
      if (a.method === 'gemini-api-key') return t('Gemini API key')
      if (a.method === 'agent-platform') return 'Google Agent Platform'
      if (a.method === 'oauth-business') { const n = named(''); return n ? `Gemini Enterprise · ${n}` : 'Gemini Enterprise' }
      return t('API key or custom endpoint')
    default: return a?.reason === 'signedOut' ? t('Not signed in') : t('Account unavailable')
  }
}

/** A usage window as it reads now: 0% once its reset passed, until the next reading, as Orca. */
export const usageNow = (w, now = Date.now()) => w.resetsAt != null && w.resetsAt <= now ? { ...w, usedPercent: 0, resetsAt: null } : w

/** "Resets in 3h 54m" (whole units, days and hours past a day), "Resets now" once it passed; null with no reset time. */
export function resetLabel(resetsAt, t, now = Date.now()) {
  if (resetsAt == null || !Number.isFinite(resetsAt)) return null
  const ms = resetsAt - now
  if (ms <= 0) return t('Resets now')
  const m = Math.floor(ms / 60000), h = Math.floor(m / 60), d = Math.floor(h / 24)
  const two = (a, b) => b ? `${a} ${b}` : a
  const span = m < 60 ? t('%dm', m) : h < 24 ? two(t('%dh', h), m % 60 && t('%dm', m % 60)) : two(t('%dd', d), h % 24 && t('%dh', h % 24))
  return t('Resets in %@', span)
}

/** The rows of an account's usage windows, one look in the whole app: the name, the meter, the reset and the percent. */
export const usageRows = (windows, t) => windows.map((x) => usageNow(x)).map((w) => {
  const { pct, band } = usageLevel(w.usedPercent), reset = resetLabel(w.resetsAt, t), label = escapeHtml(w.label)
  return `<div class="opt uwin"><span class="grow"><span class="label">${label}</span><progress class="${band}" max="100" value="${pct}" aria-label="${label}"></progress>${reset ? `<span class="sub">${escapeHtml(reset)}</span>` : ''}</span><span class="val">${pct}%</span></div>`
})

/** Under the windows: the computer's own words when the reading failed, else why there are none; '' with nothing to say. */
export const usageNote = (u, t) => u.error ? u.error : u.state === 'unavailable' ? t(u.payPerUse ? 'Pay per use' : 'Quota isn’t available for this account.') : ''

// MARK: /plan <prompt> (Orca's interaction-mode commands)

/** Whether `text` starts with the skill `name` (`/name`), as it was picked. */
export const leadsWith = (text, name) => !!name && String(text ?? '').split(/\s/, 1)[0].toLowerCase() === `/${name}`.toLowerCase()

/** Agents whose chat takes a typed `/default` as the way out of plan mode, as in Orca. */
const DEFAULT_AGENTS = new Set(['codex', 'copilot', 'kilo', 'mimo-code', 'minimax-code', 'opencode', 'opencode2', 'zcode'])

/** `/plan` at the start of a draft (and `/default`, where the agent has it), in a chat whose agent has a plan mode (`offered`): the mode
 *  it switches to and the prompt after it, '' for the command alone; else null (the draft goes as written). `skill`: the one
 *  picked to lead the draft, which may have a mode's name. */
export function interactionCommand(text, agent, offered, skill = null) {
  if (!offered || leadsWith(text, skill)) return null
  const m = /^\/(\S+)(?:[^\S\n]*\n([\s\S]*)|[^\S\n]+([\s\S]*))?$/.exec(String(text ?? '').replace(/\r\n?/g, '\n').trimEnd())
  const c = m?.[1].toLowerCase(), mode = c === 'plan' ? 'plan' : c === 'default' && DEFAULT_AGENTS.has(agent) ? 'default' : null
  if (!mode) return null
  return { mode, prompt: m[2] != null ? m[2].replace(/^(?:[^\S\n]*\n)+/, '') : (m[3] || '').trimStart() }
}

// MARK: A Claude Code or Codex too old for a model (docs/phone.md): what `chat.cli` says, and what the phone offers

const newer = (a, b) => { const [x, y] = [a, b].map((v) => String(v).split(/[.-]/).slice(0, 3).map((n) => parseInt(n, 10) || 0)); const i = x.findIndex((n, k) => n !== y[k]); return i >= 0 && x[i] > y[i] }

/** The models the chat's list lacks because the CLI is too old for them, and the version that has them all; or null. */
export function cliNeeds(cli, models = []) {
  const out = (cli?.models || []).filter((m) => !models.some((x) => x.value === m.id))
  return out.length ? { names: out.map((m) => m.name).join(', '), version: out.map((m) => m.minVersion).reduce((a, b) => (newer(b, a) ? b : a)) } : null
}

/** For a model the CLI was refused for: whether the one installed now runs it, else whether the latest release would. */
export function cliRuns(old, cli) {
  const runs = (v) => !!v && (old.needs ? !newer(old.needs, v) : !!old.has && newer(v, old.has))
  return { updated: runs(cli?.installed), offered: !runs(cli?.installed) && runs(cli?.latest) }
}

// MARK: Lists and code blocks in the composer (Orca's Markdown line edits, as a phone's Return sees them)

const LIST_ITEM = /^([ \t]*)(?:([-*+])|(\d{1,9})([.)]))[ \t]+(\[[ xX]\][ \t]+)?/
const FENCE = /^[ \t]{0,3}(`{3,}|~{3,})/

/** The line holding `at`: its start, end and text. */
function lineAt(text, at) {
  const start = text.lastIndexOf('\n', at - 1) + 1, nl = text.indexOf('\n', at), end = nl < 0 ? text.length : nl
  return { start, end, text: text.slice(start, end) }
}

/** A list item's parts: its indent, the marker to give the next item, and where its own text starts. */
function listItem(line) {
  const m = LIST_ITEM.exec(line)
  if (!m) return null
  const next = m[2] || `${String(+m[3] + 1).padStart(m[3].length, '0')}${m[4]}`
  return { indent: m[1], width: m[1].replace(/\t/g, '    ').length, next: `${m[1]}${next} ${m[5] ? '[ ] ' : ''}`, content: m[0].length }
}

/** Whether the line starting at `start` is inside a fenced code block (its opening fence included, its closing one not). */
function inCode(text, start) {
  let open = null
  for (let i = 0; i <= start;) {
    const nl = text.indexOf('\n', i), line = text.slice(i, nl < 0 ? text.length : nl), f = FENCE.exec(line)
    if (f && !open) open = f[1]
    else if (f && f[1][0] === open[0] && f[1].length >= open.length && !line.slice(f[0].length).trim()) { if (i === start) return false; open = null }
    if (nl < 0) break
    i = nl + 1
  }
  return !!open
}

/** What Return at `caret` (in `text` before the newline) writes instead of a plain newline, as Orca's composer: in a
 *  code block, the line's indent again; after a list item's text, the next item (`- `, `2. `, `- [ ] `); on an empty
 *  item, the parent list's next item or a plain empty line, which ends the list. `{text, caret}`, or null. */
export function listReturn(text, caret) {
  const line = lineAt(text, caret)
  if (inCode(text, line.start)) {
    const indent = /^[ \t]*/.exec(line.text)[0].slice(0, caret - line.start)
    return indent ? { text: `${text.slice(0, caret)}\n${indent}${text.slice(caret)}`, caret: caret + 1 + indent.length } : null
  }
  const item = listItem(line.text)
  if (!item || caret < line.start + item.content) return null
  if (line.text.slice(item.content).trim()) return { text: `${text.slice(0, caret)}\n${item.next}${text.slice(caret)}`, caret: caret + 1 + item.next.length }
  // An empty item: the nearest item above with less indent is its parent; an unindented line that is no item ends the list.
  let parent = null
  for (let s = line.start; s > 0 && !parent;) {
    const above = lineAt(text, s - 1)
    s = above.start
    const it = listItem(above.text)
    if (it && it.width < item.width) parent = it
    else if (!it && above.text.trim() && !/^[ \t]/.test(above.text)) break
  }
  const mark = item.width && parent ? parent.next : ''
  return { text: text.slice(0, line.start) + mark + text.slice(line.end), caret: line.start + mark.length }
}

/** A field's input that was one newline typed into `before` (now `after`, caret at `caret`): what `listReturn` writes
 *  instead, or null when the plain newline stands. The browser may move the caret before or after it reports. */
export function markdownReturn(before, after, caret) {
  if (after.length !== before.length + 1) return null
  const at = [caret - 1, caret].find((o) => after[o] === '\n' && after === `${before.slice(0, o)}\n${before.slice(o)}`)
  return at == null ? null : listReturn(before, at)
}

// MARK: Hidden characters (Orca's prompt-hidden-characters): what can carry text a person reading the prompt never
// sees (Unicode tags, zero-width runs, direction overrides, control characters) leaves pasted or typed text. Joiners,
// direction marks and variation selectors stay where real text needs them.

const INVISIBLE = /[\0-\x08\x0B\x0C\x0E-\x1F\x7F-\x9F\u00AD\u034F\u061C\u115F\u1160\u17B4\u17B5\u180B-\u180F\u200B-\u200F\u202A-\u202E\u2060-\u206F\u3164\uFE00-\uFE0F\uFEFF\uFFA0\uFFF0-\uFFFB\u{1BCA0}-\u{1BCA3}\u{1D173}-\u{1D17A}\u{E0000}-\u{E0FFF}\uD800-\uDFFF]/u
// England, Scotland and Wales: the only tag sequences emoji fonts draw.
const TAG_FLAG = /\u{1F3F4}\u{E0067}\u{E0062}(?:\u{E0065}\u{E006E}\u{E0067}|\u{E0073}\u{E0063}\u{E0074}|\u{E0077}\u{E006C}\u{E0073})\u{E007F}/u
const HIDDEN_SCAN = new RegExp(`(${TAG_FLAG.source})|${INVISIBLE.source}`, 'gu')
const JOINING = /[\p{sc=Arabic}\p{sc=Syriac}\p{sc=Nko}\p{sc=Devanagari}\p{sc=Bengali}\p{sc=Gurmukhi}\p{sc=Gujarati}\p{sc=Oriya}\p{sc=Tamil}\p{sc=Telugu}\p{sc=Kannada}\p{sc=Malayalam}\p{sc=Sinhala}\p{sc=Myanmar}\p{sc=Khmer}\p{sc=Tibetan}\p{sc=Mongolian}]/u
const RTL = /[\p{sc=Hebrew}\p{sc=Arabic}\p{sc=Syriac}\p{sc=Thaana}\p{sc=Nko}\p{sc=Adlam}]/u
const SELECTOR = /[\u180B-\u180D\u180F\uFE00-\uFE0F\u{E0100}-\u{E01EF}]/u
const invisible = (c) => c != null && INVISIBLE.test(c)

/** Whether the invisible `c` does something here: a direction mark in right-to-left text, a joiner inside an emoji
 *  sequence or a word of a script that joins, a variation selector on a base that has that variant. */
function needed(c, prev, next, rtl) {
  if (/[\u061C\u200E\u200F]/.test(c)) return rtl() && !(invisible(prev) && !SELECTOR.test(prev))
  if (c === '\u200C' || c === '\u200D') {
    return (c === '\u200D' && /[\p{Extended_Pictographic}\u{1F3FB}-\u{1F3FF}\uFE0F]/u.test(prev ?? '') && /\p{Extended_Pictographic}/u.test(next ?? ''))
      || (JOINING.test(prev ?? '') && !invisible(next))
  }
  if (!SELECTOR.test(c) || prev == null || invisible(prev) || /\s/.test(prev)) return false
  const cp = c.codePointAt(0)
  if (cp === 0xFE0E || cp === 0xFE0F) return /\p{Emoji}/u.test(prev)
  if (cp < 0xFE00) return /\p{sc=Mongolian}/u.test(prev)
  // Ideographs register VS1 to VS3 and the supplementary selectors; any other pair draws nothing.
  return /\p{Ideographic}/u.test(prev) && (cp >= 0xE0100 || cp <= 0xFE02)
}

/** `raw` without its hidden characters, line breaks as `\n`; `before` and `after`: the text either side of where it
 *  goes. `{text, removed}`, `removed` the number of characters taken out. */
export function stripHidden(raw, before = '', after = '') {
  const s = String(raw ?? '').replace(/\r\n?|[\u2028\u2029]/g, '\n')
  if (!INVISIBLE.test(s)) return { text: s, removed: 0 }
  let removed = 0, kept = [...before].at(-1), scanned = 0, rtl
  const isRtl = () => (rtl ??= RTL.test(s) || RTL.test(before) || RTL.test(after))
  const text = s.replace(HIDDEN_SCAN, (c, flag, at) => {
    const prev = at > scanned ? [...s.slice(Math.max(0, at - 2), at)].at(-1) : kept
    scanned = at + c.length
    if (flag || needed(c, prev, scanned < s.length ? String.fromCodePoint(s.codePointAt(scanned)) : [...after][0], isRtl)) { kept = flag ? '\u{1F3F4}' : c; return c }
    kept = prev
    removed++
    return ''
  })
  return { text, removed }
}

/** An edit of a field (`prev` \u2192 `next`) with hidden characters in what it put in: the cleaned text, the caret after
 *  the cleaned insertion and how many went; null when nothing did. */
export function hiddenEdit(prev, next) {
  if (!INVISIBLE.test(next) && !/[\r\u2028\u2029]/.test(next)) return null
  let a = 0, b = 0
  const max = Math.min(prev.length, next.length)
  while (a < max && prev[a] === next[a]) a++
  while (b < max - a && prev[prev.length - 1 - b] === next[next.length - 1 - b]) b++
  // Never split a surrogate pair at either edge.
  if (a > 0 && /[\uD800-\uDBFF]/.test(next[a - 1])) a--
  if (b > 0 && /[\uDC00-\uDFFF]/.test(next[next.length - b])) b--
  const tail = next.slice(next.length - b), r = stripHidden(next.slice(a, next.length - b), next.slice(0, a), tail)
  return r.text === next.slice(a, next.length - b) ? null : { text: next.slice(0, a) + r.text + tail, caret: a + r.text.length, removed: r.removed }
}

// MARK: Sign-in requests (an approval whose subject is a page to open, Orca's URL elicitation)

/** The page a sign-in request opens, http(s) only, and the host to judge it by (punycode, so a look-alike shows as
 *  what it is); null for anything else, which is never opened. */
export function signInTarget(url) {
  try {
    const u = new URL(url)
    return (u.protocol === 'https:' || u.protocol === 'http:') && u.host ? { href: u.href, host: u.host } : null
  } catch { return null }
}

/** Where a sign-in request stands: `pending`, `opened` (the person opened the page, the agent hasn't finished),
 *  `finished`, `declined` or `cancelled`. */
export function signInState(it) {
  if (it.resolution === 'pending') return 'pending'
  if (it.resolution === 'cancelled') return 'cancelled'
  return it.picked?.includes('open') ? (it.urlFinished ? 'finished' : 'opened') : 'declined'
}

/** The scroll position that puts a row's top `gap` px under the top of its scroller (`rowTop`, `viewTop`: their
 *  viewport tops now). */
export const rowScrollTop = (scrollTop, rowTop, viewTop, gap = 8) => Math.max(0, Math.round(scrollTop + rowTop - viewTop - gap))

/** Whether a finger's move on the suggested reply accepts it, as Orca's swipe right: sideways and to the right, far
 *  (40 px) or a flick (16 px at 0.45 px/ms), not from the screen's left edge (the system's back gesture). */
export function suggestionSwipe({ dx, dy, v = 0, startX = 100 }) {
  if (startX < 20 || dx <= 0 || Math.abs(dy) > Math.max(10, dx * 0.6)) return false
  return dx >= 40 || (v >= 0.45 && dx >= 16)
}

/** A window's used percent, rounded and kept in 0–100, and its band (Orca's colours: under 60, under 80, the rest). */
export function usageLevel(used) {
  const pct = Math.min(100, Math.max(0, Math.round(Number(used) || 0)))
  return { pct, band: pct >= 80 ? 'full' : pct >= 60 ? 'high' : 'ok' }
}

// MARK: A bot's app (botapp.js, docs/bot-apps.md)

/** `#app=<bot>` or `#app=<bot>/<item>` → `{ bot, item }`; `#chat=app:<bot>`, what a notification opens, → `{ bot, note: true }`; else null. */
export function appOfHash(hash) {
  const m = String(hash || '').match(/^#app=([^/?]+)(?:\/(.+)|\?(.*))?$/), n = String(hash || '').match(/^#chat=app(?::|%3A)(.+)$/i)
  try { return m ? { bot: decodeURIComponent(m[1]), item: m[2] ? decodeURIComponent(m[2]) : null, screen: m[3] ? decodeURIComponent(m[3]) : '' } : n ? { bot: decodeURIComponent(n[1]), note: true } : null } catch { return null }
}
/** `screen`: of the page that is the whole app. */
export const appHash = (bot, screen = '') => `#app=${encodeURIComponent(bot)}${screen ? `?${encodeURIComponent(screen)}` : ''}`

/** A literal, or what a `{"@path"}` points at: in `data` with a leading `/`, else in `item`. As the engine's `BotApp.value`. */
export function bindingOf(v, data, item) {
  const path = v?.['@path']
  if (typeof path !== 'string') return v
  let at = path.startsWith('/') ? data : item ?? data
  for (const key of path.split('/').filter(Boolean)) {
    const k = key.replace(/~1/g, '/').replace(/~0/g, '~')
    at = at != null && typeof at === 'object' && Object.hasOwn(at, k) ? at[k] : undefined
  }
  return at
}

/** The address a bot's page asked to open: only one that is, whole, a text in what the page was `given`, and in none that it sent itself (`typed`); else ''. */
export function addressIn(url, given, typed) {
  const has = (v) => v === url || (v !== null && typeof v === 'object' && Object.values(v).some(has))
  return url.length <= 2048 && !/\s/.test(url) && !typed.includes(url) && has(given) ? linkOf(url) : ''
}

/** A link a bot's app may open: https, or ''. */
export function linkOf(url) {
  try { const u = new URL(url); return u.protocol === 'https:' && u.hostname && !u.username ? u.href : '' } catch { return '' }
}
