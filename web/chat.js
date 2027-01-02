// The phone's own chat view (docs/phone.md, "The chat"): a card's structured chat, full screen, at `#chat=<card id>`.
// The engine holds the host's stream (`chat.open` … `chat.close`) and sends `chat.frame` lines; this page keeps the
// items, draws them (lib.js turns them into rows and Markdown) and sends what the person does. Nothing is sent to the
// agent without a tap: Send, Stop, a prompt's option, a queued message's delete. The newest page of each recently
// opened chat is kept on the phone (saved.js), with the images and visuals it showed: a saved chat shows at once, offline too, and the engine sends only
// what came since (`chat.open {known}`). When the chat has an Inbox row waiting (inbox.js), its AI card shows after the
// last message: the state, the summary and Go ahead; it is no message (never copied, quoted or queued).
import { place } from './update.js'
import { DRAFT_MAX, DRAFT_MAX_AGE, chatPeople, cliNeeds, cliRuns, leadingCommand, leadsWith, safeHref, addOlder, plainText, tokenCount, modelLabel, runReason, draftAttachOf, draftAttachments, failedSend, newPending, pendingItem, restoredText, settlePending, agentRow, appendQuote, applyFrame, composerOpen, chatRows, chatStatus, chatToSave, draftOf, duration, editorBox, escapeHtml as esc, filePaths, markdown, offlineLabel, pruneDrafts, quoteMarks, restoreChat, sentText, REWIND_FILES_CAP, returnedMessage, returnedText, rewindBlock, rewindFilesWords, rewindTargets, rewindWords, saveDraft, sendNowInterrupts, steerItem, steering, chatItems, cutNeedsOlder, splitAttachments, splitVisuals, backgroundWork, backgroundSummary, taskKindLabel, taskStateWord, suggestionChip, wantsExpand, agentName, isUsageCommand, usageAccountLabel, usageNote, usageRows, queuedLabel, usageOffered, withUsageCommand, inboxCardShown, offersGoAhead, rowBrief, stepWords, stepFailed, failureLine, turnSummaryWords, usageLimitCut, limitCard, limitHolds, limitNext, limitTitle, noticeLabel, withoutCards, withoutForming, closeOpen, compactionLabel, retryLabel, switchLabel, LIMIT_CONTINUE_TEXT, mentionPick, mentionHits, expandMentions, collapseMentions, livePicks, mentionEdit, mentionAt, mentionGroups, rememberMention, fileRef, inboxAge, interactionCommand, markdownReturn, hiddenEdit, stripHidden, signInTarget, signInState, rowScrollTop, shortCount, suggestionSwipe, sendAllOffer, sendAllWhy, queueRefusal, planChecklist, inline, toolOutputText, groupMember, fitRecords, joinMessages, sameAttach, splitRecords, TASKS_MESSAGE_MAX, imageKind, imageName, pastedFiles, sharedText, mascotHtml } from './lib.js'
import { effortChip, goAheadButton, inboxPill, inboxRowOfCard, inboxSparkle, inboxWhen, sparkle } from './inbox.js'
import { cardRecord, chatTasksSheet, taskCard, tasksOfChat, tasksShow } from './tasks.js'
import { dropChat, keptOf, loadChat, mediaId, saveChat } from './saved.js'
import { shell, stepBack } from './shell.js'
import { closeViewer, initViewer, openViewer } from './viewer.js'
import { sharedFile, sharedLanded, sharedRemoved, suggestTarget } from './share.js'

/** What app.js lends: the connection, strings, icons, toasts, sheets, the board's cards and Orca mobile. */
let ui = null
/** The open chat, or null. */
let C = null
let ticker = null
const MAX_UPLOAD = 20 * 1024 * 1024
const STATUS_ICON = { waiting: 'hand-palm', working: 'circle-notch', done: 'check-circle' }

const $ = (sel, root = document) => root.querySelector(sel)
const t = (...a) => ui.t(...a)
const icon = (...a) => ui.icon(...a)

export function initChat(u) {
  ui = u
  initViewer(u)
  // An image that can't load shows the image placeholder, never a broken image.
  addEventListener('error', (e) => {
    const img = e.target
    if (img?.tagName !== 'IMG' || !img.closest('#chat .rows')) return
    recover(img)
  }, true)
  // A visual says it is loading until its frame has all of it.
  document.addEventListener('load', (e) => { if (e.target.tagName === 'IFRAME') e.target.closest('#chat .visual')?.classList.add('ready') }, true)
  addEventListener('message', (e) => {
    if (e.data?.type !== 'orca-visual-size') return
    for (const f of document.querySelectorAll('#chat iframe')) {
      if (f.contentWindow === e.source) f.style.height = `${Math.max(80, Math.min(1600, +e.data.height || 0))}px`
    }
  })
}

export const chatKey = () => C?.key ?? null
/** A message or a file is on its way, or did not go. */
export const chatSending = () => !!C?.pending.length || unsent.size > 0 || [...aside.values(), C?.attach || []].some((list) => list.some((a) => a.state !== 'ready'))

// MARK: Opening and closing

// Each chat's half-typed answers and notes to its questions and permissions, by item: kept on the phone, so leaving the
// chat or closing the app loses none.
const TYPED = 'ab.chat-typed'
function loadTyped() { try { return JSON.parse(localStorage.getItem(TYPED)) || {} } catch { return {} } }
const typing = new Map(Object.entries(loadTyped()).map(([key, x]) => [key, { declines: new Map(x.declines),
  answers: new Map(x.answers.map(([item, st]) => [item, new Map(st.map(([q, ids, other]) => [q, { ids: new Set(ids), other }]))])) }]))
/** Saves the open chat's; what was answered goes, here or elsewhere, and so do chats 30 days old or past the newest 50, as drafts. */
function keepTyped() {
  const open = ([item, x]) => (typeof x === 'string' ? x.trim() : x.size) && (C.items.get(item)?.resolution ?? 'pending') === 'pending'
  const answers = [...C.answers].filter(open).map(([item, st]) => [item, [...st].map(([q, a]) => [q, [...a.ids], a.other])]), declines = [...C.declines].filter(open)
  const { [C.key]: _, ...rest } = loadTyped(), all = answers.length || declines.length ? { ...rest, [C.key]: { at: Date.now(), answers, declines } } : rest
  const kept = Object.entries(all).filter(([, x]) => Date.now() - x.at <= DRAFT_MAX_AGE).sort((a, b) => b[1].at - a[1].at).slice(0, DRAFT_MAX)
  try { localStorage.setItem(TYPED, JSON.stringify(Object.fromEntries(kept))) } catch { /* kept while the app is open */ }
}
/** What only this page knows, for when it loads new screens (update.js): the message at the top. */
export function chatPlace() {
  if (C?.loaded) keepReading()
  return { at: C?.loaded ? { key: reading.key, at: reading.at, atGap: reading.atGap } : null }
}

/** Shows `key`'s chat (building the view once) and asks the engine for it. From the Inbox or a task: `at` the message (an item
 *  id) to show instead of the latest. `back`: no message was asked for, so a chat left for one of its tasks is where it was. */
export function showChat(key, { at = null, back = false } = {}) {
  if (C?.key === key) return
  closeEditor(true)
  closeViewer(true)
  if (C) { keepDraft(C.key, $('#chat-text')?.value || '', true); keepChat(true); closeStream(C.key); setAside() }
  selected = held = ''
  disarm()
  if (!typing.has(key)) typing.set(key, { answers: new Map(), declines: new Map() })
  C = { key, header: null, items: new Map(), epoch: null, queued: [], working: false, hasOlder: false, oldest: null, error: null, reconnecting: false, ended: false,
        open: new Set(), tools: new Set(), full: new Map(), ...typing.get(key), attach: [], options: null, loaded: false, pending: unsent.get(key) || [], filled: 0, lookedBack: 0,
        openedAt: Date.now(), savedAt: 0, live: false, restoring: null, files: new Map(), missing: new Set(), asked: new Set(), tasks: [], finished: [], workers: [], at,
        worker: !!navigator.serviceWorker?.controller, kept: new Set(), askedAt: 0, room: null, pin: null, compacting: false, retry: null, limit: null, autoPending: null, cut: null, askers: [], skill: null, cli: null, cliAt: 0, cliRun: null,
        picks: [], mentions: null, peerBots: [], mentionsAt: 0, menu: null, menuRows: [], fileHits: new Map() }
  unsent.delete(key)
  if (reading?.key === key) {
    if (back) Object.assign(C, reading)
    reading = null
  }
  // The saved copy, if any, before the engine is asked: chat.open names the items it already has.
  C.restoring = Promise.all([loadChat(key), keptOf(key)]).then(([sv, kept]) => {
    if (C?.key !== key || C.loaded || !sv?.items?.length) return
    C.kept = kept
    restoreChat(C, sv)
    C.header ??= sv.header
    C.savedAt = sv.savedAt
    C.loaded = true
    render('bottom')
  })
  let v = $('#chat')
  if (!v) { v = build(); document.body.append(v) }
  v.hidden = false
  document.documentElement.classList.add('in-chat')
  $('.rows', v).replaceChildren()
  $('.rows', v)._keyed = new Map()
  const ta0 = $('#chat-text')
  const drafts = loadDrafts()
  const draft = collapseMentions(draftOf(drafts, key))
  ta0.value = draft.text
  C.picks = draft.picks
  C.skill = drafts[key]?.skill || null
  // Attachments kept with the draft are already on the chat's computer: ready again, the thumbnail read from there.
  C.attach = [...draftAttachOf(drafts, key).map(restored), ...(aside.get(key) || [])]
  aside.delete(key)
  grow(ta0)
  if (ta0.value) ta0.setSelectionRange(ta0.value.length, ta0.value.length)
  render()
  drawMention()
  open()
  clearInterval(ticker)
  ticker = setInterval(() => { if ((C?.working || pillTicks) && !document.hidden) render() }, 1000)
}

/** The chat about to be left for one of its tasks: the row at the top of the view (none at the latest) and what is unfolded. */
let reading = place?.chat.at || null
export function keepReading() {
  const scroll = $('#chat .chat-scroll'), top = scroll.getBoundingClientRect().top
  const row = scroll.scrollHeight - scroll.scrollTop - scroll.clientHeight >= 80 &&
    [...scroll.querySelectorAll('.rows > [data-row]')].find((e) => e.getBoundingClientRect().bottom > top)
  reading = { key: C.key, at: row ? row.dataset.row : null, atGap: row ? row.getBoundingClientRect().top - top : undefined, open: C.open, tools: C.tools, full: C.full }
}

async function open() {
  const key = C.key
  await C.restoring
  if (C?.key !== key || !ui.connected()) return // `hello` opens it (chatReconnected)
  // The items on screen (saved, or from before the connection dropped): the engine joins its first page to them.
  C.askedAt = Date.now()
  const r = await ui.send('chat.open', { key, known: [...C.items.keys()], epoch: C.epoch })
  if (C?.key !== key) return
  if (!r.ok) {
    if (r.error?.code === 'not_found') dropChat(key)
    C.error = r.error?.message || t('Not connected'); render(); return
  }
  C.header = r.result
  C.error = null
  C.cliAt = 0
  C.readTo = null // an alert may have come since
  suggestTarget(C.header)
  if (C.header.canMarkRead) ui.send('agent.markRead', { workspaceId: C.header.workspaceId, quiet: true }, { quietly: true }) // the board shows it read
  render()
  loadOptions()
}

/** Leaves the chat for the board. */
export function hideChat() {
  if (!C) return
  closeEditor(true)
  closeViewer(true)
  keepDraft(C.key, $('#chat-text')?.value || '', true)
  keepChat(true)
  closeStream(C.key)
  setAside()
  C = null
  clearInterval(ticker)
  const v = $('#chat')
  if (v) v.hidden = true
  document.documentElement.classList.remove('in-chat')
}

/** Ends the engine's stream of a chat the person left (nothing to say when the connection is down). */
const closeStream = (key) => { if (ui.connected()) ui.send('chat.close', { key }) }

/** The connection came back (or the page returned to the screen): the engine forgot the chat, open it again. The items
 *  stay: the engine sends what is missing from them. Attachments that found no connection go up now. */
export function chatReconnected() {
  const all = [...aside, ...(C ? [[C.key, C.attach]] : [])]
  for (const [key, list] of all) for (const a of list) if (a.state === 'failed' && a.offline) upload(key, a)
  if (C) { C.error = null; open() }
}

/** The connection changed: the chat's offline line. */
export function chatRedraw() { if (C) render() }

/** A `chat.frame` line. */
export function chatLine(m) {
  if (m.type !== 'chat.frame' || !C || m.key !== C.key) return
  if (m.pickLost) return ui.toast(t(m.pickUnsure ? "Orca couldn't confirm that your choice was saved for new chats." : 'Your choice could not be saved for new chats.'), 'danger', 5)
  const worked = C.working
  applyFrame(C, m)
  // Another model may have answered this turn, or been switched to.
  if ((worked && !C.working) || m.items?.some((it) => it.switched)) loadOptions()
  if ('limit' in m) C.autoPending = null // the host said where the automatic continue stands now
  if (C.pending.length) C.pending = settlePending(C.pending, C)
  laterArrived(m)
  rewindSettled()
  if (C.ended) C.error = t('The chat\'s stream ended.')
  if (m.tasks || m.workers) redrawSubagentsSheet()
  if (C.reconnecting || C.ended) return render()
  // The workers are read apart and can come before the chat's first page: there is nothing to show yet.
  if (!C.live && !m.page && !m.whole) return render()
  C.loaded = true
  C.live = true
  C.savedAt = Date.now()
  keepChat()
  render(m.page ? 'bottom' : undefined)
  if (m.page || m.whole) { checkLast(); for (const box of document.querySelectorAll('#chat .rows .img-off.again')) again(box) }
}

// MARK: Kept on the phone: the newest page and what came after, as text (lib.js chatToSave), at most every 3 s and
// when the chat closes.

let saveTimer = 0
function keepChat(now = false) {
  clearTimeout(saveTimer)
  saveTimer = 0
  if (!C?.loaded || !C.items.size) return
  const c = C
  const write = () => saveChat({ key: c.key, openedAt: c.openedAt, savedAt: c.savedAt || Date.now(), header: c.header, ...chatToSave(c) })
  if (now) write(); else saveTimer = setTimeout(() => { saveTimer = 0; if (C === c) write() }, 3000)
}

// MARK: The view

function build() {
  const v = document.createElement('section')
  v.id = 'chat'
  v.setAttribute('aria-label', 'Chat')
  v.innerHTML = `
    <header class="chat-head">
      <button class="icon-btn" data-c="back" aria-label="${esc(t('Back'))}">${icon('arrow-left')}</button>
      <div class="ct"><div class="title"></div><div class="sub"></div></div>
      <button class="icon-btn" data-c="others" aria-label="${esc(t('Chats in this workspace'))}">${icon('chats')}</button>
      <button class="icon-btn" data-c="menu" aria-label="${esc(t('Actions'))}">${icon('dots-three')}</button>
    </header>
    <div class="chat-scroll"><div class="older"></div><div class="rows"></div><div class="ib-card" hidden></div><div class="blank" hidden></div><div class="chat-error"></div><div class="room" aria-hidden="true"></div></div>
    <button class="jump hide" data-c="jump" aria-label="${esc(t('Jump to latest'))}">${icon('arrow-down')}</button>
    <button class="subs-pill" data-c="subagents" hidden></button>
    <button class="side-pill tasks-pill" data-c="chat-tasks" aria-haspopup="dialog" hidden></button>
    <button class="side-pill later-pill" data-c="later" aria-haspopup="dialog" hidden></button>
    <footer class="composer">
      <div class="queued"></div>
      <div class="attached"></div>
      <div class="quote-row"></div>
      <div class="sugg-row"></div>
      <div class="mention-menu" hidden></div>
      <div class="cfield">
        <button class="icon-btn" data-c="plus" aria-label="${esc(t('Attach'))}">${icon('plus')}</button>
        <div class="tawrap">
          <div class="ta-marks" aria-hidden="true"></div>
          <textarea id="chat-text" rows="1" enterkeyhint="enter" autocomplete="off"></textarea>
          <button class="icon-btn expand" data-c="expand" hidden aria-label="${esc(t('Expand message'))}">${icon('arrows-out-simple')}</button>
        </div>
        <div class="chips"></div>
        <button class="icon-btn tool" data-c="save-later" hidden aria-label="${esc(t('Save for later'))}">${icon('bookmark-simple')}</button>
        <button class="icon-btn tool" data-c="copy-all" data-keep hidden aria-label="${esc(t('Copy all'))}">${icon('copy')}</button>
        <button class="icon-btn tool" data-c="clear" data-keep hidden aria-label="${esc(t('Clear message'))}">${icon('trash')}</button>
        <button class="send" data-c="send" aria-label="${esc(t('Send'))}">${icon('paper-plane-right')}</button>
      </div>
      <input type="file" id="chat-photos" accept="image/*" multiple hidden>
      <input type="file" id="chat-files" multiple hidden>
    </footer>
    <div class="editor" hidden role="dialog" aria-modal="true" aria-label="${esc(t('Message'))}">
      <header class="chat-head">
        <button class="icon-btn" data-c="collapse" aria-label="${esc(t('Collapse message'))}">${icon('arrows-in-simple')}</button>
        <div class="ct"><div class="title"></div></div>
        <button class="icon-btn" data-c="copy-all" data-keep aria-label="${esc(t('Copy all'))}">${icon('copy')}</button>
        <button class="icon-btn" data-c="clear" data-keep aria-label="${esc(t('Clear message'))}">${icon('trash')}</button>
      </header>
      <div class="edwrap"><div class="ta-marks" aria-hidden="true"></div><textarea id="editor-text" enterkeyhint="enter" autocomplete="off"></textarea></div>
      <footer class="ed-foot">
        <div class="meta"></div>
        <button class="send" data-c="send" aria-label="${esc(t('Send'))}">${icon('paper-plane-right')}</button>
      </footer>
    </div>`
  const scroll = $('.chat-scroll', v), ta = $('#chat-text', v)
  // The transcript stays at the latest while the composer opens, closes or grows, and while the keyboard opens.
  let pinned = true
  const resized = () => {
    if (!C) return
    const top = fitRoom(scroll)
    if (C.pin?.held) scroll.scrollTop = top
    else if (pinned && !C.pin) scroll.scrollTop = scroll.scrollHeight
  }
  new ResizeObserver(() => { v.style.setProperty('--composer-h', `${$('.composer', v).offsetHeight}px`); resized() }).observe($('.composer', v))
  new ResizeObserver(resized).observe(scroll)
  // The person's own touch takes the transcript from a sent message's hold; once its turn is over, the latest is followed again.
  for (const type of ['touchstart', 'wheel', 'pointerdown']) scroll.addEventListener(type, () => { if (C?.pin) { C.pin.held = false; if (C.pin.over) C.pin = null } }, { passive: true })
  // A list too short to scroll says nothing when pulled: the pull asks for what is older.
  for (const type of ['touchmove', 'wheel']) scroll.addEventListener(type, () => { if (scroll.scrollHeight <= scroll.clientHeight + 1) loadOlder() }, { passive: true })
  ta.addEventListener('focus', syncOpen)
  ta.addEventListener('blur', () => setTimeout(() => { syncOpen(); syncMention() }, 150)) // after the tap that took the focus has landed
  scroll.addEventListener('scroll', () => {
    pinned = scroll.scrollHeight - scroll.scrollTop - scroll.clientHeight < 80
    drawJump(scroll)
    noteRead()
    if (scroll.scrollTop < 400) loadOlder()
  }, { passive: true })
  // A kept attachment the computer says it no longer has leaves the draft; with no answer it stays, without its picture.
  $('.attached', v).addEventListener('error', async (e) => {
    const a = C?.attach[+e.target.closest?.('.att')?.dataset.i], url = a?.url
    if (!a?.restored || e.target.tagName !== 'IMG' || !url) return
    a.url = null
    const gone = await fetch(url, { method: 'HEAD' }).then((r) => r.status === 404, () => false)
    const i = C?.attach.indexOf(a) ?? -1
    if (i < 0) return
    if (!gone) return drawComposer()
    C.attach.splice(i, 1)
    keepDraft(C.key, ta.value, true)
    ui.toast(t('%@ is no longer on the computer.', a.name), 'danger')
    drawComposer()
  }, true)
  for (const x of [ta, $('#editor-text', v)]) x.addEventListener('beforeinput', () => { x._prev = x.value })
  // An image (or a file) on the clipboard is attached, as one picked with +; a paste with text of its own stays the field's.
  for (const x of [ta, $('#editor-text', v)]) x.addEventListener('paste', (e) => {
    const files = pastedFiles(e.clipboardData?.files, e.clipboardData?.getData('text/plain'))
    if (!files.length || !C || groupMember(C.header)) return
    e.preventDefault()
    pick(files)
  })
  ta.addEventListener('input', () => { pickEdit(ta); grow(ta); drawComposer(); keepDraft(C?.key, ta.value); syncMention() })
  $('#editor-text', v).addEventListener('input', (e) => { pickEdit(e.target); ta.value = e.target.value; grow(ta); marks(e.target); drawComposer(); keepDraft(C?.key, ta.value) })
  for (const x of v.querySelectorAll('textarea#chat-text, textarea#editor-text')) x.addEventListener('scroll', () => { x.previousElementSibling.scrollTop = x.scrollTop }, { passive: true })
  // Copy, Clear and Quote keep the field's focus (and the keyboard) and the transcript's selection while tapped.
  v.addEventListener('mousedown', (e) => { if (e.target.closest('[data-keep]')) e.preventDefault() })
  v.addEventListener('pointerdown', (e) => { if (e.target.closest('[data-c="quote"]')) holdQuote() })
  ta.addEventListener('keydown', (e) => { if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) { e.preventDefault(); sendMessage() } })
  for (const id of ['chat-photos', 'chat-files']) $(`#${id}`, v).addEventListener('change', (e) => { pick([...e.target.files]); e.target.value = '' })
  v.addEventListener('click', onClick)
  // A long press on a file link (Android's context menu gesture) offers Download and Copy path.
  v.addEventListener('contextmenu', (e) => {
    const b = e.target.closest('.rows [data-c="file"]')
    if (!b) return
    e.preventDefault()
    fileSheet(b.dataset.path)
  })
  v.addEventListener('input', onAnswerInput)
  suggestionSwipes(v)
  return v
}

const grow = (ta) => {
  ta.style.height = 'auto'
  const cs = getComputedStyle(ta)
  ta.style.height = `${Math.min(ta.scrollHeight + parseFloat(cs.borderTopWidth) + parseFloat(cs.borderBottomWidth), parseFloat(cs.maxHeight) || 240)}px`
  const btn = $('#chat [data-c="expand"]')
  if (btn) btn.hidden = !wantsExpand(ta.scrollHeight, parseFloat(cs.lineHeight), parseFloat(cs.paddingTop) + parseFloat(cs.paddingBottom))
  marks(ta)
  for (const b of document.querySelectorAll('#chat .cfield .tool[data-keep], #chat .editor [data-keep]')) b.hidden = !ta.value
  if (!ta.value && armed?.sel === CLEAR) disarm()
}

/** Collapsed (one row) or expanded (the field over its toolbar), lib.js composerOpen; the field is measured again
 *  when its width changes. */
function syncOpen() {
  const box = $('#chat .cfield'), ta = $('#chat-text')
  if (!box || !C) return
  const open = composerOpen({ focused: document.activeElement === ta, text: ta.value, attachments: onMessage().length, quoting: !!quoting() })
  if (box.classList.contains('open') === open) return
  box.classList.toggle('open', open)
  grow(ta)
}

/** Lines starting with `>` show as quotes: a backdrop behind the field draws the text (quote lines muted, with a
 *  rule) while the field's own glyphs are transparent; typing, the keyboard, selection and the caret stay the
 *  field's. With no quote line the field draws its text as usual. */
function marks(ta) {
  const box = ta.previousElementSibling
  if (!box?.classList.contains('ta-marks')) return
  const html = quoteMarks(ta.value, mentionHits(ta.value, C?.picks))
  ta.parentElement.classList.toggle('marked', !!html)
  if (!html) { if (box._html) { box.innerHTML = ''; box._html = '' } return }
  const cs = getComputedStyle(ta)
  for (const p of ['paddingTop', 'paddingRight', 'paddingBottom', 'paddingLeft', 'borderTopWidth', 'borderRightWidth', 'borderBottomWidth', 'borderLeftWidth',
    'fontFamily', 'fontSize', 'fontWeight', 'lineHeight', 'letterSpacing', 'wordSpacing', 'tabSize', 'textIndent', 'whiteSpace', 'overflowWrap', 'wordBreak']) box.style[p] = cs[p]
  if (box._html !== html) { box.innerHTML = html; box._html = html }
  box.scrollTop = ta.scrollTop
}

// MARK: A sent message stays under the top of the view while its reply fills in below it, as in Orca mobile, instead of the
// transcript following each new line. `C.room`: that message's row, with room kept under it; `C.pin`: its turn is being
// read (`held` until the person scrolls, `seen` once the agent works, `over` when it ended with more to read below).

/** Keeps enough room under the sent message for it to reach the top of the view; returns where that is. */
function fitRoom(scroll) {
  const box = $('.room', scroll), rows = $('.rows', scroll), row = C.room && rows._keyed?.get(C.room)
  if (!row) { box.style.height = ''; return null }
  const top = rows.offsetTop + row.offsetTop - scroll.offsetTop - ROOM_TOP // .rows is each row's offsetParent
  const end = box.offsetTop - scroll.offsetTop + parseFloat(getComputedStyle(scroll).paddingBottom)
  box.style.height = `${Math.max(0, top + scroll.clientHeight - end + 1)}px`
  return top
}
const ROOM_TOP = 12 // the room is 1 px over, as offsets are rounded

/** ↓ shows when the latest is well below the view: after a scroll, and as a reply grows under a held message. */
const drawJump = (scroll) => $('#chat .jump').classList.toggle('hide', scroll.scrollHeight - scroll.scrollTop - scroll.clientHeight < 300)

const dropPin = () => { C.room = C.pin = null }
const lastSent = (rows) => rows.findLast((r) => r.kind === 'user')?.id ?? null

/** Pins the message just sent, its row gliding up from where it was drawn. */
function pinSent(id) {
  C.room = id
  C.pin = { held: true, at: Date.now() }
  C.sentBefore = lastSent(chatRows(C.items.values()))
  const scroll = $('#chat .chat-scroll'), before = scroll.scrollTop
  render()
  const by = scroll.scrollTop - before
  if (by > 0 && !matchMedia('(prefers-reduced-motion: reduce)').matches) $('.rows', scroll).animate([{ transform: `translateY(${by}px)` }, { transform: 'none' }], { duration: 250, easing: 'ease-out' })
}

/** Moves the pin along: the host's copy takes the sent row's place; a prompt lets go, to be seen; the turn's end lets go
 *  once the whole reply fits. A message no turn answers in 30 s (a command) stops holding the view. */
function followPin(rows, status, scroll) {
  // No newer message in the transcript: the host queued it instead, and nothing is held.
  if (C.room && !rows.some((r) => r.id === C.room)) { const id = lastSent(rows); C.room = id === C.sentBefore ? null : id }
  if (!C.pin) return
  if (!C.room || status === 'waiting') { C.pin = null; return }
  if (status === 'working') C.pin.seen = true
  else if (C.pin.seen || Date.now() - C.pin.at > 30_000) {
    C.pin.over = true
    if (scroll.scrollHeight - scroll.scrollTop - scroll.clientHeight <= 2) C.pin = null
  }
}

// MARK: A tap counts on a button only when the finger came down on what was there: a prompt that just arrived, the queued
// message that moved up, or Stop where Send was is not what the person aimed at (Orca mobile's rule).

const AIMED = ['approve', 'signin', 'decline', 'choose', 'answer', 'send', 'stop', 'sendqueued', 'sendall', 'continue', 'auto', 'go-ahead', 'cli']
const AIMED_AT = AIMED.map((c) => `#chat [data-c="${c}"]:not(.ed-foot *)`).join()
const buttonKey = ({ dataset: d }) => [d.c, d.item || d.id || d.turn, d.q, d.opt].join('|')
const whereAimed = () => new Map([...document.querySelectorAll(AIMED_AT)].map((b) => [buttonKey(b), b.getBoundingClientRect().top]))
/** When each came to lie where it is. */
const cameAt = new Map()
let touchedAt = -Infinity
document.addEventListener('touchstart', () => { touchedAt = performance.now() }, { capture: true, passive: true })

/** Draws, and notes the buttons that are new or moved by most of their height; the person's own scroll is no move.
 *  shortcut: what moves them outside a drawing (an image that loads above) isn't noted. */
function settle(draw) {
  const was = whereAimed()
  draw()
  for (const [k, y] of whereAimed()) if (!was.has(k) || Math.abs(y - was.get(k)) > 32) cameAt.set(k, performance.now())
}
/** The click is a finger's that came down before the button had been there for a moment; a mouse or a key always counts. */
const cameUnder = (b) => performance.now() - touchedAt < 1000 && touchedAt - (cameAt.get(buttonKey(b)) ?? -Infinity) < 400

const render = (scrollTo) => settle(() => draw(scrollTo))
function draw(scrollTo) {
  const v = $('#chat')
  if (!v || !C) return
  const scroll = $('.chat-scroll', v)
  const atBottom = scroll.scrollHeight - scroll.scrollTop - scroll.clientHeight < 80
  const items = [...C.items.values()]
  const status = chatStatus(items, C.working)
  const shown = [...steering(C).map(steerItem), ...C.pending.filter((p) => !p.queued || p.state === 'failed').map(pendingItem)]
  const h = C.header
  $('.title', v).textContent = h?.title || t('Chat')
  const where = h ? [h.workspace, h.branch, h.machine].filter(Boolean).join(' · ') : ''
  $('.sub', v).innerHTML = (C.loaded && items.length && status !== 'working' ? `<span class="c-${status}">${icon(STATUS_ICON[status], status === 'working' ? 'spin' : '')} ${esc(statusText(status))}</span>` : '') +
    (where ? `<span class="where">${esc(where)}</span>` : '')
  $('.older', v).innerHTML = C.hasOlder ? `<div class="empty">${icon('circle-notch', 'spin')}</div>` : ''
  const mobile = h?.mobile || ui.cardOf(C.key)?.mobile
  $('.chat-error', v).innerHTML = C.error ? `<div class="banner error"><div>${esc(C.error)}</div><div class="acts">
      <button class="btn" data-c="retry">${esc(t('Try again'))}</button>
      ${mobile ? `<button class="btn" data-c="orca">${icon('arrow-up-right')}${esc(t('Open in Orca mobile'))}</button>` : ''}</div></div>`
    : C.reconnecting ? `<div class="empty reconnecting">${icon('circle-notch', 'spin')}<span>${esc(t('Reconnecting…'))}</span></div>`
    : !C.loaded ? `<div class="empty">${icon('circle-notch', 'spin')}<span>${esc(t('loading…'))}</span></div>`
    : !C.live && ui.offline() ? `<div class="empty reconnecting" data-saved="offline">${icon('wifi-slash')}<span>${esc(offlineLabel(t, C.savedAt))}</span></div>`
    : !C.live ? `<div class="empty reconnecting" data-saved="updating">${icon('circle-notch', 'spin')}<span>${esc(t('Updating…'))}</span></div>` : ''
  // The computer's own setting may turn the changed-files card off.
  const all = [...chatItems(C), ...shown], rows = chatRows(all, Date.now(), !!h?.mobile?.botId || groupMember(h))
    .filter((r) => (r.kind !== 'files' || C.options?.turnDiffs !== false) && (r.kind !== 'failed' || !C.open.has(r.of)))
  // The usage limit the person can act on, and a running row at the end: the provider retry the agent waits on (Orca
  // shows it over the rest), else the agent compacting its context.
  C.cut = usageLimitCut(all, C.working)
  C.targets = rewindTargets(C)
  C.people = chatPeople(C)
  if (C.live && !C.cliAt && rows.some((r) => r.item?.cliTooOld)) loadCli()
  C.targetsWait = rewindBlock(C)
  if (C.retry && C.working) rows.push({ kind: 'retry', id: 'retry' })
  else if (C.compacting && C.working) rows.push({ kind: 'compacting', id: 'compacting' })
  limitTimer()
  const held = C.pin?.held
  syncRows($('.rows', v), rows)
  // A chat with nothing in it yet: the agent's mark and "Start a chat with Claude", centred above the composer.
  const blank = $('.blank', v), empty = C.loaded && !C.error && !C.reconnecting && !C.hasOlder && !rows.length
  blank.hidden = !empty
  if (empty) {
    const kind = h?.agent, name = kind ? AGENT_KIND[kind] || agentName(kind) : ''
    const bh = `${kind ? `<span class="amark kind k-${esc(kind)}" aria-hidden="true">${esc(kind[0].toUpperCase())}</span>` : `<span class="amark" aria-hidden="true">${icon('robot')}</span>`}
      <div class="bt">${esc(name ? t('Start a chat with %@', name) : t('Start a chat'))}</div>`
    if (blank._html !== bh) { blank.innerHTML = bh; blank._html = bh }
  }
  askFiles(rows)
  drawCard(v, status)
  composer(status)
  followPin(rows, status, scroll)
  const top = fitRoom(scroll)
  if (C.pin?.held) scroll.scrollTop = top
  else if (scrollTo === 'bottom' || (!C.pin && (atBottom || held) && scrollTo !== 'keep')) scroll.scrollTop = scroll.scrollHeight
  // Opened at a message (the Inbox's Open): there once it is drawn, until the live page has come.
  // One folded into its turn's steps shows at that row; one on an older page brings the pages up to it.
  const row = C.at && (rows.find((r) => r.id === C.at) || rows.find((r) => r.items?.some((it) => it.id === C.at)))
  const at = row && $(`.rows [data-row="${CSS.escape(row.id)}"]`, v)
  if (at) { scroll.scrollTop = rowScrollTop(scroll.scrollTop, at.getBoundingClientRect().top, scroll.getBoundingClientRect().top, C.atGap); if (C.live) C.at = null }
  else if (C.at && C.live) { if (C.hasOlder && !C.items.has(C.at)) loadOlder(); else C.at = null }
  drawJump(scroll)
  noteRead(status, scroll)
  // A limit's card whose turn began on an older page asks for it, five pages at most, as Orca.
  if (C.live && C.hasOlder && !C.loadingOlder && C.lookedBack < 5 && cutNeedsOlder(all, C.working)) { C.lookedBack++; loadOlder() }
  // A long turn folds whole pages into one row: a list too short to scroll asks for older ones itself, four at most, as Orca.
  if (C.live && C.hasOlder && !C.loadingOlder && C.filled < 4 && scroll.scrollHeight <= scroll.clientHeight + 1) { C.filled++; loadOlder() }
}

/** Tells the chat's computer it was read, once per turn's end or prompt, so the alerts it sent for it leave every phone and
 *  computer: only what the person has in front of them, the latest in view (a reader scrolled up has not seen it). */
function noteRead(status = C && chatStatus([...C.items.values()], C.working), scroll = $('#chat .chat-scroll')) {
  if (!C?.live || C.reconnecting || C.ended || status === 'working' || document.hidden || ui.currentSheet() || !C.header?.caps?.includes(ATTENTION_CAP)) return
  if (scroll.scrollHeight - scroll.scrollTop - scroll.clientHeight >= 80) return
  const seen = `${C.epoch}|${status}|${newestSeq(C)}`
  if (C.readTo === seen) return
  C.readTo = seen
  ui.send('chat.read', { key: C.key }, { quietly: true })
}
const ATTENTION_CAP = 'agent-session.attention-ack.phone.v1'
document.addEventListener('visibilitychange', () => { if (C && !document.hidden) noteRead() })

/** The Inbox's card after the last message, while the chat's row waits unanswered and the chat is not working: the
 *  state pill, the effort and the time, the whole brief (About, Where it stands, Needs from you, Unblocks; never
 *  clamped) and Go ahead; without a brief, v3's summary or the pill row alone. */
function drawCard(v, status) {
  const box = $('.ib-card', v), r = inboxRowOfCard(C.key)
  const show = C.loaded && $('.rows', v).childElementCount > 0 && inboxCardShown(r, status === 'working')
  const b = show && rowBrief(r), sum = show && !b && r.turn.summary
  const field = (label, text) => text ? `<div class="ibc-f"><div class="ibc-k">${esc(t(label))}</div><div class="ibc-v">${esc(text)}</div></div>` : ''
  const html = !show ? '' : `<div class="ibc${b || sum ? '' : ' small'}" role="note" aria-label="${esc(t('Inbox'))}">
    <div class="ibc-head">${inboxPill(r.turn, r.working)}${b ? effortChip(b) : ''}${inboxWhen(r.turn)}${b ? `<span class="ibc-ai">${sparkle('Brief')}</span>` : ''}</div>
    ${b ? field('About', b.about) + field('Where it stands', b.status) + field('Needs from you', b.ask) + field('Unblocks', b.unblocks) : ''}
    ${sum ? `<div class="ibc-sum">${inboxSparkle(r.turn)}${esc(sum)}</div>` : ''}
    ${offersGoAhead(r) ? goAheadButton('data-c="go-ahead"') : ''}</div>`
  box.hidden = !show
  if (box._html !== html) { box._html = html; box.innerHTML = html }
}

/** An `inbox` line: the open chat's card follows its row, the transcript kept at the latest when it was there. */
export function chatInboxCard() {
  const v = $('#chat')
  if (!v || !C || v.hidden) return
  const scroll = $('.chat-scroll', v)
  const atBottom = scroll.scrollHeight - scroll.scrollTop - scroll.clientHeight < 80
  drawCard(v, chatStatus([...C.items.values()], C.working))
  if (atBottom && !C.pin) scroll.scrollTop = scroll.scrollHeight
}

const statusText = (s) => s === 'working' ? t('Working') : s === 'waiting' ? t('Waiting for you') : t('Finished')

function syncRows(box, rows) {
  const old = box._keyed || new Map(), next = new Map()
  let ref = box.firstChild
  for (const r of rows) {
    const html = rowHtml(r)
    let e = old.get(r.id)
    if (!e) { e = document.createElement('div'); e.dataset.row = r.id }
    // A row whose field has the keyboard keeps it (its answer's text is kept in C.answers).
    if (e._html !== html && !(e.contains(document.activeElement) && document.activeElement.tagName === 'TEXTAREA')) {
      e._html = html; e.className = `row r-${r.kind}`; e.innerHTML = html
    }
    next.set(r.id, e)
    if (e === ref) ref = ref.nextSibling
    else box.insertBefore(e, ref)
  }
  for (const [k, e] of old) if (next.get(k) !== e) e.remove()
  box._keyed = next
}

// MARK: Rows

function rowHtml(r) {
  switch (r.kind) {
    case 'user': return userHtml(r.item)
    case 'agent': return agentHtml(r)
    case 'reply': return replyHtml(r.item, r.live)
    case 'steps': return stepsHtml(r)
    case 'failed': return stepHtml(r.item)
    case 'images': return imagesHtml(r)
    case 'approval': return approvalHtml(r.item)
    case 'question': return questionHtml(r.item)
    case 'files': return filesHtml(r)
    case 'silent': return `<div class="md dim">${esc(t('Nothing to report'))}</div>`
    case 'note': return r.item.cliTooOld ? cliHtml(r.item) : `<div class="note dim">${esc(r.item.safetyStop && !groupMember(C.header) ? t('%@ stopped this response after a safety check. Rephrase your message. If it keeps happening, start a new chat.', agentLabel()) : r.item.text)}</div>`
    case 'notice': return noticeHtml(r)
    case 'plan': return planHtml(r.item.plan)
    case 'sent': return sentFilesHtml(r.item)
    case 'limit': return limitHtml(r.item)
    case 'compaction': return dividerHtml(compactionLabel(r.item.compaction, t), r.item.compaction.failed ? 'failed' : null)
    case 'compacting': return dividerHtml(t('Compacting context…'), 'running')
    case 'retry': return dividerHtml(retryLabel(C.retry, Date.now(), t), 'running')
    case 'switched': return dividerHtml(switchLabel(r.item.switched, t, clock))
  }
  return ''
}

const diffLines = (patch) => patch.split('\n').map((l) => `<span class="${l.startsWith('+') ? 'add' : l.startsWith('-') ? 'del' : ''}">${esc(l) || ' '}</span>`).join('')

const FILES_SHOWN = 5
/** What a turn changed, as Orca's card: its files with their counts, open until folded; a tap on a file opens its diff in place. */
function filesHtml(r) {
  const shut = `${r.id}:shut`, all = `${r.id}:all`, open = !C.open.has(shut)
  const files = C.open.has(all) ? r.files : r.files.slice(0, FILES_SHOWN)
  const counts = (f) => `${f.added ? `<span class="add">+${f.added}</span>` : ''}${f.removed ? `<span class="del">−${f.removed}</span>` : ''}`
  let h = `<button class="files" data-c="files" data-row="${esc(shut)}" aria-expanded="${open}">${icon('file-text')}<span class="grow">${esc(t(r.files.length === 1 ? '%d file changed' : '%d files changed', r.files.length))}</span>${counts(r)}${icon(open ? 'caret-down' : 'caret-right', 'dim')}</button>`
  if (!open) return h
  for (const f of files) {
    const id = `${r.id}:file:${f.path}`, on = C.open.has(id), name = f.path.split(/[\\/]/).pop()
    h += `<button class="file" data-c="files" data-row="${esc(id)}" aria-expanded="${on}" aria-label="${esc(`${f.path} +${f.added} −${f.removed}`)}"><span class="fname">${esc(name)}</span><span class="grow dim"><bdi dir="ltr">${esc(f.path.slice(0, -name.length))}</bdi></span>${counts(f)}${icon(on ? 'caret-down' : 'caret-right', 'dim')}</button>`
    if (on) h += `<pre class="diff">${diffLines(f.patches.join('\n'))}</pre>
      ${f.truncated ? `<p class="note">${esc(t('The change is cut here; Orca on the computer has it whole.'))}</p>` : ''}<button class="file" data-c="file" data-path="${esc(f.path)}">${icon('file-text', 'dim')}${esc(t('Open file'))}</button>`
  }
  if (files.length < r.files.length) h += `<button class="file dim" data-c="files" data-row="${esc(all)}">${esc(t('Show %d more', r.files.length - files.length))}</button>`
  return h
}

/** A quiet line across the transcript with its label in the middle: a compaction or a switch, a running row, or a
 *  compaction that failed. */
// Orca's Plan card: a checklist when the plan is only checklist lines (each step's text inline Markdown), else Markdown.
const PLAN_ICON = { done: 'check-circle', running: 'circle-half', pending: 'circle-dashed' }
const PLAN_WORD = { done: 'Completed', running: 'In progress', pending: 'Pending' }
function planHtml(plan) {
  const steps = planChecklist(plan)
  const body = steps ? `<ul class="psteps">${steps.map((s) => `<li class="${s.state}">${icon(PLAN_ICON[s.state], s.state === 'running' ? 'c-working' : 'dim')}<span><span class="sr-only">${esc(t(PLAN_WORD[s.state]))}: </span>${inline(s.text, { files: C.files })}</span></li>`).join('')}</ul>`
    : `<div class="md">${markdown(plan, { files: C.files })}</div>`
  return `<div class="plancard"><span class="eyebrow">${esc(t('Plan'))}</span>${body}</div>`
}

const dividerHtml = (label, state) => `<div class="divider${state ? ` ${state}` : ''}" role="note"><span class="rule"></span>${state === 'running' ? icon('circle-notch', 'spin') : state === 'failed' ? icon('warning-circle') : ''}<span class="dl">${esc(label)}</span><span class="rule"></span></div>`

/** A notice folded to its name on a divider; a tap opens the host's full text under it. */
function noticeHtml(r) {
  const open = C.open.has(r.id), hook = r.item.notice === 'hook' && r.item.text.split('\n', 1)[0]
  const label = hook ? t('Hook: %@', hook.length > 80 ? `${hook.slice(0, 80)}…` : hook) : noticeLabel(r.item.notice, agentLabel(), t)
  if (hook === r.item.text && hook.length <= 80) return dividerHtml(label)
  return `<button class="divider" data-c="steps" data-row="${esc(r.id)}" aria-expanded="${open}"><span class="rule"></span><span class="dl">${esc(label)}</span>${icon(open ? 'caret-down' : 'caret-right', 'dim')}<span class="rule"></span></button>${open ? `<div class="note dim">${esc(r.item.text)}</div>` : ''}`
}

const agentLabel = () => { const k = C.header?.agent; return k ? AGENT_KIND[k] || agentName(k) : t('the agent') }

// The person's own Claude Code or Codex on the chat's computer, too old for a model (Orca mobile's Update): `C.cli` is what the
// computer says of it, `C.cliRun` an update from here ('running', or `{output}` when it failed).
const CLI_CAP = 'agent-cli-update.mobile.v1', CLI_CHAT_CAP = 'agent-cli-update.chat.v1', CLI_NAME = { claude: 'Claude Code', codex: 'Codex' }

async function loadCli() {
  const c = C
  if (!c.header?.caps?.includes(CLI_CAP) || !CLI_NAME[c.header.agent] || Date.now() - c.cliAt < 10_000) return
  c.cliAt = Date.now()
  const r = await ui.send('chat.cli', { key: c.key }, { quietly: true })
  if (r.ok) c.cli = r.result
  cliChanged(c)
}

function cliChanged(c) {
  if (C !== c) return
  fillCli()
  render('keep')
}

async function updateCli() {
  const c = C
  if (c.cliRun === 'running') return
  c.cliRun = 'running'
  cliChanged(c)
  const r = await ui.send('chat.cliUpdate', { key: c.key })
  c.cliRun = r.ok ? r.result.output == null ? null : r.result : r.error?.code === 'offline' ? null : { output: r.error?.message || '' }
  // The new models are in the chat's list once the computer has read the updated one's.
  c.cliAt = 0
  if (C !== c) return
  await Promise.all([loadCli(), loadOptions()])
  if (C === c && ui.currentSheet()?.box.querySelector('.cli') && !c.cliRun) { ui.closeSheet(); modelSheet() }
}

const openCliPage = () => { const url = safeHref(C.cli?.url); if (url) window.open(url, '_blank', 'noopener,noreferrer') }

/** What there is to do about it: Update, the command to run there, the page to open, or nothing but why. */
function cliAction() {
  const { cli, cliRun: run } = C
  return run === 'running' ? { label: t('Updating…'), busy: true } : run ? { label: t('Try again'), act: 'chat-cli-update', failed: true }
    : cli?.runnable ? { label: t('Update'), act: 'chat-cli-update' } : cli?.command ? { label: t('Copy command'), act: 'copy', data: { text: cli.command } }
    : cli?.url ? { label: t('Open page'), act: 'chat-cli-open' } : null
}

/** Under the model list: the models a newer CLI brings, in one row. */
function fillCli(box = ui.currentSheet()?.box.querySelector('.cli')) {
  const need = box && cliNeeds(C.cli, C.options?.models)
  if (!box) return
  const a = need && cliAction()
  box.innerHTML = !need ? '' : ui.group(ui.row(need.names, { sub: [t('Requires %@ %@ or later', CLI_NAME[C.header.agent], need.version), a?.failed && t('Update failed'), C.cli.why].filter(Boolean).join(' · '),
    ...(a?.act ? { act: a.act, data: a.data } : {}), end: a?.busy ? icon('circle-notch', 'spin') : '', value: a?.label }), { note: C.cliRun?.output })
}

/** A model refused because the CLI is too old for it: what it needs, with Update, then what to do once it is updated. */
function cliHtml(it) {
  const old = it.cliTooOld, name = CLI_NAME[old.agent], cli = old.agent === C.header?.agent ? C.cli : null, { updated, offered } = cliRuns(old, cli)
  if (!name) return `<div class="note dim">${esc(it.text)}</div>`
  const a = offered || C.cliRun ? cliAction() : null
  const words = updated ? (old.agent === 'codex' || C.header?.caps?.includes(CLI_CHAT_CAP)) && !C.tasks.length ? t('%@ updated. Send again.', name) : t('%@ updated. Start a new chat to use the new version.', name)
    : old.needs ? t('%@ requires %@ %@ or later.', old.model, name, old.needs) : t('%@ requires a newer %@.', old.model, name)
  const button = a && `<div class="lacts"><button class="btn primary" data-c="cli"${a.busy ? ' disabled' : ''}>${a.busy ? icon('circle-notch', 'spin') : ''}${esc(a.label)}</button></div>`
  return `<div class="limit cli-old"><div class="lh">${icon(updated ? 'check-circle' : 'warning-circle', updated ? 'dim' : 'c-working')}<span>${esc(words)}</span></div>${a?.failed ? `<p class="note">${esc([t('Update failed'), C.cliRun.output].filter(Boolean).join(' · '))}</p>` : ''}${!updated && cli?.why ? `<p class="note">${esc(cli.why)}</p>` : ''}${button || ''}</div>`
}

/** A usage limit's card, as Orca mobile draws it: the limit and when it resets; on the limit the chat stopped at, the
 *  host's Auto-continue as a switch while it waits (only where the host takes the change from a phone) and Continue once
 *  the reset has come. While Orca moves the chat to another saved account, one line says so instead. */
function limitHtml(it) {
  if (C.limit?.switching && C.limit.switching === it.turn) return dividerHtml(t('%@ hit its usage limit · switching accounts…', agentLabel()), 'running')
  const cut = C.cut?.row === it.id ? C.cut : null
  const card = limitCard(cut || { turnItemId: it.turn, resetsAt: it.limit.resetsAt ?? null }, cut ? C.limit : null, C.header?.caps || [])
  const meta = card.at == null ? '' : card.passed ? t('Reset') : card.account ? `${card.account} · ${clock(card.at)}` : t('Resets %@', clock(card.at))
  let h = `<div class="limit"><div class="lh">${icon('hourglass-medium', card.passed ? 'dim' : 'c-working')}<b>${esc(limitTitle(it.limit.window, t))}</b><span class="meta">${esc(meta)}</span></div>`
  // A group member takes no message: no Continue, and Auto-continue only to turn it off.
  const member = groupMember(C.header)
  if (cut && card.auto && (!member || card.auto.on)) {
    const on = C.autoPending?.turn === cut.turnItemId ? C.autoPending.on : card.auto.on
    const label = card.at != null && !card.passed ? t('Auto-continue at %@', clock(card.switchAt ?? card.at)) : t('Auto-continue')
    h += `<button class="lrow" role="switch" aria-checked="${on}" aria-label="${esc(label)}" data-c="auto" data-turn="${esc(cut.turnItemId)}" data-reset="${cut.resetsAt}" data-on="${!on}"${C.autoPending ? ' disabled' : ''}><span>${esc(card.switchAt ? label : t('Auto-continue'))}</span><span class="switch" aria-hidden="true"></span></button>`
  }
  if (cut && card.continue && !member) h += `<div class="lacts"><button class="btn primary" data-c="continue" data-turn="${esc(cut.turnItemId)}">${icon('paper-plane-right')}${esc(t('Continue'))}</button></div>`
  return h + '</div>'
}

/** The limit card changes when a time it waits for comes: one redraw then. */
function limitTimer() {
  clearTimeout(C.limitTimer)
  const at = limitNext(C.cut, C.limit), wait = at == null ? -1 : at - Date.now()
  if (wait > 0 && wait < 2 ** 31) C.limitTimer = setTimeout(() => render(), wait + 500)
}

function userHtml(it) {
  const imgs = (it.images || []).map((p) => /^https?:/i.test(p) ? '' : thumbHtml(p, null, it.pending ? null : it.id)).join('')
  const { text, attachments, records } = userParts(it)
  const mark = it.pending === 'failed' ? `<div class="unsent c-failed">${icon('warning-circle')}<span>${esc(t('Not sent'))}</span><button class="btn" data-c="restore" data-id="${esc(it.id)}">${esc(t('Restore'))}</button><button class="icon-btn" data-c="dismiss" data-id="${esc(it.id)}" aria-label="${esc(t('Remove'))}">${icon('x')}</button></div>`
    : it.pending ? `<span class="clock" aria-label="${esc(t('Sending'))}">${icon('clock')}</span>` : ''
  // Under a sent message, as under a reply: Copy, its words as written (none for an image-only message, none while
  // sending), and Edit where the chat can go back to it, dimmed while it can't right now (a tap says why).
  const edit = !it.pending && C.targets?.has(it.id) ? `<button class="icon-btn" data-c="rewind" data-item="${esc(it.id)}"${C.targetsWait ? ' aria-disabled="true"' : ''} aria-label="${esc(t('Edit'))}">${icon('pencil-simple')}</button>` : ''
  const words = !it.pending && ownText(it.text).trim() ? `<button class="icon-btn" data-c="copy-msg" data-item="${esc(it.id)}" aria-label="${esc(t('Copy message'))}">${icon('copy')}</button>` : ''
  const copy = edit || words ? `<div class="user-acts">${edit}${words}</div>` : ''
  return `<div class="bubble${it.pending ? ` pending ${it.pending}` : ''}">${imgs ? `<div class="imgs">${imgs}</div>` : ''}${text ? `<div class="md">${markdown(text, { chatTitle, people: C.people, command: leadingCommand(text, C.header?.agent) })}</div>` : ''}${records.length ? `<div class="sent-tasks">${records.map(sentCard).join('')}</div>` : ''}${attachments.length ? `<div class="sent-files">${attachments.map(chipHtml).join('')}</div>` : ''}${mark}${it.pending || !it.at ? '' : `<span class="time">${esc(clock(it.at))}</span>`}</div>${copy}`
}

/** A bot's chat a mention names, by its title in the `@` list when it was read. */
const chatTitle = (id) => C?.mentions?.agents?.find((a) => a.ref === `orca_session_id:${id}`)?.name
const userParts = (it) => { const { text, records } = messageParts(it.text); return { ...splitAttachments(text, t('Pasted text'), it.images?.length), records } }

/** What a bot sent to its chat app mid-turn, as Orca's card: its words, the images, then the other files. */
function sentFilesHtml(it) {
  const image = (f) => f.path && IMAGE_NAME.test(f.name) && !/\.(svg|heic)$/i.test(f.name)
  const images = it.sentFiles.filter(image), files = it.sentFiles.filter((f) => !image(f))
  return `${it.text ? `<div class="md">${markdown(it.text, { files: C.files, copy: copyOpt(), people: C.people })}</div>` : ''}${images.length ? imagesHtml({ id: it.id, images: images.map((f) => f.path), copies: {} }) : ''}${files.length ? `<div class="sent-files">${files.map(chipHtml).join('')}</div>` : ''}`
}

/** One attached file: its icon and name. A button (tap opens, long press offers Download and Copy path) once the chat's
 *  computer has said it has the file; until then, or when it hasn't, a plain chip. */
function chipHtml(a) {
  const inner = `${icon(IMAGE_NAME.test(a.name) ? 'image' : 'file-text')}<span>${esc(a.name)}</span>`
  return C.files.has(a.path)
    ? `<button type="button" class="chip-file" data-c="file" data-path="${esc(a.path)}">${inner}</button>`
    : `<span class="chip-file">${inner}</span>`
}
const IMAGE_NAME = /\.(png|jpe?g|gif|webp|bmp|svg|heic|avif)$/i

// What a mail's type, a task or an automation's run is called on its row.
const AGENT_TYPE = { worker_done: () => t('done'), question: () => t('question'), status: () => t('status'), handoff: () => t('handoff'),
  escalation: () => t('escalation'), decision_gate: () => t('decision'), merge_ready: () => t('merge ready'), dispatch: () => t('dispatch'),
  task: () => t('task'), automation: () => t('automation') }
const AGENT_KIND = { claude: 'Claude', codex: 'Codex', gemini: 'Gemini', opencode: 'OpenCode', cursor: 'Cursor', antigravity: 'Antigravity', amp: 'Amp', muse: 'Muse', 'minimax-code': 'MiniMax Code', zcode: 'ZCode', dsh: 'DeepSeek Harness' }

/** The sender's mark: a bot's mascot, emoji or initial, an agent's initial in its tile, else a generic agent. */
function senderMark(a) {
  const s = a.senders?.[0]
  if (a.kind === 'automation') return `<span class="amark">${icon('clock')}</span>`
  if (s?.mascot) return mascotHtml(s, 'amark')
  if (s?.bot) {
    const emoji = s.avatar && !/^(mascot|upload):/.test(s.avatar) ? s.avatar : null
    return `<span class="amark bot">${esc(emoji || [...(s.name || '?').trim()][0]?.toUpperCase() || '?')}</span>`
  }
  if (s?.agent) return `<span class="amark kind k-${esc(s.agent)}" title="${esc(AGENT_KIND[s.agent] || agentName(s.agent))}">${esc(s.agent[0].toUpperCase())}</span>`
  return `<span class="amark">${icon('robot')}</span>`
}

const clock = (ms) => {
  if (!ms) return ''
  const d = new Date(ms), lang = document.documentElement.lang || undefined
  const time = d.toLocaleTimeString(lang, { hour: '2-digit', minute: '2-digit' })
  return d.toDateString() === new Date().toDateString() ? time : `${d.toLocaleDateString(lang, { day: 'numeric', month: 'short' })} ${time}`
}

/** A message another agent sent, as one row: its sender's mark, its title, its type and sender, the time and a
 *  chevron; tapping opens the whole message below it. */
function agentHtml(r) {
  const a = r.agent, m = agentRow(r.item, a), open = C.open.has(r.id)
  const type = m.type ? AGENT_TYPE[m.type]?.() || m.type.replace(/_/g, ' ') : ''
  const meta = [type, m.who, m.more ? t(m.more === 1 ? '+%d message' : '+%d messages', m.more) : ''].filter(Boolean)
  let h = `<button class="agent-head" data-c="agent" data-row="${esc(r.id)}" aria-expanded="${open}">${senderMark(a)}
    <span class="at"><span class="title">${esc(m.title)}</span><span class="meta">${meta.map((x, i) => `<span${i === 0 && type ? ' class="type"' : ''}>${esc(x)}</span>`).join('')}</span></span>
    <span class="time">${esc(clock(r.item.at))}</span>${icon(open ? 'caret-down' : 'caret-right', 'dim')}</button>`
  if (open) h += `<div class="agent-body">${m.body.trim() ? `<div class="md">${markdown(m.body, { files: C.files, copy: copyOpt() })}</div>` : `<div class="dim small">${esc(t('No text.'))}</div>`}</div>`
  return h
}

const WRAP_KEY = 'ab.wrap-code'
const wrapOn = () => { try { return localStorage.getItem(WRAP_KEY) === '1' } catch { return false } }
const applyWrap = () => document.documentElement.classList.toggle('wrap-code', wrapOn())
applyWrap()
const copyOpt = () => ({ label: t('Copy'), icon: icon('copy'), wrapLabel: t('Wrap lines'), wrapIcon: icon('arrow-elbow-down-left'), wrapOn: wrapOn() })

/** A visual's frame. One without an origin never asks the service worker, which has the copies: where there is a worker the frame
 *  allows one, and the policy every visual comes under (`sandbox allow-scripts`, sw.js gives none without it) takes it away. */
const visualSandbox = () => `allow-scripts${C.worker ? ' allow-same-origin' : ''}`

/** The agent's words with their visuals drawn; `still`: in a row drawn again every second, where a frame would never load: its name stands for it. */
function proseHtml(it, { live, copy, still } = {}) {
  const dark = document.documentElement.classList.contains('dark') ? 1 : 0
  return splitVisuals(live ? closeOpen(withoutForming(it.text || '')) : it.text || '').map((p) => p.visual && still ? `<div class="dim small">${icon('image')} ${esc(p.title || p.visual)}</div>` : p.visual && !C.live && !C.kept.has(mediaId(visualUrl(p.visual, it.id)))
    // A visual this phone has no copy of: a placeholder until the chat is live.
    ? `<figure class="visual off">${p.title ? `<figcaption>${esc(p.title)}</figcaption>` : ''}<div class="dim small">${icon('image')}${esc(t('Shows once the chat is connected.'))}</div></figure>`
    : p.visual ? `<figure class="visual">${p.title ? `<figcaption>${esc(p.title)}</figcaption>` : ''}<div class="arriving">${icon('circle-notch', 'spin')}${esc(t('Loading…'))}</div><iframe sandbox="${visualSandbox()}" loading="lazy" referrerpolicy="no-referrer" title="${esc(p.title || p.visual)}"
        src="${esc(visualUrl(p.visual, it.id, dark))}"></iframe></figure>`
    : `<div class="md">${markdown(p.text, { files: C.files, copy, live, people: C.people })}</div>`).join('')
}

function replyHtml(it, live) {
  return `${proseHtml(it, { live, copy: copyOpt() })}${live ? '<span class="caret" aria-hidden="true"></span>' : ''}${it.truncated ? `<button class="quiet" data-c="full" data-item="${esc(it.id)}">${esc(t('Show full message'))}</button>` : ''}
    ${!live && (it.text || '').trim() ? `<div class="reply-acts"><button class="icon-btn" data-c="copy-reply" data-item="${esc(it.id)}" aria-label="${esc(t('Copy'))}">${icon('copy')}</button>${groupMember(C.header) ? '' : `<button class="icon-btn" data-c="quote-reply" data-item="${esc(it.id)}" aria-label="${esc(t('Quote'))}">${icon('quotes')}</button>`}<button class="icon-btn" data-c="reply-top" aria-label="${esc(t('Scroll this message to top'))}">${icon('arrow-up')}</button><span class="time">${esc(clock(it.at))}</span></div>` : ''}`
}

function stepsHtml(r) {
  const open = C.open.has(r.id)
  // A settled turn says what it did ("1 file edited · 4 commands", its failures in red) and how long it took.
  const said = r.summary && turnSummaryWords(r.summary, t)
  const label = r.running ? t('Working for %@', duration(r.ms)) : said?.words || (said?.failed ? '' : t('Worked for %@', duration(r.ms)))
  const tail = said?.words || said?.failed ? `${said.failed ? `<span class="c-failed">${label ? ' · ' : ''}${esc(said.failed)}</span>` : ''}<span class="dim"> · ${esc(duration(r.ms))}</span>`
    : r.items.length ? `<span class="dim"> · ${esc(t(r.items.length === 1 ? '%d step' : '%d steps', r.items.length))}</span>` : ''
  let h = `<button class="steps-head" data-c="steps" data-row="${esc(r.id)}" aria-expanded="${open}">${r.running ? icon('circle-notch', 'spin c-working') : ''}<span class="said">${esc(label)}${tail}</span>${r.items.length ? icon(open ? 'caret-down' : 'caret-right', 'dim') : ''}</button>`
  if (!open) {
    // One line under a running turn: what it is at now, and for how long when a call runs.
    if (r.at && !C.retry && !C.compacting) h += `<div class="now dim">${r.at === 'thinking' ? esc(t('Thinking')) : `<span class="what">${esc(stepWords(r.at).title || r.at.name || '')}</span><span>${esc(duration(Date.now() - r.at.at))}</span>`}</div>`
    return h
  }
  h += '<div class="steps">'
  for (const s of r.items) {
    if (s.kind === 'message') {
      const thought = s.role === 'reasoning' && !s.narration
      h += `<div class="step msg ${thought ? 'dim' : ''}">${thought ? `<span class="eyebrow">${esc(t('Thinking'))}</span>` : ''}${thought ? `<div class="md">${markdown(s.text || '', { files: C.files, people: C.people })}</div>` : proseHtml(s, { still: r.running })}</div>`
      continue
    }
    h += stepHtml(s)
  }
  return h + '</div>'
}

/** A call: what it was for first (the agent's words), its command under it; a failed one in red with its error line. */
function stepHtml(s) {
  const shown = C.tools.has(s.id)
  const full = C.full.get(s.id)
  const failed = stepFailed(s), w = stepWords(s), err = failed && !shown ? failureLine(s.output) : null
  const st = failed ? icon('x-circle', 'c-failed') : s.state === 'running' ? icon('circle-notch', 'spin c-working') : s.state === 'failed' ? icon('stop', 'dim') : icon('check', 'dim')
  let h = `<div class="step${failed ? ' failed' : ''}"><button class="tool" data-c="tool" data-item="${esc(s.id)}" aria-expanded="${shown}">${st}${s.description ? `<span class="what"><span class="for">${esc(w.title)}</span>${w.sub ? `<span class="sum mono">${esc(w.sub)}</span>` : ''}</span>`
    : `<span class="name">${esc(s.name || s.kind)}</span><span class="sum mono">${esc(w.title)}</span>`}${failed && s.exitCode ? `<span class="c-failed">${esc(t('exit %d', s.exitCode))}</span>` : ''}${s.took >= 1000 ? `<span class="took">${esc(duration(s.took))}</span>` : ''}</button>`
  if (err) h += `<div class="err mono">${esc(err)}</div>`
  if (shown) {
    const out = toolOutputText(full?.output ?? s.output)
    h += out ? `<pre class="code out"><code>${esc(out)}</code></pre>` : `<div class="dim small">${esc(t('No output.'))}</div>`
    if ((full ?? s).truncated && !full) h += `<button class="quiet" data-c="full" data-item="${esc(s.id)}">${esc(t('Show full output'))}</button>`
  }
  return h + '</div>'
}

/** The images a turn's steps showed the agent (a screenshot it read), under the steps as Orca shows them: a fixed-size
 *  thumbnail that loads when scrolled near and opens full screen. One that can't load becomes the image placeholder (recover). */
const imagesHtml = (r) => `<div class="viewed">${r.images.map((p) => thumbHtml(p, r.copies[p], r.id)).join('')}</div>`
/** An image of the transcript, a button that opens it full screen (imageUrl's arguments). */
const thumbHtml = (path, copy, item) => `<button class="thumb" data-c="img" data-path="${esc(path)}" data-copy="${esc(copy || '')}" data-of="${esc(item || '')}" aria-label="${esc(t('Image'))}">
  <img alt="" loading="lazy" decoding="async" src="${esc(imageUrl(path, copy, item))}"></button>`

/** `copy`: the picture as the agent got it, which the engine sends when the file can't be read. `item`: the message or row that
 *  shows it; the phone keeps a copy of those (media-sw.js). */
const imageUrl = (path, copy, item) => current(`/chat/image?key=${encodeURIComponent(C.key)}&path=${encodeURIComponent(path)}${copy ? `&copy=${encodeURIComponent(copy)}` : ''}${item ? `&item=${encodeURIComponent(item)}` : ''}`)
const visualUrl = (file, item, dark = 0) => current(`/chat/visual?key=${encodeURIComponent(C.key)}&file=${encodeURIComponent(file)}&dark=${dark}&item=${encodeURIComponent(item)}`)
/** What changed since this page first showed it, by id: its new tag goes in its address, or the browser would show the picture it already has. */
const swapped = new Map()
const current = (url) => { const v = swapped.get(mediaId(url)); return v ? `${url}&v=${v}` : url }

/** The last reply's images and visuals against the computer's, one at a time: an agent may have written the file again since the
 *  phone kept it. One that differs is swapped in place; older replies keep what they showed. */
async function checkLast() {
  if (!C.worker) return
  const chat = C, since = C.askedAt, els = []
  let row = $('#chat .rows').lastElementChild
  while (row && !row.matches('.r-reply, .r-images, .r-sent')) row = row.previousElementSibling
  for (; row && !row.matches('.r-user, .r-agent'); row = row.previousElementSibling) els.push(...row.querySelectorAll('img, iframe'))
  for (const url of els.map((el) => el.getAttribute('src'))) {
    const id = mediaId(url), r = id && await fetch(url, { headers: { 'X-Check': String(since) } }).catch(() => null)
    if (C !== chat || C.askedAt !== since) return
    const tag = r?.status === 200 && r.headers.get('X-Copy')
    if (!tag) continue
    swapped.set(id, tag)
    const next = current(url.replace(/&v=\w+$/, ''))
    for (const el of document.querySelectorAll('#chat .rows :is(img, iframe)')) {
      if (el.getAttribute('src') !== url) continue
      const box = el.closest('.rows > .row')
      box._html = box._html.replaceAll(esc(url), esc(next)) // what the next render draws: the row stays as it is
      el.closest('.visual')?.classList.remove('ready')
      el.src = next
    }
  }
}

const AGAIN = [2000, 6000, 15000] // ms before each new try
/** An image that did not load: its placeholder, for good when the computer says there is none; else it is tried again by itself,
 *  then with a tap (or once the chat is connected again). */
async function recover(img) {
  const url = img.getAttribute('src'), thumb = img.closest('.thumb')
  const box = Object.assign(document.createElement(thumb ? 'span' : 'button'), { className: 'img-off', _url: url })
  if (!thumb) { box.type = 'button'; box.dataset.c = 'img-again' }
  img.replaceWith(box)
  drawOff(box, 'image')
  if (await gone(url)) return
  for (const wait of AGAIN) {
    if (!ui.connected()) break
    drawOff(box, 'loading')
    await new Promise((done) => setTimeout(done, wait))
    if (!box.isConnected || await retried(box)) return
  }
  drawOff(box, 'again')
}
const gone = (url) => fetch(url, { method: 'HEAD' }).then((r) => r.status === 404, () => false)

/** One more try of a placeholder's image: true when that settled it (it shows, or there is none). */
async function retried(box) {
  const img = new Image()
  img.alt = ''
  const loaded = await new Promise((done) => { img.onload = () => done(true); img.onerror = () => done(false); img.src = box._url })
  if (loaded) box.replaceWith(img)
  else if (await gone(box._url)) drawOff(box, 'image')
  else return false
  return true
}

async function again(box) {
  drawOff(box, 'loading')
  if (!await retried(box)) drawOff(box, 'again')
}

function drawOff(box, state) {
  box.classList.toggle('again', state === 'again')
  box.disabled = state !== 'again'
  box.title = t('Image')
  box.innerHTML = state === 'again' ? `<span>${icon('arrow-clockwise')}${esc(t('Try again'))}</span>` : icon(state === 'loading' ? 'circle-notch' : 'image', state === 'loading' ? 'spin' : '')
  box.closest('.thumb')?.setAttribute('aria-label', t(state === 'again' ? 'Try again' : 'Image'))
}

/** The option a decline's words go with (the one refusing just this request), unless the approval is of a kind a newer
 *  Orca wrote, which this phone can't show. */
const declineOption = (it) => it.subject && it.subject !== 'plan' && it.subject !== 'url' ? null : it.options?.find((o) => o.intent === 'reject_once') || null

/** A sign-in request (an MCP server's or the agent's own): the page's host and link, Open sign-in page (opens it in the
 *  browser and tells the agent) and Decline; once opened, "Opened…" with Open again, then "Sign-in finished". */
function signInHtml(it) {
  const state = signInState(it), page = signInTarget(it.url)
  if (state === 'finished') return `<div class="prompt signin done"><div class="dim">${icon('check-circle')}${esc(it.detail ? t('Sign-in finished · %@', it.detail) : t('Sign-in finished'))}</div></div>`
  let h = `<div class="prompt signin ${state === 'pending' ? 'pending' : ''}"><div class="ph">${icon('identification-badge', state === 'pending' ? 'c-waiting' : 'dim')}<b>${esc(t('Sign-in requested'))}</b></div>`
  if (it.detail) h += `<div class="pd">${esc(it.detail)}</div>`
  if (page) h += `<div class="target"><div class="host">${esc(page.host)}</div><div class="href">${esc(page.href)}</div></div>`
  if (state === 'pending') {
    h += `<div class="acts opts">${(it.options || []).map((o) => o.id === 'open'
      ? `<button class="btn primary" data-c="signin" data-item="${esc(it.id)}" data-rev="${it.rev}" data-opt="open"${page ? '' : ' disabled'}>${icon('arrow-square-out')}${esc(t('Open sign-in page'))}</button>`
      : `<button class="btn ${o.id === 'decline' ? 'quiet' : ''}" data-c="approve" data-item="${esc(it.id)}" data-rev="${it.rev}" data-opt="${esc(o.id)}">${esc(o.id === 'decline' ? t('Decline') : o.label)}</button>`).join('')}</div>`
  } else if (state === 'opened') {
    h += `<div class="acts"><span class="dim small">${esc(t('Opened the sign-in page in your browser.'))}</span>${page ? `<button class="btn quiet" data-c="signin-again" data-item="${esc(it.id)}">${esc(t('Open again'))}</button>` : ''}</div>`
  } else h += `<div class="dim">${esc(state === 'cancelled' ? t('No longer asked') : t('Answered: %@', t('Decline')))}</div>`
  return h + '</div>'
}

/** Opens a sign-in page outside the app, where neither the board nor the agent can read it. */
const openSignIn = (it) => { const p = signInTarget(it?.url); if (p) window.open(p.href, '_blank', 'noopener,noreferrer'); return !!p }

function approvalHtml(it) {
  if (it.subject === 'url') return signInHtml(it)
  const pending = it.resolution === 'pending'
  const picked = it.options?.find((o) => it.picked?.includes(o.id))
  const deny = pending ? declineOption(it) : null, words = C.declines.get(it.id) || ''
  let h = `<div class="prompt ${pending ? 'pending' : ''}${deny && words.trim() ? ' typed' : ''}"><div class="ph">${icon(it.plan != null ? 'lightbulb' : 'shield-check', pending ? 'c-waiting' : 'dim')}<b>${esc(it.title || t('Permission'))}</b></div>`
  if (it.detail) h += `<div class="pd">${esc(it.detail)}</div>`
  // A plan reads as the agent wrote it, in Markdown.
  if (it.plan != null) h += `<div class="md plan">${markdown(it.plan, { files: C.files })}</div>${it.planFile ? `<div class="pd small">${esc(t('Plan file: %@', it.planFile))}</div>` : ''}`
  else if (it.code) h += /^@@ -\d/m.test(it.code) ? `<pre class="diff">${diffLines(it.code)}</pre>` : `<pre class="code"><code>${esc(it.code)}</code></pre>`
  if (pending) {
    h += `<div class="acts opts">${(it.options || []).map((o) => `<button class="btn ${o.intent === 'allow_once' ? 'primary' : ''}" data-c="approve" data-item="${esc(it.id)}" data-rev="${it.rev}" data-opt="${esc(o.id)}">${esc(o.label)}</button>`).join('')}</div>`
    // Words typed here go with the decline: the choices give way to a note and one button, as in Orca mobile.
    if (deny) {
      const plan = it.subject === 'plan', send = t(plan ? 'Send and keep planning' : 'Deny and send')
      h += `<div class="pd small hint">${esc(t('Your note goes with %@', deny.label))}</div>
        <div class="decline"><textarea class="decline-words" rows="1" maxlength="16384" data-item="${esc(it.id)}" aria-label="${esc(send)}" placeholder="${esc(t(plan ? 'Or tell %@ what to change…' : 'Tell %@ instead…', agentLabel()))}">${esc(words)}</textarea>
        <button class="btn primary" data-c="decline" data-item="${esc(it.id)}" data-rev="${it.rev}" data-opt="${esc(deny.id)}">${esc(send)}</button></div>`
    }
  } else {
    h += `<div class="dim">${esc(it.resolution === 'cancelled' ? t('No longer asked') : t('Answered: %@', picked?.label || '—'))}</div>`
    if (it.feedback) h += `<div class="feedback">${esc(it.feedback)}</div>`
  }
  return h + '</div>'
}

function questionHtml(it) {
  const pending = it.resolution === 'pending'
  const state = C.answers.get(it.id) || new Map()
  let h = `<div class="prompt ${pending ? 'pending' : ''}"><div class="ph">${icon('question', pending ? 'c-waiting' : 'dim')}<b>${esc(t('Question'))}</b></div>`
  for (const q of it.questions || []) {
    const a = state.get(q.id) || { ids: new Set(), other: '' }
    h += `${q.header ? `<div class="eyebrow">${esc(q.header)}</div>` : ''}<div class="pq">${esc(q.question)}</div><div class="choices">`
    for (const o of q.options) {
      const on = pending ? a.ids.has(o.id) : it.picked?.includes(o.id)
      h += `<button class="choice ${on ? 'on' : ''}" ${pending ? '' : 'disabled'} data-c="choose" data-item="${esc(it.id)}" data-q="${esc(q.id)}" data-opt="${esc(o.id)}" data-multi="${q.multiSelect}" aria-pressed="${!!on}">
        <span class="grow">${esc(o.label)}${o.description ? `<span class="sub">${esc(o.description)}</span>` : ''}</span>${on ? icon('check', 'check') : ''}</button>`
    }
    h += '</div>'
    if (pending && q.freeText) h += `<textarea class="other" rows="2" data-item="${esc(it.id)}" data-q="${esc(q.id)}" placeholder="${esc(t('Or write an answer'))}">${esc(a.other)}</textarea>`
  }
  if (pending) {
    const ready = (it.questions || []).every((q) => { const a = state.get(q.id); return a && (a.ids.size || a.other.trim()) })
    h += `<div class="acts"><button class="btn primary" data-c="answer" data-item="${esc(it.id)}" data-rev="${it.rev}" ${ready ? '' : 'disabled'}>${esc(t('Send answer'))}</button></div>`
  } else if (it.resolution === 'cancelled') h += `<div class="dim">${esc(t('No longer asked'))}</div>`
  return h + '</div>'
}

// MARK: The composer

const drawComposer = () => settle(() => composer())
function composer(status = C && chatStatus([...C.items.values()], C.working)) {
  const v = $('#chat')
  if (!v || !C) return
  const ta = $('#chat-text', v)
  const member = groupMember(C.header)
  ta.placeholder = member ? t('Send messages in the group chat.') : t('Ask anything')
  ta.readOnly = $('#editor-text', v).readOnly = member
  $('.composer', v).classList.toggle('member', member)
  const steered = steering(C), queued = C.queued.filter((q) => !steered.includes(q))
  // Send all in the Queued header, as Orca's: disabled with Orca's reason while it can't go as one message.
  const all = !member && sendAllOffer(C, queued, { caps: C.header?.caps, status, connected: !C.reconnecting && !C.ended,
    busy: C.sendingAll || C.pending.some((p) => p.state === 'sending'), agent: C.header?.agent })
  const head = `<div class="q-head"><span class="eyebrow">${esc(t('Queued'))}</span>${all ? `<button class="btn" data-c="sendall" ${all.batch ? '' : 'disabled'}>${C.sendingAll ? icon('circle-notch', 'spin') : icon('paper-plane-right')}${esc(t('Send all'))}</button>` : ''}${queued[0]?.limitHeld && queued.length > 1 ? `<button class="icon-btn" data-c="unqueue-all" aria-label="${esc(t('Delete all'))}">${icon('trash')}</button>` : ''}</div>` +
    (all?.block && !C.sendingAll ? `<div class="q-why dim">${esc(sendAllWhy(all.block, t))}</div>` : '')
  $('.queued', v).innerHTML = queued.length ? head + queued.map((q) => { const stop = sendNowInterrupts(q, status === 'working', C.options, C.header?.agent), l = esc(t(stop ? 'Interrupt & send' : 'Send now'))
    // Delete on the far side from Send now, and it takes two taps (an armed one stays armed through redraws).
    const on = armed?.sel === deleteSel(q.id), dl = esc(t(on ? 'Tap again to delete' : 'Delete'))
    return `<div class="q"><button class="icon-btn${on ? ' armed' : ''}" data-c="unqueue" data-id="${esc(q.id)}" aria-label="${dl}"${on ? ` title="${dl}"` : ''}>${icon('trash')}</button>
    <span class="grow">${esc(oneLine(queuedLabel(q, t)))}</span>
    ${member || limitHolds(q, C.cut, C.limit, C.header?.agent) ? '' : `<button class="icon-btn" data-c="sendqueued" data-id="${esc(q.id)}" aria-label="${l}" title="${l}">${icon(stop ? 'stop' : 'paper-plane-right')}</button>`}</div>` }).join('') : ''
  // A send the host has not taken yet, while the agent is busy: in the list at once, dimmed, with a clock.
  const waiting = C.pending.filter((p) => p.queued && p.state === 'sending')
  if (waiting.length) $('.queued', v).innerHTML = (queued.length ? $('.queued', v).innerHTML : `<div class="eyebrow">${esc(t('Queued'))}</div>`) +
    waiting.map((p) => `<div class="q sending"><span class="grow">${esc(oneLine(p.text) || p.files.map((f) => f.split(/[\\/]/).at(-1)).join(', '))}</span><span class="clock" aria-label="${esc(t('Sending'))}">${icon('clock')}</span></div>`).join('')
  $('.attached', v).innerHTML = C.attach.map((a, i) => a.task ? tasksShow() ? cardHtml(a, i) : '' : `<span class="att ${a.state}" data-i="${i}">${a.url ? `<img alt="" src="${a.url}">` : icon(a.image ? 'image' : 'file-text')}<span class="nm">${esc(a.name)}</span>
    ${a.state === 'uploading' ? icon('circle-notch', 'spin') : a.state !== 'failed' ? '' : a.final ? icon('warning-circle', 'c-failed')
      : `<button class="icon-btn c-failed" data-c="reattach" data-i="${i}" aria-label="${esc(t('Retry'))}">${icon('arrow-clockwise')}</button>`}<button class="icon-btn" data-c="unattach" data-i="${i}" aria-label="${esc(t('Remove'))}">${icon('x')}</button></span>`).join('')
  const qr = $('.quote-row', v), qh = quoting() ? `<button class="quote-bar" data-c="quote" data-keep aria-label="${esc(t('Quote'))}">${icon('quotes')}<span class="qt">${esc(quoting().replace(/\s+/g, ' '))}</span><span class="pill">${esc(t('Quote'))}</span></button>` : ''
  if (qr._html !== qh) { qr.innerHTML = qh; qr._html = qh }
  const sugg = !member && suggestionChip(C, ui.cardOf(C.key)?.suggestion, ta.value, status)
  $('.sugg-row', v).innerHTML = sugg && !qh ? `<button class="sugg" data-c="sugg" data-text="${esc(sugg)}">↳ <span>${esc(sugg.replace(/\n/g, ' '))}</span></button>` : ''
  $('.composer', v).classList.toggle('has-sugg', !!(sugg && !qh))
  const o = C.options
  const mode = o?.permissionMode
  // One chip in the toolbar: model · effort, the permission mode's shield and Plan first's bulb; the sheet holds them all.
  const model = o?.models?.length ? modelWords(o) : mode ? modeLabel(mode) : ''
  const chips = model ? `<button class="chip-btn" data-c="model" aria-label="${esc([model, o.answering && t('Answering model: %@', answeringLabel(o)), mode && modeLabel(mode), o.plan === true && t('Plan first')].filter(Boolean).join(', '))}">${mode ? icon('shield-check') : ''}<span class="lbl">${esc(model)}</span>${o.plan === true ? icon('lightbulb') : ''}${icon('caret-down')}</button>` : ''
  const ch = $('.chips', v)
  if (ch._html !== chips) { ch.innerHTML = chips; ch._html = chips }
  v.style.setProperty('--composer-h', `${$('.composer', v).offsetHeight}px`)
  drawSubagentsPill(v)
  drawTasksPill(v)
  drawLaterPill(v)
  syncOpen()
  const uploading = C.attach.some((a) => a.state === 'uploading')
  const later = $('[data-c="save-later"]', v)
  later.hidden = member || !(ta.value.trim() || onMessage().some((a) => a.state === 'ready'))
  later.disabled = uploading // an attachment still on its way has nowhere to be kept
  const off = member || uploading || !C.header || !(ta.value.trim() || onMessage().some((a) => a.state === 'ready'))
  // Working with nothing to send, the composer's Send is Stop (same size and place), as in Orca mobile.
  const stop = status === 'working' && (member || (!ta.value.trim() && !onMessage().length))
  const sb = $('.cfield .send', v)
  if (sb.dataset.c !== (stop ? 'stop' : 'send')) {
    sb.dataset.c = stop ? 'stop' : 'send'
    sb.innerHTML = icon(stop ? 'stop' : 'paper-plane-right')
    sb.setAttribute('aria-label', t(stop ? 'Stop' : 'Send'))
    sb.classList.toggle('stop', stop)
    sb.disabled = false
  }
  for (const b of v.querySelectorAll('[data-c="send"]')) b.disabled = off
  drawEditorMeta()
}

/** The current effort's label, or '' when the host or the model offers no levels. */
const effortLabel = (o) => (o.efforts?.length && o.effort && (o.efforts.find((e) => e.value === o.effort)?.label || o.effort)) || ''
/** The model that answers in place of the picked one. */
const answeringLabel = (o) => o.models.find((m) => m.value === o.answering)?.label || modelLabel(C.header?.agent, o.answering)
/** The model chip's words: the model (and the one answering in its place), its effort, and Ultracode while it is on. */
const modelWords = (o) => [(o.models.find((m) => m.value === o.model)?.label || o.model || t('Model')) + (o.answering ? ` → ${answeringLabel(o)}` : ''), effortLabel(o), o.ultracode && t('Ultracode')].filter(Boolean).join(' · ')

const modeLabel = (m) => ({ ask: t('Ask before edits'), 'accept-edits': t('Accept edits'), auto: t('Auto'), 'full-access': t('Full access') }[m] || m)

async function loadOptions() {
  if (!C?.header?.caps?.length) return
  const key = C.key
  const r = await ui.send('chat.options', { key })
  if (C?.key === key && r.ok) { C.options = r.result; render() }
}

/** Send empties the field at once and the message shows in the transcript (or the Queued list, when the agent is busy)
 *  as a dimmed bubble until the host's copy arrives (settlePending). A refused send gives the text and files back.
 *  `text`: a fixed reply (the card's Go ahead), sent without touching the composer; with `saved` (`{ids, unseen, attach}`),
 *  the messages saved for later, which leave their list once the host has the message. True once the host took it. */
async function sendMessage(text = null, { continuing = null, saved = null, steer = false } = {}) {
  if (groupMember(C.header)) return ui.toast(t('Send messages in the group chat.'), 'danger')
  if (C.rewinding) return ui.toast(rewindWords('pending', t))
  const ta = $('#chat-text'), typed = text == null
  const ready = typed ? onMessage().filter((a) => a.state === 'ready') : saved?.attach || [], cards = ready.filter((a) => a.task)
  let body = typed ? expandMentions(ta.value, C.picks) : text
  if (!body.trim() && !ready.length) return
  if (!recordsFor(body, cards)) return tooLong()
  // Orca's own `/usage` runs here, as in Orca mobile: it opens the chat's usage and never reaches the agent.
  if (typed && !onMessage().length && isUsageCommand(ta.value, usageOffered(C))) {
    ta.value = ''; $('#editor-text').value = ''; closeEditor(); grow(ta); keepDraft(C.key, '', true); drawComposer()
    return usageSheet()
  }
  const key = C.key
  // `/plan` (Codex: `/default` too) switches the chat's mode, as in Orca; with words after it, they go once the mode
  // has switched, and stay in the field when it didn't.
  const mode = typed || saved ? interactionCommand(body, C.header?.agent, C.options?.plan != null, typed ? C.skill : saved.skill) : null
  if (mode && (mode.prompt.trim() || !ready.length)) {
    if (C.switching) return
    C.switching = true
    const r = await ui.send('chat.setOption', { key, optionKey: 'interactionMode', value: mode.mode })
    if (C?.key !== key) return
    C.switching = false
    loadOptions()
    if (!r.ok) return r.error?.code === 'offline' ? null : ui.toast(r.error?.message || t('Not connected'), 'danger')
    if (!mode.prompt.trim()) { ta.value = ''; C.picks = []; C.skill = null; $('#editor-text').value = ''; closeEditor(); grow(ta); keepDraft(key, '', true); drawComposer(); return }
    body = mode.prompt
  }
  const p = newPending(`pending:${++pendingN}`, C, { text: cards.length ? [body.trimEnd(), ...recordsFor(body, cards)].filter(Boolean).join('\n\n') : body, files: ready.filter((a) => !a.image && !a.task).map((a) => a.path), images: ready.filter((a) => a.image).map((a) => a.path), attach: ready })
  p.words = body
  p.skill = typed ? C.skill : null
  p.queued = !steer && chatStatus([...C.items.values()], C.working) !== 'done'
  C.pending.push(p)
  C.suggestion = null // it answers the turn before; the stream's next frame says so too
  if (typed) {
    ta.value = ''
    C.picks = []
    C.skill = null
    closeMention()
    C.attach = C.attach.filter((a) => !ready.includes(a))
    keepDraft(key, '', true)
    grow(ta)
    $('#editor-text').value = ''
    closeEditor()
  }
  if (saved) setSent(key, { ids: saved.ids, unseen: saved.unseen, text: sentText(p.text, p.files), known: [...p.known] })
  if (p.queued || steer) render('bottom'); else pinSent(p.id)
  let r = await ui.send('chat.send', { key, text: p.text, images: p.images, files: p.files, ...(continuing ? { continuing } : {}), ...(steer ? { steer } : {}), ...(p.queued ? { behind: true } : {}) })
  if (saved) r = laterReply(key, saved, r)
  if (!C || C.key !== key) {
    // Left before the answer: a refused message is the chat's draft, or waits there as "Not sent" when it has another.
    const back = typed && !r.ok && !draftOf(loadDrafts(), key), rest = (unsent.get(key) || []).filter((x) => x !== p || !(r.ok || saved || back))
    if (back) storeDraft(saveDraft(loadDrafts(), key, p.words, Date.now(), draftAttachments(p.attach), p.skill)); else if (saved && r.error) ui.toast(r.error.message, 'danger', 5)
    if (!r.ok) p.state = 'failed'
    if (rest.length) unsent.set(key, rest); else unsent.delete(key)
    return r.ok
  }
  if (r.ok) {
    p.ok = true
    for (const a of p.attach) if (a.url) URL.revokeObjectURL(a.url)
    p.attach = []
    C.pending = settlePending(C.pending, C)
  } else {
    if (r.error && (saved || r.error.code !== 'offline')) ui.toast(r.error.message, 'danger')
    if (saved) C.pending = C.pending.filter((x) => x !== p); else p.state = 'failed'
    if (C.room === p.id) dropPin()
    if (typed && failedSend(ta.value) === 'restore') restorePending(p.id)
  }
  render()
  return r.ok
}

/** Gives a failed send's text and files back to the composer (the text before anything typed since). */
function restorePending(id) {
  const p = C.pending.find((x) => x.id === id)
  if (!p) return
  C.pending = C.pending.filter((x) => x !== p)
  const ta = $('#chat-text')
  const back = collapseMentions(p.words, chatTitle)
  ta.value = restoredText(back.text, ta.value)
  C.picks = [...back.picks, ...C.picks]
  C.skill = p.skill
  C.attach.unshift(...p.attach.filter((a) => !C.attach.some((h) => sameAttach(h, a))))
  keepDraft(C.key, ta.value, true)
  grow(ta)
}

// MARK: Edit and resend: back to before one of the person's messages, which returns to the field (lib.js has the rules and
// Orca mobile's words). `C.rewinding`: a confirmed rewind until the host's copy no longer has the message; nothing is
// sent into the conversation it replaces.

const newestSeq = (c) => Math.max(-1, ...[...c.items.values()].map((it) => it.seq))

/** Asks first: what goes, what stays, and (where the host keeps file snapshots) whether the files go back too. */
async function rewindSheet(id) {
  const chat = C, why = rewindBlock(C)
  if (why) return ui.toast(rewindWords(why, t))
  if (!rewindTargets(C).has(id)) return
  const ask = chat.rewindAsk = { id, epoch: chat.epoch, seq: newestSeq(chat), files: chat.header.caps.includes(REWIND_FILES_CAP) ? 'checking' : null, on: true }
  const s = ui.openSheet(t('Rewind to here?'), (box) => { box.insertAdjacentHTML('beforeend', '<div class="rw"></div>'); fillRewind(box, ask) })
  if (!ask.files) return
  const r = await ui.send('chat.rewindCheck', { key: chat.key, itemId: id })
  ask.files = r.ok ? r.result.reason || 'ok' : 'checkpoint-unavailable'
  if (ui.currentSheet() === s) fillRewind(s.box, ask)
}

const filesToo = (ask) => ask.files === 'ok' && ask.on

function fillRewind(box, ask) {
  const files = filesToo(ask), label = t('Also rewind workspace files')
  $('.rw', box).innerHTML = ui.note(ask.files ? t('Discard this message and everything after it. The message returns to the composer so you can edit and resend it.')
    : t('Discard this message and everything after it? The message returns to the composer so you can edit and resend it. File changes on disk are kept.')) +
    (ask.files ? ui.group(ui.row(label, { act: 'chat-rewind-files', on: files, disabled: ask.files !== 'ok', sub: ask.files === 'checking' ? t('Checking file snapshot...')
      : ask.files === 'ok' ? t('Undoes both agent and manual file edits made since this turn.') : rewindFilesWords(ask.files, t) })) : '') +
    `<div class="acts"><button class="btn" data-act="sheet-cancel">${esc(t('Cancel'))}</button><button class="btn danger" data-act="chat-rewind-go"${ask.files === 'checking' ? ' disabled' : ''}>${esc(files ? t('Rewind chat & files') : t('Rewind'))}</button></div>`
}

async function rewind(ask) {
  const chat = C, say = (reason) => { if (C === chat) ui.toast(rewindWords(reason, t), 'danger', 6) }
  // What was confirmed is what was on screen then.
  if (chat.epoch !== ask.epoch || newestSeq(chat) !== ask.seq) return say('stale-epoch')
  const why = rewindBlock(chat)
  if (why) return say(why)
  chat.rewinding = ask.id
  render('keep')
  const free = () => { chat.rewinding = null; clearTimeout(chat.rewindTimer); if (C === chat) render('keep') }
  let it = chat.items.get(ask.id)
  // A cut message is fetched whole first: after the rewind the host no longer has it.
  if (it.truncated) {
    const w = await ui.send('chat.item', { key: chat.key, itemId: ask.id })
    if (!w.ok || w.result.truncated) { free(); return say('refused') }
    it = w.result
  }
  const r = await ui.send('chat.rewind', { key: chat.key, itemId: ask.id, epoch: ask.epoch, ...(ask.files ? { restoreFiles: filesToo(ask) } : {}) })
  // The connection dropped with the rewind out: it may have run, as when the host can't tell.
  const refused = r.ok ? r.result.refused : r.error?.code === 'offline' ? 'outcome-unknown' : r.error ? 'refused' : 'unavailable'
  if (!refused || refused === 'outcome-unknown') takeBack(chat, it)
  if (refused) { free(); return say(refused) }
  if (ask.files && filesToo(ask) && r.result.filesRestored === false) {
    // Where the replaced files are is said nowhere else: in any chat, and for longer.
    const left = r.result.filesPartlyRestored
    if (left) ui.toast(rewindWords('files-partial', t, left), 'danger', 60)
    else say(r.result.filesRollbackIncomplete ? 'files-partial' : 'files-failed')
  } else if (r.result.filesKept) say('files-kept')
  chat.rewound = true
  chat.room = chat.pin = null
  chat.rewindTimer = setTimeout(() => { free(); say('timeout') }, 120_000)
  if (C === chat) { rewindSettled(); render('bottom'); loadOptions() }
}

/** The rewind is over once the host's copy of the chat no longer has the message. */
function rewindSettled() {
  if (!C.rewound || C.items.has(C.rewinding)) return
  clearTimeout(C.rewindTimer)
  C.rewinding = null
  C.rewound = false
}

/** Puts a discarded message back: into the field, or into the chat's draft when the person has left it. */
function takeBack(chat, it) {
  const { text, attach } = returnedMessage(it, t('Pasted text'), tasksShow())
  // A mode's command never reaches the chat: a message there that starts like one was a skill's.
  const led = /^\/(\S+)/.exec(text)?.[1]
  if (C !== chat) {
    if (C?.key === chat.key) return takeBack(C, it)
    const d = loadDrafts(), held = draftAttachOf(d, chat.key)
    const all = [...held, ...attach.filter((a) => !held.some((h) => sameAttach(h, a)))]
    storeDraft(saveDraft(d, chat.key, returnedText(draftOf(d, chat.key), text), Date.now(), all, d[chat.key]?.skill || led))
    return
  }
  const ta = $('#chat-text'), back = collapseMentions(text, chatTitle), next = returnedText(ta.value, back.text)
  if (next !== ta.value) C.picks = [...livePicks(ta.value, C.picks), ...back.picks]
  if (!leadsWith(ta.value, C.skill)) C.skill = led
  ta.value = next
  if (!$('#chat .editor').hidden) { $('#editor-text').value = next; marks($('#editor-text')) }
  for (const a of attach) if (!C.attach.some((h) => sameAttach(h, a))) C.attach.push(restored(a))
  keepDraft(C.key, ta.value, true)
  grow(ta)
  drawComposer()
}

// MARK: Background work: what this chat started that runs elsewhere (its Orca workers, and its own background tasks
// still running: subagents, workflows, shell commands, monitors) and what finished of them. A pill over the composer sums
// them up as Orca does ("2 agents · 1 shell · 1 monitor", "7 done · 1 failed"); a tap lists them, a tap on a workflow opens its
// phases and one on a phase its agents, and a tap on a worker opens its chat.

const SUB_ICON = { waiting: 'hand-palm', working: 'circle-notch', done: 'check-circle', failed: 'x-circle' }
const TASK_ICON = { agent: 'robot', command: 'terminal-window', monitor: 'pulse', workflow: 'flow-arrow', unknown: 'question' }
const subIcon = (state) => `<span class="lead c-${state}">${icon(SUB_ICON[state], state === 'working' ? 'spin' : '')}</span>`
// Muted, as Orca mobile draws a task's kind; a monitor reads as live, one that waits for you as waiting.
const taskIcon = (r) => `<span class="lead c-${r.state === 'waiting' ? 'waiting' : r.task === 'monitor' ? 'working' : 'done'}">${icon(TASK_ICON[r.task])}</span>`
const subState = (s) => ({ waiting: t('Waiting for you'), working: t('Working'), done: t('Finished'), failed: t('Failed') }[s])
let pillTicks = false // the pill shows a clock (one shell command): the chat redraws every second

function drawSubagentsPill(v) {
  const now = Date.now()
  const s = backgroundWork(C.tasks, C.workers, now, C.finished), sum = backgroundSummary(s.rows, t, now)
  const pill = $('.subs-pill', v)
  pill.hidden = !sum
  v.classList.toggle('has-subs', !!sum)
  pillTicks = !!sum?.ticks
  if (!sum) return
  const waiting = s.rows.some((r) => r.state === 'waiting')
  const html = `${subIcon(waiting ? 'waiting' : s.running ? 'working' : sum.failed ? 'failed' : 'done')}<span class="said"><span class="words">${esc(sum.words)}</span>${sum.detail ? `<span class="detail"> — ${esc(sum.detail)}</span>` : ''}</span>${sum.failed ? `<span class="c-failed"> · ${esc(sum.failed)}</span>` : ''}`
  if (pill._html !== html) { pill._html = html; pill.innerHTML = html }
  pill.setAttribute('aria-label', (sum.detail ? `${sum.words} — ${sum.detail}` : sum.words) + (sum.failed ? ` · ${sum.failed}` : ''))
}

/** The chat's open tasks (tasks.js), at the left of that row, working or not; in the waiting colour, with the hand, when one asks something. */
function drawTasksPill(v) {
  const { open, asks } = tasksOfChat(C.key), n = open.length, pill = $('.tasks-pill', v)
  pill.hidden = !n
  v.classList.toggle('has-tasks', !!n)
  if (!n) return
  pill.classList.toggle('asks', asks)
  const html = `${icon('list-checks')}<span>${shortCount(n)}</span>${asks ? `<span class="hand">${icon('hand-palm')}</span>` : ''}`
  if (pill._html !== html) { pill._html = html; pill.innerHTML = html }
  pill.setAttribute('aria-label', [t('Tasks of this chat'), t('Open · %d', n), asks && t('Asks you something')].filter(Boolean).join(', '))
}

/** A `tasks` line: the open chat's pill follows, and so do the tasks on its messages. */
export const chatTasksPill = () => (C?.attach.some((a) => a.task) || [...(C?.items.values() ?? [])].some((it) => it.role === 'user' && it.text?.includes(' · tr-')) ? render() : keepBottom(drawTasksPill))

/** Draws a pill that may come or go, the transcript kept at the latest when it was there. */
function keepBottom(drawPill) {
  const v = $('#chat')
  if (!v || !C || v.hidden) return
  const scroll = $('.chat-scroll', v), atBottom = scroll.scrollHeight - scroll.scrollTop - scroll.clientHeight < 80
  drawPill(v)
  if (atBottom && !C.pin) scroll.scrollTop = scroll.scrollHeight
}

let subsSheet = null
const runOpen = new Map() // what was opened or closed by hand in the sheet: a workflow, a phase, a phase's other agents
const PHASE_AGENTS = 5 // a phase opens with this many, as in Orca; "Show more" has the rest

function subagentsSheet() {
  runOpen.clear()
  subsSheet = ui.openSheet(t('Running'), (box) => { box.insertAdjacentHTML('beforeend', '<div class="subs-body"></div>'); fillSubagents(box) },
    fillSubagents, C.header?.title)
}

function redrawSubagentsSheet() { if (subsSheet && ui.currentSheet() === subsSheet) fillSubagents(subsSheet.box) }

const RUN_ICON = { running: 'circle-notch', done: 'check', failed: 'x-circle', stopped: 'stop', unknown: 'question', queued: 'circle-dashed', skipped: 'circle-dashed' }
const RUN_TONE = { running: 'working', done: 'passing', failed: 'failed' }
const runMark = (state) => `<span class="lead c-${RUN_TONE[state] || 'done'}">${icon(RUN_ICON[state], state === 'running' ? 'spin' : '')}</span>`
const failedWords = (n) => n ? ` · <span class="c-failed">${esc(t('%@ failed', String(n)))}</span>` : ''
/** A row that opens what is under it; `opens`: it is open until a tap says otherwise. Plain text when it has nothing. */
function runRow(cls, key, { opens, empty, label, body }) {
  const open = !empty && (runOpen.get(key) ?? !!opens)
  const html = empty ? `<div class="${cls}">${body}</div>`
    : `<button class="${cls}" data-act="chat-run" data-key="${esc(key)}" aria-expanded="${open}" aria-label="${esc(label)}">${body}${icon(open ? 'caret-down' : 'caret-right', 'mark')}</button>`
  return { open, html }
}

/** A workflow: its phase and count as Orca words them ("Phase 2/3 · Review · 3/6"), opening into its phases. */
function runHtml(r, now) {
  const { run } = r, at = run.current, of = at || run, name = r.title || taskKindLabel('workflow', t)
  const end = { failed: t('run failed'), stopped: t('stopped'), unknown: t('status unavailable') }[run.state]
  const time = r.startedAt ? duration((r.ended ? r.endedAt : now) - r.startedAt) : null
  const said = (count) => [r.state === 'waiting' && t('waiting'), at && t('Phase %d/%d', at.position, at.count), at?.title, of.total > 0 && count, end, time].filter(Boolean)
  const row = runRow('opt has-icon run', r.id, { empty: !run.phases.length && !r.message, label: [name, ...said(t('%d of %d agents done', of.done, of.total)), run.failed && t('%@ failed', String(run.failed))].filter(Boolean).join(', '),
    body: `${runMark(run.state === 'done' && run.failed ? 'failed' : run.state)}<span class="grow"><span class="label">${esc(name)}</span><span class="sub">${esc(said(`${of.done}/${of.total}`).join(' · '))}${failedWords(run.failed)}</span></span>` })
  const why = run.state === 'failed' && r.message ? `<p class="run-error c-failed">${esc(runReason(r.message))}</p>` : ''
  return `<div>${row.html}${row.open ? `<div class="phases">${why}${run.phases.map((p) => phaseHtml(r.id, p, now)).join('')}</div>` : ''}</div>`
}

function phaseHtml(id, p, now) {
  const key = `${id}/${p.index}`, name = p.index == null ? t('Agents') : p.title || t('Phase %d', p.index), word = taskStateWord(p.state, t)
  const row = runRow('phase', key, { opens: p.opens, empty: !p.total, label: [name, word, t('%d of %d agents done', p.done, p.total), p.failed && t('%@ failed', String(p.failed))].filter(Boolean).join(', '),
    body: `${runMark(p.state)}<span class="label">${esc(name)}</span><span class="meta">${p.total ? `${p.done}/${p.total}` : esc(word)}${failedWords(p.failed)}</span>` })
  if (!row.open) return row.html
  const all = runOpen.get(`${key}/more`), rest = p.agents.length - PHASE_AGENTS
  return row.html + (all ? p.agents : p.agents.slice(0, PHASE_AGENTS)).map((a) => runAgentHtml(a, now)).join('') +
    (rest > 0 ? `<button class="phase more" data-act="chat-run" data-key="${esc(key)}/more" aria-expanded="${!!all}">${esc(all ? t('Show less') : t('Show %d more', rest))}</button>` : '') +
    (p.hidden > 0 ? `<p class="agent-row dim">${esc(t('%d more not listed', p.hidden))}</p>` : '')
}

/** An agent of a workflow: its state, the tool it runs now, its model, tokens and time, and why it failed. */
function runAgentHtml(a, now) {
  const ms = a.state === 'running' ? a.startedAt && now - a.startedAt : a.durationMs
  const sub = [taskStateWord(a.state, t), a.state === 'running' && [a.tool, a.activity].filter(Boolean).join(': '),
    a.model && modelLabel(a.model.startsWith('claude') ? 'claude' : '', a.model), a.tokens && t('%@ tokens', tokenCount(a.tokens)), ms != null && duration(ms)].filter(Boolean).join(' · ')
  return `<div class="agent-row">${runMark(a.state)}<span class="grow"><span class="label">${esc(a.label)}</span><span class="sub">${esc(sub)}</span>${a.error ? `<span class="sub c-failed">${esc(a.error)}</span>` : ''}</span></div>`
}

function fillSubagents(box) {
  const body = $('.subs-body', box)
  if (!body || !C) return
  const now = Date.now()
  const s = backgroundWork(C.tasks, C.workers, now, C.finished)
  const since = (r) => r.startedAt ? duration(now - r.startedAt) : ''
  // A task: its kind, Orca's word for its state, and how long it has run; a finished subagent, how long it took and what it
  // said last.
  const task = (r) => ui.row(r.title || taskKindLabel(r.task, t), { lead: taskIcon(r), sub: (r.ended
    ? [taskStateWord(r.taskState, t), r.startedAt && duration(r.endedAt - r.startedAt), plainText(r.message)]
    : [taskKindLabel(r.task, t), taskStateWord(r.taskState, t), since(r)]).filter(Boolean).join(' · ') })
  const worker = (r) => {
    const time = r.state === 'working' || r.state === 'waiting' ? since(r) : clock(r.endedAt)
    return ui.row(r.title || t('Subagent'), { lead: subIcon(r.state), sub: [subState(r.state), r.machine, time].filter(Boolean).join(' · '),
      ...(r.key ? { act: 'chat-id', data: { id: r.key } } : {}) })
  }
  const live = (r) => r.state === 'working' || r.state === 'waiting', rest = s.rows.filter((r) => !r.run)
  const runs = s.rows.filter((r) => r.run).map((r) => runHtml(r, now))
  const tasks = rest.filter((r) => r.kind === 'task' && live(r)), workers = rest.filter((r) => r.kind !== 'task' && live(r)), ended = rest.filter((r) => !live(r))
  const title = s.running || !s.rows.length ? t('Running') : t('Finished work')
  $('h2', box).textContent = title
  box.setAttribute('aria-label', title)
  const html = ui.group(runs, { title: t('Workflows') }) + ui.group(tasks.map(task), { title: t('In the background') }) +
    ui.group(workers.map(worker), { title: t('Workers') }) +
    ui.group(ended.map((r) => r.kind === 'task' ? task(r) : worker(r)), { title: t('Done recently') }) +
    (s.rows.length ? '' : ui.note(t('Nothing running now.')))
  if (body._html === html) return
  const key = document.activeElement?.dataset.key
  body._html = html
  body.innerHTML = html
  if (key) body.querySelector(`[data-key="${CSS.escape(key)}"]`)?.focus({ preventScroll: true })
}

// MARK: The full-screen editor: a second field over the chat for long messages. It copies the composer's text and
// caret in, mirrors every edit back (so drafts and Send work as before) and copies the caret out when it closes.
// Back closes it first: it holds a history entry, like a sheet.

let editorEntry = false

function openEditor() {
  const v = $('#chat'), ed = $('.editor', v)
  if (!C || !ed.hidden) return
  const ta = $('#chat-text'), et = $('#editor-text')
  et.value = ta.value
  $('.title', ed).textContent = $('.chat-head .title', v).textContent
  history.pushState({ editor: true }, '', location.href)
  editorEntry = true
  ed.hidden = false
  fitEditor()
  marks(et)
  drawEditorMeta()
  et.focus({ preventScroll: true })
  et.setSelectionRange(ta.selectionStart, ta.selectionEnd)
  const y = et.selectionEnd / Math.max(1, et.value.length) * et.scrollHeight
  et.scrollTop = Math.max(0, y - et.clientHeight / 2)
}

/** Closes the editor; the text stays in the composer. `popped`: the history entry is already gone (Back, or leaving the chat). */
function closeEditor(popped = false) {
  const ed = $('#chat .editor')
  if (!ed || ed.hidden) return
  const ta = $('#chat-text'), et = $('#editor-text')
  if (ta.value !== et.value) { ta.value = et.value; grow(ta) }
  ta.setSelectionRange(et.selectionStart, et.selectionEnd)
  ed.hidden = true
  et.blur()
  if (editorEntry && !popped) history.back()
  editorEntry = false
}

/** Sizes the editor to what the on-screen keyboard leaves of the page. */
function fitEditor() {
  const ed = $('#chat .editor')
  if (!ed || ed.hidden) return
  const b = editorBox(window.visualViewport)
  ed.style.top = `${b.top}px`
  ed.style.height = b.height ? `${b.height}px` : ''
  drawEditorMeta()
}

/** The attachments count and the model chip beside Send, only the ones that fit on the line. */
function drawEditorMeta() {
  const ed = $('#chat .editor')
  if (!ed || ed.hidden || !C) return
  const o = C.options
  const model = o?.models?.length ? esc(modelWords(o)) : ''
  const n = onMessage().length, att = n ? `${icon('paperclip')}${n}` : ''
  const meta = $('.meta', ed)
  meta.innerHTML = `${att ? `<span class="chip" aria-label="${esc(t('Attachments: %d', n))}">${att}</span>` : ''}${model ? `<span class="chip">${model}</span>` : ''}`
  for (const c of [...meta.children].reverse()) if (meta.scrollWidth > meta.clientWidth) c.remove()
}

addEventListener('popstate', () => { if (editorEntry) { editorEntry = false; closeEditor(true) } })
addEventListener('keydown', (e) => { if (e.key === 'Escape' && !$('#chat .editor')?.hidden) { e.preventDefault(); closeEditor() } })
window.visualViewport?.addEventListener('resize', fitEditor)
window.visualViewport?.addEventListener('scroll', fitEditor)

// MARK: Quote: text selected in the transcript (Android's handles) offers a bar above the field; its tap appends the
// text to the message as a Markdown quote (lib.js appendQuote), as Orca's Quote does.

let selected = '', held = '', heldTimer = 0
/** The text the bar offers: the transcript's selection, or the one a tap on the bar is taking. */
const quoting = () => held || selected

document.addEventListener('selectionchange', () => {
  if (!C) return
  const s = getSelection(), rows = $('#chat .rows')
  const r = s && !s.isCollapsed && s.rangeCount ? s.getRangeAt(0) : null
  const text = r && rows?.contains(r.commonAncestorContainer) && $('#chat .editor').hidden ? s.toString().trim() : ''
  if (text === selected) return
  selected = text
  drawComposer()
})

/** A finger on the bar: the tap that follows may clear the selection before its click, so the text is kept for it. */
function holdQuote() {
  held = quoting()
  clearTimeout(heldTimer)
  heldTimer = setTimeout(() => { held = ''; if (C) drawComposer() }, 800)
}

/** Adds `text` (what is selected, or a whole reply) to the end of the message as a quote. */
function quote(text = quoting()) {
  const ta = $('#chat-text'), clean = stripHidden(text), r = appendQuote(ta.value, clean.text)
  if (clean.removed) hiddenToast(clean.removed)
  held = selected = ''
  clearTimeout(heldTimer)
  getSelection()?.removeAllRanges()
  if (!r) return drawComposer()
  ta.value = r.text
  grow(ta)
  drawComposer()
  keepDraft(C.key, ta.value)
  ta.focus({ preventScroll: true })
  ta.setSelectionRange(r.caret, r.caret)
  ta.scrollTop = ta.scrollHeight
}

// MARK: @ mentions (docs/phone.md, "Mentions"). Typing `@` lists the owner's agent sessions (the board's, on every
// machine), the bots of the chat's host (a bot's chats one level down) and of the computers paired with it, and the workspace's files. A pick
// shows as a chip in the field (lib.js mentionPick: its label there, its text in the message); a file goes in as `@path`.

const RECENT_MENTIONS = 'ab.mention-recent'
const recentMentions = () => { try { return JSON.parse(localStorage.getItem(RECENT_MENTIONS)) || [] } catch { return [] } }

/** An edit that cut into a pick's label takes the whole label; picks whose label is gone are dropped. */
function pickEdit(x) {
  if (!C) return
  const prev = x._prev
  x._prev = null
  const set = (r) => { x.value = r.text; x.setSelectionRange(r.caret, r.caret) }
  if (prev != null) {
    // What the edit put in loses its hidden characters (a paste, a drop, a keyboard's insert), with a word on why.
    const h = hiddenEdit(prev, x.value)
    if (h) { set(h); if (h.removed) hiddenToast(h.removed) }
    // A Return after a list item continues the list; on an empty item it ends it; in a code block it keeps the indent.
    const r = mentionEdit(prev, x.value, C.picks) || markdownReturn(prev, x.value, x.selectionEnd)
    if (r) set(r)
  }
  C.picks = livePicks(x.value, C.picks)
  if (!leadsWith(x.value, C.skill)) C.skill = null
}

const hiddenToast = (n) => ui.toast(n === 1 ? t("1 hidden character removed. Hidden characters can carry instructions you can't see.")
  : t("%d hidden characters removed. Hidden characters can carry instructions you can't see.", n), 'info', 5)

/** Opens, follows or closes the list for the `@` at the composer's caret. */
function syncMention() {
  if (!C) return
  const ta = $('#chat-text')
  const at = document.activeElement === ta && ta.selectionStart === ta.selectionEnd ? mentionAt(ta.value, ta.selectionEnd, C.picks) : null
  if (!at) return closeMention()
  if (C.menu?.start !== at.start) C.menu = { start: at.start, bot: null }
  C.menu.query = at.query
  if (!C.mentions || Date.now() - C.mentionsAt > 30_000) loadMentions()
  loadFiles(at.query)
  drawMention()
}

function closeMention() {
  if (!C?.menu) return
  C.menu = null
  drawMention()
}

async function loadMentions() {
  if (C.mentionsLoading) return
  const c = C
  c.mentionsLoading = true
  loadPeerBots(c)
  const r = await ui.send('chat.mentions', { key: c.key }, { quietly: true })
  c.mentionsLoading = false
  if (!r.ok) return
  c.mentions = r.result
  c.mentionsAt = Date.now()
  if (C === c) drawMention()
}

/** The bots of the computers paired with the chat's, which join the list when they arrive: it never waits on them. */
async function loadPeerBots(c) {
  const r = await ui.send('chat.mentionPeers', { key: c.key }, { quietly: true })
  if (!r.ok) return
  c.peerBots = r.result.bots || []
  if (C !== c) return
  const box = $('#chat .mention-menu'), top = box?.scrollTop
  drawMention()
  if (box) box.scrollTop = top
}

const FILES_EVERY = 30_000 // ms: as long as Orca keeps its own list, so a file the agent just made turns up
let filesTimer = 0
function loadFiles(query) {
  clearTimeout(filesTimer)
  const c = C, had = c.fileHits.get(query)
  if (/\s/.test(query) || (had && Date.now() - had.at < FILES_EVERY)) return
  filesTimer = setTimeout(async () => {
    const r = await ui.send('chat.mentionFiles', { key: c.key, query }, { quietly: true })
    // A failed read keeps the last answer and is asked again.
    c.fileHits.set(query, r.ok ? { paths: r.result.paths || [], at: Date.now() } : { paths: had?.paths || [], at: 0 })
    if (C === c && C.menu?.query === query) drawMention()
  }, 150)
}

const agentMark = (a) => a ? `<span class="amark kind k-${esc(a)}">${esc(a[0].toUpperCase())}</span>` : `<span class="amark">${icon('robot')}</span>`
const botMark = (av = {}) => av.kind === 'image' && av.path ? `<img class="amark" alt="" src="/avatars/${esc(av.path.split('/').pop())}">`
  : av.mascot ? mascotHtml(av, 'amark') : `<span class="amark bot">${esc(av.text || '?')}</span>`
const mentionRow = (i, lead, title, sub, trail = '') => `<div class="mrow"><button class="mpick" data-keep data-c="mention" data-i="${i}">${lead}<span class="mt"><span class="mn">${esc(title)}</span>${sub ? `<span class="ms">${esc(sub)}</span>` : ''}</span></button>${trail}</div>`

function drawMention() {
  const box = $('#chat .mention-menu')
  if (!box) return
  const m = C?.menu
  let html = ''
  C && (C.menuRows = [])
  const add = (row) => C.menuRows.push(row) - 1
  if (m?.bot) {
    const b = m.bot
    html = `<button class="mhead" data-keep data-c="mention-back">${icon('arrow-left')}<span>${esc(t('Chats of %@', b.name))}</span></button>`
    html += b.chats === 'loading' ? `<div class="mnote">${icon('circle-notch', 'spin')}</div>`
      : b.chats === 'error' ? `<div class="mnote">${esc(t('This bot\'s chats couldn\'t be read.'))}</div>`
      : b.chats.length ? b.chats.map((c) => mentionRow(add({ kind: 'bot', id: b.id, name: b.name, chat: c }), icon(c.home ? 'house' : 'chat-circle'), c.home ? t('Home') : c.title || t('Chat'), c.at ? inboxAge(t, c.at) : '')).join('')
      : `<div class="mnote">${esc(t('This bot has no other chats.'))}</div>`
  } else if (m) {
    const groups = mentionGroups({ ...C.mentions, bots: [...(C.mentions?.bots || []), ...C.peerBots] }, m.query, recentMentions(), C.fileHits.get(m.query)?.paths || [])
    const title = { agent: t('Agents'), bot: t('Bots'), file: t('Files') }
    html = groups.map((g) => `<div class="eyebrow">${esc(title[g.kind])}</div>` + g.rows.map((r) => {
      const i = add(r)
      if (r.kind === 'agent') return mentionRow(i, agentMark(r.agent), r.name, [r.place, r.machine, r.at ? inboxAge(t, r.at) : ''].filter(Boolean).join(' · '))
      if (r.kind === 'bot') return mentionRow(i, botMark(r.avatar), r.name, [r.machine, r.purpose && t('For: %@', r.purpose)].filter(Boolean).join(' · '),
        C.mentions?.chats && !r.address ? `<button class="icon-btn" data-keep data-c="mention-chats" data-i="${i}" aria-label="${esc(t('Chats of %@', r.name))}">${icon('caret-right')}</button>` : '')
      const folder = r.path.endsWith('/'), name = r.path.replace(/\/$/, '').split('/').pop(), dir = r.path.slice(0, r.path.length - name.length - (folder ? 1 : 0))
      return mentionRow(i, `<span class="amark">${icon(folder ? 'folder' : 'file-text')}</span>`, name + (folder ? '/' : ''), dir.replace(/\/$/, ''))
    }).join('')).join('')
  }
  if (box._html === html) return
  box._html = html
  box.innerHTML = html
  box.hidden = !html
  if (html) box.scrollTop = 0
}

/** Puts the picked row where the `@` is being typed: a chip for an agent or a bot, `@path` for a file. */
function pickMention(row) {
  const ta = $('#chat-text'), m = C?.menu
  if (!row || !m) return
  const pick = row.kind === 'file' ? null : mentionPick(row)
  const text = pick ? pick.label : fileRef(row.path)
  if (!pick && row.kind !== 'file') return
  // In the text's order: two computers' bots may share a name, and each label takes the first pick that has it.
  const before = mentionHits(ta.value, C.picks)
  const caret = ta.selectionEnd, rest = ta.value.slice(caret)
  ta.value = `${ta.value.slice(0, m.start)}${text}${rest.startsWith(' ') ? '' : ' '}${rest}`
  const to = m.start + text.length + 1
  ta.setSelectionRange(to, to)
  if (pick) {
    C.picks = [...before.filter((h) => h.start < m.start).map((h) => h.pick), pick, ...before.filter((h) => h.start >= m.start).map((h) => h.pick)]
    const key = row.kind === 'agent' ? `agent:${row.ref}` : `bot:${row.id}`
    try { localStorage.setItem(RECENT_MENTIONS, JSON.stringify(rememberMention(recentMentions(), key))) } catch {}
  }
  closeMention()
  grow(ta)
  drawComposer()
  keepDraft(C.key, ta.value)
  ta.focus({ preventScroll: true })
}

/** One level down: the bot's chats (its Home first, then the newest), read from its host. */
async function botChats(row) {
  if (!row || !C?.menu) return
  const c = C
  c.menu.bot = { id: row.id, name: row.name, chats: 'loading' }
  drawMention()
  const r = await ui.send('chat.mentionChats', { key: c.key, botId: row.id }, { quietly: true })
  if (C !== c || c.menu?.bot?.id !== row.id) return
  c.menu.bot.chats = r.ok ? r.result.chats || [] : 'error'
  drawMention()
}

// MARK: Two taps: Clear message and a queued message's Delete. The first tap arms the button (red, "Tap again to …"),
// a second within 3 s does it. Clear empties the field and the draft; attachments stay.

/** The armed button(s): their selector and resting label. */
let armed = null
/** Whether this tap does it (the buttons at `sel` were armed) or only arms them. */
function armTap(sel, label, rest) {
  if (armed?.sel === sel) { disarm(); return true }
  disarm()
  for (const b of document.querySelectorAll(sel)) { b.classList.add('armed'); b.setAttribute('aria-label', label); b.title = label }
  armed = { sel, rest, timer: setTimeout(disarm, 3000) }
  return false
}

function disarm() {
  if (!armed) return
  clearTimeout(armed.timer)
  for (const b of document.querySelectorAll(armed.sel)) { b.classList.remove('armed'); b.setAttribute('aria-label', armed.rest); b.removeAttribute('title') }
  armed = null
}

const CLEAR = '#chat [data-c="clear"]'
const deleteSel = (id) => `#chat [data-c="unqueue"][data-id="${CSS.escape(id)}"]`

function clearTap() {
  if (!armTap(CLEAR, t('Tap again to clear'), t('Clear message'))) return
  const ta = $('#chat-text'), et = $('#editor-text')
  ta.value = ''
  C.picks = []
  C.skill = null
  closeMention()
  if (!$('#chat .editor').hidden) { et.value = ''; marks(et) }
  grow(ta)
  drawComposer()
  keepDraft(C.key, '', true)
}

// MARK: Drafts: the composer's text and its uploaded attachments, per chat, in localStorage

const DRAFTS = 'ab.chat-drafts'
let draftTimer = 0
function loadDrafts() { try { return pruneDrafts(JSON.parse(localStorage.getItem(DRAFTS))) } catch { return {} } }
function storeDraft(d) { try { Object.keys(d).length ? localStorage.setItem(DRAFTS, JSON.stringify(d)) : localStorage.removeItem(DRAFTS) } catch {} }
/** Saves `text` as `key`'s draft (debounced; `now` writes at once, and an empty text clears it). */
function keepDraft(key, text, now = false) {
  clearTimeout(draftTimer)
  const attach = C?.key === key ? draftAttachments(C.attach) : []
  const write = () => storeDraft(saveDraft(loadDrafts(), key, C?.key === key ? expandMentions(text, C.picks) : text, Date.now(), attach, ...(C?.key === key ? [C.skill] : [])))
  if (now) write(); else draftTimer = setTimeout(write, 400)
}
addEventListener('pagehide', () => { if (C) { clearTimeout(draftTimer); keepDraft(C.key, $('#chat-text')?.value || '', true); keepChat(true) } })

// The app and a bubble may show the same chat: a draft one of them changed shows in the other, which would write its
// older copy over it when it closes.
addEventListener('storage', (e) => {
  if (e.key === LATER) return laterChanged()
  if (e.key !== DRAFTS || !C) return
  const of = (json) => { let d; try { d = JSON.parse(json) } catch { /* none */ } return { text: draftOf(d, C.key), attach: draftAttachOf(d, C.key), skill: d?.[C.key]?.skill || null } }
  const now = of(e.newValue)
  if (JSON.stringify(now) === JSON.stringify(of(e.oldValue))) return
  clearTimeout(draftTimer)
  const kept = C.attach.filter((a) => a.state === 'ready')
  C.attach = [...now.attach.map((a) => kept.find((k) => sameAttach(k, a)) || restored(a)), ...C.attach.filter((a) => a.state !== 'ready')]
  C.skill = now.skill
  setText(now.text)
})

/** Fills the field (and the open editor) with a draft's text. */
function setText(text) {
  const ta = $('#chat-text'), d = collapseMentions(text)
  ta.value = d.text
  C.picks = d.picks
  if (!$('#chat .editor').hidden) { $('#editor-text').value = d.text; marks($('#editor-text')) }
  grow(ta)
  drawComposer()
}

// MARK: Saved for later: messages set aside, per chat, in localStorage beside the drafts, in a draft's shape (`{id, text, at,
// attach}`) and with no age limit. Putting one back only fills the field; what the field held takes its place in the list.

const LATER = 'ab.chat-later'
function loadLater() { try { return JSON.parse(localStorage.getItem(LATER)) || {} } catch { return {} } }
/** `key`'s saved messages, the newest first. */
const laterOf = (key) => [...(loadLater()[key] || [])].sort((a, b) => b.at - a.at)
/** False, and says so, when the phone could not keep them: nothing may leave the field then. */
function storeLater(key, list) {
  const all = loadLater()
  if (list.length) all[key] = list; else delete all[key]
  try { localStorage.setItem(LATER, JSON.stringify(all)) } catch { ui.toast(t('This phone could not save the message; it stays in the field.'), 'danger', 5); return false }
  laterChanged()
  return true
}
const laterEntry = (text, attach, skill) => (text.trim() || attach.length ? { id: `${Date.now()}-${Math.random().toString(36).slice(2)}`, text, at: Date.now(), attach, ...(skill ? { skill } : {}) } : null)
const inField = () => laterEntry(expandMentions($('#chat-text').value, C.picks), draftAttachments(C.attach), C.skill)

/** The field holds `entry` (null: nothing); an attachment that is not on the computer yet stays. */
function fillField(entry) {
  for (const a of C.attach) if (a.state === 'ready' && a.url) URL.revokeObjectURL(a.url)
  C.attach = [...(entry?.attach || []).map(restored), ...C.attach.filter((a) => a.state !== 'ready')]
  C.skill = entry?.skill || null
  setText(entry?.text || '')
  keepDraft(C.key, $('#chat-text').value, true)
}

function saveLater() {
  const key = C.key, entry = inField()
  if (!entry || !storeLater(key, [entry, ...laterOf(key)])) return
  closeMention()
  fillField(null)
  ui.toast(t('Saved for later.'), 'info', 5, () => putBack(key, entry.id))
}

/** Back in the field of `key`'s chat, or in its draft when the chat is not open; what was there is saved in its place. */
function putBack(key, id) {
  const list = laterOf(key), entry = list.find((x) => x.id === id), open = C?.key === key, d = loadDrafts()
  if (!entry) return
  const now = open ? inField() : laterEntry(draftOf(d, key), draftAttachOf(d, key), d[key]?.skill)
  if (!storeLater(key, [...(now ? [now] : []), ...list.filter((x) => x !== entry)])) return
  if (open) fillField(entry); else storeDraft(saveDraft(d, key, entry.text, Date.now(), entry.attach, entry.skill || null))
}

function dropLater(key, id) {
  const list = laterOf(key), entry = list.find((x) => x.id === id)
  if (entry && storeLater(key, list.filter((x) => x !== entry))) ui.toast(t('Removed.'), 'info', 5, () => storeLater(key, [...laterOf(key), entry]))
}

/** All of them in one message, the oldest first; the field keeps what it holds. */
function sendLater() {
  const list = laterOf(C.key).reverse(), all = joinMessages(list)
  if (list.length < 2 || sentOf(C.key)) return
  const unseen = tasksShow() ? [] : all.attach.filter((a) => a.task) // Tasks is off: they are not sent, and not lost
  sendMessage(all.text, { saved: { ids: list.map((x) => x.id), skill: list[0].skill, unseen, attach: all.attach.filter((a) => !unseen.includes(a)).map(restored) } })
}

// A Send all on its way, per chat, kept on the phone: the reply can be late or never come (the connection drops, the app
// is left or closed), so the message's copy in the chat takes the saved ones off the list too. While it is here, the
// list offers no second Send all.
const SENT = 'ab.chat-later-sent'
function loadSent() { try { return JSON.parse(localStorage.getItem(SENT)) || {} } catch { return {} } }
const sentOf = (key) => loadSent()[key]
function setSent(key, mark) {
  const all = loadSent()
  if (mark) all[key] = mark; else delete all[key]
  try { localStorage.setItem(SENT, JSON.stringify(all)) } catch { /* the reply still clears the list */ }
  laterChanged()
}
function takeLater(key, { ids, unseen }) {
  const rest = laterEntry('', unseen)
  if (storeLater(key, [...(rest ? [rest] : []), ...laterOf(key).filter((x) => !ids.includes(x.id))])) setSent(key, null)
}
/** A frame of the open chat: the copy is there, or a fresh page came without it (the host never got it). */
function laterArrived(m) {
  const mark = sentOf(C.key)
  if (!mark) return
  if (!settlePending([{ state: 'sending', text: mark.text, images: [], known: new Set(mark.known) }], C).length) takeLater(C.key, mark)
  else if (m.page || m.whole) setSent(C.key, null)
}
/** The reply to a Send all. The copy may have come first: then a late or lost reply is no failure. */
function laterReply(key, saved, r) {
  if (!laterOf(key).some((x) => saved.ids.includes(x.id))) return { ok: true }
  if (r.ok) takeLater(key, saved); else if (r.error?.code !== 'offline') setSent(key, null)
  return r
}

/** How many, at the right of the activity pill's row, as the tasks are at its left. */
function drawLaterPill(v) {
  const n = laterOf(C.key).length, pill = $('.later-pill', v), html = `${icon('bookmark-simple')}<span>${shortCount(n)}</span>`
  pill.hidden = !n
  v.classList.toggle('has-later', !!n)
  if (pill._html !== html) { pill._html = html; pill.innerHTML = html }
  pill.setAttribute('aria-label', `${t('Saved for later')}, ${n}`)
}

let laterSheet = null
function openLater() {
  laterSheet = ui.openSheet(t('Saved for later'), (box) => { box.insertAdjacentHTML('beforeend', '<div class="later-body"></div>'); fillLater(box) }, fillLater)
}
function fillLater(box) {
  const rows = laterOf(C.key).map((x) => { const n = x.attach.length
    return `<div class="opt later-row"><button class="grow" data-act="chat-later-back" data-id="${esc(x.id)}"><span class="label">${esc(collapseMentions(x.text, chatTitle).text.trim() || x.attach.map((a) => a.name).join(', '))}</span>
      <span class="sub">${esc([inboxAge(t, x.at), n && t(n === 1 ? '%d attachment' : '%d attachments', n)].filter(Boolean).join(' · '))}</span></button>
      <button class="icon-btn" data-act="chat-later-drop" data-id="${esc(x.id)}" aria-label="${esc(t('Remove'))}">${icon('trash')}</button></div>` })
  $('.later-body', box).innerHTML = (ui.group(rows) || ui.note(t('Nothing saved for later.'))) +
    (rows.length > 1 && !groupMember(C.header) && !sentOf(C.key) ? `<div class="acts"><button class="btn primary" data-act="chat-later-send">${icon('paper-plane-right')}${esc(t('Send all as one message'))}</button></div>` : '')
}
function laterChanged() {
  if (!C) return
  keepBottom(drawLaterPill)
  if (laterSheet && ui.currentSheet() === laterSheet) fillLater(laterSheet.box)
}

// MARK: Attachments. `{name, image, state: 'uploading' | 'ready' | 'failed', file | share, path, url}`: `file` picked or
// pasted here, `share` one the Android app holds (share.js). They upload one at a time, and go on when the person leaves
// the chat: what is not on the chat's computer yet waits in `aside` for the chat to open again.

const aside = new Map()
/** Messages sent and not answered when the person left their chat, or refused since: there again when it opens. */
const unsent = new Map()
let pendingN = 0
let uploads = Promise.resolve()

/** One kept with the draft: already on the chat's computer, its thumbnail read from there; or a task. */
const restored = (a) => a.task ? { ...a, state: 'ready' } : ({ name: a.name, image: a.image, state: 'ready', path: a.path, url: a.image ? imageUrl(a.path) : null, restored: true })

/** The person leaves the chat: its attachments still on the way go on without it. */
function setAside() {
  const rest = C.attach.filter((a) => a.state !== 'ready')
  if (rest.length) aside.set(C.key, rest)
  const out = C.pending.filter((p) => !p.ok)
  if (out.length) unsent.set(C.key, out)
  for (const a of C.attach) if (a.state === 'ready' && a.url) URL.revokeObjectURL(a.url)
}

/** The person took it away: an upload under way stops, and the app forgets a shared file. */
function dropped(a) {
  a.gone = true
  a.stop?.abort()
  if (a.url) URL.revokeObjectURL(a.url)
  if (a.share) sharedRemoved(a.share)
}

function pick(files) { attach(C.key, files.map((file) => ({ name: file.name || 'file', file }))) }

/** Attaches `list` to `key`'s chat, open or not, and uploads it. One with a `why` only says so: it was not taken. */
function attach(key, list) {
  const all = list.map((a) => ({ image: false, url: null, path: null, state: a.why ? 'failed' : 'uploading', final: !!a.why, ...a }))
  if (C?.key === key) C.attach.push(...all); else aside.set(key, [...(aside.get(key) || []), ...all])
  for (const a of all) a.why ? ui.toast(a.why, 'danger', 5) : upload(key, a)
  if (C?.key !== key) return
  drawComposer()
  const row = $('#chat .attached')
  row.scrollLeft = row.scrollWidth // the new ones in view
}

/** Sends one attachment to the chat's computer, after those before it. */
function upload(key, a) {
  const show = () => { if (C?.key === key) drawComposer() }
  a.state = 'uploading'
  show()
  uploads = uploads.then(async () => {
    if (a.gone) return
    let late
    try {
      a.file ??= await sharedFile(a.share)
      const kind = imageKind(new Uint8Array(await a.file.slice(0, 12).arrayBuffer()))
      a.image = !!kind
      a.name = imageName(a.name, kind)
      if (kind && !a.url) a.url = URL.createObjectURL(a.file)
      show()
      if (a.file.size > MAX_UPLOAD) { a.final = true; throw new Error(t('%@ is larger than 20 MB.', a.name)) }
      a.stop = new AbortController()
      late = setTimeout(() => a.stop.abort(new DOMException('', 'TimeoutError')), 300_000)
      const r = await fetch(`/chat/upload?key=${encodeURIComponent(key)}&name=${encodeURIComponent(a.name)}`, { method: 'POST', body: a.file, signal: a.stop.signal })
      const why = r.ok ? '' : (await r.text()).trim()
      if (r.status >= 502 && !why) throw new TypeError() // `tailscale serve`, with the engine down
      if (!r.ok) throw new Error(t('Could not upload %@: %@', a.name, why || `HTTP ${r.status}`))
      a.path = (await r.json()).path
      if (a.gone) return
      a.state = 'ready'
      a.file = null
      keepUploaded(key, a)
    } catch (e) {
      if (a.gone) return
      a.state = 'failed'
      // `fetch` itself failed (a TypeError, in the browser's own words): no answer from the computer.
      a.offline = e instanceof TypeError || e.name === 'TimeoutError'
      ui.toast(a.offline ? t('Could not upload %@: %@', a.name, t('Not connected')) : e.message, 'danger', 5)
    } finally { clearTimeout(late) }
    show()
  })
}

/** It is on the chat's computer: from here on the draft keeps it. */
function keepUploaded(key, a) {
  if (C?.key === key) keepDraft(key, $('#chat-text').value, true)
  else {
    const rest = (aside.get(key) || []).filter((x) => x !== a), d = loadDrafts()
    if (rest.length) aside.set(key, rest); else aside.delete(key)
    if (a.url) URL.revokeObjectURL(a.url)
    storeDraft(saveDraft(d, key, draftOf(d, key), Date.now(), [...draftAttachOf(d, key), a]))
  }
  if (a.share) sharedLanded(a.share)
}

// MARK: Tasks on a message (docs/phone.md): each is one of the attachments, `{task, name, text, fresh?}`, and goes after his words as
// its record (lib.js `taskRecord`), written when the message is sent. With Tasks off they stay in the draft, unseen and unsent.

/** What goes with the message: all that is attached, but the tasks while Tasks is off. */
const onMessage = () => C.attach.filter((a) => !a.task || tasksShow())
/** The records of `cards` that go with `words`, or null when they are too much for one message. */
const recordsFor = (words, cards) => fitRecords(words, cards.length, (i, max) => cardRecord(cards[i], { max, n: i, of: cards.length }))
const tooLong = () => ui.toast(t('A message with several tasks has at most %d characters. Shorten it or take a task off.', TASKS_MESSAGE_MAX), 'danger', 6)
const heldBy = (key) => { const open = C?.key === key, d = loadDrafts(); return { open, d, words: open ? expandMentions($('#chat-text').value, C.picks) : draftOf(d, key), attach: open ? C.attach : draftAttachOf(d, key) } }

/** The open chat takes the person's messages (a bot's seat in a group does not). */
export const chatTakes = () => !!C && !groupMember(C.header)
/** The tasks `key`'s message carries, as cards or as text. */
export const tasksOnMessage = (key) => { const { words, attach } = heldBy(key); return new Set([...attach.flatMap((a) => a.task ?? []), ...splitRecords(words).records.map((r) => r.id)]) }

/** Puts a task on `key`'s message, once, after what it holds; nothing is sent. False, and says so, when it does not fit. */
export function addTaskCard(key, card) {
  const { open, d, words, attach } = heldBy(key)
  if (tasksOnMessage(key).has(card.task)) return true
  if (!recordsFor(words, [...attach.filter((a) => a.task), card])) { tooLong(); return false }
  if (!open) { storeDraft(saveDraft(d, key, words, Date.now(), [...attach, card])); return true }
  C.attach.push(restored(card))
  keepDraft(key, $('#chat-text').value, true)
  drawComposer()
  const row = $('#chat .attached')
  row.scrollLeft = row.scrollWidth
  return true
}

/** Takes it off the open chat's message; one that lies there as text is his to edit. */
export function removeTaskCard(key, id) {
  if (C?.key !== key || !C.attach.some((a) => a.task === id)) return
  C.attach = C.attach.filter((a) => a.task !== id)
  keepDraft(key, $('#chat-text').value, true)
  drawComposer()
}

const cardWords = (c) => `<span class="tw"><span class="tt">${esc(c.title)}</span>${c.word ? `<span class="ts ${c.tone}">${esc(c.word)}</span>` : ''}</span>`
/** A task among the attachments: a tap shows what it sends. */
function cardHtml(a, i) {
  const c = taskCard(a)
  return `<span class="att task" data-i="${i}" data-task="${esc(a.task)}"><button class="at-open" data-c="card" data-i="${i}" aria-haspopup="dialog" aria-label="${esc([t('Task'), c.title, c.word].filter(Boolean).join(', '))}">${c.icon}${cardWords(c)}</button><button class="icon-btn" data-c="unattach" data-i="${i}" aria-label="${esc(t('Remove'))}">${icon('x')}</button></span>`
}
/** A task on a sent message; it opens the task's page while the list has it. */
function sentCard(r) {
  const c = taskCard({ task: r.id, name: r.title, state: r.state })
  return c.known ? `<button type="button" class="chip-task" data-act="tk-open" data-task="${esc(r.id)}">${c.icon}${cardWords(c)}${icon('caret-right', 'mark')}</button>` : `<span class="chip-task">${c.icon}${cardWords(c)}</span>`
}
/** What a card sends, word for word. */
function cardSheet(a) {
  const cards = onMessage().filter((x) => x.task), all = recordsFor(expandMentions($('#chat-text').value, C.picks), cards)
  const text = all ? all[cards.indexOf(a)] : cardRecord(a, { max: Infinity }), c = taskCard(a)
  ui.openSheet(c.title, (box) => box.insertAdjacentHTML('beforeend', `<pre class="tk-record">${esc(text)}</pre><div class="acts"><button class="btn" data-act="chat-untask" data-task="${esc(a.task)}">${esc(t('Take off the message'))}</button>${c.known ? `<button class="btn primary" data-act="tk-open" data-task="${esc(a.task)}">${esc(t('Open the task'))}</button>` : ''}</div>`),
    null, t('This goes after your words, for the agent to read.'))
}

/** A message in his words and the tasks it carries; with Tasks off, all of it is words. */
const messageParts = (text) => (tasksShow() ? splitRecords(text) : { text: String(text ?? ''), records: [] })
const ownText = (text) => messageParts(text).text
/** A message on one line: his words, then the tasks' titles. */
const oneLine = (text) => { const p = messageParts(text); return [collapseMentions(p.text, chatTitle).text.trim(), ...p.records.map((r) => taskCard({ task: r.id, name: r.title }).title)].filter(Boolean).join(' · ') }

/** What another app shared goes into `key`'s draft, after what it holds; nothing is sent. `files`: `attach`'s. */
export function addToDraft(key, { text = '', files = [] }) {
  if (text) {
    const open = C?.key === key, d = loadDrafts()
    const { text: next, removed } = sharedText(open ? expandMentions($('#chat-text').value, C.picks) : draftOf(d, key), text)
    if (open) { setText(next); keepDraft(key, $('#chat-text').value, true) } else storeDraft(saveDraft(d, key, next, Date.now(), draftAttachOf(d, key)))
    if (removed) hiddenToast(removed)
  }
  if (files.length) attach(key, files)
}

/** A share comes over the chat on screen: nothing may cover the list, or the composer it lands in. */
export function uncover() { closeEditor(true); closeViewer(true) }

async function loadOlder() {
  if (!C?.hasOlder || !C.oldest || C.loadingOlder) return
  C.loadingOlder = true
  const key = C.key
  const r = await ui.send('chat.older', { key, cursor: C.oldest })
  if (C?.key !== key) return
  C.loadingOlder = false
  if (!r.ok) { C.at = null; return }
  const scroll = $('#chat .chat-scroll')
  const before = scroll.scrollHeight - scroll.scrollTop
  addOlder(C, r.result)
  const looking = C.at
  render('keep')
  if (!looking || C.at) scroll.scrollTop = scroll.scrollHeight - before // else it is at the message it was opened at
}

// MARK: Sheets

function attachSheet() {
  const o = C.options
  const caps = C.header?.caps?.includes('agent-session.attachments.phone.v1')
  ui.openSheet(t('Attach'), (box) => {
    box.insertAdjacentHTML('beforeend', ui.group([
      ui.row(t('Photos'), { icon: 'image', act: 'chat-photos' }),
      ui.row(t('Files'), { icon: 'paperclip', act: 'chat-files' }),
      ui.row(t('Commands and skills'), { icon: 'terminal-window', act: 'chat-commands' }),
    ], { note: caps ? '' : t('This computer\'s Orca takes no attachments from paired devices.') }) +
      (o?.plan != null ? ui.group(ui.row(t('Plan first'), { act: 'chat-plan', on: o.plan, sub: t('The agent proposes a plan and waits for you before it changes anything.') })) : ''))
  })
}

const commandLine = (c) => `/${c.name}${c.hint ? ` ${c.hint}` : ''}`

async function commandsSheet() {
  const key = C.key
  const s = ui.openSheet(t('Commands and skills'), (box) => box.insertAdjacentHTML('beforeend', `<div class="empty">${icon('circle-notch', 'spin')}</div>`), null, t('A tap puts it in the message field.'))
  const r = await ui.send('chat.commands', { key })
  if (C?.key !== key || ui.currentSheet() !== s) return
  const list = withUsageCommand(r.ok ? r.result : [], usageOffered(C), t('Show account and usage for this chat'))
  s.box.querySelector('.empty')?.remove()
  s.box.insertAdjacentHTML('beforeend', list.length ? ui.group(list.map((c) => ui.row(c.displayName || commandLine(c), { act: 'chat-command', data: { name: c.name, kind: c.kind || '' }, sub: [c.kind === 'skill' ? t('Skill') : '', c.displayName && commandLine(c), c.description].filter(Boolean).join(' · ') })))
    : ui.note(r.ok ? t('This chat has no commands.') : r.error?.message || ''))
}

/** `/usage`: the account this chat runs on and its usage windows (Orca mobile's usage sheet, without reset credits). */
async function usageSheet() {
  const key = C.key, name = agentName(C.header?.agent)
  const s = ui.openSheet(t('%@ usage', name), (box) => box.insertAdjacentHTML('beforeend', `<div class="empty">${icon('circle-notch', 'spin')}<span>${esc(t('Loading %@ usage…', name))}</span></div>`), null, C.header?.title)
  const r = await ui.send('chat.usage', { key })
  if (C?.key !== key || ui.currentSheet() !== s) return
  s.box.querySelector('.empty')?.remove()
  const u = r.ok ? r.result : { status: 'failed' }
  const retry = ui.group(ui.row(t('Try again'), { act: 'chat-usage', link: true }))
  if (u.status !== 'ok') {
    const why = u.status === 'unsupported' ? (u.reason === 'codexVersion' ? t('This Codex version doesn’t report usage. Update Codex.')
      : t('Codex usage isn’t available with an API key. Sign in to Codex with a ChatGPT account to view usage.'))
      : r.ok ? t('%@ usage couldn’t be loaded.', name) : r.error?.message || t('Not connected')
    s.box.insertAdjacentHTML('beforeend', ui.note(why) + (u.status === 'failed' ? retry : ''))
    return
  }
  const provider = u.provider || C.header?.agent
  const note = usageNote(u, t)
  s.box.insertAdjacentHTML('beforeend', ui.group(ui.row(usageAccountLabel(u.account, provider, t)), { title: t('Account used by this chat') }) +
    ui.group(usageRows(u.windows, t), { title: t('Usage'), note }) + (!u.windows.length && note ? ui.note(note) : '') + (u.state === 'error' ? retry : ''))
}

const modelRows = (models) => models.map((m) => ui.row(m.label, { act: 'chat-set', data: { k: 'model', v: m.value }, checked: m.value === C.options.model }))

function modelSheet() {
  const o = C.options
  if (!o) return
  ui.openSheet(t('Model and mode'), (box) => {
    const older = (o.models || []).filter((m) => m.older), fold = older.length > 0 && !older.some((m) => m.value === o.model)
    box.insertAdjacentHTML('beforeend', (o.models?.length ? ui.group([...modelRows(o.models.filter((m) => !m.older)),
      ...(fold ? [ui.row(t('More models'), { act: 'chat-more-models', value: older.length })] : modelRows(older))], { title: t('Model'), note: o.answering && t('Answering model: %@', answeringLabel(o)) }) + '<div class="cli"></div>' : '') +
      (o.efforts?.length ? ui.group(o.efforts.map((e) => ui.row(e.label, { act: 'chat-set', data: { k: 'effort', v: e.value }, checked: e.value === o.effort })), { title: t('Reasoning effort') }) : '') +
      (o.ultracode != null ? ui.group(ui.row(t('Ultracode'), { act: 'chat-set', data: { k: 'ultracode', v: String(!o.ultracode) }, on: o.ultracode })) : '') +
      (o.permissionModes?.length ? ui.group(o.permissionModes.map((m) => ui.row(modeLabel(m), { act: 'chat-set', data: { k: 'permissionMode', v: m }, checked: m === o.permissionMode })), { title: t('Permissions') }) : '') +
      (o.plan != null ? ui.group(ui.row(t('Plan first'), { act: 'chat-plan', on: o.plan, sub: t('The agent proposes a plan and waits for you before it changes anything.') })) : ''))
    fillCli($('.cli', box))
  }, null, C.header?.title)
  loadCli()
}

export function othersSheet() {
  const h = C?.header
  if (!h) return
  ui.openSheet(t('Chats in %@', h.workspace), (box) => {
    box.insertAdjacentHTML('beforeend', ui.group((h.others || []).map((o) => ui.row(o.title, { act: 'chat-switch', data: { key: o.key }, disabled: !o.structured, checked: o.key === C.key,
      lead: `<span class="lead c-${o.status}">${icon(STATUS_ICON[o.status] || 'check-circle', o.status === 'working' ? 'spin' : '')}</span>`, sub: o.structured ? '' : t('In a terminal') }))) +
      ui.group(ui.row(t('New chat'), { icon: 'plus', act: 'chat-new', data: { ws: h.workspaceId } })))
  }, null, h.machine)
}

function menuSheet() {
  const h = C.header
  ui.openSheet(h?.title || t('Chat'), (box) => {
    box.insertAdjacentHTML('beforeend', ui.group([
      h ? ui.renameRow(ui.cardOf(C.key)?.rename ?? h.rename, 'chat-rename') : '',
      (h?.mobile || ui.cardOf(C.key)?.mobile) ? ui.row(t('Open in Orca mobile'), { icon: 'arrow-square-out', act: 'chat-orca' }) : '',
      h?.sessionRef ? ui.row(t('Copy Orca session id'), { icon: 'copy', act: 'copy', data: { text: h.sessionRef } }) : '',
      h ? ui.row(t('New chat'), { icon: 'plus', act: 'chat-new', data: { ws: h.workspaceId } }) : '',
    ]))
  }, null, h ? [h.workspace, h.machine].filter(Boolean).join(' · ') : '')
}

/** Puts a title on `key`'s header and its row among the workspace's chats, while that chat is still the open one. */
const retitle = (key) => (title) => {
  if (C?.key !== key || !C.header) return
  C.header.title = title
  const own = C.header.others?.find((o) => o.key === key)
  if (own) own.title = title
  render()
  keepChat()
}

/** A sheet option of the chat's (app.js routes `chat-*` acts here). Returns true when it handled it. */
export async function chatAct(act, d) {
  if (!C) return false
  switch (act) {
    case 'chat-rename': ui.renameSheet({ id: C.key, title: C.header.title }, retitle(C.key)); return true
    case 'chat-photos': ui.closeSheet(); $('#chat-photos').click(); return true
    case 'chat-files': ui.closeSheet(); $('#chat-files').click(); return true
    case 'chat-commands': ui.closeSheet(); commandsSheet(); return true
    case 'chat-usage': ui.closeSheet(); usageSheet(); return true
    case 'chat-command': {
      ui.closeSheet()
      const ta = $('#chat-text')
      ta.value = `/${d.name} ${ta.value.replace(/^\/\S*\s*/, '')}`
      C.skill = d.kind === 'skill' ? d.name : null
      grow(ta); ta.focus(); drawComposer()
      return true
    }
    case 'chat-cli-update': updateCli(); return true
    case 'chat-cli-open': openCliPage(); return true
    case 'chat-plan': ui.closeSheet(); await setOption('interactionMode', C.options?.plan ? 'default' : 'plan'); return true
    case 'chat-more-models': {
      const more = ui.currentSheet()?.box.querySelector('[data-act="chat-more-models"]'), last = more?.previousElementSibling
      if (more) more.outerHTML = modelRows((C.options?.models || []).filter((m) => m.older)).join('')
      last?.nextElementSibling?.focus()
      return true
    }
    case 'chat-set': ui.closeSheet(); await setOption(d.k, d.v); return true
    case 'chat-run': {
      const b = subsSheet?.box.querySelector(`[data-key="${CSS.escape(d.key)}"]`)
      runOpen.set(d.key, b?.getAttribute('aria-expanded') !== 'true')
      redrawSubagentsSheet()
      return true
    }
    case 'chat-orca': ui.closeSheet(); ui.openOrca(C.header?.mobile || ui.cardOf(C.key)?.mobile); return true
    case 'chat-rewind-files': { const s = ui.currentSheet(); C.rewindAsk.on = !C.rewindAsk.on; if (s) fillRewind(s.box, C.rewindAsk); return true }
    case 'chat-rewind-go': ui.closeSheet(); rewind(C.rewindAsk); return true
    case 'chat-unqueue-all': ui.closeSheet(); deleteQueued(C.unqueueAsk); return true
    case 'chat-later-back': ui.closeSheet(); putBack(C.key, d.id); return true
    case 'chat-later-send': ui.closeSheet(); sendLater(); return true
    case 'chat-later-drop': dropLater(C.key, d.id); return true
    case 'chat-untask': ui.closeSheet(); removeTaskCard(C.key, d.task); return true
    case 'chat-file-dl': ui.closeSheet(); await downloadFile(d.path); return true
    case 'chat-img-dl': ui.closeSheet(); await downloadImage(d.url, d.name); return true
    case 'chat-img-copy': ui.closeSheet(); await copyImage(d.url); return true
  }
  return false
}

/** Delete all, at a usage limit: asks first, with how many messages go; only those counted are deleted. */
function deleteAllSheet() {
  const steered = steering(C), ids = C.unqueueAsk = C.queued.filter((q) => !steered.includes(q)).map((q) => q.id)
  ui.openSheet(t('Delete all'), (box) => box.insertAdjacentHTML('beforeend', ui.note(t('%d queued messages', ids.length)) +
    `<div class="acts"><button class="btn" data-act="sheet-cancel">${esc(t('Cancel'))}</button><button class="btn danger" data-act="chat-unqueue-all">${esc(t('Delete all'))}</button></div>`))
}

async function deleteQueued(ids) {
  const chat = C
  for (const id of ids) {
    if (!chat.queued.some((q) => q.id === id)) continue // sent or deleted elsewhere meanwhile
    const r = await ui.send('chat.queue.delete', { key: chat.key, messageId: id })
    if (!r.ok) return ui.toast(r.error?.message || t('Not connected'), 'danger')
    chat.queued = chat.queued.filter((q) => q.id !== id)
    if (C === chat) drawComposer()
  }
}

async function setOption(optionKey, value) {
  const r = await ui.send('chat.setOption', { key: C.key, optionKey, value })
  if (!r.ok && r.error?.code !== 'offline') ui.toast(r.error?.message || t('Not connected'), 'danger')
  loadOptions()
}

// MARK: Taps

/** Puts `text` on the clipboard (null: nothing to copy) and shows it on button `b`: a toast and a check for 1.5 s. */
async function copyText(b, text) {
  try {
    if (text == null) throw new Error('no text')
    await navigator.clipboard.writeText(text)
  } catch { return ui.toast(t("Couldn't copy"), 'danger', 2) }
  ui.toast(t('Copied'), 'success', 2)
  b.innerHTML = icon('check')
  setTimeout(() => { if (b.isConnected) b.innerHTML = icon('copy') }, 1500)
}

/** A message with all its text, fetched when this copy was cut, so half of one is never copied or quoted; null when it can't be. */
async function wholeMessage(id) {
  const chat = C, it = chat.items.get(id)
  if (!it?.truncated) return it?.text ? it : null
  const r = await ui.send('chat.item', { key: chat.key, itemId: id })
  if (!r.ok || r.result.kind !== 'message') return null
  const whole = withoutCards({ ...r.result, truncated: false })
  chat.items.set(id, whole)
  return whole
}

/** The last tap on a prompt: which one, and when. */
let promptTap = { item: null, at: 0 }

async function onClick(e) {
  const b = e.target.closest('[data-c]')
  if (!b || !C || (AIMED.includes(b.dataset.c) && cameUnder(b))) return
  const d = b.dataset
  // An answered prompt shrinks and the next one slides under the finger: the second half of a double tap answers nothing.
  if (b.closest('.prompt')) {
    if (promptTap.item !== d.item && Date.now() - promptTap.at < 500) return
    promptTap = { item: d.item, at: Date.now() }
  }
  switch (d.c) {
    case 'back': return stepBack()
    case 'others': return othersSheet()
    case 'menu': return menuSheet()
    // ↑ under a reply: its start at the top of the view, as Orca's; the transcript stops following the latest.
    case 'reply-top': {
      const s = $('#chat .chat-scroll'), row = b.closest('.row')
      return s.scrollTo({ top: rowScrollTop(s.scrollTop, row.getBoundingClientRect().top, s.getBoundingClientRect().top), behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' })
    }
    case 'jump': { C.pin = null; const s = $('#chat .chat-scroll'); s.scrollTo({ top: s.scrollHeight, behavior: 'smooth' }); return }
    case 'retry': C.error = null; C.ended = false; render(); return open()
    case 'orca': return ui.openOrca(C.header?.mobile || ui.cardOf(C.key)?.mobile)
    case 'steps': case 'agent': case 'files': if (C.open.has(d.row)) C.open.delete(d.row); else C.open.add(d.row); return render('keep')
    case 'tool': if (C.tools.has(d.item)) C.tools.delete(d.item); else C.tools.add(d.item); return render('keep')
    case 'copy-reply': return copyText(b, (await wholeMessage(d.item))?.text)
    case 'quote-reply': {
      const chat = C, it = await wholeMessage(d.item)
      if (C !== chat) return
      return it ? quote(it.text) : ui.toast(t('Not connected'), 'danger')
    }
    case 'copy-block': return copyText(b, d.src)
    case 'wrap-code': {
      try { localStorage.setItem(WRAP_KEY, wrapOn() ? '0' : '1') } catch {}
      applyWrap()
      document.querySelectorAll('[data-c="wrap-code"]').forEach((x) => x.setAttribute('aria-pressed', String(wrapOn())))
      return
    }
    case 'rewind': return rewindSheet(d.item)
    case 'copy-msg': { const it = await wholeMessage(d.item); return copyText(b, it && ownText(it.text)) }
    case 'decline': {
      // With an approval that takes words, they go with the decline; else the decline goes, then the words as a message: into
      // the turn it answers where that doesn't stop its other work and nothing else is asked, else the next one.
      const it = C.items.get(d.item), words = (C.declines.get(d.item) || '').trim()
      if (!words) return
      b.disabled = true
      const r = await ui.send('chat.approve', { key: C.key, itemId: d.item, rev: +d.rev, optionId: d.opt, ...(it?.declineFeedback ? { feedback: words } : {}) })
      if (!r.ok) { b.disabled = false; return ui.toast(r.error?.message || t('Not connected'), 'danger') }
      C.declines.delete(d.item)
      keepTyped()
      const asked = [...C.items.values()].some((x) => x.id !== d.item && (x.kind === 'approval' || x.kind === 'question') && x.resolution === 'pending')
      if (!it?.declineFeedback) sendMessage(words, { steer: C.working && C.options?.steering === 'inject' && !asked })
      return render('keep')
    }
    case 'auto': {
      const on = d.on === 'true'
      C.autoPending = { turn: d.turn, on }
      render('keep')
      const r = await ui.send('chat.autoContinue', { key: C.key, turnItemId: d.turn, resetsAt: +d.reset, on })
      if (!r.ok && r.error?.code !== 'offline') ui.toast(t("Couldn't change auto-continue. Try again."), 'danger')
      // Held until the host's status stream says the change (or a few seconds), so the switch doesn't bounce back.
      if (!r.ok) C.autoPending = null
      else setTimeout(() => { if (C?.autoPending?.turn === d.turn) { C.autoPending = null; render('keep') } }, 5000)
      return render('keep')
    }
    case 'cli': {
      const a = cliAction()
      if (a?.act === 'copy') return copyText(b, a.data.text)
      return a?.act === 'chat-cli-open' ? openCliPage() : updateCli()
    }
    case 'continue': return sendMessage(LIMIT_CONTINUE_TEXT, { continuing: d.turn })
    case 'full': {
      const r = await ui.send('chat.item', { key: C.key, itemId: d.item })
      if (!r.ok) return ui.toast(r.error?.message || t('Not connected'), 'danger')
      if (r.result.kind === 'message') C.items.set(r.result.id, withoutCards({ ...r.result, truncated: false }))
      else C.full.set(d.item, r.result)
      return render('keep')
    }
    case 'file': return openFile(d.path)
    case 'img-again': return again(b)
    case 'img': {
      const off = b.querySelector('.img-off')
      if (off) return off.matches('.again') ? again(off) : null
      // The chat's images in reading order, so a swipe steps to the next one or the one before.
      const all = [...document.querySelectorAll('#chat .rows [data-c="img"]')], at = all.indexOf(b)
      const set = all.map((x) => {
        const f = { kind: 'image', name: x.dataset.path.split(/[\\/]/).pop(), path: x.dataset.path, url: imageUrl(x.dataset.path, x.dataset.copy, x.dataset.of) }
        return { ...f, more: () => imageSheet(f) }
      })
      return openViewer({ ...set[at], set, index: at })
    }
    case 'signin-again': return openSignIn(C.items.get(d.item))
    case 'signin': {
      // Opened first, inside the tap (a browser opens a page only from one); the agent hears "open" only if it did.
      if (!openSignIn(C.items.get(d.item))) return
      b.disabled = true
      const r = await ui.send('chat.approve', { key: C.key, itemId: d.item, rev: +d.rev, optionId: d.opt })
      if (!r.ok) { b.disabled = false; ui.toast(r.error?.message || t('Not connected'), 'danger') }
      return
    }
    case 'approve': {
      b.disabled = true
      const r = await ui.send('chat.approve', { key: C.key, itemId: d.item, rev: +d.rev, optionId: d.opt })
      if (!r.ok) { b.disabled = false; ui.toast(r.error?.message || t('Not connected'), 'danger') }
      return
    }
    case 'choose': {
      const st = C.answers.get(d.item) || new Map()
      const a = st.get(d.q) || { ids: new Set(), other: '' }
      if (d.multi === 'true') { if (a.ids.has(d.opt)) a.ids.delete(d.opt); else a.ids.add(d.opt) } else a.ids = new Set(a.ids.has(d.opt) ? [] : [d.opt])
      st.set(d.q, a); C.answers.set(d.item, st)
      keepTyped()
      return render('keep')
    }
    case 'answer': {
      const st = C.answers.get(d.item) || new Map()
      const answers = [...st].map(([questionId, a]) => ({ questionId, optionIds: [...a.ids], ...(a.other.trim() ? { other: a.other.trim() } : {}) }))
        .filter((a) => a.optionIds.length || a.other)
      b.disabled = true
      const r = await ui.send('chat.answer', { key: C.key, itemId: d.item, rev: +d.rev, answers })
      if (!r.ok) { b.disabled = false; ui.toast(r.error?.message || t('Not connected'), 'danger') }
      return
    }
    case 'stop': {
      b.disabled = true
      const r = await ui.send('chat.cancel', { key: C.key })
      if (!r.ok) { b.disabled = false; ui.toast(r.error?.message || t('Not connected'), 'danger') }
      return
    }
    case 'restore': restorePending(d.id); return render()
    case 'dismiss': C.pending = C.pending.filter((p) => p.id !== d.id); return render()
    case 'sendqueued': {
      b.disabled = true
      const r = await ui.send('chat.queue.send', { key: C.key, messageId: d.id })
      if (!r.ok) { ui.toast(queueRefusal(r.error, t), 'danger'); b.disabled = false }
      // Shown at once as the person's message (dimmed) until the host's copy comes (lib.js steering).
      else { const q = C.queued.find((x) => x.id === d.id); if (q) Object.assign(q, { steers: true, sent: true }); render('bottom') }
      return
    }
    case 'sendall': {
      const steered = steering(C), all = sendAllOffer(C, C.queued.filter((q) => !steered.includes(q)), { caps: C.header?.caps,
        status: chatStatus([...C.items.values()], C.working), busy: C.pending.some((p) => p.state === 'sending'), agent: C.header?.agent })
      const chat = C
      if (!all?.batch || chat.sendingAll) return
      chat.sendingAll = true; drawComposer()
      const r = await ui.send('chat.queue.sendAll', { key: chat.key, ...all.batch })
      chat.sendingAll = false
      if (!r.ok) ui.toast(queueRefusal(r.error, t), 'danger')
      // The host's copy (one message) comes in its next frame; the cards it took leave the list now.
      else chat.queued = chat.queued.filter((q) => !all.batch.messageIds.includes(q.id))
      return C === chat && drawComposer()
    }
    case 'unqueue': {
      if (!armTap(deleteSel(d.id), t('Tap again to delete'), t('Delete'))) return
      const r = await ui.send('chat.queue.delete', { key: C.key, messageId: d.id })
      if (!r.ok) ui.toast(r.error?.message || t('Not connected'), 'danger')
      else { C.queued = C.queued.filter((q) => q.id !== d.id); drawComposer() }
      return
    }
    case 'unqueue-all': return deleteAllSheet()
    case 'unattach': { const [a] = C.attach.splice(+d.i, 1); if (a) dropped(a); keepDraft(C.key, $('#chat-text').value); return drawComposer() }
    case 'card': return cardSheet(C.attach[+d.i])
    case 'reattach': { const a = C.attach[+d.i]; if (a?.state === 'failed') upload(C.key, a); return }
    case 'sugg': return fillSuggestion($('#chat-text'), d.text)
    case 'mention': return pickMention(C.menuRows[+d.i])
    case 'mention-chats': return botChats(C.menuRows[+d.i])
    case 'mention-back': if (C.menu) { C.menu.bot = null; drawMention() } return
    case 'send': return sendMessage()
    case 'go-ahead': return sendMessage(t('Go ahead'))
    case 'quote': return quote()
    case 'copy-all': {
      const text = expandMentions($('#chat-text').value, C.picks) // the tokens, so a paste keeps who is mentioned
      if (text) navigator.clipboard?.writeText(text).then(() => ui.toast(t('Copied'), 'success', 2))
      return
    }
    case 'clear': return clearTap()
    case 'expand': return openEditor()
    case 'collapse': return closeEditor()
    case 'plus': return attachSheet()
    case 'model': return modelSheet()
    case 'subagents': return subagentsSheet()
    case 'chat-tasks': return chatTasksSheet(C.key)
    case 'later': return openLater()
    case 'save-later': return saveLater()
  }
}

/** A swipe right on the suggested reply, or on the empty field under it, takes it, as in Orca mobile (lib.js
 *  `suggestionSwipe`): the chip follows the finger a little, then the suggestion fills the field as a tap on it does. */
function suggestionSwipes(v) {
  let g = null
  const chip = () => $('.sugg-row .sugg', v)
  const paint = (dx) => { const c = chip(); if (!c) return; c.style.transform = dx > 0 ? `translateX(${Math.min(22, dx * 0.45)}px)` : ''; c.style.opacity = dx > 0 ? String(0.7 + Math.min(1, dx / 40) * 0.3) : '' }
  for (const el of [$('.sugg-row', v), $('#chat-text', v)]) {
    el.addEventListener('pointerdown', (e) => {
      g = e.pointerType !== 'mouse' && chip() && !(el.tagName === 'TEXTAREA' && el.value) ? { x: e.clientX, y: e.clientY, t: e.timeStamp, id: e.pointerId } : null
    })
    el.addEventListener('pointermove', (e) => { if (g?.id === e.pointerId) paint(e.clientX - g.x) })
    el.addEventListener('pointerup', (e) => {
      if (g?.id !== e.pointerId) return
      const dx = e.clientX - g.x, take = suggestionSwipe({ dx, dy: e.clientY - g.y, v: dx / Math.max(1, e.timeStamp - g.t), startX: g.x }), text = chip()?.dataset.text
      g = null
      paint(0)
      if (take && text != null) fillSuggestion($('#chat-text'), text)
    })
    el.addEventListener('pointercancel', () => { g = null; paint(0) })
  }
}

/** The chip's text (what the tap showed, not what the board says by now) goes into the field, selected so typing replaces
 *  it. The field is focused first so the keyboard hears the change, and a keyboard that wipes it as it opens (it did on
 *  the phone) is answered once with the same text. */
function fillSuggestion(ta, text) {
  const fill = () => { ta.value = text; grow(ta); ta.select(); drawComposer(); keepDraft(C?.key, text) }
  ta.focus()
  fill()
  const again = () => { if (C && !ta.value && document.activeElement === ta) fill() }
  setTimeout(again, 250)
  window.visualViewport?.addEventListener('resize', () => setTimeout(again, 50), { once: true })
}

function onAnswerInput(e) {
  const dw = e.target.closest('textarea.decline-words')
  if (dw && C) {
    // Typed words turn the card's choices into the decline with them (CSS on `.typed`); the row keeps the field while it is focused.
    C.declines.set(dw.dataset.item, dw.value)
    keepTyped()
    dw.closest('.prompt')?.classList.toggle('typed', !!dw.value.trim())
    dw.style.height = 'auto'; dw.style.height = `${Math.min(dw.scrollHeight, 128)}px`
    return
  }
  const ta = e.target.closest('textarea.other')
  if (!ta || !C) return
  const st = C.answers.get(ta.dataset.item) || new Map()
  const a = st.get(ta.dataset.q) || { ids: new Set(), other: '' }
  a.other = ta.value
  st.set(ta.dataset.q, a); C.answers.set(ta.dataset.item, st)
  keepTyped()
  const btn = ta.closest('.prompt')?.querySelector('[data-c="answer"]')
  if (btn) {
    const it = C.items.get(ta.dataset.item)
    btn.disabled = !(it?.questions || []).every((q) => { const x = st.get(q.id); return x && (x.ids.size || x.other.trim()) })
  }
}

// MARK: Files the agent cites (docs/phone.md, "Files in the chat"). Each message's paths go to the engine once, when
// the message is whole; the ones that exist on the chat's computer become links (a token each, never a path to read).
// Nothing from the files is kept on the phone.

/** The texts the person can see that may cite files: their own messages' attachments, replies, other agents' messages and, in an open steps row, the
 *  agent's intermediate messages. A live reply waits until it is whole. */
function citingTexts(rows) {
  const out = []
  for (const r of rows) {
    if (r.kind === 'reply' && !r.live) out.push(r.item)
    else if (r.kind === 'user') out.push({ id: r.item.id, text: r.item.text, paths: userParts(r.item).attachments.map((a) => a.path) })
    else if (r.kind === 'agent') out.push({ id: r.id, text: agentRow(r.item, r.agent).body })
    else if (r.kind === 'sent') out.push({ id: r.id, text: r.item.text, paths: [...filePaths(r.item.text), ...r.item.sentFiles.map((f) => f.path).filter(Boolean)] })
    else if (r.kind === 'steps' && C.open.has(r.id)) for (const s of r.items) if (s.kind === 'message' && s.text) out.push(s)
  }
  return out
}

async function askFiles(rows) {
  // Only on a live stream: a saved chat read offline keeps its paths as text until it is connected.
  if (!C?.live || !C.header || !ui.connected()) return
  const ask = new Set()
  for (const it of citingTexts(rows)) {
    const mark = `${it.id}:${(it.text || '').length}`
    if (C.asked.has(mark)) continue
    C.asked.add(mark)
    for (const p of it.paths || filePaths(it.text)) if (!C.files.has(p) && !C.missing.has(p)) ask.add(p)
  }
  if (ask.size) await resolveFiles([...ask])
}

/** Asks the engine about `paths`; known ones become links. Returns whether any did. */
async function resolveFiles(paths) {
  const key = C.key
  const found = []
  for (let i = 0; i < paths.length; i += 40) {
    const r = await ui.send('chat.files', { key, paths: paths.slice(i, i + 40) }, { quietly: true })
    if (C?.key !== key || !r.ok) return false
    for (const f of r.result.files || []) {
      if (f.exists && f.token) { C.files.set(f.path, { ...f, at: Date.now() }); C.missing.delete(f.path); found.push(f.path) }
      else C.missing.add(f.path)
    }
  }
  if (found.length) render('keep')
  return found.length > 0
}

/** The file's link info, asked again when its token may have lapsed (the engine keeps one 15 minutes past its use). */
async function fileOf(path) {
  const f = C.files.get(path)
  if (f && Date.now() - f.at < 10 * 60 * 1000) return f
  C.files.delete(path)
  await resolveFiles([path])
  return C.files.get(path) || null
}

const fileUrl = (f, download) => `/chat/file?t=${encodeURIComponent(f.token)}${download ? '&dl=1' : ''}`

async function openFile(path) {
  const f = await fileOf(path)
  if (!f) return ui.toast(t('The file is no longer there.'), 'danger')
  f.at = Date.now()
  // A PDF downloads from this page (a same-origin request) and the phone opens it: a new tab from an installed app opens
  // outside it, where the request isn't the board's own and the engine refuses it.
  if (f.kind === 'pdf' || f.kind === 'other') return downloadFile(path)
  openViewer({ ...f, path, url: fileUrl(f), more: () => fileSheet(path) })
}

async function downloadFile(path) {
  const f = await fileOf(path)
  if (!f) return ui.toast(t('The file is no longer there.'), 'danger')
  saveAs(fileUrl(f, true), f.name || '')
}

function saveAs(href, name) {
  const a = document.createElement('a')
  a.href = href
  a.download = name
  document.body.append(a)
  a.click()
  a.remove()
}

function fileSheet(path) {
  const f = C.files.get(path)
  ui.openSheet(f?.name || path, (box) => {
    box.insertAdjacentHTML('beforeend', ui.group([
      ui.row(t('Download'), { icon: 'download-simple', act: 'chat-file-dl', data: { path } }),
      ...(f?.kind === 'image' ? copyImageRow(fileUrl(f)) : []),
      ui.row(t('Copy path'), { icon: 'copy', act: 'copy', data: { text: path } }),
    ]))
  }, null, f?.size != null ? fileSize(f.size) : '')
}

// MARK: The actions of an image of the transcript

/** The Android app does both itself: its WebView saves no `blob:` and puts no image on the clipboard. One from before it could
 *  has no such calls, and gets no such rows. */
const canSaveImage = () => !shell() || !!shell().saveImage
const canCopyImage = () => shell() ? !!shell().copyImage : !!(window.ClipboardItem && navigator.clipboard?.write)
const copyImageRow = (url) => canCopyImage() ? [ui.row(t('Copy image'), { icon: 'image', act: 'chat-img-copy', data: { url } })] : []

function imageSheet({ name, path, url }) {
  ui.openSheet(name, (box) => box.insertAdjacentHTML('beforeend', ui.group([
    ...(canSaveImage() ? [ui.row(t('Download'), { icon: 'download-simple', act: 'chat-img-dl', data: { url, name } })] : []),
    ...copyImageRow(url),
    ui.row(t('Copy path'), { icon: 'copy', act: 'copy', data: { text: path } }),
  ])))
}

/** The image as the screen shows it: the phone's own copy when there is one, else the computer's. `kind`: what its bytes say. */
async function imageOf(url) {
  const r = await fetch(url)
  if (!r.ok) throw new Error(`HTTP ${r.status}`)
  const blob = await r.blob()
  return { blob, kind: imageKind(new Uint8Array(await blob.slice(0, 12).arrayBuffer())) }
}

/** The same picture as a PNG, the one image type every clipboard takes. */
async function asPng({ blob, kind }) {
  if (kind === 'png') return blob
  const img = new Image(), src = img.src = URL.createObjectURL(blob)
  try {
    await img.decode()
    const c = Object.assign(document.createElement('canvas'), { width: img.naturalWidth, height: img.naturalHeight })
    c.getContext('2d').drawImage(img, 0, 0)
    return await new Promise((done, fail) => c.toBlob((b) => b ? done(b) : fail(new Error('no picture')), 'image/png'))
  } finally { URL.revokeObjectURL(src) }
}

const base64 = (blob) => new Promise((done, fail) => {
  const r = new FileReader()
  r.onload = () => done(r.result.slice(r.result.indexOf(',') + 1))
  r.onerror = () => fail(r.error)
  r.readAsDataURL(blob)
})

async function downloadImage(url, name) {
  try {
    const { blob, kind } = await imageOf(url), file = imageName(name, kind)
    if (shell()) {
      await shell().saveImage({ name: file, type: blob.type, data: await base64(blob) })
      return ui.toast(t('Saved to Downloads'), 'success', 2)
    }
    const href = URL.createObjectURL(blob)
    saveAs(href, file)
    setTimeout(() => URL.revokeObjectURL(href), 60_000)
  } catch { ui.toast(t("Couldn't download"), 'danger', 2) }
}

async function copyImage(url) {
  try {
    const png = imageOf(url).then(asPng)
    if (shell()) await shell().copyImage({ data: await base64(await png) })
    // The promise goes in as it is: Safari takes only a write that starts inside the tap.
    else await navigator.clipboard.write([new ClipboardItem({ 'image/png': png })])
    ui.toast(t('Copied'), 'success', 2)
  } catch { ui.toast(t("Couldn't copy"), 'danger', 2) }
}

/** "512 B", "1.4 MB". */
const fileSize = (n) => n < 1024 ? `${n} B` : n < 1024 * 1024 ? `${(n / 1024).toFixed(n < 10240 ? 1 : 0)} KB` : `${(n / 1048576).toFixed(n < 10485760 ? 1 : 0)} MB`
