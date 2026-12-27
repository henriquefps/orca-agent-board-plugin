// The service worker's notifications (loaded by sw.js with importScripts; push.js subscribes). A push from the
// engine (`Push.swift`) is `{title, body, id, kind, inbox?, chat?}`, `id` the card's id; an Inbox note
// carries its row (`inbox`) and whether the chat opens on the phone (`chat`): a tap opens the chat, else the Inbox tab.
// A bot's app has `app:<bot>` as its id; the page takes `#chat=app:<bot>` to the app. The test push has no id. A notice (`agent-board-engine --push-notice`) is
// `{title, body, kind: 'notice', url?}`: a tap opens `url` (https only).

/** The app's address for a card's chat, or for the Inbox tab (`tab`). */
function chatPath(id, tab) { return tab ? '/#inbox' : id ? '/#chat=' + encodeURIComponent(id) : '/' }

/** An Inbox note about a chat that does not open on the phone: its tap opens the Inbox tab. */
const opensInbox = (d) => !!d.inbox && d.chat === false

/** A visible window already shows that card's chat, or that bot's app: no notification. */
function onChat(windows, id) {
  const hash = id?.startsWith('app:') ? '#app=' + encodeURIComponent(id.slice(4)) : '#chat=' + encodeURIComponent(id)
  return !!id && windows.some((c) => c.visibilityState === 'visible' && new URL(c.url).hash === hash)
}

/** The link a tap opens: only an https URL, else none. */
function safeUrl(u) {
  if (typeof u !== 'string' || u.length > 2048) return ''
  try { const x = new URL(u); return x.protocol === 'https:' && x.hostname ? x.href : '' } catch { return '' }
}

/** What `showNotification` gets: one tag per card, so a newer push replaces the older one. */
function notificationOf(d) {
  return [d.title || 'Orca Agents', {
    body: d.body || '', tag: d.id ? 'card:' + d.id : 'agent-board', renotify: true, icon: '/icons/icon-192.png', badge: '/icons/badge-96.png',
    data: { id: d.id || '', tab: opensInbox(d) ? 'inbox' : '', url: safeUrl(d.url) },
  }]
}

self.addEventListener('push', (e) => {
  let d = {}
  try { d = e.data ? e.data.json() : {} } catch { d = {} }
  e.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true })
    if (!opensInbox(d) && onChat(windows, d.id)) return
    await self.registration.showNotification(...notificationOf(d))
  })())
})

self.addEventListener('notificationclick', (e) => {
  e.notification.close()
  const id = e.notification.data?.id || ''
  const tab = e.notification.data?.tab || ''
  const url = safeUrl(e.notification.data?.url)
  if (url) { e.waitUntil(self.clients.openWindow(url)); return }
  e.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true })
    const w = windows.find((c) => new URL(c.url).origin === self.location.origin)
    if (w) {
      await w.focus()
      if (tab) w.postMessage({ type: 'open-inbox' })
      else if (id) w.postMessage({ type: 'open-chat', id })
      return
    }
    await self.clients.openWindow(chatPath(id, tab))
  })())
})
