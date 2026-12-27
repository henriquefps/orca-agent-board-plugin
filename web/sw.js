// Orca Agents' service worker: makes the PWA installable and opens its shell offline. Network first for every
// file, so a new engine's files show at once; the cache is only the fallback, also when `tailscale serve` answers
// 502 because the engine is down. The strings are kept the same way (the saved board then reads in the computer's
// language), and so is each bot mascot the page has drawn. Never the WebSocket, bot pictures or the chat's files (the board's data; saved.js keeps the board, the
// tasks and the chats as text), nor what the Android app holds for the page (`/_share/`, which only the page's own request reaches).
importScripts('/push-sw.js') // notifications

const CACHE = 'agent-board-shell-19'
const SHELL = ['/', '/app.js', '/style.css', '/phosphor.js', '/lib.js', '/chat.js', '/saved.js', '/sheet.js', '/toast.js', '/push.js', '/shell.js', '/share.js', '/settings.js', '/viewer.js', '/inbox.js', '/tasks.js', '/bots.js', '/botapp.js', '/silence.js', '/manifest.webmanifest', '/icons/icon.svg', '/icons/icon-192.png', '/icons/badge-96.png',
  '/fonts/Inter-Regular.ttf', '/fonts/Inter-Medium.ttf', '/fonts/Inter-SemiBold.ttf']
const TYPES = { '.js': 'javascript', '.css': 'css', '.ttf': 'font', '.png': 'image', '.svg': 'image', '.webmanifest': 'manifest' }

self.addEventListener('install', (e) => {
  e.waitUntil((async () => {
    const cache = await caches.open(CACHE)
    for (const path of SHELL) {
      const r = await fetch(path, { cache: 'no-cache' })
      // Only real files: a login page or an error must never become the cached shell.
      if (!r.ok || r.redirected || r.type !== 'basic') throw new Error(`shell ${path}: ${r.status}`)
      const ext = Object.keys(TYPES).find((x) => path.endsWith(x))
      if (ext && !(r.headers.get('content-type') || '').includes(TYPES[ext])) throw new Error(`shell ${path}: wrong type`)
      await cache.put(path, r)
    }
    await self.skipWaiting()
  })())
})

self.addEventListener('activate', (e) => {
  e.waitUntil((async () => {
    for (const k of await caches.keys()) if (k !== CACHE) await caches.delete(k)
    await self.clients.claim()
  })())
})

self.addEventListener('fetch', (e) => {
  const url = new URL(e.request.url)
  if (e.request.method !== 'GET' || url.origin !== location.origin) return
  if (url.pathname === '/ws' || url.pathname.startsWith('/avatars/') || url.pathname.startsWith('/chat/') || url.pathname.startsWith('/_share/')) return
  const kept = SHELL.includes(url.pathname) || url.pathname === '/strings.json' || url.pathname.startsWith('/mascots/')
  e.respondWith((async () => {
    const cached = () => caches.match(e.request.mode === 'navigate' ? '/' : url.pathname)
    try {
      const r = await fetch(e.request)
      if (r.status >= 500) return (await cached()) || r // the engine is down behind tailscale serve
      if (r.ok && r.type === 'basic' && kept) (await caches.open(CACHE)).put(url.pathname, r.clone())
      return r
    } catch (err) {
      const hit = await cached()
      if (hit) return hit
      throw err
    }
  })())
})
