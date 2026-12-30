// What the phone keeps between launches (docs/phone.md, "Kept on this phone"): the last board and tasks the engine sent and
// the newest page of the 20 most recently opened chats, as text, in IndexedDB (`agent-board`), the images and visuals those chats showed (media-sw.js, `agent-board-media`), and the last bots' apps that are a page (`agent-board-apps`). The chat drafts, the half-given answers and the messages
// saved for later live in localStorage (chat.js); clearSaved() removes them too. lib.js decides what is kept and what is dropped. Every call
// fails quietly: without IndexedDB (a private window) the app works as before, it just keeps nothing.
import { chatsToDrop } from './lib.js'
import './media-sw.js'

const DB = 'agent-board', APPS = 'agent-board-apps' // apart, so an open page of an older version never holds the board's back
const MAX_APPS = 10, APP_MEMORY = 'ab.baMemory'
const DRAFTS = 'ab.chat-drafts', LATER = 'ab.chat-later', SENT = 'ab.chat-later-sent', TYPED = 'ab.chat-typed'
const opening = {}

function db(name) {
  opening[name] ??= new Promise((done, fail) => {
    const r = indexedDB.open(name, 1)
    r.onupgradeneeded = () => {
      if (name === APPS) return void r.result.createObjectStore('apps', { keyPath: 'bot' })
      r.result.createObjectStore('board')
      r.result.createObjectStore('chats', { keyPath: 'key' })
    }
    r.onsuccess = () => done(r.result)
    r.onerror = () => fail(r.error)
  }).catch(() => { opening[name] = null; return null })
  return opening[name]
}

/** Runs `fn(store)` in one transaction; resolves with the request's result (or null when anything fails). */
async function run(name, mode, fn) {
  try {
    const d = await db(name === 'apps' ? APPS : DB)
    if (!d) return null
    return await new Promise((done) => {
      const tx = d.transaction(name, mode)
      const req = fn(tx.objectStore(name))
      tx.oncomplete = () => done(req?.result ?? null)
      tx.onerror = tx.onabort = () => done(null)
    })
  } catch { return null }
}

// MARK: The board

const BOARD_EVERY = 5000 // ms
let boardTimer = 0, boardNext = null, boardAt = 0

/** The last board saved (`{ state, savedAt }`), or null. */
export const loadBoard = () => run('board', 'readonly', (s) => s.get('last'))

/** Keeps `state` (the engine's sections the board draws from) as the last board: at once, then at most every 5 s
 *  with the newest. */
export function keepBoard(state) {
  boardNext = state
  if (!boardTimer) boardTimer = setTimeout(flushBoard, Math.max(0, boardAt + BOARD_EVERY - Date.now()))
}

export function flushBoard() {
  clearTimeout(boardTimer)
  boardTimer = 0
  if (!boardNext) return
  boardAt = Date.now()
  const value = { state: boardNext, savedAt: boardAt }
  boardNext = null
  run('board', 'readwrite', (s) => s.put(value, 'last'))
}

// MARK: The tasks (tasks.js), next to the board

/** The last tasks saved (`{ tasks, savedAt }`), or null. */
export const loadTasks = () => run('board', 'readonly', (s) => s.get('tasks'))
export const keepTasks = (tasks) => run('board', 'readwrite', (s) => s.put({ tasks, savedAt: Date.now() }, 'tasks'))

// MARK: The chats

/** `key`'s saved chat (`{ key, openedAt, savedAt, header, items, oldest, hasOlder, minSeq }`), or null. */
export const loadChat = (key) => run('chats', 'readonly', (s) => s.get(key))

/** Saves one chat (replacing its last copy), then drops what lib.js's chatsToDrop says. */
export async function saveChat(entry) {
  await run('chats', 'readwrite', (s) => s.put(entry))
  await pruneChats(null)
}

/** Drops the saved chats not opened for 30 days, beyond the 20 most recent, and (with `cards`, the board's card ids
 *  when it shows every card) those whose card is gone, each with its images and visuals. */
export async function pruneChats(cards) {
  const all = await run('chats', 'readonly', (s) => s.getAll())
  if (!all) return
  const drop = chatsToDrop(all.map((c) => ({ key: c.key, openedAt: c.openedAt })), { cards })
  if (drop.length) await run('chats', 'readwrite', (s) => { for (const k of drop) s.delete(k) })
  await keptMedia.prune(all.map((c) => c.key), drop)
}

export async function dropChat(key) {
  await run('chats', 'readwrite', (s) => s.delete(key))
  await keptMedia.prune([], [key])
}

/** The ids (media-sw.js) of the images and visuals kept of `key`'s chat: none where no service worker gives them. */
export const keptOf = async (key) => navigator.serviceWorker?.controller ? keptMedia.ids(key) : new Set()
export const mediaId = (url) => keptMedia.idOf(url)

// MARK: The bots' apps that are a page of their own (botpage.js). The service worker reads `doc` from here too.

/** `bot`'s app as it last was (`{ bot, savedAt, line, parts: [[name, hash, json]], doc: { html, csp } }`), or null. */
export const loadApp = (bot) => run('apps', 'readonly', (s) => s.get(bot))
export async function saveApp(entry) {
  await run('apps', 'readwrite', (s) => s.put(entry))
  const all = await run('apps', 'readonly', (s) => s.getAll())
  const drop = (all || []).sort((a, b) => b.savedAt - a.savedAt).slice(MAX_APPS)
  if (drop.length) await run('apps', 'readwrite', (s) => { for (const a of drop) s.delete(a.bot) })
}

// MARK: Clearing

/** Removes the saved board, the tasks, the chats with their images and visuals, the drafts, the half-given answers, and the bots' apps with what their pages remember. Settings and push are not touched. */
export async function clearSaved() {
  clearTimeout(boardTimer)
  boardTimer = 0
  boardNext = null
  try { localStorage.removeItem(DRAFTS); localStorage.removeItem(LATER); localStorage.removeItem(SENT); localStorage.removeItem(TYPED); localStorage.removeItem(APP_MEMORY) } catch { /* nothing kept */ }
  await run('board', 'readwrite', (s) => s.clear())
  await run('chats', 'readwrite', (s) => s.clear())
  await run('apps', 'readwrite', (s) => s.clear())
  await keptMedia.clear()
}
