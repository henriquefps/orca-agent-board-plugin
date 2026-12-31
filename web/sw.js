// Orca Agents' service worker: makes the PWA installable and opens its shell offline. Network first for every
// file, so a new engine's files show at once; the cache is only the fallback, also when `tailscale serve` answers
// 502 because the engine is down. The strings are kept the same way (the saved board then reads in the computer's
// language), and so is each bot mascot the page has drawn. Never the WebSocket, bot pictures or the files a chat cites (the board's data; saved.js keeps the board, the
// tasks and the chats as text). From IndexedDB this worker gives a chat's images and visuals (media-sw.js) and the page of a bot's app saved.js kept. Nor what the Android app holds for the page (`/_share/`, which only the page's own request reaches).
importScripts('/push-sw.js', '/media-sw.js') // notifications; the chats' images and visuals

const CACHE = 'agent-board-shell-24'
const SHELL = ['/', '/app.js', '/style.css', '/phosphor.js', '/lib.js', '/chat.js', '/saved.js', '/media-sw.js', '/sheet.js', '/toast.js', '/glide.js', '/push.js', '/shell.js', '/share.js', '/settings.js', '/viewer.js', '/inbox.js', '/tasks.js', '/bots.js', '/botapp.js', '/botpage.js', '/silence.js', '/update.js', '/manifest.webmanifest', '/icons/icon.svg', '/icons/icon-192.png', '/icons/badge-96.png',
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

/** The page of a bot's app as saved.js kept it, under the policy the engine gave it, for its frame while the computer can't be reached. */
const keptApp = (bot, dark) => new Promise((done) => {
  const open = indexedDB.open('agent-board-apps')
  open.onerror = () => done(null)
  open.onupgradeneeded = () => open.transaction.abort() // nothing was ever kept: saved.js makes it
  open.onsuccess = () => {
    const get = open.result.transaction('apps').objectStore('apps').get(bot)
    get.onsuccess = get.onerror = () => { open.result.close(); const d = get.result?.doc; done(d ? new Response(dark ? d.html.replace('<html class="light">', '<html class="dark">') : d.html, { headers: { 'Content-Type': 'text/html; charset=utf-8', 'Content-Security-Policy': d.csp, 'Cache-Control': 'no-store', 'X-DNS-Prefetch-Control': 'off' } }) : null) }
  }
})

/** A chat's image or visual: its copy at once when there is one, else the computer's, kept on its way. With `X-Check` (a time) the
 *  page asks whether the computer has another by now: 200 when a new copy was made, 204 when not; the bytes come only when they differ. */
async function chatMedia(e, id, url) {
  const since = e.request.headers.get('X-Check')
  if (since) {
    const had = await keptMedia.about(id)
    if (!had || had.at >= +since) return new Response(null, { status: 204 })
    const r = await fetch(url, { cache: 'no-store', headers: { 'If-None-Match': `"${had.tag}"` } }), tag = r.headers.get('X-Copy')
    if (r.status !== 200 || !tag) return new Response(null, { status: 204 })
    await keptMedia.keep(id, r)
    return new Response(null, { headers: { 'X-Copy': tag } })
  }
  const copy = await keptMedia.give(id, url.searchParams.get('dark') === '1')
  if (copy) return copy
  const r = await fetch(e.request)
  e.waitUntil(keptMedia.keep(id, r.clone()))
  return url.pathname === '/chat/visual' ? closedIn(r) : r
}

/** What a visual's frame gets: only the engine's own page runs its script, with no origin; an error or a login page runs nothing. */
function closedIn(r) {
  if (r.type !== 'basic') return Response.error()
  if (keptMedia.sandboxed(r.headers)) return r
  return new Response(r.body, { status: r.status, headers: { 'Content-Type': r.headers.get('Content-Type') || 'text/plain', 'Content-Security-Policy': "sandbox; default-src 'none'" } })
}

self.addEventListener('fetch', (e) => {
  const url = new URL(e.request.url)
  if (e.request.method !== 'GET' || url.origin !== location.origin) return
  if (url.pathname === '/chat/app' && url.searchParams.has('kept')) return e.respondWith(keptApp(url.searchParams.get('bot'), url.searchParams.get('dark') === '1').then((r) => r || fetch(e.request)))
  const media = keptMedia.idOf(url)
  if (media) return e.respondWith(chatMedia(e, media, url))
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
