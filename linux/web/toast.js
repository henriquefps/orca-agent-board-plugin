// Swipe the toast away. Plain JS, no dependencies:
//
//   const off = initToastSwipe(toastEl, { onDismiss, onHold, onResume })
//
//   toastEl     the toast (fixed under the header).
//   onDismiss   the swipe dismissed it: hide it and cancel its timer.
//   onHold      a finger took it (past the slop): pause the timer.
//   onResume    released and it snapped back: restart the timer (not called after a dismiss).
//   returns off(): stops listening.
//
// Rules (the hfps design kit, gestures): the toast follows the finger 1:1 (`translate`, which keeps the CSS
// `transform` that centres it), fading with the distance; up (the way it came in) or sideways dismisses by distance
// or a fast flick, down is a rubber band. Snapping back is a CSS transition, so a finger can catch it mid-way. A
// touch that does not move stays a tap, which the toast swallows (nothing under it is clicked). The decisions are
// pure and tested (lib.js).
import { releaseVelocity, toastAxis, toastOffset, toastRelease } from './lib.js'

const EASE = 'cubic-bezier(.2,.8,.2,1)'

export function initToastSwipe(el, { onDismiss = () => {}, onHold = () => {}, onResume = () => {} } = {}) {
  const reduced = matchMedia('(prefers-reduced-motion: reduce)')
  el.style.touchAction = 'none'
  let d = null, leaving = false

  const now = () => { // where it sits now, also mid-transition
    const m = /^(-?[\d.]+)px\s*(-?[\d.]+)?/.exec(getComputedStyle(el).translate || '')
    return m ? { x: +m[1], y: +(m[2] || 0) } : { x: 0, y: 0 }
  }
  const paint = (x, y, op) => { el.style.translate = x || y ? `${x}px ${y}px` : ''; el.style.opacity = op < 1 ? String(op) : '' }
  const clear = () => { el.style.translate = ''; el.style.opacity = ''; el.style.transition = '' }

  const down = (e) => {
    if (leaving || (e.pointerType === 'mouse' && e.button !== 0)) return
    const from = now()
    el.style.transition = 'none'
    d = { id: e.pointerId, x0: e.clientX, y0: e.clientY, bx: from.x, by: from.y, axis: null, off: 0, size: 0, samples: [] }
  }
  const move = (e) => {
    if (!d || e.pointerId !== d.id) return
    const dx = e.clientX - d.x0, dy = e.clientY - d.y0
    if (!d.axis) {
      d.axis = toastAxis({ dx, dy })
      if (!d.axis) return
      onHold()
      try { el.setPointerCapture(e.pointerId) } catch { /* already released */ }
    }
    d.size = d.axis === 'x' ? el.offsetWidth : el.offsetHeight
    d.off = toastOffset(d.axis, d.axis === 'x' ? d.bx + dx : d.by + dy)
    d.samples.push({ p: d.off, t: performance.now() })
    if (d.samples.length > 10) d.samples.shift()
    const op = 1 - Math.min(1, Math.abs(d.off) / (d.size || 1))
    if (d.axis === 'x') paint(d.off, 0, op); else paint(0, d.off, op)
  }
  const up = (e) => {
    if (!d || e.pointerId !== d.id) return
    const s = d
    d = null
    if (!s.axis) { clear(); return }
    const verdict = e.type === 'pointercancel' ? 'snap' : toastRelease({ axis: s.axis, offset: s.off, velocity: releaseVelocity(s.samples), size: s.size })
    if (verdict === 'snap') {
      el.style.transition = reduced.matches ? 'none' : `translate .22s ${EASE}, opacity .22s ${EASE}`
      paint(0, 0, 1)
      onResume()
      return
    }
    leaving = true
    const far = s.axis === 'x' ? innerWidth * (Math.sign(s.off) || 1) : -(s.size + el.getBoundingClientRect().top + 20)
    let done = false
    const finish = () => { if (done) return; done = true; leaving = false; onDismiss(); clear() }
    el.style.transition = reduced.matches ? 'opacity .15s linear' : `translate .2s ${EASE}, opacity .2s linear`
    el.style.opacity = '0'
    if (!reduced.matches) el.style.translate = s.axis === 'x' ? `${far}px 0px` : `0px ${far}px`
    el.addEventListener('transitionend', finish, { once: true })
    setTimeout(finish, 320)
  }
  // The toast is on top of the board: a tap on it never reaches what is under it. Its own button (Undo) works.
  const click = (e) => { if (e.target.closest('button')) return; e.stopPropagation(); e.preventDefault() }

  el.addEventListener('pointerdown', down)
  el.addEventListener('pointermove', move)
  el.addEventListener('pointerup', up)
  el.addEventListener('pointercancel', up)
  el.addEventListener('click', click, true)
  return () => {
    el.removeEventListener('pointerdown', down); el.removeEventListener('pointermove', move)
    el.removeEventListener('pointerup', up); el.removeEventListener('pointercancel', up)
    el.removeEventListener('click', click, true); el.style.touchAction = ''; clear()
  }
}
