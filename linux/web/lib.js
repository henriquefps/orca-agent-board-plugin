// The PWA's pure parts, tested by lib.test.mjs (node --test linux/web).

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

/** The machines part of a project row: the name for one machine, a count for several, nothing for none. */
export function machinesLabel(hosts, countText) {
  const h = hosts || []
  return h.length > 1 ? countText(h.length) : h[0] || ''
}

/** Counts shown as small tokens: 1 to 99 as is, more as "99+". */
export const shortCount = (n) => (n > 99 ? '99+' : String(n))
