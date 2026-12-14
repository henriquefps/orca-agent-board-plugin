// The service worker's notifications (loaded by sw.js with importScripts; push.js subscribes). A push from the
// engine (linux/engine `Push.swift`) is `{title, body, id, kind}`, `id` the card's id; the test push has no id.

/** The app's address for a card's chat. */
function chatPath(id) { return id ? '/#chat=' + encodeURIComponent(id) : '/' }

/** A visible window already shows that card's chat: no notification. */
function onChat(windows, id) {
  return !!id && windows.some((c) => c.visibilityState === 'visible' && new URL(c.url).hash === '#chat=' + encodeURIComponent(id))
}

/** What `showNotification` gets: one tag per card, so a newer push replaces the older one. */
function notificationOf(d) {
  return [d.title || 'Agent Board', {
    body: d.body || '', tag: d.id ? 'card:' + d.id : 'agent-board', renotify: true, icon: '/icons/icon-192.png',
    data: { id: d.id || '' },
  }]
}

self.addEventListener('push', (e) => {
  let d = {}
  try { d = e.data ? e.data.json() : {} } catch { d = {} }
  e.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true })
    if (onChat(windows, d.id)) return
    await self.registration.showNotification(...notificationOf(d))
  })())
})

self.addEventListener('notificationclick', (e) => {
  e.notification.close()
  const id = e.notification.data?.id || ''
  e.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true })
    const w = windows.find((c) => new URL(c.url).origin === self.location.origin)
    if (w) {
      await w.focus()
      if (id) w.postMessage({ type: 'open-chat', id })
      return
    }
    await self.clients.openWindow(chatPath(id))
  })())
})
