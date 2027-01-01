// The Android app (android/, docs/phone.md "The Android app"): the same pages in a native shell, whose `OrcaShell`
// plugin gives native notifications, updates of the app itself and the computer's address. In a browser there is no
// plugin and nothing here does anything.

/** The app's plugin, or null in a browser. */
export const shellOf = (win) => (win?.Capacitor?.isNativePlatform?.() && win.Capacitor.Plugins?.OrcaShell) || null
export const shell = () => shellOf(globalThis.window)

/** The bot whose own window of the app this is (BotActivity.kt), else null: its app is the first screen, with no tabs under it. */
export const botWindow = shell() && new URLSearchParams(location.search).get('bot')

let backAt = -Infinity
/** A page's own back arrow. In a bot's window a step past the first screen leaves it, as the phone's Back. A double tap is
 *  one step: the page under this one has its arrow in the same place. */
export const stepBack = (steps = 1) => { if (performance.now() - backAt < 400) return; backAt = performance.now(); if (botWindow) shell().back({ steps }); else history.go(-steps) }

/** Whether the computer offers a newer app than this one (`/android/app.json`); a debug build takes no update. */
export const isNewer = (app, offered) => !!app && !app.debug && Number.isInteger(offered?.versionCode) && offered.versionCode > app.versionCode

const X = { app: null, offered: null }

/** The app now: `{on, blocked, lost, reason, pins, version, versionCode, debug}`, null in a browser. */
export const shellApp = () => X.app
/** What a call to the plugin answered: the app now. */
export const shellIs = (s) => { if (X.app && s) X.app = s }
/** The newer version the computer offers (`{versionCode, versionName}`), or null. */
export const shellUpdate = () => isNewer(X.app, X.offered) ? X.offered : null

/** Reads the app's version and what the computer offers; `done` once both are known. */
export async function checkShell(done) {
  const s = shell()
  if (!s) return
  X.app = await s.status().catch(() => null)
  X.offered = await fetch('/android/app.json', { cache: 'no-cache' }).then((r) => r.ok ? r.json() : null).catch(() => null)
  done?.()
}

/** The status bar's icons follow the page's theme, not only the phone's. */
export function shellTheme(dark) {
  if (shell()) window.Capacitor.Plugins.SystemBars?.setStyle({ style: dark ? 'DARK' : 'LIGHT' }).catch(() => {})
}
