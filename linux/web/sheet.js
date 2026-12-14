// Drag a bottom sheet down to close it. Plain JS, no dependencies, reusable for any sheet:
//
//   const off = initSheetDrag(sheetEl, { backdrop: layerEl, onDismiss: () => closeSheet() })
//
//   sheetEl     the sheet (fixed to the bottom of the screen; it may be the scroller of its own content).
//   backdrop    the dimmed layer behind it; its colour fades with the drag (one source of truth: paint()).
//   onDismiss   the drag (or flick) closed the sheet: remove it. Called after the slide-out.
//   returns off(): stops listening.
//
// Rules (docs: the hfps design kit, gestures): while the finger is down the sheet is the finger (direct `transform`
// writes, no transition), rubber band above the top; on release it leaves by distance (about 40% of its height) or a
// fast downward flick, else snaps back fast. Both are CSS transitions, never @keyframes, so a finger can catch the
// sheet mid-animation. A drag starts only when the content is scrolled to the top, never from a field, a range input,
// a horizontal scroller or anything marked `data-no-drag`; a tap on a button stays a click.
// The decisions are pure and tested (lib.js).
import { releaseVelocity, sheetOffset, sheetProgress, sheetRelease } from './lib.js'

const EASE = 'cubic-bezier(.32,.72,0,1)'
const BOUNCE = 'cubic-bezier(.3,1.25,.5,1)'
const DIM = 0.4
const SLOP = 8

export function initSheetDrag(sheet, { backdrop, onDismiss = () => {} } = {}) {
  const win = sheet.ownerDocument.defaultView
  const reduced = win.matchMedia('(prefers-reduced-motion: reduce)')
  sheet.style.touchAction = 'pan-y'
  let d = null, leaving = null, suppress = false

  const y = () => { const m = /matrix.*\((.+)\)/.exec(win.getComputedStyle(sheet).transform || ''); return m ? +m[1].split(',').pop() : 0 }
  const paint = (off) => {                      // the sheet and the backdrop from one number
    sheet.style.transform = off ? `translate3d(0,${off}px,0)` : ''
    if (backdrop) backdrop.style.backgroundColor = off ? `rgba(0,0,0,${DIM * (1 - sheetProgress(off, sheet.offsetHeight))})` : ''
  }
  const settle = (ms, ease) => {
    const t = `${ms}ms ${ease}`
    sheet.style.transition = `transform ${t}`
    if (backdrop) backdrop.style.transition = `background-color ${t}`
  }
  const noTransition = () => { sheet.style.transition = 'none'; if (backdrop) backdrop.style.transition = 'none' }

  const ignored = (target) => {
    for (let n = target; n && n !== sheet; n = n.parentElement) {
      if (n.matches?.('input, textarea, select, [data-no-drag]')) return true
      if (n.scrollTop > 0) return true          // content still has room to scroll up: it scrolls, no drag
      if (n.scrollWidth > n.clientWidth && /auto|scroll/.test(win.getComputedStyle(n).overflowX)) return true
    }
    return sheet.scrollTop > 0
  }

  const start = (e) => {
    if (e.touches.length !== 1) { d = null; return }
    const t = e.touches[0]
    const caught = leaving !== null              // grabbed mid-animation: continue from where it is
    d = { x0: t.clientX, y0: t.clientY, base: caught ? y() : 0, active: false, free: false, samples: [], off: caught ? y() : 0, caught }
    if (caught) { leaving = null; noTransition(); paint(d.base); d.active = true }
    else if (ignored(e.target)) d.free = true
  }
  const move = (e) => {
    if (!d || d.free) return
    const t = e.touches[0]
    const dx = t.clientX - d.x0, dy = t.clientY - d.y0
    if (!d.active) {
      if (Math.abs(dx) < SLOP && Math.abs(dy) < SLOP) return
      if (dy <= 0 || Math.abs(dx) > Math.abs(dy)) { d.free = true; return }   // up or sideways: not ours
      d.active = true
      d.y0 = t.clientY; noTransition()
    }
    e.preventDefault()
    const off = sheetOffset(d.base + t.clientY - d.y0)
    d.off = off
    d.samples.push({ p: off, t: win.performance.now() })
    if (d.samples.length > 10) d.samples.shift()
    paint(off)
  }
  const end = (e) => {
    if (!d) return
    const s = d; d = null
    if (!s.active) return
    suppress = true; win.setTimeout(() => { suppress = false }, 0)
    const height = sheet.offsetHeight
    const verdict = e.type === 'touchcancel' ? 'snap' : sheetRelease({ offset: s.off, velocity: releaseVelocity(s.samples), height })
    if (verdict === 'snap') {
      settle(reduced.matches ? 120 : 260, reduced.matches ? 'ease-out' : BOUNCE)
      paint(0)
      return
    }
    const token = leaving = {}
    settle(reduced.matches ? 120 : 220, EASE)
    sheet.style.transform = `translate3d(0,${height + 24}px,0)`
    if (backdrop) backdrop.style.backgroundColor = 'rgba(0,0,0,0)'
    const finish = () => { if (leaving !== token) return; leaving = null; onDismiss() }
    sheet.addEventListener('transitionend', finish, { once: true })
    win.setTimeout(finish, 360)
  }
  const click = (e) => { if (suppress) { e.stopPropagation(); e.preventDefault(); suppress = false } }

  sheet.addEventListener('touchstart', start, { passive: true })
  sheet.addEventListener('touchmove', move, { passive: false })
  sheet.addEventListener('touchend', end)
  sheet.addEventListener('touchcancel', end)
  sheet.addEventListener('click', click, true)
  return () => {
    for (const [n, f] of [['touchstart', start], ['touchmove', move], ['touchend', end], ['touchcancel', end]]) sheet.removeEventListener(n, f)
    sheet.removeEventListener('click', click, true)
    sheet.style.touchAction = ''
  }
}
