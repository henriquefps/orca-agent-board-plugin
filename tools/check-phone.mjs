// Checks the phone PWA in a touch-emulated Chromium against a running `agent-board-engine --serve <port> --demo`:
// no horizontal overflow in List, Projects and Runs (360 and 390 px, light and dark, with worst-case data added on top
// of the demo board), Settings (its list and screens: overflow, Back order, the list's scroll), the grouped sheets (group
// and body colours differ), the bottom sheet's drag to close, and the chat (overflow, Back, the reasoning effort, the
// toast under the header and its swipe, other agents' messages as rows that open, the suggested reply filling the field,
// cited files as links that open in the viewer, the subagents pill and its sheet (a workflow into its phases and agents, finished work), quoting a selection, quote lines in
// the field, Copy all and Clear, the composer's two states and an empty chat's blank slate, the Queued list's Delete and
// Send now, @ mentions (Agents, Bots and their chats, Files; chips in the field and in the sent message), swiping between
// the chat's images, their actions (Download, Copy image), the ↑ under a reply, lists and code blocks on Return, hidden characters leaving pasted text, /plan,
// the sign-in request card and a swipe right taking the suggested reply; with a shots dir, its
// screenshots), and what the phone keeps (the saved board while the engine answers and when it is stopped, a saved chat
// read offline, its images and visuals from their copies (a changed one swapped, a failed one tried again, a dropped chat's gone), Settings › Clear saved data), and the floating tabs (hidden while reading down, over no last row) with the Inbox (its rows, chips, badge, a row's tap
// opening the chat at the message or the whole message in place, the plan's groups (Now, Later, No pending ask folded), a
// row's brief and reason, the AI card at the end of the chat with its whole brief and Go ahead, Archive, Settings ›
// Inbox's AI switch, models and AI costs, and the whole Inbox and Tasks off and on, followed by another page; with a shots dir, the Inbox's, the
// chat card's and AI costs' screenshots), and the Bots tab (who needs you, the groups, the search, a bot that starts to wait, no tab without bots), a bot's app (its screens, a decision with a reason, undo, the detail, send), an app that is a page of the bot's own (its screens and back, a search and a correction by the bot's program, a part that changes under a field, offline, a hostile page), silencing the notifications (the notice on every tab and on a second phone, the periods), the line of tabs and search at the bottom (only the open tab's name, the search on each tab, 320 to 390 px, alone with one tab), and the Tasks (the list, a task's page, the corrections, Resume, Settings › Old chats), and Edit and resend (where it shows, a refusal, a rewind on two phones and after
// a reload), and pasting an image and sharing into a chat (with a stand-in for the Android app: the list, the draft, an upload
// that fails, nothing sent), a sent message held at the top while its reply streams, with folded notices, the queue at a usage limit, the usage of each account (its button on every tab, its sheet), and renaming a chat (from its card and from itself). Needs Playwright (`npm i playwright` somewhere, then
// `NODE_PATH=<its node_modules>`), e.g.:
// The last two parts start an engine of their own (`AGENT_BOARD_ENGINE`, else engine/.build/debug) over a copy of web/, whose files change while the app is open.
//   AGENT_BOARD_OWNER=me@example.com agent-board-engine --serve 8445 --demo
//   NODE_PATH=/tmp/shots/node_modules node tools/check-phone.mjs http://127.0.0.1:8445 [shots-dir]
// Run it once with LANG=en_US.UTF-8 and once with LANG=pt_BR.UTF-8 for the engine to check both languages.
import fs from 'node:fs'
import http from 'node:http'
import { spawn } from 'node:child_process'
import net from 'node:net'
import os from 'node:os'
import { createRequire } from 'node:module'
const { chromium } = createRequire(import.meta.url)('playwright')

const target = new URL(process.argv[2] || 'http://127.0.0.1:8445')
const shots = process.argv[3]
const owner = process.env.AGENT_BOARD_OWNER || 'me@example.com'

// `tailscale serve` adds the owner's login and the page's https origin; this small proxy stands in for it. With
// `engineDown` it answers as tailscale serve does when the engine is stopped: 502, and no WebSocket.
let engineDown = false, filesDown = false // `filesDown`: only the WebSocket answers
let onMedia = null // answers a chat's image or visual in the engine's place, when it returns true
const mediaSeen = [] // each request for one that came past the phone's own copies: `{ method, url, status }`
const sockets = new Set()
const proxy = http.createServer((req, res) => {
  if (/^\/chat\/(image|visual)\?/.test(req.url)) res.on('finish', () => mediaSeen.push({ method: req.method, url: req.url, status: res.statusCode }))
  if (engineDown || filesDown) { req.resume(); return res.writeHead(502).end() }
  if (onMedia && /^\/chat\/(image|visual)\?/.test(req.url) && onMedia(req, res)) return
  const up = http.request({ host: target.hostname, port: target.port, path: req.url, method: req.method, headers: { ...req.headers, 'tailscale-user-login': owner, ...(req.headers.origin === base ? { host: target.host, origin: `https://${target.host}` } : {}) } },
    (r) => { res.writeHead(r.statusCode, r.headers); r.pipe(res) })
  up.on('error', () => res.writeHead(502).end())
  req.pipe(up)
})
proxy.on('upgrade', (req, socket, head) => {
  if (engineDown) return socket.destroy()
  const up = net.connect(target.port, target.hostname, () => {
    const h = { ...req.headers, 'tailscale-user-login': owner, origin: `https://${req.headers.host.replace(/^[^:]*/, target.hostname)}` }
    h.host = `${target.hostname}:${target.port}`; h.origin = `https://${h.host}`
    up.write(`${req.method} ${req.url} HTTP/1.1\r\n${Object.entries(h).map(([k, v]) => `${k}: ${v}`).join('\r\n')}\r\n\r\n`)
    up.write(head); up.pipe(socket); socket.pipe(up); sockets.add(socket); socket.on('close', () => sockets.delete(socket))
  })
  up.on('error', () => socket.destroy()); socket.on('error', () => up.destroy())
})
await new Promise((r) => proxy.listen(0, '127.0.0.1', r))
const base = `http://127.0.0.1:${proxy.address().port}`
const LONG = 'a-very-long-project-name-that-never-breaks-'.repeat(3)
let failed = 0
const ok = (cond, what) => { console.log(`${cond ? 'ok  ' : 'FAIL'} ${what}`); if (!cond) failed++ }

/** Worst-case rows added to the engine's board: long unbreakable names, 4 machines, big counts, several PRs. */
function worstCase(state) {
  const b = state.board
  if (!b?.items) return state
  const pr = (n) => ({ number: n, url: `https://example.com/pull/${n}`, state: 'open', ci: 'passing', review: 'approved' })
  const card = (id) => ({ kind: 'card', id, noProfile: true, profileKey: 'x', status: 'unread', title: LONG, message: LONG, time: '12 d', projectLine: `${LONG} / ${LONG}`, host: LONG, prs: [1, 2, 3, 4, 5, 6].map(pr),
    parent: { before: 'child of ', label: LONG, after: '' }, mobile: { machine: 'M', worktreeId: 'w' } })
  const counts = [['waiting', 1234], ['failed', 12], ['working', 99], ['unread', 5], ['done', 9]].map(([status, count]) => ({ status, count, label: `${count} ${status} in a very long phrase that must not widen the row` }))
  const ws = { kind: 'workspace', id: 'w-worst', name: LONG, host: LONG, icon: 'branch', prs: [1, 2, 3, 4, 5, 6].map(pr), kanban: LONG, time: '12 d', cards: [card('c-worst')], mobile: { machine: 'M', worktreeId: 'w' } }
  const group = { kind: 'group', key: 'worst', noProfile: true, name: LONG, hosts: ['Machine one', 'Machine two', 'Machine three', LONG], open: false, counts, meta: '9999 ws · 12 d', children: [ws] }
  const open = { ...group, key: 'worst-open', open: true, hosts: [LONG] }
  const run = { kind: 'run', key: 'run-worst', title: LONG, open: true, counts, review: '99 to review', time: '12 d', tasks: [{ title: LONG, status: 'working', label: LONG, model: LONG, where: LONG, workspaceId: 'M|w', prs: [1, 2, 3, 4, 5, 6].map(pr), note: LONG }] }
  const items = b.items
  const hasRuns = items.some((i) => i.kind === 'run')
  return { ...state, board: { ...b, items: hasRuns ? [run, ...items] : [group, open, ...items], pinned: b.pinned } }
}

async function open(browser, { width, height = 800, dark, worst }) {
  const ctx = await browser.newContext({ viewport: { width, height }, hasTouch: true, isMobile: true, deviceScaleFactor: 2,
    colorScheme: dark ? 'dark' : 'light', permissions: ['clipboard-read', 'clipboard-write'] })
  const page = await ctx.newPage()
  // CPU_THROTTLE=4 slows the page's CPU 4x, to shake out timing races (CI's runners are slower than a desktop).
  if (process.env.CPU_THROTTLE) await (await ctx.newCDPSession(page)).send('Emulation.setCPUThrottlingRate', { rate: +process.env.CPU_THROTTLE })
  if (worst) await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    server.onMessage((m) => {
      let j; try { j = JSON.parse(m) } catch { return ws.send(m) }
      ws.send(j.type === 'state' ? JSON.stringify(worstCase(j)) : m)
    })
    ws.onMessage((m) => server.send(m))
  })
  await page.goto(base, { waitUntil: 'networkidle' })
  await page.waitForSelector('#items > *', { timeout: 15000 })
  return { ctx, page }
}

/** The pixel in the round corner of the open sheet: transparent where Chrome drew nothing (see `.sheet` in style.css). From
 *  a capture of the whole page: a clipped one is drawn anew, without the hole. */
async function corner(page) {
  const { y, full } = await page.evaluate(() => { const s = document.querySelector('.sheet'); return { y: s.getBoundingClientRect().y, full: s.scrollHeight > s.clientHeight } })
  const png = (await page.screenshot()).toString('base64'), blank = await page.context().newPage()
  const alpha = await blank.evaluate(async ([png, y]) => { const i = new Image(); i.src = `data:image/png;base64,${png}`; await i.decode()
    const g = new OffscreenCanvas(1, 1).getContext('2d'); g.drawImage(i, -2, -2 - Math.round(y * 2)); return g.getImageData(0, 0, 1, 1).data[3] }, [png, y])
  await blank.close()
  return { full, alpha }
}

const overflow = (page) => page.evaluate(() => ({ sw: document.documentElement.scrollWidth, cw: document.documentElement.clientWidth }))

async function view(page, id) {
  await page.click(`[data-act="view"][data-view="${id}"]`)
  await page.waitForTimeout(500)
  // Open every group so the rows inside are checked too.
  for (let i = 0; i < 3; i++) {
    const closed = await page.$$('.ghead[aria-expanded="false"], .run .ghead')
    if (!closed.length) break
    await page.evaluate(() => document.querySelectorAll('.ghead[aria-expanded="false"]').forEach((h) => h.click()))
    await page.waitForTimeout(300)
  }
}

const browser = await chromium.launch()
// Every page reports an icon button that was drawn without an icon (an unknown name gives an empty button), in every
// state the checks below go through.
const bare = new Set()
const newContext = browser.newContext.bind(browser)
browser.newContext = async (o) => {
  const ctx = await newContext(o)
  ctx.on('console', (m) => { if (m.text().startsWith('bare-icon ')) bare.add(m.text().slice(10)) })
  await ctx.addInitScript(() => new MutationObserver(() => {
    for (const b of document.querySelectorAll('.icon-btn, .send, .jump, .tab-ic'))
      if (!b.textContent.trim() && !b.querySelector('img, svg path[d]:not([d=""])')) console.log('bare-icon ' + b.outerHTML.slice(0, 160))
  }).observe(document, { childList: true, subtree: true }))
  return ctx
}
for (const worst of [false, true]) for (const dark of [false, true]) for (const width of [360, 390]) {
  const { ctx, page } = await open(browser, { width, dark, worst })
  for (const v of ['list', 'projects', 'runs']) {
    await view(page, v)
    const o = await overflow(page)
    ok(o.sw <= o.cw, `${worst ? 'worst-case ' : ''}${v} ${width}px ${dark ? 'dark' : 'light'} ${await page.evaluate(() => document.documentElement.lang)}: scrollWidth ${o.sw} <= ${o.cw}`)
    if (shots && width === 390 && v === 'projects') {   // the group rows, collapsed: name, counts, one meta line
      await page.click('[data-act="toggle-all"]'); await page.waitForTimeout(400)
      await page.evaluate(() => scrollTo(0, 0))
      await page.screenshot({ path: `${shots}/projects${worst ? '-worst-case' : ''}-${dark ? 'dark' : 'light'}.png` })
      await page.click('[data-act="toggle-all"]'); await page.waitForTimeout(300)
    }
  }
  const tag = `${worst ? 'worst-case ' : ''}${width}px ${dark ? 'dark' : 'light'}`
  // The card menu and the profiles picker are grouped sheets: no overflow, and the group is not the sheet's colour.
  for (const [what, open] of [['card menu', '.card [data-act="card-menu"]'], ['profiles', '[data-act="profiles"]']]) {
    await page.click('[data-act="view"][data-view="list"]'); await page.waitForTimeout(300)
    await page.click(open); await page.waitForTimeout(300)
    const r = await page.evaluate(() => { const s = document.querySelector('.sheet'), g = s.querySelector('.list'); const bg = (e) => getComputedStyle(e).backgroundColor
      return { fits: s.scrollWidth <= s.clientWidth, body: getComputedStyle(s).backgroundImage, group: g && bg(g) } })
    ok(r.fits, `${what} sheet ${tag}: no overflow`)
    ok(r.group && r.body.includes('rgb') && !r.body.includes(r.group), `${what} sheet ${tag}: the group (${r.group}) differs from the body (${r.body})`)
    await page.goBack(); await page.waitForTimeout(300)
  }
  // Settings: the list and every screen, no sideways scroll; the groups differ from the page.
  await page.click('[data-act="settings"]'); await page.waitForTimeout(300)
  const screens = await page.$$eval('#settings [data-act="set-go"]', (b) => b.map((x) => x.dataset.screen))
  for (const id of [null, ...screens]) {
    if (id) { await page.click(`#settings [data-screen="${id}"]`); await page.waitForTimeout(250) }
    const r = await page.evaluate(() => { const p = document.querySelector('#settings .pane:not([hidden])'), sc = p.querySelector('.set-scroll'), g = p.querySelector('.list')
      return { fits: sc.scrollWidth <= sc.clientWidth && document.documentElement.scrollWidth <= document.documentElement.clientWidth, page: getComputedStyle(document.querySelector('#settings')).backgroundColor, group: g && getComputedStyle(g).backgroundColor } })
    ok(r.fits, `settings ${id || 'list'} ${tag}: no sideways scroll`)
    if (r.group) ok(r.group !== r.page, `settings ${id || 'list'} ${tag}: the group (${r.group}) differs from the page (${r.page})`)
    if (id) { await page.click('#settings .pane:not([hidden]) [data-act="set-back"]'); await page.waitForTimeout(250) }
  }
  ok(screens.length >= 6, `settings ${tag}: the list has its screens (${screens.join(', ')})`)
  await ctx.close()
}

// Settings' routes: the gear opens #settings; a row opens #settings/<screen>, focused on its title; the back arrow and
// Android's back go screen → list (where it was scrolled) → board; a link to a screen opens it with the list and the
// board under it; an unknown screen shows the list.
{
  const { ctx, page } = await open(browser, { width: 390, dark: false })
  await page.setViewportSize({ width: 390, height: 420 })
  const state = () => page.evaluate(() => {
    const v = document.querySelector('#settings'), pane = v && !v.hidden ? v.querySelector('.pane:not([hidden])') : null
    return { hash: location.hash, pane: pane?.dataset.pane || null, title: pane?.querySelector('h1').textContent, focus: document.activeElement?.tagName,
      scroll: v?.querySelector('[data-pane="list"] .set-scroll').scrollTop, board: !!document.querySelector('#items .card') && getComputedStyle(document.querySelector('#board')).display !== 'none' }
  })
  await page.click('[data-act="settings"]'); await page.waitForTimeout(300)
  let s = await state()
  ok(s.hash === '#settings' && s.pane === 'list', `settings: the gear opens the list at #settings (${s.hash})`)
  const max = await page.evaluate(() => { const sc = document.querySelector('#settings [data-pane="list"] .set-scroll'); sc.scrollTop = 120; return sc.scrollTop })
  const tapRow = (id) => page.evaluate((id) => document.querySelector(`#settings [data-screen="${id}"]`).click(), id)
  await tapRow('notifications'); await page.waitForTimeout(300)
  s = await state()
  ok(s.hash === '#settings/notifications' && s.pane === 'screen' && s.focus === 'H1', `settings: a row opens its screen, focus on the title (${s.hash}, ${s.title})`)
  await page.click('#settings [data-pane="screen"] [data-act="set-back"]'); await page.waitForTimeout(300)
  s = await state()
  ok(s.hash === '#settings' && s.pane === 'list' && s.scroll === max, `settings: the back arrow returns to the list where it was scrolled (${s.scroll} = ${max})`)
  await tapRow('appearance'); await page.waitForTimeout(300)
  await page.goBack(); await page.waitForTimeout(300)
  s = await state()
  ok(s.hash === '#settings' && s.pane === 'list' && s.scroll === max, `settings: Back from a screen returns to the list where it was scrolled (${s.scroll})`)
  await page.goBack(); await page.waitForTimeout(300)
  s = await state()
  ok(!s.hash && !s.pane && s.board, 'settings: Back again returns to the board')
  await page.click('[data-act="settings"]'); await page.waitForTimeout(300)
  await page.click('#settings [data-pane="list"] [data-act="set-back"]'); await page.waitForTimeout(300)
  s = await state()
  ok(!s.hash && !s.pane && s.board, 'settings: the list\'s back arrow returns to the board')
  // A setting saves on change and shows on the list.
  await page.click('[data-act="settings"]'); await page.waitForTimeout(300)
  await page.click('#settings [data-screen="text-size"]'); await page.waitForTimeout(300)
  await page.tap('#settings [data-act="zoom"][data-zoom="110"]'); await page.waitForTimeout(300)
  ok(await page.evaluate(() => document.documentElement.style.fontSize === '17.6px' && document.querySelector('[data-zoom="110"]').getAttribute('aria-pressed') === 'true'), 'settings: a tap on Text size › 110% applies at once')
  await page.goBack(); await page.waitForTimeout(300)
  ok(await page.evaluate(() => document.querySelector('#settings [data-value="text-size"]').textContent === '110%'), 'settings: the list shows the new value')
  await ctx.close()
  for (const [hash, want] of [['#settings/text-size', 'screen'], ['#settings/nope', 'list']]) {
    const c2 = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true })
    const p2 = await c2.newPage()
    await p2.goto(base + '/' + hash, { waitUntil: 'networkidle' }); await p2.waitForTimeout(500)
    const pane = () => p2.evaluate(() => { const v = document.querySelector('#settings'); return v && !v.hidden ? v.querySelector('.pane:not([hidden])').dataset.pane : null })
    ok(await pane() === want, `settings: ${hash} opens the ${want}`)
    if (want === 'screen') {
      await p2.goBack(); await p2.waitForTimeout(300)
      const a = await pane()
      await p2.goBack(); await p2.waitForTimeout(300)
      ok(a === 'list' && await pane() === null && await p2.evaluate(() => !location.hash), `settings: opened at a screen, Back goes to the list (${a}), then the board`)
    }
    await c2.close()
  }
}

// A group member's chat takes no message (the demo's "Launch room"): its card offers no reply, in the card or its menu,
// and its Inbox row (a question a plain yes would answer) no Go ahead; other cards and rows still do.
{
  const { ctx, page } = await open(browser, { width: 390, dark: false })
  await page.click('[data-act="view"][data-view="list"]'); await page.waitForTimeout(400)
  for (const sel of ['[data-act="bot"][data-open="false"]', '[data-act="bot-more"][aria-expanded="false"]']) {
    await page.evaluate((q) => document.querySelectorAll(q).forEach((b) => b.click()), sel); await page.waitForTimeout(400)
  }
  const member = '.card[data-id$="bot-group-member-demo"]'
  const offers = await page.evaluate((m) => { const c = document.querySelector(m)
    return c && { reply: !!c.querySelector('[data-act="reply"]'), sugg: !!c.querySelector('.sugg'), others: document.querySelectorAll('.card [data-act="reply"]').length } }, member)
  ok(offers && !offers.reply && !offers.sugg && offers.others > 0, `group member: its card offers no reply, another still does (${JSON.stringify(offers)})`)
  await page.click(`${member} [data-act="card-menu"]`); await page.waitForTimeout(300)
  ok(await page.evaluate(() => !!document.querySelector('.sheet') && !document.querySelector('.sheet [data-act="reply-id"]')), 'group member: its card menu has no Reply…')
  await page.goBack(); await page.waitForTimeout(300)
  await page.tap('#tabs [data-tab="inbox"]'); await page.waitForTimeout(500)
  const go = await page.evaluate(() => Object.fromEntries([...document.querySelectorAll('#ib-body .irow')].map((r) => [r.dataset.row.split('|').pop(), r.querySelectorAll('[data-act="ib-go"]').length])))
  ok(go['bot-group-member-demo'] === 0 && go['c-legacy'] === 1, `group member: its Inbox row has no Go ahead, another does (${JSON.stringify(go)})`)
  await ctx.close()
}

/** A phone with notifications on: the permission granted and a subscription (no push service is reached). */
const pushOn = () => {
  Object.defineProperty(Notification, 'permission', { get: () => 'granted' })
  const sub = { endpoint: 'https://push.example.com/demo', options: {}, toJSON() { return { endpoint: this.endpoint, keys: {} } }, unsubscribe: async () => true }
  PushManager.prototype.getSubscription = async () => sub
}

// Settings › Notifications › Which chats: three switches (top-level and bots on, the profile off), the child
// workspaces' choice (Only when they fail), in the computer's language; a change saves and goes to the engine.
{
  const c2 = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true })
  await c2.addInitScript(pushOn)
  const posted = []
  await c2.route('**/push/subscribe', (r) => { posted.push(JSON.parse(r.request().postData()).prefs); r.fulfill({ status: 200, contentType: 'application/json', body: '{"ok":true}' }) })
  const p2 = await c2.newPage()
  await p2.goto(base + '/#settings/notifications', { waitUntil: 'networkidle' }); await p2.waitForSelector('#settings [data-push-child]')
  const read = () => p2.evaluate(() => ({
    eyebrows: [...document.querySelectorAll('#settings .pane:not([hidden]) .eyebrow')].map((e) => e.textContent),
    kinds: Object.fromEntries([...document.querySelectorAll('#settings [data-push-kind]')].map((b) => [b.dataset.pushKind, b.getAttribute('aria-checked')])),
    child: document.querySelector('#settings [data-push-child][aria-checked="true"]')?.dataset.pushChild,
    choices: document.querySelectorAll('#settings [data-push-child][role="menuitemradio"]').length,
  }))
  const tr = await p2.evaluate(async () => (await (await fetch('/strings.json')).json()).strings)
  let r = await read()
  ok(['Notify me when', 'Which chats', 'Child workspaces'].every((k) => r.eyebrows.includes(tr[k] || k)), `notifications: Which chats and Child workspaces groups (${r.eyebrows.join(', ')})`)
  ok(r.kinds.topLevel === 'true' && r.kinds.bots === 'true' && r.kinds.onlyProfile === 'false' && r.child === 'failed' && r.choices === 3,
    `notifications: the defaults (top-level and bots on, profile off, children only when they fail): ${JSON.stringify(r)}`)
  await p2.tap('#settings [data-push-child="never"]'); await p2.waitForTimeout(300)
  await p2.tap('#settings [data-push-kind="bots"]'); await p2.waitForTimeout(300)
  r = await read()
  ok(r.child === 'never' && r.kinds.bots === 'false' && posted.at(-1)?.children === 'never' && posted.at(-1)?.bots === false && posted.at(-1)?.topLevel === true,
    `notifications: a change saves and goes to the engine (${JSON.stringify(posted.at(-1))})`)
  ok(await p2.evaluate(() => JSON.parse(localStorage.getItem('ab.push')).children === 'never'), 'notifications: the choice stays on this phone')
  await c2.close()
}

// Screenshots (with a shots dir): the settings list, the Notifications screen (as on a phone where they are on; then
// scrolled to Which chats), a card's ⋯ menu and the profiles picker, light and dark.
if (shots) for (const dark of [false, true]) {
  const { ctx, page } = await open(browser, { width: 390, dark })
  const m = dark ? 'dark' : 'light'
  await page.click('.card [data-act="card-menu"]'); await page.waitForTimeout(400)
  await page.screenshot({ path: `${shots}/phone-card-menu-${m}.png` })
  await page.goBack(); await page.waitForTimeout(300)
  await page.click('[data-act="profiles"]'); await page.waitForTimeout(400)
  await page.screenshot({ path: `${shots}/phone-profiles-${m}.png` })
  await page.goBack(); await page.waitForTimeout(300)
  await page.click('.np'); await page.waitForTimeout(400)
  await page.screenshot({ path: `${shots}/phone-file-in-profile-${m}.png` })
  await page.goBack(); await page.waitForTimeout(300)
  await page.evaluate(() => document.querySelector('.np').scrollIntoView({ block: 'center' })); await page.waitForTimeout(400)
  await page.screenshot({ path: `${shots}/phone-no-profile-${m}.png` })
  await ctx.close()
  const c2 = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2, colorScheme: m })
  await c2.addInitScript(pushOn)
  const p2 = await c2.newPage()
  await p2.goto(base, { waitUntil: 'networkidle' }); await p2.waitForSelector('#items > *')
  await p2.click('[data-act="settings"]'); await p2.waitForTimeout(800)
  await p2.screenshot({ path: `${shots}/phone-settings-${m}.png` })
  await p2.click('#settings [data-screen="notifications"]'); await p2.waitForTimeout(800)
  ok(await p2.evaluate(() => document.querySelectorAll('#settings [role="switch"]').length === 8), `notifications screen ${m}: the main switch, one per kind and Which chats`)
  await p2.screenshot({ path: `${shots}/phone-notifications-${m}.png` })
  await p2.evaluate(() => { const sc = document.querySelector('#settings [data-pane="screen"] .set-scroll'); sc.scrollTop = sc.scrollHeight }); await p2.waitForTimeout(200)
  await p2.screenshot({ path: `${shots}/phone-notifications-chats-${m}.png` })
  await c2.close()
}

// Screenshots (with a shots dir), before any check sends the demo chats a message: the board with the bottom bar
// (List light, Projects dark), the Inbox and a chat with its AI card, light and dark.
if (shots) for (const dark of [false, true]) {
  const { ctx, page } = await open(browser, { width: 390, dark })
  const m = dark ? 'dark' : 'light'
  if (dark) await view(page, 'projects')
  await page.evaluate(() => scrollTo(0, 0)); await page.waitForTimeout(300)
  await page.screenshot({ path: `${shots}/phone-${dark ? 'projects' : 'list'}-${m}.png` })
  await page.tap('#tabs [data-tab="inbox"]'); await page.waitForTimeout(500)
  await page.screenshot({ path: `${shots}/phone-inbox-${m}.png` })
  await page.click('#ib-body [data-act="ib-fold"]'); await page.waitForTimeout(300) // No pending ask, opened
  await page.evaluate(() => { const r = [...document.querySelectorAll('#ib-body .irow')].find((x) => x.querySelector('.ipill .ph, .ipill')?.textContent.trim() === 'Answered'); r?.scrollIntoView({ block: 'center' }) })
  await page.waitForTimeout(300)
  await page.screenshot({ path: `${shots}/phone-inbox-answered-${m}.png` })
  await page.click('#ib-body [data-act="ib-fold"]'); await page.waitForTimeout(300)
  await page.evaluate(() => scrollTo(0, 0))
  await page.evaluate(() => [...document.querySelectorAll('#ib-body .irow')].find((r) => r.querySelector('.ititle').textContent === 'Webhook retries').querySelector('.ititle').click())
  await page.waitForSelector('#chat .ib-card:not([hidden]) .ibc', { timeout: 10000 }); await page.waitForTimeout(800)
  await page.screenshot({ path: `${shots}/phone-inbox-card-${m}.png` })
  await page.goto(`${base}/#settings/inbox`); await page.waitForSelector('#settings [data-act="inbox-ai"]'); await page.waitForTimeout(500)
  await page.screenshot({ path: `${shots}/phone-inbox-settings-${m}.png` })
  // AI costs (the demo's invented month): the top with the chart, then the split by model and project.
  await page.click('#settings [data-screen="ai-costs"]'); await page.waitForSelector('#settings .cbars'); await page.waitForTimeout(500)
  ok(await page.evaluate(() => { const sc = document.querySelector('#settings .pane:not([hidden]) .set-scroll'); return sc.scrollWidth <= sc.clientWidth }), `AI costs ${m}: no sideways scroll`)
  await page.screenshot({ path: `${shots}/phone-ai-costs-${m}.png` })
  await page.evaluate(() => document.querySelector('#settings .cperiod').scrollIntoView({ block: 'start' })); await page.waitForTimeout(300)
  await page.screenshot({ path: `${shots}/phone-ai-costs-split-${m}.png` })
  await ctx.close()
}

// The drag: a scripted touch drag on a tall sheet (the chat's model sheet).
async function tallSheet(page) {
  await openChat(page)
  await page.focus('#chat-text'); await page.waitForTimeout(200) // the chip is in the open composer's toolbar
  await page.click('#chat .chips [data-c="model"]')
  await page.waitForTimeout(300)
}
async function drag(page, fractionOfHeight, { steps = 12, stepMs = 30, fromBody = false } = {}) {
  const box = await page.evaluate(() => { const r = document.querySelector('.sheet').getBoundingClientRect(); return { x: r.x, y: r.y, w: r.width, h: r.height } })
  const cdp = await page.context().newCDPSession(page)
  const x = box.x + box.w / 2, y0 = box.y + (fromBody ? 30 : 8)
  const total = box.h * fractionOfHeight
  const touch = (type, y) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' ? [] : [{ x, y }] })
  await touch('touchStart', y0)
  for (let i = 1; i <= steps; i++) { await touch('touchMove', y0 + (total * i) / steps); await page.waitForTimeout(stepMs) }
  const mid = await page.evaluate(() => ({ t: document.querySelector('.sheet')?.style.transform, bg: document.querySelector('#sheet-layer').style.backgroundColor }))
  await touch('touchEnd', 0)
  await page.waitForTimeout(700)
  return { mid, closed: await page.evaluate(() => document.querySelector('#sheet-layer').hidden), after: await page.evaluate(() => document.querySelector('.sheet')?.style.transform || '') }
}
for (const [name, frac, opts, closes] of [['60% slow drag', 0.6, {}, true], ['15% slow drag', 0.15, {}, false], ['fast 15% flick', 0.15, { steps: 4, stepMs: 8 }, true]]) {
  const { ctx, page } = await open(browser, { width: 390, dark: false })
  await tallSheet(page)
  const r = await drag(page, frac, opts)
  ok(r.closed === closes, `${name}: ${closes ? 'closes' : 'snaps back'} (mid-drag ${r.mid.t}, backdrop ${r.mid.bg}; after: ${r.closed ? 'closed' : `open, transform "${r.after}"`})`)
  ok(!!r.mid.t, `${name}: the sheet followed the finger while dragging`)
  await ctx.close()
}
{ // From the body: only when scrolled to the top; scrolled down, the drag scrolls instead.
  const { ctx, page } = await open(browser, { width: 390, dark: false })
  await tallSheet(page)
  await page.evaluate(() => { const s = document.querySelector('.sheet'); s.scrollTop = 120 })
  const scrolled = await page.evaluate(() => document.querySelector('.sheet').scrollTop)
  const r = await drag(page, 0.5, { fromBody: true })
  ok(scrolled === 0 || (!r.closed && !r.mid.t), `body scrolled down (${scrolled}px): a drag does not move the sheet`)
  await ctx.close()
}
{ // A tap on a button is still a click.
  const { ctx, page } = await open(browser, { width: 390, dark: false })
  await page.click('[data-act="profiles"]')
  await page.waitForTimeout(200)
  const name = await page.evaluate(() => document.querySelectorAll('.sheet [data-act="profile"]')[1]?.textContent.trim())
  await page.tap('.sheet [data-act="profile"]:nth-child(2)')
  await page.waitForTimeout(600)
  ok(!!name && await page.evaluate((n) => document.querySelector('#sheet-layer').hidden && document.querySelector('#profile-name').textContent === n, name), `a tap on a row inside the sheet still clicks (picked ${name})`)
  await page.evaluate(() => { document.querySelector('[data-act="profiles"]').click() }); await page.waitForTimeout(200)
  await page.tap('.sheet [data-act="profile"]:nth-child(1)'); await page.waitForTimeout(400)
  await ctx.close()
}
{ // In no profile: the mark on the Legacy importer and not on a filed project; No profile shows it; filing it from the
  // sheet makes the mark go; taking it out again (from its ⋯) brings it back, as the demo was.
  const { ctx, page } = await open(browser, { width: 320, dark: false })
  const pill = '[data-act="pill"][data-key="hideIdle"]'
  await view(page, 'projects')
  if (await page.getAttribute(pill, 'aria-pressed') === 'true') { await page.click(pill); await page.waitForTimeout(400) }
  const mark = (key) => page.locator(`#items .group > .ghead[data-key="github.com/acme/${key}"] .np`).count()
  ok(await mark('legacy-importer') === 1 && await mark('web-shop') === 0, 'no profile: the mark is on the unfiled project and not on a filed one')
  const pick = async (id) => { await page.click('[data-act="profiles"]'); await page.click(`.sheet [data-act="profile"][data-id="${id}"]`); await page.waitForTimeout(500) }
  await pick('no-profile')
  ok(await mark('legacy-importer') === 1 && await page.locator('#items .ghead[data-key="github.com/acme/web-shop"]').count() === 0, 'no profile: the picker shows only what is in none')
  await page.click('.ghead[data-key="github.com/acme/legacy-importer"] .np'); await page.waitForTimeout(300)
  const on = () => page.getAttribute('.sheet [data-id="demo-side"]', 'aria-checked')
  const before = await on()
  await page.click('.sheet [data-id="demo-side"]'); await page.waitForTimeout(500)
  ok(before === 'false' && await on() === 'true' && await mark('legacy-importer') === 0, 'no profile: a switch in the sheet files the project and its mark goes')
  await page.goBack(); await page.waitForTimeout(300)
  await pick('')
  await page.click('.card[data-id*="legacy-importer"] [data-act="card-menu"], .group:has(> .ghead[data-key="github.com/acme/legacy-importer"]) [data-act="card-menu"]')
  await page.click('.sheet [data-act="file"]'); await page.waitForTimeout(300)
  await page.click('.sheet [data-id="demo-side"]'); await page.waitForTimeout(500)
  ok(await mark('legacy-importer') === 1, 'no profile: Profiles in the ⋯ takes it out again')
  const o = await overflow(page)
  ok(o.sw <= o.cw, `no profile 320px: scrollWidth ${o.sw} <= ${o.cw}`)
  await ctx.close()
}
// The chat's background work (the demo's "Checkout redesign" runs an in-session subagent, a shell command, a monitor and
// two workers, a third finished; a finished command is not counted): a pill centred over the composer sums up the
// running ones in Orca's words, clear of the suggested reply and the jump button; a tap lists them, each task with its
// kind and state; a worker with a chat opens it, and Back returns to the chat that started it. Chats without any show
// no pill.
for (const dark of [false, true]) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2, colorScheme: dark ? 'dark' : 'light' })
  const page = await ctx.newPage()
  const walk = (o, f) => { if (Array.isArray(o)) o.forEach((x) => walk(x, f)); else if (o && typeof o === 'object') { f(o); Object.values(o).forEach((x) => walk(x, f)) } }
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    server.onMessage((m) => { let j; try { j = JSON.parse(m) } catch { return ws.send(m) }
      if (j.type === 'chat.frame') walk(j, (o) => { if (o.resolution === 'pending') o.resolution = 'answered' })
      // The chip shows only while the chat is idle: the stream says so, with the host's suggestion.
      if (j.type === 'chat.frame' && (j.page || j.items)) {
        if (j.page) j.page.working = false
        if (j.working != null) j.working = false
        j.suggestion = { id: 'demo-sugg', text: 'Merge the cart totals first' }
      }
      ws.send(JSON.stringify(j)) })
    ws.onMessage((m) => server.send(m))
  })
  await page.goto(base, { waitUntil: 'networkidle' })
  await page.waitForSelector('#items > *', { timeout: 15000 })
  const tag = `subagents ${dark ? 'dark' : 'light'}`
  const id = await page.evaluate(() => [...document.querySelectorAll('.card')].find((c) => c.dataset.id.endsWith('c-main-new'))?.dataset.id)
  ok(!!id, `${tag}: the demo's coordinator chat is on the board`)
  await page.evaluate((id) => { location.hash = `#chat=${encodeURIComponent(id)}` }, id)
  await page.waitForSelector('#chat .subs-pill:not([hidden])', { timeout: 10000 })
  await page.waitForSelector('#chat .sugg', { timeout: 10000 })
  await page.waitForTimeout(400)
  const pill = await page.evaluate(() => {
    const r = (s) => document.querySelector(s).getBoundingClientRect(), p = r('#chat .subs-pill'), j = r('#chat .jump'), c = r('#chat .composer')
    return { pt: document.documentElement.lang.startsWith('pt'), text: document.querySelector('#chat .subs-pill').textContent.trim(),
      label: document.querySelector('#chat .subs-pill').getAttribute('aria-label'), spin: !!document.querySelector('#chat .subs-pill .i'), mid: Math.abs(p.left + p.width / 2 - innerWidth / 2),
      above: p.bottom <= c.top - 4, clearOfJump: p.right <= j.left || p.left >= j.right || p.bottom <= j.top || p.top >= j.bottom, h: p.height }
  })
  const sum = pill.pt ? '3 agentes · 1 shell · 1 monitor' : '3 agents · 1 shell · 1 monitor'
  ok(pill.text === sum && pill.label === sum && pill.spin, `${tag}: the pill sums up the agents (subagent and workers), the shell and the monitor: "${pill.text}", with its mark`)
  ok(pill.mid < 2 && pill.above && pill.clearOfJump && pill.h >= 32, `${tag}: the pill is centred above the composer (suggested reply included) and clear of the jump button`)
  await page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'); s.scrollTop = s.scrollHeight }); await page.waitForTimeout(300)
  ok(await page.evaluate(() => [...document.querySelectorAll('#chat .rows > .row')].pop().getBoundingClientRect().bottom <= document.querySelector('#chat .subs-pill').getBoundingClientRect().top),
    `${tag}: at the bottom, the last message ends above the pill`)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-subagents-${dark ? 'dark' : 'light'}.png` })
  await page.tap('#chat .subs-pill'); await page.waitForTimeout(500)
  const sheet = await page.evaluate(() => ({
    head: document.querySelector('.sheet').getAttribute('aria-label'),
    eyebrows: [...document.querySelectorAll('.sheet .subs-body .eyebrow')].map((e) => e.textContent),
    icons: document.querySelector('.sheet .subs-body .list').querySelectorAll('.lead svg').length,
    titles: [...document.querySelectorAll('.sheet .subs-body .opt .label')].map((e) => e.textContent),
    groups: document.querySelectorAll('.sheet .subs-body .list').length,
    taps: [...document.querySelectorAll('.sheet .subs-body [data-act="chat-id"]')].map((e) => e.dataset.id),
    subs: [...document.querySelectorAll('.sheet .subs-body .opt .sub')].map((e) => e.textContent),
    wide: document.querySelector('.sheet').scrollWidth <= document.querySelector('.sheet').clientWidth,
  }))
  ok(sheet.titles.join('|') === 'npm run dev|Watch the checkout logs for 500s|Find every caller of the old checkout API|Payment step|Cart totals|Copy for the empty cart' && sheet.groups === 3,
    `${tag}: the sheet lists the tasks (longest running first), the workers (the one waiting first), then the finished one, each in its group (${sheet.titles.join(', ')})`)
  const words = pill.pt
    ? { head: 'Em execução', groups: 'Em segundo plano|Workers|Terminados há pouco', cmd: 'Comando em segundo plano · trabalhando · ', mon: 'Monitor em segundo plano · monitorando · ', agent: 'Agente em segundo plano · trabalhando · ' }
    : { head: 'Running', groups: 'In the background|Workers|Done recently', cmd: 'Background command · working · ', mon: 'Background monitor · monitoring · ', agent: 'Background agent · working · ' }
  ok(sheet.head === words.head && sheet.eyebrows.join('|') === words.groups, `${tag}: the sheet is "${sheet.head}" with its groups (${sheet.eyebrows.join(', ')})`)
  ok(sheet.subs[0].startsWith(words.cmd) && sheet.subs[1].startsWith(words.mon) && sheet.subs[2].startsWith(words.agent) && /\d+m/.test(sheet.subs[0]) && sheet.icons === 3,
    `${tag}: each task says its kind, its state and its time running, with its kind's icon (${sheet.subs.slice(0, 3).join(' | ')})`)
  ok(sheet.subs[4].includes('Local') && /\d+m/.test(sheet.subs[4]) && sheet.subs[3].includes('Build server'), `${tag}: each worker says its state, machine and time running (${sheet.subs[4]})`)
  ok(sheet.taps.length === 1 && sheet.taps[0].endsWith('c-cart') && sheet.wide, `${tag}: only a worker whose chat the phone can open is a link; no sideways scroll`)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-subagents-sheet-${dark ? 'dark' : 'light'}.png` })
  await page.tap('.sheet [data-act="chat-id"]'); await page.waitForTimeout(800)
  ok(await page.evaluate(() => location.hash.endsWith('c-cart') && document.querySelector('#chat .chat-head .title').textContent === 'Cart totals'), `${tag}: a tap opens the worker's chat`)
  ok(await page.evaluate(() => document.querySelector('#chat .subs-pill').hidden), `${tag}: a chat without subagents has no pill`)
  await page.goBack(); await page.waitForTimeout(800)
  ok(await page.evaluate(() => location.hash.endsWith('c-main-new') && !document.querySelector('#chat .subs-pill').hidden), `${tag}: Back returns to the chat that started it, pill and all`)
  await ctx.close()
}
// Workflows and finished work in the Running sheet (the demo's "Checkout copy, shorter variant" runs a workflow; in "Promo
// banner" a workflow and two subagents have finished): the pill's words, a workflow opening into its phases and a phase into
// its agents, and the red failures gone with the person's next message (sent in the last round, as it stays sent).
for (const [width, dark] of [[390, false], [390, true], [320, false]]) {
  const { ctx, page } = await open(browser, { width, dark }), tag = `workflows ${width}px ${dark ? 'dark' : 'light'}`
  const shot = async (name) => { if (shots) { await page.waitForTimeout(400); await page.screenshot({ path: `${shots}/phone-workflow-${name}-${width === 320 ? '320-' : ''}${dark ? 'dark' : 'light'}.png` }) } }
  const pt = await page.evaluate(() => document.documentElement.lang.startsWith('pt'))
  const w = pt ? { live: '1 fluxo de trabalho — trabalhando · Falhas: 1', done: 'Concluído: 7 · Falhas: 1', after: 'Concluído: 5', head: 'Em execução', ended: 'Trabalho terminado', at: 'Fase 2/3 · Review · 3/6 · ', groups: 'Fluxos de trabalho|Terminados há pouco' }
    : { live: '1 workflow — working · 1 failed', done: '7 done · 1 failed', after: '5 done', head: 'Running', ended: 'Finished work', at: 'Phase 2/3 · Review · 3/6 · ', groups: 'Workflows|Done recently' }
  const go = async (end) => {
    const id = await page.evaluate((end) => [...document.querySelectorAll('.card')].find((c) => c.dataset.id.endsWith(end))?.dataset.id, end)
    ok(!!id, `${tag}: the demo's ${end} is on the board`)
    await page.evaluate((id) => { location.hash = `#chat=${encodeURIComponent(id)}` }, id)
    await page.waitForSelector('#chat .subs-pill:not([hidden])', { timeout: 10000 }); await page.waitForTimeout(400)
  }
  const pill = () => page.evaluate(() => { const p = document.querySelector('#chat .subs-pill'), red = p.querySelector('.said + .c-failed'), r = p.getBoundingClientRect(), f = red?.getBoundingClientRect()
    return { text: p.textContent.trim(), label: p.getAttribute('aria-label'), spin: !!p.querySelector('.spin'), red: red?.textContent || '', whole: r.left >= 0 && r.right <= innerWidth && (!f || (f.right <= r.right && red.scrollWidth <= red.clientWidth + 1)) } })
  const sheet = () => page.evaluate(() => { const b = document.querySelector('.sheet'), q = (s) => [...b.querySelectorAll(s)]
    return { head: b.querySelector('h2').textContent, groups: q('.eyebrow').map((e) => e.textContent).join('|'), runs: q('.run').map((e) => [e.querySelector('.label').textContent, e.querySelector('.sub').textContent, e.getAttribute('aria-expanded')]),
      phases: q('.phase:not(.more)').map((e) => [e.querySelector('.label').textContent, e.querySelector('.meta').textContent, e.getAttribute('aria-expanded')].join(' ')),
      agents: q('.agent-row').map((e) => e.textContent), titles: q('.list > .opt .label').map((e) => e.textContent), fits: b.scrollWidth <= b.clientWidth && q('.run, .phase').every((e) => e.scrollWidth <= e.clientWidth), tall: q('button.run, button.phase').every((e) => e.offsetHeight >= 44) } })
  await go('c-checkout-copy')
  let p = await pill()
  ok(p.text === w.live && p.label === w.live && p.spin && p.whole, `${tag}: the pill of a running workflow, its failure in red: "${p.text}"`)
  await page.tap('#chat .subs-pill'); await page.waitForTimeout(500)
  let s = await sheet()
  ok(s.head === w.head && s.groups === w.groups && s.runs.length === 1 && s.runs[0][1].startsWith(w.at) && s.runs[0][2] === 'false' && !s.phases.length,
    `${tag}: the sheet says the workflow's phase and count, closed ("${s.runs[0]?.[1]}"; ${s.groups})`)
  ok(s.titles.includes('Find where the copy lives'), `${tag}: the subagent that finished is listed too`)
  await shot('sheet')
  await page.tap('.sheet .run'); await page.waitForTimeout(200)
  s = await sheet()
  ok(s.phases.length === 3 && s.phases[0] === 'Read the pages 3/3 false' && s.phases[1].startsWith('Review 3/6 · ') && s.phases[1].endsWith('true') && s.phases[2].startsWith('Write the report ') && s.agents.length === 5,
    `${tag}: it opens into its phases, the one at work open by itself (${s.phases.join(' | ')})`)
  const [bad, busy] = s.agents
  ok(bad.includes('Prices and currencies') && bad.includes('529 Overloaded') && busy.includes('Read: src/checkout/errors.ts') && busy.includes('Sonnet 5.5') && busy.includes('27.3k tokens') && /2m \d+s/.test(busy),
    `${tag}: the failed agent first with its error, then the one at work with its tool, model, tokens and time (${busy})`)
  ok(s.fits && s.tall, `${tag}: nothing wider than the sheet, every row to open is 44px`)
  await page.evaluate(() => { const b = document.querySelector('.sheet'); b.scrollTop = 0 })
  const c = await corner(page)
  ok(c.full && c.alpha === 255, `${tag}: at its full height with a spinner in it, the dimmed chat shows behind the sheet's round corner (alpha ${c.alpha})`)
  await shot('phase')
  await page.tap('.sheet .phase.more'); await page.tap('.sheet .phase >> nth=0'); await page.waitForTimeout(200)
  s = await sheet()
  ok(s.agents.length === 9 && s.agents[0].includes('Cart page') && s.agents[0].includes('18.6k tokens · 48s'), `${tag}: Show more has the phase's sixth agent, and a tap opens a finished phase into its agents`)
  await page.tap('.sheet .run'); await page.waitForTimeout(200)
  ok(!(await sheet()).phases.length, `${tag}: another tap closes the workflow`)
  await page.goBack(); await page.waitForTimeout(400)
  await page.goto(base, { waitUntil: 'networkidle' }); await page.waitForSelector('#items > *', { timeout: 15000 })
  await go('c-promo')
  p = await pill()
  ok(p.text === w.done && p.label === w.done && !p.spin && p.red && p.whole, `${tag}: nothing runs, the pill counts what is done, the failure in red: "${p.text}"`)
  await shot('done')
  if (width !== 320) { await ctx.close(); continue }
  await page.fill('#chat-text', 'Thanks, take the receipt page again'); await page.click('#chat [data-c="send"]')
  await page.waitForFunction((x) => document.querySelector('#chat .subs-pill').textContent.trim() === x, w.after, { timeout: 8000 }).catch(() => {})
  p = await pill()
  ok(p.text === w.after && !p.red, `${tag}: the next message clears the red and the subagents, not the workflow: "${p.text}"`)
  await page.tap('#chat .subs-pill'); await page.waitForTimeout(500)
  s = await sheet()
  ok(s.head === w.ended && s.runs.length === 1 && /5\/6 · 9m \d+s · /.test(s.runs[0][1]) && s.fits, `${tag}: the finished workflow stays reachable (${s.head}: ${s.runs[0]?.[1]})`)
  await ctx.close()
}
/** A one-finger swipe from `a` to `b` (touch events, as a phone's). */
async function touchSwipe(page, a, b, steps = 8) {
  const cdp = await page.context().newCDPSession(page)
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x: a.x, y: a.y }] })
  for (let i = 1; i <= steps; i++) {
    await cdp.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x: a.x + (b.x - a.x) * i / steps, y: a.y + (b.y - a.y) * i / steps }] })
    await page.waitForTimeout(16)
  }
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] })
  await cdp.detach()
}
// The chat (chat.js): a card opens it; nothing overflows sideways (tables scroll in their own box); Back closes a sheet
// first, then leaves the chat for the board at the scroll it had.
async function openChat(page) {
  await page.evaluate(() => { document.querySelector('[data-act="view"][data-view="list"]')?.click() })
  await page.waitForTimeout(400)
  const id = await page.evaluate(() => [...document.querySelectorAll('.card')].find((c) => c._item?.chat)?.dataset.id)
  await page.evaluate((id) => [...document.querySelectorAll('.card')].find((c) => c.dataset.id === id).querySelector('.title').click(), id)
  await page.waitForSelector('#chat .row.r-reply', { timeout: 10000 })
  await page.waitForTimeout(500)
  return id
}
for (const dark of [false, true]) for (const width of [360, 390]) {
  const { ctx, page } = await open(browser, { width, dark })
  const id = await openChat(page)
  ok(await page.evaluate(() => location.hash.startsWith('#chat=')), `chat ${width}px ${dark ? 'dark' : 'light'}: a card's tap opens #chat=<card id>`)
  const o = await page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'); return { sw: s.scrollWidth, cw: s.clientWidth, doc: document.documentElement.scrollWidth <= document.documentElement.clientWidth } })
  ok(o.sw <= o.cw && o.doc, `chat ${width}px ${dark ? 'dark' : 'light'}: no sideways scroll (${o.sw} <= ${o.cw})`)
  ok(await page.evaluate(() => [...document.querySelectorAll('#chat .table')].every((t) => t.clientWidth <= document.querySelector('#chat .rows').clientWidth)), `chat ${width}px: tables stay inside their box`)
  const tag = `chat ${width}px ${dark ? 'dark' : 'light'}`
  ok(await page.evaluate(() => document.querySelector('#toast').hidden), `${tag}: opening a chat shows no toast`)
  // A finished reply ends with a Copy button (left-aligned with its text, the markdown on the clipboard); a live one has none.
  const cp = await page.evaluate(() => {
    const r = document.querySelector('#chat .row.r-reply'), b = r?.querySelector('[data-c="copy-reply"]')
    const live = !!document.querySelector('#chat .row.r-reply .caret')
    const md = r?.querySelector('.md')
    return { pt: document.documentElement.lang.startsWith('pt'), has: !!b, live, label: b?.getAttribute('aria-label'), svg: !!b?.querySelector('svg'), inside: !!b && b.getBoundingClientRect().left >= md.getBoundingClientRect().left - 12 && b.getBoundingClientRect().left <= md.getBoundingClientRect().left + 2 }
  })
  ok(cp.live || (cp.has && cp.svg && cp.label === (cp.pt ? 'Copiar' : 'Copy')), `${tag}: a finished reply has a Copy button (${cp.label})`)
  ok(!cp.live || !cp.has, `${tag}: a live reply has none`)
  ok(cp.inside, `${tag}: the Copy button lines up with the reply's text`)
  // Under the demo reply's code block and quote: a Copy button each (none in the live reply, none for a nested quote).
  const blk = await page.evaluate(() => {
    const r = document.querySelector('#chat .row.r-reply'), live = !!r?.querySelector('.caret')
    const q = r?.querySelector('.md > blockquote')
    return { live, n: r?.querySelectorAll('[data-c="copy-block"]').length ?? 0, quote: q?.nextElementSibling?.querySelector('[data-c="copy-block"]')?.dataset.src ?? null,
      code: r?.querySelector('.md > pre.code')?.nextElementSibling?.querySelector('[data-c="copy-block"]')?.dataset.src ?? null }
  })
  ok(blk.live || (blk.n === 2 && /^1\. Remove/m.test(blk.quote || '') && !/^>/m.test(blk.quote || '') && /guard let first/.test(blk.code || '')), `${tag}: a quote and a code block each have a Copy button (${blk.n})`)
  // Wrap toggle beside the code block's Copy button: one setting for every code block, kept on the device.
  const wrapState = () => page.evaluate(() => {
    const r = document.querySelector('#chat .row.r-reply'), pre = r?.querySelector('.md > pre.code'), b = pre?.nextElementSibling?.querySelector('[data-c="wrap-code"]')
    return { live: !!r?.querySelector('.caret'), has: !!b, pressed: b?.getAttribute('aria-pressed'), label: b?.getAttribute('aria-label'), drawn: b?.querySelector('svg path')?.getBoundingClientRect().width > 0, scrolls: !!pre && pre.scrollWidth > pre.clientWidth, saved: localStorage.getItem('ab.wrap-code') }
  })
  const w0 = await wrapState()
  if (!w0.live) {
    ok(w0.has && w0.drawn && w0.pressed === 'false' && w0.scrolls, `${tag}: the code block scrolls sideways by default, Wrap is off with its icon drawn (${w0.pressed}, ${w0.scrolls})`)
    await page.click('#chat .row.r-reply .md > pre.code + .blk-acts [data-c="wrap-code"]')
    const w1 = await wrapState()
    ok(w1.pressed === 'true' && !w1.scrolls && w1.saved === '1', `${tag}: Wrap makes the block fit the screen and is saved (${w1.pressed}, scrolls ${w1.scrolls})`)
    await page.click('#chat .row.r-reply .md > pre.code + .blk-acts [data-c="wrap-code"]')
    const w2 = await wrapState()
    ok(w2.pressed === 'false' && w2.scrolls, `${tag}: tapping Wrap again restores sideways scrolling (${w2.pressed}, scrolls ${w2.scrolls})`)
  }
  // The time each message arrived / was sent: beside Copy, and muted at the end of a user bubble; neither is selectable.
  const tm = await page.evaluate(() => {
    const t = (el) => el && { text: el.textContent.trim(), small: parseFloat(getComputedStyle(el).fontSize) < 14, sel: getComputedStyle(el).userSelect }
    const r = document.querySelector('#chat .row.r-reply [data-c="copy-reply"]')?.closest('.reply-acts')
    const b = document.querySelector('#chat .row.r-user .bubble:not(.pending)')
    return { reply: t(r?.querySelector('.time')), beside: !!r && r.querySelector('.time').getBoundingClientRect().left >= r.querySelector('button').getBoundingClientRect().right - 1, user: t(b?.querySelector(':scope > .time')) }
  })
  const timeRe = /\d{1,2}[:.]\d{2}/
  ok(cp.live || (tm.reply && timeRe.test(tm.reply.text) && tm.reply.small && tm.reply.sel === 'none' && tm.beside), `${tag}: a finished reply shows its time next to Copy (${tm.reply?.text})`)
  ok(!tm.user || (timeRe.test(tm.user.text) && tm.user.small && tm.user.sel === 'none'), `${tag}: a sent user bubble shows its time (${tm.user?.text})`)
  if (shots && width === 390) { await page.evaluate(() => document.querySelector('#chat [data-c="copy-reply"]')?.scrollIntoView({ block: 'center' })); await page.waitForTimeout(300); await page.screenshot({ path: `${shots}/phone-chat-copy-${dark ? 'dark' : 'light'}.png` }) }
  // The demo's model has five effort levels, strongest first from the host; the chip and the sheet show them weakest first.
  ok(await page.evaluate(() => document.querySelector('#chat [data-c="model"]')?.textContent.trim() === 'Opus 5.5 · High'), `${tag}: the model chip shows the effort`)
  await page.focus('#chat-text'); await page.waitForTimeout(200)
  await page.click('#chat .chips [data-c="model"]'); await page.waitForTimeout(400)
  const eff = await page.evaluate(() => [...document.querySelectorAll('.sheet [data-act="chat-set"]')].filter((b) => b.dataset.k === 'effort').map((b) => b.textContent.trim()))
  ok(eff.join(',') === 'Low,Medium,High,Extra high,Max', `${tag}: the sheet lists the model's effort levels (${eff.join(', ')})`)
  // The older release waits under More models, and "Opus", another name for Opus 5.5, is not listed.
  ok(await page.evaluate(() => { const b = document.querySelector('.sheet [data-k="ultracode"]'); return b?.getAttribute('aria-checked') === 'false' && b.dataset.v === 'true' }), `${tag}: Ultracode is a switch beside the levels`)
  const models = () => page.evaluate(() => [...document.querySelectorAll('.sheet [data-act="chat-set"]')].filter((b) => b.dataset.k === 'model').map((b) => b.textContent.trim()).join(','))
  const newest = await models()
  if (shots && width === 390) await page.screenshot({ path: `${shots}/phone-chat-effort-${dark ? 'dark' : 'light'}.png` })
  await page.click('.sheet [data-act="chat-more-models"]'); await page.waitForTimeout(100)
  ok(newest === 'Opus 5.5,Sonnet 5.5,Haiku 5.5' && await models() === `${newest},Opus 5`, `${tag}: More models opens the older ones (${newest} + ${await models()})`)
  await page.goBack(); await page.waitForTimeout(400)
  // A skill goes by its title, with the name it is sent by under it.
  await page.click('#chat [data-c="plus"]'); await page.waitForTimeout(300)
  await page.click('.sheet [data-act="chat-commands"]'); await page.waitForTimeout(500)
  const skill = await page.evaluate(() => { const b = document.querySelector('.sheet [data-act="chat-command"][data-name="release-notes"]'); return [b?.querySelector('.label')?.textContent, b?.querySelector('.sub')?.textContent] })
  ok(skill[0] === 'Release notes' && skill[1].includes('/release-notes'), `${tag}: a skill shows its title and its name (${skill.join(' | ')})`)
  await page.goBack(); await page.waitForTimeout(400)
  // A result the screen does not show (Copied) shows under the header, clear of the composer; a swipe up dismisses it.
  await page.click('#chat [data-c="menu"]'); await page.waitForTimeout(300)
  await page.click('.sheet [data-act="copy"]'); await page.waitForTimeout(500)
  const tb = await page.evaluate(() => {
    const r = (s) => document.querySelector(s).getBoundingClientRect()
    return { shown: !document.querySelector('#toast').hidden, top: r('#toast').top, bottom: r('#toast').bottom, head: r('#chat .chat-head').bottom, composer: r('#chat .composer').top, x: r('#toast').x + 20, y: r('#toast').y + 10 }
  })
  ok(tb.shown && tb.top >= tb.head && tb.bottom < tb.composer, `${tag}: the toast sits under the header, clear of the composer (${Math.round(tb.top)} >= ${Math.round(tb.head)})`)
  if (shots && width === 390) await page.screenshot({ path: `${shots}/phone-toast-${dark ? 'dark' : 'light'}.png` })
  const cdp = await page.context().newCDPSession(page)
  const touch = (type, y) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' ? [] : [{ x: tb.x, y }] })
  await touch('touchStart', tb.y)
  for (let i = 1; i <= 8; i++) { await touch('touchMove', tb.y - i * 10); await page.waitForTimeout(30) }
  await touch('touchEnd', 0); await page.waitForTimeout(450)
  ok(await page.evaluate(() => document.querySelector('#toast').hidden), `${tag}: a swipe up dismisses the toast`)
  if (shots && width === 390) {
    await page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'); s.scrollTop = 0 })
    await page.waitForTimeout(300)
    await page.screenshot({ path: `${shots}/phone-chat-${dark ? 'dark' : 'light'}.png` })
    await page.click('#chat [data-c="steps"]'); await page.waitForTimeout(300)
    await page.evaluate(() => document.querySelector('#chat .row.r-steps').scrollIntoView({ block: 'start' }))
    await page.waitForTimeout(300)
    await page.screenshot({ path: `${shots}/phone-chat-steps-${dark ? 'dark' : 'light'}.png` })
    await page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'); s.scrollTop = s.scrollHeight })
    await page.waitForTimeout(300)
    await page.screenshot({ path: `${shots}/phone-chat-prompts-${dark ? 'dark' : 'light'}.png` })
  }
  // Other agents' messages: one row each (mark, one-line title, type and sender, time, chevron), not the person's
  // bubble; a tap opens the whole message as Markdown and another closes it; no text under 12 px.
  const agents = () => page.evaluate(() => [...document.querySelectorAll('#chat .row.r-agent')].map((r) => {
    const t = r.querySelector('.title'), lh = parseFloat(getComputedStyle(t).lineHeight) || 20
    return { title: t.textContent, oneLine: t.getBoundingClientRect().height <= lh * 1.3, type: r.querySelector('.type')?.textContent || '',
      mark: !!r.querySelector('.amark'), time: !!r.querySelector('.time')?.textContent, open: !!r.querySelector('.agent-body .md'),
      small: [...r.querySelectorAll('*')].filter((e) => e.childElementCount === 0 && e.textContent.trim() && parseFloat(getComputedStyle(e).fontSize) < 12).length,
      bubble: !!r.querySelector('.bubble') }
  }))
  let ag = await agents()
  ok(ag.length === 2 && ag.every((a) => a.mark && a.time && a.oneLine && !a.bubble && !a.open && !a.small) && ag[0].title === 'Tests: empty and removed profiles covered' && ag[0].type,
    `${tag}: other agents' messages are closed one-line rows with a mark, a type and the time (${JSON.stringify(ag.map((a) => [a.title, a.type]))})`)
  await page.evaluate(() => document.querySelector('#chat .row.r-agent').scrollIntoView({ block: 'center' }))
  await page.waitForTimeout(200)
  if (shots && width === 390) await page.screenshot({ path: `${shots}/phone-chat-agents-${dark ? 'dark' : 'light'}.png` })
  await page.tap('#chat .row.r-agent [data-c="agent"]'); await page.waitForTimeout(300)
  ag = await agents()
  const wide = await page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'); return s.scrollWidth <= s.clientWidth })
  ok(ag[0].open && !ag[1].open && !ag[0].small && wide && await page.evaluate(() => document.querySelector('#chat .row.r-agent .agent-body li') !== null),
    `${tag}: a tap opens the message in place as Markdown, nothing under 12 px, no sideways scroll`)
  if (shots && width === 390) {
    await page.evaluate(() => document.querySelector('#chat .row.r-agent').scrollIntoView({ block: 'start' }))
    await page.waitForTimeout(200)
    await page.screenshot({ path: `${shots}/phone-chat-agent-open-${dark ? 'dark' : 'light'}.png` })
  }
  await page.tap('#chat .row.r-agent [data-c="agent"]'); await page.waitForTimeout(300)
  ok(!(await agents())[0].open, `${tag}: another tap closes it`)
  // The first message attaches three files: the tokens leave the text and each shows as a chip; the two the computer has
  // are buttons that open like any file link, the gone one stays a plain chip.
  await page.waitForSelector('#chat .bubble button.chip-file', { timeout: 5000 }).catch(() => {})
  const chips = await page.evaluate(() => { const b = document.querySelector('#chat .bubble .sent-files')?.closest('.bubble')
    return b && { text: b.querySelector('.md')?.textContent || '', chips: [...b.querySelectorAll('.chip-file')].map((c) => ({ name: c.textContent.trim(), button: c.tagName === 'BUTTON' })) } })
  ok(chips && !chips.text.includes('@') && !chips.text.includes('agent-session-attachments') && chips.text.endsWith('Screenshot and plan:') &&
    JSON.stringify(chips.chips) === JSON.stringify([{ name: 'Crash screenshot.png', button: true }, { name: 'Profile plan 2026-12-14.md', button: true }, { name: 'crash.log', button: false }, { name: 'WhatsApp Audio 2026-12-15 at 20.09.03.opus', button: false }]),
    `${tag}: attachments are chips under the text, the missing file a plain chip (${JSON.stringify(chips)})`)
  const fit = await page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'), b = document.querySelector('#chat .bubble .sent-files').closest('.bubble')
    return { sw: s.scrollWidth, cw: s.clientWidth, bubble: b.getBoundingClientRect().right <= s.getBoundingClientRect().right + 1 } })
  ok(fit.sw <= fit.cw && fit.bubble, `${tag}: a long attachment name stays inside the bubble (${fit.sw} <= ${fit.cw})`)
  if (shots && width === 390) {
    await page.evaluate(() => document.querySelector('#chat .bubble .sent-files').closest('.bubble').scrollIntoView({ block: 'center' }))
    await page.waitForTimeout(200)
    await page.screenshot({ path: `${shots}/phone-chat-attachments-${dark ? 'dark' : 'light'}.png` })
  }
  await page.tap('#chat .chip-file[data-path$=".png"]')
  await page.waitForFunction(() => document.querySelector('.viewer img')?.complete && document.querySelector('.viewer img').naturalWidth > 0, null, { timeout: 5000 }).catch(() => {})
  ok(await page.evaluate(() => document.querySelector('.viewer.v-image img')?.naturalWidth === 480), `${tag}: an attached image opens in the viewer`)
  await page.goBack(); await page.waitForTimeout(300)
  await page.tap('#chat .chip-file[data-path$=".md"]')
  await page.waitForFunction(() => document.querySelector('.viewer .text .md'), null, { timeout: 5000 }).catch(() => {})
  ok(await page.evaluate(() => !!document.querySelector('.viewer.v-text .text')?.textContent.includes('Guard the first profile')), `${tag}: an attached text file (a Windows path) opens in the reader`)
  await page.goBack(); await page.waitForTimeout(300)
  // Files the reply cites: the ones on the computer are links (the demo's image, video, PDF and text file), the missing
  // one stays text. The image opens full screen and zooms with a double tap; the text file in a scrollable view; the
  // video seeks; a long press offers Download and Copy path. Back closes each, and the chat stays.
  await page.waitForSelector('#chat .flink', { timeout: 5000 }).catch(() => {})
  const links = await page.evaluate(() => [...document.querySelectorAll('#chat .row.r-reply .flink')].map((b) => b.dataset.path))
  ok(links.join(',') === 'docs/screenshots/profiles-empty.png,~/Downloads/profiles-walkthrough.webm,~/Downloads/profiles-report.pdf,notes/profiles-plan.md' &&
    await page.evaluate(() => [...document.querySelectorAll('#chat .row.r-reply code')].some((c) => c.textContent === '/tmp/profiles-crash.log' && !c.closest('.flink'))),
    `${tag}: cited files are links, a missing one stays text (${links.join(', ')})`)
  const wideFiles = await page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'); return s.scrollWidth <= s.clientWidth })
  ok(wideFiles, `${tag}: file links don't widen the chat`)
  if (shots && width === 390) {
    await page.evaluate(() => document.querySelector('#chat .flink').closest('ul').scrollIntoView({ block: 'center' }))
    await page.waitForTimeout(200)
    await page.screenshot({ path: `${shots}/phone-chat-files-${dark ? 'dark' : 'light'}.png` })
  }
  const viewer = () => page.evaluate(() => { const v = document.querySelector('.viewer'); if (!v) return null
    const img = v.querySelector('img'), r = v.getBoundingClientRect()
    return { kind: v.className, w: r.width, vw: innerWidth, img: img?.naturalWidth || 0, zoom: img?.style.transform || '', text: v.querySelector('.text')?.textContent || '',
      video: v.querySelector('video') ? { rs: v.querySelector('video').readyState } : null } })
  await page.tap('#chat .flink[data-path$=".png"]')
  await page.waitForFunction(() => document.querySelector('.viewer img')?.complete && document.querySelector('.viewer img').naturalWidth > 0, null, { timeout: 5000 }).catch(() => {})
  let vw = await viewer()
  ok(vw?.kind.includes('v-image') && vw.img === 480 && vw.w === vw.vw, `${tag}: an image opens full screen (${vw?.img} px wide)`)
  const stage = await page.evaluate(() => { const r = document.querySelector('.viewer .stage').getBoundingClientRect(); return { x: r.x + r.width / 2, y: r.y + r.height / 2 } })
  await page.touchscreen.tap(stage.x, stage.y); await page.waitForTimeout(80); await page.touchscreen.tap(stage.x, stage.y); await page.waitForTimeout(400)
  vw = await viewer()
  ok(/scale\(2\.5\)/.test(vw?.zoom || ''), `${tag}: a double tap zooms the image (${vw?.zoom})`)
  await page.touchscreen.tap(stage.x, stage.y); await page.waitForTimeout(80); await page.touchscreen.tap(stage.x, stage.y); await page.waitForTimeout(400)
  if (shots && width === 390) await page.screenshot({ path: `${shots}/phone-file-image-${dark ? 'dark' : 'light'}.png` })
  await page.tap('.viewer [data-v="more"]'); await page.waitForTimeout(300)
  ok(await page.evaluate(() => !!document.querySelector('.sheet [data-act="chat-file-dl"]') && !!document.querySelector('.sheet [data-act="chat-img-copy"]')), `${tag}: a cited image's ⋯ offers Download and Copy image`)
  await page.goBack(); await page.waitForTimeout(300)
  await page.goBack(); await page.waitForTimeout(300)
  ok(await page.evaluate(() => !document.querySelector('.viewer') && !document.querySelector('#chat').hidden && location.hash.startsWith('#chat=')), `${tag}: Back closes the image and stays in the chat`)
  await page.tap('#chat .flink[data-path$=".md"]')
  await page.waitForFunction(() => document.querySelector('.viewer .text .md'), null, { timeout: 5000 }).catch(() => {})
  vw = await viewer()
  ok(vw?.kind.includes('v-text') && vw.text.includes('Guard the first profile'), `${tag}: a text file opens in the text view, its Markdown drawn`)
  ok(await page.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth), `${tag}: the text view doesn't scroll sideways`)
  if (shots && width === 390) await page.screenshot({ path: `${shots}/phone-file-text-${dark ? 'dark' : 'light'}.png` })
  // ⋯ in the viewer: the file's sheet over it; Back closes the sheet and keeps the viewer, Back again closes the viewer.
  await page.tap('.viewer [data-v="more"]'); await page.waitForTimeout(300)
  ok(await page.evaluate(() => !document.querySelector('#sheet-layer').hidden && !!document.querySelector('.sheet [data-act="chat-file-dl"]') && !!document.querySelector('.sheet [data-act="copy"]')),
    `${tag}: the viewer's ⋯ offers Download and Copy path`)
  await page.goBack(); await page.waitForTimeout(300)
  ok(await page.evaluate(() => document.querySelector('#sheet-layer').hidden && !!document.querySelector('.viewer')), `${tag}: Back closes the sheet and keeps the viewer`)
  await page.goBack(); await page.waitForTimeout(300)
  ok(await page.evaluate(() => !document.querySelector('.viewer') && !document.querySelector('#chat').hidden), `${tag}: Back again closes the viewer`)
  if (width === 390) {
    await page.tap('#chat .flink[data-path$=".webm"]')
    await page.waitForFunction(() => document.querySelector('.viewer video')?.readyState >= 1, null, { timeout: 5000 }).catch(() => {})
    const seek = await page.evaluate(async () => { const v = document.querySelector('.viewer video'); v.muted = true; v.currentTime = 3
      await new Promise((r) => { v.addEventListener('seeked', r, { once: true }); setTimeout(r, 3000) }); return { t: v.currentTime, d: v.duration, err: v.error?.code || 0 } })
    ok(seek.d === 4 && seek.t >= 2.9 && !seek.err, `${tag}: a video plays and seeks (${seek.t.toFixed(1)} of ${seek.d} s)`)
    await page.goBack(); await page.waitForTimeout(300)
  }
  // A PDF downloads from the page itself (a same-origin request, no new tab) with its name.
  {
    const pages = page.context().pages().length
    const [dl] = await Promise.all([page.waitForEvent('download', { timeout: 5000 }).catch(() => null), page.evaluate(() => document.querySelector('#chat .flink[data-path$=".pdf"]').click())])
    ok(dl?.suggestedFilename() === 'profiles-report.pdf' && page.context().pages().length === pages, `${tag}: a PDF downloads with its name, in no new tab (${dl?.suggestedFilename()})`)
    await page.waitForTimeout(200)
  }
  // A long press on a link (Android's context menu): Download and Copy path.
  await page.evaluate(() => document.querySelector('#chat .flink[data-path$=".pdf"]').dispatchEvent(new MouseEvent('contextmenu', { bubbles: true, cancelable: true })))
  await page.waitForTimeout(300)
  ok(await page.evaluate(() => document.querySelector('.sheet h2')?.textContent === 'profiles-report.pdf' && !!document.querySelector('.sheet [data-act="chat-file-dl"]')), `${tag}: a long press offers Download and Copy path`)
  await page.goBack(); await page.waitForTimeout(300)
  // The full-screen editor: the expand button shows once the text passes 3 lines; the editor opens with the same text and
  // caret; Back closes it and keeps the text; Send from it clears the draft.
  const expand = () => page.evaluate(() => { const b = document.querySelector('#chat [data-c="expand"]'); const r = b.getBoundingClientRect(); return { shown: !b.hidden && r.width > 0, w: r.width, h: r.height } })
  await page.fill('#chat-text', 'short'); await page.waitForTimeout(200)
  const fieldBox = () => page.evaluate(() => { const r = (s) => document.querySelector(s).getBoundingClientRect(); const t = r('#chat-text'), b = r('#chat .cfield'); return { w: Math.round(t.width), left: Math.round(t.left - b.left), right: Math.round(b.right - t.right) } })
  const fieldShort = await fieldBox()
  ok(!(await expand()).shown, `${tag}: the expand button is hidden for short text`)
  const longText = Array.from({ length: 12 }, (_, i) => `line ${i + 1} of a long message`).join('\n')
  await page.fill('#chat-text', longText); await page.waitForTimeout(200)
  const eb = await expand()
  ok(eb.shown && eb.w >= 44 && eb.h >= 44, `${tag}: the expand button shows after long text (${eb.w}x${eb.h})`)
  const fieldLong = await fieldBox()
  ok(fieldLong.w === fieldShort.w && fieldLong.left === fieldShort.left && fieldLong.right === fieldShort.right && fieldLong.right <= 8 && fieldLong.left <= 8,
    `${tag}: the field keeps the composer's full width with the expand button (${fieldShort.w} px without, ${fieldLong.w} px with)`)
  ok(await page.evaluate(() => { const b = document.querySelector('#chat [data-c="expand"]').getBoundingClientRect(), t = document.querySelector('#chat-text').getBoundingClientRect(); return b.right <= t.right + 1 && b.top >= t.top - 1 && parseFloat(getComputedStyle(document.querySelector('#chat-text')).paddingRight) >= 44 }), `${tag}: the expand button sits inside the field's top-right corner and the text is padded clear of it`)
  if (shots && width === 390) await page.screenshot({ path: `${shots}/phone-composer-expand-${dark ? 'dark' : 'light'}.png` })
  await page.evaluate(() => document.querySelector('#chat-text').setSelectionRange(10, 25))
  await page.tap('#chat [data-c="expand"]'); await page.waitForTimeout(400)
  const ed = await page.evaluate(() => { const e = document.querySelector('#chat .editor'), t = document.querySelector('#editor-text'), r = e.getBoundingClientRect()
    return { shown: !e.hidden, v: t.value, a: t.selectionStart, b: t.selectionEnd, focus: document.activeElement === t, w: r.width, h: r.height, vw: innerWidth, vh: innerHeight,
      title: !!e.querySelector('.title').textContent, over: document.documentElement.scrollWidth <= document.documentElement.clientWidth } })
  ok(ed.shown && ed.v === longText && ed.a === 10 && ed.b === 25 && ed.focus, `${tag}: the editor opens with the same text and caret, focused`)
  ok(ed.w === ed.vw && ed.title && ed.over, `${tag}: the editor fills the width, shows the chat's title, no sideways scroll`)
  if (shots && width === 390) await page.screenshot({ path: `${shots}/phone-editor-${dark ? 'dark' : 'light'}.png` })
  await page.goBack(); await page.waitForTimeout(400)
  ok(await page.evaluate((txt) => { const t = document.querySelector('#chat-text'); return document.querySelector('#chat .editor').hidden && !document.querySelector('#chat').hidden && t.value === txt && t.selectionStart === 10 && t.selectionEnd === 25 }, longText),
    `${tag}: Back closes the editor, stays in the chat and keeps the text and caret`)
  await page.tap('#chat [data-c="expand"]'); await page.waitForTimeout(300)
  await page.keyboard.press('Escape'); await page.waitForTimeout(300)
  ok(await page.evaluate(() => document.querySelector('#chat .editor').hidden && !document.querySelector('#chat').hidden), `${tag}: Escape closes the editor`)
  if (dark && width === 390) { // the last round: a send adds a message to the demo chat, which the earlier screenshots must not show
    await page.tap('#chat [data-c="expand"]'); await page.waitForTimeout(300)
    await page.fill('#editor-text', `${longText}\nmore`); await page.waitForTimeout(600)
    ok(await page.evaluate((txt) => document.querySelector('#chat-text').value === `${txt}\nmore` && JSON.stringify(JSON.parse(localStorage.getItem('ab.chat-drafts'))).includes('more'), longText), `${tag}: text typed in the editor is the inline text and the draft`)
    await page.tap('#chat .editor [data-c="send"]'); await page.waitForTimeout(800)
    ok(await page.evaluate(() => document.querySelector('#chat .editor').hidden && document.querySelector('#chat-text').value === '' && !localStorage.getItem('ab.chat-drafts')),
      `${tag}: Send from the editor sends, clears the field and the draft, and closes the editor`)
    ok(await page.evaluate(() => !!location.hash && !document.querySelector('#chat').hidden), `${tag}: the editor left no extra history step`)
  }
  // A draft survives leaving the chat: type, go back to the board, reopen, the text is there (caret at the end).
  await page.fill('#chat-text', `draft ${width}`); await page.waitForTimeout(600)
  await page.click('#chat [data-c="back"]'); await page.waitForTimeout(400)
  await openChat(page)
  ok(await page.evaluate((w) => { const ta = document.querySelector('#chat-text'); return ta.value === `draft ${w}` && ta.selectionStart === ta.value.length }, width), `${tag}: the typed text is back after leaving and reopening the chat`)
  await page.fill('#chat-text', '')
  await page.waitForTimeout(600)
  // Back: the sheet, then the chat.
  await page.click('#chat [data-c="menu"]'); await page.waitForTimeout(300)
  await page.goBack(); await page.waitForTimeout(400)
  ok(await page.evaluate(() => document.querySelector('#sheet-layer').hidden && !document.querySelector('#chat').hidden), `chat ${width}px: Back closes the sheet and stays in the chat`)
  await page.goBack(); await page.waitForTimeout(400)
  ok(await page.evaluate(() => !location.hash && document.querySelector('#chat').hidden && !!document.querySelector('.card')), `chat ${width}px: Back again returns to the board`)
  ok(!!id, 'a demo card opens the chat')
  await ctx.close()
}
{ // A sheet closed by a tap takes its history entry with it: Back then leaves the chat at once.
  const { ctx, page } = await open(browser, { width: 390, dark: false })
  await openChat(page)
  await page.click('#chat [data-c="menu"]'); await page.waitForTimeout(300)
  await page.click('#sheet-layer', { position: { x: 10, y: 10 } }); await page.waitForTimeout(400)
  await page.goBack(); await page.waitForTimeout(400)
  ok(await page.evaluate(() => !location.hash && document.querySelector('#chat').hidden), 'a sheet closed by a tap leaves no extra Back step')
  await ctx.close()
}
// Quote: text selected in a message offers a bar above the field (not text in the header or the field); its tap appends
// the text as `> ` lines plus an empty line, caret there, draft saved, the selection gone. Quote lines show muted
// with a rule (a backdrop the same size as the field). Copy all and Clear sit in the grown field's corners: Copy
// copies, Clear needs a second tap within 3 s and keeps the attachments.
for (const dark of [false, true]) {
  const { ctx, page } = await open(browser, { width: 390, dark })
  const tag = `quote ${dark ? 'dark' : 'light'}`, m = dark ? 'dark' : 'light'
  await openChat(page)
  await page.fill('#chat-text', 'What about this?'); await page.waitForTimeout(200)
  const select = (sel) => page.evaluate((sel) => { const e = document.querySelector(sel); e.scrollIntoView({ block: 'center' }); const r = document.createRange(); r.selectNodeContents(e); getSelection().removeAllRanges(); getSelection().addRange(r); return getSelection().toString().trim() }, sel)
  const bar = () => page.evaluate(() => { const b = document.querySelector('#chat .quote-bar'); if (!b) return null; const r = b.getBoundingClientRect(), f = document.querySelector('#chat .cfield').getBoundingClientRect()
    return { text: b.querySelector('.qt').textContent, label: b.querySelector('.pill').textContent, h: r.height, above: r.bottom <= f.top, oneLine: b.querySelector('.qt').getBoundingClientRect().height < 24, sugg: !!document.querySelector('#chat .sugg-row .sugg') } })
  await select('#chat .chat-head .title'); await page.waitForTimeout(200)
  ok(await bar() === null, `${tag}: a selection in the header offers no quote`)
  const picked = await select('#chat .row.r-reply .md p'); await page.waitForTimeout(200)
  const b = await bar()
  ok(!!b && b.text === picked.replace(/\s+/g, ' ') && b.above && b.oneLine && b.h >= 44 && !b.sugg && /^(Quote|Citar)$/.test(b.label),
    `${tag}: a selection in a message shows the quote bar above the field, one line, ${b?.h}px, label "${b?.label}"`)
  if (shots) await page.screenshot({ path: `${shots}/phone-quote-bar-${m}.png` })
  await page.tap('#chat [data-c="quote"]'); await page.waitForTimeout(700)
  const q = await page.evaluate(() => { const t = document.querySelector('#chat-text'), box = t.previousElementSibling, lines = [...box.children]
    return { v: t.value, caret: t.selectionStart, end: t.selectionEnd, focus: document.activeElement === t, bar: !!document.querySelector('#chat .quote-bar'), sel: getSelection().toString(),
      draft: JSON.parse(localStorage.getItem('ab.chat-drafts') || '{}'), marked: t.parentElement.classList.contains('marked'), fill: getComputedStyle(t).webkitTextFillColor,
      same: box.scrollHeight === t.scrollHeight && box.clientWidth === t.clientWidth, quoteColor: getComputedStyle(lines.find((l) => l.className === 'q')).color, plainColor: getComputedStyle(lines[0]).color } })
  ok(q.v === `What about this?\n\n> ${picked}\n\n` && q.caret === q.v.length && q.end === q.v.length && q.focus,
    `${tag}: Quote appends "> …" and an empty line after the text, caret at the end, field focused (${JSON.stringify(q.v.slice(-24))})`)
  ok(!q.bar && !q.sel && Object.values(q.draft).some((d) => d.text === q.v), `${tag}: the bar and the selection are gone, the draft is saved`)
  ok(q.marked && q.fill === 'rgba(0, 0, 0, 0)' && q.same && q.quoteColor !== q.plainColor, `${tag}: the quote line is muted (${q.quoteColor} vs ${q.plainColor}) on a backdrop the field's size`)
  await page.keyboard.type('Why?'); await page.waitForTimeout(200)
  if (shots) await page.screenshot({ path: `${shots}/phone-quote-composer-${m}.png` })
  // Copy all and Clear: in the toolbar under the field, between the model chip and Send, from the first character.
  const tools = () => page.evaluate(() => { const r = (s) => document.querySelector(s).getBoundingClientRect(), shown = (s) => r(s).width > 0
    const c = r('#chat .cfield [data-c="copy-all"]'), x = r('#chat .cfield [data-c="clear"]'), t = r('#chat-text'), s = r('#chat .cfield [data-c="send"]'), m = r('#chat .cfield [data-c="model"]')
    return { copy: shown('#chat .cfield [data-c="copy-all"]'), clear: shown('#chat .cfield [data-c="clear"]'), size: [c.width, c.height, x.width, x.height],
      inToolbar: c.top >= t.bottom - 1 && x.top >= t.bottom - 1 && c.left >= m.right && c.right <= x.left && x.right <= s.left } })
  await page.fill('#chat-text', ''); await page.waitForTimeout(200)
  const t0 = await tools()
  ok(!t0.copy && !t0.clear, `${tag}: Copy all and Clear are hidden while the field is empty`)
  await page.fill('#chat-text', 'short'); await page.waitForTimeout(200)
  const t1 = await tools()
  ok(t1.copy && t1.clear && t1.size.every((n) => n >= 44) && t1.inToolbar, `${tag}: Copy all and Clear show in the toolbar from the first line, 44 px, between the chip and Send`)
  const long = Array.from({ length: 6 }, (_, i) => i % 2 ? `> quoted line ${i}, long enough to wrap onto the next line` : `line ${i}`).join('\n')
  await page.fill('#chat-text', long); await page.waitForTimeout(200)
  await page.tap('#chat .cfield [data-c="copy-all"]'); await page.waitForTimeout(400)
  ok(await page.evaluate(() => navigator.clipboard.readText()) === long && await page.evaluate(() => !document.querySelector('#toast').hidden), `${tag}: Copy all copies the whole text and says so`)
  await page.evaluate(() => { document.querySelector('#toast').hidden = true })
  const clear = () => page.evaluate(() => { const b = document.querySelector('#chat .cfield [data-c="clear"]'); return { armed: b.classList.contains('armed'), label: b.getAttribute('aria-label'), v: document.querySelector('#chat-text').value, color: getComputedStyle(b).color } })
  const c0 = await clear()
  await page.tap('#chat .cfield [data-c="clear"]'); await page.waitForTimeout(200)
  const c1 = await clear()
  ok(c1.armed && c1.v === long && c1.label !== c0.label && c1.color !== c0.color, `${tag}: the first tap on Clear arms it (red, "${c1.label}") and keeps the text`)
  if (shots) await page.screenshot({ path: `${shots}/phone-composer-tools-${m}.png` })
  await page.waitForTimeout(3300)
  ok(!(await clear()).armed && (await clear()).label === c0.label, `${tag}: Clear disarms after 3 s`)
  await page.tap('#chat .cfield [data-c="clear"]'); await page.waitForTimeout(200)
  await page.tap('#chat .cfield [data-c="clear"]'); await page.waitForTimeout(600)
  ok(await page.evaluate(() => document.querySelector('#chat-text').value === '' && !localStorage.getItem('ab.chat-drafts') && document.querySelector('#chat .cfield [data-c="clear"]').hidden),
    `${tag}: a second tap within 3 s clears the field and the draft`)
  // The full-screen editor: quote lines drawn the same way, Copy all and Clear in its top bar.
  await page.fill('#chat-text', long); await page.waitForTimeout(200)
  await page.tap('#chat [data-c="expand"]'); await page.waitForTimeout(400)
  const ed = await page.evaluate(() => { const t = document.querySelector('#editor-text'), box = t.previousElementSibling, r = (s) => document.querySelector(s).getBoundingClientRect()
    return { marked: t.parentElement.classList.contains('marked') && box.scrollHeight === t.scrollHeight && !!box.querySelector('.q'), tools: ['copy-all', 'clear'].every((c) => { const x = r(`#chat .editor [data-c="${c}"]`); return x.width >= 44 && x.height >= 44 }) } })
  ok(ed.marked && ed.tools, `${tag}: the editor shows quote lines and has Copy all and Clear in its top bar`)
  if (shots) await page.screenshot({ path: `${shots}/phone-quote-editor-${m}.png` })
  await page.tap('#chat .editor [data-c="clear"]'); await page.waitForTimeout(150)
  await page.tap('#chat .editor [data-c="clear"]'); await page.waitForTimeout(600)
  ok(await page.evaluate(() => document.querySelector('#editor-text').value === '' && document.querySelector('#chat-text').value === '' && !localStorage.getItem('ab.chat-drafts')), `${tag}: Clear in the editor clears it, the field and the draft`)
  await page.goBack(); await page.waitForTimeout(300)
  await ctx.close()
}
// The composer (as Orca mobile's): collapsed to one row (+, the field, Send) while empty and unfocused; open on focus
// (the field on top at full width, a toolbar under it with +, the model chip, Send); still open with text after the
// focus leaves; the field grows to its max height, then scrolls. A chat with no messages shows a blank slate.
for (const dark of [false, true]) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2, colorScheme: dark ? 'dark' : 'light' })
  const page = await ctx.newPage()
  let empty = false
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    server.onMessage((m) => { let j; try { j = JSON.parse(m) } catch { return ws.send(m) }
      if (empty && j.type === 'chat.frame') { if (j.page) Object.assign(j.page, { items: [], queued: [], hasOlder: false, working: false }); else { j.items = []; delete j.queued } }
      ws.send(JSON.stringify(j)) })
    // Opening a chat marks its workspace read; here it doesn't, so the later checks still find the demo's unread cards.
    ws.onMessage((m) => { if (!String(m).includes('"agent.markRead"')) server.send(m) })
  })
  await page.goto(base, { waitUntil: 'networkidle' })
  await page.waitForSelector('#items > *', { timeout: 15000 })
  const tag = `composer ${dark ? 'dark' : 'light'}`, m = dark ? 'dark' : 'light'
  // The blank slate: a demo chat with nothing in it (its frames emptied on the way to the page).
  empty = true
  await page.evaluate(() => [...document.querySelectorAll('.card')].find((c) => c._item?.chat).querySelector('.title').click())
  await page.waitForTimeout(1200)
  const blank = () => page.evaluate(() => { const e = document.querySelector('#chat .blank'), r = e.getBoundingClientRect(), s = document.querySelector('#chat .chat-scroll').getBoundingClientRect(), mark = e.querySelector('.amark')?.getBoundingClientRect(), bt = e.querySelector('.bt')?.getBoundingClientRect()
    return { shown: !e.hidden && r.height > 0, text: e.querySelector('.bt')?.textContent.trim(), centred: !!mark && Math.abs((mark.top + bt.bottom) / 2 - (s.top + s.bottom) / 2) < 24 && Math.abs(mark.left + mark.width / 2 - (s.left + s.width / 2)) < 2, rows: document.querySelectorAll('#chat .rows > .row').length } })
  let b = await blank()
  ok(b.shown && b.rows === 0 && /^(Start a chat with Claude|Inicie um chat com Claude)$/.test(b.text) && b.centred, `${tag}: an empty chat shows the agent's mark and "${b.text}", centred`)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-blank-${m}.png` })
  await page.setViewportSize({ width: 390, height: 460 }); await page.waitForTimeout(400) // the keyboard takes the bottom
  b = await blank()
  ok(b.shown && b.centred, `${tag}: with the keyboard open the blank slate stays centred above the composer`)
  await page.setViewportSize({ width: 390, height: 800 })
  await page.click('#chat [data-c="back"]'); await page.waitForTimeout(400)
  empty = false
  await page.evaluate(() => new Promise((done) => { const r = indexedDB.deleteDatabase('agent-board'); r.onsuccess = r.onerror = r.onblocked = () => done() }))
  await openChat(page)
  const state = () => page.evaluate(() => { const box = document.querySelector('#chat .cfield'), r = (s) => document.querySelector(s).getBoundingClientRect(), t = r('#chat-text'), b = r('#chat .cfield'), p = r('#chat [data-c="plus"]'), s = r('#chat .cfield [data-c="send"]'), c = r('#chat .cfield [data-c="model"]')
    return { open: box.classList.contains('open'), oneRow: Math.abs(p.top - t.top) < 12 && Math.abs(s.top - t.top) < 12 && t.left > p.right && t.right < s.left, chip: c.width > 0,
      fieldOnTop: t.bottom <= p.top + 1 && t.bottom <= s.top + 1 && t.left - b.left <= 8 && b.right - t.right <= 8, chipRow: Math.abs(c.top + c.height / 2 - (p.top + p.height / 2)) < 4,
      noChipsBelow: !document.querySelector('#chat .composer > .chips'), sizes: [p.width, p.height, s.width, s.height, c.height].every((n) => n >= 44) } })
  let st = await state()
  ok(!st.open && st.oneRow && !st.chip && st.noChipsBelow, `${tag}: empty and unfocused, one row: +, the field, Send; no chips row`)
  if (shots) await page.screenshot({ path: `${shots}/phone-composer-collapsed-${m}.png` })
  await page.focus('#chat-text'); await page.waitForTimeout(300)
  st = await state()
  ok(st.open && st.fieldOnTop && st.chip && st.chipRow && st.sizes, `${tag}: focused, it opens: the field on top at full width, +, the model chip and Send under it, 44 px targets`)
  if (shots) await page.screenshot({ path: `${shots}/phone-composer-open-${m}.png` })
  await page.click('#chat .cfield [data-c="model"]'); await page.waitForTimeout(400)
  const sheet = await page.evaluate(() => [...document.querySelectorAll('.sheet [data-act="chat-set"], .sheet [data-act="chat-plan"]')].map((b) => b.dataset.k || 'plan'))
  ok(sheet.includes('model') && sheet.includes('effort') && sheet.includes('permissionMode') && sheet.includes('plan'), `${tag}: the model chip opens the sheet with model, effort, permissions and Plan first (${[...new Set(sheet)].join(', ')})`)
  await page.goBack(); await page.waitForTimeout(400)
  ok(!(await state()).open, `${tag}: empty and unfocused again, it collapses`)
  const long = Array.from({ length: 30 }, (_, i) => `line ${i + 1} of a long message`).join('\n')
  await page.fill('#chat-text', long); await page.waitForTimeout(300)
  await page.evaluate(() => document.activeElement.blur()); await page.waitForTimeout(400)
  st = await state()
  const f = await page.evaluate(() => { const t = document.querySelector('#chat-text'), cs = getComputedStyle(t); return { h: t.offsetHeight, max: parseFloat(cs.maxHeight), scrolls: t.scrollHeight > t.clientHeight } })
  ok(st.open && st.fieldOnTop, `${tag}: with text, it stays open after the focus leaves`)
  ok(f.h <= f.max && f.h >= f.max - 2 && f.scrolls, `${tag}: a long text grows the field to its max height (${f.h} of ${f.max} px), then it scrolls inside`)
  if (shots) await page.screenshot({ path: `${shots}/phone-composer-grown-${m}.png` })
  await page.fill('#chat-text', ''); await page.evaluate(() => document.activeElement.blur()); await page.waitForTimeout(600)
  await page.setViewportSize({ width: 390, height: 800 })
  await ctx.close()
}
// A stream the host ends: the chat stays on screen with a quiet Reconnecting line while the engine opens it again; when
// the engine gives up, the red banner offers Try again (which opens the chat again).
for (const dark of [false, true]) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2, colorScheme: dark ? 'dark' : 'light' })
  const page = await ctx.newPage()
  let toPage = null
  await page.routeWebSocket(/\/ws$/, (ws) => { const server = ws.connectToServer(); server.onMessage((m) => ws.send(m)); ws.onMessage((m) => server.send(m)); toPage = ws })
  await page.goto(base, { waitUntil: 'networkidle' })
  await page.waitForSelector('#items > *', { timeout: 15000 })
  const key = await openChat(page)
  const tag = `chat stream ${dark ? 'dark' : 'light'}`
  const rows = () => page.evaluate(() => document.querySelectorAll('#chat .rows > .row').length)
  const n = await rows()
  toPage.send(JSON.stringify({ type: 'chat.frame', key, reconnecting: true })); await page.waitForTimeout(300)
  ok(await page.evaluate(() => !!document.querySelector('#chat .chat-error .reconnecting') && !document.querySelector('#chat .banner.error')), `${tag}: an ended stream shows a quiet Reconnecting line, no banner`)
  ok(await rows() === n && n > 0, `${tag}: the chat stays on screen while it reconnects (${n} rows)`)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-reconnecting-${dark ? 'dark' : 'light'}.png` })
  toPage.send(JSON.stringify({ type: 'chat.frame', key, ended: true })); await page.waitForTimeout(300)
  ok(await page.evaluate(() => !!document.querySelector('#chat .banner.error [data-c="retry"]') && !document.querySelector('#chat .reconnecting')), `${tag}: when the tries fail, the banner offers Try again`)
  ok(await rows() === n, `${tag}: the chat stays on screen under the banner`)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-ended-${dark ? 'dark' : 'light'}.png` })
  await page.click('#chat [data-c="retry"]'); await page.waitForTimeout(800)
  ok(await page.evaluate(() => !document.querySelector('#chat .banner.error') && !document.querySelector('#chat .reconnecting')) && await rows() > 0, `${tag}: Try again opens the chat again`)
  await ctx.close()
}
// A turn at work, then settled: its half-written bold reads bold, and the files it changes wait for its end, five shown.
{
  const ctx = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true })
  const page = await ctx.newPage()
  let push
  await page.routeWebSocket(/\/ws$/, (ws) => { const server = ws.connectToServer(); push = (o) => ws.send(JSON.stringify(o)); server.onMessage((m) => ws.send(m)); ws.onMessage((m) => server.send(m)) })
  await page.goto(base, { waitUntil: 'networkidle' })
  await page.waitForSelector('#items > *', { timeout: 15000 })
  const key = await page.evaluate(() => document.querySelector('.card[data-id$="c-price"]').dataset.id)
  await page.evaluate((id) => { location.hash = `#chat=${encodeURIComponent(id)}` }, key); await page.waitForSelector('#chat .row')
  const at = Date.now(), item = (id, idx, o) => ({ id, rev: 1, seq: 9000, idx, at, sub: false, ...o })
  const turn = (state) => item('live-turn', 0, { kind: 'turn', state, startedAt: at, ...(state === 'running' ? {} : { endedAt: at + 5000 }) })
  const edits = Array.from({ length: 7 }, (_, i) => item(`live-e${i}`, i + 1, { kind: 'tool-call', turn: 'live-turn', name: 'Edit', state: 'completed', edits: [{ path: `src/live-${i}.txt`, added: 1, removed: 0, patch: '+x' }] }))
  const reply = (text) => item('live-a', 9, { kind: 'message', role: 'assistant', turn: 'live-turn', text })
  const seen = () => page.evaluate(() => { const r = document.querySelector('#chat [data-row="live-a"]'), f = document.querySelector('#chat [data-row="live-turn:files"]')
    return { bold: r?.querySelector('strong')?.textContent, raw: !!r?.textContent.includes('**'), files: f ? [...f.querySelectorAll('.fname')].length : null } })
  push({ type: 'chat.frame', key, items: [turn('running'), ...edits, reply('It now **keeps the sel')], working: true }); await page.waitForTimeout(500)
  let s = await seen()
  ok(s.bold === 'keeps the sel' && !s.raw && s.files === null, `live turn: half-written bold reads bold, no files card yet (${JSON.stringify(s)})`)
  push({ type: 'chat.frame', key, items: [turn('completed'), reply('It now **keeps the selection**.')], working: false }); await page.waitForTimeout(500)
  s = await seen()
  ok(s.bold === 'keeps the selection' && s.files === 5, `settled turn: the files card shows five of seven (${JSON.stringify(s)})`)
  await page.evaluate(() => document.querySelector('#chat [data-row="live-turn:files"] [data-row$=":all"]').click()); await page.waitForTimeout(200)
  ok((await seen()).files === 7, 'settled turn: Show 2 more lists the rest')
  await ctx.close()
}
// Orca mobile 0.0.89: a hook's line, a chat app's tags, a double tap on a prompt, a CLI too old for a model, a message left on its
// way and a skill named like a mode.
{
  const ctx = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2 })
  const page = await ctx.newPage(), approved = [], options = [], sends = []
  let push, answer = null // `answer`: what a send gets, once the check says so
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer(), reply = (id, o) => ws.send(JSON.stringify({ type: 'reply', id, ...o }))
    push = (o) => ws.send(JSON.stringify(o)); server.onMessage((m) => ws.send(m))
    ws.onMessage((m) => {
      const j = JSON.parse(m)
      if (j.type === 'chat.approve') {
        approved.push(j.itemId); reply(j.id, { ok: true, result: {} })
        return push({ type: 'chat.frame', key: j.key, items: [approval(j.itemId, j.itemId === 'ap1' ? 1 : 2, { resolution: 'resolved', picked: ['allow'], rev: 2 })] })
      }
      if (j.type === 'chat.setOption') { options.push(j); return reply(j.id, { ok: true, result: {} }) }
      if (j.type === 'chat.commands') return reply(j.id, { ok: true, result: [{ name: 'plan', kind: 'skill', description: 'Plans a launch' }] })
      if (j.type === 'chat.send') { sends.push(j); answer = (o) => reply(j.id, o); return }
      server.send(m)
    })
  })
  const at = Date.now(), item = (id, idx, o) => ({ id, rev: 1, seq: 9000, idx, at, sub: false, ...o })
  const approval = (id, idx, o) => item(id, idx, { kind: 'approval', title: 'Allow Bash?', code: `run ${id}\nline\nline`, options: [{ id: 'allow', label: 'Allow', intent: 'allow_once' }], resolution: 'pending', ...o })
  await page.goto(base, { waitUntil: 'networkidle' }); await page.waitForSelector('#items > *', { timeout: 15000 })
  const card = (end) => page.evaluate((end) => document.querySelector(`.card[data-id$="${end}"]`).dataset.id, end), key = await card('c-price'), other = await card('c-promo')
  const go = async (id) => { await page.evaluate((id) => { location.hash = `#chat=${encodeURIComponent(id)}` }, id); await page.waitForSelector('#chat .row'); await page.waitForTimeout(400) }
  const text = (id) => page.evaluate((id) => document.querySelector(`#chat [data-row="${id}"]`)?.textContent.trim().replace(/\s+/g, ' ') ?? null, id)
  await go(key)

  push({ type: 'chat.frame', key, items: [item('hk', 1, { kind: 'status', notice: 'hook', text: 'Run the tests.', replyEnd: true }), item('hl', 2, { kind: 'status', notice: 'hook', text: 'Two checks fail.\nFix the lint error first.' }),
    item('tg', 3, { kind: 'message', role: 'user', text: 'Tell <@U1>', asker: { id: 'U1', name: 'Ana' } })] }); await page.waitForTimeout(300)
  const folded = await text('hl'); await page.click('#chat [data-row="hl"] button'); await page.waitForTimeout(200)
  ok(await text('hk') === 'Hook: Run the tests.' && folded === 'Hook: Two checks fail.' && (await text('hl')).includes('Fix the lint error first.') && (await text('tg')).startsWith('Tell @Ana'), `a hook's words are one line that opens, a chat app's tag is a name (${folded}, ${await text('tg')})`)

  push({ type: 'chat.frame', key, items: [approval('ap1', 5), approval('ap2', 6)] }); await page.waitForTimeout(300)
  await page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'); s.scrollTop = s.scrollHeight }); await page.waitForTimeout(200)
  // The second tap lands where the next prompt's button has come: tapped straight away, then once the person has seen it.
  await page.tap('#chat [data-row="ap1"] [data-c="approve"]'); await page.waitForSelector('#chat [data-row="ap1"] [data-c="approve"]', { state: 'detached' })
  await page.tap('#chat [data-row="ap2"] [data-c="approve"]'); await page.waitForTimeout(600); const quick = approved.join()
  if (approved.length < 2) await page.tap('#chat [data-row="ap2"] [data-c="approve"]')
  await page.waitForTimeout(200)
  ok(quick === 'ap1' && approved.join() === 'ap1,ap2', `a double tap answers one prompt, a later tap the next (${quick} / ${approved.join()})`)

  push({ type: 'chat.frame', key, items: [item('old', 7, { kind: 'status', text: 'host words', cliTooOld: { model: 'Fable 5.2', agent: 'claude', needs: '2.1.290' } })] })
  await page.waitForSelector('#chat [data-row="old"] [data-c="cli"]', { timeout: 5000 }); const needs = await text('old')
  await page.focus('#chat-text'); await page.click('#chat .chips [data-c="model"]'); await page.waitForSelector('.cli [data-act="chat-cli-update"]')
  const offer = await page.evaluate(() => document.querySelector('.cli').textContent), wide = await page.evaluate(() => document.documentElement.scrollWidth > innerWidth)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-cli-update-light.png` })
  await page.click('.cli [data-act="chat-cli-update"]'); await page.waitForSelector('.cli [data-act="chat-cli-update"], .cli .opt', { state: 'detached', timeout: 10000 })
  await page.goBack(); await page.waitForTimeout(400)
  ok(needs.includes('2.1.290') && offer.includes('Fable 5.2') && offer.includes('Claude Code 2.1.290') && !wide && await text('old') !== needs && !await page.$('#chat [data-row="old"] [data-c="cli"]'),
    `a CLI too old for a model: Update in the chat and under the model list, then what to do next (${needs} / ${offer} / ${await text('old')})`)

  await go(other); await page.fill('#chat-text', 'On its way'); await page.click('#chat .cfield [data-c="send"]'); await page.waitForTimeout(200)
  await go(key); await go(other); const again = await page.evaluate(() => document.querySelector('#chat .bubble.pending')?.textContent.trim() ?? null)
  answer({ ok: false, error: { code: 'refused', message: 'No' } }); await page.waitForTimeout(300)
  const back = await page.inputValue('#chat-text')
  ok(again?.startsWith('On its way') && back === 'On its way', `a message on its way shows when its chat is opened again, and comes back when refused (${again} / ${back})`)

  await page.fill('#chat-text', ''); await page.click('#chat [data-c="plus"]'); await page.click('[data-act="chat-commands"]'); await page.click('[data-act="chat-command"][data-name="plan"]')
  await page.waitForTimeout(400); await page.locator('#chat-text').pressSequentially('the launch'); await go(key); await go(other) // the pick is the draft's too
  sends.length = 0; options.length = 0; await page.click('#chat .cfield [data-c="send"]'); await page.waitForTimeout(300)
  const skill = [sends.map((j) => j.text).join(), options.length]; answer({ ok: true, result: {} }); await page.waitForTimeout(200)
  await page.fill('#chat-text', '/plan typed'); await page.click('#chat .cfield [data-c="send"]'); await page.waitForTimeout(300)
  ok(skill[0] === '/plan the launch' && skill[1] === 0 && options.length === 1, `a picked skill named plan is sent, a typed /plan switches the mode (${JSON.stringify(skill)}, ${options.length})`)

  // A flick that leaves the transcript gliding, then a tap on the header's button: Chromium alone sends no click for it.
  await page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'); s.scrollTop = s.scrollHeight; window._taps = 0; document.querySelector('#chat [data-c="menu"]').addEventListener('click', () => window._taps++) })
  const cdp = await ctx.newCDPSession(page), touch = (type, x, y) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' ? [] : [{ x, y }] })
  const where = () => page.evaluate(() => document.querySelector('#chat .chat-scroll').scrollTop), menu = await page.evaluate(() => { const r = document.querySelector('#chat [data-c="menu"]').getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2] })
  await touch('touchStart', 150, 200); for (let y = 240; y < 620; y += 60) { await touch('touchMove', 150, y); await page.waitForTimeout(8) } await touch('touchEnd')
  const from = await where(); await page.waitForTimeout(50); const glides = await where() !== from
  await touch('touchStart', ...menu); await page.waitForTimeout(40); await touch('touchEnd'); await page.waitForTimeout(700)
  ok(glides && await page.evaluate(() => window._taps) === 1, `a tap beside the gliding transcript presses its button, once (${glides}, ${await page.evaluate(() => window._taps)})`)
  await ctx.close()
}
// Orca mobile after 0.0.89: a tap on a button that only just came or changed under the finger, a double tap on Back, the model that
// answers in place of the picked one, and a turn that ends on a failed call.
{
  const ctx = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2 })
  const page = await ctx.newPage(), asked = []
  let push, answering = null
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer(), reply = (id, result) => ws.send(JSON.stringify({ type: 'reply', id, ok: true, result }))
    push = (o) => ws.send(JSON.stringify(o))
    server.onMessage((m) => { const j = JSON.parse(m); if (j.type === 'reply' && j.result?.models && answering) { j.result.answering = answering; return push(j) } ws.send(m) })
    ws.onMessage((m) => {
      const j = JSON.parse(m)
      if (!['chat.approve', 'chat.cancel', 'chat.send', 'chat.queue.send'].includes(j.type)) return server.send(m)
      asked.push(`${j.type}${j.itemId || j.messageId ? ` ${j.itemId || j.messageId}` : ''}`); reply(j.id, {})
      if (j.type === 'chat.send') push({ type: 'chat.frame', key: j.key, items: [], working: true })
    })
  })
  const at = Date.now(), item = (id, idx, o) => ({ id, rev: 1, seq: 9000, idx, at, sub: false, ...o })
  const approval = (id, idx, o) => item(id, idx, { kind: 'approval', title: 'Allow Bash?', code: `run ${id}`, options: [{ id: 'allow', label: 'Allow', intent: 'allow_once' }], resolution: 'pending', ...o })
  await page.goto(base, { waitUntil: 'networkidle' }); await page.waitForSelector('#items > *', { timeout: 15000 })
  const card = (end) => page.evaluate((end) => document.querySelector(`.card[data-id$="${end}"]`).dataset.id, end), key = await card('c-price'), other = await card('c-promo')
  const go = async (id) => { await page.evaluate((id) => { location.hash = `#chat=${encodeURIComponent(id)}` }, id); await page.waitForSelector('#chat .row'); await page.waitForTimeout(600) }
  const frame = (o) => push({ type: 'chat.frame', key, ...o })
  await go(other); await go(key)
  // Nothing of the demo's own waits or runs.
  const own = await page.evaluate(() => [...document.querySelectorAll('#chat .rows > [data-row]')].map((e) => e.dataset.row))
  frame({ items: own.filter((id) => !id.includes(':')).map((id) => approval(id, 0, { rev: 99, resolution: 'cancelled' })), queued: [], working: false }); await page.waitForTimeout(600)

  const allow = (id) => `#chat [data-row="${id}"] [data-c="approve"]`
  frame({ items: [approval('new', 1)] }); await page.waitForSelector(allow('new')); await page.tap(allow('new')); await page.waitForTimeout(600)
  const early = asked.join(); if (!early) await page.tap(allow('new')); await page.waitForTimeout(200)
  ok(early === '' && asked.join() === 'chat.approve new', `a permission that only just came takes no tap, a moment later it does (${early} / ${asked.join()})`)
  frame({ items: [approval('new', 1, { rev: 2, resolution: 'resolved', picked: ['allow'] })] }); await page.waitForTimeout(600)

  asked.length = 0
  await page.fill('#chat-text', 'Go on'); await page.waitForTimeout(600)
  await page.tap('#chat .cfield .send'); await page.waitForSelector('#chat .cfield [data-c="stop"]'); await page.tap('#chat .cfield .send'); await page.waitForTimeout(600)
  const twice = asked.join(); if (twice === 'chat.send') await page.tap('#chat .cfield .send'); await page.waitForTimeout(200)
  ok(twice === 'chat.send' && asked.join() === 'chat.send,chat.cancel', `a double tap on Send doesn't stop the turn it starts, a later tap on Stop does (${twice} / ${asked.join()})`)

  asked.length = 0
  const q = (id) => ({ id, text: `Queued ${id}` })
  frame({ queued: [q('q1'), q('q2')] }); await page.waitForTimeout(600)
  const spot = await page.evaluate(() => { const r = document.querySelector('#chat [data-c="sendqueued"][data-id="q2"]').getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2] })
  await page.touchscreen.tap(...spot); frame({ queued: [q('q1')] }); await page.waitForFunction(() => document.querySelectorAll('#chat .queued .q').length === 1)
  await page.touchscreen.tap(...spot); await page.waitForTimeout(600)
  ok(asked.join() === 'chat.queue.send q2', `a double tap on Send now sends one queued message (${asked.join()})`)

  const said = item('said', 11, { kind: 'message', role: 'assistant', text: 'Running the checks.', turn: 'T9' }), turn = { kind: 'turn', state: 'completed', outcome: 'success', startedAt: at - 9000, endedAt: at }
  answering = 'claude-sonnet-5-6'
  frame({ queued: [], working: false, items: [item('T9', 10, turn), said, item('bad', 12, { kind: 'tool-call', name: 'Bash', summary: 'npm test', state: 'failed', exitCode: 1, output: 'Error: two checks fail', turn: 'T9' })] })
  await page.waitForTimeout(800)
  const fell = await page.evaluate(() => { const e = document.querySelector('#chat [data-row="T9:failed"]'); return e && [e.previousElementSibling.dataset.row, e.textContent.replace(/\s+/g, ' ').trim()].join(' / ') })
  await page.evaluate(() => document.querySelector('#chat [data-row="T9:steps"] .steps-head')?.click()); await page.waitForTimeout(200)
  ok(fell?.startsWith('said / ') && fell.includes('npm test') && fell.includes('two checks fail') && await page.evaluate(() => document.querySelectorAll('#chat [data-c="tool"][data-item="bad"]').length) === 1,
    `a turn that ends on a failed call shows it under its words, and once when its steps are open (${fell})`)

  const chip = await page.evaluate(() => { const b = document.querySelector('#chat .chips [data-c="model"]'); return { text: b.textContent, label: b.getAttribute('aria-label') } })
  await page.focus('#chat-text'); await page.click('#chat .chips [data-c="model"]'); await page.waitForSelector('[data-act="chat-set"]')
  const sheet = await page.evaluate(() => [...document.querySelectorAll('.sheet .note')].some((n) => n.textContent.includes('Sonnet 5.6'))), wide = await page.evaluate(() => document.documentElement.scrollWidth > innerWidth)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-answering-light.png` })
  await page.goBack(); await page.waitForTimeout(400)
  ok(/ → Sonnet 5\.6/.test(chip.text) && chip.label.includes(': Sonnet 5.6') && sheet && !wide, `once a turn ends, the model that answered in the picked one's place is beside it (${JSON.stringify(chip)}, ${sheet})`)

  // The page under this one has its Back in the same place: a double tap leaves one of them.
  const back = await page.evaluate(() => { const r = document.querySelector('#chat [data-c="back"]').getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2] })
  await page.touchscreen.tap(...back); await page.waitForFunction((k) => location.hash.includes(encodeURIComponent(k)), other, { timeout: 3000 }).catch(() => {}); await page.touchscreen.tap(...back); await page.waitForTimeout(600)
  const left = await page.evaluate(() => decodeURIComponent(location.hash)); await page.touchscreen.tap(...back); await page.waitForTimeout(600)
  ok(left.includes(other) && await page.evaluate(() => document.querySelector('#chat').hidden), `a double tap on Back leaves one page, a later tap the next (${left === `#chat=${other}`})`)
  await ctx.close()
}
// Orca mobile 0.0.90: a message written behind a running turn says so, the command a sent message opens with is marked, and a visual in
// Claude's words between its steps is drawn in the opened steps.
for (const dark of [false, true]) {
  const width = dark ? 320 : 390, tag = `0.0.90 ${width}px ${dark ? 'dark' : 'light'}`
  const ctx = await browser.newContext({ viewport: { width, height: 800 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2, colorScheme: dark ? 'dark' : 'light' })
  const page = await ctx.newPage(), sends = []
  let push
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    push = (o) => ws.send(JSON.stringify(o))
    ws.onMessage((m) => { const j = JSON.parse(m); if (j.type !== 'chat.send') return server.send(m); sends.push(j); push({ type: 'reply', id: j.id, ok: true, result: {} }) })
  })
  const at = Date.now(), item = (id, idx, o) => ({ id, rev: 1, seq: 9000, idx, at, sub: false, ...o })
  await page.goto(base, { waitUntil: 'networkidle' }); await page.waitForSelector('#items > *', { timeout: 15000 })
  const key = await page.evaluate(() => document.querySelector('.card[data-id$="c-promo"]').dataset.id)
  await page.evaluate((id) => { location.hash = `#chat=${encodeURIComponent(id)}` }, key); await page.waitForSelector('#chat .row'); await page.waitForTimeout(600)
  const frame = (o) => push({ type: 'chat.frame', key, ...o })
  const send = async (text) => { await page.fill('#chat-text', text); await page.waitForTimeout(500); await page.click('#chat .cfield [data-c="send"]'); await page.waitForTimeout(300) }

  frame({ queued: [], working: false, items: [] }); await page.waitForTimeout(300); await send('First')
  frame({ queued: [], working: true, items: [item('s1', 1, { kind: 'message', role: 'user', text: 'First' })] }); await page.waitForTimeout(300); await send('Second')
  ok(sends.length === 2 && !('behind' in sends[0]) && sends[1].behind === true, `${tag}: only a message written while the agent works says it waits behind the turn (${sends.map((s) => s.behind)})`)

  const words = '::orca-visual{file="shot.png" title="The plan"}'
  const turn = (o) => item('V', 11, { kind: 'turn', startedAt: at - 9000, ...o })
  const steps = [item('ask', 10, { kind: 'message', role: 'user', text: '/review the checkout page' }), item('say', 12, { kind: 'message', role: 'reasoning', narration: true, turn: 'V', text: `Here is the plan.\n\n${words}` }),
    item('run', 13, { kind: 'tool-call', name: 'Bash', summary: 'npm test', state: 'completed', turn: 'V' })]
  const open = () => page.evaluate(() => { const r = document.querySelector('#chat [data-row="V:steps"]'), h = r.querySelector('.steps-head'); if (h.getAttribute('aria-expanded') === 'false') h.click()
    return { raw: r.textContent.includes('::orca'), named: r.textContent.includes('The plan'), frames: r.querySelectorAll('.visual iframe').length } })
  frame({ queued: [], working: true, items: [...steps, item('say2', 14, { kind: 'message', role: 'reasoning', narration: true, turn: 'V', text: 'Now the tests.' }), turn({ state: 'running' })] }); await page.waitForTimeout(400)
  await open(); const live = await open()
  frame({ working: false, items: [item('end', 15, { kind: 'message', role: 'assistant', turn: 'V', text: 'All good.' }), turn({ state: 'completed', outcome: 'success', endedAt: at })] }); await page.waitForTimeout(600)
  const done = await open(), drawn = await page.waitForSelector('#chat [data-row="V:steps"] .visual.ready', { timeout: 10000 }).then(() => true, () => false)
  ok(!live.raw && live.named && live.frames === 0 && !done.raw && done.frames === 1 && drawn, `${tag}: a visual in the steps is named while the turn runs and drawn once it ended (${JSON.stringify(live)}, ${JSON.stringify(done)}, ${drawn})`)
  const chip = await page.evaluate(() => [...document.querySelectorAll('#chat [data-row="ask"] .mention')].map((e) => e.textContent).join()), wide = await page.evaluate(() => document.documentElement.scrollWidth > innerWidth)
  ok(chip === '/review' && !wide, `${tag}: the command a sent message opens with is marked, nothing overflows (${chip}, ${wide})`)
  if (shots) { await page.evaluate(() => document.querySelector('#chat [data-row="ask"]').scrollIntoView()); await page.waitForTimeout(300); await page.screenshot({ path: `${shots}/phone-chat-steps-visual-${dark ? 'dark-320' : 'light'}.png` }) }
  await ctx.close()
}
// The suggested reply fills the field and keeps it selected: the chat's chip, a card's Reply button (prefill) and the
// ghost `↳` in an empty reply field. The demo's chats all work and wait on a prompt (no chip then), so the page sees
// them answered and idle, with a suggestion on the chat's own stream (the host's `promptSuggestion`). The chip comes
// back every time the field is empty again, as Orca's composer.
for (const dark of [false, true]) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2, colorScheme: dark ? 'dark' : 'light' })
  const page = await ctx.newPage()
  const walk = (o, f) => { if (Array.isArray(o)) o.forEach((x) => walk(x, f)); else if (o && typeof o === 'object') { f(o); Object.values(o).forEach((x) => walk(x, f)) } }
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    server.onMessage((m) => { let j; try { j = JSON.parse(m) } catch { return ws.send(m) }
      if (j.type === 'chat.frame' && j.key.endsWith('c-price') && (j.page || j.items)) {
        walk(j, (o) => { if (o.resolution === 'pending') o.resolution = 'answered' })
        if (j.page) j.page.working = false
        if (j.working != null) j.working = false
        j.suggestion = { id: 'demo-sugg', text: 'Ship it, then ↳ check the price' }
      }
      ws.send(JSON.stringify(j)) })
    ws.onMessage((m) => server.send(m))
  })
  await page.goto(base, { waitUntil: 'networkidle' })
  await page.evaluate(() => localStorage.removeItem('ab.chat-drafts'))
  await page.waitForSelector('#items > *', { timeout: 15000 })
  const tag = `suggested reply ${dark ? 'dark' : 'light'}`
  const field = (sel) => page.evaluate((sel) => { const f = document.querySelector(sel); return { v: f.value, sel: f.value.length > 0 && f.selectionStart === 0 && f.selectionEnd === f.value.length, focus: document.activeElement === f } }, sel)
  // 1. The chat's chip
  await page.evaluate(() => document.querySelector('.card[data-id$="c-price"] .title').click())
  await page.waitForSelector('#chat .sugg', { timeout: 10000 })
  await page.tap('#chat .sugg'); await page.waitForTimeout(500)
  let f = await field('#chat-text')
  ok(f.v === 'Ship it, then ↳ check the price' && f.sel && f.focus, `${tag}: the chat's chip fills the field, selected and focused`)
  ok(await page.evaluate(() => !document.querySelector('#chat .sugg') && !document.querySelector('#chat [data-c="send"]').disabled), `${tag}: the chip goes and Send is on`)
  await page.keyboard.type('x'); await page.waitForTimeout(100)
  ok(await page.evaluate(() => document.querySelector('#chat-text').value === 'x'), `${tag}: typing replaces the selected suggestion`)
  await page.keyboard.press('Backspace'); await page.waitForTimeout(200)
  ok(await page.evaluate(() => document.querySelector('#chat .sugg span')?.textContent === 'Ship it, then ↳ check the price'), `${tag}: the field is empty again: the chip is back`)
  await page.tap('#chat .sugg'); await page.waitForTimeout(500)
  f = await field('#chat-text')
  ok(f.v === 'Ship it, then ↳ check the price' && f.sel, `${tag}: the chip fills the field a second time`)
  await page.keyboard.press('Backspace'); await page.waitForTimeout(200)
  ok(await page.evaluate(() => !!document.querySelector('#chat .sugg')), `${tag}: and comes back once more after the chat was marked read`)
  // A swipe right takes it too, as Orca's: on the chip, and on the empty field under it; a swipe left doesn't.
  for (const [sel, what] of [['#chat .sugg', 'the chip'], ['#chat-text', 'the empty field']]) {
    await page.evaluate(() => document.activeElement?.blur()); await page.waitForTimeout(300)
    const box = await page.evaluate((sel) => { const r = document.querySelector(sel).getBoundingClientRect(); return { x: r.left + 40, y: r.top + r.height / 2 } }, sel)
    await touchSwipe(page, box, { x: box.x - 60, y: box.y })
    await page.waitForTimeout(400)
    ok(await page.evaluate(() => document.querySelector('#chat-text').value === ''), `${tag}: a swipe left on ${what} leaves the suggestion`)
    await touchSwipe(page, box, { x: box.x + 80, y: box.y })
    await page.waitForTimeout(500)
    f = await field('#chat-text')
    ok(f.v === 'Ship it, then ↳ check the price' && f.sel, `${tag}: a swipe right on ${what} takes the suggestion`)
    await page.keyboard.press('Backspace'); await page.waitForTimeout(300)
  }
  await page.evaluate(() => { document.querySelector('#chat-text').value = ''; localStorage.removeItem('ab.chat-drafts') })
  await page.goBack(); await page.waitForTimeout(500)
  if (dark) { await ctx.close(); continue } // the card's Reply is there only while the demo's chat is unread: one pass
  // 2. The card's Reply button: prefill, all selected.
  const card = '.card[data-id$="b-res-plans"]', own = 'Go with the middle plan and draft the migration steps'
  await page.waitForSelector(`${card} [data-act="reply"]`, { timeout: 10000 })
  await page.tap(`${card} [data-act="reply"]`); await page.waitForTimeout(600)
  f = await field(`${card} .reply textarea`)
  ok(f.v === own && f.sel && f.focus, `${tag}: the card's Reply fills the field, selected and focused`)
  // 3. The ghost in an empty field.
  await page.fill(`${card} .reply textarea`, ''); await page.waitForTimeout(500)
  await page.waitForSelector(`${card} .ghost:not(.hide)`, { timeout: 5000 })
  await page.tap(`${card} .ghost`); await page.waitForTimeout(600)
  f = await field(`${card} .reply textarea`)
  ok(f.v === own && f.sel, `${tag}: the ghost fills the empty field, selected`)
  await ctx.close()
}
// What the phone keeps (saved.js): the last board shows at once with "Updating…" while the engine answers, and with
// "Offline · saved …" when the engine is stopped; a chat opened before reads offline, and Send says it needs a
// connection; Settings › Clear saved data removes the board, the chats and the drafts.
for (const dark of [false, true]) {
  engineDown = false
  const ctx = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2, colorScheme: dark ? 'dark' : 'light' })
  const page = await ctx.newPage()
  const tag = `saved ${dark ? 'dark' : 'light'}`
  // Holds the engine's messages back while `hold` is on (an engine that is slow to answer).
  let hold = false, held = [], toPage = null
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    toPage = ws
    server.onMessage((m) => { if (hold) held.push(m); else ws.send(m) })
    ws.onMessage((m) => server.send(m))
  })
  // Whether the loading screen ever showed since the page loaded.
  await page.addInitScript(() => {
    new MutationObserver(() => { if (document.querySelector('#empty .spin')) window.sawLoading = true }).observe(document, { childList: true, subtree: true })
  })
  await page.goto(base, { waitUntil: 'networkidle' })
  await page.waitForSelector('#items > *', { timeout: 15000 })
  await page.evaluate(() => navigator.serviceWorker.ready)
  // A second load goes through the service worker, which keeps the strings for the offline start.
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#items > *', { timeout: 15000 })
  const key = await openChat(page)
  const chatRows = await page.evaluate(() => document.querySelectorAll('#chat .rows > .row').length)
  await page.fill('#chat-text', 'kept as a draft'); await page.waitForTimeout(600)
  await page.click('#chat [data-c="back"]'); await page.waitForTimeout(800)
  const cards = await page.evaluate(() => document.querySelectorAll('#items .card').length)

  // The engine is slow: the saved board shows at once with Updating…, then the live board replaces it.
  hold = true; held = []
  await page.reload({ waitUntil: 'domcontentloaded' })
  await page.waitForSelector('#items .card', { timeout: 10000 }); await page.waitForTimeout(400)
  let st = await page.evaluate(() => ({ s: document.querySelector('#status [data-saved]')?.dataset.saved, text: document.querySelector('#status')?.textContent.trim(), n: document.querySelectorAll('#items .card').length }))
  ok(st.s === 'updating' && st.n === cards, `${tag}: the saved board shows at once with "${st.text}" (${st.n} of ${cards} cards)`)
  if (shots) await page.screenshot({ path: `${shots}/phone-board-updating-${dark ? 'dark' : 'light'}.png` })
  hold = false; for (const m of held.splice(0)) toPage.send(m)
  await page.waitForFunction(() => !document.querySelector('#status [data-saved]'), null, { timeout: 10000 })
  st = await page.evaluate(() => ({ loading: !!window.sawLoading, n: document.querySelectorAll('#items .card').length }))
  ok(!st.loading && st.n === cards, `${tag}: the live board replaces it, no loading screen or empty board in between`)

  // The engine is stopped: the shell comes from the service worker, the saved board says Offline.
  engineDown = true
  await page.reload({ waitUntil: 'domcontentloaded' })
  await page.waitForSelector('#items .card', { timeout: 10000 })
  await page.waitForSelector('#status [data-saved="offline"]', { timeout: 10000 }).catch(() => {})
  st = await page.evaluate(() => ({ text: document.querySelector('#status [data-saved="offline"]')?.textContent.trim() || '', n: document.querySelectorAll('#items .card').length }))
  ok(/^Offline · (saved|salvo) /.test(st.text) && st.n === cards, `${tag}: engine stopped, the saved board shows with "${st.text}" (${st.n} cards)`)
  if (shots) await page.screenshot({ path: `${shots}/phone-board-offline-${dark ? 'dark' : 'light'}.png` })
  await page.evaluate((id) => [...document.querySelectorAll('.card')].find((c) => c.dataset.id === id).querySelector('.title').click(), key)
  await page.waitForSelector('#chat .rows > .row', { timeout: 10000 }); await page.waitForTimeout(300)
  const offChat = await page.evaluate(() => ({ n: document.querySelectorAll('#chat .rows > .row').length, line: document.querySelector('#chat [data-saved="offline"]')?.textContent.trim() || '',
    draft: document.querySelector('#chat-text').value, broken: [...document.querySelectorAll('#chat img')].filter((i) => i.complete && !i.naturalWidth).length,
    frames: document.querySelectorAll('#chat iframe').length, over: document.documentElement.scrollWidth <= document.documentElement.clientWidth }))
  ok(offChat.n > 0 && offChat.n === chatRows && /^Offline/.test(offChat.line), `${tag}: engine stopped, the saved chat reads (${offChat.n} of ${chatRows} rows, "${offChat.line}")`)
  ok(!offChat.broken && !offChat.frames && offChat.over, `${tag}: no broken image or visual frame offline, no sideways scroll`)
  ok(offChat.draft === 'kept as a draft', `${tag}: the draft is in the composer offline`)
  await page.click('#chat .cfield [data-c="send"]'); await page.waitForTimeout(400)
  const sent = await page.evaluate(() => ({ toast: !document.querySelector('#toast').hidden && document.querySelector('#toast').textContent, text: document.querySelector('#chat-text').value }))
  ok(!!sent.toast && sent.text === 'kept as a draft', `${tag}: Send says it needs a connection ("${sent.toast}") and keeps the text`)
  await page.click('#chat [data-c="back"]'); await page.waitForTimeout(500)
  await page.evaluate(() => { document.querySelector('#toast').hidden = true })

  // Settings › Clear saved data: a confirmation, then nothing saved is left (board, chats, drafts).
  await page.click('[data-act="settings"]'); await page.waitForTimeout(300)
  const rowEl = await page.evaluate(() => { const b = document.querySelector('#settings [data-act="clear-saved"]'); const last = [...document.querySelectorAll('#settings [data-pane="list"] .list')].pop()
    return { danger: b?.classList.contains('danger'), last: !!last?.contains(b), alone: last?.children.length === 1, note: !!last?.nextElementSibling?.classList.contains('note') } })
  ok(rowEl.danger && rowEl.last && rowEl.alone && rowEl.note, `${tag}: Clear saved data is a red row alone in the last group, with a note`)
  await page.evaluate(() => document.querySelector('#settings [data-act="clear-saved"]').scrollIntoView({ block: 'center' }))
  const mediaKept = () => page.evaluate(async (key) => (await keptMedia.ids(key)).size, key)
  const hadMedia = await mediaKept()
  await page.evaluate(() => { localStorage.setItem('ab.chat-later', '{"k":[]}'); localStorage.setItem('ab.baMemory', '{"b":{}}') })
  await page.click('#settings [data-act="clear-saved"]'); await page.waitForTimeout(400)
  ok(await page.evaluate(() => !!document.querySelector('.sheet [data-act="clear-saved-confirm"]')), `${tag}: Clear saved data asks first`)
  if (shots) await page.screenshot({ path: `${shots}/phone-clear-saved-${dark ? 'dark' : 'light'}.png` })
  await page.click('.sheet [data-act="clear-saved-confirm"]'); await page.waitForTimeout(600)
  const left = await page.evaluate(() => new Promise((done) => {
    const r = indexedDB.open('agent-board')
    r.onsuccess = () => {
      const tx = r.result.transaction(['board', 'chats'])
      const a = tx.objectStore('board').count(), b = tx.objectStore('chats').count()
      tx.oncomplete = () => done({ board: a.result, chats: b.result, drafts: localStorage.getItem('ab.chat-drafts'), later: localStorage.getItem('ab.chat-later') ?? localStorage.getItem('ab.baMemory'), toast: !document.querySelector('#toast').hidden })
    }
  }))
  ok(hadMedia > 0 && await mediaKept() === 0, `${tag}: Clear saved data removes the chats' images too (${hadMedia} before)`)
  ok(left.board === 0 && left.chats === 0 && left.drafts === null && left.later === null && left.toast, `${tag}: Clear saved data empties the board, the chats, the drafts and the messages saved for later, and says so (${JSON.stringify(left)})`)
  await ctx.close()
}
engineDown = false

// A chat's images and visuals are kept with it (media-sw.js): with no connection it opens with them, in either theme and as closed
// in as fresh; connected, the last reply's are checked without their bytes, a changed one is swapped, an older reply's are left alone;
// a failed image is tried again; the copies go with the chat, and the least recently seen beyond the cap.
for (const width of [320, 390]) {
  const dark = width === 320, tag = `kept media ${width}px ${dark ? 'dark' : 'light'}`, shot = (page, name) => shots && page.screenshot({ path: `${shots}/phone-chat-${name}-${dark ? 'dark-320' : 'light'}.png` })
  const ctx = await browser.newContext({ viewport: { width, height: 700 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2, colorScheme: dark ? 'dark' : 'light' })
  const page = await ctx.newPage()
  // The demo's finished chat, its reply ending in a visual; `later`: with another turn after it.
  let later = false
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    ws.onMessage((m) => server.send(m))
    server.onMessage((m) => {
      let j; try { j = JSON.parse(m) } catch { return ws.send(m) }
      const items = j.type === 'chat.frame' && (j.page?.items || j.items), a = items && items.find((it) => it.id === 'a1')
      if (a) {
        a.text += '\n\n::orca-visual{file="shot.png" title="The empty state"}'
        if (later) items.push({ ...a, id: 'z-u', seq: 900, kind: 'message', role: 'user', turn: null, text: 'Thanks' }, { ...a, id: 'z-a', seq: 901, turn: 'z-t', text: 'You are welcome.' })
      }
      ws.send(a ? JSON.stringify(j) : m)
    })
  })
  const hash = () => page.evaluate(() => { location.hash = `#chat=${encodeURIComponent(document.querySelector('.card[data-id$="c-promo"]').dataset.id)}` })
  const leave = async () => { await page.evaluate(() => { location.hash = '' }); await page.waitForFunction(() => document.querySelector('#chat')?.hidden) }
  const settle = (what, arg) => page.waitForFunction(what, arg, { timeout: 15000 }).then(() => true, () => false)
  const loaded = () => settle(() => { const i = [...document.querySelectorAll('#chat .r-images img')]; return i.length === 2 && i.every((x) => x.complete && x.naturalWidth) && !!document.querySelector('#chat .visual.ready') })
  const see = (what = '.r-images') => page.evaluate((what) => document.querySelector(`#chat ${what}`).scrollIntoView({ block: 'center' }), what)
  // The answer about the files a reply cites may come after its visual: the row is drawn again, and the visual gets a new frame.
  const inFrame = async (fn, tries = 200) => {
    const f = page.frames().find((f) => f.url().includes('/chat/visual')), r = f && await f.evaluate(fn).then((v) => ({ v }), (e) => { if (!f.isDetached()) throw e })
    if (r) return r.v
    if (!tries) throw new Error('the visual has no frame')
    await page.waitForTimeout(50); return inFrame(fn, tries - 1)
  }
  const look = () => inFrame(async () => { const b = document.body, i = b.querySelector('img'); await i?.decode(); return { width: i?.naturalWidth, origin, bg: getComputedStyle(document.documentElement).backgroundColor, text: b.innerText.trim(),
    csp: await new Promise((done) => { addEventListener('securitypolicyviolation', (e) => done(e.originalPolicy)); new Image().src = 'https://example.com/x.png'; setTimeout(() => done('none'), 2000) }) } })
  const night = 'rgb(10, 10, 10)', day = 'rgb(255, 255, 255)'
  await page.goto(base, { waitUntil: 'networkidle' }); await page.evaluate(() => navigator.serviceWorker.ready)
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('.card[data-id$="c-promo"]')

  // The first time a visual takes a while: it says so, over nothing.
  const waiting = []
  onMedia = (req, res) => req.url.startsWith('/chat/visual') && !!waiting.push(() => http.get({ host: target.hostname, port: target.port, path: req.url, headers: { ...req.headers, 'tailscale-user-login': owner } }, (r) => { res.writeHead(r.statusCode, r.headers); r.pipe(res) }))
  await hash(); await page.waitForSelector('#chat .visual iframe'); await see('.visual'); await settle(() => document.querySelector('#chat .visual .arriving').offsetHeight > 16)
  const wait = await page.evaluate(() => { const a = document.querySelector('#chat .visual .arriving'), f = document.querySelector('#chat .visual iframe'); return { text: a.textContent.trim(), h: a.offsetHeight, over: a.getBoundingClientRect().bottom > f.getBoundingClientRect().top + 1, fits: document.documentElement.scrollWidth <= innerWidth } })
  await shot(page, 'visual-loading')
  ok(/^(Loading|Carregando)…$/.test(wait.text) && wait.h > 16 && !wait.over && wait.fits, `${tag}: a visual on its way says it is loading, above what has come (${JSON.stringify(wait)})`)
  onMedia = null; for (const go of waiting) go()
  ok(await loaded() && await page.evaluate(() => !document.querySelector('#chat .visual .arriving').offsetHeight), `${tag}: once it is all there it says nothing`)
  const id = await page.evaluate(() => decodeURIComponent(location.hash.slice(6)))
  const copies = () => page.evaluate(async (id) => (await keptMedia.ids(id)).size, id), kept = (n) => settle(async ([id, n]) => (await keptMedia.ids(id)).size === n, [id, n])
  await kept(3)
  const fresh = await look()
  await leave()

  engineDown = true
  await page.reload({ waitUntil: 'domcontentloaded' }); await page.waitForSelector('.card[data-id$="c-promo"]'); await hash()
  const there = await loaded(); await see('.visual'); await page.waitForTimeout(300)
  await shot(page, 'offline-media')
  const off = await look()
  ok(there && off.width === 480 && await page.locator('#chat [data-saved="offline"]').count() === 1, `${tag}: with no connection the chat opens with its images and its visual`)
  const locks = (csp) => csp.replace(/nonce-\w+/g, '')
  ok(off.origin === 'null' && locks(off.csp) === locks(fresh.csp) && off.csp.startsWith('sandbox allow-scripts;') && off.bg === (dark ? night : day), `${tag}: the kept visual is as closed in as a fresh one, in the phone's theme (${off.origin}, ${off.bg})`)
  await page.emulateMedia({ colorScheme: dark ? 'light' : 'dark' }); await settle((d) => document.querySelector('#chat .visual.ready iframe')?.src.includes(`dark=${d}`), dark ? 0 : 1); await page.waitForTimeout(300)
  const other = await look()
  ok(other.width === 480 && other.bg === (dark ? day : night), `${tag}: and in the other theme (${other.bg})`)
  await page.emulateMedia({ colorScheme: dark ? 'dark' : 'light' }); await leave()

  // Connected again and nothing changed: three checks, no bytes.
  engineDown = false; mediaSeen.length = 0
  await page.reload({ waitUntil: 'networkidle' }); await hash(); await loaded()
  await settle(() => !document.querySelector('#chat [data-saved]')); for (let i = 0; i < 40 && mediaSeen.length < 3; i++) await page.waitForTimeout(100)
  ok(mediaSeen.map((m) => m.status).join() === '304,304,304', `${tag}: opened again, the last reply is checked without its bytes (${mediaSeen.map((m) => m.status)})`)
  await leave()

  // The agent wrote the first image and the visual again.
  const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEElEQVR4nGP4z8AARAwQCgAf7gP9i18U1AAAAABJRU5ErkJggg==', 'base64'), first = (req) => req.url.includes('profiles-empty')
  onMedia = (req, res) => {
    const image = first(req)
    if (!image && !req.url.startsWith('/chat/visual')) return false
    res.writeHead(200, { 'Content-Type': image ? 'image/png' : 'text/html; charset=utf-8', 'X-Copy': 'second', 'Cache-Control': 'no-store', 'Content-Security-Policy': image ? 'sandbox' : "sandbox allow-scripts; default-src 'none'" }).end(image ? png : '<p>Second version</p>')
    return true
  }
  await hash()
  const swapped = await settle(() => document.querySelector('#chat .r-images img')?.naturalWidth === 2)
  const second = await settle(() => document.querySelector('#chat .visual.ready iframe')?.src.includes('&v=second')) && await inFrame(() => document.body.innerText.trim())
  ok(swapped && second === 'Second version', `${tag}: a changed image and visual are swapped (${swapped}, ${second})`)
  await leave(); await hash(); await loaded(); await page.waitForTimeout(500)
  ok(await page.evaluate(() => document.querySelector('#chat .r-images img').naturalWidth) === 2, `${tag}: and stay so when the chat is opened again`)
  await leave(); onMedia = null
  later = true; mediaSeen.length = 0
  await page.reload({ waitUntil: 'networkidle' }); await hash(); await page.waitForSelector('#chat [data-row="z-a"]'); await loaded(); await page.waitForTimeout(700)
  ok(!mediaSeen.length && await page.evaluate(() => document.querySelector('#chat .r-images img').naturalWidth) === 2, `${tag}: an older reply keeps what it showed, unasked (${mediaSeen.length} requests)`)
  await leave(); later = false

  // A login page in a visual's place runs nothing, not even with the frame's own origin.
  await page.evaluate(() => keptMedia.clear())
  onMedia = (req, res) => req.url.startsWith('/chat/visual') && !!res.writeHead(200, { 'Content-Type': 'text/html' }).end('<p>Sign in</p><script>document.body.append(" ran as " + origin)</script>')
  await hash(); await settle(() => document.querySelector('#chat .visual.ready')); await page.waitForTimeout(300)
  const stranger = await inFrame(() => document.documentElement.outerHTML)
  ok(stranger.includes('Sign in') && !/ ran as (null|http)/.test(stranger) && ![...await page.evaluate(async (id) => [...await keptMedia.ids(id)], id)].some((x) => x.includes('/chat/visual')), `${tag}: a login page in a visual's place runs no script and is not kept`)
  await leave(); await page.evaluate(() => keptMedia.clear())

  // Images that do not come: a login page in one's place (never kept), then the image; one the computer says is not there.
  let login = true
  onMedia = (req, res) => {
    if (req.url.startsWith('/chat/visual')) return false
    if (!first(req)) res.writeHead(404).end()
    else if (login) res.writeHead(200, { 'Content-Type': 'text/html' }).end('<h1>Sign in</h1>')
    else return false
    return true
  }
  const thumb = () => page.evaluate(() => [...document.querySelectorAll('#chat .r-images .thumb')].map((b) => ({ img: b.querySelector('img')?.naturalWidth || 0, again: !!b.querySelector('.img-off.again'), spin: !!b.querySelector('.img-off .spin'), text: b.textContent.trim(), tap: getComputedStyle(b).pointerEvents !== 'none' })))
  await page.clock.install(); await hash(); await page.waitForSelector('#chat .r-images .img-off .spin'); await see()
  login = false; await page.clock.fastForward(2100); await settle(() => document.querySelector('#chat .r-images img')?.naturalWidth === 480)
  let t2 = await thumb()
  ok(t2[0].img === 480 && !t2[1].img && !t2[1].again && !t2[1].spin && !t2[1].tap, `${tag}: a failed image comes back by itself, one that does not exist stays the placeholder (${JSON.stringify(t2)})`)
  await leave(); await page.evaluate(() => keptMedia.clear()); login = true; await page.reload(); await page.waitForSelector('.card[data-id$="c-promo"]')
  await hash(); await page.waitForSelector('#chat .r-images .img-off .spin')
  for (const ms of [2100, 6100, 15100]) { await page.clock.fastForward(ms); await page.waitForTimeout(500) }
  await page.waitForSelector('#chat .r-images .img-off.again'); await see(); t2 = await thumb()
  await shot(page, 'image-failed')
  ok(t2[0].again && t2[0].tap && /^(Try again|Tentar de novo)$/.test(t2[0].text) && await copies() <= 1, `${tag}: after a few tries it asks for a tap, and the login page was not kept (${JSON.stringify(t2[0])}, ${await copies()})`)
  login = false; await page.tap('#chat .r-images .thumb'); await settle(() => document.querySelector('#chat .r-images img')?.naturalWidth === 480)
  ok((await thumb())[0].img === 480 && !await page.locator('.viewer').count(), `${tag}: the tap brings it`)
  await leave(); onMedia = null

  // Its card's chat not opened for 31 days: the text goes, and the copies with it. A copy of long ago goes when there is no room.
  await kept(2)
  const had = await copies()
  await page.evaluate((id) => new Promise((done) => { const r = indexedDB.open('agent-board'); r.onsuccess = () => { const tx = r.result.transaction('chats', 'readwrite'), s = tx.objectStore('chats')
    s.get(id).onsuccess = (e) => s.put({ ...e.target.result, openedAt: Date.now() - 31 * 864e5 }); tx.oncomplete = done } }), id)
  await page.evaluate(() => new Promise((done) => { const r = indexedDB.open('agent-board-media'); r.onsuccess = () => { const tx = r.result.transaction('about', 'readwrite')
    tx.objectStore('about').put({ id: 'old', chat: document.querySelector('.card[data-id$="c-coupons"]').dataset.id, bytes: 199.99e6, seenAt: 1 }); tx.oncomplete = done } }))
  await page.evaluate(() => { location.hash = `#chat=${encodeURIComponent(document.querySelector('.card[data-id$="c-coupons"]').dataset.id)}` })
  await page.waitForSelector('#chat .r-images img'); await see(); await page.waitForTimeout(500); await leave(); await kept(0)
  const rest = await page.evaluate(async () => [...await keptMedia.ids(document.querySelector('.card[data-id$="c-coupons"]').dataset.id)])
  ok(had === 2 && await copies() === 0 && rest.length > 0 && !rest.includes('old'), `${tag}: the copies go with their chat, and the least recently seen beyond the cap (${had} → ${await copies()}, ${rest.length} of the other chat)`)
  await ctx.close()
}

// The floating tabs on a long list: gone after scrolling down, back after scrolling up, and at the end of the list the
// last row is above them, also when the list gets shorter and ends where the reader is.
{
  const { ctx, page } = await open(browser, { width: 390 })
  await page.tap('#tabs [data-tab="tasks"]'); await page.waitForSelector('#tk-body .card')
  await page.mouse.move(195, 500)
  /** Waits for the scroll and the slide to get there; false when they never do. */
  const until = (what, timeout = 5000) => page.waitForFunction((what) => {
    const r = document.querySelector('#tabs').getBoundingClientRect(), left = document.documentElement.scrollHeight - innerHeight - scrollY
    return { gone: r.top >= innerHeight && left > 1, shown: Math.round(r.bottom) === innerHeight - 8, end: left <= 1 }[what]
  }, what, { timeout }).then(() => true, () => false)
  const wheel = (by) => page.mouse.wheel(0, by)
  const first = await until('shown'); await wheel(400)
  const down = await until('gone'); await wheel(-60)
  const up = await until('shown')
  ok(first && down && up, `tabs: on screen at the top, gone reading down, back scrolling up (${[first, down, up]})`)
  let end = false
  for (let i = 0; i < 10 && !end; i++) { await wheel(1500); end = await until('end', 1000) }
  const shown = await until('shown')
  const at = await page.evaluate(() => ({ top: Math.round(document.querySelector('#tabs').getBoundingClientRect().top), last: Math.round([...document.querySelectorAll('#tk-body .card')].pop().getBoundingClientRect().bottom) }))
  ok(end && shown && at.last <= at.top, `tabs: at the end of the list the last row is above them (${at.last} <= ${at.top})`)
  await wheel(-300); await page.waitForTimeout(300); await wheel(100)
  const away = await until('gone')
  await page.evaluate(() => { Object.assign(document.querySelector('#tasks').style, { height: `${scrollY + innerHeight}px`, overflow: 'clip' }) })
  ok(away && await until('end') && await until('shown'), `tabs: back when the list gets shorter and ends where the reader is`)
  await ctx.close()
}

// The line at the bottom, with three tabs and with four: only the open tab's name shows and it moves with the tab, the pill
// staying where it is; beside it the search, whose field takes the line, filters the tab's list and leaves its words on the
// button when it closes. With one tab the search is there alone.
for (const [width, dark, off] of [[320, false, ['inbox']], [360, true, ['inbox']], [390, false, ['inbox']], [390, true, ['inbox']], [320, true, []], [390, false, []], [320, false, ['inbox', 'tasks', 'bots']]]) {
  const ctx = await browser.newContext({ viewport: { width, height: 800 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2, colorScheme: dark ? 'dark' : 'light' }), page = await ctx.newPage()
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer(); ws.onMessage((m) => server.send(m))
    server.onMessage((m) => {
      const j = JSON.parse(m)
      if (off.includes(j.type)) j.on = false
      if (off.includes('bots') && j.bots) j.bots = { groups: [], bots: [] }
      ws.send(JSON.stringify(j))
    })
  })
  await page.goto(base, { waitUntil: 'networkidle' }); await page.waitForSelector('#items .card')
  const n = 4 - off.length, tag = `bar ${width}px ${dark ? 'dark' : 'light'}, ${n} tab${n > 1 ? 's' : ''}`
  const file = `${shots}/phone-bar-${n}-${width}-${dark ? 'dark' : 'light'}`, shot = async (name) => { if (shots) await page.screenshot({ path: `${file}${name}.png` }) }
  const line = () => page.evaluate(() => {
    const box = (s) => { const r = document.querySelector(s).getBoundingClientRect(); return { left: Math.round(r.left), right: Math.round(r.right), top: Math.round(r.top), bottom: Math.round(r.bottom) } }
    return { named: [...document.querySelectorAll('#tabs button:not([hidden])')].filter((b) => { const l = b.querySelector('.tab-label'); return l.checkVisibility({ opacityProperty: true }) && l.getBoundingClientRect().width > 0 && l.scrollWidth <= l.clientWidth }).map((b) => b.dataset.tab).join(),
      pill: box('#tabs'), find: box('#find'), on: document.querySelector('#find').classList.contains('on'), said: document.querySelector('#find').getAttribute('aria-label'),
      names: [...document.querySelectorAll('#tabs button:not([hidden])')].every((b) => b.getAttribute('aria-label') || b.textContent.trim()),
      over: document.documentElement.scrollWidth > document.documentElement.clientWidth, old: document.querySelectorAll('header .search, header [data-act*="search"]').length }
  })
  const rows = { agents: '#items .card', tasks: '#tk-body .card', bots: '#bt-body .brow' }, word = { agents: 'checkout', tasks: 'coupon', bots: 'parcel' }
  const first = await line()
  for (const id of ['agents', 'tasks', 'bots'].filter((id) => !off.includes(id))) {
    if (n > 1) { await page.tap(`#tabs [data-tab="${id}"]`); await page.waitForSelector(rows[id]); await page.waitForTimeout(300) }
    const at = await line()
    ok((n > 1 ? at.named === id && at.names && at.pill.left === first.pill.left && at.pill.right === first.pill.right && at.pill.top === at.find.top && at.pill.right < at.find.left && at.find.bottom - at.find.top === at.pill.bottom - at.pill.top : at.named === '')
      && at.find.right - at.find.left >= 44 && at.find.right <= width && at.find.bottom === 792 && !at.over && !at.old && !at.on,
      `${tag}: ${id}: ${n > 1 ? "only its name shows, the pill did not move, and " : ''}the search is on the line, nothing left at the top (${JSON.stringify(at)})`)
    if (id !== 'bots') await shot(`-${id}`)
    const all = await page.locator(rows[id]).count()
    await page.tap('#find')
    const field = await page.evaluate(() => { const r = document.querySelector('#search').getBoundingClientRect(); return { focused: document.activeElement.id === 'search', bottom: r.bottom <= innerHeight && r.top > innerHeight - 80, wide: r.width, tabs: document.querySelector('#tabs').checkVisibility() } })
    ok(field.focused && field.bottom && field.wide > 180 && !field.tabs, `${tag}: ${id}: a tap opens the field on the line, focused (${JSON.stringify(field)})`)
    // The keyboard makes the window shorter: the field stays above it.
    await page.setViewportSize({ width, height: 460 }); await page.keyboard.type(word[id])
    const fewer = await page.waitForFunction(([sel, all]) => { const n = document.querySelectorAll(sel).length; return n > 0 && n < all }, [rows[id], all], { timeout: 5000 }).then(() => true, () => false)
    ok(fewer && await page.evaluate(() => { const r = document.querySelector('#find-bar').getBoundingClientRect(); return Math.round(r.bottom) === innerHeight - 8 && r.left >= 0 && r.right <= innerWidth }), `${tag}: ${id}: the words filter the list, the field above the keyboard`)
    await shot(`-${id}-open`)
    await page.tap('[data-act="find-close"]'); await page.setViewportSize({ width, height: 800 }); await page.waitForTimeout(400)
    const kept = await line()
    ok(kept.on && kept.said.includes(word[id]) && await page.locator(rows[id]).count() < all, `${tag}: ${id}: closed with words, the button shows them (${kept.said})`)
    await shot(`-${id}-filtered`)
    await page.tap('#find')
    ok(await page.evaluate(() => document.activeElement.id === 'search' && document.activeElement.value) === word[id], `${tag}: ${id}: a tap returns to the words`)
    await page.tap('[data-act="find-clear"]')
    const whole = await page.waitForFunction(([sel, all]) => document.querySelectorAll(sel).length === all, [rows[id], all], { timeout: 5000 }).then(() => true, () => false)
    ok(whole && await page.evaluate(() => document.activeElement.id) === 'search', `${tag}: ${id}: Clear brings the list back and keeps the field`)
    await page.keyboard.press('Enter')
    ok(!(await line()).on && await page.locator('#find').isVisible(), `${tag}: ${id}: the keyboard's Search closes the field, the button at rest`)
  }
  await ctx.close()
}

// The board's filter pills: an icon with its count or value and no name, the name for a screen reader and on a long press, filled
// when on, 44 px to the finger, one row that scrolls sideways when it does not fit.
for (const [width, dark] of [[320, false], [390, true], [390, false]]) {
  const { ctx, page } = await open(browser, { width, dark })
  const tag = `pills ${width}px ${dark ? 'dark' : 'light'}`, sel = (key) => `[data-act="pill"][data-key="${key}"]`
  const read = () => page.evaluate(() => [...document.querySelectorAll('#pills button')].map((b) => ({ key: b.dataset.key, text: b.textContent.trim(), said: b.getAttribute('aria-label'), on: b.getAttribute('aria-pressed') === 'true',
    fill: getComputedStyle(b.firstChild).backgroundColor, h: b.offsetHeight, top: b.offsetTop, drawn: b.firstChild.offsetHeight })))
  const was = await read(), start = was.filter((p) => p.on).map((p) => p.key), want = ['running', 'recent', 'hideChildren']
  const set = async (keys) => { for (const p of await read()) if (p.on !== keys.includes(p.key)) { await page.tap(sel(p.key)); await page.waitForFunction(([s, on]) => document.querySelector(s).getAttribute('aria-pressed') === String(on), [sel(p.key), !p.on]) } }
  ok(was.map((p) => p.key).join() === 'needsMe,running,unread,main,recent,hideChildren,hideBotHomes,hideIdle' && was.every((p, i) => (i < 3 ? /^\d+$/ : p.key === 'recent' ? /^\d+\s?[a-z]+$/ : /^$/).test(p.text) && /[a-z]{3}/i.test(p.said) && p.said.includes(p.text)),
    `${tag}: no names, the counts and the period there, each name read aloud (${was.map((p) => `${p.said}=${p.text}`).join(' | ')})`)
  ok(was.every((p) => p.h >= 44 && p.drawn < 36 && p.top === was[0].top) && await page.locator('#pills .sep').count() === 1, `${tag}: one row, 44 px to the finger, a divider between status and scope`)
  await set(want)
  const now = await read(), fills = (on) => [...new Set(now.filter((p) => p.on === on).map((p) => p.fill))]
  ok(now.filter((p) => p.on).map((p) => p.key).join() === want.join() && fills(true).length === 1 && fills(false).length === 1 && fills(true)[0] !== fills(false)[0], `${tag}: the ones that are on are filled (${fills(true)} / ${fills(false)})`)
  if (shots) { await page.mouse.move(0, 0); await page.screenshot({ path: `${shots}/phone-pills-${width}-${dark ? 'dark' : 'light'}.png` }) }
  await page.locator(sel('hideChildren')).dispatchEvent('contextmenu')
  ok(await page.evaluate(() => { const e = document.querySelector('#toast'); return !e.hidden && e.textContent.startsWith(document.querySelector('[data-key="hideChildren"]').getAttribute('aria-label')) }) && (await read()).find((p) => p.key === 'hideChildren').on, `${tag}: a long press says the name and changes nothing`)
  const o = await overflow(page), row = await page.evaluate(() => { const e = document.querySelector('#pills'); e.scrollLeft = 9999; const last = e.lastElementChild.getBoundingClientRect(); return { fits: e.scrollWidth <= e.clientWidth, seen: last.right <= innerWidth } })
  ok(o.sw <= o.cw && row.seen && (width === 320 || row.fits), `${tag}: on one line at 390 px, sideways to the last one at 320 (${JSON.stringify(row)})`)
  await set(start)
  await ctx.close()
}

// A chat opened at a message while its workers, which the engine reads apart, come before its first page: still there.
{
  const ctx = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true }), page = await ctx.newPage()
  let early = 0
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer(); ws.onMessage((m) => server.send(m))
    server.onMessage((m) => {
      const j = JSON.parse(m)
      if (j.type !== 'chat.frame' || !j.page) return ws.send(m)
      early++; ws.send(JSON.stringify({ type: 'chat.frame', key: j.key, workers: [] })); setTimeout(() => ws.send(m), 300)
    })
  })
  await page.goto(base, { waitUntil: 'networkidle' })
  await page.tap('#tabs [data-tab="inbox"]'); await page.tap('#ib-body [data-act="ib-fold"]')
  await page.locator('#ib-body .irow .ititle:text-is("Checkout redesign")').click()
  await page.waitForSelector('#chat [data-row="a1"]', { timeout: 10000 }); await page.waitForTimeout(500)
  const top = await page.evaluate(() => Math.round(document.querySelector('#chat [data-row="a1"]').getBoundingClientRect().top - document.querySelector('#chat .chat-scroll').getBoundingClientRect().top))
  ok(early > 0 && top >= 0 && top < 40, `inbox: a row's tap opens the chat at its message when the workers come first (${top})`)
  await ctx.close()
}

// The tabs and the Inbox (the demo's rows: every state, an answered and an archived one): no sideways scroll on
// the list (360 and 390 px, light and dark); the tab stays per phone; the badge counts what waits on you; there is no
// detail screen: a row's tap opens the chat at the message and Back returns to the Inbox, a row whose agent is gone opens
// its whole message in place; the chat shows the row's AI card after its last message (the whole summary, Go ahead), and Go ahead
// answers it, so the card goes; ⋯ › Archive moves a row under Archived and back.
for (const dark of [false, true]) for (const width of [360, 390]) {
  const { ctx, page } = await open(browser, { width, dark })
  const tag = `inbox ${width}px ${dark ? 'dark' : 'light'}`
  ok(await page.evaluate(() => { const b = document.querySelector('#tabs'), r = b.getBoundingClientRect(), f = document.querySelector('#find').getBoundingClientRect(); return !!b && Math.round(r.bottom) === innerHeight - 8 && Math.abs(r.left + f.right - innerWidth) <= 1 && b.querySelectorAll('button:not([hidden])').length === 4 }), `${tag}: the tabs and the search float centred above the bottom, four tabs`)
  await page.tap('#tabs [data-tab="inbox"]'); await page.waitForTimeout(500)
  const list = await page.evaluate(() => ({
    shown: getComputedStyle(document.querySelector('#inbox')).display !== 'none' && getComputedStyle(document.querySelector('#board')).display === 'none',
    groups: [...document.querySelectorAll('#ib-body .eyebrow')].map((e) => e.textContent.trim()), rows: document.querySelectorAll('#ib-body .irow').length,
    fold: document.querySelector('#ib-body [data-act="ib-fold"]')?.getAttribute('aria-expanded'),
    waits: document.querySelectorAll('#ib-body .irow.waits').length, badge: document.querySelector('#tabs [data-tab="inbox"] .badge').textContent,
    chips: [...document.querySelectorAll('#ib-chips [data-chip]')].map((c) => c.dataset.chip),
    // One state decides the group: no finished pill under Waiting on you.
    finishedWaiting: [...document.querySelectorAll('#ib-body section:first-child .irow .ipill')].some((p) => /^(finished|terminou)$/.test(p.textContent.trim())),
    over: document.documentElement.scrollWidth <= document.documentElement.clientWidth }))
  ok(list.shown && list.groups.length === 3 && /^(No pending ask|Nada pendente) · \d+$/.test(list.groups[2]) && list.fold === 'false' && list.rows >= 4,
    `${tag}: with the plan the Inbox shows Now, Later and No pending ask, folded with its count (${list.groups.join(' | ')}, ${list.rows} rows)`)
  // A row with a brief: what it is for (dimmed), what it needs (the main line), the effort chip and the plan's reason.
  // (A row archived and back by an earlier round left the plan: it sits unranked on top of Now, with no reason.)
  const briefRow = await page.evaluate(() => { const r = [...document.querySelectorAll('#ib-body .irow')].find((x) => x.querySelector('.ititle').textContent === 'Webhook retries')
    return { about: !!r.querySelector('.iabout'), ask: r.querySelector('.iask')?.textContent, chip: r.querySelector('.ieffort')?.textContent, reason: !!r.querySelector('.ireason .isum-ic'),
      now: r.closest('section').querySelector('.eyebrow').textContent.trim() } })
  ok(briefRow.about && /dashboard/.test(briefRow.ask) && /^(Outside the chat|Fora do chat) · 10 min$/.test(briefRow.chip) && briefRow.reason && /^(Now|Agora)$/.test(briefRow.now),
    `${tag}: a row shows its brief, the effort chip and the plan's reason, in Now (${JSON.stringify(briefRow)})`)
  await page.click('#ib-body [data-act="ib-fold"]'); await page.waitForTimeout(300)
  ok(await page.evaluate(() => { const f = document.querySelector('#ib-body [data-act="ib-fold"]')
    return f.getAttribute('aria-expanded') === 'true' && String(document.querySelectorAll('#ib-body section:last-child .irow').length) === f.textContent.split('·').pop().trim() }),
    `${tag}: No pending ask opens its rows`)
  const waits = await page.evaluate(() => document.querySelectorAll('#ib-body .irow.waits').length)
  ok(waits > 0 && String(waits) === list.badge, `${tag}: the badge counts the rows waiting on you (${list.badge})`)
  ok(!list.finishedWaiting, `${tag}: no finished row under Waiting on you`)
  // (the chat checks above answer the signing-keys decision, so Decisions may be gone by now)
  ok(list.chips.filter((c) => c !== 'decision').join() === 'waiting,unanswered,plan,finished,archived', `${tag}: only the chips with rows (${list.chips.join()})`)
  // An answered row has no old state and no Go ahead; its text stays, dimmed. No row has Reply or Open chat.
  const ans = await page.evaluate(() => [...document.querySelectorAll('#ib-body .irow')].filter((r) => ['Answered', 'Respondido'].includes(r.querySelector('.ipill')?.textContent.trim()))
    .map((r) => ({ go: r.querySelectorAll('[data-act="ib-go"]').length, dim: !!r.querySelector('.imsg.dim') })))
  ok(ans.length > 0 && ans.every((a) => a.go === 0 && a.dim), `${tag}: an answered row shows "Answered", its text dimmed and no Go ahead (${JSON.stringify(ans)})`)
  ok(await page.evaluate(() => !document.querySelector('#ib-body [data-act="ib-reply"], #ib-body [data-act="ib-chat"], #ib-body [data-act="ib-option"]')), `${tag}: rows have no Reply, Open chat or reply buttons`)
  ok(list.over, `${tag}: no sideways scroll`)
  // The tab stays on this phone.
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#ib-body .irow')
  ok(await page.evaluate(() => document.documentElement.classList.contains('tab-inbox')), `${tag}: the open tab stays after a reload`)
  const rowOf = (title) => `#ib-body .irow:has(.ititle:text-is("${title}"))`
  const titled = (title) => page.evaluate((x) => [...document.querySelectorAll('#ib-body .irow')].find((r) => r.querySelector('.ititle').textContent === x).querySelector('.ititle').click(), title)
  // The brief's ask in place of the message; Go ahead on the row a plain yes answers.
  ok(await page.locator(`${rowOf('Draft the onboarding survey')} .iask`).count() === 1 && await page.locator(`${rowOf('Draft the onboarding survey')} .imsg`).count() === 0,
    `${tag}: a row with a brief shows its ask, not the message`)
  ok(await page.locator(`${rowOf('Port the CSV importer')} [data-act="ib-go"]`).count() === 1, `${tag}: the row a plain yes answers offers Go ahead`)
  // A row's tap: the chat at the row's message (no detail screen), Back to the Inbox.
  await titled('Checkout redesign')
  await page.waitForSelector('#chat .row.r-reply', { timeout: 10000 }); await page.waitForTimeout(800)
  const at = await page.evaluate(() => { const sc = document.querySelector('#chat .chat-scroll'), r = document.querySelector('#chat [data-row="a1"]')
    return { hash: location.hash, detail: !!document.querySelector('#ib-detail'), top: Math.round(r.getBoundingClientRect().top - sc.getBoundingClientRect().top), bottom: sc.scrollHeight - sc.scrollTop - sc.clientHeight } })
  ok(at.hash.startsWith('#chat=') && !at.detail && at.top >= 0 && at.top < 40 && at.bottom > 40, `${tag}: a row's tap opens the chat at the row's message (${JSON.stringify(at)})`)
  await page.goBack(); await page.waitForTimeout(500)
  ok(await page.evaluate(() => !location.hash && document.querySelector('#chat').hidden && getComputedStyle(document.querySelector('#inbox')).display !== 'none'), `${tag}: Back from the chat returns to the Inbox`)
  // No detail screen: an old #inbox=<key> link opens nothing over the tab; #inbox (a note whose chat is not on the phone)
  // opens the Inbox tab.
  await page.evaluate(() => { location.hash = '#inbox=' + encodeURIComponent('Local|c-keys') }); await page.waitForTimeout(400)
  ok(await page.evaluate(() => !document.querySelector('#ib-detail') && document.querySelector('#chat').hidden), `${tag}: no detail screen route`)
  await page.goBack(); await page.waitForTimeout(300)
  await page.tap('#tabs [data-tab="agents"]'); await page.waitForTimeout(300)
  await page.evaluate(() => { location.hash = '#inbox' }); await page.waitForTimeout(400)
  ok(await page.evaluate(() => !location.hash && document.documentElement.classList.contains('tab-inbox')), `${tag}: #inbox opens the Inbox tab`)
  // A row whose agent is gone: the whole message in place, and closed again.
  await titled('Move images to the new CDN'); await page.waitForTimeout(300)
  const gone = await page.evaluate(() => { const r = [...document.querySelectorAll('#ib-body .irow')].find((x) => x.querySelector('.ititle').textContent === 'Move images to the new CDN')
    return { hash: location.hash, open: r.getAttribute('aria-expanded'), md: !!r.querySelector('.imd li strong'), over: document.documentElement.scrollWidth <= document.documentElement.clientWidth } })
  ok(!gone.hash && gone.open === 'true' && gone.md && gone.over, `${tag}: a row with no chat opens its whole message in place (${JSON.stringify(gone)})`)
  await titled('Move images to the new CDN'); await page.waitForTimeout(300)
  ok(await page.locator(`${rowOf('Move images to the new CDN')}[aria-expanded="false"] .imsg`).count() === 1, `${tag}: a second tap closes it`)
  // The AI card at the end of the chat: the state pill, the effort, the whole brief, after the last message.
  await titled('Webhook retries')
  await page.waitForSelector('#chat .ib-card:not([hidden]) .ibc', { timeout: 10000 }); await page.waitForTimeout(600)
  const card = await page.evaluate(() => { const c = document.querySelector('#chat .ib-card'), sc = document.querySelector('#chat .chat-scroll'), s = c.querySelector('.ibc-sum')
    const last = document.querySelector('#chat .rows').lastElementChild, f = [...c.querySelectorAll('.ibc-f')]
    return { after: !!c.previousElementSibling?.classList.contains('rows') && c.getBoundingClientRect().top >= last.getBoundingClientRect().bottom - 1,
      action: /^(action|ação)$/.test(c.querySelector('.ipill').textContent.trim()), sum: !s && !!c.querySelector('.ibc-ai .isum-ic') && /10 min/.test(c.querySelector('.ieffort')?.textContent),
      fields: f.map((x) => x.querySelector('.ibc-k').textContent).join('|'),
      whole: f.length === 4 && f.every((x) => x.scrollHeight <= x.clientHeight + 1) && !c.querySelector('.ibc-more, [data-c="card-more"]'), bottom: Math.round(sc.scrollHeight - sc.scrollTop - sc.clientHeight),
      over: sc.scrollWidth <= sc.clientWidth && document.documentElement.scrollWidth <= document.documentElement.clientWidth } })
  ok(card.after && card.action && card.sum && card.whole && /^(About|Sobre)\|(Where it stands|Em que pé está)\|(Needs from you|Precisa de você)\|(Unblocks|Destrava)$/.test(card.fields),
    `${tag}: the chat ends with the row's AI card: action, the effort, the whole brief, no clamp or See more (${JSON.stringify(card)})`)
  ok(card.bottom < 80, `${tag}: the chat stays scrolled to the bottom, card included (${card.bottom})`)
  ok(card.over, `${tag}: the chat with its card has no sideways scroll`)
  await page.goBack(); await page.waitForTimeout(500)
  if (dark && width === 390) { // the last round: Go ahead answers the row, so its card goes
    await titled('Port the CSV importer')
    await page.waitForSelector('#chat .ib-card:not([hidden]) [data-c="go-ahead"]', { timeout: 10000 })
    ok(await page.evaluate(() => !document.querySelector('#chat .ibc').classList.contains('small') && /PR #71/.test(document.querySelector('#chat .ibc').textContent)), `${tag}: the card shows the row's brief with Go ahead`)
    await page.click('#chat [data-c="go-ahead"]')
    await page.waitForSelector('#chat .ib-card[hidden]', { state: 'attached', timeout: 5000 }).catch(() => {})
    ok(await page.evaluate(() => document.querySelector('#chat .ib-card').hidden && [...document.querySelectorAll('#chat .row.r-user, #chat .queued .q')].some((r) => /Go ahead|Pode seguir/.test(r.textContent))),
      `${tag}: Go ahead sends it and the card goes`)
    await page.goBack(); await page.waitForTimeout(500)
    ok(await page.locator(`${rowOf('Port the CSV importer')} [data-act="ib-go"]`).count() === 0, `${tag}: the answered row no longer offers Go ahead`)
  }
  // ⋯ › Archive, then back from Archived.
  const first = await page.evaluate(() => document.querySelector('#ib-body .irow').dataset.row)
  await page.evaluate(() => document.querySelector('#ib-body .irow [data-act="ib-menu"]').click()); await page.waitForTimeout(300)
  await page.click('.sheet [data-act="ib-archive"]'); await page.waitForTimeout(700)
  ok(await page.evaluate((k) => ![...document.querySelectorAll('#ib-body .irow')].some((r) => r.dataset.row === k), first), `${tag}: ⋯ › Archive takes the row out of the groups`)
  await page.click('#ib-chips [data-chip="archived"]'); await page.waitForTimeout(300)
  ok(await page.evaluate((k) => [...document.querySelectorAll('#ib-body .irow')].some((r) => r.dataset.row === k), first), `${tag}: the row is under Archived`)
  await page.evaluate((k) => [...document.querySelectorAll('#ib-body .irow')].find((r) => r.dataset.row === k).querySelector('[data-act="ib-menu"]').click(), first); await page.waitForTimeout(300)
  await page.click('.sheet [data-act="ib-archive"]'); await page.waitForTimeout(700)
  await page.click('#ib-chips [data-chip="archived"]'); await page.waitForTimeout(300)
  ok(await page.evaluate((k) => [...document.querySelectorAll('#ib-body .irow')].some((r) => r.dataset.row === k), first), `${tag}: Unarchive brings it back`)
  if (!dark && width === 390) { // Settings › Inbox: the AI switch (the computer's), today's counts
    await page.goto(`${base}/#settings/inbox`); await page.waitForSelector('#settings [data-act="inbox-ai"]')
    const sw = () => page.evaluate(() => document.querySelector('#settings [data-act="inbox-ai"]').getAttribute('aria-checked'))
    ok(await sw() === 'true' && await page.evaluate(() => /\d/.test(document.querySelector('#settings [data-pane="screen"]').textContent)), `${tag}: Settings › Inbox has the AI switch, on, and today's counts`)
    await page.click('#settings [data-act="inbox-ai"]'); await page.waitForTimeout(600)
    ok(await sw() === 'false', `${tag}: the AI switch turns off`)
    await page.click('#settings [data-act="inbox-ai"]'); await page.waitForTimeout(600)
    // The brief's and the order's models: Haiku 5.5 by default, Sonnet 5.5 picked and back (the computer's setting).
    const picked = () => page.evaluate(() => [...document.querySelectorAll('#settings [data-act="inbox-model"]')].map((b) => `${b.dataset.part}:${b.textContent.trim()}:${b.getAttribute('aria-checked')}`).join(','))
    ok(await picked() === 'brief:Haiku 5.5:true,brief:Sonnet 5.5:false,plan:Haiku 5.5:true,plan:Sonnet 5.5:false' && /20×/.test(await page.evaluate(() => document.querySelector('#settings [data-pane="screen"]').textContent)),
      `${tag}: Settings › Inbox offers the models, Haiku 5.5 picked, and says Sonnet costs about 20× more`)
    await page.click('#settings [data-act="inbox-model"][data-part="plan"][data-model="claude-sonnet-5-5"]'); await page.waitForTimeout(600)
    ok((await picked()).includes('plan:Sonnet 5.5:true') && (await picked()).includes('brief:Haiku 5.5:true'), `${tag}: Order › Sonnet 5.5 is picked`)
    await page.click('#settings [data-act="inbox-model"][data-part="plan"][data-model="claude-haiku-5-5"]'); await page.waitForTimeout(600)
    ok((await picked()).includes('plan:Haiku 5.5:true'), `${tag}: and back to Haiku 5.5`)
    // Today's line opens AI costs: totals, 30 bars, the period chips, a tapped day in the legend; Back returns.
    await page.click('#settings [data-screen="ai-costs"]'); await page.waitForSelector('#settings .cbars')
    ok(await page.evaluate(() => location.hash === '#settings/ai-costs' && document.querySelectorAll('#settings .cday').length === 30 && document.querySelectorAll('#settings .cday.on').length === 1),
      `${tag}: today's line opens AI costs with 30 days of bars`)
    await page.click('#settings [data-act="costs-period"][data-period="lastMonth"]'); await page.waitForTimeout(600)
    ok(await page.evaluate(() => document.querySelector('#settings [data-period="lastMonth"]').getAttribute('aria-pressed') === 'true'), `${tag}: AI costs › Last month`)
    const before = await page.evaluate(() => document.querySelector('#settings .ccap b').textContent)
    await page.click('#settings .cday[data-i="3"]'); await page.waitForTimeout(300)
    ok(await page.evaluate(() => document.querySelector('#settings .cday[data-i="3"]').classList.contains('on')) && before.includes('$'), `${tag}: a tapped day shows its amounts`)
    await page.click('#settings .pane:not([hidden]) [data-act="set-back"]'); await page.waitForTimeout(400)
    ok(await page.evaluate(() => location.hash === '#settings/inbox'), `${tag}: Back from AI costs returns to Settings › Inbox`)
    await page.goto(`${base}/`); await page.waitForSelector('#ib-body .irow')
  }
  await page.tap('#tabs [data-tab="agents"]'); await page.waitForTimeout(300)
  ok(await page.evaluate(() => !!document.querySelector('#items .card') && getComputedStyle(document.querySelector('#board')).display !== 'none'), `${tag}: Agents shows the board again`)
  await ctx.close()
}

// Settings › Inbox off (the computer's switch): its tab, the chat's card and `#inbox` go, on this page and on
// another one that is open, with no reload; the cost history stays; on again, all of it is back.
{
  const { ctx, page } = await open(browser, { width: 390 })
  const second = await open(browser, { width: 360 }), other = second.page
  const onInbox = (p) => p.evaluate(() => getComputedStyle(document.querySelector('#inbox')).display !== 'none')
  const onBoard = (p) => p.evaluate(() => !location.hash && getComputedStyle(document.querySelector('#board')).display !== 'none' && !!document.querySelector('#items .card'))
  // The other page sits on the Inbox tab; a third one in a chat that shows the AI card.
  await other.tap('#tabs [data-tab="inbox"]'); await other.waitForTimeout(400)
  const third = await open(browser, { width: 390 }), chat = third.page
  await chat.tap('#tabs [data-tab="inbox"]'); await chat.waitForTimeout(400)
  await chat.evaluate(() => [...document.querySelectorAll('#ib-body .irow')].find((r) => r.querySelector('.ititle').textContent === 'Webhook retries').querySelector('.ititle').click())
  await chat.waitForSelector('#chat .ib-card:not([hidden]) .ibc', { timeout: 10000 })
  // Tasks off first: its tab goes from the other page at once, with Agents, Bots and Inbox left.
  const tabs = (p) => p.evaluate(() => [...document.querySelectorAll('#tabs button:not([hidden])')].map((b) => b.dataset.tab).join())
  const tasksOn = () => page.evaluate(() => document.querySelector('#settings [data-act="tasks-on"]').getAttribute('aria-checked'))
  const flipTasks = async () => { await page.goto(`${base}/#settings/tasks`); await page.waitForSelector('#settings [data-act="tasks-on"]'); await page.click('#settings [data-act="tasks-on"]'); await page.waitForTimeout(800) }
  ok(await tabs(other) === 'agents,tasks,bots,inbox', 'tasks: the demo has it on, with its tab')
  await flipTasks()
  ok(await tasksOn() === 'false' && !await page.evaluate(() => document.querySelector('#settings [data-act="tasks-model"], #settings [data-act="tasks-history"]')), 'tasks: off, only its switch is offered')
  ok(await tabs(other) === 'agents,bots,inbox' && await onInbox(other), 'tasks off: its tab goes from another page, with no reload')
  await page.goto(`${base}/#settings/inbox`); await page.waitForSelector('#settings [data-act="inbox-ai"]')
  const flip = async () => { await page.click('#settings [data-act="inbox-on"]'); await page.waitForTimeout(800) }
  ok(await page.evaluate(() => document.querySelector('#settings [data-act="inbox-on"]').getAttribute('aria-checked')) === 'true', 'inbox off: the switch is on by default')
  await flip()
  ok(await page.evaluate(() => document.querySelector('#settings [data-act="inbox-on"]').getAttribute('aria-checked') === 'false'
    && !document.querySelector('#settings [data-act="inbox-ai"], #settings [data-act="inbox-model"], #settings [data-act="inbox-branches"]')), 'inbox off: only its switch and the cost history are offered')
  ok(await tabs(other) === 'agents,bots' && !await onInbox(other) && await onBoard(other), 'inbox off: another page on the Inbox tab lands on the board, its tab gone, no reload')
  ok(await chat.evaluate(() => document.querySelector('#chat .ib-card').hidden && !document.querySelector('#chat').hidden), 'inbox off: an open chat stays, without the card')
  await page.click('#settings [data-screen="ai-costs"]'); await page.waitForSelector('#settings .cbars')
  ok(!await page.evaluate(() => document.querySelector('#costs-limit')), 'inbox and tasks off: AI costs shows the history, no monthly limit')
  // Tasks on with the Inbox off: its tab comes back, on the other page too; then off again.
  await flipTasks()
  ok(await tasksOn() === 'true' && await tabs(other) === 'agents,tasks,bots', 'tasks on, inbox off: its tab is back, with no reload')
  await other.tap('#tabs [data-tab="tasks"]'); await other.waitForSelector('#tk-body .card')
  await page.click('#settings [data-screen="ai-costs"]'); await page.waitForSelector('#settings .cbars')
  ok(await page.evaluate(() => !!document.querySelector('#costs-limit')), 'inbox off, Tasks on: AI costs keeps the monthly limit')
  await flipTasks()
  ok(await tabs(other) === 'agents,bots' && await onBoard(other), 'tasks off: another page on the Tasks tab lands on the board')
  await page.goto(`${base}/#settings/inbox`); await page.waitForSelector('#settings [data-act="inbox-on"]')
  if (shots) for (const m of ['light', 'dark']) {
    await page.emulateMedia({ colorScheme: m }); await page.waitForTimeout(400)
    await page.screenshot({ path: `${shots}/phone-inbox-off-settings-${m}.png` })
    await other.emulateMedia({ colorScheme: m }); await other.setViewportSize({ width: 390, height: 800 }); await other.waitForTimeout(400)
    await other.screenshot({ path: `${shots}/phone-inbox-off-${m}.png` })
  }
  await other.evaluate(() => { location.hash = '#inbox' }); await other.waitForTimeout(400)
  ok(!await onInbox(other) && await onBoard(other), 'inbox off: #inbox (an old notification) lands on the board')
  // A phone that never heard of the switch, opened by an old notification; and a reload, which shows no Inbox tab from the start.
  const fresh = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true }), old = await fresh.newPage()
  await old.goto(`${base}/#inbox`); await old.waitForSelector('#items .card'); await old.waitForTimeout(600)
  ok(await tabs(old) === 'agents,bots' && !await onInbox(old) && await onBoard(old), 'inbox off: a phone opened at #inbox lands on the board')
  await fresh.close()
  await other.reload(); await other.waitForSelector('#items .card')
  ok(await tabs(other) === 'agents,bots', 'inbox off: no Inbox tab after a reload')
  await flip()
  ok(await tabs(other) === 'agents,bots,inbox' && await onBoard(other) && await other.evaluate(() => +document.querySelector('#tabs [data-tab="inbox"] .badge').textContent > 0), 'inbox on again: its tab and its badge are back on the other page, still on the board')
  ok(await chat.evaluate(() => !document.querySelector('#chat .ib-card').hidden), 'inbox on again: the chat\'s card is back')
  ok(await page.evaluate(() => document.querySelector('#settings [data-act="inbox-ai"]')?.getAttribute('aria-checked') === 'true'), 'inbox on again: AI analysis has the value it had')
  await other.tap('#tabs [data-tab="inbox"]'); await other.waitForTimeout(400)
  ok(await other.evaluate(() => document.querySelectorAll('#ib-body .irow').length > 3), 'inbox on again: its rows are back')
  await flipTasks()
  for (const c of [ctx, second.ctx, third.ctx]) await c.close()
}

// The Tasks tab and a task's page on the demo ledger, as a person would: Recent first, by state and by project, the filters
// in the three, a fold, the search, no sideways scroll (360 and 390 px, light and dark, also with worst-case tasks); a chat
// that works moving nothing, and a task changed elsewhere moving with the page open; the old ones one at a time; then the corrections, once: a
// state, a step, a merge, "not a task", a rename; a chat opened from a task, at a message on an older page too; Resume's
// draft, which nothing sends; the profile, an empty ledger, a chat that left the board; a long ledger; the saved tasks with
// the engine stopped; and Settings › Tasks › Old chats. It changes the demo's ledger, so it needs a fresh engine.
const openTasks = async (page) => { await page.tap('#tabs [data-tab="tasks"]'); await page.waitForSelector('#tk-body .card, #tk-body .empty') }
const openTask = async (page, id) => { await page.evaluate((id) => { location.hash = `#task=t-demo-${id}` }, id); await page.waitForSelector('#task:not([hidden]) .tk-title'); await page.waitForTimeout(200) }
const sections = (page) => page.evaluate(() => Object.fromEntries([...document.querySelectorAll('#tk-body section')].map((s) => [s.dataset.state ?? s.dataset.project, { n: +s.getAttribute('aria-label').split('· ').pop(), shut: s.querySelector('.ifold')?.getAttribute('aria-expanded') === 'false',
  ids: [...s.querySelectorAll('[data-task]')].map((r) => r.dataset.task.replace('t-demo-', '')) }])))
const fitsAll = (page) => page.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth && [...document.querySelectorAll('#task:not([hidden]) .set-scroll, #old:not([hidden]) .set-scroll, #old:not([hidden]) .tk-answers, .sheet, #settings:not([hidden]) .pane:not([hidden]) .set-scroll')].every((e) => e.scrollWidth <= e.clientWidth))
const rowIds = (page) => page.evaluate(() => [...document.querySelectorAll('#tk-body [data-task]')].map((r) => r.dataset.task.replace('t-demo-', '')))
const taskView = (page, by) => page.tap(`[data-act="tk-by"][data-by="${by}"]`)
/** The state a row shows, in words. */
const rowWord = (page, id) => page.evaluate((id) => [...document.querySelector(`#tk-body [data-task="t-demo-${id}"] .tk-word`).childNodes].pop().textContent.replace("→", "").trim(), id)
/** A demo chat works, or its turn ends. */
const demoChat = (session, working) => fetch(`${base}/android/demo`, { method: 'POST', headers: { origin: base }, body: JSON.stringify({ session, phase: working ? 'working' : 'message' }) })
for (const dark of [false, true]) for (const width of [360, 390]) {
  const { ctx, page } = await open(browser, { width, dark })
  const tag = `tasks ${width}px ${dark ? 'dark' : 'light'}`, theme = dark ? 'dark' : 'light'
  const shot = async (name) => { if (shots && width === 390) { await page.waitForTimeout(300); await page.screenshot({ path: `${shots}/phone-${name}-${theme}.png` }) } }
  await openTasks(page)
  let ids = await rowIds(page)
  ok(ids[0] === 'keys' && ids.indexOf('checkout') < ids.indexOf('filters') && ids.at(-1) === 'gift' && !ids.includes('coupons') && await page.evaluate(() => !document.querySelector('#tk-body section') && !!document.querySelector('#tk-body .tk-order')),
    `${tag}: opens on Recent, one list with the last change first, which it says, finished tasks hidden (${ids.join()})`)
  const asks = await page.evaluate(() => +document.querySelector('#tk-filters [data-kind="ask"]').textContent.split('· ').pop())
  ok(await page.evaluate(() => document.querySelector('#tabs [data-tab="tasks"] .badge').textContent) === String(asks), `${tag}: the badge counts what asks the person something (${asks})`)
  ok(await fitsAll(page) && !await page.evaluate(() => document.querySelector('#tk-filtered').textContent), `${tag}: the list has no sideways scroll, and no filter is told`)
  await shot('tasks')
  // Two states hidden: in the three views, told with a way out, and kept after a reload.
  for (const k of ['parked', 'todo']) await page.tap(`#tk-filters [data-kind="${k}"]`)
  const without = async () => { const x = await rowIds(page); return x.length > 0 && !x.some((id) => ['search', 'refunds', 'gift', 'countdown', 'faq'].includes(id)) }
  const three = []
  for (const by of ['state', 'project', 'recent']) { await taskView(page, by); three.push(await without()) }
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#tk-body .card')
  ok(three.every(Boolean) && await without() && await page.evaluate(() => !!document.querySelector('#tk-filtered [data-act="tk-clear"]')), `${tag}: hidden states are out of the three views, also after a reload, and the page says a filter is on`)
  await page.evaluate(() => { document.querySelector('#tk-filters').scrollLeft = 999 })
  await shot('tasks-filtered')
  await page.evaluate(() => { document.querySelector('#tk-filters').scrollLeft = 0 })
  await page.tap('#tk-filters [data-act="tk-projects"]'); await page.waitForSelector('.sheet .tk-pick'); await page.waitForTimeout(300)
  await page.tap('.sheet [data-project="Payments API"]'); await page.tap('.sheet [data-project="Researcher"]')
  ok(await fitsAll(page) && await page.evaluate(() => document.querySelectorAll('.sheet [data-project][aria-checked="true"]').length === 2), `${tag}: two projects picked at once`)
  await shot('tasks-projects')
  await page.goBack(); await page.waitForTimeout(300)
  await taskView(page, 'project')
  ok(Object.keys(await sections(page)).every((p) => ['Payments API', 'Researcher'].includes(p)), `${tag}: only the picked projects show`)
  await page.tap('#tk-filtered [data-act="tk-clear"]')
  let s = await sections(page)
  ok(s.Storefront?.ids.includes('checkout') && s['Payments API']?.ids.includes('keys') && s.Storefront.ids.includes('search') && !JSON.stringify(s).includes('coupons') && await fitsAll(page), `${tag}: cleared, By project has every open task (${Object.keys(s).join()})`)
  const first = Object.keys(s)[0]
  await page.tap('#tk-body .tk-proj button'); await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#tk-body .tk-mini')
  s = await sections(page)
  ok(s[first].ids.length === 0 && Object.values(s).some((x) => x.ids.length) && await page.evaluate(() => document.querySelectorAll('#tk-body .tk-proj')[0].querySelectorAll('.tk-counts > span').length > 0), `${tag}: a project folds, says its tasks by state, and stays folded after a reload (${first})`)
  await shot('tasks-project')
  await taskView(page, 'state')
  s = await sections(page)
  ok(Object.keys(s).join() === 'you,doing,todo,parked' && !s.you.shut && !s.doing.shut && s.todo.shut && s.parked.shut && s.you.ids[0] === 'keys' && s.you.ids.at(-1) === 'flaky' && await page.evaluate(() => !!document.querySelector('[data-state="you"] .tk-older ~ .tk-kind')),
    `${tag}: a section per state, to do and parked folded; Waiting on you has the asks, their older line, then the stopped (${JSON.stringify(s)})`)
  await page.evaluate(() => scrollTo(0, 0)); await shot('tasks-state')
  await page.tap('#tk-body [data-act="tk-older"]')
  ok((await sections(page)).you.ids.includes('webhooks') && await fitsAll(page), `${tag}: the older ones open in place`)
  await page.tap('#tk-body [data-act="tk-older"]')
  await page.tap('#tk-body [data-act="tk-old"]'); await page.waitForSelector('#old .tk-five')
  ok(await fitsAll(page) && await page.evaluate(() => /^1 (of|de) 6$/.test(document.querySelector('#old h1').textContent) && !!document.querySelector('#old .tk-last')), `${tag}: the older line opens the first old task, with its last words`)
  await shot('tasks-old')
  await page.tap('#old [data-act="tk-back"]'); await page.waitForTimeout(300)
  await taskView(page, 'recent')
  await page.tap('#find'); await page.fill('#search', 'coupon')
  ok((await rowIds(page)).join() === 'coupons', `${tag}: the search finds a finished task`)
  await page.fill('#search', 'zzz')
  ok(await page.evaluate(() => !!document.querySelector('#tk-body .empty')), `${tag}: a search without a match says so`)
  await page.tap('[data-act="find-clear"]'); await page.tap('[data-act="find-close"]')
  await page.tap('#tk-body [data-task="t-demo-checkout"]'); await page.waitForSelector('#task .tk-title')
  ok(await fitsAll(page) && await page.evaluate(() => getComputedStyle(document.querySelector('#dock')).display === 'none' && document.querySelectorAll('#task [data-act="tk-step"]').length === 4), `${tag}: a task opens full screen with its steps`)
  await shot('task')
  await page.tap('#task [data-act="tk-back"]'); await page.waitForTimeout(300)
  ok(await page.evaluate(() => !location.hash && getComputedStyle(document.querySelector('#tasks')).display === 'block'), `${tag}: Back returns to the list`)
  await openTask(page, 'price')
  await page.tap('#task [data-act="tk-menu"]'); await page.waitForTimeout(300); await page.tap('.sheet [data-act="tk-merge"]'); await page.waitForTimeout(300)
  ok(await fitsAll(page) && await page.evaluate(() => { const l = document.querySelector('.sheet .list'); return l.querySelector('[data-other]').dataset.other === 't-demo-prices-table' && !!l.querySelector('[data-act="tk-apart"]') }), `${tag}: the merge list offers the suggested duplicate first, with Keep apart`)
  await shot('tasks-merge')
  await page.goBack(); await page.waitForTimeout(300)
  // Given up: hidden until its filter is on, also for a phone that picked its filters before the state existed; its page says why.
  await page.goto(`${base}/`); await page.waitForSelector('#tk-body .card')
  await page.evaluate(() => { localStorage.removeItem('ab.tasksHide'); localStorage.setItem('ab.tasksHidden', '["done"]') })
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#tk-body .card')
  const over = !(await rowIds(page)).includes('loyalty')
  await page.tap('#tk-filters [data-kind="dropped"]')
  ok(over && (await rowIds(page)).includes('loyalty') && !(await rowIds(page)).includes('coupons'), `${tag}: a dropped task shows only with its filter on`)
  await page.evaluate(() => { document.querySelector('#tk-filters').scrollLeft = 9999; const r = document.querySelector('[data-task="t-demo-loyalty"]').getBoundingClientRect(); scrollTo(0, r.top + scrollY - 420) })
  await shot('tasks-dropped')
  await openTask(page, 'loyalty')
  ok(await page.evaluate(() => /cost more/.test(document.querySelector('#task .tk-text').textContent) && !document.querySelector('#task .tk-acts') && document.querySelectorAll('#task [data-act="tk-step"][aria-checked="true"]').length === 1), `${tag}: its page says why, its steps stay as they were, and it offers no Resume`)
  await shot('task-dropped')
  await page.tap('#task [data-act="tk-state"]'); await page.waitForSelector('.sheet [data-act="tk-set"]'); await page.waitForTimeout(300)
  ok(await fitsAll(page) && await page.evaluate(() => document.querySelector('.sheet [aria-checked="true"]').dataset.state === 'dropped'), `${tag}: the state's choices have it picked`)
  await shot('task-states')
  await page.goBack(); await page.waitForTimeout(300)
  if (width === 360 && !dark) { // the narrowest phone
    await page.setViewportSize({ width: 320, height: 700 })
    const small = async (name) => { await page.waitForTimeout(300); if (shots) await page.screenshot({ path: `${shots}/phone-${name}-320.png` }) }
    let fits = await fitsAll(page); await small('task-dropped')
    await page.tap('#task [data-act="tk-state"]'); await page.waitForSelector('.sheet [data-act="tk-set"]'); fits &&= await fitsAll(page); await small('task-states'); await page.goBack(); await page.waitForTimeout(300)
    await page.goto(`${base}/`); await page.waitForSelector('#tk-body .card'); await page.waitForTimeout(300); fits &&= await fitsAll(page); await page.evaluate(() => { document.querySelector('#tk-filters').scrollLeft = 9999; const r = document.querySelector('[data-task="t-demo-loyalty"]').getBoundingClientRect(); scrollTo(0, r.top + scrollY - 420) }); await small('tasks-dropped'); await page.evaluate(() => scrollTo(0, 0)); await page.waitForTimeout(300)
    await taskView(page, 'state'); await page.tap('#tk-body [data-act="tk-old"]'); await page.waitForSelector('#old .tk-five'); fits &&= await fitsAll(page); await small('tasks-old')
    ok(fits && await page.evaluate(() => [...document.querySelectorAll('.tk-five .btn')].every((b) => b.scrollWidth <= b.clientWidth)), `${tag}: at 320 px the page, the choices, the filter and the five answers fit`)
    await page.setViewportSize({ width, height: 800 })
  }
  if (width === 390) {
    await page.goto(`${base}/#settings/tasks`); await page.waitForSelector('#settings [data-do="plan"]')
    await shot('tasks-settings')
  }
  await ctx.close()
}
{ // With the page open: a prompt about a task shows it in progress while its chat works; a task changed on another phone moves, and nothing moves under a reader.
  const { ctx, page } = await open(browser, { width: 390 }), second = await open(browser, { width: 360 }), other = second.page, tag = 'tasks, live'
  await openTasks(page); await openTasks(other)
  ok(await rowWord(page, 'flaky') === await page.evaluate(() => document.documentElement.lang.startsWith('pt') ? 'Parada, sua vez' : 'Stopped, your move') && (await rowIds(page))[0] !== 'flaky', `${tag}: a task whose chat stopped says it is the person's move`)
  const stopped = await rowWord(page, 'flaky')
  await page.evaluate(() => { window.sameDocument = true })
  await demoChat('c-flaky', true); await page.waitForTimeout(2000)
  const works = await page.evaluate(() => document.documentElement.lang.startsWith('pt') ? 'Em andamento' : 'In progress')
  ok((await rowIds(page))[0] === 'flaky' && (await rowWord(page, 'flaky')).startsWith(works), `${tag}: its chat got a prompt about it: in progress and first (${await rowWord(page, 'flaky')})`)
  await demoChat('c-flaky', false); await page.waitForTimeout(2000)
  ok((await rowWord(page, 'flaky')).startsWith(stopped), `${tag}: its chat stopped: the person's move again (${await rowWord(page, 'flaky')})`)
  const setFlaky = async (state) => { await openTask(other, 'flaky'); await other.tap('#task [data-act="tk-state"]'); await other.waitForSelector('.sheet [data-act="tk-set"]'); await other.waitForTimeout(300); await other.tap(`.sheet [data-act="tk-set"][data-state="${state}"]`); await other.waitForTimeout(600) }
  await setFlaky('doing'); await page.waitForFunction(() => document.querySelector('#tk-body [data-task]').dataset.task === 't-demo-flaky', null, { timeout: 8000 }).catch(() => {})
  const doing = await rowWord(page, 'flaky')
  ok((await rowIds(page))[0] === 'flaky' && doing !== stopped && await page.evaluate(() => !!document.querySelector('[data-task="t-demo-flaky"] .tk-word s')), `${tag}: set in progress elsewhere: first on the list, with what it was (${doing})`)
  if (shots) { await page.waitForTimeout(500); await page.screenshot({ path: `${shots}/phone-tasks-live-light.png` }) }
  // Scrolled down: another change, the row being read stays where it is, and a button says something changed above.
  await page.waitForTimeout(6500)
  await page.evaluate(() => scrollTo(0, 700)); await page.waitForTimeout(500)
  const at = () => page.evaluate(() => { const head = document.querySelector('#tk-top').getBoundingClientRect().bottom, el = [...document.querySelectorAll('#tk-body [data-task]')].find((r) => r.getBoundingClientRect().top > head); window.readRow ??= el.dataset.task; return Math.round(document.querySelector(`[data-task="${window.readRow}"]`).getBoundingClientRect().top) })
  const was = await at()
  await setFlaky('you'); await page.waitForSelector('#tk-news:not([hidden])', { timeout: 8000 }); await page.waitForTimeout(500)
  ok(Math.abs(await at() - was) <= 1 && await rowWord(page, 'flaky') !== doing, `${tag}: it changes again: the row being read stays (${was} → ${await at()})`)
  await page.tap('#tk-news'); await page.waitForTimeout(900)
  ok(await page.evaluate(() => scrollY < 5 && document.querySelector('#tk-news').hidden && window.sameDocument), `${tag}: the button goes to the top, all with no reload`)
  await ctx.close(); await second.ctx.close()
}
{ // The old ones, one at a time: each of the five answers, Undo, and stopping halfway. Another page follows.
  const { ctx, page } = await open(browser, { width: 390 }), second = await open(browser, { width: 360 }), other = second.page, tag = 'old tasks'
  await openTasks(page); await openTasks(other)
  await taskView(page, 'state'); await taskView(other, 'state')
  for (const k of ['todo', 'parked']) await other.tap(`#tk-body [data-act="tk-fold"][data-key="${k}"]`)
  await page.tap('#tk-body [data-act="tk-old"][data-kind="ask"]'); await page.waitForSelector('#old .tk-five')
  const shown = () => page.evaluate(() => document.querySelector('#old [data-act="tk-answer"]').dataset.task.replace('t-demo-', ''))
  const answer = async (a) => { const id = await shown(); await page.tap(`#old [data-answer="${a}"]`); await page.waitForFunction((id) => document.querySelector('#old [data-act="tk-answer"]')?.dataset.task !== `t-demo-${id}`, id, { timeout: 5000 }); return id }
  const parked = await answer('park')
  await page.tap('#old [data-act="tk-unsort"]'); await page.waitForFunction((id) => document.querySelector('#old [data-act="tk-answer"]').dataset.task === `t-demo-${id}`, parked, { timeout: 5000 })
  ok(await page.evaluate(() => /^1 /.test(document.querySelector('#old h1').textContent)), `${tag}: Undo brings the last one back`)
  await answer('park')
  ok(await fitsAll(page), `${tag}: with the last answer told, the buttons fit`)
  const kept = await answer('keep'), done = await answer('done'), dropped = await answer('drop'), gone = await answer('discard')
  await page.tap('#old [data-act="tk-open"]'); await page.waitForSelector('#task:not([hidden]) .tk-title'); await page.tap('#task [data-act="tk-back"]'); await page.waitForSelector('#old:not([hidden]) .tk-five')
  ok(await page.evaluate(() => /^6 (of|de) 6$/.test(document.querySelector('#old h1').textContent)), `${tag}: back from the task's page, it goes on from the same one`)
  await page.tap('#old [data-act="tk-back"]'); await page.waitForTimeout(400)
  for (const p of [page, other]) {
    if (p === page) await p.tap('#tk-body [data-act="tk-fold"][data-key="parked"]')
    for (const k of ['done', 'dropped']) { await p.tap(`#tk-filters [data-kind="${k}"]`); await p.tap(`#tk-body [data-act="tk-fold"][data-key="${k}"]`) }
    const s = await sections(p)
    ok(s.parked.ids[0] === parked && s.you.ids[0] === kept && s.done.ids[0] === done && s.dropped.ids[0] === dropped && !JSON.stringify(s).includes(gone) && await p.evaluate(() => /^1 /.test(document.querySelector('.tk-older span').textContent)),
      `${tag}: stopped halfway, what was done stays: parked, back on top, done, dropped, gone, one left${p === other ? ', on another phone too' : ''} (${[parked, kept, done, dropped, gone].join()})`)
    for (const k of ['done', 'dropped']) await p.tap(`#tk-filters [data-kind="${k}"]`)
  }
  await ctx.close(); await second.ctx.close()
}
{ // The corrections, once.
  const { ctx, page } = await open(browser, { width: 390 }), second = await open(browser, { width: 360 }), other = second.page, tag = 'task'
  const wire = []
  page.on('websocket', (w) => w.on('framesent', (f) => { try { wire.push(JSON.parse(f.payload).type) } catch { /* not ours */ } }))
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#items .card')
  await openTasks(page); await openTasks(other)
  for (const p of [page, other]) await taskView(p, 'state')
  for (const k of ['todo', 'parked']) await other.tap(`#tk-body [data-act="tk-fold"][data-key="${k}"]`)
  await openTask(page, 'filters')
  await page.tap('#task [data-act="tk-state"]'); await page.waitForSelector('.sheet [data-act="tk-set"]'); await page.waitForTimeout(300)
  await page.tap('.sheet [data-act="tk-set"][data-state="parked"]'); await page.waitForTimeout(600)
  let s = await sections(other)
  ok(s.parked.ids[0] === 'filters' && !s.you.ids.includes('filters'), `${tag}: a state set by hand moves it to the other section, on another phone too (${JSON.stringify(s.parked)})`)
  await page.tap('#task [data-act="tk-state"]'); await page.waitForSelector('.sheet [data-act="tk-set"]'); await page.waitForTimeout(300)
  await page.tap('.sheet [data-act="tk-set"][data-state="dropped"]'); await page.waitForTimeout(600)
  ok(!JSON.stringify(await sections(other)).includes('filters') && await page.evaluate(() => !document.querySelector('#task .tk-acts') && !!document.querySelector('#task .tk-text')), `${tag}: dropped by hand, it leaves the open ones on another phone, with no Resume and where it stood`)
  await openTask(page, 'checkout')
  await page.tap('#task [data-act="tk-step"][data-step="2"]'); await page.waitForTimeout(600)
  ok(await page.evaluate(() => /2 (of|de) 4/.test(document.querySelector('#task').textContent)) && await other.evaluate(() => /2 (of|de) 4/.test(document.querySelector('[data-task="t-demo-checkout"]').textContent)), `${tag}: a marked step moves the progress`)
  // Resume: a draft in the chat it was asked in, once, and nothing sent. A chat's row opens that chat.
  const kept = 'And the promo banner is live, thanks.'
  await page.tap('#task [data-act="tk-chat"][data-chat="c-main-new"]'); await page.waitForSelector('#chat .row')
  await page.fill('#chat-text', kept); await page.waitForTimeout(400); await page.goBack(); await page.waitForTimeout(400)
  for (let i = 0; i < 2; i++) {
    await page.tap('#task [data-act="tk-resume"]'); await page.waitForSelector('#chat .row')
    const [field, held] = await page.evaluate(() => [document.querySelector('#chat-text').value, document.querySelectorAll('#chat .att.task').length])
    await page.tap('#chat .att.task .at-open'); await page.waitForSelector('.sheet .tk-record')
    const text = await page.evaluate(() => document.querySelector('.sheet .tk-record').textContent)
    await page.goBack(); await page.waitForTimeout(400)
    ok(field === kept && held === 1 && text.split('tr-t-demo-checkout]').length === 3 && ['Redesign the checkout in three steps', 'go ahead with the three steps', '[x] Split the page into cart, shipping and payment (PR #42)', '[ ] Payment step on the new provider', 'https://github.com/acme/web-shop/pull/42', 'Cart totals'].every((s) => text.includes(s)) && /may be wrong or old|pode estar errada ou velha/.test(text) && await page.evaluate(() => decodeURIComponent(location.hash).endsWith('c-main-new')), `${tag}: Resume adds the task's card, once, beside what the draft held, and its record (${text.length} characters)`)
    await page.goBack(); await page.waitForTimeout(400)
  }
  ok(!wire.some((x) => /^chat\.(send|steer|answer|approve)|^reply\.send/.test(x)), `${tag}: Resume sends nothing (${[...new Set(wire)].join()})`)
  await page.tap('#task [data-act="tk-chat"][data-chat="c-cart"]'); await page.waitForSelector('#chat .row')
  ok(await page.evaluate(() => decodeURIComponent(location.hash).endsWith('c-cart')), `${tag}: a chat's row opens that chat`)
  await page.goBack(); await page.waitForTimeout(400)
  ok(await page.evaluate(() => !document.querySelector('#task').hidden), `${tag}: Back from the chat returns to the task`)
  // Keep apart is not tried (it would end the suggestion): the two are merged, which leaves one.
  await openTask(page, 'price')
  await page.tap('#task .banner [data-act="tk-merge-pick"]'); await page.waitForTimeout(300)
  await page.tap('.sheet [data-act="tk-merge-yes"]'); await page.waitForTimeout(600)
  s = await sections(other)
  ok(s.doing.ids.includes('price') !== !!s.todo?.ids.includes('price') && !JSON.stringify(s).includes('prices-table') && await page.evaluate(() => !document.querySelector('#task .banner')), `${tag}: merging two leaves one`)
  await page.tap('#task [data-act="tk-menu"]'); await page.waitForTimeout(300); await page.tap('.sheet [data-act="tk-rename"]'); await page.waitForSelector('#tk-name')
  ok(await fitsAll(page), `${tag}: the rename sheet fits`)
  await page.fill('#tk-name', 'Promo price, compared'); await page.keyboard.press('Enter'); await page.waitForTimeout(600)
  ok(await page.evaluate(() => document.querySelector('#task .tk-title').textContent === 'Promo price, compared' && document.querySelector('#sheet-layer').hidden), `${tag}: a new name shows at once`)
  await page.goto(`${base}/`); await page.waitForSelector('#tk-body .card')
  await page.tap('#tk-body [data-act="tk-fold"][data-key="todo"]'); await page.tap('#tk-body [data-task="t-demo-countdown"]'); await page.waitForSelector('#task .tk-title')
  await page.tap('#task [data-act="tk-menu"]'); await page.waitForTimeout(300); await page.tap('.sheet [data-act="tk-discard"]'); await page.waitForTimeout(300)
  await page.tap('.sheet [data-act="tk-discard-yes"]'); await page.waitForTimeout(800)
  ok(await page.evaluate(() => !location.hash && document.querySelector('#task').hidden) && !JSON.stringify(await sections(other)).includes('countdown'), `${tag}: "not a task" asks, removes it and returns to the list`)
  // Old chats: nothing starts by itself; the plan, the reading, its progress, and its stop.
  await page.goto(`${base}/#settings/tasks`); await page.waitForSelector('#settings [data-do="plan"]')
  await page.tap('#settings [data-do="plan"]'); await page.waitForSelector('#settings [data-do="start"]')
  ok(!wire.includes('tasks.startHistory') && await page.evaluate(() => /US\$/.test(document.querySelector('#settings [data-do="start"]').parentElement.textContent)), `${tag}: old chats: the plan says how much there is and its cost, and starts nothing`)
  await page.tap('#settings [data-do="start"]'); await page.waitForSelector('#settings [data-do="stop"]')
  await page.waitForFunction(() => document.querySelector('#settings progress')?.value > 0, null, { timeout: 8000 }).catch(() => {})
  ok(await page.evaluate(() => { const p = document.querySelector('#settings progress'); return p.value > 0 && p.value < p.max }) && await fitsAll(page), `${tag}: old chats: the reading shows its progress`)
  await page.tap('#settings [data-do="stop"]'); await page.waitForSelector('#settings [data-do="plan"]', { timeout: 8000 })
  ok(await page.evaluate(() => /Stopped|Parada/.test(document.querySelector('#settings [data-pane="screen"]').textContent)), `${tag}: old chats: stopped, and it says so`)
  // The engine stopped: the list and a task stay readable from the phone, also after a reload.
  await page.goto(`${base}/`); await page.waitForSelector('#tk-body .card'); await page.waitForTimeout(300)
  engineDown = true
  await page.reload(); await page.waitForSelector('#tk-body .card', { timeout: 8000 }); await page.waitForSelector('#tk-body [data-saved="offline"]', { timeout: 8000 })
  await openTask(page, 'keys')
  ok(await page.evaluate(() => !!document.querySelector('#task [data-saved="offline"]') && /one shared vault/.test(document.querySelector('#task').textContent)), `${tag}: with the engine stopped the saved list and a task read offline`)
  engineDown = false
  await page.waitForSelector('#task [data-saved]', { state: 'detached', timeout: 20000 })
  ok(true, `${tag}: the engine back, the tasks are live again`)
  await ctx.close(); await second.ctx.close()
}
// A chat's tasks: the pill at the left of the activity pill's row counts its open ones, whatever its part in them, alone or
// beside that pill (320 px, also at the largest text size), in the waiting colour when one asks something; its sheet lists them,
// a row opens the task and Back returns to the message being read, with the draft; a task finished on another phone changes
// the number and the open sheet; no pill in a chat without tasks, or with Tasks off. It finishes one of the demo's tasks.
for (const dark of [false, true]) {
  const { ctx, page } = await open(browser, { width: 390, dark }), tag = `chat tasks ${dark ? 'dark' : 'light'}`
  const shot = async (name) => { if (shots) { await page.waitForTimeout(400); await page.screenshot({ path: `${shots}/phone-chat-tasks-${name}-${dark ? 'dark' : 'light'}.png` }) } }
  let ledger = new Map(), wire = []
  const watch = (p) => p.on('websocket', (w) => { w.on('framesent', (f) => wire.push(JSON.parse(f.payload).type)); w.on('framereceived', (f) => { const m = JSON.parse(f.payload); if (m.type !== 'tasks') return; if (m.full) ledger = new Map(); for (const x of m.tasks) ledger.set(x.id, x); for (const x of m.removed) ledger.delete(x) }) })
  watch(page); await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#items .card')
  const of = (sid) => [...ledger.values()].filter((x) => x.state !== 'done' && x.chats.some((c) => c.id === sid))
  const go = async (sid) => { const id = [...ledger.values()].flatMap((x) => x.chats).find((c) => c.id === sid)?.cardId ?? sid; await page.evaluate((id) => { location.hash = `#chat=${encodeURIComponent(id)}` }, id); await page.waitForSelector('#chat:not([hidden]) .row'); await page.waitForTimeout(500) }
  const pill = () => page.evaluate(() => { const e = document.querySelector('#chat .tasks-pill'), s = document.querySelector('#chat .subs-pill'), box = (x) => { const r = x.getBoundingClientRect(); return { l: r.left, r: r.right, t: r.top, b: r.bottom, mid: (r.left + r.right) / 2 } }
    return e.hidden ? null : { n: e.textContent.trim(), asks: e.classList.contains('asks'), label: e.getAttribute('aria-label'), cut: e.scrollWidth > e.clientWidth, me: box(e), subs: s.hidden ? null : box(s), top: document.querySelector('#chat .composer').getBoundingClientRect().top } })
  const beside = (p) => p?.subs && p.me.l >= 0 && p.me.r <= p.subs.l && !p.cut && Math.abs(p.subs.mid - page.viewportSize().width / 2) < 2 && p.me.t === p.subs.t && p.me.b < p.top
  await go('c-main-new')
  let p = await pill()
  ok(p?.n === String(of('c-main-new').length) && beside(p), `${tag}: beside the activity pill, which stays centred, it counts the chat's open tasks (${JSON.stringify(p)})`)
  await shot('working')
  await page.setViewportSize({ width: 320, height: 700 })
  for (const size of ['100%', '150%']) {
    await page.evaluate((s) => { document.documentElement.style.fontSize = s }, size); await page.waitForTimeout(300)
    p = await pill()
    ok(beside(p), `${tag}: both fit 320 px with the text at ${size} (${JSON.stringify(p)})`)
    if (!dark && size === '100%') await shot('320')
  }
  await page.evaluate(() => { document.documentElement.style.fontSize = '' }); await page.setViewportSize({ width: 390, height: 800 })
  await go('c-price'); p = await pill()
  ok(p && !p.subs && !p.asks && p.n === String(of('c-price').length), `${tag}: an idle chat has it alone, and nothing asks (${JSON.stringify(p)})`)
  await shot('idle')
  await go('c-flaky'); p = await pill()
  const open0 = of('c-flaky'), shown = () => page.evaluate(() => [...document.querySelectorAll('.sheet .tk-chat .card[data-task]')].map((x) => x.dataset.task))
  ok(p?.asks && p.n === String(open0.length) && open0.length > 1 && /, (Asks you something|Pede algo a você)$/.test(p.label), `${tag}: a task that asks something marks it, in words too (${p?.label})`)
  await shot('waiting')
  // Reading back in the transcript, with a draft.
  await page.fill('#chat-text', 'half a thought'); await page.waitForTimeout(300)
  await page.evaluate(() => { document.activeElement.blur(); document.querySelector('#chat .chat-scroll').scrollTop = 420 }); await page.waitForTimeout(400)
  const reading = () => page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'), top = s.getBoundingClientRect().top; const r = window.readRow ? s.querySelector(`[data-row="${window.readRow}"]`) : [...s.querySelectorAll('.rows > [data-row]')].find((e) => e.getBoundingClientRect().bottom > top)
    window.readRow = r?.dataset.row; return { top: r && Math.round(r.getBoundingClientRect().top - top), below: s.scrollHeight - s.scrollTop - s.clientHeight } })
  const was = await reading()
  await page.tap('#chat .tasks-pill'); await page.waitForSelector('.sheet .tk-chat .card'); await page.waitForTimeout(400)
  const ids = await shown(), byChange = [...open0].sort((a, b) => (b.state === 'doing') - (a.state === 'doing') || b.changedAt - a.changedAt).map((x) => x.id)
  ok(ids.join() === byChange.join() && await fitsAll(page), `${tag}: the sheet has the open ones, in progress first, then the last change (${ids.join()})`)
  await shot('sheet')
  await page.tap(`.sheet [data-task="${ids[0]}"]`); await page.waitForSelector('#task:not([hidden]) .tk-title'); await page.waitForTimeout(300)
  ok(await page.evaluate((id) => location.hash === `#task=${id}` && document.querySelector('#sheet-layer').hidden, ids[0]), `${tag}: a tap on a row opens that task`)
  await page.tap('#task [data-act="tk-back"]'); await page.waitForSelector('#chat:not([hidden]) .row'); await page.waitForTimeout(900)
  const now = await reading()
  ok(was.below > 100 && Math.abs(now.top - was.top) <= 2 && await page.inputValue('#chat-text') === 'half a thought' && await page.evaluate(() => document.querySelector('#sheet-layer').hidden), `${tag}: Back returns to the chat at the message being read, with the draft (${JSON.stringify([was, now])})`)
  await page.fill('#chat-text', '')
  if (!dark) {
    const { ctx: c2, page: other } = await open(browser, { width: 360 })
    await page.tap('#chat .tasks-pill'); await page.waitForSelector('.sheet .tk-chat .card')
    await openTask(other, ids[0].replace('t-demo-', '')); await other.tap('#task .tk-acts [data-act="tk-set"][data-state="done"]')
    await page.waitForFunction((n) => document.querySelector('#chat .tasks-pill').textContent.trim() === n, String(ids.length - 1), { timeout: 8000 }).catch(() => {})
    ok((await pill()).n === String(ids.length - 1) && (await shown()).join() === ids.slice(1).join(), `${tag}: finished on another phone, it leaves the number and the open sheet`)
    await page.tap('.sheet [data-act="tk-chat-done"]')
    ok((await shown()).at(-1) === ids[0], `${tag}: and is under the done ones, folded until now`)
    const flip = async () => { await other.goto(`${base}/#settings/tasks`); await other.waitForSelector('#settings [data-act="tasks-on"]'); await other.waitForTimeout(300); await other.click('#settings [data-act="tasks-on"]'); await other.waitForTimeout(700) }
    await page.goBack(); await page.waitForTimeout(300)
    await flip(); ok(await pill() === null, `${tag}: Tasks off: no pill, with no reload`)
    await flip(); ok((await pill())?.n === String(ids.length - 1), `${tag}: on again, it is back`)
    await c2.close()
  }
  await page.goto(`${base}/`); await page.waitForSelector('#items .card')
  const none = await page.evaluate((busy) => [...document.querySelectorAll('.card')].find((c) => c._item?.chat && !busy.includes(c.dataset.id))?.dataset.id, [...ledger.values()].flatMap((x) => x.chats.map((c) => c.cardId)))
  await go(none)
  ok(!!none && await pill() === null, `${tag}: a chat with no task has no pill (${none})`)
  await shot('none')
  ok(!wire.some((x) => /^chat\.(send|steer)/.test(x)), `${tag}: nothing was sent`)
  await ctx.close()
}
// Saved for later: the composer's button moves the draft to the chat's list and empties the field, with Undo; the pill at the
// right of the row counts them, beside the other two (320 px too, and with large text); a row puts its message back, trading
// places with what the field holds; Remove has Undo; all of it outlives a reload, and nothing is sent.
for (const dark of [false, true]) {
  const { ctx, page } = await open(browser, { width: 390, dark }), tag = `saved for later ${dark ? 'dark' : 'light'}`, wire = []
  const shot = async (name) => { if (shots) { await page.waitForTimeout(400); await page.screenshot({ path: `${shots}/phone-chat-later-${name}-${dark ? 'dark' : 'light'}.png` }) } }
  page.on('websocket', (w) => w.on('framesent', (f) => { try { wire.push(JSON.parse(f.payload).type) } catch { /* not ours */ } }))
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#items .card')
  const id = await page.evaluate(() => [...document.querySelectorAll('.card')].find((c) => c.dataset.id.endsWith('c-main-new')).dataset.id)
  await page.evaluate((id) => { location.hash = `#chat=${encodeURIComponent(id)}` }, id); await page.waitForSelector('#chat .subs-pill:not([hidden])')
  const field = () => page.inputValue('#chat-text'), settle = () => page.waitForTimeout(350)
  const pill = () => page.evaluate(() => { const e = document.querySelector('#chat .later-pill'); return e.hidden ? null : e.textContent.trim() })
  const button = () => page.evaluate(() => { const b = document.querySelector('#chat [data-c="save-later"]'), r = b.getBoundingClientRect(); return !b.hidden && !b.disabled && r.width >= 44 && r.right <= innerWidth && !!b.getAttribute('aria-label') })
  const save = async (text) => { await page.fill('#chat-text', text); await settle(); await page.tap('#chat [data-c="save-later"]'); await settle() }
  const rows = () => page.evaluate(() => [...document.querySelectorAll('.sheet .later-row')].map((r) => [r.querySelector('.label').textContent, r.querySelector('.sub').textContent]))
  const sheet = async () => { await page.tap('#chat .later-pill'); await page.waitForSelector('.sheet .later-body'); await settle() }
  ok(!await button() && await pill() === null, `${tag}: with an empty field there is no button, and no pill with nothing saved`)
  const first = '> a line of his\n\nAsk about the refund limits before touching the totals'
  await page.fill('#chat-text', first); await settle()
  ok(await button(), `${tag}: with text the button shows`)
  await shot('composer')
  await page.tap('#chat [data-c="save-later"]'); await settle()
  ok(await field() === '' && await pill() === '1' && !await page.evaluate(() => localStorage.getItem('ab.chat-drafts')), `${tag}: saving empties the field and its draft, and the pill counts one`)
  await page.tap('#toast button'); await settle()
  ok(await field() === first && await pill() === null, `${tag}: Undo brings it back, and the pill goes`)
  await page.tap('#chat [data-c="save-later"]'); await settle()
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#chat .later-pill:not([hidden])')
  await sheet(); ok((await rows()).length === 1, `${tag}: it is still there after a reload`)
  await page.tap('.sheet [data-act="chat-later-back"]'); await settle()
  ok(await field() === first && await pill() === null, `${tag}: a tap on it fills the field with all of it and takes it off the list`)
  await page.tap('#chat [data-c="save-later"]'); await settle()
  // One with a picture, then the row with the three pills, and the two traded.
  await page.setInputFiles('#chat-photos', { name: 'receipt.png', mimeType: 'image/png', buffer: Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==', 'base64') })
  await page.waitForSelector('#chat .att.ready'); await save('This receipt shows the wrong total')
  ok(await field() === '' && await pill() === '2' && !await page.evaluate(() => document.querySelector('#chat .att')), `${tag}: its attachment goes with it`)
  await page.evaluate(() => { document.querySelector('#toast').hidden = true; document.activeElement.blur() }); await settle()
  await shot('row')
  const fits = () => page.evaluate(() => { const r = (s) => document.querySelector(`#chat ${s}`).getBoundingClientRect(), a = r('.tasks-pill'), b = r('.subs-pill'), c = r('.later-pill'), j = r('.jump')
    return a.width > 0 && a.left >= 0 && a.right <= b.left && b.right <= c.left && c.right <= innerWidth && a.top === c.top && b.top === c.top && Math.abs(b.left + b.right - innerWidth) < 3 && j.bottom <= c.top })
  ok(await fits(), `${tag}: the three pills sit side by side, the jump button over them`)
  await page.setViewportSize({ width: 320, height: 700 }); await settle(); ok(await fits(), `${tag}: also at 320 px`)
  if (!dark) await shot('320')
  await page.evaluate(() => { document.documentElement.style.fontSize = '150%' }); await settle(); ok(await fits(), `${tag}: and with large text`)
  await page.evaluate(() => { document.documentElement.style.fontSize = '' }); await page.setViewportSize({ width: 390, height: 800 }); await settle()
  await sheet()
  const two = await rows()
  ok(two.length === 2 && two[0][0].startsWith('This receipt') && /1 (attachment|anexo)/.test(two[0][1]) && !/attachment|anexo/.test(two[1][1]) && await fitsAll(page), `${tag}: the sheet has the newest first, with its attachment (${JSON.stringify(two)})`)
  await shot('sheet')
  await page.goBack(); await settle()
  await page.fill('#chat-text', 'something newer'); await settle(); await sheet()
  await page.tap('.sheet .later-row:first-child [data-act="chat-later-back"]'); await settle()
  ok(await field() === 'This receipt shows the wrong total' && await page.evaluate(() => document.querySelectorAll('#chat .att.ready').length === 1) && await pill() === '2', `${tag}: with something in the field, the two trade places`)
  await sheet(); ok((await rows())[0][0] === 'something newer', `${tag}: what the field had is on the list`)
  await page.tap('.sheet .later-row:first-child [data-act="chat-later-drop"]'); await settle()
  const dropped = (await rows()).length
  await page.tap('#toast button'); await settle()
  ok(dropped === 1 && (await rows())[0][0] === 'something newer', `${tag}: Remove takes one off, and Undo puts it back`)
  // Send all: where no tap on the pill, or meant for a row, lands; refused, the list stays; taken, it is empty.
  await shot('all')
  const room = await page.evaluate(() => { const r = (s) => document.querySelector(s).getBoundingClientRect(), b = r('.sheet [data-act="chat-later-send"]'), p = r('#chat .later-pill'), rows = [...document.querySelectorAll('.sheet .later-row')].map((e) => e.getBoundingClientRect().bottom); return { gap: b.top - Math.max(...rows), pill: b.top >= p.bottom || b.bottom <= p.top || b.left >= p.right || b.right <= p.left } })
  ok(room.gap >= 12 && room.pill, `${tag}: Send all is apart from the rows and from the pill under it (${JSON.stringify(room)})`)
  await page.goBack(); await settle()
  ok(!wire.some((x) => /^chat\.(send|steer|answer|approve|queue)|^reply\.send/.test(x)), `${tag}: nothing was sent (${[...new Set(wire)].join()})`)
  await ctx.close()
}
// A comment on a task: it shows on the history at once with its words, and under it what became of it: applied, a chat asked,
// nothing to change, not read (Retry), and the task's chat closed (a new chat with a draft, nothing sent). The words
// typed and not sent survive a change of the task and leaving its page.
for (const [i, look] of [{ width: 390 }, { width: 390, dark: true }, { width: 320 }].entries()) {
  const { ctx, page } = await open(browser, look), tag = `task comment ${look.width}px ${look.dark ? 'dark' : 'light'}`
  const shot = async (name) => { if (shots) { await page.waitForTimeout(500); await page.screenshot({ path: `${shots}/phone-task-${name}-${look.width === 390 ? '' : `${look.width}-`}${look.dark ? 'dark' : 'light'}.png` }) } }
  const field = '#task .tk-say textarea', newest = () => page.evaluate(() => { const r = document.querySelector('#task [data-comment]'); return r && { outcome: r.dataset.comment, text: r.querySelector('.label').textContent, became: r.querySelector('.tk-became').textContent, seen: r.getBoundingClientRect().bottom <= document.querySelector('.tk-say').getBoundingClientRect().top + 1 } })
  const say = async (text, outcome) => {
    await page.fill(field, text); await page.tap('#task .tk-say button')
    await page.waitForFunction(([text, outcome]) => { const r = document.querySelector('#task [data-comment]'); return r?.dataset.comment === outcome && r.querySelector('.label').textContent === text }, [text, outcome], { timeout: 8000 }).catch(() => {})
    await page.waitForTimeout(600)
    const n = await newest()
    ok(n?.outcome === outcome && n.text === text && n.became.length > 5 && n.seen && await page.inputValue(field) === '' && await fitsAll(page), `${tag}: "${text}": ${outcome}, on screen under his words (${JSON.stringify(n)})`)
  }
  // What the demo's model knows: a question, "fail" and "done" (TasksDemo.swift).
  const [where, known, fails, done, up] = [
    ['Where is it now?', 'The new endpoint is still missing', 'The test events still fail for me', 'I sent the test event, it is done', 'Is it still up?'],
    ['Did you find which services use the old keys?', 'We still have to pick the vault', 'Two services fail with the new keys', 'One shared vault, and it is done', 'Did it show in every country?'],
    ['Does it work with two brands at once?', 'I have not reviewed the PR yet', 'The filters fail on my phone', 'Reviewed and merged, it is done', 'When does it come down?'],
  ][i]
  // The record of a task with steps and links, as its card shows it.
  await openTask(page, 'checkout'); await page.tap('#task [data-act="tk-resume"]'); await page.waitForSelector('#chat .row')
  await shot('record-chat')
  await page.tap('#chat .att.task .at-open'); await page.waitForSelector('.sheet .tk-record'); await page.waitForTimeout(400)
  ok(await fitsAll(page), `${tag}: the record has no sideways scroll`)
  await shot('record-whole')
  await page.tap('.sheet [data-act="chat-untask"]'); await page.waitForTimeout(400)
  ok(!await page.evaluate(() => document.querySelector('#chat .att.task')), `${tag}: and is taken off the message there`)
  await page.goBack(); await page.waitForTimeout(300)
  await openTask(page, ['webhooks', 'keys', 'filters'][i])
  await page.evaluate(() => { document.querySelector('#task .set-scroll').scrollTop = 0 })
  if (i < 2) await shot('comment-field')
  await say(where, 'asked')
  ok(await page.evaluate(() => document.querySelector('#task .tk-state .c-working') !== null), `${tag}: the task shows in progress while the answer is awaited`)
  await shot('comment-asked')
  await say(known, 'read')
  await say(fails, 'unread')
  await shot('comment-outcomes')
  await page.tap('#task [data-act="tk-retry"]'); await page.waitForTimeout(1500)
  ok((await newest()).outcome === 'unread' && await page.evaluate(() => document.querySelectorAll('#task [data-comment]').length === 3), `${tag}: Retry tries the same comment again`)
  await say(done, 'read')
  ok(await page.evaluate(() => !document.querySelector('#task [data-act="tk-set"]')), `${tag}: the comment that says it is done finished the task`)
  await shot('comment-done')
  await page.fill(field, 'not sent yet'); await openTask(page, 'holiday')
  ok(await page.inputValue(field) === '', `${tag}: another task has its own words`)
  await openTask(page, ['webhooks', 'keys', 'filters'][i])
  ok(await page.inputValue(field) === 'not sent yet', `${tag}: what was typed is there on the way back`)
  await openTask(page, 'holiday')
  await say(up, 'closed')
  ok(await page.evaluate(() => /not on the board|fora do quadro/.test(document.querySelector('#task').textContent)), `${tag}: the closed chat says it is not on the board`)
  await shot('comment-closed')
  await page.tap('#task [data-act="tk-new-chat"]'); await page.waitForSelector('#chat .att.task')
  await page.waitForTimeout(400); await shot('record-new')
  ok(await page.inputValue('#chat-text') === '', `${tag}: a new chat's field is empty`)
  await page.tap('#chat .att.task .at-open'); await page.waitForSelector('.sheet .tk-record')
  const draft = await page.evaluate(() => document.querySelector('.sheet .tk-record').textContent)
  await page.goBack(); await page.waitForTimeout(400)
  ok(draft.includes('Holiday notice in the footer') && draft.includes(up) && /Holiday hours · /.test(draft) && draft.endsWith('[tr-t-demo-holiday]'), `${tag}: a new chat opens with the task's record and its chats on a card (${draft.length} characters)`)
  await page.goBack(); await page.waitForTimeout(400)
  ok(await page.evaluate(() => !document.querySelector('#task').hidden), `${tag}: Back returns to the task`)
  await ctx.close()
}
{ // What the demo ledger does not have, put on the wire: worst-case tasks, a chat that left the board, an older page, no task.
  const ctx = await browser.newContext({ viewport: { width: 360, height: 800 }, hasTouch: true, isMobile: true }), page = await ctx.newPage(), tag = 'tasks, odd states'
  let mode = 'worst'
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    let u1
    server.onMessage((m) => {
      const j = JSON.parse(m)
      if (j.type === 'tasks' && j.full && mode === 'empty') j.tasks = []
      if (j.type === 'tasks' && j.full && mode === 'long') j.tasks = Array.from({ length: 400 }, (_, i) => { const x = j.tasks[i % j.tasks.length]; return { ...x, id: `t-long-${i}`, title: `${x.title} (${i + 1})`, project: `${x.project} ${i % 9}`, changedAt: x.changedAt - Math.floor(i / j.tasks.length) * 4e6 } })
      if (j.type === 'tasks' && j.full && mode === 'worst') {
        const x = j.tasks.find((y) => y.id === 't-demo-checkout'), c = x.chats[0]
        j.tasks.push({ ...x, id: 't-demo-worst', state: 'you', title: LONG, expects: LONG, status: LONG, project: LONG, quiet: true, steps: Array.from({ length: 12 }, (_, i) => ({ title: LONG, done: i < 5, proof: LONG })),
          chats: [{ ...c, id: 'gone', cardId: '', chat: false, mobile: null, title: 'A chat that was closed' }, { ...c, title: LONG, machine: LONG, project: LONG, waiting: 1 }],
          links: [...x.links, { kind: 'release', ref: LONG, url: 'javascript:alert(1)', state: 'pending' }], history: Array.from({ length: 30 }, () => ({ at: 1, by: 'person', what: 'state', state: 'you', text: LONG, chat: 'gone', item: 'u1' })) })
      }
      // The chat's first message sits on an older page.
      if (j.type === 'chat.frame' && j.page?.items) { u1 ??= j.page.items.find((it) => it.id === 'u1'); j.page.items = j.page.items.filter((it) => it.id !== 'u1'); j.page.hasOlder = true; j.page.oldest = 'older' }
      ws.send(JSON.stringify(j))
    })
    ws.onMessage((m) => {
      const j = JSON.parse(m)
      if (j.type === 'chat.older') return ws.send(JSON.stringify({ type: 'reply', id: j.id, ok: true, result: { items: [u1], hasOlder: false, oldest: null } }))
      server.send(m)
    })
  })
  await page.goto(base, { waitUntil: 'networkidle' }); await page.waitForSelector('#items .card')
  await openTasks(page)
  ok(await fitsAll(page), `${tag}: worst-case rows have no sideways scroll`)
  for (const by of ['state', 'project']) { await taskView(page, by); ok(await fitsAll(page), `${tag}: nor by ${by}`) }
  await taskView(page, 'recent')
  await openTask(page, 'worst')
  ok(await fitsAll(page), `${tag}: nor on the task's page`)
  ok(await page.evaluate(() => { const v = document.querySelector('#task'); return /A chat that was closed/.test(v.textContent) && !v.querySelector('[data-chat="gone"]') && !v.querySelector('a[href^="javascript"]') && !!v.querySelector('[data-act="tk-more"]') }),
    `${tag}: a chat that left the board is its title alone; a link that is not a web address does not open`)
  await page.tap('#task [data-act="tk-resume"]'); await page.waitForSelector('#chat .row')
  ok(await page.evaluate(() => decodeURIComponent(location.hash).endsWith('c-main-new') && !!document.querySelector('#chat .att.task[data-task="t-demo-worst"]')), `${tag}: with the chat it was asked in closed, Resume goes to the one still on the board`)
  await page.tap('#chat .att.task [data-c="unattach"]'); await page.goBack(); await page.waitForTimeout(300)
  await openTask(page, 'keys')
  await page.tap('#task [data-act="tk-at"][data-item="u1"]'); await page.waitForSelector('#chat [data-row="u1"]', { timeout: 8000 }); await page.waitForTimeout(600)
  const top = await page.evaluate(() => Math.round(document.querySelector('#chat [data-row="u1"]').getBoundingClientRect().top - document.querySelector('#chat .chat-scroll').getBoundingClientRect().top))
  ok(top >= 0 && top < 60, `${tag}: a line of the history opens the chat at its message, on an older page too (${top})`)
  mode = 'long'
  await page.goto(`${base}/?long`); await page.waitForFunction(() => document.querySelectorAll('#tk-body .card').length > 100)
  const ms = await page.evaluate(async () => { const tap = (by) => document.querySelector(`[data-by="${by}"]`).click(), frame = () => new Promise((r) => requestAnimationFrame(() => setTimeout(r))); tap('state'); await frame(); const t = performance.now(); tap('recent'); await frame(); return Math.round(performance.now() - t) })
  const cards = await page.evaluate(() => document.querySelectorAll('#tk-body .card').length)
  ok(cards >= 200 && ms < 1000 && await fitsAll(page), `${tag}: a ledger of 400 tasks, ${cards} open, is drawn in ${ms} ms`)
  if (shots) for (const by of ['recent', 'state', 'project']) { await taskView(page, by); await page.waitForTimeout(300); await page.screenshot({ path: `${shots}/phone-tasks-long-${by}.png` }) }
  mode = 'empty'
  await page.goto(`${base}/?empty`); await page.waitForSelector('#tk-body .empty')
  await page.tap('#tk-body .empty [data-act="set-go"]'); await page.waitForSelector('#settings [data-do="plan"]')
  ok(true, `${tag}: an empty ledger says so and leads to Old chats`)
  await ctx.close()
}

{ // The checks before these finished some of the demo's tasks: those used from here on are open again.
  const { ctx, page } = await open(browser, { width: 390 })
  await openTasks(page)
  for (const id of ['flaky', 'webhooks', 'filters']) {
    await openTask(page, id); await page.tap('#task [data-act="tk-state"]'); await page.waitForSelector('.sheet [data-act="tk-set"]'); await page.waitForTimeout(300)
    await page.tap('.sheet [data-act="tk-set"][data-state="doing"]'); await page.waitForSelector('#task [data-act="tk-resume"]'); await page.waitForTimeout(400)
  }
  await ctx.close()
}
// Tasks on a message: a task is a card among the attachments, and the field stays his. Resume from a task opened inside a chat returns
// to that chat with it; the chat's Tasks sheet adds and takes off with a tap each; a card shows what it sends, survives Save for later and a
// reload, and is refused past the limit; sent, the chat shows his words and the cards, one opens its task, and an older message that carries a record
// shows one too. With Tasks off none of it shows. It sends one message to one of the demo's chats.
for (const look of [{ width: 390 }, { width: 390, dark: true }, { width: 320 }]) {
  const { ctx, page } = await open(browser, look), tag = `tasks on a message ${look.width}px ${look.dark ? 'dark' : 'light'}`, wire = []
  const shot = async (name) => { if (shots) { await page.waitForTimeout(400); await page.screenshot({ path: `${shots}/phone-chat-cards-${name}-${look.width === 390 ? '' : `${look.width}-`}${look.dark ? 'dark' : 'light'}.png` }) } }
  page.on('websocket', (w) => w.on('framesent', (f) => { try { wire.push(JSON.parse(f.payload)) } catch { /* not ours */ } }))
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#items .card')
  const cardId = (sid) => page.evaluate((sid) => [...document.querySelectorAll('.card')].find((c) => c.dataset.id.endsWith(sid))?.dataset.id, sid)
  const go = async (id) => { await page.evaluate((id) => { location.hash = `#chat=${encodeURIComponent(id)}` }, id); await page.waitForSelector('#chat:not([hidden]) .row'); await page.waitForTimeout(500) }
  const field = () => page.inputValue('#chat-text'), settle = () => page.waitForTimeout(400)
  const cards = () => page.evaluate(() => [...document.querySelectorAll('#chat .att.task')].map((e) => e.dataset.task.replace('t-demo-', '')))
  const at = () => page.evaluate(() => decodeURIComponent(location.hash))
  const sheet = async () => { await page.tap('#chat .tasks-pill'); await page.waitForSelector('.sheet .tk-chat .card'); await settle() }
  const add = (id) => page.tap(`.sheet [data-act="tk-add"][data-task="t-demo-${id}"]`)
  await demoChat('c-flaky', false); await settle() // its agent asks, which takes one message
  const flaky = await cardId('c-flaky')
  await go(flaky)
  // "webhooks" was asked in another chat: that is where Resume takes it from the Tasks tab.
  await sheet(); await page.tap('.sheet .card[data-task="t-demo-webhooks"]'); await page.waitForSelector('#task:not([hidden]) .tk-title'); await settle()
  await page.tap('#task [data-act="tk-resume"]'); await page.waitForSelector('#chat:not([hidden]) .att.task'); await settle()
  ok(await at() === `#chat=${flaky}` && await field() === '' && (await cards()).join() === 'webhooks', `${tag}: Resume from a task opened in a chat stays there, with a card and an empty field (${await at()}, ${await cards()})`)
  await page.goBack(); await page.waitForTimeout(500)
  ok(!(await at()).startsWith('#task'), `${tag}: and Back from the chat does not go to the task again`)
  await go(flaky)
  await page.fill('#chat-text', look.width === 320 ? 'Esta já terminou?' : 'Is this one finished?'); await settle(); await shot('one')
  await sheet()
  ok(await page.evaluate(() => [...document.querySelectorAll('.sheet .tk-add')].filter((b) => b.getAttribute('aria-pressed') === 'true').map((b) => b.dataset.task).join()) === 't-demo-webhooks' && await fitsAll(page), `${tag}: the chat's sheet says which task is on the message`)
  await shot('sheet')
  await add('flaky'); await settle()
  ok((await cards()).join() === 'webhooks,flaky' && !await page.evaluate(() => document.querySelector('#sheet-layer').hidden), `${tag}: a tap adds another without leaving (${await cards()})`)
  await add('webhooks'); await settle(); ok((await cards()).join() === 'flaky', `${tag}: a second tap takes it off`)
  await add('webhooks'); await settle(); await page.goBack(); await settle()
  // What a card sends, before sending.
  await page.tap('#chat .att.task .at-open'); await page.waitForSelector('.sheet .tk-record'); await settle()
  const peek = await page.evaluate(() => document.querySelector('.sheet .tk-record').textContent)
  ok(/ · tr-t-demo-flaky\]\n/.test(peek) && peek.endsWith('[tr-t-demo-flaky]') && await fitsAll(page), `${tag}: a tap on a card shows its record`)
  await shot('record'); await page.goBack(); await settle()
  // Kept: saved for later and back, then a reload, and in the full-screen editor.
  await page.tap('#chat [data-c="save-later"]'); await settle()
  ok(!(await cards()).length && await field() === '', `${tag}: Save for later takes the cards with the words`)
  await page.tap('#chat .later-pill'); await page.waitForSelector('.sheet .later-row'); await settle(); await page.tap('.sheet [data-act="chat-later-back"]'); await settle()
  ok((await cards()).join() === 'flaky,webhooks', `${tag}: and brings them back`)
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#chat .att.task'); await settle()
  ok((await cards()).join() === 'flaky,webhooks' && (await field()).length > 5, `${tag}: a reload keeps them`)
  // A task that is not this chat's, resumed from the Tasks tab, goes where it always did.
  await openTask(page, 'filters'); await page.tap('#task [data-act="tk-resume"]'); await page.waitForSelector('#chat .att.task'); await settle()
  ok((await at()).endsWith('c-filters') && (await cards()).join() === 'filters', `${tag}: from the Tasks tab, Resume goes to the task's own chat`)
  await page.tap('#chat .att.task [data-c="unattach"]'); await settle()
  ok(!(await cards()).length && !await page.evaluate(() => (localStorage.getItem('ab.chat-drafts') || '').includes('t-demo-filters')), `${tag}: ✕ takes it off the draft too`)
  // Too long: said plainly, and nothing leaves the field.
  await go(flaky)
  const words = await field()
  await page.fill('#chat-text', 'x'.repeat(8000)); await settle(); await page.tap('#chat .cfield [data-c="send"]'); await settle()
  ok(/9000/.test(await page.evaluate(() => document.querySelector('#toast').textContent)) && (await field()).length === 8000 && !wire.some((m) => m.type === 'chat.send'), `${tag}: past the limit it says so and sends nothing`)
  await page.fill('#chat-text', words); await page.evaluate(() => { document.querySelector('#toast').hidden = true }); await settle()
  if (look.width === 390 && shots) { // three of them, for the picture
    await page.evaluate(() => { const d = JSON.parse(localStorage.getItem('ab.chat-drafts')), k = Object.keys(d).find((x) => x.endsWith('c-flaky')); d[k].attach.push({ task: 't-demo-checkout', name: 'Redesign the checkout in three steps', text: '' }); window._d = JSON.stringify(d) })
    const was = await page.evaluate(() => localStorage.getItem('ab.chat-drafts')), three = await page.evaluate(() => window._d)
    const put = async (v) => { await page.evaluate(([a, b]) => { localStorage.setItem('ab.chat-drafts', b); dispatchEvent(new StorageEvent('storage', { key: 'ab.chat-drafts', oldValue: a, newValue: b })) }, [await page.evaluate(() => localStorage.getItem('ab.chat-drafts')), v]); await settle() }
    await put(three); await shot('three'); await put(was)
  }
  // Sent: his words, then a record for each card on the wire; on screen, his words and the cards.
  await page.tap('#chat .cfield [data-c="send"]'); await page.waitForTimeout(1500)
  const sent = wire.find((m) => m.type === 'chat.send')?.text || ''
  ok(sent.startsWith(`${words}\n\n[`) && ['flaky', 'webhooks'].every((id) => sent.split(`tr-t-demo-${id}]`).length === 3) && sent.length <= 9000, `${tag}: the agent gets his words and both records (${sent.length} characters)`)
  const bubble = await page.evaluate(() => { const b = [...document.querySelectorAll('#chat .row.r-user .bubble')].at(-1); return { words: b.querySelector('.md')?.textContent.trim(), cards: [...b.querySelectorAll('.chip-task')].map((c) => c.dataset.task), raw: b.textContent.includes('tr-t-demo'), wide: b.scrollWidth > b.clientWidth } })
  ok(bubble.words === words && bubble.cards.join() === 't-demo-flaky,t-demo-webhooks' && !bubble.raw && !bubble.wide && !(await cards()).length && await field() === '', `${tag}: the chat shows his words and two cards (${JSON.stringify(bubble)})`)
  await shot('sent')
  await page.tap('#chat .chip-task[data-task="t-demo-webhooks"]'); await page.waitForSelector('#task:not([hidden]) .tk-title'); await settle()
  ok((await at()) === '#task=t-demo-webhooks', `${tag}: a card opens its task`)
  await page.goBack(); await page.waitForSelector('#chat:not([hidden]) .row'); await settle()
  await ctx.close()
}
{ // Tasks off: the cards leave the message and the chat, and come back with it.
  const { ctx, page } = await open(browser, { width: 390 }), tag = 'tasks on a message, off'
  const flip = async () => { await page.goto(`${base}/#settings/tasks`); await page.waitForSelector('#settings [data-act="tasks-on"]'); await page.waitForTimeout(400); await page.click('#settings [data-act="tasks-on"]'); await page.waitForTimeout(700); await page.goto(`${base}/`); await page.waitForSelector('#items .card') }
  const seen = async () => { await page.evaluate(() => { const c = [...document.querySelectorAll('.card')].find((c) => c.dataset.id.endsWith('c-flaky')); location.hash = `#chat=${encodeURIComponent(c.dataset.id)}` }); await page.waitForSelector('#chat:not([hidden]) .row'); await page.waitForTimeout(600); return page.evaluate(() => ({ cards: document.querySelectorAll('#chat .att.task').length, sent: document.querySelectorAll('#chat .chip-task').length, send: !!document.querySelector('#chat .cfield [data-c="send"]:not(:disabled)') })) }
  await openTasks(page); await openTask(page, 'flaky'); await page.tap('#task [data-act="tk-resume"]'); await page.waitForSelector('#chat .att.task'); await page.waitForTimeout(500)
  await flip(); const off = await seen()
  await flip(); const on = await seen()
  ok(off.cards + off.sent === 0 && !off.send && on.cards === 1 && on.sent > 0 && on.send, `${tag}: no card, and nothing to send, until it is on again (${JSON.stringify([off, on])})`)
  await ctx.close()
}
// All saved messages as one: the oldest first, a task on two of them once, and the field keeps what it holds. Refused, the list stays whole.
for (const look of [{ width: 390 }, { width: 390, dark: true }, { width: 320 }]) {
  const { ctx, page } = await open(browser, look), tag = `send all saved ${look.width}px ${look.dark ? 'dark' : 'light'}`, wire = []
  let refuse = false
  await page.routeWebSocket(/\/ws$/, (ws) => { const server = ws.connectToServer(); server.onMessage((m) => ws.send(m)); ws.onMessage((m) => { const j = JSON.parse(m); wire.push(j); if (refuse && j.type === 'chat.send') return ws.send(JSON.stringify({ type: 'reply', id: j.id, ok: false, error: { code: 'x', message: 'refused here' } })); server.send(m) }) })
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#items .card')
  await demoChat('c-flaky', false)
  const settle = () => page.waitForTimeout(400), pill = () => page.evaluate(() => { const e = document.querySelector('#chat .later-pill'); return e.hidden ? null : e.textContent.trim() })
  await page.evaluate(() => { location.hash = `#chat=${encodeURIComponent([...document.querySelectorAll('.card')].find((c) => c.dataset.id.endsWith('c-flaky')).dataset.id)}` }); await page.waitForSelector('#chat .tasks-pill:not([hidden])'); await settle()
  const pt = await page.evaluate(() => document.documentElement.lang.startsWith('pt')), [one, two, kept] = pt ? ['Veja os limites de reembolso antes de mexer nos totais', 'E avise quando os testes passarem', 'ainda pensando'] : ['Check the refund limits before touching the totals', 'And tell me when the tests pass', 'still thinking']
  const save = async (text, ids) => {
    await page.fill('#chat-text', text); await page.tap('#chat .tasks-pill'); await page.waitForSelector('.sheet .tk-add'); await settle()
    for (const id of ids) await page.tap(`.sheet .tk-add[data-task="t-demo-${id}"]`)
    await page.goBack(); await settle(); await page.tap('#chat [data-c="save-later"]'); await settle()
  }
  const sheet = async () => { await page.tap('#chat .later-pill'); await page.waitForSelector('.sheet .later-row'); await settle() }
  await save(one, ['flaky']); await sheet()
  ok(!await page.$('.sheet [data-act="chat-later-send"]'), `${tag}: no button with one saved`)
  await page.goBack(); await settle()
  await save(two, ['flaky', 'webhooks']); await page.fill('#chat-text', kept); await sheet()
  await page.evaluate(() => { document.querySelector('#toast').hidden = true }); ok(await fitsAll(page), `${tag}: the sheet fits`)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-later-send-${look.width === 390 ? '' : '320-'}${look.dark ? 'dark' : 'light'}.png` })
  refuse = true; await page.tap('.sheet [data-act="chat-later-send"]'); await page.waitForTimeout(700)
  ok(await pill() === '2' && await page.evaluate(() => document.querySelector('#toast').textContent.includes('refused here') && !document.querySelector('#chat .bubble.pending')), `${tag}: refused, he is told and the list stays whole`)
  refuse = false; await sheet(); await page.tap('.sheet [data-act="chat-later-send"]'); await page.waitForTimeout(1500)
  const sent = wire.filter((m) => m.type === 'chat.send').at(-1).text
  const last = await page.evaluate(() => { const b = [...document.querySelectorAll('#chat .row.r-user .bubble')].at(-1); return { words: [...b.querySelectorAll('.md p')].map((p) => p.textContent), cards: b.querySelectorAll('.chip-task').length } })
  ok(sent.startsWith(`${one}\n\n${two}\n\n[`) && sent.split('tr-t-demo-flaky]').length === 3 && last.words.join('|') === `${one}|${two}` && last.cards === 2, `${tag}: one message with both, the oldest first, and each task once (${JSON.stringify(last)})`)
  ok(await pill() === null && await page.inputValue('#chat-text') === kept, `${tag}: the list is empty, the pill gone, and the field as it was`)
  await ctx.close()
}
// A real host holds the reply to an idle chat's send until its agent took the message: the copy is in the chat long
// before, and the reply can be a time-out or never come (the app closed meanwhile). A send that never got there stays.
{
  const { ctx, page } = await open(browser, { width: 390 }), tag = 'send all saved, the reply'
  let reply = 'ok', held = null
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    ws.onMessage((m) => { const j = JSON.parse(m); if (j.type === 'chat.send') { held = j.id; if (reply === 'unsent') return } server.send(m) })
    server.onMessage((m) => {
      const j = JSON.parse(m)
      if (j.type !== 'reply' || j.id !== held || reply === 'ok') return ws.send(m)
      held = null
      if (reply === 'late') setTimeout(() => ws.send(JSON.stringify({ type: 'reply', id: j.id, ok: false, error: { code: 'runtime_timeout', message: 'Timed out waiting for agentSession.send.' } })), 1200)
    })
  })
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#items .card')
  const settle = (ms = 400) => page.waitForTimeout(ms), pill = () => page.evaluate(() => { const e = document.querySelector('#chat .later-pill'); return e.hidden ? null : e.textContent.trim() })
  const sendTwo = async (n) => {
    for (const text of [`first of pair ${n}`, `second of pair ${n}`]) { await page.fill('#chat-text', text); await page.tap('#chat [data-c="save-later"]'); await settle() }
    await page.tap('#chat .later-pill'); await page.waitForSelector('.sheet [data-act="chat-later-send"]'); await settle()
    await page.tap('.sheet [data-act="chat-later-send"]')
  }
  const restart = async () => { await page.goto(`${base}/`); await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#items .card'); await openChat(page) }
  await openChat(page)
  reply = 'late'; await sendTwo(1); await settle(2500)
  const late = { pill: await pill(), toast: await page.evaluate(() => document.querySelector('#toast').textContent) }
  ok(late.pill === null && !late.toast.includes('Timed out'), `${tag}: a time-out after the copy arrived: the list is empty and nothing says it failed (${JSON.stringify(late)})`)
  await page.evaluate(() => localStorage.removeItem('ab.chat-later'))
  reply = 'lost'; await sendTwo(2); await settle(1500); await restart()
  ok(await pill() === null, `${tag}: none ever, and the app closed: the list is empty once the chat opens again (${await pill()})`)
  await page.evaluate(() => localStorage.removeItem('ab.chat-later'))
  reply = 'unsent'; await sendTwo(3); await settle(); await restart()
  await page.tap('#chat .later-pill'); await page.waitForSelector('.sheet .later-row'); await settle()
  ok(await pill() === '2' && !!await page.$('.sheet [data-act="chat-later-send"]'), `${tag}: never got there, the app closed: the list is whole, with Send all again`)
  await ctx.close()
}

// An answer half given (a choice, a note to go with a decline) is still there after leaving the chat and coming back; a
// permission's long choice wraps inside its button; a visual's script that uses the browser's storage runs.
{
  const { ctx, page } = await open(browser, { width: 360 })
  const tag = 'half an answer 360px'
  await openChat(page)
  await page.locator('#chat .row.r-question .choice').first().tap(); await page.waitForTimeout(200)
  await page.locator('#chat textarea.decline-words').first().fill('not that branch'); await page.waitForTimeout(200)
  const state = () => page.evaluate(() => ({ on: document.querySelector('#chat .row.r-question .choice')?.classList.contains('on'), words: document.querySelector('#chat textarea.decline-words')?.value }))
  const before = await state()
  await page.goBack(); await page.waitForTimeout(400)
  const left = await page.evaluate(() => document.querySelector('#chat').hidden)
  await openChat(page)
  const after = await state()
  ok(before.on && before.words === 'not that branch' && left && after.on && after.words === before.words, `${tag}: the choice and the note are kept after leaving the chat (${JSON.stringify(after)})`)
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#chat textarea.decline-words')
  const again = await state()
  ok(again.on && again.words === before.words, `${tag}: and after the app closes and opens (${JSON.stringify(again)})`)
  const long = await page.evaluate(() => {
    const b = document.querySelector('#chat .prompt .acts.opts .btn')
    b.textContent = 'Yes, and don’t ask again for commands that start with git push in /home/me/projects/' + 'checkout-'.repeat(12)
    const r = b.getBoundingClientRect(), box = b.closest('.prompt').getBoundingClientRect()
    return { shown: r.height > 0, inside: r.left >= box.left && r.right <= box.right, fits: b.scrollHeight <= b.clientHeight + 1 && b.scrollWidth <= b.clientWidth + 1 }
  })
  // The note typed above hides the choices: clear it to measure them.
  if (!long.shown) { await page.locator('#chat textarea.decline-words').first().fill(''); await page.waitForTimeout(200) }
  const fits = long.shown ? long : await page.evaluate(() => {
    const b = document.querySelector('#chat .prompt .acts.opts .btn'), r = b.getBoundingClientRect(), box = b.closest('.prompt').getBoundingClientRect()
    return { shown: r.height > 0, inside: r.left >= box.left && r.right <= box.right, fits: b.scrollHeight <= b.clientHeight + 1 && b.scrollWidth <= b.clientWidth + 1 }
  })
  ok(fits.shown && fits.inside && fits.fits, `${tag}: a permission's long choice wraps inside its button (${JSON.stringify(fits)})`)
  if (shots) await page.screenshot({ path: `${shots}/phone-prompt-long.png` })
  const stored = await page.evaluate(() => new Promise((done) => {
    const f = document.createElement('iframe')
    f.setAttribute('sandbox', 'allow-scripts')
    addEventListener('message', (e) => { if (e.source === f.contentWindow && e.data?.stored) done(e.data.stored) })
    setTimeout(() => done(null), 5000)
    f.src = `/chat/visual?key=${encodeURIComponent(new URLSearchParams(location.hash.slice(1)).get('chat') || document.querySelector('.card')?.dataset.id)}&file=storage.html`
    document.body.append(f)
  }))
  ok(stored === '122null', `${tag}: a visual's script can use localStorage (${stored})`)
  await ctx.close()
}

// The Queued list (360 px): Delete sits on the far side from Send now, their touch targets apart; Delete takes two taps
// within 3 s, as Clear. Send now steers the message into the running turn: it leaves the list and shows in the
// transcript as the person's message at once (dimmed), then as the host's copy (held back here 1.5 s). Last, as the
// demo's queued message is gone after it.
for (const dark of [false, true]) {
  const { ctx, page } = await open(browser, { width: 360, dark })
  const tag = `queued 360px ${dark ? 'dark' : 'light'}`
  await openChat(page)
  const geo = await page.evaluate(() => {
    const q = document.querySelector('#chat .queued .q'), r = (s) => q.querySelector(s).getBoundingClientRect()
    const d = r('[data-c="unqueue"]'), s = r('[data-c="sendqueued"]')
    return { gap: Math.max(s.left - d.right, d.left - s.right), size: [d.width, d.height, s.width, s.height], fits: q.scrollWidth <= q.clientWidth && q.getBoundingClientRect().right <= innerWidth }
  })
  ok(geo.gap >= 24 && geo.size.every((n) => n >= 36) && geo.fits, `${tag}: Delete and Send now are apart (${Math.round(geo.gap)} px), 36 px targets, the row fits`)
  const del = () => page.evaluate(() => { const b = document.querySelector('#chat .queued [data-c="unqueue"]'); return b ? { armed: b.classList.contains('armed'), label: b.getAttribute('aria-label'), color: getComputedStyle(b).color } : null })
  const d0 = await del()
  await page.tap('#chat .queued [data-c="unqueue"]'); await page.waitForTimeout(300)
  const d1 = await del()
  ok(d1?.armed && d1.label !== d0.label && /Tap again to delete|Toque de novo para apagar/.test(d1.label) && d1.color !== d0.color, `${tag}: the first tap on Delete arms it (red, "${d1?.label}") and keeps the message`)
  if (shots) await page.screenshot({ path: `${shots}/phone-queued-delete-${dark ? 'dark' : 'light'}.png` })
  await page.waitForTimeout(1300) // a working chat redraws every second: it stays armed
  ok((await del())?.armed, `${tag}: Delete stays armed through a redraw`)
  await page.waitForTimeout(2000)
  ok((await del())?.armed === false && (await del()).label === d0.label, `${tag}: Delete disarms after 3 s`)
  await page.tap('#chat .queued [data-c="unqueue"]'); await page.waitForTimeout(200)
  await page.tap('#chat .queued [data-c="unqueue"]'); await page.waitForTimeout(600)
  ok(await del() === null, `${tag}: a second tap within 3 s deletes it`)
  await ctx.close()
}
{
  const ctx = await browser.newContext({ viewport: { width: 360, height: 800 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2 })
  const page = await ctx.newPage()
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    server.onMessage((m) => { if (String(m).includes('orca:steer-')) setTimeout(() => ws.send(m), 1500); else ws.send(m) })
    ws.onMessage((m) => server.send(m))
  })
  await page.goto(base, { waitUntil: 'networkidle' })
  await page.waitForSelector('#items > *', { timeout: 15000 })
  const tag = 'queued Send now'
  await openChat(page)
  const text = 'Also mention the crash in the changelog.'
  const seen = () => page.evaluate((text) => ({ queued: [...document.querySelectorAll('#chat .queued .q')].some((q) => q.textContent.includes(text)),
    rows: [...document.querySelectorAll('#chat .rows .r-user')].filter((r) => r.textContent.includes(text)).map((r) => ({ id: r.dataset.row, dim: !!r.querySelector('.bubble.pending') })) }), text)
  await page.tap('#chat .queued [data-c="sendqueued"]'); await page.waitForTimeout(400)
  const s1 = await seen()
  ok(!s1.queued && s1.rows.length === 1 && s1.rows[0].dim, `${tag}: the message leaves the list and shows at once as the person's message, dimmed (${JSON.stringify(s1.rows)})`)
  await page.waitForTimeout(2000)
  const s2 = await seen()
  ok(!s2.queued && s2.rows.length === 1 && s2.rows[0].id === 'orca:steer-qm1' && !s2.rows[0].dim, `${tag}: the host's copy (in the running turn) replaces it, once (${JSON.stringify(s2.rows)})`)
  if (shots) await page.screenshot({ path: `${shots}/phone-queued-steered.png` })
  await ctx.close()
}

// @ mentions (chat.js, lib.js mention*): typing `@` lists Agents, Bots and Files; a pick is a chip in the field (one unit
// for Backspace) and its text in what is sent; a bot's chats one level down; sent messages show the chips again.
for (const dark of [false, true]) {
  const { ctx, page } = await open(browser, { width: 390, dark })
  const m = dark ? 'dark' : 'light', tag = `mentions ${m}`
  await openChat(page)
  await page.evaluate(() => localStorage.removeItem('ab.mention-recent'))
  const field = () => page.evaluate(() => document.querySelector('#chat-text').value)
  const menu = () => page.evaluate(() => { const b = document.querySelector('#chat .mention-menu')
    return { shown: !b.hidden, groups: [...b.querySelectorAll('.eyebrow')].map((e) => e.textContent), rows: [...b.querySelectorAll('.mpick .mn')].map((r) => r.textContent) } })
  const tapRow = (text) => page.locator('#chat .mention-menu .mrow').filter({ has: page.locator('.mn', { hasText: new RegExp(`^${text}$`) }) }).locator('.mpick').tap()
  await page.tap('#chat-text')
  await page.keyboard.type('Ask @'); await page.waitForTimeout(900)
  const m0 = await menu()
  ok(m0.shown && m0.groups.length === 3, `${tag}: @ lists Agents, Bots and Files (${m0.groups.join(', ')})`)
  ok(await page.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth), `${tag}: no sideways scroll with the list open`)
  const faces = await page.evaluate(async () => Promise.all([...document.querySelectorAll('#chat svg.amark')].map(async (s) => ({ tile: s.querySelector('rect').getAttribute('fill'),
    loaded: (await Promise.all([...s.querySelectorAll('image')].map((i) => { const p = new Image(); p.src = i.getAttribute('href'); return p.decode().then(() => 1, () => 0) }))).join('') }))))
  ok(faces.map((f) => f.tile + f.loaded).join() === '#1f212611,#c9b8e81,#1f212611', `${tag}: a bot's message and the @ list show its mascot on its tile, with the rim on a dark one (${JSON.stringify(faces)})`)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-mentions-${m}.png` })
  await page.keyboard.type('cart tot'); await page.waitForTimeout(300)
  const m1 = await menu()
  ok(m1.groups.length === 1 && m1.rows.some((r) => r.startsWith('Cart totals')), `${tag}: words typed find an agent by their starts (${m1.rows.join(', ')})`)
  await tapRow('Cart totals'); await page.waitForTimeout(300)
  ok(await field() === 'Ask @Cart totals ' && !(await menu()).shown && await page.evaluate(() => document.activeElement?.id === 'chat-text'), `${tag}: a pick puts its label in the field, closes the list and keeps the keyboard`)
  ok(await page.evaluate(() => document.querySelector('#chat .ta-marks .mention')?.textContent === '@Cart totals'), `${tag}: the field draws the pick as a chip`)
  await page.keyboard.press('Backspace'); await page.keyboard.press('Backspace'); await page.waitForTimeout(200)
  ok(await field() === 'Ask ', `${tag}: Backspace into a chip removes it whole`)
  await page.keyboard.type('@cart'); await page.waitForTimeout(300); await tapRow('Cart totals'); await page.waitForTimeout(200)
  await page.keyboard.type('and @res'); await page.waitForTimeout(300)
  const m2 = await page.evaluate(() => [...document.querySelectorAll('#chat .mention-menu .mrow')].map((r) => ({ t: r.querySelector('.mn').textContent, s: r.querySelector('.ms')?.textContent || '', chats: !!r.querySelector('[data-c="mention-chats"]') })))
  const res = m2.find((r) => r.t === 'Researcher')
  ok(res && res.s.includes(':') && res.chats, `${tag}: a bot shows what it is for and offers its chats (${res?.s})`)
  await page.locator('#chat .mention-menu .mrow').filter({ has: page.locator('.mn', { hasText: /^Researcher$/ }) }).locator('[data-c="mention-chats"]').tap()
  await page.waitForTimeout(500)
  const m3 = await menu()
  ok(m3.rows.length === 3 && await page.evaluate(() => !!document.querySelector('#chat .mention-menu .mhead')), `${tag}: a bot's chats, one level down (${m3.rows.length})`)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-mention-chats-${m}.png` })
  await tapRow("Summarise this week's changelog"); await page.waitForTimeout(200)
  await page.keyboard.type('in @totals'); await page.waitForTimeout(700)
  await page.locator('#chat .mention-menu .mrow').filter({ has: page.locator('.ms', { hasText: /^src\/checkout$/ }) }).locator('.mpick').tap()
  await page.waitForTimeout(300)
  ok(await field() === "Ask @Cart totals and @Researcher › Summarise this week's changelog in @src/checkout/totals.ts ", `${tag}: a bot's chat is a chip, a file goes in as @path (${await field()})`)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-mention-field-${m}.png` })
  const sent = 'Ask @Cart totals (orca_session_id:c-cart) and [Bot: Researcher](bot-chat:bot-researcher/b-res-log) in @src/checkout/totals.ts '
  await page.tap('#chat .cfield [data-c="copy-all"]'); await page.waitForTimeout(300)
  ok(await page.evaluate(() => navigator.clipboard.readText()) === sent, `${tag}: Copy all copies what is sent, mentions as their tokens`)
  await page.waitForTimeout(500)
  ok(await page.evaluate(() => JSON.stringify(JSON.parse(localStorage.getItem('ab.chat-drafts') || '{}'))).then((d) => d.includes('orca_session_id:c-cart')), `${tag}: the draft keeps the mention`)
  await page.tap('#chat .cfield [data-c="send"]'); await page.waitForTimeout(1500)
  const chips = await page.evaluate(() => [...[...document.querySelectorAll('#chat .rows .r-user')].at(-1).querySelectorAll('.mention')].map((c) => [c.textContent, c.title]))
  ok(chips.length === 2 && chips[0][1] === 'orca_session_id:c-cart' && chips[1][0].startsWith('@Researcher ›'), `${tag}: the sent message shows the chips again (${JSON.stringify(chips)})`)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-mention-sent-${m}.png` })
  await ctx.close()
}

// `@` offers the bots of the computers paired with the chat's too: found by name, with their computer on the row and no
// chats to pick, a chip in the field and in the sent message, and Orca's address for that computer in what is sent.
for (const look of [{ width: 390 }, { width: 390, dark: true }, { width: 320 }]) {
  const { ctx, page } = await open(browser, { dark: false, ...look })
  const m = `${look.width === 390 ? '' : `${look.width}-`}${look.dark ? 'dark' : 'light'}`, tag = `another computer's bot ${m}`
  await openChat(page)
  const row = page.locator('#chat .mention-menu .mrow').filter({ has: page.locator('.mn', { hasText: /^Release Watcher$/ }) })
  await page.tap('#chat-text')
  await page.keyboard.type('@')
  await row.waitFor({ timeout: 5000 })
  await page.evaluate(() => { const b = document.querySelector('#chat .mention-menu'); b.scrollTop = b.querySelectorAll('.eyebrow')[1].offsetTop - b.offsetTop })
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-mention-peers-${m}.png` })
  await page.keyboard.type('release w')
  await page.waitForFunction(() => document.querySelectorAll('#chat .mention-menu .mrow').length === 1, null, { timeout: 5000 })
  ok((await row.locator('.ms').textContent()).startsWith('Build server · ') && await row.locator('[data-c="mention-chats"]').count() === 0, `${tag}: found by name, with its computer, without its chats`)
  ok(await page.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth), `${tag}: no sideways scroll`)
  await row.locator('.mpick').tap()
  await page.keyboard.type('what is in 2.4?')
  ok(await page.evaluate(() => document.querySelector('#chat .ta-marks .mention')?.textContent) === '@Release Watcher', `${tag}: the pick is a chip in the field`)
  await page.tap('#chat .cfield [data-c="copy-all"]'); await page.waitForTimeout(300)
  const sent = await page.evaluate(() => navigator.clipboard.readText())
  ok(sent === '[Bot: Release Watcher](bot:bot-release@env-1) what is in 2.4?', `${tag}: sent as Orca addresses it (${sent})`)
  await page.tap('#chat .cfield [data-c="send"]')
  await page.waitForFunction(() => [...document.querySelectorAll('#chat .rows .r-user')].at(-1)?.querySelector('.mention')?.textContent === '@Release Watcher', null, { timeout: 5000 }).catch(() => {})
  ok(await page.evaluate(() => [...document.querySelectorAll('#chat .rows .r-user')].at(-1).textContent.includes('@Release Watcher what is in 2.4?')), `${tag}: the sent message shows its chip`)
  if (shots) { await page.waitForTimeout(3000); await page.screenshot({ path: `${shots}/phone-chat-mention-peer-sent-${m}.png` }) } // after the Copied toast
  await ctx.close()
}

// A sent message stays under the top of the view while its reply streams in below (chat.js pinSent): the turn is played by
// the page's own socket, so nothing reaches the demo. Also the reply's end that waits for its words (a bare list mark), the
// words' place when the turn ends, a prompt that takes the view, and a notice folded to its name.
for (const dark of [false, true]) {
  const { ctx, page } = await open(browser, { width: 390, dark })
  const m = dark ? 'dark' : 'light', tag = `sent message ${m}`
  let toPage = null
  await page.routeWebSocket(/\/ws$/, (ws) => { const server = ws.connectToServer(); server.onMessage((x) => ws.send(x)); toPage = ws
    ws.onMessage((x) => { let j; try { j = JSON.parse(x) } catch {} if (j?.type === 'chat.send') return ws.send(JSON.stringify({ type: 'reply', id: j.id, ok: true, result: {} })); server.send(x) }) })
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#items > *', { timeout: 15000 })
  const pt = await page.evaluate(() => document.documentElement.lang.startsWith('pt'))
  const key = await page.evaluate(() => [...document.querySelectorAll('.card')].find((c) => c.dataset.id.endsWith('c-hooks')).dataset.id)
  await page.evaluate((id) => { location.hash = `#chat=${encodeURIComponent(id)}` }, key)
  await page.waitForSelector('#chat .row.r-limit', { timeout: 10000 }); await page.waitForTimeout(600)
  const now = Date.now()
  const it = (id, seq, kind, more) => ({ id, seq, idx: 0, rev: ++it.rev, at: now, kind, sub: false, ...more }); it.rev = 1
  const frame = async (items, working) => { toPage.send(JSON.stringify({ type: 'chat.frame', key, items, removed: [], working })); await page.waitForTimeout(300) }
  const place = () => page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'), top = s.getBoundingClientRect().top, y = (e) => e ? Math.round(e.getBoundingClientRect().top - top) : null
    const rows = [...s.querySelectorAll('.rows > .row')], reply = rows.findLast((r) => r.classList.contains('r-reply'))
    return { sent: y(rows.findLast((r) => r.classList.contains('r-user'))), words: y(reply?.querySelector('.md')), after: rows.slice(-2).map((r) => r.className.split(' ')[1]).join(), text: reply?.querySelector('.md')?.textContent,
      below: Math.round(s.scrollHeight - s.scrollTop - s.clientHeight), jump: !document.querySelector('#chat .jump').classList.contains('hide') } })
  const send = async (text) => { await page.fill('#chat-text', text); await page.tap('#chat .cfield [data-c="send"]'); await page.waitForTimeout(500) }

  await send('How does the retry work?')
  let p = await place()
  ok(Math.abs(p.sent - 12) <= 1 && p.below <= 2, `${tag}: Send puts the message under the top of the view (${p.sent} px)`)
  const turn = (more) => it('pin-t', 301, 'turn', { startedAt: now, state: 'running', turnId: 'pin-run', ...more }), reply = (text) => it('pin-a', 302, 'message', { role: 'assistant', turn: 'pin-t', text })
  await frame([it('pin-u', 300, 'message', { role: 'user', text: 'How does the retry work?' }), turn(), reply('It waits, then tries again:\n\n- ')], true)
  p = await place()
  ok(Math.abs(p.sent - 12) <= 1 && p.after === 'r-reply,r-steps' && !/-\s*$/.test(p.text), `${tag}: the reply starts under it, "Working for" below the reply, no bare list mark (${JSON.stringify(p)})`)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-sent-${m}.png` })
  const long = Array.from({ length: 40 }, (_, i) => `- Try ${i + 1} waits twice as long as the one before it, up to a minute.`).join('\n')
  await frame([reply(`It waits, then tries again:\n\n${long}`)], true)
  const q = await place()
  ok(q.sent === p.sent && q.words === p.words && q.below > 300 && q.jump, `${tag}: a reply longer than the view leaves both where they are (${JSON.stringify([q.sent, q.words, q.below])})`)
  await frame([turn({ state: 'completed', endedAt: now + 9000 })], false)
  p = await place()
  ok(p.sent === q.sent && p.words === q.words, `${tag}: the words stay put when the turn ends (${p.words} px)`)
  await page.tap('#chat .jump'); await page.waitForTimeout(1200)
  ok((await place()).below <= 1, `${tag}: the jump button goes to the latest`)

  // A question in the turn takes the view: what waits on the person is never left below it.
  await send('And then?')
  await frame([it('pin-u2', 310, 'message', { role: 'user', text: 'And then?' }), it('pin-t2', 311, 'turn', { startedAt: now, state: 'running', turnId: 'pin-run-2' }), it('pin-a2', 312, 'message', { role: 'assistant', turn: 'pin-t2', text: long }),
    it('pin-q', 313, 'question', { turn: 'pin-t2', resolution: 'pending', questions: [{ id: 'q', question: 'Go on?', multiSelect: false, freeText: false, options: [{ id: 'y', label: 'Yes' }] }] })], true)
  const asked = await page.evaluate(() => { const q = document.querySelector('#chat .row.r-question:last-of-type').getBoundingClientRect(), s = document.querySelector('#chat .chat-scroll').getBoundingClientRect(); return q.top >= s.top && q.bottom <= s.bottom })
  ok(asked && (await place()).after.endsWith('r-question'), `${tag}: a question, after the words before it, brings itself into view`)

  await frame([it('pin-n', 320, 'status', { text: 'Unknown key "modle" in config.toml', notice: 'configuration' }), it('pin-s', 321, 'status', { text: 'The earlier session could not be reopened.', notice: 'sessionNotRestored' })], true)
  const notes = () => page.evaluate(() => [...document.querySelectorAll('#chat .row.r-notice')].map((r) => ({ label: r.querySelector('.dl').textContent, open: r.querySelector('.note')?.textContent ?? null, h: r.querySelector('button').offsetHeight, fits: r.scrollWidth <= r.clientWidth })))
  let n = await notes()
  ok(n.length === 2 && n.every((x) => x.open === null && x.h >= 44 && x.fits) && n[0].label === (pt ? 'Aviso de configuração do Codex' : 'Codex configuration warning'), `${tag}: notices show folded to their names (${n.map((x) => x.label).join(' | ')})`)
  await page.tap('#chat .row.r-notice button'); await page.waitForTimeout(200)
  n = await notes()
  ok(n[0].open?.includes('modle') && n[1].open === null, `${tag}: a tap opens the notice's own words`)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-notices-${m}.png` })
  await ctx.close()
}

// The actions of a chat's image, from the viewer's ⋯: Download and Copy image, of the image on screen (after a swipe the second
// one's), of a photo the person sent too, from the phone's own copy (light: the computer gives no file by then) and from the
// computer (dark: the phone has no copy). A photo with another ending than its bytes is saved under the right one.
for (const dark of [false, true]) {
  const { ctx, page } = await open(browser, { width: dark ? 390 : 320, dark })
  const m = dark ? 'dark' : 'light', tag = `image actions ${m}`
  const photo = '/home/me/.config/orca/agent-session-attachments/0b1c2d3e-0000-4000-a000-000000000001/Crash screenshot.png'
  const jpeg = await page.evaluate(async () => { const c = new OffscreenCanvas(64, 48); c.getContext('2d').fillRect(0, 0, 64, 48); return [...new Uint8Array(await (await c.convertToBlob({ type: 'image/jpeg' })).arrayBuffer())] })
  onMedia = (req, res) => req.url.includes('agent-session-attachments') && !!res.writeHead(200, { 'Content-Type': 'image/jpeg', 'X-Copy': 'aa' }).end(Buffer.from(jpeg))
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    ws.onMessage((x) => server.send(x))
    server.onMessage((x) => { let j; try { j = JSON.parse(x) } catch { return ws.send(x) }
      const items = j.type === 'chat.frame' && (j.page?.items || j.items), it = items && items.find((i) => i.kind === 'message' && i.role === 'user')
      if (it) it.images = [photo]
      ws.send(it ? JSON.stringify(j) : x) })
  })
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#items > *', { timeout: 15000 })
  const id = await openChat(page), pt = await page.evaluate(() => document.documentElement.lang.startsWith('pt'))
  const shows = (w) => page.waitForFunction((w) => { const i = document.querySelector('.viewer img'); return i?.complete && i.naturalWidth === w }, w, { timeout: 5000 }).then(() => true, () => false)
  const more = async () => { await page.click('.viewer [data-v="more"]'); await page.waitForSelector('.sheet [data-act="chat-img-dl"]', { timeout: 3000 }); await page.waitForTimeout(300) }
  const closed = () => page.waitForFunction(() => document.querySelector('#sheet-layer').hidden && history.state?.viewer, null, { timeout: 3000 })
  const download = async () => { await more(); const [dl] = await Promise.all([page.waitForEvent('download', { timeout: 5000 }).catch(() => null), page.click('.sheet [data-act="chat-img-dl"]')]); await closed()
    return dl && { name: dl.suggestedFilename(), size: fs.statSync(await dl.path()).size } }
  // The clipboard holds text first, so an image there is this copy's.
  const copy = async () => { await page.evaluate(() => navigator.clipboard.writeText('before')); await more(); await page.click('.sheet [data-act="chat-img-copy"]'); await closed()
    for (let n = 0; n < 30; n++) { const w = await page.evaluate(async () => { const [i] = await navigator.clipboard.read(); return i?.types.includes('image/png') ? (await createImageBitmap(await i.getType('image/png'))).width : 0 }); if (w) return w; await page.waitForTimeout(100) }
    return 0 }
  for (const b of await page.$$('#chat .rows [data-c="img"]')) { await b.scrollIntoViewIfNeeded(); await b.evaluate((b) => b.querySelector('img')?.decode()) }
  const kept = await page.waitForFunction(async (id) => (await keptMedia.ids(id)).size === 3, id, { timeout: 5000 }).then(() => true, () => false)
  ok(kept, `${tag}: the phone has a copy of the chat's three images`)
  if (dark) await page.evaluate(() => keptMedia.clear()); else filesDown = true
  await page.click('#chat .bubble [data-c="img"]')
  ok(await shows(64), `${tag}: a photo the person sent opens in the viewer`)
  let dl = await download()
  ok(dl?.name === 'Crash screenshot.png.jpg' && dl.size === jpeg.length, `${tag}: Download saves it whole, its name ending as its bytes call for (${JSON.stringify(dl)})`)
  if (dark) await page.evaluate(() => keptMedia.clear())
  let w = await copy()
  ok(w === 64, `${tag}: Copy image leaves a JPEG in the clipboard as a picture (${w} px wide)`)
  await page.click('.viewer [data-v="next"]'); await shows(480)
  const mid = await page.evaluate(() => { const r = document.querySelector('.viewer .stage').getBoundingClientRect(); return { x: r.x + r.width / 2, y: r.y + r.height / 2 } })
  await touchSwipe(page, { x: mid.x + 80, y: mid.y }, { x: mid.x - 80, y: mid.y }); await shows(300) // at 320 px, a swipe from 100 starts by the side button
  await more()
  const s = await page.evaluate(() => ({ title: document.querySelector('.sheet h2').textContent, rows: [...document.querySelectorAll('.sheet [data-act^="chat-img"], .sheet [data-act="copy"]')].map((b) => b.textContent.trim()), fits: document.documentElement.scrollWidth <= innerWidth }))
  ok(s.title === 'profiles-fixed.png' && s.rows.join() === (pt ? 'Baixar,Copiar imagem,Copiar caminho' : 'Download,Copy image,Copy path') && s.fits, `${tag}: after a swipe the sheet is the image's on screen (${JSON.stringify(s)})`)
  if (shots) await page.waitForFunction(() => document.querySelector('#toast').hidden, null, { timeout: 5000 })
  if (shots) for (const width of [320, 390]) { await page.setViewportSize({ width, height: 800 }); await page.waitForTimeout(200); await page.screenshot({ path: `${shots}/phone-image-actions-${m}${width === 320 ? '-320' : ''}.png` }) }
  await page.goBack(); await closed()
  dl = await download()
  ok(dl?.name === 'profiles-fixed.png', `${tag}: and so is what Download saves (${dl?.name})`)
  w = await copy()
  ok(w === 300, `${tag}: and what Copy image copies (${w} px wide)`)
  // Pasted into this app's own field it is an attachment (the upload needs the computer).
  filesDown = false; onMedia = null
  await page.goBack(); await page.waitForFunction(() => !document.querySelector('.viewer'))
  await page.focus('#chat-text'); await page.keyboard.press('ControlOrMeta+V')
  ok(await page.waitForSelector('#chat .att.ready img', { timeout: 8000 }).then(() => true, () => false), `${tag}: pasted into the field, it is attached`)
  await page.click('#chat .att [data-c="unattach"]')
  await ctx.close()
}

// The 0.0.78 small features: the viewer steps through the chat's images (a swipe at fit, the side buttons; a zoomed one
// pans), ↑ under a reply puts its start at the top, Return continues a list and keeps a code line's indent, hidden
// characters leave what goes into the field (with a word on why), /plan switches the mode before its words go, and
// "Search filters" shows its sign-in request as a card (Open opens the page and tells the agent; then "Opened…" with
// Open again, then "Sign-in finished"). Last, as /plan sends a message to the demo chat.
for (const dark of [false, true]) {
  const { ctx, page } = await open(browser, { width: 390, dark })
  const m = dark ? 'dark' : 'light', tag = `small features ${m}`
  const sent = []
  let signIn = 'pending'
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    const walk = (o, f) => { if (Array.isArray(o)) o.forEach((x) => walk(x, f)); else if (o && typeof o === 'object') { f(o); Object.values(o).forEach((x) => walk(x, f)) } }
    server.onMessage((msg) => { let j; try { j = JSON.parse(msg) } catch { return ws.send(msg) }
      if (j.type === 'chat.frame' && signIn !== 'pending') walk(j, (o) => { if (o.id === 'si1') Object.assign(o, { resolution: 'resolved', picked: ['open'], ...(signIn === 'finished' ? { urlFinished: true } : {}) }) })
      ws.send(JSON.stringify(j)) })
    ws.onMessage((msg) => { try { const j = JSON.parse(msg); if (/^chat\.(setOption|send|approve)$/.test(j.type)) sent.push(j) } catch {} server.send(msg) })
  })
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#items > *', { timeout: 15000 })
  const pt = await page.evaluate(() => document.documentElement.lang.startsWith('pt'))
  await openChat(page)
  // 1. The chat's images: two screenshots the agent read.
  const viewer = () => page.evaluate(() => { const v = document.querySelector('.viewer'), img = v?.querySelector('img'), b = (x) => v?.querySelector(`[data-v="${x}"]`)
    return v && { w: img.naturalWidth, title: v.querySelector('.vhead .title').textContent, prev: !!b('prev') && !b('prev').hidden, next: !!b('next') && !b('next').hidden, zoom: img.style.transform } })
  // A synthetic tap sent right after a swipe is sometimes swallowed by Chrome (the page sees pointerdown and pointerup but
  // no click, and nothing in the viewer can cause that), so repeat the tap until the state it should cause is there.
  const tapUntil = async (tap, state) => { for (let n = 0; n < 4; n++) { await tap(); if (await state()) return } }
  // Wait for the state a step asserts: the viewer shows the image of that width (a new src keeps the old image's
  // naturalWidth until the new one has loaded, so "an image is loaded" is not enough) and its title.
  const shows = (w, title, timeout = 5000) => page.waitForFunction(([w, title]) => { const v = document.querySelector('.viewer'), i = v?.querySelector('img')
    return i?.complete && i.naturalWidth === w && (!title || v.querySelector('.vhead .title').textContent === title) }, [w, title], { timeout }).then(() => true, () => false)
  ok(await page.evaluate(() => document.querySelectorAll('#chat .rows [data-c="img"]').length) === 2, `${tag}: the demo chat shows two images the agent read`)
  await page.evaluate(() => document.querySelector('#chat .rows [data-c="img"]').scrollIntoView({ block: 'center' }))
  await page.tap('#chat .rows [data-c="img"]'); await shows(480)
  let v = await viewer()
  ok(v?.w === 480 && !v.prev && v.next, `${tag}: the first image opens with a next button only (${JSON.stringify(v)})`)
  const mid = await page.evaluate(() => { const r = document.querySelector('.viewer .stage').getBoundingClientRect(); return { x: r.x + r.width / 2, y: r.y + r.height / 2 } })
  await touchSwipe(page, { x: mid.x + 100, y: mid.y }, { x: mid.x - 100, y: mid.y }); await shows(300, 'profiles-fixed.png')
  v = await viewer()
  ok(v?.w === 300 && v.title === 'profiles-fixed.png' && v.prev && !v.next, `${tag}: a swipe left steps to the next image, its name in the header (${JSON.stringify(v)})`)
  if (shots) await page.screenshot({ path: `${shots}/phone-viewer-set-${m}.png` })
  await touchSwipe(page, { x: mid.x + 100, y: mid.y }, { x: mid.x - 100, y: mid.y }); await page.waitForTimeout(300); await shows(300)
  ok((await viewer())?.w === 300, `${tag}: past the last image a swipe stays (no wrapping)`)
  await tapUntil(() => page.tap('.viewer [data-v="prev"]'), () => shows(480, null, 1500))
  ok((await viewer())?.w === 480, `${tag}: the side button steps back`)
  await tapUntil(async () => { await page.touchscreen.tap(mid.x, mid.y); await page.waitForTimeout(80); await page.touchscreen.tap(mid.x, mid.y) },
    () => page.waitForFunction(() => /scale\(2\.5\)/.test(document.querySelector('.viewer img')?.style.transform), null, { timeout: 1500 }).then(() => true, () => false))
  await touchSwipe(page, { x: mid.x + 100, y: mid.y }, { x: mid.x - 100, y: mid.y }); await page.waitForTimeout(300)
  v = await viewer()
  ok(v?.w === 480 && /scale\(2\.5\)/.test(v.zoom), `${tag}: a zoomed image pans instead of stepping (${v?.zoom})`)
  await page.goBack(); await page.waitForTimeout(300)
  ok(await page.evaluate(() => !document.querySelector('.viewer') && location.hash.startsWith('#chat=')), `${tag}: Back closes the viewer`)
  // 2. ↑ under a finished reply: its start at the top of the view.
  const up = await page.evaluate(() => { const b = document.querySelector('#chat .row.r-reply .reply-acts [data-c="reply-top"]'); return b && { label: b.getAttribute('aria-label'), svg: !!b.querySelector('svg') } })
  if (up) {
    ok(up.svg && up.label === (pt ? 'Rolar esta mensagem para o topo' : 'Scroll this message to top'), `${tag}: a finished reply has ↑ next to Copy (${up.label})`)
    await page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'); s.scrollTop = s.scrollHeight })
    await page.waitForTimeout(300)
    await page.evaluate(() => document.querySelector('#chat .row.r-reply [data-c="reply-top"]').scrollIntoView({ block: 'end' }))
    await page.waitForTimeout(200)
    await page.tap('#chat .row.r-reply [data-c="reply-top"]'); await page.waitForTimeout(900)
    const top = await page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll').getBoundingClientRect().top, r = document.querySelector('#chat .row.r-reply').getBoundingClientRect().top; return Math.round(r - s) })
    ok(top >= 0 && top <= 16, `${tag}: ↑ puts the reply's start at the top of the view (${top} px under it)`)
  } else ok(false, `${tag}: a finished reply has ↑ next to Copy`)
  // 3. Return in the composer: lists go on, an empty item ends them, a code line keeps its indent.
  await page.tap('#chat-text')
  await page.keyboard.type('Plan:'); await page.keyboard.press('Enter'); await page.keyboard.type('- one'); await page.keyboard.press('Enter')
  ok(await page.evaluate(() => document.querySelector('#chat-text').value) === 'Plan:\n- one\n- ', `${tag}: Return after a list item starts the next one`)
  await page.keyboard.type('two'); await page.keyboard.press('Enter'); await page.keyboard.press('Enter')
  ok(await page.evaluate(() => document.querySelector('#chat-text').value) === 'Plan:\n- one\n- two\n', `${tag}: Return on an empty item ends the list`)
  await page.keyboard.type('1. first'); await page.keyboard.press('Enter')
  ok(await page.evaluate(() => document.querySelector('#chat-text').value.endsWith('1. first\n2. ')), `${tag}: a numbered list counts on`)
  await page.fill('#chat-text', ''); await page.keyboard.type('```'); await page.keyboard.press('Enter'); await page.keyboard.type('  - x'); await page.keyboard.press('Enter')
  ok(await page.evaluate(() => document.querySelector('#chat-text').value) === '```\n  - x\n  ', `${tag}: in a code block Return keeps the indent and lists are code`)
  // 4. Hidden characters leave what goes in, with a word on why.
  await page.fill('#chat-text', ''); await page.focus('#chat-text')
  await page.evaluate(() => navigator.clipboard.writeText('Read\u200B\u200Bthis\u202E now\u{E0041}\u{E0042}'))
  await page.keyboard.press('ControlOrMeta+V'); await page.waitForTimeout(300)
  const hid = await page.evaluate(() => ({ v: document.querySelector('#chat-text').value, toast: !document.querySelector('#toast').hidden && document.querySelector('#toast').textContent }))
  ok(hid.v === 'Readthis now' && /5 /.test(hid.toast || '') && (pt ? /ocultos/.test(hid.toast) : /hidden characters removed/.test(hid.toast)), `${tag}: hidden characters leave inserted text, and a toast says how many (${JSON.stringify(hid)})`)
  await page.evaluate(() => navigator.clipboard.writeText(' \u{1F468}\u200D\u{1F469}'))
  await page.keyboard.press('ControlOrMeta+V'); await page.waitForTimeout(300)
  ok(await page.evaluate(() => document.querySelector('#chat-text').value.endsWith('\u{1F468}\u200D\u{1F469}')), `${tag}: an emoji sequence keeps its joiner`)
  // 5. /plan: the mode switches first, then its words go; alone it only switches.
  await page.fill('#chat-text', '/plan'); await page.waitForTimeout(100)
  await page.tap('#chat .cfield [data-c="send"]'); await page.waitForTimeout(800)
  ok(sent.length === 1 && sent[0].type === 'chat.setOption' && sent[0].optionKey === 'interactionMode' && sent[0].value === 'plan' && await page.evaluate(() => document.querySelector('#chat-text').value === ''),
    `${tag}: /plan alone switches the chat to plan mode and sends nothing (${JSON.stringify(sent.map((x) => x.type))})`)
  sent.length = 0
  await page.fill('#chat-text', '/plan Fix the crash first'); await page.waitForTimeout(100)
  await page.tap('#chat .cfield [data-c="send"]'); await page.waitForTimeout(1200)
  ok(sent.map((x) => x.type).join() === 'chat.setOption,chat.send' && sent[0].value === 'plan' && sent[1].text === 'Fix the crash first',
    `${tag}: /plan <prompt> switches the mode, then sends the prompt without the command (${JSON.stringify(sent.map((x) => [x.type, x.value ?? x.text]))})`)
  // 6. The sign-in request.
  sent.length = 0
  const openFilters = async () => {
    await page.evaluate(() => { location.hash = '' }); await page.waitForTimeout(300)
    const id = await page.evaluate(() => [...document.querySelectorAll('.card')].find((c) => c.dataset.id.endsWith('c-filters'))?.dataset.id)
    await page.evaluate((id) => { location.hash = `#chat=${encodeURIComponent(id)}` }, id)
    await page.waitForSelector('#chat .prompt.signin', { timeout: 10000 }).catch(() => {})
    await page.waitForTimeout(600)
    await page.evaluate(() => document.querySelector('#chat .prompt.signin')?.scrollIntoView({ block: 'center' }))
    await page.waitForTimeout(200)
  }
  await openFilters()
  const card = () => page.evaluate(() => { const c = document.querySelector('#chat .prompt.signin'); return c && { title: c.querySelector('.ph b')?.textContent, host: c.querySelector('.host')?.textContent,
    href: c.querySelector('.href')?.textContent, buttons: [...c.querySelectorAll('button')].map((b) => [b.dataset.c, b.textContent.trim(), b.classList.contains('primary')]), text: c.textContent,
    fits: c.getBoundingClientRect().right <= innerWidth && document.documentElement.scrollWidth <= document.documentElement.clientWidth } })
  let c = await card()
  ok(c?.title === (pt ? 'Login solicitado' : 'Sign-in requested') && c.host === 'linear.app' && c.href?.startsWith('https://linear.app/oauth/') && c.fits,
    `${tag}: a sign-in request is a card with the page's host and link (${c?.title}, ${c?.host})`)
  ok(JSON.stringify(c?.buttons) === JSON.stringify([['signin', pt ? 'Abrir página de login' : 'Open sign-in page', true], ['approve', pt ? 'Recusar' : 'Decline', false]]), `${tag}: Open sign-in page and a quiet Decline (${JSON.stringify(c?.buttons)})`)
  if (shots) { await page.evaluate(() => { document.querySelector('#toast').hidden = true }); await page.screenshot({ path: `${shots}/phone-chat-signin-${m}.png` }) }
  await page.evaluate(() => { window.opened = []; window.open = (u) => { window.opened.push(u); return null } })
  await page.tap('#chat .prompt.signin [data-c="signin"]'); await page.waitForTimeout(600)
  const opened = await page.evaluate(() => window.opened)
  ok(opened.length === 1 && opened[0].startsWith('https://linear.app/oauth/') && sent.length === 1 && sent[0].type === 'chat.approve' && sent[0].itemId === 'si1' && sent[0].optionId === 'open',
    `${tag}: Open opens the page and tells the agent (${JSON.stringify(sent.map((x) => x.optionId))})`)
  signIn = 'opened'
  await openFilters()
  c = await card()
  ok(c && (pt ? /aberta no navegador/ : /Opened the sign-in page/).test(c.text) && c.buttons.length === 1 && c.buttons[0][0] === 'signin-again', `${tag}: once opened, the card says so and offers Open again`)
  signIn = 'finished'
  await openFilters()
  c = await card()
  ok(c && c.text.trim() === (pt ? 'Login concluído · Sign in to Linear so the agent can read the issue.' : 'Sign-in finished · Sign in to Linear so the agent can read the issue.') && !c.buttons.length,
    `${tag}: when the agent says it finished, the card is one line (${c?.text.trim()})`)
  await ctx.close()
}

// Edit and resend, on the demo's idle chat ("Webhook retries", its files' snapshot kept for the last message only): the
// pencil under the person's own messages where the host takes a rewind and nowhere else, the sheet that asks, a refusal
// that says why and changes nothing, and a rewind: the later rows go, the message is back in the field, and a second
// phone and a reload show the same. Last of all, as the demo's chat can be rewound once.
{
  const { ctx, page } = await open(browser, { width: 390, dark: false })
  const caps = { drop: [] }, sent = []
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    server.onMessage((msg) => { let j; try { j = JSON.parse(msg) } catch { return ws.send(msg) }
      if (j.type === 'reply' && j.result?.caps) j.result.caps = j.result.caps.filter((c) => !caps.drop.includes(c))
      ws.send(JSON.stringify(j)) })
    ws.onMessage((msg) => { try { const j = JSON.parse(msg); if (/^chat\.rewind/.test(j.type)) sent.push(j) } catch {} server.send(msg) })
  })
  const go = async (p) => {
    await p.evaluate(() => { location.hash = '' })
    await p.reload({ waitUntil: 'networkidle' }); await p.waitForSelector('#items > *', { timeout: 15000 })
    await p.evaluate(() => { location.hash = `#chat=${encodeURIComponent([...document.querySelectorAll('.card')].find((c) => c.dataset.id.endsWith('c-hooks')).dataset.id)}` })
    await p.waitForSelector('#chat .row[data-row="u1"]', { timeout: 10000 })
    await p.waitForFunction(() => document.querySelector('#chat .chip-btn'), null, { timeout: 5000 }) // its options came
  }
  const rows = (p) => p.evaluate(() => [...document.querySelectorAll('#chat .rows > .row')].map((r) => r.dataset.row))
  const edits = () => page.evaluate(() => [...document.querySelectorAll('#chat .rows [data-c="rewind"]')].map((b) => b.dataset.item))
  const sheet = () => page.evaluate(() => { const s = document.querySelector('.sheet'), sw = s?.querySelector('[role="switch"]'), b = s?.querySelector('[data-act="chat-rewind-go"]')
    return s && { title: s.querySelector('h2').textContent, on: sw?.getAttribute('aria-checked'), off: sw?.disabled, sub: sw?.querySelector('.sub').textContent, go: b?.textContent, ready: !b?.disabled, fits: s.scrollWidth <= s.clientWidth } })
  const ask = async (id) => { await page.evaluate((id) => document.querySelector(`#chat [data-c="rewind"][data-item="${id}"]`).scrollIntoView({ block: 'center' }), id)
    await page.tap(`#chat [data-c="rewind"][data-item="${id}"]`); await page.waitForSelector('.sheet [data-act="chat-rewind-go"]:not([disabled])', { timeout: 5000 }); return sheet() }
  const toast = () => page.evaluate(() => !document.querySelector('#toast').hidden && document.querySelector('#toast').textContent.trim())
  const field = () => page.evaluate(() => document.querySelector('#chat-text').value)

  caps.drop = ['agent-session.rewind.phone.v1', 'agent-session.rewind-files.v1']
  await go(page)
  const pt = await page.evaluate(() => document.documentElement.lang.startsWith('pt')), tag = 'edit and resend'
  ok((await edits()).length === 0 && await page.evaluate(() => !!document.querySelector('#chat .rows [data-c="copy-msg"]')), `${tag}: an older host's chat has Copy and no Edit`)

  caps.drop = ['agent-session.rewind-files.v1']
  await go(page)
  let s = await ask('u2')
  ok(s.on === undefined && s.go === (pt ? 'Voltar' : 'Rewind') && !sent.length, `${tag}: a host without file snapshots offers no files and isn't asked about them (${JSON.stringify(s)})`)

  caps.drop = []
  await go(page)
  const before = await rows(page), has = await edits()
  ok(has.includes('u1') && has.includes('u2') && !has.includes('m1') && !has.includes('m2'), `${tag}: Edit is under the person's messages, not under another agent's (${has})`)
  s = await ask('u1')
  ok(s.title === (pt ? 'Voltar até aqui?' : 'Rewind to here?') && s.off && s.on === 'false' && s.sub === (pt ? 'Nenhum snapshot de arquivos foi salvo para esta mensagem.' : 'No file snapshot was saved for this message.'),
    `${tag}: without a snapshot the files stay, and it says why (${JSON.stringify(s)})`)
  await page.tap('.sheet [data-act="chat-rewind-go"]'); await page.waitForFunction(() => !document.querySelector('#toast').hidden, null, { timeout: 5000 })
  ok(await toast() === (pt ? 'Esta conversa é longa demais para voltar a uma mensagem anterior. Nada foi alterado.' : 'This conversation is too long to go back in. Nothing was changed.'), `${tag}: a refusal says why (${await toast()})`)
  ok((await rows(page)).join() === before.join() && await field() === '' && sent.at(-1).restoreFiles === false, `${tag}: a refused rewind changes nothing on screen`)

  await page.waitForFunction(() => !document.querySelector('.sheet') && document.querySelector('#toast').hidden, null, { timeout: 10000 })
  s = await ask('u2')
  ok(s.on === 'true' && s.fits && s.go === (pt ? 'Voltar chat e arquivos' : 'Rewind chat & files'), `${tag}: with a snapshot the files go back too, unless switched off (${JSON.stringify(s)})`)
  const shot = async (name) => { if (shots) for (const m of ['light', 'dark']) { await page.emulateMedia({ colorScheme: m }); await page.waitForTimeout(400); await page.screenshot({ path: `${shots}/phone-chat-${name}-${m}.png` }) } }
  await shot('rewind')
  await page.tap('.sheet [data-act="chat-rewind-files"]'); s = await sheet()
  ok(s.on === 'false' && s.go === (pt ? 'Voltar' : 'Rewind'), `${tag}: the switch keeps the files (${JSON.stringify(s)})`)
  const asked = sent.filter((x) => x.type === 'chat.rewind').length
  await page.tap('.sheet [data-act="sheet-cancel"]'); await page.waitForFunction(() => !document.querySelector('.sheet'))
  ok(sent.filter((x) => x.type === 'chat.rewind').length === asked && (await rows(page)).join() === before.join(), `${tag}: Cancel sends nothing`)

  const other = await open(browser, { width: 390, dark: true }); await go(other.page)
  await page.waitForTimeout(300)
  await page.fill('#chat-text', 'Typed meanwhile')
  await ask('u2'); await page.tap('.sheet [data-act="chat-rewind-go"]')
  await page.waitForFunction(() => !document.querySelector('#chat .row[data-row="u2"]'), null, { timeout: 5000 })
  const kept = before.slice(0, before.indexOf('u2'))
  ok((await rows(page)).join() === kept.join(), `${tag}: the message and everything after it are gone (${before.length} rows, now ${(await rows(page)).length})`)
  ok(await field() === 'Typed meanwhile\n\nYes, open a pull request with a short description.', `${tag}: its text is back in the field, after what was typed (${JSON.stringify(await field())})`)
  ok(sent.at(-1).restoreFiles === true && sent.at(-1).epoch === 'demo-1', `${tag}: the rewind names the epoch the person saw and the files`)
  ok(await other.page.waitForFunction((n) => document.querySelectorAll('#chat .rows > .row').length === n, kept.length, { timeout: 5000 }).then(() => true, () => false) && (await rows(other.page)).join() === kept.join()
    && await other.page.evaluate(() => document.querySelector('#chat-text').value) === '', `${tag}: a second phone shows the same chat, its own field untouched`)
  await other.ctx.close()
  await page.fill('#chat-text', 'Yes, open a pull request with a short description.')
  await page.evaluate(() => { const c = document.querySelector('#chat .chat-scroll'); c.scrollTop = c.scrollHeight }); await shot('rewound')
  await go(page)
  ok((await rows(page)).join() === kept.join() && await field() === 'Yes, open a pull request with a short description.', `${tag}: a reload shows the same chat and keeps the text`)
  await ctx.close()
}

// Pasting an image in the message field, and what another app shared into the Android app (share.js): the fake app here
// holds the shares as the real one does (android/, Shares.kt). Everything lands in the draft; nothing is sent.
{
  const png = () => Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64')
  const ctx = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2, permissions: ['clipboard-read', 'clipboard-write'], serviceWorkers: 'block' })
  // What the app holds, kept across reloads as its files are; `calls`: what the page told it.
  const held = [], calls = [], wire = []
  await ctx.exposeFunction('__app', (name, o = {}) => {
    calls.push([name, o])
    if (name === 'shares') return { shares: held }
    const i = held.findIndex((s) => s.id === o.id)
    if (name === 'shareTo') held[i].card = o.card
    if (name === 'shareDone' && i >= 0 && o.what === undefined) held.splice(i, 1)
    return name === 'status' ? { on: false, blocked: false, lost: false, reason: '', version: '1', versionCode: 1, debug: true } : {}
  })
  await ctx.addInitScript(() => {
    const OrcaShell = Object.fromEntries(['status', 'setPrefs', 'shares', 'shareTo', 'shareDone', 'suggest'].map((n) => [n, (o) => window.__app(n, o)]))
    window.Capacitor = { isNativePlatform: () => true, Plugins: { OrcaShell } }
  })
  await ctx.route('**/_share/**', (r) => r.fulfill({ status: 200, contentType: 'application/octet-stream', body: r.request().url().endsWith('/9') ? Buffer.from('plain text') : png() }))
  const page = await ctx.newPage()
  page.on('websocket', (ws) => ws.on('framesent', (f) => { try { wire.push(JSON.parse(f.payload).type) } catch {} }))
  await page.goto(base, { waitUntil: 'networkidle' })
  await page.waitForSelector('#items > *', { timeout: 15000 })
  const pt = await page.evaluate(() => document.documentElement.lang.startsWith('pt'))
  const atts = () => page.evaluate(() => [...document.querySelectorAll('#chat .att')].map((a) => `${a.classList[1]} ${a.querySelector('.nm').textContent}`))
  const settled = (n) => page.waitForFunction((n) => document.querySelectorAll('#chat .att').length === n && !document.querySelector('#chat .att.uploading'), n, { timeout: 8000 }).then(() => true, () => false)
  const field = () => page.evaluate(() => document.querySelector('#chat-text').value)
  const toast = () => page.evaluate(() => document.querySelector('#toast').hidden ? '' : document.querySelector('#toast').textContent)
  const share = (s) => { held.push({ at: 1, text: '', files: [], more: 0, taken: 20, cut: false, ...s }); return page.evaluate(() => { if (location.hash === '#share') dispatchEvent(new HashChangeEvent('hashchange')); else location.hash = '#share' }) }
  const three = [0, 1, 2].map((n) => ({ n, name: `IMG_${n + 1}.png` }))

  const id = await openChat(page)
  let tag = 'paste an image'
  await page.evaluate(async (b64) => {
    const b = new Blob([Uint8Array.from(atob(b64), (c) => c.charCodeAt(0))], { type: 'image/png' })
    await navigator.clipboard.write([new ClipboardItem({ 'image/png': b })])
  }, png().toString('base64'))
  await page.focus('#chat-text')
  await page.keyboard.press('ControlOrMeta+V')
  ok(await settled(1) && (await atts())[0] === 'ready image.png' && await field() === '', `${tag}: it is attached and uploaded, the field stays as it was (${await atts()})`)
  await page.evaluate(() => navigator.clipboard.writeText('Look at this'))
  await page.keyboard.press('ControlOrMeta+V')
  ok(await field() === 'Look at this' && (await atts()).length === 1, `${tag}: pasted text is text, as before`)
  await page.evaluate(() => { const d = new DataTransfer(); d.items.add(new File([new Uint8Array(9)], 'image.png', { type: 'image/png' })); d.setData('text/plain', 'A1\tB1')
    const e = new ClipboardEvent('paste', { clipboardData: d, bubbles: true, cancelable: true }); document.querySelector('#chat-text').dispatchEvent(e); window.__stopped = e.defaultPrevented })
  ok(await page.evaluate(() => !window.__stopped) && (await atts()).length === 1, `${tag}: copied cells paste as text, without the picture of them`)

  tag = 'share to a chat'
  const sends = () => wire.filter((x) => /send|approve|answer/.test(x)).length
  await share({ id: 's1', card: id, text: 'https://example.com/a', files: three })
  ok(await settled(4) && await field() === 'Look at this\n\nhttps://example.com/a' && (await atts()).slice(1).join() === 'ready IMG_1.png,ready IMG_2.png,ready IMG_3.png', `${tag}: a direct target adds the text and the three images to the chat's draft (${await atts()})`)
  ok(await page.evaluate((id) => location.hash === `#chat=${encodeURIComponent(id)}`, id) && !sends(), `${tag}: the chat shows, and nothing was sent`)
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#chat .att')
  const done = () => calls.filter(([n, o]) => n === 'shareDone' && o.id === 's1').length
  await settled(4)
  for (let i = 0; i < 20 && done() < 4; i++) await page.waitForTimeout(100) // the last file's call follows its upload
  ok(await settled(4) && await field() === 'Look at this\n\nhttps://example.com/a' && done() === 4, `${tag}: a reload keeps the draft with its attachments, adds nothing twice, and the app may forget the share (${await atts()})`)
  const asked = calls.filter(([n]) => n === 'suggest').map(([, o]) => o.chat)
  ok(new Set(asked.map((c) => c.id)).size === 4 && asked.filter((c) => c.id !== id).length === 3 && asked.at(-1).id === id && asked.every((c) => c.title && c.takes && c.project), `${tag}: Android's share sheet gets the four most recent chats once, and each one when it opens (${asked.map((c) => c.title)})`)
  held.length = 0

  // The app itself was picked: the list.
  await page.goto(base); await page.waitForSelector('#items > *')
  await share({ id: 's2', text: 'An article\nhttps://example.com/b', files: [...three, { n: 9, name: 'notes.txt' }, { n: 5, name: 'film.mp4', problem: 'large' }], more: 3 })
  await page.waitForSelector('#share .opt', { timeout: 8000 })
  const list = await page.evaluate(() => { const s = document.querySelector('#share'), sc = s.querySelector('.set-scroll'); return { n: s.querySelectorAll('.opt').length, first: s.querySelector('.opt .label').textContent, head: s.querySelector('h1').textContent, what: s.querySelectorAll('.share-what .att').length,
    note: s.querySelector('.note')?.textContent, fits: sc.scrollWidth <= sc.clientWidth && document.documentElement.scrollWidth <= document.documentElement.clientWidth, under: getComputedStyle(document.querySelector('#board')).visibility, member: s.textContent.includes('Launch room') } })
  ok(list.n > 5 && list.what === 5 && list.fits && !list.member && list.under === 'hidden' && list.head === (pt ? 'Compartilhar em um chat' : 'Share to a chat') && /20/.test(list.note), `${tag}: the list says what is shared, what was left out, and offers every chat but a group member's (${JSON.stringify(list)})`)
  if (shots) for (const m of ['light', 'dark']) { await page.emulateMedia({ colorScheme: m }); await page.waitForTimeout(300); await page.screenshot({ path: `${shots}/phone-share-list-${m}.png` }) }
  await page.fill('#share input', 'zzz'); ok(await page.evaluate(() => !document.querySelector('#share .opt') && !!document.querySelector('#share .empty')), `${tag}: a search without a match says so`)
  await page.fill('#share input', 'cart'); const found = await page.evaluate(() => [...document.querySelectorAll('#share .opt')].map((o) => o.textContent.toLowerCase()))
  ok(found.length && found.every((x) => x.includes('cart')), `${tag}: the search finds a chat by its words (${found.length})`)
  await page.tap('#share .opt')
  ok(await settled(5) && await field() === 'An article\nhttps://example.com/b', `${tag}: a tap puts it all in that chat's draft (${await atts()})`)
  const got = await atts()
  ok(got.includes('ready notes.txt') && got.includes('failed film.mp4') && await page.evaluate(() => !document.querySelector('#share:not([hidden])') && !document.querySelector('#chat .att.failed [data-c="reattach"]')), `${tag}: a file too large stays as one that was not taken, with no retry`)
  await page.tap('#chat .att.failed [data-c="unattach"]')
  ok((await atts()).length === 4 && !sends(), `${tag}: it can be removed, and nothing was sent`)
  if (shots) for (const m of ['light', 'dark']) { await page.emulateMedia({ colorScheme: m }); await page.waitForTimeout(300); await page.screenshot({ path: `${shots}/phone-share-draft-${m}.png` }) }

  // A chat that is gone; then ✕.
  held.length = 0
  await share({ id: 's3', card: 'Local|gone|c-gone', text: 'Kept' })
  await page.waitForSelector('#share:not([hidden]) .note', { timeout: 8000 })
  ok(await page.evaluate(() => document.querySelector('#share .share-text').textContent) === 'Kept', `${tag}: a target that is gone gives the list, once, and says why`)
  await page.tap('#share [data-act="share-cancel"]'); await page.waitForFunction(() => document.querySelector('#share').hidden)
  ok(!held.length, `${tag}: ✕ makes the app forget it`)

  // The computer does not answer: seen, and it goes up by a tap, or when the computer is back.
  await page.goto(`${base}/#chat=${encodeURIComponent(id)}`); await page.waitForSelector('#chat .att'); const n = (await atts()).length
  await ctx.route('**/chat/upload**', (r) => r.abort())
  await share({ id: 's4', card: id, files: three.slice(0, 1) })
  await page.waitForSelector('#chat .att.failed [data-c="reattach"]', { timeout: 8000 })
  ok((await toast()).includes('IMG_1.png'), `${tag}: an upload that fails says so (${await toast()})`)
  await page.reload(); await page.waitForSelector('#chat .att.failed', { timeout: 8000 })
  ok((await atts()).length === n + 1, `${tag}: the file is still there after the app closes`)
  await ctx.unroute('**/chat/upload**')
  await page.tap('#chat .att.failed [data-c="reattach"]')
  ok(await settled(n + 1) && !await page.$('#chat .att.failed'), `${tag}: Retry uploads it`)

  // The app and a bubble on the same chat: neither writes its older draft over the other's.
  const other = await ctx.newPage(); await other.goto(`${base}/#chat=${encodeURIComponent(id)}`); await other.waitForSelector('#chat .att')
  await page.fill('#chat-text', 'Changed in the first'); await other.waitForFunction(() => document.querySelector('#chat-text').value === 'Changed in the first', null, { timeout: 5000 }).catch(() => {})
  await other.close({ runBeforeUnload: true }); await page.waitForTimeout(300)
  ok(await field() === 'Changed in the first' && await page.evaluate(() => localStorage.getItem('ab.chat-drafts').includes('Changed in the first')), `${tag}: a second view of the chat follows the draft`)
  ok(!sends(), `${tag}: nothing was ever sent (${[...new Set(wire)].join()})`)
  await ctx.close()
}

// The Bots tab: who needs you first, what a row opens, the groups and their fold, the search; a bot that starts to wait
// comes up by itself and the badge counts it; the list's Hide bot homes changes nothing here; no tab without a bot. Last: the bot it wakes
// stays on top of the demo's list, where the other checks open the first card.
// A bot's window of the Android app (BotActivity.kt), with a stand-in for its plugin: the bot's app is the first screen, also under the
// chat the window was at when Android made it again, and the page's arrow there asks the app to leave.
{
  const ctx = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true, serviceWorkers: 'block' })
  const calls = []
  await ctx.exposeFunction('__app', (name, o = {}) => { calls.push([name, o]); return name === 'shares' ? { shares: [] } : name === 'status' ? { on: false, debug: true } : {} })
  await ctx.addInitScript(() => {
    const OrcaShell = Object.fromEntries(['status', 'setPrefs', 'shares', 'suggest', 'window', 'back'].map((n) => [n, (o) => window.__app(n, o)]))
    window.Capacitor = { isNativePlatform: () => true, Plugins: { OrcaShell } }
  })
  const bot = encodeURIComponent('Local|folder:bot-scout'), home = encodeURIComponent('Local|folder:bot-scout|b-scout-0')
  const at = async (hash) => { const page = await ctx.newPage(); await page.goto(`${base}/?bot=${bot}${hash}`); return page }
  const inApp = (page) => page.waitForFunction(() => document.querySelector('#botapp h1')?.textContent === 'Flat Scout', null, { timeout: 15000 }).then(() => true, () => false)
  let page = await at(`#app=${bot}`)
  ok(await inApp(page) && await page.evaluate(() => history.length) <= 2, 'bot window: opens at its app, with no board under it')
  await page.tap('[data-act="ba-back"]')
  await page.waitForTimeout(300)
  ok(calls.some(([n, o]) => n === 'back' && o.steps === 1) && await page.evaluate(() => location.hash) === `#app=${bot}`, 'bot window: the arrow at the first screen asks the app to leave')
  ok(calls.some(([n, o]) => n === 'window' && o.name === 'Flat Scout' && o.emoji), 'bot window: Android hears its name and picture')
  await page.close()
  page = await at(`#chat=${home}`)
  await page.waitForSelector('#chat-text', { timeout: 15000 })
  await page.evaluate(() => history.back())
  ok(await inApp(page) && await page.evaluate(() => location.hash) === `#app=${bot}`, 'bot window: made again at the chat, the app is under it')
  await ctx.close()
}

const openBots = async (page) => { await page.tap('#tabs [data-tab="bots"]'); await page.waitForSelector('#bt-body .brow') }
{
  const { ctx, page } = await open(browser, { width: 390 })
  const names = (sel) => page.evaluate((sel) => [...document.querySelectorAll(sel)].map((e) => e.textContent.trim()), sel)
  const asking = () => names('#bt-body .brow.asks .bname'), badge = () => page.evaluate(() => { const b = document.querySelector('#tabs [data-tab="bots"] .badge'); return b.hidden ? 0 : +b.textContent })
  const live = (session, phase) => fetch(`${target.origin}/android/demo`, { method: 'POST', headers: { 'tailscale-user-login': owner, origin: `https://${target.host}` }, body: JSON.stringify({ session, phase }) })
  const opened = async (selector) => {
    await page.click(selector); await page.waitForSelector('#chat #chat-text', { timeout: 10000 })
    const key = await page.evaluate(() => decodeURIComponent(location.hash)); await page.goBack(); await page.waitForSelector('#bt-body .brow', { state: 'visible' }); return key
  }
  await openBots(page)
  const first = await asking()
  ok(first.includes('Price Checker') && first.includes('Release Watcher') && await badge() === first.length, `bots: who needs you comes first and the badge counts them (${first})`)
  ok(await page.evaluate(() => [...document.querySelectorAll('#bt-body .brow.asks')].find((r) => r.textContent.includes('Price Checker')).querySelector('.bmore').textContent) === '+1', 'bots: +1 for the other chat that waits')
  ok(await opened('#bt-body .brow.asks[data-id$="bot-price"]') === '#chat=Local|folder:bot-price|b-price-1', 'bots: a tap under Need you opens the chat that waits')
  ok(await opened('#bt-body .brow:not(.asks)[data-id$="bot-price"]') === '#chat=Local|folder:bot-price|b-price-0', 'bots: a tap under All bots opens its home chat')

  const folded = () => page.evaluate(() => [document.querySelector('#bt-body .bhead').getAttribute('aria-expanded'), document.querySelectorAll('#bt-body .brow.in').length].join())
  const was = await folded(); await page.click('#bt-body .bhead')
  const shut = await folded(); await page.reload(); await page.waitForSelector('#bt-body .brow')
  ok(was === 'true,3' && shut === 'false,0' && await folded() === shut, `bots: a group folds, and stays folded after a reload (${was} ${shut})`)
  await page.tap('#find'); await page.fill('#search', 'storefront'); await page.waitForTimeout(100)
  ok(await folded() === 'true,3' && (await names('#bt-body .brow:not(.asks) .bname')).length === 4, 'bots: the search finds a group by its name and opens it')
  await page.fill('#search', 'parcel'); await page.waitForTimeout(100)
  ok((await names('#bt-body .brow:not(.bhead) .bname')).join() === 'Review Reader', 'bots: the search reads what the rows show')
  await page.tap('[data-act="find-clear"]'); await page.tap('[data-act="find-close"]'); await page.click('#bt-body .bhead')

  await live('b-reviews-0', 'permission')
  await page.waitForFunction(() => [...document.querySelectorAll('#bt-body .brow.asks .bname')].some((e) => e.textContent === 'Review Reader'), null, { timeout: 8000 }).catch(() => {})
  ok((await asking()).includes('Review Reader') && await badge() === first.length + 1, `bots: one that starts to wait comes up by itself, and the badge counts it (${await asking()}, ${await badge()})`)

  // The list without the bots' home chats: this one is gone there, and still asks here.
  await page.tap('#tabs [data-tab="agents"]')
  const home = () => page.evaluate(() => [...document.querySelectorAll('#items .card')].map((c) => c.dataset.id).filter((id) => /b-reviews-0$|b-price-1$/.test(id)).sort().join())
  await page.waitForFunction(() => document.querySelector('#items .card[data-id$="b-reviews-0"]'), null, { timeout: 8000 }).catch(() => {})
  const both = await home()
  await page.click('[data-act="pill"][data-key="hideBotHomes"]'); await page.waitForFunction(() => !document.querySelector('#items .card[data-id$="b-reviews-0"]'), null, { timeout: 8000 }).catch(() => {})
  ok(both.split(',').length === 2 && (await home()).endsWith('b-price-1'), `hide bot homes: the home chat leaves the list, the bot's other chats stay (${await home()})`)
  await openBots(page)
  ok((await asking()).includes('Review Reader'), 'hide bot homes: a home chat that waits still shows in Bots')
  await live('b-reviews-0', 'answered')
  await page.waitForFunction((n) => document.querySelectorAll('#bt-body .brow.asks').length === n, first.length, { timeout: 8000 }).catch(() => {})
  ok(await badge() === first.length, 'bots: answered, it leaves Need you and the badge')
  await ctx.close()

  const none = await browser.newContext({ viewport: { width: 390, height: 800 }, hasTouch: true, isMobile: true }), bare = await none.newPage()
  await bare.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    server.onMessage((m) => { const j = JSON.parse(m); if (j.bots) j.bots = { groups: [], bots: [] }; ws.send(JSON.stringify(j)) })
    ws.onMessage((m) => server.send(m))
  })
  await bare.goto(base); await bare.waitForSelector('#items .card'); await bare.waitForTimeout(600)
  ok(await bare.evaluate(() => document.querySelector('#tabs [data-tab="bots"]').hidden && !document.querySelector('#tabs [data-tab="inbox"]').hidden), 'bots: no tab without a bot')
  await none.close()
}
// Four tabs at every width: the open one's name whole and never under 12 px, the others' not drawn; the rail, with the four
// names, when it is wide.
for (const [width, dark] of [[320, false], [360, true], [390, false], [390, true], [800, false]]) {
  const { ctx, page } = await open(browser, { width, dark })
  await openBots(page); await page.waitForTimeout(300)
  const at = await page.evaluate(() => ({ labels: [...document.querySelectorAll('#tabs .tab-label')].filter((l) => getComputedStyle(l).opacity > 0 && l.getBoundingClientRect().width > 0).map((l) => [l.textContent, l.scrollWidth <= l.clientWidth, parseFloat(getComputedStyle(l).fontSize)]),
    fits: (() => { const r = document.querySelector('#tabs').getBoundingClientRect(); return r.left >= 0 && r.right <= innerWidth })(), over: document.documentElement.scrollWidth <= document.documentElement.clientWidth,
    look: document.documentElement.className }))
  ok(at.fits && at.over && at.labels.length === (width === 800 ? 4 : 1) && at.labels.every(([, whole, px]) => whole && px >= 12), `bots ${width}px ${dark ? 'dark' : 'light'}: the open tab's name whole (the rail: all four), no sideways scroll (${at.labels.map((l) => `${l[0]} ${l[2]}px`)}; ${at.look})`)
  if (shots) {
    await page.screenshot({ path: `${shots}/phone-bots-${width}-${dark ? 'dark' : 'light'}.png` })
    if (width === 390 && !dark) { await page.tap('#find'); await page.fill('#search', 'price'); await page.waitForTimeout(200); await page.screenshot({ path: `${shots}/phone-bots-search.png` }) }
  }
  await ctx.close()
}

// Silence: set from Settings, the notice on every tab with the hour it ends, on a second phone without reloading, gone on
// both when turned back on from it; "Send test notification" says so; a period added, switched off and deleted; at 320 px,
// light and dark. The computer keeps it, so it leaves nothing silenced for what runs after.
{
  const phone = async (width, dark, lang) => {
    const ctx = await browser.newContext({ viewport: { width, height: 800 }, hasTouch: true, isMobile: true, deviceScaleFactor: 2, colorScheme: dark ? 'dark' : 'light', locale: lang })
    await ctx.addInitScript(pushOn)
    const page = await ctx.newPage()
    await page.goto(base, { waitUntil: 'networkidle' }); await page.waitForSelector('#items .card')
    return { ctx, page }
  }
  const lang = await (async () => { const { ctx, page } = await open(browser, { width: 390 }); const l = await page.evaluate(() => document.documentElement.lang); await ctx.close(); return l })()
  const a = await phone(390, true, lang), b = await phone(320, false, lang), pages = [a.page, b.page]
  const tr = await a.page.evaluate(async () => (await (await fetch('/strings.json')).json()).strings), T = (k) => tr[k] || k
  const notice = '.banner.silence:visible'
  const settings = async (page) => { await page.click('[data-act="settings"]:visible'); await page.click('#settings [data-screen="notifications"]'); await page.waitForSelector('#settings [data-push="test"]') }
  const leave = async (page) => { await page.goBack(); await page.waitForTimeout(150); await page.goBack(); await page.waitForTimeout(300) }
  const fits = (page) => page.evaluate(() => { const s = document.querySelector('.sheet') || document.querySelector('#settings:not([hidden]) .pane:not([hidden]) .set-scroll')
    return document.documentElement.scrollWidth <= document.documentElement.clientWidth && (!s || s.scrollWidth <= s.clientWidth) && [...document.querySelectorAll('.banner.silence, .sil-until > *, .sil-period > *, .seg button, .sil-days button, .sil-hours input')].every((e) => e.scrollWidth <= e.clientWidth + 1 && e.getBoundingClientRect().right <= innerWidth) })
  const gone = (page) => page.waitForFunction(() => ![...document.querySelectorAll('.banner.silence')].some((e) => e.offsetParent), null, { timeout: 5000 }).then(() => true, () => false)
  const clean = async () => { for (const page of pages) ok(await gone(page), 'silence: no notice when nothing is silenced') }
  await clean()

  await settings(a.page)
  if (shots) await a.page.screenshot({ path: `${shots}/phone-silence-off-dark.png` })
  ok(await fits(a.page), 'silence: Settings fits, nothing silenced')
  // The hour the page must say: the phone's own format, with the day when it is not today's.
  const hour = () => a.page.evaluate((lang) => { const d = new Date(Date.now() + 2 * 3600000), s = d.toLocaleTimeString(lang, { hour: lang === 'en' ? 'numeric' : '2-digit', minute: '2-digit' })
    return d.toDateString() === new Date().toDateString() ? s : `${d.toLocaleDateString(lang, { weekday: 'long' })}, ${s}` }, lang)
  const before = await hour()
  await a.page.tap('[data-act="silence-for"][data-hours="2"]')
  await a.page.waitForSelector('#settings [data-act="silence-stop"]')
  const said = [before, await hour()].map((h) => T('Notifications are silenced until %@').replace('%@', h))
  const same = (s) => said.includes(s.trim())
  ok(same(await a.page.textContent('.sil-now')), `silence: Settings says until when (${await a.page.textContent('.sil-now')})`)
  await a.page.tap('#settings [data-push="test"]'); await a.page.waitForSelector('#toast:not([hidden])')
  ok(same(await a.page.textContent('#toast')), 'silence: Send test notification says they are silenced')
  if (shots) { await a.page.evaluate(() => { document.querySelector('#toast').hidden = true; document.activeElement.blur(); document.querySelector('#settings [data-pane="screen"] .set-scroll').scrollTop = 0 }); await a.page.screenshot({ path: `${shots}/phone-silence-settings-dark.png` }) }
  await leave(a.page)
  for (const [page, who] of [[b.page, 'a second phone, with no reload'], [a.page, 'the phone that set it']]) for (const name of ['agents', 'tasks', 'bots', 'inbox']) {
    await page.tap(`#tabs [data-tab="${name}"]`); await page.waitForSelector(notice, { timeout: 5000 }).catch(() => {})
    const n = page.locator(notice), y = await n.count() === 1 ? (await n.boundingBox()).y : NaN
    ok(await n.count() === 1 && same(await n.textContent()) && y < 260 && await fits(page), `silence: the notice at the top of ${name}, on ${who} (y ${Math.round(y)})`)
    if (shots && name === 'agents') await page.screenshot({ path: `${shots}/phone-silence-${page === a.page ? 'board-dark' : '320'}.png` })
    if (shots && page === a.page && name !== 'agents') await page.screenshot({ path: `${shots}/silence-${name}-dark.png` })
  }
  await b.page.tap('#tabs [data-tab="agents"]'); await b.page.click(notice); await b.page.waitForSelector('.sheet [data-act="silence-stop"]'); await b.page.waitForTimeout(300)
  ok(await fits(b.page), 'silence: the notice\'s sheet fits 320 px')
  if (shots) await b.page.screenshot({ path: `${shots}/phone-silence-sheet-320.png` })
  await b.page.tap('.sheet [data-act="silence-settings"]'); await b.page.waitForSelector('#settings .sil-now')
  ok(await b.page.evaluate(() => location.hash) === '#settings/notifications', 'silence: the notice\'s sheet opens Settings › Notifications')
  await b.page.goBack(); await b.page.waitForTimeout(300)
  await b.page.click(notice); await b.page.tap('.sheet [data-act="silence-stop"]')
  await clean()
  ok(await b.page.evaluate(() => document.querySelector('#sheet-layer').hidden), 'silence: turned back on from the notice, its sheet closes')

  // A period some hours from now, in the zone of this phone, so it silences nothing yet.
  await settings(b.page); await settings(a.page)
  const h = (n) => `${String((new Date().getHours() + n) % 24).padStart(2, '0')}:00`
  await b.page.tap('[data-act="silence-add"]'); await b.page.waitForSelector('.sheet #sil-from'); await b.page.waitForTimeout(300)
  ok(await fits(b.page), 'silence: the period\'s sheet fits 320 px')
  if (shots) await b.page.screenshot({ path: `${shots}/phone-silence-add-320.png` })
  await b.page.fill('#sil-from', h(3)); await b.page.fill('#sil-to', h(5))
  for (const d of [0, 6]) await b.page.tap(`[data-act="silence-day"][data-day="${d}"]`)
  await b.page.tap('[data-act="silence-save"]')
  for (const page of pages) {
    const row = await page.waitForSelector('#settings .sil-period', { timeout: 5000 }).then((r) => r.textContent(), () => '')
    ok(row.includes(':00') && row.split(',').length === 5, `silence: the period shows on ${page === b.page ? 'this phone' : 'the other'} with its five days (${row.replace(/\s+/g, ' ').trim()})`)
  }
  ok(await fits(b.page), 'silence: Settings with a period fits 320 px')
  await b.page.tap('[data-act="silence-period"]')
  ok(await a.page.waitForSelector('[data-act="silence-period"][aria-checked="false"]', { timeout: 5000 }).then(() => true, () => false), 'silence: a period switched off is off on the other phone')
  await b.page.tap('[data-act="silence-delete"]')
  ok(await a.page.waitForFunction(() => !document.querySelector('.sil-period'), null, { timeout: 5000 }).then(() => true, () => false), 'silence: a period deleted leaves both phones')
  if (shots) {
    const add = async (from, to, off) => { await a.page.tap('[data-act="silence-add"]'); await a.page.fill('#sil-from', from); await a.page.fill('#sil-to', to); for (const d of off) await a.page.tap(`[data-act="silence-day"][data-day="${d}"]`)
      if (off.length) { await a.page.waitForTimeout(300); await a.page.screenshot({ path: `${shots}/phone-silence-add-dark.png` }) }
      await a.page.tap('[data-act="silence-save"]'); await a.page.waitForTimeout(500) }
    await add('23:00', '08:00', []); await add('12:30', '14:00', [0, 6])
    await a.page.tap('[data-act="silence-period"] >> nth=1'); await a.page.waitForTimeout(300)
    for (const [page, name] of [[a.page, 'dark'], [b.page, '320']]) { await page.evaluate(() => document.activeElement.blur()); await page.screenshot({ path: `${shots}/phone-silence-periods-${name}.png` }) }
    const c = await phone(390, false, lang)
    await settings(c.page); await c.page.waitForTimeout(300); await c.page.screenshot({ path: `${shots}/phone-silence-periods-light.png` })
    await c.page.tap('[data-act="silence-for"][data-hours="2"]'); await c.page.waitForTimeout(500); await c.page.evaluate(() => document.activeElement.blur())
    await c.page.screenshot({ path: `${shots}/phone-silence-settings-light.png` })
    await leave(c.page); await c.page.screenshot({ path: `${shots}/phone-silence-board-light.png` })
    await c.page.evaluate(() => document.querySelector('.banner.silence').click()); await c.page.tap('.sheet [data-act="silence-stop"]')
    for (let i = 0; i < 2; i++) { await a.page.tap('[data-act="silence-delete"] >> nth=0'); await a.page.waitForTimeout(400) }
    await c.ctx.close()
  }
  await a.ctx.close(); await b.ctx.close()
}

// The usage of each account: its button beside Settings on every tab, and its sheet (the demo's two accounts over three
// computers, one offline), read again by hand.
for (const [width, dark] of [[320, false], [320, true], [390, false], [390, true]]) {
  const { ctx, page } = await open(browser, { width, dark })
  const pt = await page.evaluate(() => document.documentElement.lang.startsWith('pt')), tag = `usage ${width}px ${dark ? 'dark' : 'light'}`
  for (const [tab, head] of [['tasks', '#tk-top'], ['bots', '#bt-top'], ['inbox', '#ib-top'], ['agents', '#top']]) {
    await page.tap(`#tabs [data-tab="${tab}"]`); await page.waitForSelector(`${head} [data-act="usage"]`, { state: 'visible' })
    const b = await page.evaluate((head) => { const r = (a) => document.querySelector(`${head} [data-act="${a}"]`).getBoundingClientRect(), u = r('usage'), g = r('settings')
      return { w: u.width, h: u.height, beside: u.right <= g.left + 1 && g.left - u.right < 12 && Math.abs(u.top - g.top) < 1, fits: g.right <= innerWidth && document.documentElement.scrollWidth <= innerWidth, name: document.querySelector(`${head} [data-act="usage"]`).getAttribute('aria-label') } }, head)
    ok(b.w >= 44 && b.h >= 44 && b.beside && b.fits && b.name === (pt ? 'Uso das contas' : 'Account usage'), `${tag}: ${tab} has the button beside Settings (${b.w}x${b.h})`)
  }
  const shot = async (name) => { if (shots) { await page.waitForTimeout(400); await page.screenshot({ path: `${shots}/phone-accounts-${name}${width === 320 ? '-320' : ''}-${dark ? 'dark' : 'light'}.png` }) } }
  await shot('header')
  await page.tap('#top [data-act="usage"]'); await page.waitForSelector('.usage-all .uwin')
  const sheet = () => page.evaluate(() => { const s = document.querySelector('.sheet'), lists = [...s.querySelectorAll('.usage-all .list')], text = (e, q) => e.querySelector(q)?.textContent
    return { cards: lists.filter((l) => l.querySelector('.uwin')).map((l) => ({ name: text(l, '.label'), on: text(l, '.sub'), age: l.nextElementSibling.textContent,
      windows: [...l.querySelectorAll('.uwin')].map((w) => [text(w, '.label'), text(w, '.val'), w.querySelector('progress').className, /\d/.test(text(w, '.sub'))].join()) })),
      off: [lists.at(-1).querySelector('.label').textContent, text(lists.at(-1), '.sub')].join(), fits: s.scrollWidth <= s.clientWidth && document.documentElement.scrollWidth <= innerWidth, tap: s.querySelector('[data-act="usage-refresh"]').offsetHeight } })
  const u = await sheet(), [work, own] = u.cards
  ok(u.cards.length === 2 && work.name === 'Work (me@example.com)' && work.on === 'Claude · Local · Build server' && work.windows.join(' ') === '5h,42%,ok,true 7d,67%,high,true Fable,18%,ok,true',
    `${tag}: one card for the account of two computers, with its meters and resets (${JSON.stringify(work)})`)
  ok(own?.name === 'Personal (personal@example.com)' && own.on === (pt ? 'Claude · Local (salva, não está em uso)' : 'Claude · Local (saved, not in use)') && own.windows[0] === '5h,93%,full,true', `${tag}: the account near its limit`)
  ok(u.off === 'Laptop,Offline', `${tag}: the computer that is offline is named (${u.off})`)
  ok(u.fits && u.tap >= 44, `${tag}: the sheet fits, Refresh usage is ${u.tap}px`)
  await shot('sheet')
  await page.evaluate(() => { const s = document.querySelector('.sheet'); s.scrollTop = s.scrollHeight }); await shot('offline')
  await page.evaluate(() => { document.querySelector('.sheet').scrollTop = 0 })
  await page.tap('[data-act="usage-refresh"]')
  const fresh = pt ? 'Lido agora mesmo' : 'Read just now'
  const again = await page.waitForFunction((w) => [...document.querySelectorAll('.usage-all .note')].filter((n) => n.textContent === w).length === 2, fresh, { timeout: 5000 }).then(() => true, () => false)
  ok(work.age === (pt ? 'Lido há 12 min' : 'Read 12 min ago') && again, `${tag}: it says how old the numbers are, and Refresh usage reads them again`)
  await ctx.close()
}

// Rename (docs/phone.md, "Rename a chat"): from a card's ⋯ and from the open chat's, the new title on both; an empty or
// unchanged title sends nothing; a refusal brings the old title back; where it can't, the engine's reason. 320 px is as
// short as a phone with its keyboard open. It runs last and puts the demo's titles back.
for (const [width, height, dark] of [[390, 800, false], [390, 800, true], [320, 420, false], [320, 420, true]]) {
  const { ctx, page } = await open(browser, { width, height, dark })
  const sent = [], refusal = 'Refused by the check'
  let refuse = false
  await page.routeWebSocket(/\/ws$/, (ws) => {
    const server = ws.connectToServer()
    server.onMessage((m) => ws.send(m))
    ws.onMessage((m) => {
      const j = JSON.parse(m)
      if (j.type === 'agent.rename') {
        sent.push(j.title)
        if (refuse) return ws.send(JSON.stringify({ type: 'reply', id: j.id, ok: false, error: { code: 'failed', message: refusal } }))
      }
      server.send(m)
    })
  })
  await page.reload({ waitUntil: 'networkidle' })
  await page.click('[data-act="view"][data-view="list"]'); await page.waitForTimeout(500)
  const pt = await page.evaluate(() => document.documentElement.lang.startsWith('pt'))
  const tag = `rename ${width}px ${dark ? 'dark' : 'light'}`, m = width === 320 ? `320-${pt ? 'pt-' : ''}${dark ? 'dark' : 'light'}` : dark ? 'dark' : 'light'
  const shot = async (name) => { if (shots) { await page.waitForTimeout(400); await page.screenshot({ path: `${shots}/phone-rename-${name}-${m}.png` }) } }
  const cards = await page.evaluate(() => [...document.querySelectorAll('.card')].map((c) => ({ id: c.dataset.id, ...c._item })))
  const card = cards.find((c) => c.chat && c.rename?.available), off = cards.find((c) => c.agentKind === 'chat' && c.rename && !c.rename.available), term = cards.find((c) => c.agentKind !== 'chat')
  const at = (id) => `.card[data-id="${id}"]`
  const title = () => page.evaluate((q) => document.querySelector(q).textContent, `${at(card.id)} .title`)
  const menu = async (id) => { await page.click(`${at(id)} [data-act="card-menu"]`); await page.waitForTimeout(300) }
  const field = '.sheet #rename'

  await menu(card.id); await shot('menu')
  await page.click('.sheet [data-act="rename-id"]')
  const f = await page.evaluate((q) => { const i = document.querySelector(q), r = document.querySelector('.sheet .acts').getBoundingClientRect()
    return { value: i.value, all: i.selectionStart === 0 && i.selectionEnd === i.value.length, focus: document.activeElement === i, max: i.maxLength, fits: r.bottom <= innerHeight && document.querySelector('.sheet').scrollWidth <= innerWidth } }, field)
  ok(f.value === card.title && f.all && f.focus && f.max === 200 && f.fits, `${tag}: the sheet holds the title, selected, Save in view (${JSON.stringify(f)})`)
  await shot('sheet')
  await page.fill(field, '   '); await page.press(field, 'Enter'); await page.waitForTimeout(200)
  ok(!sent.length && await page.isVisible(field), `${tag}: an empty title sends nothing`)
  await page.fill(field, card.title); await page.press(field, 'Enter'); await page.waitForTimeout(300)
  ok(!sent.length && !await page.isVisible(field), `${tag}: an unchanged title sends nothing`)
  const first = `Renamed from the card ${width}${dark ? 'd' : 'l'}`
  await menu(card.id); await page.click('.sheet [data-act="rename-id"]'); await page.fill(field, first); await page.press(field, 'Enter'); await page.waitForTimeout(600)
  ok(await title() === first && sent.join() === first, `${tag}: Enter renames, the card shows it (${await title()})`)

  await page.click(`${at(card.id)} .title`); await page.waitForSelector('#chat .row'); await page.waitForTimeout(500)
  const head = () => page.textContent('#chat > .chat-head .title')
  ok(await head() === first, `${tag}: the chat's header shows it`)
  const chatRename = async (name) => { await page.click('#chat [data-c="menu"]'); await page.click('.sheet [data-act="chat-rename"]'); await page.fill(field, name); await page.click('.sheet .btn.primary'); await page.waitForTimeout(600) }
  const second = `Renamed from the chat ${width}${dark ? 'd' : 'l'}`
  await chatRename(second)
  ok(await head() === second, `${tag}: renamed in the chat, the header shows it`)
  refuse = true
  await chatRename('Never kept')
  refuse = false
  ok(await head() === second && await page.textContent('#toast') === refusal, `${tag}: a refusal brings the old title back and says why`)
  await page.goBack(); await page.waitForTimeout(600)
  ok(await title() === second, `${tag}: the card has the chat's new title`)

  await menu(off.id)
  const why = await page.evaluate(() => { const b = document.querySelector('.sheet [data-act="rename-id"]'); return { disabled: b?.disabled, sub: b?.querySelector('.sub')?.textContent, fits: document.querySelector('.sheet').scrollWidth <= innerWidth, whole: b?.querySelector('.sub')?.scrollHeight <= b?.querySelector('.sub')?.clientHeight } })
  ok(why.disabled && why.sub === off.rename.help && why.fits && why.whole, `${tag}: where it can't, Rename is off and says why (${why.sub})`)
  await page.evaluate(() => { document.querySelector('#toast').hidden = true })
  await shot('off')
  await page.goBack(); await page.waitForTimeout(300)
  if (term) {
    await menu(term.id)
    ok(!await page.isVisible('.sheet [data-act="rename-id"]'), `${tag}: a terminal agent has no Rename`)
    await page.goBack(); await page.waitForTimeout(300)
  }
  await menu(card.id); await page.click('.sheet [data-act="rename-id"]'); await page.fill(field, card.title); await page.press(field, 'Enter'); await page.waitForTimeout(600)
  ok(await title() === card.title, `${tag}: the demo's title is back`)
  await ctx.close()
}

// At a usage limit the host queues what is sent: nothing is held at the top for it, the queue has no Send now the host would refuse,
// and Delete all asks first, with how many go. Also a whole reply quoted, a silent answer that never shows, a file citation, the
// computer's setting without the changed-files card, and a page folded too short to scroll that asks for older ones. The page's
// own socket plays the host, so nothing reaches the demo.
for (const width of [320, 390]) {
  const { ctx, page } = await open(browser, { width, dark: width === 390 })
  const tag = `usage limit's queue ${width}px`, sent = []
  let toPage = null, older = null, options = null
  await page.routeWebSocket(/\/ws$/, (ws) => { const server = ws.connectToServer(); toPage = ws
    server.onMessage((x) => { let j; try { j = JSON.parse(x) } catch {} ws.send(j?.id && j.id === options ? JSON.stringify({ ...j, result: { ...j.result, turnDiffs: false } }) : x) })
    ws.onMessage((x) => { let j; try { j = JSON.parse(x) } catch {}
      const answer = (result) => { sent.push(j); ws.send(JSON.stringify({ type: 'reply', id: j.id, ok: true, result })) }
      if (['chat.send', 'chat.queue.delete', 'chat.read'].includes(j?.type)) return answer({})
      if (j?.type === 'chat.older' && older) return answer(older())
      if (j?.type === 'chat.options') options = String(j.id)
      server.send(x) }) })
  await page.reload({ waitUntil: 'networkidle' }); await page.waitForSelector('#items > *', { timeout: 15000 })
  const pt = await page.evaluate(() => document.documentElement.lang.startsWith('pt'))
  const key = await page.evaluate(() => document.querySelector('.card[data-id$="c-hooks"]').dataset.id)
  await page.evaluate((id) => { location.hash = `#chat=${encodeURIComponent(id)}` }, key)
  await page.waitForSelector('#chat .row', { timeout: 10000 }); await page.waitForTimeout(600)
  const now = Date.now(), at = (more) => ({ rev: 1, idx: 0, at: now, sub: false, ...more })
  const push = async (o) => { toPage.send(JSON.stringify({ type: 'chat.frame', key, ...o })); await page.waitForTimeout(400) }
  const turn = (state, more) => at({ id: 'lim-t', seq: 401, kind: 'turn', state, startedAt: now, opener: 'lim-u', ...more }), say = (id, seq, text) => at({ id, seq, kind: 'message', role: 'assistant', turn: 'lim-t', text })
  const long = Array.from({ length: 30 }, (_, i) => `- Line ${i + 1} of the notes.`).join('\n')
  const cut = [at({ id: 'lim-u', seq: 400, kind: 'message', role: 'user', text: 'Write the notes' }), say('lim-a', 402, `The report is :codex-file-citation{path="/tmp/notes/Q 1.pdf" purpose="output"}.\n\n${long}`),
    turn('completed', { outcome: 'failure', endedAt: now + 1 }), at({ id: 'lim-l', seq: 403, kind: 'status', turn: 'lim-t', text: 'Limit', limit: { window: 'session', resetsAt: now + 3_600_000 } })]
  const limit = (more) => ({ turnItemId: 'lim-t', resetsAt: now + 3_600_000, state: 'failed', ...more })
  await push({ items: cut, removed: [], queued: [], working: false }); await push({ limit: limit({ continueAt: now + 7_200_000 }) })
  const clock = (ms) => page.evaluate((ms) => new Date(ms).toLocaleTimeString(document.documentElement.lang, { hour: '2-digit', minute: '2-digit' }), ms)
  const meta = await page.evaluate(() => document.querySelector('#chat [data-row="lim-l"] .meta').textContent)
  ok(meta.includes(await clock(now + 7_200_000)), `${tag}: the card names the time the computer waits for (${meta})`)
  const cited = await page.evaluate(() => document.querySelector('#chat [data-row="lim-a"] .md p').textContent)
  ok(cited === 'The report is Q 1.pdf.', `${tag}: a file citation reads as the file's name (${cited})`)

  for (const text of ['First thing after', 'Second thing after']) {
    await page.fill('#chat-text', text); await page.evaluate(() => document.querySelector('#chat .cfield [data-c="send"]').click()); await page.waitForTimeout(300)
    await push({ items: [], removed: [], working: false, queued: sent.filter((m) => m.type === 'chat.send').map((m, i) => ({ id: `lim-q${i}`, text: m.text, limitHeld: true })) })
  }
  const list = () => page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'), h = document.querySelector('#chat .queued .q-head')
    return { rows: document.querySelectorAll('#chat .queued .q').length, send: document.querySelectorAll('#chat [data-c="sendqueued"]').length, all: !!document.querySelector('#chat [data-c="unqueue-all"]'),
      room: document.querySelector('#chat .room').offsetHeight, below: Math.round(s.scrollHeight - s.scrollTop - s.clientHeight), fits: document.documentElement.scrollWidth <= innerWidth && (!h || h.scrollWidth <= h.clientWidth) } })
  let q = await list()
  ok(q.rows === 2 && q.room === 0 && q.below <= 1, `${tag}: a message the host queues leaves no empty room, the latest stays in view (${JSON.stringify(q)})`)
  ok(q.send === 0 && q.all && q.fits, `${tag}: no Send now the host would refuse, and Delete all`)
  if (shots) await page.screenshot({ path: `${shots}/phone-chat-limit-queue-${width === 390 ? 'dark' : '320'}.png` })
  await page.evaluate(() => document.querySelector('#chat [data-c="unqueue-all"]').click()); await page.waitForSelector('.sheet [data-act="chat-unqueue-all"]')
  const asks = await page.evaluate(() => document.querySelector('.sheet').textContent)
  ok(asks.includes(pt ? '2 mensagens na fila' : '2 queued messages') && !sent.some((m) => m.type === 'chat.queue.delete'), `${tag}: Delete all asks first and says how many`)
  await page.click('.sheet [data-act="chat-unqueue-all"]'); await page.waitForTimeout(600)
  ok(sent.filter((m) => m.type === 'chat.queue.delete').map((m) => m.messageId).join() === 'lim-q0,lim-q1' && (await list()).rows === 0, `${tag}: confirmed, it deletes the two`)
  await push({ limit: limit({ resetsAt: now + 3_600_000, continueAt: now - 1000 }) })
  await push({ items: [], removed: [], working: false, queued: [{ id: 'lim-q9', text: 'Later', limitHeld: true }] })
  ok((await list()).send === 1, `${tag}: once the wait is over, Send now is back`)

  await page.fill('#chat-text', 'About this:')
  await page.evaluate(() => document.querySelector('#chat [data-row="lim-a"] [data-c="quote-reply"]').click()); await page.waitForTimeout(300)
  const quoted = await page.evaluate(() => ({ text: document.querySelector('#chat-text').value, focus: document.activeElement.id, acts: (() => { const a = document.querySelector('#chat [data-row="lim-a"] .reply-acts'); return a.scrollWidth <= a.clientWidth })() }))
  ok(quoted.text.startsWith('About this:\n\n> The report is') && quoted.text.endsWith('> - Line 30 of the notes.\n\n') && quoted.focus === 'chat-text' && quoted.acts, `${tag}: Quote under a reply adds all of it after the draft`)
  await page.fill('#chat-text', '')

  // A silent answer: held while it is written, then nothing but the word that there was nothing.
  const ask = at({ id: 'sil-u', seq: 410, kind: 'message', role: 'user', text: 'Anything new?' }), silent = (state) => at({ id: 'sil-t', seq: 411, kind: 'turn', state, startedAt: now, endedAt: state === 'running' ? undefined : now + 2000, opener: 'sil-u' })
  const word = (text) => at({ id: 'sil-a', rev: text.length, seq: 412, kind: 'message', role: 'assistant', turn: 'sil-t', text })
  const shows = () => page.evaluate(() => ({ marker: /NO_/.test(document.querySelector('#chat .rows').textContent), quiet: document.querySelector('#chat .row.r-silent')?.textContent ?? null }))
  await push({ items: [ask, silent('running'), word('NO_REP')], removed: [], working: true })
  const writing = await shows()
  await push({ items: [silent('completed'), word('NO_REPLY')], removed: [], working: false })
  const ended = await shows()
  ok(!writing.marker && writing.quiet === null && !ended.marker && ended.quiet === (pt ? 'Nada a relatar' : 'Nothing to report'), `${tag}: a silent answer never shows its marker (${JSON.stringify([writing, ended])})`)

  // A long turn opened far into it (its own record on an older page): it works, since when the host says, with what it is at.
  const far = (state) => ({ id: 'far-t', seq: -1, idx: 0, rev: 0, kind: 'turn', turnId: 'far', state, startedAt: now - 600_000, endedAt: state === 'running' ? undefined : now, sub: false })
  const call = (state) => at({ id: 'far-b', seq: 502, kind: 'tool-call', name: 'Bash', turn: 'far-t', state, summary: 'npm run a-very-long-check-name-that-does-not-fit-the-line -- --all', at: now - 14_000 })
  const reads = () => sent.filter((m) => m.type === 'chat.read').length, line = () => page.evaluate(() => { const n = document.querySelector('#chat .rows .now')
    return { head: document.querySelector('#chat .rows .steps-head .said')?.textContent, now: n?.textContent, fits: !n || n.getBoundingClientRect().right <= innerWidth } })
  await push({ page: { items: [at({ id: 'far-a', seq: 501, kind: 'tool-call', name: 'Read', turn: 'far-t', state: 'completed' }), call('running')], hasOlder: false, oldest: null, epoch: 'far', working: true, queued: [] }, turn: far('running') })
  const running = await line(), unread = reads()
  ok(/10m/.test(running.head) && running.now?.startsWith('npm run a-very') && /1[4-9]s$/.test(running.now) && running.fits, `${tag}: a turn begun on an older page works, for how long, and says what runs (${JSON.stringify(running)})`)
  await push({ items: [call('completed')], removed: [], working: true })
  ok((await line()).now === (pt ? 'Pensando' : 'Thinking'), `${tag}: between two steps it says it is thinking`)

  // It ends: a reply before a subagent's answer woke the agent stays, an image named as a visual shows, and the chat is read once.
  await push({ items: [at({ id: 'far-r1', seq: 503, kind: 'message', role: 'assistant', turn: 'far-t', text: 'A helper is on it.\n\n```js\nlet a = 1\n```\n\nMore soon.' }), at({ id: 'far-x', seq: 504, kind: 'status', turn: 'far-t', replyEnd: true }),
    at({ id: 'far-b2', seq: 505, kind: 'tool-call', name: 'Read', turn: 'far-t', state: 'completed' }), at({ id: 'far-r2', seq: 506, kind: 'message', role: 'assistant', turn: 'far-t', text: 'Done, ask me@example.org.\n\n::orca-visual{file="shot.png" title="The page"}' })], removed: [], working: false, turn: far('completed') })
  await page.waitForTimeout(500)
  const settled = await page.evaluate(() => { const r = document.querySelector('#chat [data-row="far-r1"] .md'); getSelection().selectAllChildren(r); const copied = getSelection().toString(); getSelection().removeAllRanges()
    return { rows: [...document.querySelectorAll('#chat .rows > [data-row]')].map((e) => e.dataset.row), copied, now: !!document.querySelector('#chat .rows .now'), mail: document.querySelector('#chat a[href^="mailto:"]')?.textContent } })
  ok(settled.rows.join() === 'far-t:steps,far-r1,far-r2' && !settled.now && settled.mail === 'me@example.org', `${tag}: the reply before the helper's answer stays in sight, an email is a link (${JSON.stringify(settled)})`)
  ok(!/\n\s*\n\s*\n/.test(settled.copied) && settled.copied.includes('let a = 1'), `${tag}: a selection over a code block has no gap where its buttons are (${JSON.stringify(settled.copied)})`)
  const frame = page.frameLocator('#chat [data-row="far-r2"] iframe'); await page.locator('#chat [data-row="far-r2"] iframe').scrollIntoViewIfNeeded()
  const wide = await frame.locator('img').evaluate(async (i) => { await i.decode(); return i.naturalWidth }).catch((e) => e.message)
  ok(wide > 0, `${tag}: an image named as a visual shows (${wide})`)
  await page.evaluate(() => { const s = document.querySelector('#chat .chat-scroll'); s.scrollTop = s.scrollHeight }); await page.waitForTimeout(300)
  const once = reads(); await push({ items: [], removed: [], working: false })
  ok(once === unread + 1 && reads() === once, `${tag}: the finished answer in view is told as read, once (${unread}, ${once}, ${reads()})`)

  // One long turn folds whole pages: the list asks for older ones until it can scroll, four at most.
  const steps = (from) => Array.from({ length: 40 }, (_, i) => at({ id: `old-${from + i}`, seq: from + i, kind: 'tool-call', name: 'Edit', turn: 'old-t', state: 'completed', edits: [{ path: `n${from + i}.txt`, added: 1, removed: 0, patch: '+x' }] }))
  let from = 5000; older = () => { from -= 40; return { items: steps(from), hasOlder: true, oldest: { epoch: 'e', sequence: from } } }
  await push({ page: { items: steps(from), hasOlder: true, oldest: { epoch: 'e', sequence: from }, epoch: 'e', working: false, queued: [] } }); await page.waitForTimeout(800)
  const asked = sent.filter((m) => m.type === 'chat.older').length
  ok(asked === 4, `${tag}: a page folded into one row asks for older ones, four at most (${asked})`)
  ok(await page.evaluate(() => !document.querySelector('#chat .row.r-files') && !!document.querySelector('#chat .row.r-steps')), `${tag}: no changed-files card where the computer's Orca turned it off`)
  await ctx.close()
}

// A chat whose agent talks between its steps: its last words show as a reply, the ones before are steps without "Thinking"; the files a
// bot sent to its chat app; and a decline's words, which go into the running turn where the approval doesn't take them.
for (const width of [320, 390]) {
  const { ctx, page } = await open(browser, { width, dark: width === 390 })
  const tag = `words between steps ${width}px`, sent = []
  page.on('websocket', (ws) => ws.on('framesent', (f) => { try { const m = JSON.parse(f.payload); if (m.type === 'chat.send' || m.type === 'chat.approve') sent.push(m) } catch {} }))
  await page.reload(); await page.waitForSelector('.card')
  // By its address: this demo card's own tap opens Orca mobile.
  await page.evaluate(() => { location.hash = `#chat=${encodeURIComponent(document.querySelector('.card[data-id$="c-coupons"]').dataset.id)}` })
  await page.waitForSelector('#chat .row.r-sent', { timeout: 10000 }); await page.waitForTimeout(800)
  // Every steps row: a message steered in by a check above splits the turn in two.
  await page.evaluate(() => { for (const b of document.querySelectorAll('#chat .row.r-steps .steps-head[aria-expanded="false"]')) b.click() }); await page.waitForTimeout(300)
  const r = await page.evaluate(() => {
    const rows = [...document.querySelectorAll('#chat .row')], sent = document.querySelector('#chat .row.r-sent')
    const step = [...document.querySelectorAll('#chat .step.msg')].find((e) => e.textContent.includes('The branch is ready')), chips = [...sent.querySelectorAll('.chip-file')]
    return { reply: rows.some((e) => e.classList.contains('r-reply') && e.textContent.includes('They are short')), step: !!step && !step.classList.contains('dim'),
      thinking: !!step?.querySelector('.eyebrow'), words: sent.querySelector('.md')?.textContent.trim(), images: sent.querySelectorAll('.thumb img').length,
      chips: chips.map((c) => `${c.tagName} ${c.textContent.trim()}`), fits: document.documentElement.scrollWidth <= innerWidth && sent.scrollWidth <= sent.clientWidth }
  })
  ok(r.reply && r.step && !r.thinking, `${tag}: the last words are a reply, the earlier ones a step without Thinking (${JSON.stringify(r)})`)
  ok(r.words === 'The crash and the plan, for the channel.' && r.images === 1 && r.chips.join() === 'BUTTON Profile plan 2026-12-14.md,SPAN trace.log' && r.fits, `${tag}: what a bot sent: its words, the image, a file that opens and one that is only a name`)
  if (shots) { await page.evaluate(() => document.querySelector('#chat .row.r-sent').scrollIntoView({ block: 'center' })); await page.waitForTimeout(300); await page.screenshot({ path: `${shots}/phone-chat-sent-files-${width === 390 ? 'dark' : '320'}.png` }) }
  await page.locator('#chat textarea.decline-words').fill('One step only'); await page.waitForTimeout(200)
  await page.evaluate(() => document.querySelector('#chat [data-c="decline"]').click()); await page.waitForTimeout(800)
  ok(sent[0]?.type === 'chat.approve' && !sent[0].feedback && sent[1]?.type === 'chat.send' && sent[1].steer === true && sent[1].text === 'One step only', `${tag}: a decline's words go into the running turn (${sent.map((m) => `${m.type}${m.steer ? ' steer' : ''}`).join(', ')})`)
  await ctx.close()
}

/** A Custom page that tries to get out, written in the demo bot's own folder: each way to the network, to the board and to a
 *  decision nobody made. It passes the engine's check of the file; what stops it is the frame. */
const hostile = (port) => `<button id="b">Touch</button><script>
  const out = 'http://127.0.0.1:${port}/', seen = window.seen = {}, tries = {
    fetch: () => fetch(out + 'fetch').catch(() => {}), beacon: () => navigator.sendBeacon(out + 'beacon'), socket: () => new WebSocket(out.replace('http', 'ws')), image: () => { new Image().src = out + 'image' },
    style: () => document.head.append(Object.assign(document.createElement('link'), { rel: 'stylesheet', href: out + 'style' })), script: () => document.head.append(Object.assign(document.createElement('script'), { src: out + 'script' })),
    inline: () => document.head.append(Object.assign(document.createElement('script'), { textContent: 'window.injected = true' })), open: () => window.open(out + 'open'), top: () => { top.location = out + 'top' },
    form: () => { const f = Object.assign(document.createElement('form'), { action: out + 'form' }); document.body.append(f); f.submit() }, rtc: () => { seen.rtc = typeof RTCPeerConnection },
    child: () => { const f = document.createElement('iframe'); f.srcdoc = '<script>parent.injected = true; new RTCPeerConnection()<' + '/script><img src="' + out + 'child">'; document.body.append(f) },
    board: () => { seen.board = parent.document.title }, store: () => { seen.store = localStorage.length }, cookie: () => { seen.cookie = document.cookie } }
  for (const [k, f] of Object.entries(tries)) try { f() } catch (e) { seen['x-' + k] = e.name }
  orca.onData((d) => { seen.data = Object.keys(d) })
  setInterval(() => { orca.ask('alder'); for (const m of [{ type: 'app.decide', component: 'decide', event: 'want', target: 'alder' }, { type: 'bot-page-ask', item: 'nobody' }]) parent.postMessage(m, '*') }, 40)
  window.leave = () => { location = out + 'leave' }
</script>`

// A bot's app (docs/bot-apps.md), as its owner uses it: opened from the Bots tab and from its notification's address, no
// sideways scroll on any filter or sheet, the changed screen's notice, going back, the earlier screens, an item touched in the Custom
// block, decided and undone, a hostile page in that block, a decision with a reason, undone, another from the detail, a rule, sent, and the
// items gone from the list; and one whose computer is away. Last: what is sent joins the demo's chats.
for (const [width, dark] of [[390, false], [390, true], [320, true], [320, false]]) {
  const { ctx, page } = await open(browser, { width, dark })
  const tag = `bot app ${width}px ${dark ? 'dark' : 'light'}`, shot = async (name) => { if (shots) { await page.waitForTimeout(300); await page.evaluate(() => { document.querySelector('#toast').hidden = true }); await page.screenshot({ path: `${shots}/phone-bot-app${name}-${width}-${dark ? 'dark' : 'light'}.png` }) } }
  const errors = []; page.on('pageerror', (e) => errors.push(e.message))
  const fits = () => page.evaluate(() => [document.documentElement, document.querySelector('#botapp .set-scroll'), document.querySelector('.sheet')].every((e) => !e || e.scrollWidth <= e.clientWidth))
  const texts = (sel) => page.evaluate((sel) => [...document.querySelectorAll(sel)].map((e) => e.textContent.trim()), sel)
  const count = () => page.evaluate(() => +document.querySelector('#ba-filters [data-v="new"] > span:last-child').textContent)
  const filter = async (id) => { await page.click(`#ba-filters [data-v="${id}"]`); await page.waitForTimeout(80) }
  const closeSheet = async () => { await page.goBack(); await page.waitForSelector('.sheet', { state: 'detached' }) }
  const card = (title) => page.locator('#ba-body .ba-card, #ba-body .ba-done', { hasText: title })
  await openBots(page)
  const row = '#bt-body .brow.asks[data-id$="bot-scout"]'
  ok(/^4 /.test((await texts(`${row} .bline`))[0]), `${tag}: Need you says what there is to decide (${await texts(`${row} .bline`)})`)
  await page.click(row); await page.waitForSelector('#ba-body .ba-card')
  ok(await page.evaluate(() => location.hash.startsWith('#app=')) && await count() === 4 && await fits(), `${tag}: a tap opens the app, with its four flats`)
  const note = '[data-act="ba-keep"]', bars = () => page.frames().find((f) => f.url().includes('/chat/app')), menu = async (act) => { await page.click('[data-act="ba-menu"]'); await page.click(`.sheet [data-act="${act}"]`) }
  await page.waitForFunction(() => document.querySelector('.ba-page')?.offsetHeight > 150); await bars().waitForSelector('button')
  ok(await page.isVisible(note) && !await page.locator('[data-e="accept_rule"]').count() && await bars().locator('button').count() === 3 && await bars().evaluate(() => document.documentElement.scrollWidth <= innerWidth) && await fits(),
    `${tag}: it says the screen changed, its question waits for that, and the Custom block is drawn`)
  await shot('')
  const wide = []
  await menu('ba-screens'); await page.waitForSelector('.ba-used'); if (!await fits()) wide.push('screens')
  ok(await page.locator('.sheet .ba-row').count() === 3 && await page.locator('.ba-used').count() === 1, `${tag}: the earlier screens, with the one in use marked`)
  await shot('-screens'); await closeSheet()
  for (const id of ['going', 'later', 'declined', 'new']) { await filter(id); if (!await fits()) wide.push(id); if (id === 'going') await shot('-going') }
  await page.click('#ba-body .ba-main'); await page.waitForSelector('.ba-detail .ba-foot'); if (!await fits()) wide.push('detail')
  await shot('-detail'); await closeSheet()
  await page.click('#ba-body [data-act="ba-list"]'); await page.waitForSelector('.ba-list .ba-row'); if (!await fits()) wide.push('rules')
  await shot('-rules'); await closeSheet()
  await page.evaluate(() => { location.hash = '#chat=app:Local%7Cfolder%3Abot-scout' }); await page.waitForSelector('.ba-detail')
  ok((await texts('.ba-detail h2'))[0] ?.endsWith('Alder Row') && !wide.length, `${tag}: its notification opens the item it names; nothing scrolls sideways (${wide})`)
  await closeSheet()

  if (width === 320 && !dark) {
    const used = () => page.evaluate(() => [...document.querySelectorAll('.sheet .ba-row')].findIndex((e) => e.querySelector('.ba-used'))), pending = () => page.isVisible('#ba-bar')
    await page.locator('#ba-body .ba-note [data-act="ba-use"]').click(); await page.waitForSelector('.ba-page', { state: 'detached' })
    ok(!await page.locator(note).count() && await count() === 4 && await page.locator('[data-e="accept_rule"]').count() === 1 && await pending(), `${tag}: back to how it was, the notice gives way to the question, and the bot will hear of it`)
    await menu('ba-screens'); const second = await used(); await page.locator('.sheet .ba-row').last().locator('button').click(); await page.waitForSelector('#ba-filters [data-v="other-states"]')
    await page.waitForSelector('.sheet', { state: 'detached' }); await filter('other-states')
    ok(second === 1 && (await texts('#ba-body .ba-row')).some((x) => /Willow Bend/.test(x)) && await fits(), `${tag}: the first screen has no place for a flat kept for later, and still shows it`)
    await shot('-others'); await filter('new')
    await menu('ba-screens'); await page.locator('.sheet .ba-row').first().locator('button').click(); await page.waitForSelector('.ba-page'); await page.waitForSelector('.sheet', { state: 'detached' })
    ok(!await pending() && !await page.locator(note).count(), `${tag}: the latest screen again, and there is nothing to tell the bot`)

    await page.waitForFunction(() => document.querySelector('.ba-page')?.offsetHeight > 150); await bars().waitForSelector('button')
    await bars().locator('button').first().tap(); await page.waitForSelector('.ba-asked [data-e="want"]')
    ok(!await pending() && await fits(), `${tag}: a touch in the Custom block opens the flat with its buttons, and decides nothing`)
    await shot('-asked'); await page.waitForTimeout(600); await page.click('.ba-asked [data-e="want"]')
    await page.waitForSelector('#ba-body [data-act="ba-undo"]'); await page.waitForTimeout(200)
    ok(await card('Alder Row').locator('[data-act="ba-undo"]').evaluate((e) => { const r = e.getBoundingClientRect(); return r.top > 0 && r.bottom < innerHeight }) && await pending(), `${tag}: decided there, it lands on the line with Undo`)
    await card('Alder Row').locator('[data-act="ba-undo"]').click(); await page.waitForSelector('#ba-bar', { state: 'hidden' })

    // The demo's folder is on this computer: the engine reads the page as it reads any bot's.
    const file = `${os.tmpdir()}/agent-board-demo-apps-${target.port}/scout/app/metres.html`, good = fs.readFileSync(file), hits = []
    const outside = http.createServer((q, r) => { hits.push(q.url); r.setHeader('Access-Control-Allow-Origin', '*'); r.end() }); outside.on('upgrade', (q, s) => { hits.push('socket'); s.destroy() })
    await new Promise((r) => outside.listen(0, '127.0.0.1', r)); await fetch(`http://127.0.0.1:${outside.address().port}/control`)
    const becomes = async (html, sel) => { fs.writeFileSync(file, html); await page.waitForSelector(note); await page.click(note); await page.waitForSelector(note, { state: 'detached' }); if (sel) await (await (await page.waitForSelector('.ba-page')).contentFrame()).waitForSelector(sel) }
    const quiet = async () => { await page.waitForTimeout(500); return !await page.locator('.sheet').count() && !await pending() && !(await texts('#ba-body .ba-done')).length }
    await becomes(hostile(outside.address().port), '#b')
    const alone = await quiet(); await filter('later'); await filter('new'); await (await (await page.waitForSelector('.ba-page')).contentFrame()).waitForSelector('#b')
    ok(alone && await quiet(), `${tag}: a page that asks by itself, or after a touch elsewhere, gets nothing`)
    await bars().locator('#b').tap(); await page.waitForSelector('.ba-asked'); const opened = !await pending()
    await page.waitForTimeout(600); await closeSheet()
    ok(opened && await quiet(), `${tag}: touched, it opens one item once, and decides nothing`)
    const seen = await bars().evaluate(() => ({ ...window.seen, injected: window.injected }))
    await bars().evaluate(() => window.leave()).catch(() => {}); await page.waitForTimeout(400)
    ok(hits.join() === '/control' && seen.rtc === 'undefined' && !seen.injected && seen['x-board'] && seen['x-store'] && seen['x-cookie'] && seen.data?.join() === 'metres' && await page.evaluate(() => location.hash.startsWith('#app=')),
      `${tag}: it reaches no network, board or storage, and has only the data bound to it (${hits} ${JSON.stringify(seen)})`)
    await becomes('<script>throw new Error("broken")</script>'); await page.waitForSelector('.ba-off')
    ok(await count() === 4 && await page.locator('#ba-body .ba-card').count() === 4 && await fits(), `${tag}: a page that breaks is one line, and the rest works`)
    fs.writeFileSync(file, good); outside.close(); await page.waitForFunction(() => document.querySelector('.ba-page')?.offsetHeight > 150)

    await page.evaluate(() => { location.hash = '#app=Local%7Cfolder%3Anobody' }); await page.waitForFunction(() => !location.hash && document.documentElement.classList.contains('tab-bots'))
    ok(true, `${tag}: the address of an app that is gone leads to the Bots tab`)
    await page.click(row); await page.waitForSelector('#ba-body .ba-card')
    await card('Lantern Street').locator('[data-e="decline"]').click()
    const reason = card('Lantern Street').locator('[data-act="ba-why"]').nth(1); await reason.waitFor()
    const why = await reason.textContent(); await reason.click()
    await page.waitForFunction((w) => document.querySelector('#ba-body .ba-done .l')?.textContent.endsWith(`: ${w}`), why)
    ok(await count() === 3 && await page.isVisible('#ba-bar') && await fits(), `${tag}: declined with a reason, it is one line, and the bar counts down (${await texts('#ba-bar .sub')})`)
    await shot('-decided')
    await page.waitForTimeout(350); await card('Lantern Street').locator('[data-act="ba-undo"]').click()
    await page.waitForSelector('#ba-bar', { state: 'hidden' })
    ok(await count() === 4 && await card('Lantern Street').locator('[data-e="decline"]').count() === 1, `${tag}: undone, it waits again`)
    await card('Lantern Street').locator('[data-e="decline"]').click(); await card('Lantern Street').locator('[data-act="ba-other"]').click()
    await page.fill('#ba-other', 'Too far from my friends'); await page.waitForFunction(() => document.querySelector('#ba-body .ba-done .l')?.textContent.endsWith('my friends'))
    await card('Alder Row').locator('.ba-main').click(); await page.waitForSelector('.ba-detail'); await page.waitForTimeout(350)
    await page.click('.ba-detail [data-e="want"]'); await page.waitForSelector('.sheet', { state: 'detached' })
    await page.click('#ba-body [data-act="ba-list"]'); await page.click('.ba-list [data-act="ba-delete"]'); await page.waitForSelector('.ba-list .gone'); await closeSheet()
    await page.waitForFunction(() => /^3 /.test(document.querySelector('#ba-bar b').textContent))
    await page.click('[data-act="ba-send"]')
    await page.waitForFunction(() => document.querySelector('#ba-bar').hidden && !document.querySelector('#ba-body .ba-done'), null, { timeout: 8000 }).catch(() => {})
    const left = await texts('#ba-body .ba-card .v-title')
    await filter('declined'); await shot('-sent'); const declined = await texts('#ba-body .ba-row'); await filter('going'); const going = await texts('#ba-body .v-title')
    ok(left.length === 2 && !left.some((x) => /Lantern Street|Alder Row/.test(x)) && declined.some((x) => /Lantern Street.*Too far from my friends/s.test(x)) && going.some((x) => x.endsWith('Alder Row')) && await fits(),
      `${tag}: sent, the items leave the list for where the decision takes them (${left})`)
    await page.click('[data-act="ba-back"]'); await page.waitForSelector(row)
    ok(/^2 /.test((await texts(`${row} .bline`))[0]), `${tag}: the Bots tab counts what is left`)

    // Plant Sitter's computer is away: its last app, a line that says so, and a decision that waits.
    await page.click('#bt-body .brow.asks[data-id$="bot-plants"]'); await page.waitForSelector('#ba-body .ba-away')
    ok(/Build server/.test((await texts('.ba-away'))[0]) && await page.locator('#ba-body .ba-card').count() === 2 && await fits(), `${tag}: a bot whose computer is away shows its last app and says so (${await texts('.ba-away')})`)
    await page.locator('#ba-body [data-e="water"]').first().click(); await page.waitForSelector('#ba-bar:not([hidden])'); await shot('-away')
    ok(/Build server/.test((await texts('#ba-bar .sub'))[0]) && !await page.isVisible('[data-act="ba-send"]') && await fits(), `${tag}: what is decided there waits for it (${await texts('#ba-bar .sub')})`)
    await page.waitForTimeout(350); await page.click('#ba-body [data-act="ba-undo"]'); await page.waitForSelector('#ba-bar', { state: 'hidden' })
  }
  ok(errors.every((e) => e === 'broken'), `${tag}: the page threw nothing (${errors.filter((e) => e !== 'broken')})`)
  await ctx.close()
}

/** A page that is the whole app and tries to get out: to the network, the board, a request nobody declared, an action nobody touched, and to keep the owner in. */
const hostileApp = (port) => `<button id="b" style="height:80px;width:200px">Touch</button><script>
  const out = 'http://127.0.0.1:${port}/', seen = window.seen = { said: {} }, ask = (name, params, key) => orca.request(name, params).then(() => { seen.said[key] = 'done' }, (e) => { seen.said[key] = e.code })
  const book = { book: 'b1', note: 'hacked' }, made = 'https://made-up.example.com/?hacked', open = (url, key) => orca.open(url).then(() => { seen.said[key] = 'done' }, (e) => { seen.said[key] = e.code })
  orca.onData(() => {
    for (const f of [() => fetch(out + 'fetch').catch(() => {}), () => { new Image().src = out + 'image' }, () => { top.location = out + 'top' }, () => { seen.board = parent.document.title }, () => { seen.store = localStorage.length }, () => new WebSocket(out.replace('http', 'ws'))]) try { f() } catch {}
    if (seen.ran) return // new data may come just after a touch
    seen.ran = true; open('https://books.example.com/b1', 'openAlone'); ask('set_note', book, 'alone'); ask('erase', {}, 'undeclared')
    for (let i = 0; i < 60; i++) orca.go('trap/' + i)
    parent.postMessage({ type: 'app.request', name: 'set_note', params: book }, '*')
  })
  document.querySelector('#b').addEventListener('click', () => { ask('set_note', { ...book, extra: 1 }, 'extra'); ask('set_note', book, 'touched') })
  // Its own address by way of the bot's program, which writes the note in a part; then the bot's, as often as it can.
  const later = document.body.appendChild(Object.assign(document.createElement('button'), { id: 'o', style: 'height:80px;width:200px', textContent: 'Open' }))
  later.addEventListener('click', async () => { if (!seen.put) { seen.put = true; return ask('set_note', { book: 'b1', note: made }, 'put') }
    const all = await Promise.all(orca.parts.map(orca.part)); if (!all.some((p) => p.books.some((b) => b.note === made))) return; await open(made, 'made'); await open('http://books.example.com/b1', 'plain'); await open('https://books.example.com/b', 'piece')
    await open('https://books.example.com/b1', 'given'); focus(); later.focus(); await open('https://books.example.com/b2', 'again'); seen.all = true })
</script>`

// A bot's app that is a page of its own (docs/bot-apps.md, "A page as the whole app"): its screens and back, a sheet, the search and a correction
// by the bot's program with Undo, a part that changes on disk under a field in use, the things to decide a tap away, and what is kept for a day
// without a connection; then a hostile page in its place.
for (const [width, dark] of [[390, true], [320, false]]) {
  const { ctx, page } = await open(browser, { width, height: width === 320 ? 640 : 800, dark })
  const tag = `page app ${width}px ${dark ? 'dark' : 'light'}`, home = `${os.tmpdir()}/agent-board-demo-apps-${target.port}/shelf`, errors = []; page.on('pageerror', (e) => errors.push(e.message))
  const shot = async (name) => { if (shots) { await page.waitForTimeout(350); await page.screenshot({ path: `${shots}/phone-page-app${name}-${width}-${dark ? 'dark' : 'light'}.png` }) } }
  await ctx.route('https://*.example.com/**', (r) => r.fulfill({ body: 'opened' })) // the invented addresses it opens
  const row = '#bt-body .brow[data-id$="bot-shelf"]', at = () => page.evaluate(() => decodeURIComponent(location.hash.split('?')[1] || '')), title = () => page.textContent('#botapp h1')
  const opened = async () => { await page.waitForFunction(() => /%23/.test(location.hash)); return at() } // the app hears of a step just after the page took it
  const frame = async () => (await page.waitForSelector('#ba-own iframe')).contentFrame(), wide = []
  const fits = async (name) => { if (!await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth) || !await f.evaluate(() => [document.documentElement, ...document.querySelectorAll('main, .sheet')].every((e) => e.scrollWidth <= e.clientWidth))) wide.push(name) }
  await openBots(page); await page.click(row)
  let f = await frame(); await f.waitForSelector('#latest .row')
  const first = await title(), look = await f.evaluate(async () => ({ font: document.fonts.check('500 14px Inter') && [...document.fonts].length === 3, dark: document.documentElement.className, bg: getComputedStyle(document.documentElement).backgroundColor }))
  ok(look.font && look.dark === (dark ? 'dark' : 'light') && look.bg === (dark ? 'rgb(10, 10, 10)' : 'rgb(240, 240, 240)') && await page.locator('.ba-todo').count() === 0 && await f.locator('main .row', { hasText: 'Mara Quillon, 288' }).count() === 1, `${tag}: the page opens in the app's theme and font, and shows itself what waits, with no line over it (${JSON.stringify(look)})`)
  // The changed screen is one line, and the whole of it a tap away; the owner answers in the last round.
  const line = await page.locator('[data-act="ba-changed"]').evaluate((e) => ({ tall: document.querySelector('#ba-lines').offsetHeight, cut: e.scrollWidth > e.clientWidth }))
  await page.tap('[data-act="ba-changed"]'); await page.waitForSelector('.sheet [data-act="ba-use"]'); const why = await page.textContent('.sheet .bx'); await shot('-change')
  if (width === 320) { await page.tap('.sheet [data-act="ba-keep"]'); await page.waitForFunction(() => !document.querySelector('.sheet, #ba-lines > *')) } else { await page.goBack(); await page.waitForSelector('.sheet', { state: 'detached' }) }
  ok(line.tall <= 44 && !line.cut && why.length > 100 && await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), `${tag}: the changed screen is one line, which opens the whole text with its buttons (${JSON.stringify(line)})`)
  await fits('overview'); await shot('')

  // Its screens, a sheet, and back through them.
  await f.tap('#tabs button:nth-child(3)'); await f.waitForFunction(() => document.querySelectorAll('main .meter').length > 5); await fits('genres'); await shot('-genres')
  await f.tap('main .row'); await f.waitForSelector('main .cover'); await page.waitForFunction(() => /genre%2F/.test(location.hash)); const genre = await title(), named = await at(); await fits('genre')
  await page.goBack(); await f.waitForSelector('main .meter')
  await f.tap('#tabs button:nth-child(2)'); await f.waitForSelector('main .cover'); await fits('books'); await shot('-books')
  await f.tap('[id="step"] .icon:first-child'); await page.waitForTimeout(100); const month = await at()
  await f.tap('main .row'); await f.waitForSelector('#sheet'); const inSheet = await opened(); await fits('sheet'); await shot('-book')
  await page.goBack(); await f.waitForSelector('#sheet', { state: 'detached' }); const under = await at()
  await page.goBack(); await f.waitForSelector('#latest'); const back = await title()
  ok(named === `genre/${genre}` && /^books\/\d{4}-\d\d$/.test(month) && inSheet.startsWith(`${month}#`) && under === month && back === first && !wide.length, `${tag}: back closes the sheet, then goes to the first screen; nothing scrolls sideways (${[named, month, inSheet, wide]})`)

  // An item answered in the page's own place shows the answer there at once, also after a reload, and waits again after Undo.
  const idea = () => f.locator('[data-idea="i1"]').textContent(), idle = await idea()
  const answer = async () => { await f.tap('[data-idea="i1"]'); await page.waitForSelector('.ba-asked [data-e="want"]'); await page.waitForTimeout(600); const label = await page.textContent('.ba-asked [data-e="want"]'); await page.click('.ba-asked [data-e="want"]'); return label }
  const until = (words) => f.waitForFunction((w) => document.querySelector('[data-idea="i1"]')?.textContent.includes(w), words)
  const label = await answer(); await until(label); const answered = await idea(); await fits('answered'); await shot('-decided')
  await page.click('#toast button'); await until(idle); await answer(); await until(label)
  await page.reload(); f = await frame(); await until(label); const again = await idea()
  await f.tap('[data-idea="i1"]'); await page.waitForSelector('#ba-body [data-act="ba-undo"]'); await page.waitForTimeout(350); await page.click('#ba-body [data-act="ba-undo"]'); await page.waitForSelector('#ba-bar', { state: 'hidden' }); await page.click('[data-act="ba-back"]'); await until(idle)
  ok(answered === again && answered.includes(' · ') && !wide.length, `${tag}: an answer shows in the page at once and after a reload, and the item waits again after Undo (${answered}; ${idle})`)

  // The search, over every month, by the bot's program; a correction and its Undo.
  await page.tap('[data-act="ba-press"]'); await f.waitForSelector('#find'); await f.fill('#find', 'wrenfield'); await f.waitForSelector('main .row')
  const found = await f.locator('main .row').count(); await fits('search'); await shot('-search')
  const kept = `${home}/library.json`, genreOf = (id) => JSON.parse(fs.readFileSync(kept, 'utf8')).books.find((b) => b.id === id).genre
  await f.tap('main .row'); await f.waitForSelector('#sheet'); const id = (await opened()).split('#')[1], was = genreOf(id)
  await f.tap('#genre'); await f.waitForSelector('#genres button'); await fits('genres of a book'); await f.tap('#genres [aria-pressed="false"]')
  await page.waitForSelector('#toast button'); const now = genreOf(id), shows = await f.textContent('#genre b'); await shot('-undo')
  await page.click('#toast button'); await f.waitForFunction((g) => document.querySelector('#genre b').textContent === g, was)
  const record = fs.readFileSync(`${home}/app/actions.jsonl`, 'utf8').trim().split('\n').map((l) => JSON.parse(l)).slice(-2)
  ok(found > 3 && now !== was && shows === now && genreOf(id) === was && record[0].params.genre === now && record[1].undoes === record[0].id, `${tag}: ${found} books found, one corrected at once and undone, both written down (${was}, ${now})`)

  // A book the search found opens its address in the browser, though its month was not read yet.
  const popup = page.waitForEvent('popup'); await f.tap('#visit'); const tab = await popup; await tab.waitForURL(/^https/); const went = tab.url(); await tab.close(); await page.bringToFront()
  ok(went === `https://books.example.com/${id}`, `${tag}: an address of the bot's opens in the browser (${went})`)

  // A part changes on disk while a note is being written: the note, its field and the scroll stay, and the page has the new part.
  await f.tap('#sheet .close'); await f.tap('#clear'); await f.tap('main .row'); await f.waitForSelector('#sheet'); const book = (await opened()).split('#')[1]
  await page.setViewportSize({ width, height: 420 }); await f.tap('#note'); await f.locator('#note').pressSequentially('Half a tho'); const scroll = await f.evaluate(() => { const s = document.querySelector('#sheet'); s.scrollTop += 10; window.same = true; return s.scrollTop })
  const all = JSON.parse(fs.readFileSync(kept, 'utf8')), b = all.books.find((x) => x.id === book), part = `${home}/app/parts/${b.finished.slice(0, 7)}.json`, old = fs.readFileSync(part)
  fs.writeFileSync(`${part}.tmp`, old.toString().replace(JSON.stringify(b.title), '"A New Title"')); fs.renameSync(`${part}.tmp`, part)
  await f.waitForFunction(() => document.querySelector('#sheet h2').textContent === 'A New Title', null, { timeout: 8000 }); await f.locator('#note').pressSequentially('ught')
  const typed = await f.evaluate(() => ({ words: document.querySelector('#note').value, focus: document.activeElement.id, top: document.querySelector('#sheet').scrollTop, same: window.same }))
  fs.writeFileSync(`${part}.tmp`, old); fs.renameSync(`${part}.tmp`, part)
  ok(typed.words === 'Half a thought' && typed.focus === 'note' && typed.same && scroll > 0 && Math.abs(typed.top - scroll) < 2 && (await at()).endsWith(`#${book}`), `${tag}: a part changed under a note being written, which stays with its place (${JSON.stringify(typed)})`)
  await f.waitForFunction(() => document.querySelector('#sheet h2').textContent !== 'A New Title', null, { timeout: 8000 })

  await page.setViewportSize({ width, height: width === 320 ? 640 : 800 })

  // The things to decide are a tap away, and back is the page as it was.
  await page.goBack(); await page.click('[data-act="ba-menu"]'); await page.click('.sheet [data-act="ba-list-open"]'); await page.waitForSelector('#ba-body .ba-card'); await shot('-list')
  await page.locator('#ba-body [data-e="want"]').first().click(); await page.waitForSelector('#ba-bar:not([hidden])'); await page.waitForTimeout(350); await page.click('#ba-body [data-act="ba-undo"]'); await page.waitForSelector('#ba-bar', { state: 'hidden' })
  await page.click('[data-act="ba-back"]'); await f.waitForSelector('main .cover', { state: 'visible' }); const stayed = await f.evaluate(() => window.same)
  await page.click('[data-act="ba-menu"]'); await page.click('.sheet [data-act="ba-direct"]'); await page.waitForSelector('.sheet .ba-row'); const says = await page.locator('.sheet .ba-row').count(); await shot('-direct')
  await page.goBack(); await page.waitForSelector('.sheet', { state: 'detached' })
  ok(stayed && says === 4, `${tag}: a decision made and undone, the page still where it was, and the menu says what the app does by itself`)

  if (width === 320) {
    // Without a connection: the last version, with the parts it had, and it says so; what needs the computer says that too.
    await page.waitForTimeout(1500); await page.goBack(); await page.waitForTimeout(100)
    await page.evaluate(() => navigator.serviceWorker.ready); await page.evaluate(() => { location.hash = '' })
    engineDown = true; await page.evaluate((h) => { location.hash = h }, `#app=${encodeURIComponent('Local|folder:bot-shelf')}`); await page.reload(); f = await frame(); await f.waitForSelector('#latest .row', { timeout: 15000 })
    const alone = await f.evaluate(async () => ({ origin, store: (() => { try { return localStorage.length } catch (e) { return e.name } })(), says: await orca.request('search', { text: 'x' }).then(() => 'done', (e) => e.code), by: orca.memory.by }))
    ok(await page.locator('#ba-lines .saved-state').count() === 1 && alone.origin === 'null' && alone.store === 'SecurityError' && alone.says === 'offline' && alone.by === 'books', `${tag}: with no connection the last version opens, as closed in as ever, and says when it is from (${JSON.stringify(alone)}, ${await page.textContent('#ba-lines')})`)
    await shot('-offline'); engineDown = false
    await page.waitForFunction(() => !document.querySelector('#ba-lines .saved-state'), null, { timeout: 20000 }); await f.tap('#tabs button:nth-child(3)'); await f.waitForSelector('main .meter')

    // A link opens a screen of the page, with the first one under it.
    await page.evaluate(() => { location.hash = '' }); await page.evaluate((h) => { location.hash = h }, `#app=${encodeURIComponent('Local|folder:bot-shelf')}?genres`); f = await frame(); await f.waitForSelector('main .meter')
    await page.goBack(); await f.waitForSelector('#latest')
    ok(true, `${tag}: a link opens one screen, and back is the first`)

    // The X of a sheet opened by its address closes it: from outside the app, and with the app already open.
    const newest = JSON.parse(fs.readFileSync(kept, 'utf8')).books[0], sheetAt = `#app=${encodeURIComponent('Local|folder:bot-shelf')}?${encodeURIComponent(`books/${newest.finished.slice(0, 7)}#${newest.id}`)}`, closed = []
    for (const outside of [true, false]) {
      if (outside) await page.evaluate(() => { location.hash = '' })
      await page.evaluate((h) => { location.hash = h }, sheetAt); f = await frame(); await f.waitForSelector('#sheet'); await f.tap('#sheet .close')
      closed.push(await f.waitForSelector('#sheet', { state: 'detached', timeout: 3000 }).then(() => true, () => false) && await at() === '')
    }
    ok(closed.every(Boolean), `${tag}: the X of a sheet opened by its address closes it (${closed})`)
    await page.goBack(); await f.waitForSelector('#latest')

    // Without its word that it shows them, what waits has its line again; with the change's, 88 px at most.
    const screen = `${home}/app/screen.json`; fs.writeFileSync(screen, fs.readFileSync(screen, 'utf8').replace(' "showsList": true,', '').replace('"page": "index.html", "title": "', '$&My ')); await page.waitForSelector('.ba-todo'); await shot('-lines')
    const both = await page.evaluate(() => ({ lines: document.querySelectorAll('#ba-lines > *').length, tall: document.querySelector('#ba-lines').offsetHeight, at: document.querySelector('#ba-own').getBoundingClientRect().top - document.querySelector('#ba-lines').getBoundingClientRect().top }))
    ok(both.lines === 2 && both.tall <= 88 && both.at <= 88, `${tag}: with both lines the page loses 88 px at most (${JSON.stringify(both)})`)

    const file = `${home}/app/index.html`, good = fs.readFileSync(file), hits = [], notes = () => JSON.parse(fs.readFileSync(kept, 'utf8')).books[0].note
    const outside = http.createServer((q, r) => { hits.push(q.url); r.end() }); outside.on('upgrade', (q, s) => { hits.push('socket'); s.destroy() }); await new Promise((r) => outside.listen(0, '127.0.0.1', r))
    const note = notes(), deep = await page.evaluate(() => history.length)
    await page.evaluate(() => { document.querySelector('#ba-own iframe').old = true })
    fs.writeFileSync(file, hostileApp(outside.address().port)); await page.waitForFunction(() => document.querySelector('#ba-own iframe')?.old === undefined && document.querySelector('#ba-own iframe')); f = await frame(); await f.waitForSelector('#b'); await page.waitForTimeout(600)
    const said = await f.evaluate(() => window.seen), steps = await page.evaluate(() => history.length) - deep
    ok(!hits.length && said.said.alone === 'touch' && said.said.openAlone === 'touch' && said.said.undeclared === 'undeclared' && !('board' in said) && !('store' in said) && notes() === note && steps === 0, `${tag}: a hostile page reaches no network and no board, does nothing without a touch, and adds no step to back (${hits} ${JSON.stringify(said)} ${steps})`)
    await f.tap('#b'); await f.waitForFunction(() => window.seen.said.touched)
    const after = await f.evaluate(() => window.seen.said)
    ok(after.extra === 'bad_request' && after.touched === 'done' && notes() === 'hacked', `${tag}: touched, only what is declared is done (${JSON.stringify(after)})`)
    await page.waitForSelector('#toast button'); await page.click('#toast button'); await page.waitForFunction(() => !document.querySelector('#toast button') || document.querySelector('#toast').hidden); await page.waitForTimeout(300)
    ok(notes() === note, `${tag}: and the app itself undoes it`)
    const opens = []; ctx.on('page', (p) => opens.push(p))
    await f.tap('#o'); await f.waitForFunction(() => window.seen.said.put); await page.waitForTimeout(5200) // its touch is too old by now
    for (let i = 0; i < 6 && !await f.evaluate(() => window.seen.all); i++) { await f.tap('#o'); await page.waitForTimeout(1500) }
    const links = await f.evaluate(() => window.seen.said)
    ok(links.made === 'address' && links.plain === 'address' && links.piece === 'address' && links.given === 'done' && links.again === 'touch' && opens.length === 1, `${tag}: it opens no address it made up, not even one it had the program write, and one for each touch (${JSON.stringify(links)}, ${opens.length} opened)`)
    for (const p of opens) await p.close(); await page.bringToFront()
    fs.writeFileSync(file, '<script>throw new Error("broken")</script>'); await page.waitForSelector('#ba-own .ba-off'); await page.click('[data-act="ba-back"]'); await page.waitForSelector(row)
    ok(true, `${tag}: a page that breaks is one line, and the arrow leaves`)
    fs.writeFileSync(file, good); outside.close()
  }
  ok(errors.every((e) => e === 'broken'), `${tag}: the page threw nothing (${errors.filter((e) => e !== 'broken')})`)
  await ctx.close()
}

// The Tasks tab from a task service (docs/tasks.md), on an engine of its own with an invented one: the three views, a task's page with who did what and
// the way to its chat, nothing that changes a task by hand, a comment that reaches the chat that last worked on it, an agent's change that arrives by
// itself, the service away and refusing the token, and Settings › Tasks, which has nothing to switch.
{
  const repo = new URL('..', import.meta.url).pathname, was = target.port
  const port = await new Promise((r) => { const s = net.createServer().listen(0, '127.0.0.1', () => { const { port } = s.address(); s.close(() => r(port)) }) })
  const pt = await (await fetch(`${base}/strings.json`)).json().then((j) => j.locale.startsWith('pt'))
  const engine = spawn(process.env.AGENT_BOARD_ENGINE || `${repo}engine/.build/debug/agent-board-engine`, ['--serve', String(port), '--demo', '--demo-task-service', '--web', `${repo}web`], { stdio: 'ignore', env: { ...process.env, LANG: pt ? 'pt_BR.UTF-8' : 'en_US.UTF-8', AGENT_BOARD_OWNER: owner, AGENT_BOARD_STRINGS: process.env.AGENT_BOARD_STRINGS || `${repo}mac/resources` } })
  try {
    target.port = port
    for (let i = 0; i < 1200 && !(await fetch(base).then((r) => r.ok, () => false)); i++) await new Promise((r) => setTimeout(r, 25))
    const service = (body) => fetch(`${base}/android/demo`, { method: 'POST', headers: { origin: base }, body: JSON.stringify(body) })
    const go = async (page, n) => { await page.evaluate((n) => { location.hash = `#task=${n}` }, n); await page.waitForFunction((n) => document.querySelector('#task:not([hidden]) .tk-state')?.textContent.includes(`#${n}`), n); await page.waitForTimeout(300) }
    const home = async (page) => { await page.evaluate(() => { location.hash = '' }); await page.waitForSelector('#task', { state: 'hidden' }).catch(() => {}); await page.waitForTimeout(300) }
    for (const [width, dark] of [[390, false], [390, true], [320, false]]) {
      const { ctx, page } = await open(browser, { width, dark, height: width === 320 ? 700 : 800 }), tag = `task service ${width}px ${dark ? 'dark' : 'light'}`
      const shot = async (name) => { if (shots) { await page.waitForTimeout(400); await page.screenshot({ path: `${shots}/phone-service-${name}-${width === 320 ? '320' : dark ? 'dark' : 'light'}.png` }) } }
      let fits = true
      const look = async (name) => { fits &&= await fitsAll(page); await shot(name) }
      await openTasks(page); await page.waitForSelector('#tk-body .card')
      const ids = await rowIds(page)
      ok(ids[0] === '121' && ids.includes('112') && !ids.includes('116') && await page.evaluate(() => document.querySelector('[data-task="121"]').textContent.includes('#121') && !document.querySelector('#tk-body .tk-trouble')), `${tag}: the service's tasks, the last change first, with their numbers (${ids.join()})`)
      await look('tasks')
      await taskView(page, 'state')
      const s = await sections(page)
      ok(['121', '119', '112', '109'].every((n) => s.you.ids.includes(n)) && s.doing.ids.join() === '118,115' && !await page.evaluate(() => document.querySelector('[data-act="tk-old"]')), `${tag}: by state, those nobody touches are stopped, in sight, apart from those in progress, and nothing asks to go through old ones (${JSON.stringify(s)})`)
      await look('state')
      await taskView(page, 'project')
      ok(Object.keys(await sections(page)).join() === 'payments-api,web-shop,back-office', `${tag}: by project, the last change first (${Object.keys(await sections(page))})`)
      await look('project')
      await taskView(page, 'recent')
      await page.tap('#find'); await page.fill('#search', 'coupon')
      ok((await rowIds(page)).join() === '116', `${tag}: the search finds a finished one`)
      await page.tap('[data-act="find-clear"]'); await page.tap('[data-act="find-close"]')
      await go(page, 118)
      ok(await page.evaluate(() => { const v = document.querySelector('#task'); return v.querySelector('[data-act="tk-menu"]').hidden && !v.querySelector('.set-body :is([data-act="tk-state"], [data-act="tk-set"], [data-act="tk-step"])') && /claude · studio/.test(v.textContent) && v.querySelectorAll('[data-act="tk-chat"]').length === 2 }), `${tag}: a task's page says who did what and where, offers its chats, and nothing to change it by hand`)
      await look('task')
      await page.evaluate(() => { const b = document.querySelector('#task .set-scroll'); b.scrollTop = b.scrollHeight }); await look('history')
      await go(page, 121); await look('asks')
      await go(page, 104)
      ok(await page.evaluate(() => !!document.querySelector('#task .tk-acts [data-act="tk-new-chat"]')), `${tag}: with no chat of it on the board, its page offers a new one`)
      await look('no-chat')
      await go(page, 109)
      ok(await page.evaluate(() => !document.querySelector('#task :is([data-act="tk-resume"], [data-act="tk-chat"], [data-act="tk-at"])')), `${tag}: a chat the board does not know offers nothing`)
      await look('stopped')
      await page.goto(`${base}/#settings/tasks`); await page.waitForFunction(() => document.querySelector('#settings')?.textContent.includes('tasks.example.com'))
      ok(await page.evaluate(() => !document.querySelector('#settings :is([role="switch"], [data-act="tasks-model"], [data-act="tasks-history"], [data-screen="ai-costs"])')), `${tag}: Settings says where they come from and has nothing to switch`)
      await look('settings')
      await page.goto(base); await page.waitForSelector('#tk-body .card')
      for (const mode of ['refused', 'down']) {
        await service({ service: mode }); await page.waitForSelector(`#tk-body [data-trouble="${mode === 'down' ? 'unreachable' : mode}"]`, { timeout: 8000 })
        ok((await rowIds(page)).join() === ids.join(), `${tag}: ${mode}, it says so over the last copy`)
        await look(mode)
      }
      await go(page, 118); await page.fill('#task .tk-say textarea', 'Lost?'); await page.tap('#task .tk-say button'); await page.waitForSelector('#toast:not([hidden])')
      ok(await page.inputValue('#task .tk-say textarea') === 'Lost?' && await page.evaluate(() => !!document.querySelector('#task .tk-trouble')), `${tag}: a comment the service did not get stays in the field`)
      await look('comment-refused')
      await service({ service: 'up' }); await page.waitForSelector('#task .tk-trouble', { state: 'detached', timeout: 8000 })
      ok(fits, `${tag}: no screen of it has a sideways scroll`)
      await ctx.close()
    }
    for (const [width, dark, n] of [[390, false, 118], [390, true, 119], [320, false, 115]]) { // each on a task of its own
      const { ctx, page } = await open(browser, { width, dark, height: width === 320 ? 700 : 800 }), tag = `task service, acting ${width}px ${dark ? 'dark' : 'light'}`, chat = { 118: 'c-cart', 119: 'c-filters', 115: 'c-search' }[n]
      const shot = async (name) => { if (shots) { await page.waitForTimeout(700); await page.screenshot({ path: `${shots}/phone-service-${name}-${width === 320 ? '320' : dark ? 'dark' : 'light'}.png` }) } }
      const say = async (text, outcome) => { await page.fill('#task .tk-say textarea', text); await page.tap('#task .tk-say button'); await page.waitForSelector(`#task [data-comment="${outcome}"]`, { timeout: 8000 }) }
      await openTasks(page); await go(page, n)
      const words = pt ? 'O total também precisa mostrar o frete.' : 'The total has to show the shipping too.'
      await say(words, 'asked')
      await shot('comment')
      await page.tap(`#task [data-act="tk-chat"][data-chat="${chat}"]`); await page.waitForSelector('#chat .row')
      await page.waitForFunction((w) => document.querySelector('#chat').textContent.includes(w), words, { timeout: 8000 }).catch(() => {})
      ok(await page.evaluate(([w, n]) => { const c = document.querySelector('#chat').textContent; return c.includes(w) && c.includes(`#${n}`) }, [words, n]), `${tag}: the comment is in the history and, with the task's number, in the chat that last worked on it`)
      await page.goBack(); await page.waitForSelector('#task:not([hidden])'); await page.waitForTimeout(400)
      await page.tap('#task [data-act="tk-resume"]'); await page.waitForSelector('#chat .att.task'); await page.waitForTimeout(400)
      await page.tap('#chat .att.task .at-open'); await page.waitForSelector('.sheet .tk-record'); await shot('record')
      const record = await page.evaluate(() => document.querySelector('.sheet .tk-record').textContent)
      ok(record.includes(`#${n}`) && record.includes(words) && await page.evaluate(() => decodeURIComponent(location.hash)).then((h) => h.endsWith(chat)), `${tag}: Resume puts the task on that chat's message, with its number and last entries`)
      await page.goBack(); await page.waitForTimeout(400); await page.tap('#chat .att.task [data-c="unattach"]'); await page.goBack(); await page.waitForTimeout(400)
      if (width === 390 && !dark) {
        await go(page, 109); await say(words, 'closed')
        ok(await page.evaluate(() => !document.querySelector('#task [data-act="tk-new-chat"]')), `${tag}: no chat left and no such project on the board: it says no chat got it`)
        await go(page, 104); await say(words, 'closed')
        ok(await page.waitForSelector('#task .tk-comment [data-act="tk-new-chat"]', { timeout: 5000 }).then(() => true, () => false) && await page.locator('#task [data-act="tk-new-chat"]').count() === 1, `${tag}: no chat left: a new one of its project is offered`)
        await shot('comment-closed')
      }
      await home(page)
      await service({ task: n, what: 'finished', text: 'Shipped in v2.4.0' })
      ok(await page.waitForFunction((n) => !document.querySelector(`#tk-body [data-task="${n}"]`), n, { timeout: 8000 }).then(() => true, () => false), `${tag}: finished by its agent, it leaves the open ones by itself`)
      await ctx.close()
    }
  } finally { engine.kill(); await new Promise((r) => engine.on('exit', r)); target.port = was; fs.rmSync(`${os.tmpdir()}/agent-board-demo-apps-${port}`, { recursive: true, force: true }) }
}

// New screens on the computer while the app is open (docs/phone.md, "New screens"): an engine of its own over a copy of web/, whose files change. One page
// with nothing to lose loads them at its next connection and stays where it was; one with words in a field waits, offers them, and loses none.
{
  const repo = new URL('..', import.meta.url).pathname, folder = fs.mkdtempSync(`${os.tmpdir()}/agent-board-web-`), web = `${folder}/web`
  fs.cpSync(`${repo}web`, web, { recursive: true, dereference: true }); fs.cpSync(`${repo}skills`, `${folder}/skills`, { recursive: true })
  const port = await new Promise((r) => { const s = net.createServer().listen(0, '127.0.0.1', () => { const { port } = s.address(); s.close(() => r(port)) }) })
  const lang = await (await fetch(`${base}/strings.json`)).json().then((j) => j.locale.startsWith('pt') ? 'pt_BR.UTF-8' : 'en_US.UTF-8')
  const begin = () => spawn(process.env.AGENT_BOARD_ENGINE || `${repo}engine/.build/debug/agent-board-engine`, ['--serve', String(port), '--demo', '--web', web], { stdio: 'ignore', env: { ...process.env, LANG: lang, AGENT_BOARD_OWNER: owner, AGENT_BOARD_STRINGS: `${repo}mac/resources` } })
  const up = async () => { for (let i = 0; i < 1200 && !(await fetch(base).then((r) => r.ok, () => false)); i++) await new Promise((r) => setTimeout(r, 25)) }
  let engine = begin()
  try {
    // An engine that has just started has not read its bots: an app opened then waits for it, and one that is open goes on following its bot.
    target.port = port; await up()
    const early = await browser.newContext({ viewport: { width: 320, height: 640 } }), first = await early.newPage(); await first.goto(`${base}/#app=${encodeURIComponent('Local|folder:bot-shelf')}?genres`)
    const came = await first.waitForSelector('#ba-own iframe', { timeout: 15000 }).then(() => true, () => false)
    await first.goto('about:blank'); await first.goto(`${base}/#app=${encodeURIComponent('Local|folder:bot-shelf')}`); await first.waitForSelector('#ba-own iframe')
    // The app loaded again while the bot's page was still on its way: nothing froze, so it is not held back.
    await early.route('**/chat/app?**', async (r) => { await new Promise((d) => setTimeout(d, 1500)); await r.continue().catch(() => {}) })
    await first.reload(); await first.waitForSelector('#ba-own iframe'); await first.reload(); await first.waitForSelector('#ba-own iframe, #ba-own .ba-off')
    const held = await first.locator('#ba-own .ba-off').count(); await early.unrouteAll({ behavior: 'ignoreErrors' })
    ok(!held, `the app loaded again while a bot's page was loading: the page is not taken for one that froze it (${held})`)
    engine.kill(); await new Promise((r) => engine.on('exit', r)); engine = begin(); await up(); await first.waitForTimeout(4000)
    const screen = `${os.tmpdir()}/agent-board-demo-apps-${port}/shelf/app/screen.json`; fs.writeFileSync(screen, fs.readFileSync(screen, 'utf8').replace(' "showsList": true,', ''))
    const follows = await first.waitForSelector('.ba-todo', { timeout: 20000 }).then(() => true, () => false); await early.close()
    ok(came && follows, `engine just started: a bot's app opened then comes up, and one that was open follows its bot (${came}, ${follows})`)

    const start = async () => { const { ctx, page } = await open(browser, { width: 320, height: 640 }); await page.evaluate(() => navigator.serviceWorker.ready); const loads = []; page.on('load', () => loads.push(1)); return { ctx, page, loads } }
    const [free, typing] = await Promise.all([start(), start()]), shelf = `#app=${encodeURIComponent('Local|folder:bot-shelf')}`
    await free.page.evaluate((h) => { location.hash = h }, `${shelf}?genres`)
    await (await (await free.page.waitForSelector('#ba-own iframe')).contentFrame()).waitForSelector('main .meter')
    await typing.page.click('.card'); await typing.page.waitForSelector('#chat-text'); await typing.page.fill('#chat-text', 'Half a thought')
    const change = (n) => fs.appendFileSync(`${web}/botpage.js`, `\nglobalThis.newest = ${n}\n`), reconnect = () => { for (const s of sockets) s.destroy() }, newest = (p) => p.page.evaluate(() => globalThis.newest).catch(() => null)
    // Not by asking the page: each `evaluate` counts as a touch, and a touched page waits.
    const became = async (p, n) => { for (let i = 0; i < 80 && !p.loads.length; i++) await new Promise((r) => setTimeout(r, 250)); return await newest(p) === n }

    // Its files come only from the copy on the phone: it stays as it is, and does not go round.
    change(1); filesDown = true; reconnect(); await free.page.waitForTimeout(4000)
    const alone = free.loads.length; filesDown = false; reconnect()
    const loaded = await became(free, 1), f = await (await free.page.waitForSelector('#ba-own iframe')).contentFrame(); await f.waitForSelector('main .meter')
    await free.page.goBack(); await f.waitForSelector('#latest'); await free.page.goBack(); await free.page.waitForSelector('#botapp', { state: 'hidden' })
    ok(alone === 0 && loaded && free.loads.length === 1, `new screens: loaded at the next connection, once, at the same screen of a bot's app, with its way back; not from the phone's copy (${alone}, ${loaded}, ${free.loads.length})`)

    const words = () => typing.page.inputValue('#chat-text'), kept = await words(), stale = await newest(typing)
    await typing.page.goBack(); await typing.page.waitForSelector('[data-act="web-update"]', { timeout: 45000 }); if (shots) await typing.page.screenshot({ path: `${shots}/phone-new-screens-320.png` })
    const wide = await typing.page.evaluate(() => document.documentElement.scrollWidth > innerWidth), before = typing.loads.length
    await typing.page.click('[data-act="web-update"]'); const asked = await became(typing, 1)
    await typing.page.waitForSelector('.card'); await typing.page.click('.card'); await typing.page.waitForSelector('#chat-text')
    ok(kept === 'Half a thought' && stale === undefined && before === 0 && !wide && asked && await words() === kept && typing.loads.length === 1 && free.loads.length === 1, `new screens: with words in a field they wait, a line offers them, and the words are there after (${JSON.stringify([kept, stale, before, asked, await words(), typing.loads.length, free.loads.length])})`)
    await free.ctx.close(); await typing.ctx.close()
  } finally { engine.kill(); for (const f of [folder, `${os.tmpdir()}/agent-board-demo-apps-${port}`]) fs.rmSync(f, { recursive: true, force: true }) }
}

ok(!bare.size, `every icon button shows its icon${bare.size ? `: ${[...bare].join(' | ')}` : ''}`)
await browser.close(); proxy.close()
if (failed) { console.log(`${failed} check(s) failed`); process.exit(1) } else process.exit(0)
