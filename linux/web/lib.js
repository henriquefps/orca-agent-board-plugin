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
