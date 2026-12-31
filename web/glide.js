// A tap beside a list that still glides. Chromium spends it on stopping the glide, wherever the finger lands, and sends no
// click: Send or Back did nothing while the transcript was still moving. Such a tap gets its click here, as in Orca mobile.
// A tap on the gliding list itself only stops it, as everywhere.

const SLOP = 10 // px a tapping finger may move
const HOLD = 400 // ms: longer is a long press
const GLIDING = 250 // ms since the last scroll event
const CLICK = 60 // ms the browser's own click takes at most, when it sends one
const LATE = 500 // ms in which one that comes later still is the same tap

/** Whether `el` moves with the scroll of `box` (the page's own scroll leaves what is fixed on the screen where it is). */
function moves(el, box) {
  if (box !== document) return box.contains(el)
  for (let n = el; n instanceof Element; n = n.parentElement) if (getComputedStyle(n).position === 'fixed') return false
  return true
}

export function tapBesideGlides() {
  if (!/Chrome\//.test(navigator.userAgent)) return
  let box = null, scrolledAt = -Infinity, tap = null, waiting = null, answeredAt = -Infinity
  const on = (type, f) => document.addEventListener(type, f, { capture: true, passive: true })
  on('scroll', (e) => { box = e.target; scrolledAt = performance.now() })
  on('touchstart', (e) => {
    const { target, touches: [f] } = e
    tap = e.touches.length === 1 && performance.now() - scrolledAt < GLIDING && !moves(target, box) ? { target, x: f.clientX, y: f.clientY, at: performance.now() } : null
  })
  on('touchmove', (e) => { if (tap && Math.hypot(e.touches[0].clientX - tap.x, e.touches[0].clientY - tap.y) > SLOP) tap = null })
  on('touchcancel', () => { tap = null })
  on('touchend', (e) => {
    const was = tap
    tap = null
    if (!was || e.defaultPrevented || performance.now() - was.at > HOLD) return
    waiting = was
    setTimeout(() => {
      if (waiting !== was) return
      waiting = null
      if (!was.target.isConnected) return
      answeredAt = performance.now()
      was.target.closest('input, textarea')?.focus()
      was.target.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, composed: true, view: window, detail: 1, clientX: was.x, clientY: was.y }))
    }, CLICK)
  })
  document.addEventListener('click', (e) => {
    if (!e.isTrusted || e.detail === 0) return // from here, or a keyboard's
    waiting = null
    if (performance.now() - answeredAt < LATE) { answeredAt = -Infinity; e.preventDefault(); e.stopImmediatePropagation() }
  }, true)
}
