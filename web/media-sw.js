// The copies of the chats' images and visuals (docs/phone.md, "Kept on this phone"), in a database of their own so an open
// page of an older version never holds the chats' back. The service worker (sw.js) keeps them and gives them; saved.js drops
// them with the chats' text. Loaded by both: a classic script there, a module here, so it exports nothing. Every call fails
// quietly: without IndexedDB nothing is kept.
self.keptMedia = (() => {
  const MAX = 200e6, MAX_FILE = 25e6 // bytes: all the copies, and one (above the 20 MB a phone attaches and a visual's 12)
  const SETTLING = 60_000 // ms: a chat's first images can come before its text is saved
  let opening = null
  const db = () => opening ??= new Promise((done, fail) => {
    const r = indexedDB.open('agent-board-media', 1)
    r.onupgradeneeded = () => { r.result.createObjectStore('about', { keyPath: 'id' }); r.result.createObjectStore('bodies') }
    r.onsuccess = () => { r.result.onclose = () => { opening = null }; done(r.result) }
    r.onerror = () => fail(r.error)
  })
  /** Runs `fn(about, bodies)` in one transaction; resolves with what it returned (a request's result), or null. */
  async function run(mode, fn) {
    try {
      const tx = (await db()).transaction(['about', 'bodies'], mode)
      return await new Promise((done) => {
        const req = fn(tx.objectStore('about'), tx.objectStore('bodies'))
        tx.oncomplete = () => done(req?.result ?? null)
        tx.onerror = tx.onabort = () => done(null)
      })
    } catch { opening = null; return null }
  }
  /** Deletes the copies `which(all)` picks from every copy's record. */
  const drop = (which) => run('readwrite', (about, bodies) => {
    about.getAll().onsuccess = (e) => { for (const a of which(e.target.result)) { about.delete(a.id); bodies.delete(a.id) } }
  })

  return {
    /** The copy a transcript's image or visual goes by: its chat, its file and the message that shows it (`item`), so a later
     *  message with the same file has its own. Null for anything else. */
    idOf(href) {
      const { pathname, searchParams: q } = new URL(href, location.origin)
      const file = pathname === '/chat/image' ? q.get('path') : pathname === '/chat/visual' ? q.get('file') : null
      return file && q.get('key') && q.get('item') ? JSON.stringify([q.get('key'), pathname, file, q.get('item')]) : null
    },
    about: (id) => run('readonly', (about) => about.get(id)),
    /** The ids of a chat's copies. */
    ids: async (chat) => new Set(((await run('readonly', (about) => about.getAll())) || []).filter((a) => a.chat === chat).map((a) => a.id)),
    /** The copy as the engine sent it, with its headers (a visual under its own policy, in the theme asked for), or null. */
    async give(id, dark) {
      const a = await this.about(id), body = a && await run('readwrite', (about, bodies) => { about.put({ ...a, seenAt: Date.now() }); return bodies.get(id) })
      if (!body) return null
      return new Response(a.visual ? (await body.text()).replace(/^<html data-orca-theme="\w+">/, `<html data-orca-theme="${dark ? 'dark' : 'light'}">`) : body, { headers: a.headers })
    },
    /** Whether an answer comes under the policy of a visual, which leaves its frame no origin. */
    sandboxed: (headers) => !!headers.get('Content-Security-Policy')?.startsWith('sandbox allow-scripts;'),
    /** Keeps an answer the engine marked as one to keep (`X-Copy`: its tag), the least recently seen making room. */
    async keep(id, r) {
      const tag = r.headers.get('X-Copy')
      if (r.status !== 200 || r.redirected || r.type !== 'basic' || !tag) return
      const [chat, path] = JSON.parse(id), now = Date.now()
      if (path === '/chat/visual' && !this.sandboxed(r.headers)) return
      const body = await r.blob().catch(() => null) // null: cut on the way
      if (!body) return
      if (body.size > MAX_FILE) return drop((all) => all.filter((a) => a.id === id))
      const headers = [...r.headers].filter(([k]) => !/^(content-(length|encoding)|x-copy)$/.test(k))
      await run('readwrite', (about, bodies) => {
        about.put({ id, chat, visual: path === '/chat/visual', tag, headers, bytes: body.size, at: now, seenAt: now })
        bodies.put(body, id)
        about.getAll().onsuccess = (e) => {
          let total = e.target.result.reduce((n, a) => n + a.bytes, 0)
          for (const a of e.target.result.sort((x, y) => x.seenAt - y.seenAt)) {
            if (total <= MAX) break
            total -= a.bytes
            about.delete(a.id); bodies.delete(a.id)
          }
        }
      })
    },
    /** Drops the copies of the chats in `gone`, and those left by a chat that is not in `saved`. */
    prune: (saved, gone) => drop((all) => all.filter((a) => gone.includes(a.chat) || (!saved.includes(a.chat) && Date.now() - a.seenAt > SETTLING))),
    clear: () => drop((all) => all),
  }
})()
