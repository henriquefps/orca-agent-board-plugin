// The app loads new screens by itself (docs/phone.md, "New screens"). The engine marks each file of the app it serves with a hash of
// all of them and says the hash of today at each connection (`hello.web`), so the page compares what it runs, also when that came from
// the service worker's copy. It reloads only when nothing would be lost, once for each hash; else a line on the tabs offers it.
const KEY = 'ab.update', OFFER = 30_000, SOON = 3000, CALM = 10_000 // ms
let ui = null, want = '', offered = false, going = false, picking = false, timer = 0, since = 0, touchedAt = 0

const read = () => { try { return JSON.parse(sessionStorage.getItem(KEY)) || {} } catch { return {} } }
/** Where the owner was when the app loaded new screens, once; null at any other start. */
export const place = (() => {
  const { tried, place } = read()
  try { if (place) sessionStorage.setItem(KEY, JSON.stringify({ tried })) } catch { /* read once more, no harm */ }
  return place || null
})()

/** `u`: `{busy, place, changed}`: whether something would be lost, what to come back to, and that the line comes or goes. */
export function initUpdate(u) {
  ui = u
  for (const type of ['pointerdown', 'keydown']) addEventListener(type, () => { touchedAt = Date.now() }, true)
  // Choosing a file hides the page.
  addEventListener('click', (e) => { if (e.target.matches?.('input[type=file]')) picking = true }, true)
  for (const type of ['change', 'cancel', 'pointerdown']) addEventListener(type, () => { picking = false }, true)
}

const old = () => {
  const root = document.documentElement, css = getComputedStyle(root).getPropertyValue('--web').replace(/[\s"]/g, '')
  return !!want && [...(globalThis.webFiles || []), css, root.dataset.web].some((hash) => hash !== want)
}
/** Nobody is in the middle of something: the page is hidden, or it just came up. */
const calm = () => document.hidden || (Date.now() - touchedAt > CALM && !navigator.userActivation?.isActive && !document.activeElement?.matches('input, textarea, select') && !String(getSelection()))
const free = () => !picking && !ui.busy() && calm()

/** The engine's hash, at each connection. What the app itself asks then is answered in a moment, so it looks for some seconds, and once more before it offers. */
export function webNow(hash) {
  clearTimeout(timer)
  if (hash !== want) { want = hash || ''; since = Date.now(); offer(false) }
  const began = Date.now()
  const look = async () => {
    if (!old()) return offer(false)
    if (await update()) return
    const waited = Date.now() - since
    if (waited >= OFFER) offer(true)
    if (Date.now() - began < SOON) timer = setTimeout(look, 500)
    else if (waited < OFFER) timer = setTimeout(look, OFFER - waited)
  }
  look()
}
const offer = (on) => { if (offered !== on) { offered = on; ui.changed() } }
export const updateOffered = () => offered

/** Loads the new screens when nothing is lost by it. `asked`: the owner tapped the line. True when it does. */
export async function update(asked = false) {
  const may = () => old() && (asked || (read().tried !== want && free()))
  if (going || !may()) return false
  going = true
  try {
    // Only what the computer serves now: the service worker's copy, or files still being replaced, would be the old ones again.
    const r = await fetch('/app.js', { cache: 'no-store' })
    if (!(await r.text()).includes(want) || !may()) return false
    sessionStorage.setItem(KEY, JSON.stringify({ tried: want, place: ui.place() }))
    location.reload()
    return true
  } catch { return false } finally { going = false }
}
