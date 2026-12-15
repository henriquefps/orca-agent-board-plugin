// The chat's full-screen file viewer (chat.js, docs/phone.md "Files in the chat"): an image (pinch or double tap to
// zoom, drag to pan, a swipe down closes), a video or a sound in the browser's player (it seeks with Range requests), a
// text file in a scrollable view (Markdown drawn as the chat draws it). Back closes it: it holds a history entry, as
// the full-screen editor does. What it shows is never stored on the phone (the engine answers `no-store`).
import { escapeHtml as esc, markdown, viewerPan, viewerZoom } from './lib.js'

let ui = null
/** The open viewer: its element and the file. */
let V = null
let entry = false

const t = (...a) => ui.t(...a)
const icon = (...a) => ui.icon(...a)

export function initViewer(u) {
  ui = u
  // A sheet opened over the viewer pops its own entry: the viewer's is then the current one again and stays.
  addEventListener('popstate', () => { if (entry && !history.state?.viewer) { entry = false; closeViewer(true) } })
  addEventListener('keydown', (e) => { if (e.key === 'Escape' && V && !document.querySelector('#sheet-layer:not([hidden])')) { e.preventDefault(); closeViewer() } })
}

/** Opens `f` ({kind, name, path, url, more}) over the chat. */
export function openViewer(f) {
  closeViewer()
  const el = document.createElement('div')
  el.className = `viewer v-${f.kind}`
  el.setAttribute('role', 'dialog')
  el.setAttribute('aria-modal', 'true')
  el.setAttribute('aria-label', f.name || f.path)
  el.innerHTML = `<header class="vhead">
      <button class="icon-btn" data-v="close" aria-label="${esc(t('Close'))}">${icon('x')}</button>
      <div class="vt"><div class="title">${esc(f.name || f.path)}</div><div class="sub">${esc(f.path)}</div></div>
      <button class="icon-btn" data-v="more" aria-label="${esc(t('Actions'))}">${icon('dots-three')}</button>
    </header><div class="vbody"></div>`
  const body = el.querySelector('.vbody')
  if (f.kind === 'image') {
    body.innerHTML = `<div class="stage"><img alt="${esc(f.name || '')}" draggable="false" src="${esc(f.url)}"></div>`
  } else if (f.kind === 'video') {
    body.innerHTML = `<video controls autoplay playsinline preload="metadata" src="${esc(f.url)}"></video>`
  } else if (f.kind === 'audio') {
    body.innerHTML = `<div class="audio"><audio controls autoplay preload="metadata" src="${esc(f.url)}"></audio></div>`
  } else {
    body.innerHTML = `<div class="text"><div class="empty">${icon('circle-notch', 'spin')}</div></div>`
  }
  el.addEventListener('click', (e) => {
    const b = e.target.closest('[data-v]')
    if (b?.dataset.v === 'close') closeViewer()
    else if (b?.dataset.v === 'more') f.more?.()
  })
  document.querySelector('#chat').append(el)
  V = { el, f }
  history.pushState({ viewer: true }, '', location.href)
  entry = true
  el.querySelector('[data-v="close"]').focus({ preventScroll: true })
  if (f.kind === 'image') gestures(el.querySelector('.stage'))
  if (f.kind === 'text') loadText(V)
}

/** Closes the viewer. `popped`: its history entry is already gone (Back, or the chat closing). */
export function closeViewer(popped = false) {
  if (!V) return
  for (const m of V.el.querySelectorAll('video, audio')) { m.pause(); m.removeAttribute('src'); m.load() }
  V.el.remove()
  V = null
  if (entry && !popped) history.back()
  entry = false
}

export const viewerOpen = () => !!V

async function loadText(v) {
  const box = v.el.querySelector('.text')
  try {
    const r = await fetch(v.f.url, { cache: 'no-store' })
    if (!r.ok) throw new Error((await r.text()).trim() || `HTTP ${r.status}`)
    // Past the engine's inline cap a text file comes as a download: offer that instead.
    if (!(r.headers.get('content-type') || '').startsWith('text/plain')) throw new Error(t('This file is too large to show here.'))
    const text = await r.text()
    if (V !== v) return
    box.innerHTML = /\.(md|markdown|mdx)$/i.test(v.f.name || '') ? `<div class="md">${markdown(text)}</div>` : `<pre class="code"><code>${esc(text)}</code></pre>`
  } catch (e) {
    if (V !== v) return
    box.innerHTML = `<div class="empty"><span>${esc(e.message)}</span><button class="btn" data-v="more">${esc(t('Download'))}</button></div>`
  }
}

/** Pinch and double tap zoom, a drag pans a zoomed image, and a drag down on an unzoomed one closes the viewer. */
function gestures(stage) {
  const img = stage.querySelector('img')
  const pts = new Map()
  let st = { s: 1, x: 0, y: 0 }, start = null, lastTap = 0, drop = 0
  const box = () => ({ w: stage.clientWidth, h: stage.clientHeight })
  const draw = (anim) => {
    img.style.transition = anim ? 'transform .2s ease' : 'none'
    img.style.transform = `translate(${st.x}px, ${st.y + drop}px) scale(${st.s})`
    stage.style.setProperty('--drop', String(Math.min(1, Math.abs(drop) / 300)))
  }
  const local = (e) => { const r = stage.getBoundingClientRect(); return { x: e.clientX - r.left, y: e.clientY - r.top } }
  const pair = () => { const [a, b] = [...pts.values()]; return { d: Math.hypot(a.x - b.x, a.y - b.y), m: { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 } } }
  stage.addEventListener('pointerdown', (e) => {
    stage.setPointerCapture(e.pointerId)
    pts.set(e.pointerId, local(e))
    start = { st: { ...st }, p: local(e), t: e.timeStamp, ...(pts.size === 2 ? pair() : {}) }
  })
  stage.addEventListener('pointermove', (e) => {
    if (!pts.has(e.pointerId) || !start) return
    pts.set(e.pointerId, local(e))
    const { w, h } = box()
    if (pts.size === 2 && start.d) {
      const p = pair()
      st = viewerZoom(start.st, start.st.s * p.d / start.d, start.m, w, h)
      st = viewerPan(st, p.m.x - start.m.x, p.m.y - start.m.y, w, h)
    } else if (pts.size === 1) {
      const q = local(e), dx = q.x - start.p.x, dy = q.y - start.p.y
      if (start.st.s > 1) st = viewerPan(start.st, dx, dy, w, h)
      else drop = Math.max(0, dy)
    }
    draw(false)
  })
  const up = (e) => {
    if (!pts.delete(e.pointerId)) return
    if (pts.size === 1) { const [p] = pts.values(); start = { st: { ...st }, p, t: e.timeStamp }; return }
    if (pts.size) return
    const moved = start ? Math.hypot(local(e).x - start.p.x, local(e).y - start.p.y) : 0
    if (drop > 120 || (drop > 40 && e.timeStamp - start.t < 250)) { closeViewer(); return }
    drop = 0
    if (moved < 10 && e.timeStamp - start.t < 300) {
      // A double tap zooms in at the finger, or back out.
      if (e.timeStamp - lastTap < 320) { const { w, h } = box(); st = st.s > 1 ? { s: 1, x: 0, y: 0 } : viewerZoom(st, 2.5, local(e), w, h); lastTap = 0 }
      else lastTap = e.timeStamp
    }
    start = null
    draw(true)
  }
  stage.addEventListener('pointerup', up)
  stage.addEventListener('pointercancel', up)
}
