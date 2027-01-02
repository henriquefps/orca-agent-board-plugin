import assert from 'node:assert/strict'
import { test } from 'node:test'
import { closeOpen, withoutForming, withoutCards, noticeLabel, groupMember, sendNowInterrupts, splitAttachments, DRAFT_MAX, SUBAGENT_RECENT_MS, backgroundWork, backgroundSummary, workflowRun, runReason, taskKindLabel, taskStateWord, appendQuote, composerOpen, isQuoteLine, quoteMarks, cardIds, chatToSave, chatsToDrop, offlineLabel, restoreChat, showsAll, editorBox, wantsExpand, draftOf, format, machinesLabel, mobileOfWorkspace, orcaUrl, parseHostId, releaseVelocity, sheetOffset, sheetProgress, sheetRelease, saveDraft, settingsOfHash, shortCount, toastAxis, toastOffset, toastRelease, usdNumber, niceCeil, parseUsd, usageOffered, withUsageCommand, isUsageCommand, usageAccountLabel, resetLabel, usageLevel, agentName, viewerSwipe, viewerStep, interactionCommand, listReturn, markdownReturn, stripHidden, hiddenEdit, signInTarget, signInState, rowScrollTop, suggestionSwipe } from './lib.js'

test('format', () => {
  assert.equal(format('%d of %d selected', [2, 5]), '2 of 5 selected')
  assert.equal(format('Zoom %d%%', [110]), 'Zoom 110%')
  assert.equal(format('%2$@ em %1$@', ['a', 'b']), 'b em a')
})

test('parseHostId', () => {
  assert.equal(parseHostId(' host-1765432109876 '), 'host-1765432109876')
  assert.equal(parseHostId('orca://h/host-17654/session/x%3A%3A%2Fp'), 'host-17654')
  assert.equal(parseHostId('orca://h/host-1'), 'host-1')
  assert.equal(parseHostId('host 1'), null)
  assert.equal(parseHostId('javascript:alert(1)'), null)
  assert.equal(parseHostId(''), null)
})

test('orcaUrl', () => {
  const m = { machine: 'Mac Mini', worktreeId: 'repo1::/Users/me/src/web', paneKey: 'structured-agent-session-s1:0b1c2d3e-0000-4000-a000-000000000000' }
  assert.equal(orcaUrl(m, {}), null)
  const u = new URL(orcaUrl(m, { 'Mac Mini': 'host-42' }, 36 ** 3))
  assert.equal(u.protocol, 'orca:')
  assert.equal(u.host, 'h')
  assert.equal(u.pathname, '/host-42/session/repo1%3A%3A%2FUsers%2Fme%2Fsrc%2Fweb')
  assert.equal(u.searchParams.get('paneKey'), m.paneKey)
  assert.equal(u.searchParams.get('paneIntent'), '1000-1')
  assert.equal(u.searchParams.get('standalone'), '1')
  assert.ok(!orcaUrl({ ...m, paneKey: undefined }, { 'Mac Mini': 'host-42' }).includes('paneKey'))
  // A bot's home: the bot link without a host id, the exact chat with one.
  const bot = { ...m, botId: 'c742c370-8ecc-4b2d' }
  assert.equal(orcaUrl(bot, {}), 'orca://bot/c742c370-8ecc-4b2d')
  assert.ok(orcaUrl(bot, { 'Mac Mini': 'host-42' }).startsWith('orca://h/host-42/session/'))
})

test('mobileOfWorkspace', () => {
  assert.deepEqual(mobileOfWorkspace('Winboat|r::C:\\src|x'), { machine: 'Winboat', worktreeId: 'r::C:\\src|x' })
  assert.equal(mobileOfWorkspace('nobar'), null)
})

test('sheetRelease: distance or flick', () => {
  assert.equal(sheetRelease({ offset: 240, velocity: 0.1, height: 400 }), 'dismiss')   // 60%
  assert.equal(sheetRelease({ offset: 60, velocity: 0.1, height: 400 }), 'snap')       // 15%
  assert.equal(sheetRelease({ offset: 60, velocity: 0.9, height: 400 }), 'dismiss')    // fast 15%
  assert.equal(sheetRelease({ offset: 6, velocity: 2, height: 400 }), 'snap')          // a twitch is no flick
  assert.equal(sheetRelease({ offset: -80, velocity: -2, height: 400 }), 'snap')       // never upward
  assert.equal(sheetRelease({ offset: 160, velocity: 0, height: 400 }), 'dismiss')     // exactly 40%
})

test('sheetOffset and sheetProgress', () => {
  assert.equal(sheetOffset(100), 100)
  assert.equal(sheetOffset(-100), -20)
  assert.equal(sheetProgress(200, 400), 0.5)
  assert.equal(sheetProgress(-30, 400), 0)
  assert.equal(sheetProgress(900, 400), 1)
  assert.equal(sheetProgress(10, 0), 0)
})

test('releaseVelocity uses the last 100 ms', () => {
  assert.equal(releaseVelocity([]), 0)
  assert.equal(releaseVelocity([{ p: 0, t: 0 }, { p: 50, t: 50 }, { p: 150, t: 100 }]), 1.5)
  assert.equal(releaseVelocity([{ p: 0, t: 0 }, { p: 200, t: 20 }, { p: 200, t: 400 }]), 0)  // rested before lifting
})

test('machinesLabel and shortCount', () => {
  const c = (n) => `${n} machines`
  assert.equal(machinesLabel(['Local'], c), 'Local')
  assert.equal(machinesLabel(['A', 'B', 'C'], c), '3 machines')
  assert.equal(machinesLabel([], c), '')
  assert.equal(shortCount(9), '9')
  assert.equal(shortCount(1200), '99+')
})

// MARK: The chat

import { addOlder, applyFrame, draftAttachOf, pruneDrafts, draftAttachments, failedSend, fileRef, newPending, pendingItem, restoredText, sentText, settlePending, PENDING_TTL, changedFiles, chatRows, steerItem, steering, chatStatus, duration, markdown, safeHref, splitVisuals } from './lib.js'

test('markdown never lets HTML through', () => {
  const bad = [
    '<script>alert(1)</script>',
    '<img src=x onerror=alert(1)>',
    '[click](javascript:alert(1))',
    '[x](JaVaScRiPt:alert(1))',
    '[x](data:text/html,<script>alert(1)</script>)',
    '<a href="javascript:alert(1)">a</a>',
    '`<b>` **<i onclick=alert(1)>x</i>**',
    '| a | <svg onload=alert(1)> |\n|---|---|\n| <iframe src=x> | ok |',
    '```html\n<script>alert(1)</script>\n```',
    '> <img src=x onerror=alert(1)>',
    '- <style>*{}</style>\n  - [y](vbscript:msgbox)',
    '![x](javascript:alert(1)) https://ok.example/"onmouseover="alert(1)',
  ]
  // Every tag and attribute in the output is one the renderer writes itself; no text becomes markup.
  const TAGS = new Set(['p', 'br', 'strong', 'em', 'del', 'code', 'pre', 'a', 'ul', 'ol', 'li', 'blockquote', 'hr', 'div', 'table', 'thead', 'tbody', 'tr', 'th', 'td'])
  const ATTR = /^(class|data-lang|start|style|target|rel|href)$/
  for (const src of bad) {
    const html = markdown(src)
    for (const [, tag, attrs] of html.matchAll(/<\/?([a-z0-9]+)([^>]*)>/gi)) {
      assert.ok(TAGS.has(tag), `${src} → <${tag}>`)
      for (const [, name, value] of attrs.matchAll(/\s([^\s=]+)="([^"]*)"/g)) {
        assert.match(name, ATTR, `${src} → ${name}`)
        if (name === 'href') assert.match(value, /^(https?:|mailto:)/, src)
        if (name === 'style') assert.match(value, /^text-align:(left|right|center)$/, src)
      }
      assert.doesNotMatch(attrs.replace(/\s[^\s=]+="[^"]*"/g, ''), /\S/, `${src}: stray attribute text`)
    }
    assert.doesNotMatch(html, /<(script|img|iframe|svg|style)/i, src)
  }
  assert.equal(safeHref(' https://example.com/a?b=1 '), 'https://example.com/a?b=1')
  assert.equal(safeHref('javascript:alert(1)'), null)
  assert.equal(safeHref('/relative'), null)
})

test('markdown renders what agents write', () => {
  assert.equal(markdown('Hello **world** and `x<y`'), '<p>Hello <strong>world</strong> and <code>x&lt;y</code></p>')
  assert.equal(markdown('```swift\nlet a = 1 < 2\n```'), '<pre class="code" data-lang="swift"><code>let a = 1 &lt; 2</code></pre>')
  assert.equal(markdown('## Title'), '<p class="h h2">Title</p>')
  // Emphasis opens before a code span or a link and closes after it.
  const signing = '<a href="https://example.com/a" target="_blank" rel="noopener noreferrer">signing keys</a>'
  assert.equal(markdown('**Two more screens live in `demo`, same as the prototype:** the [signing keys](https://example.com/a) and …'),
    `<p><strong>Two more screens live in <code>demo</code>, same as the prototype:</strong> the ${signing} and …</p>`)
  assert.equal(markdown('**See the [signing keys](https://example.com/a) first**, *`a_b` too*'), `<p><strong>See the ${signing} first</strong>, <em><code>a_b</code> too</em></p>`)
  assert.equal(markdown('- one\n- two\n  - nested\n- three'), '<ul><li>one</li><li>two<ul><li>nested</li></ul></li><li>three</li></ul>')
  assert.equal(markdown('3. c\n4. d'), '<ol start="3"><li>c</li><li>d</li></ol>')
  assert.equal(markdown('[docs](https://example.com/a&b)'), '<p><a href="https://example.com/a&amp;b" target="_blank" rel="noopener noreferrer">docs</a></p>')
  assert.equal(markdown('see https://example.com/x.'), '<p>see <a href="https://example.com/x" target="_blank" rel="noopener noreferrer">https://example.com/x</a>.</p>')
  const table = markdown('| File | Lines |\n|---|---:|\n| `a.swift` | +4 |')
  assert.equal(table, '<div class="table"><table><thead><tr><th>File</th><th style="text-align:right">Lines</th></tr></thead><tbody><tr><td><code>a.swift</code></td><td style="text-align:right">+4</td></tr></tbody></table></div>')
  assert.equal(markdown('a\nb'), '<p>a<br>b</p>')
  assert.equal(markdown('> quoted'), '<blockquote><p>quoted</p></blockquote>')
  assert.equal(markdown('snake_case_name and *it*'), '<p>snake_case_name and <em>it</em></p>')
})

test('markdown: a Claude Code insight is a titled quote, not two lines of dashes', () => {
  const open = `\`★ Insight ${'─'.repeat(37)}\``, close = `\`${'─'.repeat(49)}\``
  const box = (html) => `<blockquote class="insight"><p class="h">Insight</p>${html}</blockquote>`
  assert.equal(markdown(`Before\n${open}\n- one\n- two\n${close}\nAfter`), `<p>Before</p>${box('<ul><li>one</li><li>two</li></ul>')}<p>After</p>`)
  // A fence inside may show the closing rule.
  assert.equal(markdown(`${open}\n\`\`\`\n${close}\n\`\`\`\n${close}`), box(`<pre class="code"><code>${close}</code></pre>`))
  // Still being written, it is one from its first line, and the closing rule never flashes; once settled, only a closed one is.
  assert.equal(markdown(`${open}\none\n\`──`, { live: true }), box('<p>one</p>'))
  assert.ok(!markdown(`${open}\none`).includes('insight'))
  assert.ok(!markdown(`\`\`\`\n${open}\none\n${close}\n\`\`\``).includes('insight'))
})

test('splitVisuals', () => {
  assert.deepEqual(splitVisuals('Here:\n::orca-visual{file="chart.html" title="Usage"}\nDone'),
    [{ text: 'Here:' }, { visual: 'chart.html', title: 'Usage' }, { text: 'Done' }])
  assert.deepEqual(splitVisuals('::orca-visual{file="shot-1.PNG"}'), [{ visual: 'shot-1.PNG', title: null }])
  assert.deepEqual(splitVisuals('::orca-visual{file="notes.txt"}'), [{ text: '::orca-visual{file="notes.txt"}' }])
  assert.deepEqual(splitVisuals('::orca-visual{file="../x.html"}'), [{ text: '::orca-visual{file="../x.html"}' }])
  assert.deepEqual(splitVisuals('inline ::orca-visual{file="a.html"} no'), [{ text: 'inline ::orca-visual{file="a.html"} no' }])
})

test('duration', () => {
  assert.equal(duration(45_000), '45s')
  assert.equal(duration(31 * 60_000 + 1000), '31m 1s')
  assert.equal(duration(2 * 3_600_000 + 5 * 60_000), '2h 5m')
})

const it = (id, seq, kind, more = {}) => ({ id, seq, idx: 0, rev: 1, at: seq * 1000, kind, sub: false, ...more })
const demo = [
  it('u1', 1, 'message', { role: 'user', text: 'fix it' }),
  it('T1', 2, 'turn', { state: 'completed', startedAt: 2000, endedAt: 2000 + 61_000 }),
  it('r1', 3, 'message', { role: 'reasoning', text: 'thinking', turn: 'T1' }),
  it('b1', 4, 'tool-call', { name: 'Bash', summary: 'ls', turn: 'T1' }),
  it('a0', 5, 'message', { role: 'assistant', text: 'checking', turn: 'T1' }),
  it('e1', 6, 'tool-call', { name: 'Edit', turn: 'T1', edits: [{ path: 'a.swift', added: 2, removed: 1, patch: '-x\n+y\n+z' }] }),
  it('e2', 7, 'tool-call', { name: 'Write', turn: 'T1', edits: [{ path: 'a.swift', added: 1, removed: 0, patch: '+w' }, { path: 'b.md', added: 3, removed: 0, patch: '+1\n+2\n+3' }] }),
  it('a1', 8, 'message', { role: 'assistant', text: 'Fixed.', turn: 'T1' }),
  it('u2', 9, 'message', { role: 'user', text: 'ship' }),
  it('T2', 10, 'turn', { state: 'running', startedAt: 10_000 }),
  it('p1', 11, 'approval', { resolution: 'pending', turn: 'T2' }),
]

test('chatRows groups each turn', () => {
  const rows = chatRows(demo, 40_000)
  assert.deepEqual(rows.map((r) => r.kind), ['user', 'steps', 'reply', 'files', 'user', 'steps', 'approval'])
  assert.deepEqual(rows[1].items.map((i) => i.id), ['r1', 'b1', 'a0', 'e1', 'e2'])
  assert.equal(rows[1].ms, 61_000)
  assert.equal(rows[2].item.id, 'a1')
  assert.deepEqual(rows[3].files.map((f) => [f.path, f.added, f.removed]), [['a.swift', 3, 1], ['b.md', 3, 0]])
  assert.equal(rows[3].added, 6)
  assert.equal(rows[5].running, true)
  assert.equal(rows[5].ms, 30_000)
  assert.equal(chatStatus(demo, true), 'waiting')
  assert.equal(chatStatus(demo.slice(0, 9), true), 'working')
  assert.equal(chatStatus(demo.slice(0, 9), false), 'done')
  assert.deepEqual(changedFiles([]), [])
})

test('chatRows: a running turn holds its changed files back until it ends', () => {
  const edit = { ...it('e9', 2, 'tool-call', { name: 'Edit', turn: 'T9' }), edits: [{ path: 'a.swift', added: 1, removed: 0, patch: '+x' }] }
  const kinds = (state) => chatRows([it('T9', 1, 'turn', { state, startedAt: 1000 }), edit], 9000).map((r) => r.kind)
  assert.deepEqual(kinds('running'), ['steps'])
  assert.deepEqual(kinds('completed'), ['steps', 'files'])
  assert.deepEqual(kinds('interrupted'), ['steps', 'files'])
})

test('chatRows: a reply or a thought of only line breaks draws nothing', () => {
  const rows = chatRows([...demo.slice(0, 8), it('a2', 8.5, 'message', { role: 'assistant', text: '\n\n', turn: 'T1' }), it('r2', 8.6, 'message', { role: 'reasoning', text: ' ', turn: 'T1' }),
    it('a3', 8.7, 'message', { role: 'assistant', text: '\n' }), it('u3', 8.8, 'message', { role: 'user', text: '', images: ['/tmp/a.png'] })], 40_000)
  assert.deepEqual(rows.map((r) => r.id), ['u1', 'T1:steps', 'a1', 'T1:files', 'u3'])
  assert.equal(rows[1].items.length, 5)
})

test('chatRows: a running turn that only answers says it works under the reply, so its words stay put when it ends', () => {
  const items = [it('u1', 1, 'message', { role: 'user', text: 'why?' }), it('T1', 2, 'turn', { state: 'running', startedAt: 2000 }), it('a1', 3, 'message', { role: 'assistant', text: 'Because', turn: 'T1' })]
  assert.deepEqual(chatRows(items, 9000).map((r) => r.id), ['u1', 'a1', 'T1:steps'])
  assert.deepEqual(chatRows([items[0], { ...items[1], state: 'completed', endedAt: 8000 }, items[2]], 9000).map((r) => r.id), ['u1', 'a1'])
  // A question asked after the words comes after them.
  assert.deepEqual(chatRows([...items, it('q1', 4, 'question', { resolution: 'pending', turn: 'T1' })], 9000).map((r) => r.id), ['u1', 'a1', 'T1:steps', 'q1'])
  // With steps the row is above, where it stays once settled.
  assert.deepEqual(chatRows([...items, it('b1', 2.5, 'tool-call', { name: 'Bash', turn: 'T1' })], 9000).map((r) => r.id), ['u1', 'T1:steps', 'a1'])
})

test('withoutForming: the end of a growing reply that would show raw waits for its words', () => {
  const held = { 'Text\n- ': 'Text', 'Text\n- [ ]': 'Text', 'a\n12.': 'a', 'a\n## ': 'a', 'a\n\n| A | B |': 'a\n', 'a\n| A | B |\n|--': 'a', 'a\n| A | B |\n|': 'a', 'Done.\n\uE200genui\uE202{"disp': 'Done.\n' }
  for (const [text, shown] of Object.entries(held)) assert.equal(withoutForming(text), shown, text)
  for (const text of ['', 'Text', '- one', '- [x] a', '## Title', '| A | B |\n|---|---|', '| A | B |\n|---|---|\n| 1', '| a | is a pipe\n\n', '```\n| A |', '```\n- ', 'a\n---', 'It is 2026.'])
    assert.equal(withoutForming(text), text, text)
})

test('closeOpen: bold, code and links still being written show as they will read, not raw', () => {
  const shown = { 'a\nSome **bold wor': 'a\nSome **bold wor**', 'Some **bold*': 'Some **bold**', 'Some **': 'Some ', 'Run `swift te': 'Run `swift te`', 'Run `': 'Run ',
    '**Run `swift te': '**Run `swift te`**', 'Old ~~price ': 'Old ~~price~~', 'See [the docs](https://exa': 'See the docs', '- **A *b* c': '- **A *b* c**' }
  for (const [text, want] of Object.entries(shown)) assert.equal(closeOpen(text), want, text)
  for (const text of ['', 'Done **a** and `b`.', '2 ** 3', '***', '```js', '```\nlet a = `x', '**open\nnext', 'a[0', '`★ Insight ──', '`★ Insight ─────`\nbody\n`──'])
    assert.equal(closeOpen(text), text, text)
})

test('emoji shortcodes in prose read as emoji; code, times, paths, links and unknown names stay as written', () => {
  assert.equal(markdown('Shipped :rocket::tada: (:white_check_mark: **:x: no**) [:bug: fix](https://a.io)'),
    '<p>Shipped 🚀🎉 (✅ <strong>❌ no</strong>) <a href="https://a.io" target="_blank" rel="noopener noreferrer">🐛 fix</a></p>')
  for (const text of ['at 10:100:30', 'a:key:b', 'src/a.ts:100:3', ':octocat:', ':constructor:', 'https://a.io/:key:/x', 'std::key::new'])
    assert.ok(markdown(text).includes(text), text)
  assert.equal(markdown('`:rocket:`'), '<p><code>:rocket:</code></p>')
})

test('withoutCards: a Codex automation card leaves the reply, one in code and other cards stay', () => {
  const card = (body) => `\uE200genui\uE202${body}\uE201`, auto = card('{"display_automation":{"mode":"create","automation_id":"a-1"}}')
  const shown = (text, more) => applyFrame({}, { page: { items: [it('a', 1, 'message', { role: 'assistant', text, ...more })] } }).items.get('a').text
  assert.equal(shown(`Scheduled.\n\n${auto}\n`), 'Scheduled.')
  assert.equal(shown(`One ${auto} two`), 'One  two')
  assert.equal(shown(`Paused.\n\n${card('{"display_automation":{"mode":"view","id":"a-1"}}')}`), 'Paused.')
  assert.equal(shown(`Done. ${card('{"widget":"DisplayAutomation"}')}`), 'Done.')
  for (const text of [`\`\`\`\n${auto}\n\`\`\``, card('{"weather":{}}'), 'plain ']) assert.equal(shown(text), text)
  assert.equal(shown(auto, { role: 'user' }), auto)
  assert.deepEqual(chatRows([withoutCards(it('a', 1, 'message', { role: 'assistant', text: auto }))]), [])
})

test('a folded notice says what it is, its words behind it', () => {
  const t = (s, ...a) => format(s, a)
  assert.equal(chatRows([it('n', 1, 'status', { text: 'long words', notice: 'deprecation' })])[0].kind, 'notice')
  assert.equal(noticeLabel('configuration', 'Codex', t), 'Codex configuration warning')
  assert.equal(noticeLabel('sessionContinued', 'Claude', t), 'New Claude session')
  assert.equal(noticeLabel('sessionNotRestored', 'Claude', t), "New Claude session · earlier messages weren't carried over")
})

test('chatRows: a message steered into the running turn shows where it came, splitting the turn', () => {
  // As Orca's host writes it: the person's message scoped to the running turn (turnScope.turnItemId).
  const items = [
    it('u1', 1, 'message', { role: 'user', text: 'fix it' }),
    it('T1', 2, 'turn', { state: 'running', startedAt: 2000 }),
    it('b1', 3, 'tool-call', { name: 'Bash', turn: 'T1' }),
    it('a0', 4, 'message', { role: 'assistant', text: 'looking', turn: 'T1' }),
    it('sub', 5, 'message', { role: 'user', text: 'a subagent prompt', turn: 'T1', sub: true }),
    it('orca:send-2', 6, 'message', { role: 'user', text: 'also the changelog', turn: 'T1' }),
    it('b2', 7, 'tool-call', { name: 'Edit', turn: 'T1' }),
  ]
  const rows = chatRows(items, 9000)
  assert.deepEqual(rows.map((r) => [r.kind, r.id]), [['user', 'u1'], ['steps', 'T1:steps'], ['reply', 'a0'], ['user', 'orca:send-2'], ['steps', 'T1:orca:send-2:steps']])
  assert.deepEqual(rows[1].items.map((i) => i.id), ['b1', 'sub'])
  assert.equal(rows[1].running, false)
  assert.equal(rows[1].ms, 4000)
  assert.equal(rows[4].running, true)
  assert.equal(rows[4].ms, 3000)
  // Taken in with nothing after it yet: the turn's work goes on under it.
  const just = chatRows(items.slice(0, 6), 9000)
  assert.deepEqual(just.slice(-2).map((r) => [r.kind, r.running]), [['user', undefined], ['steps', true]])
  // The turn ended: its last part reads as done.
  const done = chatRows([...items.slice(0, 1), { ...items[1], state: 'completed', endedAt: 8000 }, ...items.slice(2)], 9000)
  assert.equal(done.at(-1).running, false)
  assert.equal(done.at(-1).ms, 2000)
})

test('chatRows: the answer to a person\'s message steered into a turn stays out of the steps, whatever came after it', () => {
  const items = (from) => [
    it('u1', 1, 'message', { role: 'user', text: 'fix it' }),
    it('T1', 2, 'turn', { state: 'completed', startedAt: 2000, endedAt: 12000 }),
    it('b1', 3, 'tool-call', { name: 'Bash', turn: 'T1' }),
    it('s1', 4, 'message', { role: 'user', text: 'why that file?', turn: 'T1', ...from }),
    it('a1', 5, 'message', { role: 'assistant', text: 'Because it holds the bug.', turn: 'T1' }),
    it('b2', 6, 'tool-call', { name: 'Edit', turn: 'T1' }),
    it('a2', 7, 'message', { role: 'assistant', text: 'more', turn: 'T1' }),
    it('a3', 8, 'message', { role: 'assistant', text: 'Fixed.', turn: 'T1' }),
  ]
  const after = (rows) => rows.slice(rows.findIndex((r) => r.id === 's1') + 1).map((r) => [r.kind, r.id])
  assert.deepEqual(after(chatRows(items(), 20000)), [['reply', 'a1'], ['steps', 'T1:s1:steps'], ['reply', 'a3']])
  // A thought before the answer does not push it under the steps.
  assert.deepEqual(after(chatRows([...items().map((i) => (i.seq > 4 ? { ...i, seq: i.seq + 1 } : i)), it('th', 5, 'message', { role: 'reasoning', text: 'hm', turn: 'T1' })], 20000)),
    [['reply', 'a1'], ['steps', 'T1:s1:steps'], ['reply', 'a3']])
  // Work before the answer keeps its place above it.
  const late = items(); [late[4].seq, late[5].seq] = [6, 5]
  assert.deepEqual(after(chatRows(late, 20000)), [['steps', 'T1:s1:steps'], ['reply', 'a1'], ['reply', 'a3']])
  // Another agent's mail is not a person's message: its answer folds as before.
  assert.deepEqual(after(chatRows(items({ from: { kind: 'mail', senders: [] } }), 20000)), [['steps', 'T1:s1:steps'], ['reply', 'a3']])
})

test('chatRows: Claude\'s words between its steps show while it works, and fold once the turn has its answer', () => {
  const said = (id, seq) => it(id, seq, 'message', { role: 'reasoning', narration: true, text: id, turn: 'T1' })
  const items = (state) => [it('T1', 1, 'turn', { state, startedAt: 1000, endedAt: state === 'running' ? undefined : 9000 }), said('n1', 2),
    it('b1', 3, 'tool-call', { name: 'Bash', turn: 'T1' }), said('n2', 4), it('r', 5, 'message', { role: 'reasoning', text: 'hm', turn: 'T1' })]
  const brief = (rows) => rows.map((r) => r.kind === 'steps' ? r.items.map((s) => s.id).join() : r.id)
  assert.deepEqual(brief(chatRows(items('running'), 9000)), ['n1,b1,r', 'n2'])
  const answer = it('a', 6, 'message', { role: 'assistant', text: 'Done.', turn: 'T1' })
  assert.deepEqual(brief(chatRows([...items('completed'), answer], 9000)), ['n1,b1,n2,r', 'a'])
  // Words after the answer do not take its place; a turn that ended with no answer keeps its last words in sight.
  assert.deepEqual(brief(chatRows([...items('completed'), answer, said('n3', 7)], 9000)), ['n1,b1,n2,r,n3', 'a'])
  assert.deepEqual(brief(chatRows(items('completed'), 9000)), ['n1,b1,r', 'n2'])
})

test('steering: a queued message Send now steered shows as the person\'s message until the turn takes it in', () => {
  const chat = { working: true, items: new Map(), queued: [{ id: 'q1', text: 'later' }, { id: 'q2', text: 'now', steers: true }] }
  assert.deepEqual(steering(chat).map((q) => q.id), ['q2'])
  assert.deepEqual(steerItem(steering(chat)[0]), { id: 'steer:q2', kind: 'message', role: 'user', text: 'now', pending: 'sending', seq: Number.MAX_SAFE_INTEGER, idx: 0 })
  // The host's mark counts while a turn runs; the tap's own until the host answers.
  assert.deepEqual(steering({ ...chat, working: false }), [])
  assert.deepEqual(steering({ working: false, queued: [{ id: 'q3', text: 'x', steers: true, sent: true }] }).map((q) => q.id), ['q3'])
  // The host's copy came (a frame's queue without it): it is gone from the list, the item stands for it.
  applyFrame(chat, { items: [it('orca:send-3', 20, 'message', { role: 'user', text: 'now', turn: 'T2' })], queued: [{ id: 'q1', text: 'later' }] })
  assert.deepEqual(steering(chat), [])
})

test('chatRows: the images a turn\'s steps showed, once each, in a row under the steps', () => {
  const shot = '/work/a/shot.png', stored = '/s/agent-session-attachments/u/out.png'
  const items = [
    { id: 'u', seq: 1, kind: 'message', role: 'user', text: 'look' },
    { id: 'T', seq: 2, kind: 'turn', state: 'completed', startedAt: 0, endedAt: 9 },
    { id: 'r1', seq: 3, kind: 'tool-call', turn: 'T', name: 'Read', images: [shot] },
    { id: 'r2', seq: 4, kind: 'tool-call', turn: 'T', name: 'mcp__x__shot', images: [stored, shot] },
    { id: 'b', seq: 5, kind: 'tool-call', turn: 'T', name: 'Bash' },
    { id: 'a', seq: 6, kind: 'message', role: 'assistant', turn: 'T', text: 'done' },
  ]
  const rows = chatRows(items, 10)
  assert.deepEqual(rows.map((r) => r.kind), ['user', 'steps', 'images', 'reply'])
  assert.deepEqual(rows[2].images, [shot, stored])
  assert.equal(rows[2].id, 'T:images')
  // The copy its read returned goes with the file, for when it is gone.
  assert.deepEqual(chatRows([{ ...items[2], imageCopy: '/s/agent-session-attachments/u/copy.png' }, ...items.filter((it) => it.id !== 'r1')], 10).find((r) => r.kind === 'images').copies,
    { [shot]: '/s/agent-session-attachments/u/copy.png' })
  assert.ok(!chatRows(items.filter((it) => !it.images), 10).some((r) => r.kind === 'images'))
})

test('applyFrame and addOlder', () => {
  const chat = applyFrame({}, { page: { items: demo.slice(5), hasOlder: true, oldest: { epoch: 'e', sequence: 6 }, queued: [{ id: 'q', text: 'later' }], working: true } })
  assert.equal(chat.items.size, 6)
  applyFrame(chat, { items: [{ ...demo[7], rev: 2, text: 'Fixed!' }], removed: ['e1'], working: false })
  assert.equal(chat.items.get('a1').text, 'Fixed!')
  assert.ok(!chat.items.has('e1'))
  assert.equal(chat.working, false)
  assert.equal(chat.queued.length, 1)
  applyFrame(chat, { queued: [] })
  assert.equal(chat.queued.length, 0)
  addOlder(chat, { items: demo.slice(0, 5), hasOlder: false })
  assert.equal(chat.items.size, 10)
  assert.equal(chat.hasOlder, false)
})

test('applyFrame: a stream opened again keeps the items and merges what it missed', () => {
  const chat = applyFrame({}, { page: { items: demo.slice(5, 8), hasOlder: false } })
  const before = [...chat.items.keys()]
  applyFrame(chat, { reconnecting: true })
  assert.equal(chat.reconnecting, true)
  assert.deepEqual([...chat.items.keys()], before, 'the items stay while it reconnects')
  // The engine sends the gap and the new page as one batch: known items merge by id, new ones follow in order.
  applyFrame(chat, { items: [demo[7], demo[8], demo[9]], working: false })
  assert.equal(chat.reconnecting, false)
  assert.deepEqual([...chat.items.keys()], [...before, demo[8].id, demo[9].id])
  applyFrame(chat, { ended: true })
  assert.equal(chat.ended, true)
  assert.equal(chat.items.size, 5, 'an end keeps the chat on screen')
})

test('toastRelease: up or sideways, by distance or flick; never down', () => {
  assert.equal(toastRelease({ axis: 'y', offset: -50, velocity: -0.1, size: 48 }), 'dismiss')   // past 48 px up
  assert.equal(toastRelease({ axis: 'y', offset: -20, velocity: -0.1, size: 48 }), 'snap')
  assert.equal(toastRelease({ axis: 'y', offset: -20, velocity: -0.9, size: 48 }), 'dismiss')   // a fast flick up
  assert.equal(toastRelease({ axis: 'y', offset: 80, velocity: 2, size: 48 }), 'snap')          // down never dismisses
  assert.equal(toastRelease({ axis: 'x', offset: 150, velocity: 0, size: 320 }), 'dismiss')     // 40% sideways
  assert.equal(toastRelease({ axis: 'x', offset: -150, velocity: 0, size: 320 }), 'dismiss')
  assert.equal(toastRelease({ axis: 'x', offset: 60, velocity: 0.1, size: 320 }), 'snap')
  assert.equal(toastRelease({ axis: 'x', offset: -14, velocity: -1, size: 320 }), 'dismiss')    // a flick left
  assert.equal(toastRelease({ axis: 'y', offset: -6, velocity: -2, size: 48 }), 'snap')         // a twitch is no flick
  assert.equal(toastRelease({ axis: null, offset: -100, velocity: -2, size: 48 }), 'snap')      // a tap
})

test('toastAxis and toastOffset', () => {
  assert.equal(toastAxis({ dx: 3, dy: -4 }), null)
  assert.equal(toastAxis({ dx: 3, dy: -10 }), 'y')
  assert.equal(toastAxis({ dx: -12, dy: 5 }), 'x')
  assert.equal(toastOffset('y', -30), -30)
  assert.equal(toastOffset('y', 30), 6)
  assert.equal(toastOffset('x', 30), 30)
})

test('chat drafts: save, restore, clear', () => {
  let d = saveDraft({}, 'a', 'hello', 1000)
  d = saveDraft(d, 'b', 'other', 2000)
  assert.equal(draftOf(d, 'a', 3000), 'hello')
  assert.equal(draftOf(d, 'c', 3000), '')
  d = saveDraft(d, 'a', '', 3000)
  assert.equal(draftOf(d, 'a', 3000), '')
  assert.deepEqual(Object.keys(d), ['b'])
})

test('chat drafts: older than 30 days expire, and the oldest beyond 50 go', () => {
  const day = 24 * 3600 * 1000
  const d = saveDraft({ old: { text: 'x', at: 0 } }, 'new', 'y', 31 * day)
  assert.deepEqual(Object.keys(d), ['new'])
  assert.equal(draftOf({ old: { text: 'x', at: 0 } }, 'old', 31 * day), '')
  let many = {}
  for (let i = 0; i < 60; i++) many = saveDraft(many, `k${i}`, 't', 1000 + i)
  assert.equal(Object.keys(many).length, DRAFT_MAX)
  assert.equal(draftOf(many, 'k0', 2000), '')
  assert.equal(draftOf(many, 'k59', 2000), 't')
})

test('the expand button shows past 3 lines of text', () => {
  assert.equal(wantsExpand(18 + 21.6 * 3, 21.6, 18), false)   // 3 lines
  assert.equal(wantsExpand(18 + 21.6 * 4, 21.6, 18), true)    // 4 lines
  assert.equal(wantsExpand(18 + 21.6, 21.6, 18), false)
  assert.equal(wantsExpand(500, 0, 18), false)
})

test('the editor box follows the visual viewport', () => {
  assert.deepEqual(editorBox({ offsetTop: 0.4, height: 412.6 }), { top: 0, height: 413 })
  assert.deepEqual(editorBox(null), { top: 0, height: 0 })
})

test('settingsOfHash', () => {
  assert.deepEqual(settingsOfHash('#settings'), { screen: null })
  assert.deepEqual(settingsOfHash('#settings/'), { screen: null })
  assert.deepEqual(settingsOfHash('#settings/text-size'), { screen: 'text-size' })
  assert.equal(settingsOfHash('#chat=x'), null)
  assert.equal(settingsOfHash('#settingsx'), null)
  assert.equal(settingsOfHash(''), null)
})

// MARK: Messages from other agents

import { readFileSync } from 'node:fs'
import { agentMessage, agentRow, firstLine, parseMail, senderName } from './lib.js'

// The mail texts a real host sent a throwaway chat (OrcaLink's fixture): what an older host, without `from`, sends.
const captured = JSON.parse(readFileSync(new URL('../mac/Tests/OrcaLinkTests/Fixtures/chat-agent-mail.json', import.meta.url)))
  .page.items.filter((i) => i.body.from).map((i) => i.body.blocks.map((b) => b.text).join(''))

test('parseMail reads Orca\'s mail header', () => {
  const [done, question] = captured.map(parseMail)
  assert.equal(done.length, 1)
  assert.equal(done[0].type, 'worker_done')
  assert.equal(done[0].from, 'orca_session_id:00000005-0000-4000-8000-000000000005')
  assert.equal(done[0].subject, 'Rejected worker_done: Probe: the stream ends when the phone sleeps')
  assert.match(done[0].body, /^Orca rejected this worker_done/)
  assert.ok(!done[0].body.includes('[Reply:') && !done[0].body.includes('Agent mail.'))
  assert.deepEqual(question, [{ from: 'orca_session_id:00000005-0000-4000-8000-000000000005', type: 'question', subject: 'Which colour for the agent row?', body: 'Blue or olive?' }])
  // Two mails delivered together, a priority, and text that only looks like mail.
  const two = '──── From: A (term_a) [URGENT] (status) ────\nSubject: One\nfirst\n[Reply: x]\n' + '─'.repeat(60) +
    '\n──── From: B (run:r) (handoff) ────\nSubject: Re: Two\n\nsecond\n' + '─'.repeat(60) + '\n\n[Agent mail. …]'
  assert.deepEqual(parseMail(two).map((m) => [m.from, m.type, m.subject, m.body]), [['term_a', 'status', 'One', 'first'], ['run:r', 'handoff', 'Re: Two', 'second']])
  assert.equal(parseMail('From: me\nSubject: hi'), null)
  assert.equal(parseMail('Look: ──── From: A (a) (status) ────'), null)
  assert.equal(parseMail(undefined), null)
})

test('agentMessage tells agents\' messages from the person\'s', () => {
  const from = { kind: 'mail', senders: [{ address: 'orca_session_id:abcdef12-3456', name: 'Tests', agent: 'codex' }], mail: [{ from: 'x', type: 'worker_done', subject: 'Done', body: '**ok**' }] }
  assert.equal(agentMessage({ kind: 'message', role: 'user', text: 'mine' }), null)
  assert.equal(agentMessage({ kind: 'message', role: 'assistant', text: captured[0] }), null)
  assert.equal(agentMessage({ kind: 'message', role: 'user', text: captured[0], from }), from)
  // An older host: the header alone.
  const old = agentMessage({ kind: 'message', role: 'user', text: captured[1] })
  assert.equal(old.kind, 'mail')
  assert.deepEqual(old.senders, [{ address: 'orca_session_id:00000005-0000-4000-8000-000000000005' }])
  // `from` without fields (ranges this build couldn't read): the header fills them in.
  const bare = agentMessage({ kind: 'message', role: 'user', text: captured[1], from: { kind: 'mail', senders: from.senders } })
  assert.equal(bare.mail[0].subject, 'Which colour for the agent row?')
  assert.equal(bare.senders, from.senders)
  // A task is the text itself.
  const task = { kind: 'message', role: 'user', text: '## Fix the crash\n\nDetails', from: { kind: 'task', senders: [{ address: 'dispatch:d1' }] } }
  assert.deepEqual(agentRow(task, agentMessage(task)), { title: 'Fix the crash', type: 'task', who: 'dispatch:d1', more: 0, body: task.text })
  const rows = chatRows([{ id: 'm', seq: 1, kind: 'message', role: 'user', text: captured[0] }, { id: 'u', seq: 2, kind: 'message', role: 'user', text: 'hi' }])
  assert.deepEqual(rows.map((r) => r.kind), ['agent', 'user'])
})

test('agentRow titles, types and senders', () => {
  const it = { kind: 'message', role: 'user', text: captured[0] }
  const m = agentRow(it, agentMessage(it))
  assert.equal(m.title, 'Rejected worker_done: Probe: the stream ends when the phone sleeps')
  assert.equal(m.type, 'worker_done')
  assert.equal(m.who, '00000005')
  const several = { kind: 'mail', senders: [{ address: 'a', name: 'A' }, { address: 'b' }],
    mail: [{ from: 'a', type: 'status', subject: '', body: '# Heading\nrest' }, { from: 'b', type: null, subject: 'Two', body: 'y' }] }
  const s = agentRow({ text: '' }, several)
  assert.deepEqual([s.title, s.type, s.who, s.more], ['Heading', 'status', 'A +1', 1])
  assert.match(s.body, /^A\n\n# Heading/)
  assert.match(s.body, /b\n\*\*Two\*\*\n\ny/)
  // One terminal two workers used in turn: both senders have its address, and the host says which wrote each mail.
  const reused = { kind: 'mail', senders: [{ address: 'term_1', name: 'Cart' }, { address: 'term_1', name: 'Payment' }],
    mail: [{ from: 'term_1', sender: 0, subject: 'One', body: 'x' }, { from: 'term_1', sender: 1, subject: 'Two', body: 'y' }] }
  assert.match(agentRow({ text: '' }, reused).body, /^Cart\n\*\*One\*\*[^]*Payment\n\*\*Two\*\*/)
  const alone = { ...reused, senders: [reused.senders[0]], mail: reused.mail.map((m) => ({ ...m, sender: undefined })) }
  assert.match(agentRow({ text: '' }, alone).body, /^\*\*One\*\*/)
  assert.deepEqual(agentRow({ text: 'Check the build' }, { kind: 'automation', senders: [], name: 'Nightly' }), { title: 'Check the build', type: 'automation', who: 'Nightly', more: 0, body: 'Check the build' })
  assert.equal(agentRow({ text: 'x' }, { kind: 'agent', senders: [{ address: 'qa-gate' }] }).type, null)
  assert.equal(senderName({ address: 'peer:peerconv_1' }), 'peer:peerconv_1')
  assert.equal(firstLine('```\n\n- **bold** item\nmore'), 'bold item')
  assert.equal(firstLine('> [!WARNING]\r\n> The disk is full.'), 'The disk is full.')
})

// MARK: Kept on the phone

test('saved chats: 30 days unopened, a missing card and beyond the 20 most recent are dropped, oldest first', () => {
  const day = 24 * 3600 * 1000, now = 100 * day
  const saved = Array.from({ length: 23 }, (_, i) => ({ key: `c${i}`, openedAt: now - i * 1000 }))
  saved.push({ key: 'old', openedAt: now - 31 * day })
  assert.deepEqual(chatsToDrop(saved, { now }).sort(), ['c20', 'c21', 'c22', 'old'])
  // With the board's cards: c3 is gone, so c20 fits among the 20.
  const cards = new Set(saved.map((s) => s.key).filter((k) => k !== 'c3'))
  assert.deepEqual(chatsToDrop(saved, { now, cards }).sort(), ['c21', 'c22', 'c3', 'old'])
  assert.deepEqual(chatsToDrop([{ key: 'a', openedAt: now - 30 * day }], { now }), [])
})

test('saved chats: the board says a card is gone only when it shows every card', () => {
  const board = { loaded: true, view: 'projects', pills: { status: [{ key: 'needsMe', on: false }], scope: [] },
    items: [{ kind: 'group', children: [{ kind: 'workspace', cards: [{ kind: 'card', id: 'a', children: [{ kind: 'card', id: 'b' }] }] }] }, { kind: 'card', id: 'c' }] }
  const state = { header: { search: '', machines: {} }, board, profiles: {} }
  assert.deepEqual([...cardIds(board)].sort(), ['a', 'b', 'c'])
  assert.equal(showsAll(state), true)
  assert.equal(showsAll({ ...state, header: { search: 'x', machines: {} } }), false)
  assert.equal(showsAll({ ...state, board: { ...board, pills: { status: [{ key: 'needsMe', on: true }], scope: [] } } }), false)
  assert.equal(showsAll({ ...state, board: { ...board, view: 'runs' } }), false)
  assert.equal(showsAll({ ...state, profiles: { active: 'p' } }), false)
  assert.equal(showsAll({ ...state, board: { ...board, loaded: false } }), false)
})

test('saved chats: the newest page as text, restored, then joined by the live items without duplicates', () => {
  const it = (id, seq, extra = {}) => ({ id, rev: 1, seq, idx: 0, kind: 'message', role: 'assistant', text: id, ...extra })
  const chat = { items: new Map() }
  applyFrame(chat, { page: { items: [it('m3', 3), it('m4', 4, { images: ['/p.png'] })], hasOlder: true, oldest: { epoch: 'e', sequence: 3 } } })
  addOlder(chat, { items: [it('m1', 1), it('m2', 2)], hasOlder: false })
  applyFrame(chat, { items: [it('m5', 5), { id: 't', rev: 1, seq: 6, idx: 0, kind: 'tool', output: 'file contents', edits: [{ path: 'a', added: 1, removed: 0, patch: '+secret' }] }] })
  const saved = chatToSave(chat)
  assert.deepEqual(saved.items.map((x) => x.id), ['m3', 'm4', 'm5', 't'], 'the newest page and what came after, not the older pages')
  assert.deepEqual(saved.oldest, { epoch: 'e', sequence: 3 })
  assert.equal(saved.hasOlder, true)
  const tool = saved.items.find((x) => x.id === 't')
  assert.equal(tool.output, undefined, 'no tool output')
  assert.equal(tool.edits[0].patch, '', 'no diffs')
  assert.equal(tool.truncated, true, 'its output can be fetched once connected')
  assert.doesNotMatch(JSON.stringify(saved), /file contents|secret/)

  const back = restoreChat({ items: new Map() }, JSON.parse(JSON.stringify(saved)))
  assert.deepEqual(back.oldest, { epoch: 'e', sequence: 3 })
  // The engine joins its page to what the phone has: a batch with the overlap and the new items.
  applyFrame(back, { items: [it('m4', 4), it('m5', 5, { rev: 2, text: 'm5 edited' }), it('m6', 7), it('m7', 8)] })
  const ids = chatRows([...back.items.values()]).map((r) => r.id)
  assert.deepEqual(ids, ['m3', 'm4', 'm5', 'm6', 'm7'], 'no duplicates, in order')
  assert.equal(back.items.get('m5').text, 'm5 edited')
  assert.deepEqual(back.oldest, { epoch: 'e', sequence: 3 }, 'the saved cursor still pages back')
  // An empty first page keeps everything after it.
  const empty = { items: new Map() }
  applyFrame(empty, { page: { items: [], hasOlder: false } })
  applyFrame(empty, { items: [it('n1', 1)] })
  assert.deepEqual(chatToSave(empty).items.map((x) => x.id), ['n1'])
})

test('offline label: how long ago the saved copy is from', () => {
  const t = (k, ...a) => format(k, a), min = 60000
  assert.equal(offlineLabel(t, 0, 20 * 1000), 'Offline · saved just now')
  assert.equal(offlineLabel(t, 0, 5 * min), 'Offline · saved 5 min ago')
  assert.equal(offlineLabel(t, 0, 125 * min), 'Offline · saved 2 h ago')
  assert.equal(offlineLabel(t, 0, 3 * 1440 * min), 'Offline · saved 3 d ago')
  assert.equal(offlineLabel(t, 10, 0), 'Offline · saved just now', 'a clock behind the save is never negative')
})

// MARK: Files the agent cites

import { codePath, filePaths, viewerPan, viewerZoom } from './lib.js'

test('filePaths finds what an agent cites, and nothing else', () => {
  const msg = [
    'The screenshot is at `/Users/someone/Desktop/review.png` and the DMG in `mac/dist/Orca-Agents-0.12.0-mac.dmg`.',
    'Saved to ~/Downloads/report.pdf. Also C:\\Users\\me\\out.txt and src/app.ts:12:3, then `README.md`; `ls notes/a.txt` is a command.',
    'Not these: https://example.com/a/b.png, [docs](https://example.com/x.md), and/or, e.g. Node.js 0.12.0, a/b, /usr, `ls -la /tmp`,',
    '`$HOME/x.txt`, word/path, `profiles[0]`, http://host/~/a.png.',
    '```', '/tmp/inside/a-fence.txt', '```',
    '- a list: `/tmp/x.log` and **bold ~/b/c.md**',
    '> quoted: ./scripts/run.sh',
    '| table | `cell/in/table.csv` |', '|---|---|',
  ].join('\n')
  assert.deepEqual(filePaths(msg), [
    '/Users/someone/Desktop/review.png', 'mac/dist/Orca-Agents-0.12.0-mac.dmg', '~/Downloads/report.pdf', 'C:\\Users\\me\\out.txt',
    'src/app.ts', 'README.md', '/tmp/x.log', '~/b/c.md', './scripts/run.sh', 'cell/in/table.csv',
  ])
  assert.deepEqual(filePaths('/a/b and /a/b again, `/a/b`'), ['/a/b'])
  assert.equal(codePath('/tmp/out.log:42'), '/tmp/out.log')
  // A range of lines is no part of the path; a date after a name is no range, and a clock in a name is no line.
  assert.deepEqual(filePaths('See `src/a.ts:12-20`, `/tmp/a b/c.ts:3:1-9:2` and src/d.ts:4-8.'), ['src/a.ts', '/tmp/a b/c.ts', 'src/d.ts'])
  assert.match(markdown('at src/d.ts:4-8, then a/app.log:2026-12-29', { files: { get: () => ({ token: 't' }) } }), />src\/d\.ts:4-8<\/button>, then .*>a\/app\.log:2026<\/button>-12-29/)
  assert.equal(codePath('/var/log/2026-12-28T10:30:00-0500'), '/var/log/2026-12-28T10:30:00-0500')
  assert.equal(codePath('/var/log/2026-12-28T10:30:00-0500:7'), '/var/log/2026-12-28T10:30:00-0500')
  assert.equal(codePath('/usr'), null)
  assert.equal(codePath('-n foo.txt'), null)
  assert.equal(codePath('https://x/y.png'), null)
})

test('cited files the engine knows become links; the text stays escaped', () => {
  const files = new Map([['~/Downloads/a_b_c.png', { token: 'tok"1' }], ['/tmp/<x>.txt', { token: 't2' }], ['src/app.ts', { token: 't3' }]])
  const html = markdown('See ~/Downloads/a_b_c.png. And `/tmp/<x>.txt`, *src/app.ts:4* and ~/Downloads/missing.png', { files })
  assert.equal(html, '<p>See <button type="button" class="flink" data-c="file" data-t="tok&quot;1" data-path="~/Downloads/a_b_c.png">~/Downloads/a_b_c.png</button>. ' +
    'And <button type="button" class="flink" data-c="file" data-t="t2" data-path="/tmp/&lt;x&gt;.txt"><code>/tmp/&lt;x&gt;.txt</code></button>, ' +
    '<em><button type="button" class="flink" data-c="file" data-t="t3" data-path="src/app.ts">src/app.ts:4</button></em> and ~/Downloads/missing.png</p>')
  // The marks used for the swap can't be smuggled in by the text.
  assert.equal(markdown('\uE0000\uE001 x', { files }), '<p>0 x</p>')
  // Without `files`, nothing changes.
  assert.equal(markdown('Saved to ~/Downloads/a_b_c.png'), '<p>Saved to ~/Downloads/a_b_c.png</p>')
})

test('the viewer zooms about the finger and never shows past the image', () => {
  const w = 400, h = 300
  const z = viewerZoom({ s: 1, x: 0, y: 0 }, 2, { x: 100, y: 100 }, w, h)
  assert.deepEqual(z, { s: 2, x: -100, y: -100 })
  assert.deepEqual(viewerZoom(z, 20, { x: 0, y: 0 }, w, h).s, 6)
  assert.deepEqual(viewerZoom(z, 0.5, { x: 0, y: 0 }, w, h), { s: 1, x: 0, y: 0 })
  assert.deepEqual(viewerPan(z, 500, -1000, w, h), { s: 2, x: 0, y: -300 })
  assert.deepEqual(viewerPan({ s: 1, x: 0, y: 0 }, 50, 50, w, h), { s: 1, x: 0, y: 0 })
})

test('appendQuote: the selection after the draft as a Markdown quote, then an empty line for the caret', () => {
  assert.deepEqual(appendQuote('', '  hello  '), appendQuote('', 'hello'))
  assert.deepEqual(appendQuote('', 'hello'), { text: '> hello\n\n', caret: 9 })
  assert.deepEqual(appendQuote('Look:', 'a\nb'), { text: 'Look:\n\n> a\n> b\n\n', caret: 16 })
  // Trailing blanks of the draft are dropped, so there is exactly one blank line before the quote.
  assert.equal(appendQuote('Look:\n\n\n  ', 'a').text, 'Look:\n\n> a\n\n')
  assert.equal(appendQuote('Look:\n', 'a').text, 'Look:\n\n> a\n\n')
  // A blank line inside the selection stays in the quote; CRLF and Unicode separators are line breaks too.
  assert.equal(appendQuote('', 'one\n\ntwo').text, '> one\n>\n> two\n\n')
  assert.equal(appendQuote('', 'a\r\nb\u2028c').text, '> a\n> b\n> c\n\n')
  // A second quote goes after the first.
  assert.equal(appendQuote(appendQuote('', 'a').text + 'why?', 'b').text, '> a\n\nwhy?\n\n> b\n\n')
  // Nothing selected (or only spaces): nothing to quote.
  assert.equal(appendQuote('x', '   \n '), null)
  assert.equal(appendQuote('x', undefined), null)
  // A long quote is kept whole.
  const long = 'word '.repeat(2000).trim()
  assert.equal(appendQuote('', long).text, `> ${long}\n\n`)
})

test('isQuoteLine and quoteMarks: the backdrop marks quote lines and keeps every line', () => {
  assert.ok(isQuoteLine('> a') && isQuoteLine('>') && isQuoteLine('   >a') && isQuoteLine('>> nested'))
  assert.ok(!isQuoteLine('a > b') && !isQuoteLine('    > code') && !isQuoteLine('') && !isQuoteLine('\t> a'))
  assert.equal(quoteMarks('no quote here\nat all'), null)
  assert.equal(quoteMarks(''), null)
  assert.equal(quoteMarks('Look:\n\n> a <b>\n\n'), '<div>Look:</div><div><br></div><div class="q">&gt; a &lt;b&gt;</div><div><br></div><div><br></div>')
  // One div per line of the field, including the last empty one the caret sits on.
  assert.equal(quoteMarks('> x\n').split('<div').length - 1, 2)
})

test('composerOpen: collapsed only while empty and unfocused', () => {
  assert.equal(composerOpen({}), false)
  assert.equal(composerOpen({ focused: false, text: '', attachments: 0, quoting: false }), false)
  assert.equal(composerOpen({ focused: true }), true)
  // It stays expanded after the field loses focus while it holds anything.
  assert.equal(composerOpen({ text: 'a' }), true)
  assert.equal(composerOpen({ text: ' ' }), true)
  assert.equal(composerOpen({ attachments: 1 }), true)
  assert.equal(composerOpen({ quoting: true }), true)
})

test('backgroundWork: counting and order', () => {
  const now = 1_000_000_000
  const tasks = [{ id: 'a1', kind: 'agent', title: 'Explore', state: 'working', startedAt: now - 60_000 },
    { id: 'a2', kind: 'workflow', title: 'Review', state: 'blocked' },
    { id: 'c1', kind: 'command', title: 'npm run dev', startedAt: now - 120_000 },
    { id: 'm1', kind: 'monitor', title: 'Watch the logs' },
    { id: 'q1', kind: 'agent', title: 'Ask', state: 'waiting' }]
  const workers = [
    { id: 'd1', kind: 'worker', title: 'Cart', state: 'working', startedAt: now - 600_000, machine: 'Local', key: 'w|c' },
    { id: 'd2', kind: 'worker', title: 'Pay', state: 'waiting', startedAt: now - 60_000 },
    { id: 'd3', kind: 'worker', title: 'Copy', state: 'done', endedAt: now - 5 * 60_000 },
    { id: 'd4', kind: 'worker', title: 'Old', state: 'done', endedAt: now - SUBAGENT_RECENT_MS - 1 },
    { id: 'd5', kind: 'worker', title: 'Broke', state: 'failed', endedAt: now - 60_000 },
    { id: 'k1', kind: 'child', title: 'Child', state: 'done' },
  ]
  const s = backgroundWork(tasks, workers, now)
  assert.equal(s.running, 7, 'every live task, whatever its kind or state, and the running workers')
  assert.deepEqual(s.rows.map((r) => r.title), ['Pay', 'Ask', 'Cart', 'npm run dev', 'Explore', 'Review', 'Watch the logs', 'Broke', 'Copy'])
  const row = (title) => s.rows.find((r) => r.title === title)
  assert.deepEqual([row('Review').kind, row('Review').task, row('Review').taskState, row('Review').state], ['task', 'workflow', 'blocked', 'working'])
  assert.equal(row('Ask').state, 'waiting')
  // A host that sends no state: working, a monitor monitoring (Orca's defaults).
  assert.equal(row('npm run dev').taskState, 'working')
  assert.equal(row('Watch the logs').taskState, 'monitoring')
  assert.equal(row('Cart').id, 'worker:d1')
  assert.equal(backgroundWork([{ id: 'x', kind: 'later-kind' }], [], now).rows[0].task, 'unknown')
  assert.deepEqual(backgroundWork([], [], now), { running: 0, rows: [] })
  assert.equal(backgroundWork(undefined, [{ id: 'x', kind: 'worker', title: 'x', state: 'done', endedAt: now }], now).running, 0)
})

test('backgroundSummary: Orca\'s roster summary', () => {
  const now = 1_000_000_000
  const t = (k, ...a) => format(k, a)
  const sum = (tasks, workers = []) => backgroundSummary(backgroundWork(tasks, workers, now).rows, t, now)
  const task = (kind, f = {}) => ({ id: Math.random().toString(36), kind, title: kind, ...f })
  assert.equal(sum([]), null)
  // Several kinds: one segment each, in Orca's order; workers count as agents.
  assert.deepEqual(sum([task('monitor'), task('command'), task('agent'), task('agent')], [{ id: 'w', kind: 'worker', state: 'working' }]),
    { words: '3 agents · 1 shell · 1 monitor', detail: null, ticks: false })
  // Past three kinds: the total.
  assert.equal(sum([task('agent'), task('command'), task('monitor'), task('workflow'), task('command')]).words, '5 background tasks')
  // One shell command: its time running, which ticks; one monitor: its state.
  assert.deepEqual(sum([task('command', { startedAt: now - 65_000 })]), { words: '1 shell command', detail: '1m 5s', ticks: true })
  assert.deepEqual(sum([task('command')]), { words: '1 shell command', detail: 'working', ticks: false })
  assert.deepEqual(sum([task('monitor')]), { words: '1 monitor', detail: 'monitoring', ticks: false })
  // One kind, several: its states.
  assert.deepEqual(sum([task('command'), task('command', { state: 'waiting' }), task('command')]), { words: '3 shells', detail: '2 working, 1 waiting', ticks: false })
  // All of one kind need you: the state joins the words, and the reason follows.
  assert.deepEqual(sum([task('agent', { state: 'waiting' }), task('agent', { state: 'waiting' })]), { words: '2 agents waiting', detail: 'needs approval', ticks: false })
  assert.deepEqual(sum([task('workflow', { state: 'blocked' })]), { words: '1 workflow blocked', detail: 'failed', ticks: false })
  assert.deepEqual(sum([task('unknown', { state: 'unverifiable' })]), { words: '1 task with status unavailable', detail: null, ticks: false })
  // A worker waiting for its person has no task's reason.
  assert.deepEqual(sum([], [{ id: 'w', kind: 'worker', state: 'waiting' }]), { words: '1 agent waiting', detail: null, ticks: false })
  assert.equal(taskKindLabel('command', t), 'Background command')
  assert.equal(taskKindLabel('monitor', t), 'Background monitor')
  assert.equal(taskKindLabel('nope', t), 'Background task')
  assert.equal(taskStateWord('idle', t), 'stopped')
})

// Orca's shape, through the engine: a workflow of three phases, its second at work with one failure, its third not begun.
const RUN = {
  phases: [{ index: 1, title: 'Read', counts: { total: 3, done: 3, failed: 0, queued: 0 } }, { index: 2, title: 'Review', counts: { total: 6, done: 3, failed: 1, queued: 1 } },
    { index: 3, title: 'Report', counts: { total: 0, done: 0, failed: 0, queued: 0 } }],
  agents: [{ index: 1, label: 'Tone', phase: 2, state: 'done' }, { index: 2, label: 'Labels', phase: 2, state: 'queued' }, { index: 3, label: 'Errors', phase: 2, state: 'running' },
    { index: 4, label: 'Prices', phase: 2, state: 'failed', error: 'Overloaded' }],
}
const phases = (r) => r.phases.map((p) => `${p.title} ${p.done}/${p.total} ${p.state}${p.failed ? ` ${p.failed} failed` : ''}`)

test('workflowRun: where a running workflow is, and how one that ended reads', () => {
  const live = workflowRun({ kind: 'workflow', state: 'working', run: RUN })
  assert.deepEqual([live.state, live.current.position, live.current.count, live.current.title, live.current.done, live.current.total], ['running', 2, 3, 'Review', 3, 6])
  assert.deepEqual(phases(live), ['Read 3/3 done', 'Review 3/6 running 1 failed', 'Report 0/0 queued'])
  assert.deepEqual(live.phases.map((p) => p.opens), [false, true, false], 'where something runs or failed opens by itself')
  assert.deepEqual(live.phases[1].agents.map((a) => a.label), ['Prices', 'Errors', 'Labels', 'Tone'], 'failed first, done last')
  assert.equal(live.phases[1].hidden, 2, 'counted by the host, not listed')
  // It failed: what had started failed with it, the rest never ran.
  const failed = workflowRun({ outcome: 'failed', run: RUN })
  assert.deepEqual(phases(failed), ['Read 3/3 done', 'Review 3/6 failed 2 failed', 'Report 0/0 skipped'])
  assert.deepEqual([failed.current, failed.phases[1].agents.map((a) => a.state)], [null, ['failed', 'failed', 'skipped', 'done']])
  // Stopped by the person: Claude fails what ran, which is no failure.
  const cut = { ...RUN, agents: [{ index: 4, label: 'Prices', phase: 2, state: 'failed', error: 'Stopped because the workflow was stopped.' }] }
  const stopped = workflowRun({ outcome: 'cancelled', run: cut })
  assert.deepEqual([stopped.state, stopped.failed, stopped.phases[1].state, stopped.phases[1].agents[0].state, stopped.phases[1].agents[0].error], ['stopped', 0, 'stopped', 'stopped', null])
  // A script's agents outside every phase are a group of their own.
  const loose = workflowRun({ state: 'working', run: { phases: [], agents: [{ index: 1, label: 'A', state: 'running' }] } })
  assert.deepEqual([loose.phases.length, loose.phases[0].index, loose.total, loose.current], [1, null, 1, null])
  assert.equal(workflowRun({ kind: 'workflow', state: 'working' }), null, 'a host that sends no phases')
  assert.equal(runReason('Dynamic workflow "Review" failed: Error: no pages\n    at run (/tmp/w.js:3:9)\n    at main (/tmp/w.js:9:1)'), 'no pages')
})

test('backgroundSummary: "N done" and its failures, by Orca\'s counting', () => {
  const now = 1_000_000_000, t = (k, ...a) => format(k, a)
  const sum = (tasks, finished, workers = []) => backgroundSummary(backgroundWork(tasks, workers, now, finished).rows, t, now)
  const ended = { id: 'r', kind: 'workflow', title: 'Audit', outcome: 'succeeded', endedAt: now - 9e6, run: { phases: [{ index: 1, title: 'Check', counts: { total: 6, done: 5, failed: 1, queued: 0 } }], agents: [] } }
  const sub = (id) => ({ id, kind: 'agent', title: id, outcome: 'succeeded', endedAt: now - 9e6 })
  assert.deepEqual(sum([], [ended, sub('a'), sub('b')]), { words: '7 done', detail: null, ticks: false, failed: '1 failed' })
  assert.deepEqual(sum([], [{ ...ended, seen: true }]), { words: '5 done', detail: null, ticks: false }, 'the next message clears the failures, not the workflow')
  // Something else runs: finished work waits its turn, unless a failure is news.
  const shell = { id: 's', kind: 'command', title: 'npm test', startedAt: now - 5000 }
  assert.deepEqual(sum([shell], [sub('a')]), { words: '1 shell command', detail: '5s', ticks: true })
  assert.deepEqual(sum([shell], [ended]), { words: '1 shell command · 5 done', detail: null, ticks: false, failed: '1 failed' })
  assert.equal(sum([], [sub('a')], [{ id: 'w', kind: 'worker', state: 'working' }]).words, '1 agent · 1 done')
  // A workflow that runs speaks for the finished ones, and its failures always do.
  assert.deepEqual(sum([{ id: 'w', kind: 'workflow', state: 'working', run: RUN }], [ended, sub('a')]), { words: '1 workflow', detail: 'working', ticks: false, failed: '2 failed' })
  // Ended with nothing done; a stop is no failure.
  const none = { ...ended, run: { phases: [{ index: 1, title: 'Check', counts: { total: 2, done: 0, failed: 0, queued: 1 } }], agents: [] } }
  assert.deepEqual(sum([], [{ ...none, outcome: 'cancelled' }]), { words: '1 workflow', detail: null, ticks: false })
  assert.deepEqual(sum([], [{ ...none, outcome: 'failed' }]), { words: '1 workflow', detail: null, ticks: false, failed: '1 failed' })
  // A finished one stays in the sheet past the workers' 30 minutes; it is no running work.
  const s = backgroundWork([], [], now, [ended])
  assert.deepEqual([s.running, s.rows.length, s.rows[0].ended], [0, 1, true])
})

test('backgroundWork: frames keep the last tasks and workers', () => {
  const c = { items: new Map(), tasks: [], workers: [] }
  applyFrame(c, { page: { items: [] }, tasks: [{ id: 't', title: 'T' }] })
  assert.equal(c.tasks.length, 1)
  applyFrame(c, { workers: [{ id: 'w' }] })
  assert.equal(c.tasks.length, 1)
  assert.equal(c.workers.length, 1)
  applyFrame(c, { items: [], tasks: [], finished: [{ id: 'f' }] })
  assert.deepEqual([c.tasks.length, c.finished.length], [0, 1])
  applyFrame(c, { items: [], tasks: [] })
  assert.equal(c.finished.length, 0, 'a roster without finished work has none')
  applyFrame(c, { reconnecting: true, workers: [] })
  assert.equal(c.workers.length, 1, 'a reconnecting line changes nothing')
})

import { suggestionChip } from './lib.js'

test('suggestionChip: the chat stream\'s suggestion in an empty field of an idle chat, every time the field empties', () => {
  const chat = { items: new Map(), working: false }
  applyFrame(chat, { page: { items: [], working: false }, suggestion: { id: 's1', text: 'Ship it' } })
  assert.equal(suggestionChip(chat, null, ''), 'Ship it')
  assert.equal(suggestionChip(chat, null, 'Ship it'), null, 'applied: the field has text, no chip')
  assert.equal(suggestionChip(chat, null, ''), 'Ship it', 'the field emptied again: the chip is back')
  applyFrame(chat, { items: [] }) // a frame without the field (a host that doesn't send it) keeps it
  assert.equal(suggestionChip(chat, null, ''), 'Ship it')
  applyFrame(chat, { items: [], suggestion: { id: 's2', text: 'Merge it' } })
  assert.equal(suggestionChip(chat, 'from the card', ''), 'Merge it', 'replaced; the stream wins over the card')
  // Working, or blocked on a prompt: none.
  applyFrame(chat, { items: [], working: true, suggestion: { id: 's2', text: 'Merge it' } })
  assert.equal(suggestionChip(chat, null, ''), null)
  applyFrame(chat, { items: [{ id: 'p', kind: 'approval', resolution: 'pending', rev: 1 }], working: false, suggestion: { id: 's2', text: 'Merge it' } })
  assert.equal(suggestionChip(chat, null, ''), null)
  applyFrame(chat, { items: [{ id: 'p', kind: 'approval', resolution: 'allowed', rev: 2 }], suggestion: { id: 's2', text: 'Merge it' } })
  assert.equal(suggestionChip(chat, null, ''), 'Merge it')
  // The host clears it.
  applyFrame(chat, { items: [], suggestion: null })
  assert.equal(suggestionChip(chat, 'from the card', ''), null, 'the stream says none: the card is not asked')
})

test('suggestionChip: the board card is the fallback when the chat stream carries none', () => {
  const chat = { items: new Map(), working: false }
  applyFrame(chat, { page: { items: [], working: false } })
  assert.equal(suggestionChip(chat, 'Ship it', ''), 'Ship it')
  assert.equal(suggestionChip(chat, 'Ship it', 'x'), null)
  assert.equal(suggestionChip(chat, undefined, ''), null)
  chat.working = true
  assert.equal(suggestionChip(chat, 'Ship it', ''), null)
})

test('splitAttachments', () => {
  const dir = String.raw`C:\Users\me\AppData\Roaming\orca\agent-session-attachments\0b1c2d3e-0000-4000-a000-000000000000`
  // Two tokens, a quoted Windows path with spaces and an unquoted one.
  let r = splitAttachments(`Veja se esses dois resolvem @"${dir}\\Some file 2026-12-14 11.43.00.oml" @${dir}\\Other.oml`)
  assert.equal(r.text, 'Veja se esses dois resolvem')
  assert.deepEqual(r.attachments, [{ path: `${dir}\\Some file 2026-12-14 11.43.00.oml`, name: 'Some file 2026-12-14 11.43.00.oml' }, { path: `${dir}\\Other.oml`, name: 'Other.oml' }])
  // POSIX, text before and after, a token mid-line.
  r = splitAttachments('Look at @/home/me/.config/orca/agent-session-attachments/0b1c2d3e-0000-4000-a000-000000000000/a.png please\nthanks')
  assert.equal(r.text, 'Look at please\nthanks')
  assert.equal(r.attachments[0].name, 'a.png')
  assert.equal(splitAttachments("@'/tmp/my notes.md' read it").text, 'read it')
  assert.equal(splitAttachments('@/components/ui/button.tsx is unused').text, '@/components/ui/button.tsx is unused', 'an import path typed is words')
  assert.equal(splitAttachments("@'/tmp/my notes.md' read it").attachments[0].path, '/tmp/my notes.md')
  // Tokens only: no text left, the bubble shows chips alone. A path repeated shows once.
  r = splitAttachments(`@${dir}\\a.txt @${dir}\\a.txt\n@/tmp/b.csv`)
  assert.equal(r.text, '')
  assert.deepEqual(r.attachments.map((a) => a.name), ['a.txt', 'b.csv'])
  // A quoted path with an escaped quote.
  assert.equal(splitAttachments('@"/tmp/say \\"hi\\".txt"').attachments[0].path, '/tmp/say "hi".txt')
  // Pasted text files get the given name.
  assert.equal(splitAttachments('@/tmp/orca-paste-1.txt', 'Texto colado').attachments[0].name, 'Texto colado')
  // Everything else with an @ stays text.
  for (const t of ['ask @nora about it', 'write to me@example.com', 'see @src/app.js', 'import x from "@/lib/a.js"', 'path @/usr/bin and @C:\\Users', 'a @ b', 'fine',
    'code `@/tmp/a.txt` here', '```\n@/tmp/a.txt\n```\nafter', `@/tmp/${'x'.repeat(9000)}.txt`]) {
    const x = splitAttachments(t)
    assert.equal(x.text, t)
    assert.deepEqual(x.attachments, [])
  }
  // Code stays, a real token beside it goes.
  r = splitAttachments('use `@/tmp/a.txt` and @/tmp/b.txt')
  assert.equal(r.text, 'use `@/tmp/a.txt` and')
  assert.deepEqual(r.attachments.map((a) => a.path), ['/tmp/b.txt'])
  assert.deepEqual(splitAttachments(null), { text: '', attachments: [] })
  // The marks Orca wrote for the message's own photos go; other numbers, code and a file's name keep theirs.
  assert.deepEqual(splitAttachments('[Image #1] what is wrong here?', '', 1), { text: 'what is wrong here?', attachments: [] })
  assert.equal(splitAttachments('compare [Image #1] and [Image #2]\n[Image #2]', '', 2).text, 'compare and')
  assert.equal(splitAttachments('see `[Image #1]`, [Image #3] and [Image #0]', '', 2).text, 'see `[Image #1]`, [Image #3] and [Image #0]')
  assert.equal(splitAttachments('[Image #1] typed', '', 0).text, '[Image #1] typed')
  r = splitAttachments('[Image #1] @"/tmp/a [Image #1].txt" read', '', 1)
  assert.deepEqual([r.text, r.attachments.map((a) => a.path)], ['read', ['/tmp/a [Image #1].txt']])
})

test('groupMember: a bot\'s seat in a group chat, by its session id', () => {
  assert.ok(groupMember({ sessionRef: 'orca_session_id:bot-group-member-1' }))
  for (const h of [null, {}, { sessionRef: 'orca_session_id:0b1c' }]) assert.equal(groupMember(h), false)
})

test('pending sends: shown at once, settled by the host\'s copy, failures give the text back', () => {
  const user = (id, text, seq) => ({ id, kind: 'message', role: 'user', text, seq, rev: 1 })
  const chat = { items: new Map([['u1', user('u1', 'hello', 1)]]), queued: [{ id: 'q0', text: 'old' }] }
  const p = newPending('pending:1', chat, { text: 'hello', files: ['/tmp/a b.txt'], images: [] }, 1000)
  assert.equal(sentText('hello', ['/tmp/x.txt', '/tmp/a b.txt']), 'hello\n@/tmp/x.txt @"/tmp/a b.txt"')
  assert.equal(fileRef('/tmp/a "b".txt'), "@'/tmp/a \"b\".txt'")
  const it = pendingItem(p)
  assert.equal(it.role, 'user'); assert.equal(it.pending, 'sending'); assert.ok(it.seq > 1e12)
  // the old identical message and the old queued entry never settle it
  assert.deepEqual(settlePending([p], chat), [p])
  chat.items.set('u2', user('u2', 'hello\n@"/tmp/a b.txt"', 2))
  assert.deepEqual(settlePending([p], chat), [])
  // one copy settles one send
  const a = newPending('pending:2', { items: new Map(), queued: [] }, { text: 'same' }), b = newPending('pending:3', { items: new Map(), queued: [] }, { text: 'same' })
  const c2 = { items: new Map([['n1', user('n1', 'same', 3)]]), queued: [] }
  assert.deepEqual(settlePending([a, b], c2), [b])
  // a queued copy settles it too
  assert.deepEqual(settlePending([a], { items: new Map(), queued: [{ id: 'q1', text: 'same' }] }), [])
  // files only: any newer message; images the host accepted: any newer message
  const f = newPending('pending:4', { items: new Map(), queued: [] }, { text: '', files: ['/x/y.png'] })
  assert.deepEqual(settlePending([f], c2), [])
  const im = newPending('pending:5', { items: new Map(), queued: [] }, { text: 'look', images: ['/i.png'] })
  assert.equal(settlePending([im], c2).length, 1); im.ok = true
  assert.equal(settlePending([im], c2).length, 0)
  // a failed one stays; an accepted one nobody echoes goes after the wait
  const bad = { ...a, state: 'failed' }
  assert.deepEqual(settlePending([bad], { items: new Map(), queued: [] }), [bad])
  const lost = { ...a, ok: true, at: 0 }
  assert.deepEqual(settlePending([lost], { items: new Map(), queued: [] }, PENDING_TTL + 1), [])
  // failure: empty field gets the text back; a new text is kept and the old one offered
  assert.equal(failedSend('  '), 'restore'); assert.equal(failedSend('new'), 'keep')
  assert.equal(restoredText('old', ''), 'old'); assert.equal(restoredText('old', 'new'), 'old\nnew')
})

test('drafts keep the ready attachments\' host references, never bytes', () => {
  const att = [{ name: 'a.png', image: true, state: 'ready', path: '/store/a.png', url: 'blob:x', file: 'BYTES' }, { name: 'b.txt', state: 'uploading', path: null }, { name: 'c.txt', state: 'failed', path: null }]
  assert.deepEqual(draftAttachments(att), [{ path: '/store/a.png', name: 'a.png', image: true }])
  const d = saveDraft({}, 'k', '', 1000, draftAttachments(att))
  assert.deepEqual(d.k, { text: '', at: 1000, attach: [{ path: '/store/a.png', name: 'a.png', image: true }] })
  assert.ok(!JSON.stringify(d).includes('BYTES') && !JSON.stringify(d).includes('blob:'))
  assert.equal(draftOf(d, 'k', 2000), '')
  assert.deepEqual(draftAttachOf(d, 'k', 2000), d.k.attach)
  assert.deepEqual(Object.keys(pruneDrafts(d, 2000)), ['k'])
  // text only keeps the old shape; nothing at all removes the entry; old drafts and entries without a path expire or drop
  assert.deepEqual(saveDraft({}, 'k', 'hi', 5).k, { text: 'hi', at: 5 })
  assert.deepEqual(saveDraft(d, 'k', '', 3000, []), {})
  assert.deepEqual(saveDraft({}, 'k', '', 1, [{ name: 'x' }]), {})
  assert.deepEqual(draftAttachOf(d, 'k', 1000 + 31 * 24 * 3600 * 1000), [])
  assert.deepEqual(draftAttachOf({ k: { text: '', at: 1, attach: 'bad' } }, 'k', 2), [])
})

test('sendNowInterrupts: only while working, when the agent queues or the message is for another agent', () => {
  assert.equal(sendNowInterrupts({}, false, { steering: 'queue' }, 'claude'), false)
  assert.equal(sendNowInterrupts({}, true, { steering: 'queue' }, 'claude'), true)
  assert.equal(sendNowInterrupts({}, true, { steering: 'inject' }, 'claude'), false)
  assert.equal(sendNowInterrupts({}, true, null, 'claude'), false)
  assert.equal(sendNowInterrupts({ targetAgent: 'codex' }, true, null, 'claude'), true)
  assert.equal(sendNowInterrupts({ targetAgent: 'claude' }, true, null, 'claude'), false)
  assert.equal(sendNowInterrupts({ targetAgent: 'codex' }, true, null, undefined), false)
})

import { applyInbox, effortLabel, inboxAge, inboxCardShown, inboxShownState, inboxView, offersGoAhead, plainText, rowBrief, waitsOnYou } from './lib.js'

test('plainText: markdown as a row\'s plain lines', () => {
  assert.equal(plainText('> [!NOTE]\n> Read this'), 'Read this')
  assert.equal(plainText('## Done\n\nI **fixed** the `cart_total` and *the* [docs](https://x.y).\n\n- one\n- two\n\n> quoted'),
    'Done\nI fixed the cart_total and the docs.\none\ntwo\nquoted')
  assert.equal(plainText('| File | Lines |\n|---|---|\n| `a.swift` | +4 |'), 'File · Lines\na.swift · +4')
  assert.equal(plainText('```swift\nlet a = 1\n```\n---\nmy_file_name stays'), 'let a = 1\nmy_file_name stays')
  assert.equal(plainText('<script>x</script>'), '<script>x</script>') // text: the row escapes it when it draws
  assert.equal(plainText(null), '')
})

test('the inbox: rows, chips, groups and the badge', () => {
  const row = (key, at, turn, extra = {}) => ({ key, turn: { at, state: 'finished', waiting: false, ...turn }, ...extra })
  const rows = applyInbox(new Map(), { full: true, rows: [
    row('q', 5, { state: 'question', waiting: true }),
    row('b', 9, { state: 'blocked', waiting: true }),
    row('qa', 7, { state: 'question', waiting: true, answeredAt: 8 }),
    row('da', 6, { state: 'decision', waiting: true, answeredAt: 8 }),
    row('f', 3, {}),
    // Stored before one state decided the group: finished is never Waiting on you.
    row('fw', 2, { waiting: true }),
    row('x', 10, { state: 'blocked', waiting: true }, { archived: true }),
  ] })
  let v = inboxView(rows.values())
  assert.deepEqual(v.groups.map((g) => [g.key, g.rows.map((r) => r.key)]), [['waiting', ['b', 'q']], ['fyi', ['qa', 'da', 'f', 'fw']]])
  assert.deepEqual(v.chips.map((c) => `${c.key}:${c.count}`), ['waiting:2', 'unanswered:4', 'finished:2', 'archived:1'])
  assert.equal(v.waiting, 2)
  v = inboxView(rows.values(), 'archived')
  assert.deepEqual(v.groups, [{ key: 'archived', rows: [rows.get('x')] }])
  // Decisions count only unanswered rows: the answered one ('da') is no decision to make, so the chip is hidden.
  // A chip with no rows is hidden and picks nothing.
  assert.equal(inboxView(rows.values(), 'decision').chip, null)
  // Updates: a row answered leaves Waiting on you; a removed row goes.
  applyInbox(rows, { rows: [row('b', 9, { state: 'blocked', waiting: true, answeredAt: 11 })], removed: ['q'] })
  assert.equal(waitsOnYou(rows.get('b')), false)
  assert.equal(inboxView(rows.values()).waiting, 0)
  assert.equal(rows.has('q'), false)
})

test('the inbox with a plan: Now (unranked first), Later, No pending ask', () => {
  const row = (key, at, turn, extra = {}) => ({ key, turn: { at, state: 'question', waiting: true, ...turn }, ...extra })
  const rows = applyInbox(new Map(), { full: true, rows: [
    row('a', 5), row('b', 6), row('c', 7), row('d', 8), // d is new since the plan
    row('stale', 2),
    row('ans', 9, { answeredAt: 10 }), row('done', 4, { state: 'finished', waiting: false }),
    row('arch', 11, {}, { archived: true }),
  ] })
  const plan = { at: 1, model: 'claude-haiku-5-5', order: [
    { row: 'b', group: 'now', reason: 'Quick, unblocks it.' }, { row: 'a', group: 'now', reason: 'Matters.' },
    { row: 'c', group: 'later', reason: 'Can wait.' }, { row: 'stale', group: 'clear', reason: 'Stale.' },
    { row: 'ans', group: 'now', reason: 'Answered since: out.' }, { row: 'arch', group: 'now', reason: 'Archived: out.' }, { row: 'gone', group: 'now', reason: 'x' },
  ] }
  const v = inboxView(rows.values(), null, plan)
  assert.deepEqual(v.groups.map((g) => [g.key, g.rows.map((r) => r.key), !!g.collapsed]),
    [['now', ['d', 'b', 'a'], false], ['later', ['c'], false], ['clear', ['stale', 'ans', 'done'], true]])
  assert.equal(v.reasons.get('b'), 'Quick, unblocks it.')
  assert.equal(v.reasons.has('d'), false) // unranked: no reason until the next plan
  assert.equal(v.reasons.has('ans'), false)
  assert.equal(v.waiting, 5)
  // A chip still shows its rows alone; without a plan, v3's two groups.
  assert.deepEqual(inboxView(rows.values(), 'archived', plan).groups.map((g) => g.key), ['archived'])
  assert.deepEqual(inboxView(rows.values()).groups.map((g) => g.key), ['waiting', 'fyi'])
  // An empty plan: every waiting row is unranked, at the top of Now.
  assert.deepEqual(inboxView(rows.values(), null, { order: [] }).groups.map((g) => [g.key, g.rows.length]), [['now', 5], ['clear', 2]])
})

test('a row\'s brief and its effort chip', () => {
  const t = (s, n) => s.replace('%d', n)
  const brief = { about: 'A', status: 'S', ask: 'Pick one.', effort: 'outside', minutes: 5 }
  assert.equal(rowBrief({ brief, turn: { at: 1 } }), brief)
  assert.equal(rowBrief({ brief, turn: { at: 1, answeredAt: 2 } }), null) // answered: the message, dimmed
  assert.equal(rowBrief({ turn: { at: 1 } }), null)
  assert.equal(effortLabel(t, brief), 'Outside the chat · 5 min')
  assert.equal(effortLabel(t, { effort: 'quick', minutes: 1 }), 'Quick · 1 min')
  assert.equal(effortLabel(t, { effort: 'decide', minutes: 0 }), 'Decide')
  assert.equal(effortLabel(t, { effort: 'none', minutes: 0 }), '')
  assert.equal(effortLabel(t, null), '')
})

test('an answered row drops the old state, its Go ahead and its card in the chat', () => {
  const open = { state: 'question', waiting: true, goAhead: true }
  const r = { chat: true, working: false, turn: open }
  assert.equal(inboxShownState(open), 'question')
  assert.equal(offersGoAhead(r), true)
  assert.equal(offersGoAhead({ ...r, chat: false }), false)
  assert.equal(offersGoAhead({ ...r, turn: { ...open, goAhead: false } }), false)
  assert.equal(offersGoAhead({ ...r, turn: { ...open, state: 'finished' } }), false)
  assert.equal(inboxCardShown(r), true)
  assert.equal(inboxCardShown({ ...r, turn: { ...open, state: 'finished' } }), true) // finished: the card says so
  assert.equal(inboxCardShown(r, true), false) // the chat works again
  assert.equal(inboxCardShown({ ...r, working: true }), false)
  assert.equal(inboxCardShown(null), false)
  const done = { ...open, answeredAt: 5 }
  assert.equal(inboxShownState(done), 'answered')
  assert.equal(inboxShownState(done, true), 'working')
  assert.equal(offersGoAhead({ ...r, turn: done }), false)
  assert.equal(inboxCardShown({ ...r, turn: done }), false)
  assert.equal(done.state, 'question') // the data keeps it
})

test('inboxAge', () => {
  const t = (k, n) => k.replace('%d', n)
  assert.equal(inboxAge(t, 0, 30_000), 'now')
  assert.equal(inboxAge(t, 0, 5 * 60_000), '5m')
  assert.equal(inboxAge(t, 0, 3 * 3600_000), '3h')
  assert.equal(inboxAge(t, 0, 2 * 86400_000), '2d')
})

test('AI costs: small amounts keep their digits, the chart top and the limit field', () => {
  assert.equal(usdNumber(0.0123), '0.0123')
  assert.equal(usdNumber(0.00026), '0.00026')
  assert.equal(usdNumber(0.5), '0.50')
  assert.equal(usdNumber(0.08), '0.08')
  assert.equal(usdNumber(12.345), '12.35')
  assert.equal(usdNumber(0), '0.00')
  assert.equal(usdNumber(0.0123, 'pt-BR'), '0,0123')
  assert.equal(niceCeil(0.0031), 0.005)
  assert.equal(niceCeil(0.002), 0.002)
  assert.equal(niceCeil(7), 10)
  assert.equal(niceCeil(0), 0)
  assert.equal(parseUsd(' 1,50 '), 1.5)
  assert.equal(parseUsd('US$ 2'), 2)
  assert.equal(parseUsd(''), null)
  assert.ok(Number.isNaN(parseUsd('abc')) && Number.isNaN(parseUsd('-1')))
})

test('/usage: offered where the host serves it and the chat reports it, as in Orca mobile', () => {
  const caps = ['agent-session.account-usage.phone.v1']
  assert.equal(usageOffered({ header: { caps }, options: { accountUsage: true } }), true)
  assert.equal(usageOffered({ header: { caps }, options: { accountUsage: false } }), false, 'the chat does not report usage')
  assert.equal(usageOffered({ header: { caps: [] }, options: { accountUsage: true } }), false, 'an older host refuses the call from a phone')
  assert.equal(usageOffered({ header: { caps }, options: null }), false, 'options not read yet')
  const cmds = [{ name: 'compact' }, { name: 'usage', description: 'the agent’s own' }]
  assert.deepEqual(withUsageCommand(cmds, true, 'Show usage').map((c) => [c.name, c.description]), [['usage', 'Show usage'], ['compact', undefined]])
  assert.equal(withUsageCommand(cmds, false, 'Show usage'), cmds)
  assert.equal(isUsageCommand(' /usage ', true), true)
  assert.equal(isUsageCommand('/Usage', true), true)
  assert.equal(isUsageCommand('/usage of the API', true), false, 'with text after it, it goes to the agent')
  assert.equal(isUsageCommand('/usage', false), false)
})

test('/usage: the account label', () => {
  const t = (k, ...a) => format(k, a)
  assert.equal(usageAccountLabel({ kind: 'managed', email: 'a@x.dev', displayName: 'Work' }, 'claude', t), 'Work (a@x.dev)')
  assert.equal(usageAccountLabel({ kind: 'managed', email: 'a@x.dev' }, 'claude', t), 'a@x.dev')
  assert.equal(usageAccountLabel({ kind: 'managed', email: '' }, 'claude', t), 'Claude account')
  assert.equal(usageAccountLabel({ kind: 'managed' }, 'antigravity', t), 'Saved Google account')
  assert.equal(usageAccountLabel({ kind: 'system', email: 'a@x.dev' }, 'claude', t), 'System default · a@x.dev')
  assert.equal(usageAccountLabel({ kind: 'system' }, 'claude', t), 'System default')
  assert.equal(usageAccountLabel({ kind: 'shared' }, 'codex', t), 'Current shared account')
  assert.equal(usageAccountLabel({ kind: 'billing', method: 'apiKey' }, 'claude', t), 'API key or custom endpoint')
  assert.equal(usageAccountLabel({ kind: 'billing', method: 'oauth-business', email: 'a@x.dev' }, 'antigravity', t), 'Gemini Enterprise · a@x.dev')
  assert.equal(usageAccountLabel({ kind: 'unknown', reason: 'signedOut' }, 'claude', t), 'Not signed in')
  assert.equal(usageAccountLabel({ kind: 'unknown' }, 'claude', t), 'Account unavailable')
  assert.equal(agentName('codex'), 'Codex')
  assert.equal(agentName('custom-my-cli'), 'My CLI', 'an agent added on the computer')
})

test('/usage: reset times and meters', () => {
  const t = (k, ...a) => format(k, a), min = 60000, now = 1e12
  assert.equal(resetLabel(now + 47 * min + 30000, t, now), 'Resets in 47m')
  assert.equal(resetLabel(now + 234 * min, t, now), 'Resets in 3h 54m')
  assert.equal(resetLabel(now + 120 * min, t, now), 'Resets in 2h')
  assert.equal(resetLabel(now + (6 * 1440 + 7 * 60 + 5) * min, t, now), 'Resets in 6d 7h')
  assert.equal(resetLabel(now + 2 * 1440 * min, t, now), 'Resets in 2d')
  assert.equal(resetLabel(now - 1, t, now), 'Resets now')
  assert.equal(resetLabel(null, t, now), null)
  assert.deepEqual(usageLevel(41.6), { pct: 42, band: 'ok' })
  assert.deepEqual(usageLevel(60), { pct: 60, band: 'high' })
  assert.deepEqual(usageLevel(79.4), { pct: 79, band: 'high' })
  assert.deepEqual(usageLevel(80), { pct: 80, band: 'full' })
  assert.deepEqual(usageLevel(130), { pct: 100, band: 'full' })
  assert.deepEqual(usageLevel(-3), { pct: 0, band: 'ok' })
})

test('markdown: copy buttons under quotes and code blocks', () => {
  const copy = { label: 'Copy', icon: '<svg></svg>' }
  const src = 'Hi\n\n> Hello\n> 1. one\n> 2. two\n>\n> > nested\n\n```js\na < b\n```\n\n> ```\n> in quote\n> ```'
  const n = (h) => (h.match(/data-c="copy-block"/g) || []).length
  assert.equal(markdown(src), markdown(src, {}))
  assert.equal(n(markdown(src)), 0)
  assert.equal(n(markdown(src, { copy })), 4) // the first quote, the js block, the second quote and its code block (not the nested quote)
  assert.equal(n(markdown('> a\n> > b', { copy })), 1)
  const h = markdown('> a\n> 1. one\n> 2. two', { copy })
  assert.match(h, /data-src="a\n1\. one\n2\. two"/)
  assert.ok(!/data-src="[^"]*&gt;/.test(h))
  assert.match(markdown('```\na < b\n```', { copy }), /data-src="a &lt; b"/)
})

test('markdown: the Wrap toggle sits beside a code block\'s Copy button, not a quote\'s', () => {
  const copy = { label: 'Copy', icon: '<svg></svg>', wrapLabel: 'Wrap lines', wrapIcon: '<svg></svg>' }
  const w = (h) => (h.match(/data-c="wrap-code"/g) || []).length
  const code = markdown('```\nx\n```', { copy })
  assert.equal(w(code), 1)
  assert.match(code, /data-c="wrap-code" aria-label="Wrap lines" aria-pressed="false"/)
  assert.match(markdown('```\nx\n```', { copy: { ...copy, wrapOn: true } }), /aria-pressed="true"/)
  assert.equal(w(markdown('> a', { copy })), 0)
  assert.equal(w(markdown('> ```\n> x\n> ```', { copy })), 1)
  assert.equal(w(markdown('```\nx\n```')), 0)
})

import { stepWords, stepFailed, failureLine, toolCategory, turnSummary, turnSummaryWords, usageLimitCut, limitFor, limitTitle, limitCard, limitHolds, limitNext, tokenCount, compactionLabel } from './lib.js'
const tw = (s, ...a) => format(s, a)

test('steps: what each was for first, and a failure by its own fault only', () => {
  assert.deepEqual(stepWords({ description: 'Run the tests', summary: 'swift test' }), { title: 'Run the tests', sub: 'swift test' })
  assert.deepEqual(stepWords({ summary: 'swift test' }), { title: 'swift test', sub: null })
  assert.ok(stepFailed({ kind: 'tool-call', state: 'failed' }))
  assert.ok(!stepFailed({ kind: 'tool-call', state: 'failed', endedAs: 'interrupted' }))
  assert.ok(!stepFailed({ kind: 'tool-call', state: 'completed' }))
})

test('steps: a failed step\'s error line, as Orca mobile picks it', () => {
  assert.equal(failureLine('Building...\nerror: no such module\nnote: see above'), 'error: no such module')
  assert.equal(failureLine('one\ntwo\n'), 'two')
  assert.equal(failureLine('one\ntwo\n… (2143 bytes)'), null)
  assert.equal(failureLine('one\nfatal: bad\n… (2,143 bytes)'), 'fatal: bad')
  assert.equal(failureLine(''), null)
})

test('steps: a turn says what it did in Orca\'s words', () => {
  assert.equal(toolCategory('Bash'), 'command')
  assert.equal(toolCategory('mcp__github__create_pr'), 'mcp')
  assert.equal(toolCategory('MultiEdit'), 'fileChange')
  assert.equal(toolCategory('TodoWrite'), 'todoList')
  assert.equal(toolCategory('Frobnicate'), 'other')
  const call = (name, extra = {}) => ({ kind: 'tool-call', name, state: 'completed', ...extra })
  const sum = turnSummary([call('Bash'), call('Read'), call('Edit', { edits: [{ path: 'a.swift' }] }), call('Write', { edits: [{ path: 'a.swift' }] }),
    call('Write', { edits: [{ path: 'b.swift' }] }), call('Bash', { state: 'failed' }), call('Bash', { state: 'failed', endedAs: 'interrupted' }),
    call('Edit', { state: 'failed', edits: [{ path: 'c.swift' }] }), { kind: 'message', role: 'reasoning', text: 'x' }])
  assert.deepEqual(sum, { clauses: [['fileChange', 2], ['command', 3], ['read', 1]], failed: 2 })
  assert.deepEqual(turnSummaryWords(sum, tw), { words: '2 files edited · 3 commands · 1 file read', failed: '2 failed' })
  assert.deepEqual(turnSummaryWords(turnSummary([call('TodoWrite'), call('Task')]), tw), { words: 'plan updated · 1 agent', failed: null })
  assert.deepEqual(turnSummaryWords(turnSummary([]), tw), { words: null, failed: null })
})

test('usage limit: the cut is the latest root turn a limit failed, with nothing sent since', () => {
  const user = { id: 'u', kind: 'message', role: 'user', seq: 1 }
  const turn = { id: 't', kind: 'turn', state: 'completed', outcome: 'failure', seq: 2 }
  const row = { id: 'l', kind: 'status', turn: 't', limit: { window: 'session', resetsAt: 5000 }, seq: 3 }
  assert.deepEqual(usageLimitCut([user, turn, row], false), { turnItemId: 't', row: 'l', resetsAt: 5000, window: 'session' })
  assert.equal(usageLimitCut([user, turn, row], true), null, 'not while working')
  assert.equal(usageLimitCut([user, { ...turn, outcome: 'success' }, row], false), null)
  assert.equal(usageLimitCut([user, turn, row, { id: 'u2', kind: 'message', role: 'user', seq: 4 }], false), null, 'a message sent since')
  assert.ok(usageLimitCut([user, turn, row, { id: 's', kind: 'message', role: 'user', turn: 't', seq: 4 }], false), 'a steered message is no new request')
  assert.equal(usageLimitCut([user, turn, { ...row, limit: null }], false), null)
  assert.deepEqual(usageLimitCut([user, turn, { ...row, limit: {} }], false), { turnItemId: 't', row: 'l', resetsAt: null, window: null })
  // A background task's notice may open a turn that ends at once: nothing was answered, so Continue stays. One with work ends it.
  const wake = { id: 'w', kind: 'turn', state: 'completed', outcome: 'success', opener: 'w', seq: 4 }, notice = { id: 'n', kind: 'message', role: 'system', turn: 'w', text: 'Task done', seq: 5 }
  assert.equal(usageLimitCut([user, turn, row, wake, notice], false)?.turnItemId, 't')
  assert.equal(usageLimitCut([user, turn, row, wake, notice, { id: 'r', kind: 'message', role: 'assistant', turn: 'w', text: 'Done', seq: 6 }], false), null)
  assert.equal(usageLimitCut([user, turn, row, { ...wake, outcome: 'failure' }, notice], false), null)
  // Rows: the limit's card and the compaction's divider instead of notes.
  const rows = chatRows([user, turn, row, { id: 'c', kind: 'status', turn: 't', text: 'Context compacted', compaction: { before: 1, after: 2 }, seq: 4 }])
  assert.deepEqual(rows.map((r) => r.kind), ['user', 'limit', 'compaction'])
})

test('a turn whose own record is on an older page reads as running, from when the host says', () => {
  const chat = { items: new Map() }, steps = [it('b8', 80, 'tool-call', { name: 'Bash', turn: 'T', at: 8000 }), it('a9', 90, 'message', { role: 'assistant', text: 'So far', turn: 'T', at: 9000 })]
  const record = (state, more) => ({ id: 'T', seq: -1, idx: 0, rev: 0, kind: 'turn', turnId: 'turn-1', state, startedAt: 1000, ...more })
  applyFrame(chat, { page: { items: steps, hasOlder: true, working: true }, turn: record('running') })
  const head = () => chatRows(chatItems(chat), 61_000).find((r) => r.kind === 'steps')
  assert.deepEqual([head().running, head().ms], [true, 60_000])
  assert.equal(runningTurn(chatItems(chat)), 'turn-1')
  // It ends, and another begins: the first keeps its own time.
  applyFrame(chat, { items: [], working: false, turn: record('completed', { endedAt: 31_000 }) })
  assert.deepEqual([head().running, head().ms], [false, 30_000])
  applyFrame(chat, { items: [it('T2', 100, 'turn', { state: 'running', startedAt: 40_000 })], working: true, turn: { ...record('running'), id: 'T2' } })
  assert.deepEqual([head().ms, chatItems(chat).filter((x) => x.kind === 'turn').length], [30_000, 2])
  // Its page scrolled in: the loaded record is the one.
  addOlder(chat, { items: [it('T', 1, 'turn', { state: 'completed', startedAt: 1000, endedAt: 31_000 })], hasOlder: false })
  assert.equal(chatItems(chat).filter((x) => x.id === 'T').length, 1)
})

test('usage limit: a card whose turn is on an older page asks for it, past an empty wake turn only', () => {
  const row = { id: 'l', kind: 'status', turn: 't', limit: { resetsAt: 5000 }, seq: 3 }, turn = { id: 't', kind: 'turn', state: 'completed', outcome: 'failure', seq: 1 }
  const wake = { id: 'w', kind: 'turn', state: 'completed', outcome: 'success', opener: 'w', seq: 4 }, notice = { id: 'n', kind: 'message', role: 'system', turn: 'w', text: 'Task done', seq: 5 }
  assert.equal(cutNeedsOlder([row, wake, notice], false), true)
  assert.equal(cutNeedsOlder([turn, row, wake, notice], false), false, 'it is here')
  assert.equal(cutNeedsOlder([row, { id: 'u', kind: 'message', role: 'user', seq: 3.5 }, wake, notice], false), false, 'a message sent since')
  assert.equal(cutNeedsOlder([row, wake, { ...notice, role: 'assistant' }], false), false, 'the wake turn answered')
  assert.equal(cutNeedsOlder([row, wake, notice], true), false)
})

test('chatRows: a reply that ended before a subagent\'s answer woke the agent stays in sight', () => {
  const say = (id, seq, text) => it(id, seq, 'message', { role: 'assistant', text, turn: 'T' })
  const items = (second) => [it('u', 1, 'message', { role: 'user', text: 'go' }), it('T', 2, 'turn', { state: 'completed', startedAt: 1000, endedAt: 9000 }), it('b1', 3, 'tool-call', { name: 'Bash', turn: 'T' }),
    say('a0', 4, 'Looking'), it('b2', 5, 'tool-call', { name: 'Bash', turn: 'T' }), say('a1', 6, 'Started it.'), it('x', 7, 'status', { turn: 'T', replyEnd: true }), it('b3', 8, 'tool-call', { name: 'Read', turn: 'T' }), say('a2', 9, second)]
  const rows = chatRows(items('It is done.'), 9000)
  assert.deepEqual(rows.map((r) => r.id), ['u', 'T:steps', 'a1', 'a2'])
  assert.deepEqual(rows[1].items.map((i) => i.id), ['b1', 'a0', 'b2', 'b3'])
  assert.deepEqual(chatRows(items('Started it.'), 9000).map((r) => r.id), ['u', 'T:steps', 'a2'], 'said again word for word, once')
})

test('chatRows: a running turn says what it is at', () => {
  const T = it('T', 1, 'turn', { state: 'running', startedAt: 1000 }), call = (id, seq, state, more) => it(id, seq, 'tool-call', { name: 'Bash', turn: 'T', state, ...more })
  const at = (...items) => { const a = chatRows([T, ...items], 9000).find((r) => r.kind === 'steps').at; return a?.id ?? a }
  assert.equal(at(call('b1', 2, 'completed'), call('b2', 3, 'running'), call('s', 4, 'running', { sub: true })), 'b2')
  assert.equal(at(call('b1', 2, 'completed')), 'thinking')
  assert.equal(at(call('b1', 2, 'completed'), it('a', 3, 'message', { role: 'assistant', text: 'So', turn: 'T' })), undefined, 'words being written')
  assert.equal(at(call('b1', 2, 'running'), it('q', 3, 'question', { resolution: 'pending', turn: 'T' })), undefined, 'it waits for the person')
  assert.equal(at(), undefined, 'nothing done yet')
})

test('www. addresses and emails are links, parts of other names are not', () => {
  const hrefs = (s) => [...markdown(s).matchAll(/href="([^"]*)"/g)].map((m) => m[1])
  assert.deepEqual(hrefs('See www.example.museum/a_b, or write to ana.b+x@mail.example.studio.'), ['https://www.example.museum/a_b', 'mailto:ana.b+x@mail.example.studio'])
  assert.deepEqual(hrefs('https://www.example.org/x and [me](mailto:me@example.org)'), ['https://www.example.org/x', 'mailto:me@example.org'])
  for (const s of ['icon@2x.png', 'git@example.org:me/app.git', '/srv/me@example.org/a.txt', 'C:\\jo@example.dev\\a.md', 'müller@example.org x'.replace('m', ''), 'www.', '`me@example.org`', 'npm i pkg@1.2.3']) assert.deepEqual(hrefs(s), [], s)
})

test('usage limit: the card, its switch and Continue, as Orca mobile shows them', () => {
  const cut = { turnItemId: 't', resetsAt: 10_000 }
  const caps = ['agent-session.usage-limit-auto-continue.phone-cancel.v1', 'agent-session.usage-limit-auto-continue.phone-resume.v1']
  const pub = (state, more = {}) => ({ turnItemId: 't', resetsAt: 10_000, state, ...more })
  assert.equal(limitFor(pub('scheduled'), { ...cut, resetsAt: 9_000 }), null, 'another reset is another cut')
  assert.equal(limitFor(pub('scheduled'), { ...cut, resetsAt: null }), null)
  // Waiting, Orca continues it: the switch, on; no Continue yet.
  assert.deepEqual(limitCard(cut, pub('scheduled'), caps, 5_000), { at: 10_000, passed: false, account: null, auto: { on: true }, continue: false })
  // Without the capability to flip it, no switch; turned off and no way back on, none either.
  assert.equal(limitCard(cut, pub('scheduled'), [], 5_000).auto, null)
  assert.equal(limitCard(cut, pub('cancelled'), caps.slice(0, 1), 5_000).auto, null)
  assert.deepEqual(limitCard(cut, pub('cancelled'), caps, 5_000).auto, { on: false })
  // Past the reset: Continue; a cancelled one no longer offers the switch.
  assert.deepEqual(limitCard(cut, pub('cancelled'), caps, 11_000), { at: 10_000, passed: true, account: null, auto: null, continue: true })
  assert.equal(limitCard(cut, pub('failed'), caps, 5_000).auto, null)
  // The chat moved to an account that is out too: its time, and Continue only then.
  const moved = limitCard(cut, pub('scheduled', { continueAt: 20_000, limitedAccount: 'Work' }), caps, 15_000)
  assert.deepEqual([moved.at, moved.passed, moved.account, moved.continue], [20_000, false, 'Work', false])
  // An earlier continue after an account switch.
  assert.equal(limitCard(cut, pub('scheduled', { continueAt: 4_000 }), caps, 5_000).continue, true)
  // Turned off, it still names the time the host waits for; with room on another account first, there is none to name.
  assert.equal(limitCard(cut, pub('cancelled', { continueAt: 20_000 }), caps, 5_000).at, 20_000)
  assert.equal(limitCard(cut, pub('failed', { continueAt: 20_000 }), caps, 11_000).passed, false)
  assert.equal(limitCard(cut, pub('scheduled', { continueAt: 4_000 }), caps, 5_000).at, null)
  // Another account's limit resets sooner: Orca goes on then, and Continue still waits.
  const sooner = limitCard(cut, pub('scheduled', { switchResetAt: 7_000 }), caps, 5_000)
  assert.deepEqual([sooner.at, sooner.switchAt, sooner.continue], [10_000, 7_000, false])
  assert.equal(limitCard(cut, pub('scheduled', { switchResetAt: 7_000 }), caps, 8_000).switchAt, undefined)
  assert.equal(limitNext(cut, pub('scheduled', { switchResetAt: 7_000, continueAt: 20_000 }), 8_000), 10_000)
  assert.equal(limitNext(cut, pub('scheduled', { continueAt: 20_000 }), 11_000), 20_000)
  assert.equal(limitNext(null, null), null)
  // No word from the host: the card's own reset.
  assert.deepEqual(limitCard(cut, null, caps, 5_000), { at: 10_000, passed: false, account: null, auto: null, continue: false })
  assert.deepEqual(limitCard({ turnItemId: 't', resetsAt: null }, null, caps, 5_000), { at: null, passed: false, account: null, auto: null, continue: false })
  assert.equal(limitTitle('weeklyModel', tw), 'Weekly model limit')
  assert.equal(limitTitle(undefined, tw), 'Usage limit')
})

test('usage limit: a queued message the host would refuse now has no Send now', () => {
  const cut = { turnItemId: 't', resetsAt: 10_000 }, pub = { turnItemId: 't', resetsAt: 10_000, continueAt: 20_000, state: 'scheduled' }, q = { id: 'q', limitHeld: true }
  assert.equal(limitHolds(q, cut, pub, 'claude', 15_000), true)
  assert.equal(limitHolds(q, cut, pub, 'claude', 20_000), false, 'the time the host named has come')
  assert.equal(limitHolds({ id: 'q' }, cut, pub, 'claude', 15_000), false, 'an older host does not mark it')
  assert.equal(limitHolds(q, cut, null, 'claude', 5_000), false, 'the host names no time')
  assert.equal(limitHolds({ ...q, targetAgent: 'codex' }, cut, pub, 'claude', 15_000), false, 'another agent has its own limit')
})

test('a reply that is only NO_REPLY is no row, nor while it is written', () => {
  const user = (more) => it('u', 1, 'message', { role: 'user', text: 'hi', ...more }), mail = user({ from: { kind: 'mail', senders: [] } })
  const turn = (state, more) => it('T', 2, 'turn', { state, startedAt: 2000, endedAt: state === 'running' ? undefined : 5000, opener: 'claude:session:turn', ...more })
  const say = (text, seq = 9) => it(`a${seq}`, seq, 'message', { role: 'assistant', text, turn: 'T' })
  const thought = it('r', 3, 'message', { role: 'reasoning', text: 'nothing to do', turn: 'T' }), tool = it('b', 4, 'tool-call', { name: 'Bash', turn: 'T' })
  const kinds = (...items) => chatRows(items, 9000, true).map((r) => r.kind), ordinary = (...items) => chatRows(items, 9000).map((r) => r.kind)
  for (const text of ['N', 'NO_', 'NO_REP', '**NO_REPLY']) assert.deepEqual(kinds(mail, turn('running'), say(text)), ['agent', 'steps'], text)
  assert.deepEqual(kinds(mail, turn('running'), say('NO, that fails')), ['agent', 'reply', 'steps'])
  assert.deepEqual(kinds(mail, turn('running'), say('NO', 3), tool), ['agent', 'steps', 'reply'], 'something came after it: it was whole')
  assert.deepEqual(kinds(mail, turn('completed'), say('NO')), ['agent', 'reply'], 'a short answer, once the turn ends')
  // Settled: a turn that only thought goes with it; one that did something keeps its steps; a person hears there was nothing.
  for (const text of ['NO_REPLY', '`NO_REPLY`', 'NO_REPLYgm', 'NO_REPLY\n\nNO_REPLY']) assert.deepEqual(kinds(mail, turn('completed'), thought, say(text)), ['agent'], text)
  assert.deepEqual(kinds(mail, turn('completed'), tool, say('NO_REPLY')), ['agent', 'steps'])
  assert.deepEqual(kinds(user(), turn('completed'), thought, say('NO_REPLY')), ['user', 'silent'])
  assert.deepEqual(kinds(mail, turn('completed', { outcome: 'failure' }), thought, say('NO_REPLY')), ['agent', 'steps'])
  // Words before the marker are the answer; the marker's name inside other words is text.
  const rows = chatRows([mail, turn('completed'), say('The build is green.', 8), say('NO_REPLY')], 9000)
  assert.deepEqual(rows.map((r) => r.item?.id), ['u', 'a8'])
  // Outside a bot's chat only the bare word is the marker.
  for (const text of ['NO_REPLY.md', '`NO_REPLY`']) assert.deepEqual(ordinary(user(), turn('completed'), say(text)), ['user', 'reply'], text)
  assert.deepEqual(ordinary(user(), turn('running'), say('NO_REP')), ['user', 'steps'])
  assert.deepEqual(ordinary(user(), turn('completed'), thought, say(' NO_REPLY\n')), ['user', 'silent'])
  // Files it changed say what it did: the card, not "nothing to report".
  assert.deepEqual(ordinary(user(), turn('completed'), { ...tool, edits: [{ path: 'a.txt', added: 1, removed: 0, patch: '+x' }] }, say('NO_REPLY')), ['user', 'steps', 'files'])
  for (const text of ['NO_REPLY_TOKEN is set', 'NO_REPLY means silence']) assert.deepEqual(kinds(mail, turn('completed'), say(text)), ['agent', 'reply'], text)
})

test('a Codex file citation is a link by the file\'s name', () => {
  const files = new Map([['/tmp/a_b/Q 1 [x].pdf', { token: 't1' }], ['C:\\Exports\\Q_1.xlsx', { token: 't2' }]]), found = new Set()
  const html = (s) => markdown(s, { files, found })
  assert.equal(html('See :codex-file-citation{path="/tmp/a_b/Q 1 [x].pdf" purpose="source"}.'),
    '<p>See <button type="button" class="flink" data-c="file" data-t="t1" data-path="/tmp/a_b/Q 1 [x].pdf">Q 1 [x].pdf</button>.</p>')
  assert.match(html(String.raw`:codex-file-citation{purpose="output" path="C:\Exports\Q_1.xlsx"}`), /data-t="t2"[^>]*>Q_1\.xlsx</)
  assert.equal(html(':codex-file-citation{path="/tmp/gone.md" purpose="source"}'), '<p>gone.md</p>')
  assert.deepEqual([...found], ['/tmp/a_b/Q 1 [x].pdf', 'C:\\Exports\\Q_1.xlsx', '/tmp/gone.md'])
  assert.equal(html(':codex-file-citation{path="https://example.org/r?id=1#p" purpose="source"}'), '<p><a href="https://example.org/r?id=1#p" target="_blank" rel="noopener noreferrer">example.org</a></p>')
  // Anything else stays as written, and stays text.
  for (const s of ['path="/a.pdf" path="/b.pdf" purpose="source"', 'path="//server/a.pdf" purpose="source"', 'path="a.pdf" purpose="source"', 'path="/a.pdf"', 'path="/a.pdf" purpose="source" mode="live"',
    'path="https://u:p@example.org/" purpose="source"', 'path="javascript:alert(1)" purpose="source"', 'path="/<img src=x>" purpose="other"']) {
    const out = html(`:codex-file-citation{${s}}`)
    assert.ok(out.includes(':codex-file-citation{') && !/<(?!\/?p>)/.test(out.replace(/<a href="https:[^>]*>|<\/a>/g, '')), out)
  }
  assert.ok(html('`:codex-file-citation{path="/tmp/gone.md" purpose="source"}`').includes('<code>:codex'))
  // Half written, it waits.
  assert.equal(withoutForming('See the report :codex-file-citation{path="/tmp/a'), 'See the report ')
  assert.equal(withoutForming('See :codex-file-citation{path="/tmp/a.md" purpose="source"} and'), 'See :codex-file-citation{path="/tmp/a.md" purpose="source"} and')
})

test('compaction: sizes as Orca writes them', () => {
  assert.equal(tokenCount(981), '981')
  assert.equal(tokenCount(18_600), '18.6k')
  assert.equal(tokenCount(40_000), '40k')
  assert.equal(tokenCount(14_850), '14.9k')
  assert.equal(tokenCount(999_960), '1M')
  assert.equal(tokenCount(1_250_000), '1.3M')
  assert.equal(compactionLabel({ before: 182_400, after: 40_100 }, tw), 'Context compacted · 182.4k → 40.1k tokens')
  assert.equal(compactionLabel({ before: 182_400, idle: true }, tw), 'Context compacted while idle · from 182.4k tokens')
  assert.equal(compactionLabel({ after: 40_000 }, tw), 'Context compacted · now 40k tokens')
  assert.equal(compactionLabel({}, tw), 'Context compacted')
  assert.equal(compactionLabel({ failed: true }, tw), 'Compaction failed.')
  assert.equal(compactionLabel({ failed: true, detail: 'too long' }, tw), 'Compaction failed: too long.')
  assert.equal(compactionLabel({ failed: true, detail: 'exhausted' }, tw), 'Compaction failed: it could not free enough space.')
  assert.equal(compactionLabel({ failed: true, detail: 'aborted' }, tw), 'Compaction failed.')
})

test('applyFrame: compacting and the host\'s word on a usage limit', () => {
  const chat = { items: new Map(), compacting: false, limit: null }
  applyFrame(chat, { compacting: true })
  assert.equal(chat.compacting, true)
  applyFrame(chat, { items: [] })
  assert.equal(chat.compacting, true, 'absent keeps it')
  applyFrame(chat, { limit: { turnItemId: 't', state: 'scheduled' } })
  assert.equal(chat.limit.state, 'scheduled')
  applyFrame(chat, { limit: null })
  assert.equal(chat.limit, null)
})

test('mentions: a pick is a label in the field and its text in the message', async () => {
  const { mentionPick, expandMentions, collapseMentions, livePicks, markdown } = await import('./lib.js')
  const agent = mentionPick({ kind: 'agent', name: 'MCP (dev) @ work', ref: 'orca_session_id:62e9c311-a614-481f-a7d6-e98cfa8062eb' })
  assert.deepEqual(agent, { label: '@MCP dev work', text: '@MCP dev work (orca_session_id:62e9c311-a614-481f-a7d6-e98cfa8062eb)' })
  assert.equal(mentionPick({ kind: 'agent', name: 'x', ref: 'orca_session_id:a b' }), null)
  assert.equal(mentionPick({ kind: 'agent', name: 'x'.repeat(79) + '😀', ref: 'orca_session_id:a' }).label, '@' + 'x'.repeat(79), 'a long title is not cut inside an emoji')
  const tick = mentionPick({ kind: 'bot', id: 'b2', name: 'a`b' }).text
  assert.equal(markdown(`${tick} and ${tick}, \`x\``), '<p><span class="mention">@a`b</span> and <span class="mention">@a`b</span>, <code>x</code></p>')
  const bot = mentionPick({ kind: 'bot', id: 'b1', name: 'Re[s]' }), chat = mentionPick({ kind: 'bot', id: 'b1', name: 'Scout', chat: { id: 'c-9', title: 'Home' } })
  assert.deepEqual(bot, { label: '@Re[s]', text: '[Bot: Re\\[s\\]](bot:b1)' })
  assert.deepEqual(chat, { label: '@Scout › Home', text: '[Bot: Scout](bot-chat:b1/c-9)' })
  assert.equal(mentionPick({ kind: 'bot', id: 'b 1', name: 'x' }), null)
  // Another computer's bot: a server the chat's computer is paired to, or a computer paired to it.
  for (const address of ['bot:b1@env-1', 'bot:b1@a%20b.c~d', 'bot:b1@client:inst-1']) {
    const far = mentionPick({ kind: 'bot', id: 'b1', name: 'Scout', address })
    assert.deepEqual(far, { label: '@Scout', text: `[Bot: Scout](${address})` })
    assert.deepEqual(collapseMentions(far.text), { text: '@Scout', picks: [far] })
    assert.match(markdown(far.text), /<span class="mention">@Scout<\/span>/)
  }
  assert.equal(mentionPick({ kind: 'bot', id: 'b1', name: 'x', address: 'bot:b1@a)b' }), null)
  const field = `ask ${agent.label} and ${chat.label}, then ${bot.label}`
  const sent = expandMentions(field, [bot, agent, chat])
  assert.equal(sent, `ask ${agent.text} and ${chat.text}, then ${bot.text}`)
  // A draft or a failed send comes back as labels (a bot's chat by its id) and the picks, in the text's order.
  const back = collapseMentions(sent)
  assert.equal(back.text, `ask ${agent.label} and @Scout › chat c-9, then ${bot.label}`)
  assert.equal(expandMentions(back.text, back.picks), sent)
  // A label typed by hand, or left after its pick, stays text; a removed label drops its pick.
  assert.equal(expandMentions('@MCP dev work', []), '@MCP dev work')
  assert.deepEqual(livePicks('ask nobody', [agent]), [])
  // Longer labels first: "@MCP dev work" is not "@MCP".
  const short = mentionPick({ kind: 'agent', name: 'MCP', ref: 'orca_session_id:s1' })
  assert.equal(expandMentions(`${agent.label} ${short.label}`, [short, agent]), `${agent.text} ${short.text}`)
  // Sent messages show the chips again; an e-mail or a handle is no mention.
  const html = markdown(`${sent} me@x.com @someone`)
  assert.match(html, /<span class="mention" title="orca_session_id:62e9c311-a614-481f-a7d6-e98cfa8062eb">@MCP dev work<\/span>/)
  assert.match(html, /<span class="mention">@Scout › chat c-9<\/span>/)
  assert.match(html, /<span class="mention">@Re\[s\]<\/span>/)
  assert.match(html, />me@x\.com<\/a> @someone<\/p>$/)
  assert.doesNotMatch(markdown('`@A (orca_session_id:x)`'), /mention/)
})

test('mentions: editing, the @ at the caret and the list', async () => {
  const { mentionPick, mentionEdit, mentionAt, mentionMatch, mentionGroups, rememberMention, quoteMarks, mentionHits } = await import('./lib.js')
  const p = mentionPick({ kind: 'agent', name: 'MCP Developer', ref: 'orca_session_id:a1' })
  // A backspace into a label removes the whole label; one after it, or typing next to it, is a plain edit.
  assert.deepEqual(mentionEdit('x @MCP Developer y', 'x @MCP Develope y', [p]), { text: 'x  y', caret: 2 })
  assert.deepEqual(mentionEdit('x @MCP Developer y', 'x @MZ Developer y', [p]), { text: 'x Z y', caret: 3 })
  assert.equal(mentionEdit('x @MCP Developer y', 'x @MCP Developery', [p]), null)
  assert.equal(mentionEdit('x @MCP Developer', 'x @MCP Developer!', [p]), null)
  assert.equal(mentionEdit('x @MCP Developer y', 'y', [p]), null) // the whole label went with the selection
  assert.deepEqual(mentionAt('hi @mcp de', 10), { start: 3, query: 'mcp de' })
  assert.deepEqual(mentionAt('@', 1), { start: 0, query: '' })
  assert.equal(mentionAt('me@x', 4), null)
  assert.equal(mentionAt('@a\nb', 4), null)
  assert.equal(mentionAt('@MCP Developer ', 15, [p]), null)
  assert.ok(mentionMatch('MCP Developer', 'dev'))
  assert.ok(mentionMatch('MCP Developer', 'mcp dev'))
  assert.ok(mentionMatch('Revisão de código', 'revisao cod'))
  assert.ok(!mentionMatch('MCP Developer', 'eloper'))
  const m = {
    agents: [{ ref: 'orca_session_id:a', name: 'Old chat', at: 1 }, { ref: 'orca_session_id:b', name: 'New chat', at: 9 }, { ref: 'orca_session_id:c', name: 'Picked chat', at: 5 }],
    bots: [{ id: 'r', name: 'Researcher', purpose: 'Finds sources' }, { id: 'w', name: 'Watcher', purpose: 'Follows chat releases' }],
  }
  const g = mentionGroups(m, 'chat', rememberMention([], 'agent:orca_session_id:c'), ['chat.md', 'src/chat/'])
  assert.deepEqual(g.map((x) => x.kind), ['agent', 'bot', 'file'])
  assert.deepEqual(g[0].rows.map((r) => r.ref.slice(-1)), ['c', 'b', 'a'])
  assert.deepEqual(g[1].rows.map((r) => r.id), ['w']) // by its purpose
  assert.deepEqual(mentionGroups(m, 'finds sources', [], ['x']).map((x) => x.kind), ['bot'])
  assert.deepEqual(mentionGroups(m, 'zzz', [], []), [])
  // Every bot is offered, however many computers they live on.
  assert.equal(mentionGroups({ bots: Array.from({ length: 12 }, (_, i) => ({ id: `n${i}`, name: `Bot ${i}` })) }, '')[0].rows.length, 12)
  assert.deepEqual(rememberMention(['a', 'b'], 'b'), ['b', 'a'])
  // The field's backdrop draws the picks as chips, on their lines.
  assert.equal(quoteMarks('a @MCP Developer\n> q', mentionHits('a @MCP Developer\n> q', [p])), '<div>a <span class="mention">@MCP Developer</span></div><div class="q">&gt; q</div>')
  assert.equal(quoteMarks('plain', []), null)
})

test('viewerSwipe and viewerStep: a sideways swipe at fit steps through the set, without wrapping', () => {
  assert.equal(viewerSwipe(-100, 10, 400, 1), 1)
  assert.equal(viewerSwipe(100, 10, 400, 1), -1)
  assert.equal(viewerSwipe(-40, 5, 150, 1), 1, 'a short flick')
  assert.equal(viewerSwipe(-40, 5, 400, 1), 0, 'short and slow')
  assert.equal(viewerSwipe(-100, 90, 400, 1), 0, 'more down than sideways')
  assert.equal(viewerSwipe(-200, 0, 100, 2), 0, 'zoomed in: a drag pans')
  assert.equal(viewerStep(0, 3, 1), 1)
  assert.equal(viewerStep(2, 3, 1), -1)
  assert.equal(viewerStep(0, 3, -1), -1)
  assert.equal(viewerStep(1, 3, -1), 0)
})

test('leadingCommand: the command or skill a sent message opens with is marked, once; a path, code or a shell variable is not', async () => {
  const { leadingCommand, markdown } = await import('./lib.js')
  const html = (text, agent = 'claude') => markdown(text, { command: leadingCommand(text, agent) })
  const marked = (text, agent) => [...html(text, agent).matchAll(/<span class="mention">([^<]*)</g)].map((m) => m[1])
  assert.deepEqual(marked('/review the diff, then /review again'), ['/review'])
  assert.deepEqual(marked('/plugin:deploy.'), ['/plugin:deploy'])
  assert.match(html('/review **now**\nplease'), /<\/span> <strong>now<\/strong><br>please/)
  for (const s of ['/etc/hosts is wrong', 'run /review', '`/review` it', '/ alone', '/123', '$PATH']) assert.deepEqual(marked(s), [], s)
  assert.deepEqual(marked('$deploy it', 'codex'), ['$deploy'])
  assert.deepEqual(marked('$PATH is empty', 'codex'), [])
  assert.deepEqual(marked('$deploy it'), [])
})

test('interactionCommand: /plan and Codex /default, alone or with a prompt, only where the chat has a plan mode', () => {
  assert.deepEqual(interactionCommand('/plan', 'claude', true), { mode: 'plan', prompt: '' })
  assert.deepEqual(interactionCommand('  /plan', 'claude', true), null, 'line-leading only')
  assert.equal(interactionCommand('/plan the launch', 'claude', true, 'plan'), null, 'a skill of that name, picked')
  assert.equal(saveDraft(saveDraft({}, 'k', '/plan a', 1, [], 'plan'), 'k', '/plan a b', 2).k.skill, 'plan', 'the draft remembers the pick')
  assert.equal(saveDraft({ k: { text: '/plan a', at: 1, skill: 'plan' } }, 'k', 'plan a', 2).k.skill, undefined, 'until it no longer leads')
  assert.deepEqual(interactionCommand('/Plan   fix the crash\nthen test ', 'claude', true), { mode: 'plan', prompt: 'fix the crash\nthen test' })
  assert.deepEqual(interactionCommand('/plan\n\nfix it', 'claude', true), { mode: 'plan', prompt: 'fix it' })
  assert.deepEqual(interactionCommand('/default go', 'codex', true), { mode: 'default', prompt: 'go' })
  assert.deepEqual(interactionCommand('/default', 'copilot', true), { mode: 'default', prompt: '' })
  assert.equal(interactionCommand('/default go', 'claude', true), null)
  assert.equal(interactionCommand('/plan go', 'claude', false), null, 'no plan mode: the words go as written')
  assert.equal(interactionCommand('/planning', 'claude', true), null)
  assert.equal(interactionCommand('plan it', 'claude', true), null)
})

test('listReturn: Return continues a list, ends it on an empty item, keeps a code line indented', () => {
  const at = (s) => listReturn(s.replace('|', ''), s.indexOf('|'))
  assert.deepEqual(at('- one|'), { text: '- one\n- ', caret: 8 })
  assert.deepEqual(at('* [x] done|'), { text: '* [x] done\n* [ ] ', caret: 17 })
  assert.deepEqual(at('9. nine|'), { text: '9. nine\n10. ', caret: 12 })
  assert.deepEqual(at('09) x|'), { text: '09) x\n10) ', caret: 10 })
  assert.deepEqual(at('- one|two'), { text: '- one\n- two', caret: 8 }, 'the rest of the line goes to the new item')
  assert.deepEqual(at('- one\n- |'), { text: '- one\n', caret: 6 }, 'an empty item ends the list')
  assert.deepEqual(at('1. a\n   - b\n   - |'), { text: '1. a\n   - b\n2. ', caret: 15 }, 'a nested empty item becomes the parent list\'s next')
  assert.equal(at('-| one'), null, 'a caret in the marker: a plain newline')
  assert.equal(at('2024.|'), null, 'no space after the number: not an item')
  assert.equal(at('plain|'), null)
  assert.deepEqual(at('```\n  code|\n```'), { text: '```\n  code\n  \n```', caret: 13 })
  assert.equal(at('```\n- not a list|\n```'), null, 'a list marker in code is code')
  assert.deepEqual(at('```\nx\n```\n- after|'), { text: '```\nx\n```\n- after\n- ', caret: 20 }, 'after the closing fence lists work again')
  assert.deepEqual(markdownReturn('- a', '- a\n', 4), { text: '- a\n- ', caret: 6 })
  assert.deepEqual(markdownReturn('- a', '- a\n', 3), { text: '- a\n- ', caret: 6 }, 'the caret reported before it moved')
  assert.equal(markdownReturn('- a', '- ab', 4), null, 'not a newline')
  assert.equal(markdownReturn('- a', '- a\n\n', 5), null, 'two characters')
})

test('stripHidden: the characters Orca strips, keeping what real text needs', () => {
  assert.deepEqual(stripHidden('a​b‮c\u{E0041}d­e\u0007'), { text: 'abcde', removed: 5 })
  assert.deepEqual(stripHidden('a\r\nb\rc d'), { text: 'a\nb\nc\nd', removed: 0 })
  assert.equal(stripHidden('\u{1F468}‍\u{1F469}').removed, 0, 'an emoji sequence keeps its joiner')
  assert.equal(stripHidden('a‍b').removed, 1, 'a joiner between letters goes')
  assert.equal(stripHidden('م‌م').removed, 0, 'Arabic keeps its non-joiner')
  assert.equal(stripHidden('x‏y').removed, 1, 'a direction mark in left-to-right text goes')
  assert.equal(stripHidden('א‏').removed, 0, 'in Hebrew it stays')
  assert.equal(stripHidden('‏', 'x', 'א').removed, 0, 'the text around counts')
  assert.equal(stripHidden('\u{1F3F4}\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}').removed, 0, "Scotland's flag stays")
  assert.equal(stripHidden('\u{1F3F4}\u{E0068}\u{E0069}\u{E007F}').removed, 3, 'any other tag run goes')
  assert.equal(stripHidden('❤️').removed, 0, 'an emoji keeps its presentation selector')
  assert.equal(stripHidden('a️').removed, 1, 'a letter has none to keep')
  assert.equal(stripHidden('漢︀漢\u{E0100}').removed, 0, 'ideographs keep their variants')
  assert.equal(stripHidden('a​​​b').removed, 3, 'a zero-width run goes whole')
  assert.deepEqual(hiddenEdit('ab', 'a​xb'), { text: 'axb', caret: 2, removed: 1 })
  assert.equal(hiddenEdit('ab', 'axb'), null)
  assert.equal(hiddenEdit('\u{1F468}', '\u{1F468}‍\u{1F469}'), null, 'the draft before the edit counts as context')
  assert.deepEqual(hiddenEdit('', 'a\r\nb'), { text: 'a\nb', caret: 3, removed: 0 })
})

test('signInTarget and signInState: an http(s) page and where the request stands', () => {
  assert.deepEqual(signInTarget('https://linear.app/oauth?x=1'), { href: 'https://linear.app/oauth?x=1', host: 'linear.app' })
  assert.equal(signInTarget('https://xn--pple-43d.com/').host, 'xn--pple-43d.com')
  assert.equal(signInTarget('https://аpple.com/').host, 'xn--pple-43d.com', 'a look-alike shows as what it is')
  assert.equal(signInTarget('javascript:alert(1)'), null)
  assert.equal(signInTarget('file:///etc/passwd'), null)
  assert.equal(signInTarget(undefined), null)
  assert.equal(signInState({ resolution: 'pending' }), 'pending')
  assert.equal(signInState({ resolution: 'resolved', picked: ['open'] }), 'opened')
  assert.equal(signInState({ resolution: 'resolved', picked: ['open'], urlFinished: true }), 'finished')
  assert.equal(signInState({ resolution: 'resolved', picked: ['decline'] }), 'declined')
  assert.equal(signInState({ resolution: 'cancelled' }), 'cancelled')
})

test('rowScrollTop: a row\'s top just under its scroller\'s top', () => {
  assert.equal(rowScrollTop(1000, -300, 60), 632)
  assert.equal(rowScrollTop(1000, 200, 60), 1132)
  assert.equal(rowScrollTop(10, -500, 60), 0)
})

test('suggestionSwipe: right, far or fast, not from the left edge', () => {
  assert.equal(suggestionSwipe({ dx: 45, dy: 4, startX: 80 }), true)
  assert.equal(suggestionSwipe({ dx: 20, dy: 2, v: 0.6, startX: 80 }), true, 'a flick')
  assert.equal(suggestionSwipe({ dx: 20, dy: 2, v: 0.2, startX: 80 }), false)
  assert.equal(suggestionSwipe({ dx: -60, dy: 0, startX: 200 }), false, 'left')
  assert.equal(suggestionSwipe({ dx: 50, dy: 40, startX: 80 }), false, 'more a scroll')
  assert.equal(suggestionSwipe({ dx: 60, dy: 0, startX: 10 }), false, 'the back gesture')
})

test('sendAllOffer: Send all shows from two queued messages on a host that takes it, joins a running turn where it can, and says why it waits', async () => {
  const { sendAllOffer, sendAllWhy, runningTurnId } = await import('./lib.js')
  const turn = (turnId, state, seq) => ({ id: `t${seq}`, kind: 'turn', turnId, state, seq, idx: 0 })
  const chat = (items = [turn('run-1', 'completed', 1), turn('run-2', 'running', 5)], working = true) => ({ items: new Map(items.map((it) => [it.id, it])), working })
  const cards = [{ id: 'a', text: 'one', batchRevision: 'r1' }, { id: 'b', text: 'two' }]
  const caps = ['agent-session.queue-batch.v1', 'agent-session.queue-batch-live.v1']
  assert.equal(runningTurnId([...chat().items.values()]), 'run-2')
  assert.equal(runningTurnId([turn('compact:x', 'running', 2)]), null)
  assert.equal(runningTurnId([turn('run-2', 'running', 1), turn('run-3', 'completed', 2)]), null)
  // Hidden: an older host, or one message.
  assert.equal(sendAllOffer(chat(), cards, { caps: ['agent-session.queued-messages.v2'], status: 'working' }), null)
  assert.equal(sendAllOffer(chat(), cards.slice(0, 1), { caps, status: 'working' }), null)
  // Working: joins the running turn where the host takes it live, else waits for it.
  assert.deepEqual(sendAllOffer(chat(), cards, { caps, status: 'working' }), { batch: { revision: 'r1', messageIds: ['a', 'b'], liveTurnId: 'run-2' } })
  assert.deepEqual(sendAllOffer(chat(), cards, { caps: caps.slice(0, 1), status: 'working' }), { block: 'working' })
  assert.deepEqual(sendAllOffer(chat([], false), cards, { caps, status: 'done' }), { batch: { revision: 'r1', messageIds: ['a', 'b'] } })
  // Blocked: a prompt, a send out, offline, the host's reason (an unknown one reads as not ready), no revision, mail, another agent's card mid-turn.
  assert.deepEqual(sendAllOffer(chat(), cards, { caps, status: 'waiting' }), { block: 'prompt' })
  assert.deepEqual(sendAllOffer(chat(), cards, { caps, status: 'working', busy: true }), { block: 'working' })
  assert.deepEqual(sendAllOffer(chat(), cards, { caps, status: 'working', connected: false }), { block: 'unavailable' })
  assert.deepEqual(sendAllOffer(chat(), [{ ...cards[0], batchBlock: 'held' }, cards[1]], { caps, status: 'working' }), { block: 'held' })
  assert.deepEqual(sendAllOffer(chat(), [{ ...cards[0], batchBlock: 'newer-reason' }, cards[1]], { caps, status: 'working' }), { block: 'unavailable' })
  assert.deepEqual(sendAllOffer(chat(), [{ id: 'a' }, cards[1]], { caps, status: 'working' }), { block: 'changed' })
  assert.deepEqual(sendAllOffer(chat(), [cards[0], { ...cards[1], mail: true }], { caps, status: 'working' }), { block: 'separate' })
  assert.deepEqual(sendAllOffer(chat(), [cards[0], { ...cards[1], orca: 'automation-run' }], { caps, status: 'working' }), { block: 'separate' })
  assert.deepEqual(sendAllOffer(chat(), [cards[0], { ...cards[1], targetAgent: 'codex' }], { caps, status: 'working', agent: 'claude' }), { block: 'settings' })
  assert.deepEqual(sendAllOffer(chat([], false), [cards[0], { ...cards[1], targetAgent: 'codex' }], { caps, status: 'done', agent: 'claude' }).batch?.messageIds, ['a', 'b'])
  const t = (s) => `«${s}»`
  assert.equal(sendAllWhy('prompt', t), '«Answer the pending request before sending the queue.»')
  assert.equal(sendAllWhy('whatever', t), '«Wait for the conversation to be ready before sending the queue.»')
})

import { retryLabel, modelLabel, switchLabel } from './lib.js'

test('retry: Orca turn status words for a provider retry', () => {
  const now = 1_797_000_000_000
  assert.equal(retryLabel({ kind: 'rate_limited', attempt: 2, maxAttempts: 10, retryAt: now + 7_200 }, now, tw), 'Rate limited · retrying in 8s (2/10)')
  assert.equal(retryLabel({ kind: 'server_error', retryAt: now - 1 }, now, tw), 'Server busy · retrying')
  assert.equal(retryLabel({ kind: 'connection_error', attempt: 2, maxAttempts: 10 }, now, tw), 'Connection problem · retrying (2/10)')
  assert.equal(retryLabel({ kind: 'temporary_error', httpStatus: 502, retryAt: now + 65_000 }, now, tw), 'Temporary error · retrying in 1m 5s (HTTP 502)')
  assert.equal(retryLabel({ kind: 'temporary_error' }, now, tw), 'Temporary error · retrying')
  assert.equal(retryLabel({ kind: 'rate_limited', httpStatus: 429, attempt: 3, maxAttempts: 2 }, now, tw), 'Rate limited · retrying')
  assert.equal(retryLabel({ kind: 'connection_error', attempt: 3 }, now, tw), 'Connection problem · retrying (#3)') // nobody says out of how many
  assert.equal(retryLabel({ kind: 'quota_gone' }, now, tw), 'Server busy · retrying')
})

test('switch dividers: models, the command line and when', () => {
  assert.equal(modelLabel('claude', 'claude-opus-5-5'), 'Opus 5.5')
  assert.equal(modelLabel('codex', 'gpt-5.5-codex'), 'GPT 5.5 Codex')
  assert.equal(modelLabel('codex', 'gpt-4o-mini'), 'GPT 4o Mini')
  assert.equal(modelLabel('codex', 'o3-mini'), 'o3 Mini')
  assert.equal(modelLabel('claude', 'claude-sonnet-4-5-20250929'), 'Sonnet 4.5 20250929')
  assert.equal(modelLabel('gemini', 'gemini-2.5-flash-preview-05-20'), 'Gemini 2.5 Flash Preview 05 20')
  const at = (ms) => `@${ms}`
  assert.equal(switchLabel({ fromAgent: 'claude', toAgent: 'claude', fromModel: 'claude-opus-5-5', toModel: 'claude-sonnet-5-5', toModelLabel: 'Sonnet', via: 'cli', at: 5 }, tw, at),
    'Opus 5.5 → Sonnet · via CLI · @5')
  assert.equal(switchLabel({ fromAgent: 'claude', toAgent: 'codex', toModel: 'gpt-5.5', via: 'composer', at: 5 }, tw, at), 'Claude → GPT 5.5 · @5')
  // An older row names agents only, whatever models it carries.
  assert.equal(switchLabel({ fromAgent: 'claude', toAgent: 'codex', fromModel: 'claude-opus-5-5' }, tw, at), 'Claude → Codex')
})

test('applyFrame: the retry the engine sends, and none', () => {
  const chat = applyFrame({}, { page: { items: [], working: true }, compacting: false, retry: { kind: 'rate_limited' } })
  assert.deepEqual(chat.retry, { kind: 'rate_limited' })
  applyFrame(chat, { items: [] })
  assert.deepEqual(chat.retry, { kind: 'rate_limited' })
  applyFrame(chat, { compacting: false, retry: null })
  assert.equal(chat.retry, null)
})

test('chatRows: a switch is a divider row', () => {
  const sw = { id: 's', kind: 'status', seq: 1, text: 'Switched from Claude to Codex', switched: { fromAgent: 'claude', toAgent: 'codex' } }
  assert.deepEqual(chatRows([sw]).map((r) => r.kind), ['switched'])
})

import { planChecklist, toolOutputText, queueRefusal, inline } from './lib.js'

test('plan card: an ACP plan of checklist lines is a checklist, any prose keeps it Markdown', () => {
  assert.deepEqual(planChecklist('- [x] Read the code\n\n- [~] Fix `lib.js`\n- [ ] Run the tests'), [
    { text: 'Read the code', state: 'done' }, { text: 'Fix `lib.js`', state: 'running' }, { text: 'Run the tests', state: 'pending' }])
  assert.deepEqual(planChecklist('- [X] Done'), [{ text: 'Done', state: 'done' }])
  assert.equal(planChecklist('1. Read\n2. Fix'), null, 'a Codex plan')
  assert.equal(planChecklist('- [x] Read\nThen ship it.'), null)
  assert.equal(planChecklist('   \n'), null)
  // A step's label is inline: a leading block marker stays text.
  assert.equal(inline('# not a heading'), '# not a heading')
  // The status row with a plan document is a plan row, before its text would make a note.
  const rows = chatRows([{ id: 'u', kind: 'message', role: 'user', seq: 1 }, { id: 't', kind: 'turn', state: 'running', seq: 2 },
    { id: 'p', kind: 'status', turn: 't', text: '- [~] Fix', plan: '- [~] Fix', seq: 3 }, { id: 'n', kind: 'status', turn: 't', text: 'Note', seq: 4 }], 5)
  assert.deepEqual(rows.map((r) => r.kind), ['user', 'steps', 'plan', 'note'])
})

test('tool output: terminal colours and short escapes are left out, an OSC string\'s text kept', () => {
  assert.equal(toolOutputText('\u001b[31mFAIL\u001b[0m x.test.ts\u001b[0K'), 'FAIL x.test.ts')
  assert.equal(toolOutputText('a\u009b1mb\u001b(Bc'), 'abc')
  assert.equal(toolOutputText('\u001b]0;title\u0007ok'), '0;title\u0007ok', 'as Orca: only the introducer goes')
  assert.equal(toolOutputText(null), '')
  assert.equal(failureLine('ok\n\u001b[31merror: no such module\u001b[0m'), 'error: no such module')
})

test('queue refusal: Orca\'s queue reasons in the phone\'s language, else the host\'s words', () => {
  const t = (s) => `pt:${s}`
  assert.equal(queueRefusal({ code: 'agent_session_operation_invalid', message: 'Queued messages use different settings.' }, t), 'pt:Queued messages use different settings.')
  assert.equal(queueRefusal({ code: 'agent_session_operation_invalid', message: 'settings' }, t), 'pt:Queued messages use different settings.')
  assert.equal(queueRefusal({ code: 'agent_session_operation_invalid', message: 'Something else' }, t), 'Something else')
  assert.equal(queueRefusal({ code: 'unavailable', message: 'Queued messages use different settings.' }, t), 'Queued messages use different settings.')
  assert.equal(queueRefusal(undefined, t), 'pt:Not connected')
})

// MARK: Edit and resend

import { chatItems, cutNeedsOlder, runningTurnId as runningTurn, queuedLabel, usageNow, REWIND_CAP, returnedMessage, returnedText, rewindBlock, rewindTargets, rewindWords } from './lib.js'

const rwItem = (id, seq, kind, more = {}) => ({ id, seq, idx: 0, rev: 1, kind, ...more })
const rwUser = (id, seq, more = {}) => rwItem(id, seq, 'message', { role: 'user', text: id, rewindable: true, ...more })
const rwChat = (items, more = {}) => ({ header: { caps: [REWIND_CAP], sessionRef: 'orca_session_id:s' }, options: { rewind: true }, live: true, epoch: 'e1', working: false,
  items: new Map(items.map((it) => [it.id, it])), queued: [], tasks: [], pending: [], ...more })

test('rewindTargets: the person\'s own turn openers, past the last /clear, where the host and the agent can', () => {
  const items = [rwUser('u0', 1), rwItem('clear', 2, 'status', { rewindFloor: true }), rwUser('u1', 3), rwItem('T', 4, 'turn', { opener: 'x' }), rwUser('steer', 5, { turn: 'T' }),
    rwItem('T2', 6, 'turn', { opener: 'u2' }), rwUser('u2', 7, { turn: 'T2' }), rwUser('mail', 8, { rewindable: undefined })]
  assert.deepEqual([...rewindTargets(rwChat(items))], ['u1', 'u2'])
  assert.deepEqual([...rewindTargets(rwChat(items, { options: { rewind: true, inheritedThrough: items.find((it) => it.id === 'u1').seq } }))], ['u2'], 'not what came along from another computer')
  assert.equal(rewindTargets(rwChat(items, { header: { caps: [] } })).size, 0, 'an older host')
  assert.equal(rewindTargets(rwChat(items, { options: { rewind: false } })).size, 0, 'an agent that can\'t')
  assert.equal(rewindTargets(rwChat(items, { options: null })).size, 0)
  assert.equal(rewindTargets(rwChat(items, { header: { caps: [REWIND_CAP], sessionRef: 'orca_session_id:bot-group-member-1' } })).size, 0, 'a group member')
})

test('rewindBlock: only an idle, connected chat with nothing queued', () => {
  const at = (more, items = []) => rewindBlock(rwChat(items, more))
  assert.equal(at({}), null)
  for (const m of [{ working: true }, { queued: [{ id: 'q' }, { id: 'r', held: true }] }, { tasks: [{ kind: 'command' }] }, { pending: [{ state: 'sending' }] }]) assert.equal(at(m), 'busy', JSON.stringify(m))
  assert.equal(at({ pending: [{ state: 'failed' }] }), null)
  assert.equal(at({ queued: [{ id: 'r', held: true }] }), null, 'one that waits for the person stays through a rewind')
  assert.equal(at({}, [rwItem('p', 1, 'approval', { resolution: 'pending' })]), 'busy')
  for (const m of [{ live: false }, { reconnecting: true }, { ended: true }, { epoch: null }]) assert.equal(at(m), 'unavailable', JSON.stringify(m))
  assert.equal(at({ rewinding: 'u1', working: true }), 'pending')
})

test('rewindWords: a restore that stopped midway names the folder and the backup, where the host says them', () => {
  const t = (s, ...a) => format(s, a)
  assert.match(rewindWords('files-partial', t, { folder: '/work/app', backupDir: '/work/backup' }), /in \/work\/app may .* kept in \/work\/backup\./)
  assert.match(rewindWords('files-partial', t), /kept on disk/)
})

test('queuedLabel: a queued send of Orca\'s own says what it is', () => {
  const t = (s, ...a) => format(s, a)
  assert.equal(queuedLabel({ text: 'my words' }, t), 'my words')
  assert.equal(queuedLabel({ text: 'Morning triage', orca: 'automation-run' }, t), 'Automation · Morning triage')
  assert.equal(queuedLabel({ text: 'checkout', orca: 'took-over' }, t), 'Took over checkout')
  assert.equal(queuedLabel({ text: '', orca: 'card-answer' }, t), 'Orca')
})

test('usageNow: a limit whose reset passed reads 0% with no countdown', () => {
  assert.deepEqual(usageNow({ label: '5h', usedPercent: 97, resetsAt: 1000 }, 1000), { label: '5h', usedPercent: 0, resetsAt: null })
  assert.equal(usageNow({ usedPercent: 97, resetsAt: 1001 }, 1000).usedPercent, 97)
  assert.equal(usageNow({ usedPercent: 97, resetsAt: null }, 1000).usedPercent, 97)
})

test('rewindWords: a reason a newer host writes still says something', () => {
  assert.equal(rewindWords('busy', (s) => s), 'Available when chat is idle')
  assert.equal(rewindWords('something-new', (s) => s), rewindWords('refused', (s) => s))
})

test('returnedText: after what is typed, never twice, over a lone command', () => {
  assert.equal(returnedText('', 'Fix it'), 'Fix it')
  assert.equal(returnedText('Typed ', 'Fix it'), 'Typed\n\nFix it')
  assert.equal(returnedText('Typed\n\nFix it', 'Fix it'), 'Typed\n\nFix it')
  assert.equal(returnedText('/clear', 'Fix it'), 'Fix it')
  assert.equal(returnedText('/clear now', 'Fix it'), '/clear now\n\nFix it')
  assert.equal(returnedText('Typed', ' '), 'Typed')
})

test('returnedMessage: words apart from photos and files', () => {
  const file = '/h/agent-session-attachments/0b1c2d3e-0000-4000-a000-000000000000/plan.md'
  assert.deepEqual(returnedMessage({ text: `Look [Image #1]\n@${file}`, images: ['/h/shot.png'] }, 'Pasted text'),
    { text: 'Look', attach: [{ path: '/h/shot.png', name: 'shot.png', image: true }, { path: file, name: 'plan.md', image: false }] })
})

test('applyFrame: a whole batch drops what the host no longer has, a rewound page replaces all; the epoch is saved', () => {
  const chat = applyFrame({}, { page: { epoch: 'e1', items: [rwUser('a', 1), rwUser('b', 2), rwUser('c', 3), rwUser('d', 4)] } })
  applyFrame(chat, { items: [rwUser('b', 2)] })
  assert.equal(chat.items.size, 4, 'a plain batch only adds')
  applyFrame(chat, { whole: true, epoch: 'e1', items: [rwUser('b', 2), rwUser('e', 9)] })
  assert.deepEqual([...chat.items.keys()], ['a', 'b', 'e'])
  applyFrame(chat, { page: { epoch: 'e2', items: [rwUser('a2', 1)] } })
  assert.deepEqual([[...chat.items.keys()], chat.epoch], [['a2'], 'e2'])
  assert.equal(restoreChat({}, chatToSave(chat)).epoch, 'e2')
  assert.equal(restoreChat({}, { items: [], oldest: { epoch: 'old', sequence: 1 } }).epoch, 'old', 'a copy saved before epochs were')
})

// Sharing into a chat and pasting images (chat.js, share.js).
import { findTargets, imageKind, imageName, pastedFiles, sharedText, shareRest } from './lib.js'

test('sharedText: after what is typed, never instead of it', () => {
  assert.deepEqual(sharedText('', 'https://example.com/a'), { text: 'https://example.com/a', removed: 0 })
  assert.equal(sharedText('Look at this:\n', 'https://example.com/a\n').text, 'Look at this:\n\nhttps://example.com/a')
  assert.equal(sharedText(sharedText('One', 'two').text, 'three').text, 'One\n\ntwo\n\nthree', 'sharing again adds more')
  assert.equal(sharedText('Kept as it is ', '  \n').text, 'Kept as it is ', 'a share without text leaves the draft alone')
  assert.deepEqual(sharedText('A', 'b\u200b\u{e0041}c'), { text: 'A\n\nbc', removed: 2 })
  assert.equal(sharedText(undefined, undefined).text, '')
})

test('a share joins the draft\'s attachments, and lands once', () => {
  const at = 1000, one = { path: '/a/1.png', name: '1.png', image: true }, two = { path: '/a/2.pdf', name: '2.pdf', image: false }
  const d = saveDraft({}, 'c', 'typed', at, [one])
  const next = saveDraft(d, 'c', sharedText(draftOf(d, 'c', at), 'shared').text, at, [...draftAttachOf(d, 'c', at), two])
  assert.deepEqual(next.c, { text: 'typed\n\nshared', at, attach: [one, two] })
  const s = { id: 'x', text: 'shared', files: [{ n: 0, name: 'a' }, { n: 1, name: 'b', problem: 'large' }] }
  assert.deepEqual(shareRest(s), { text: 'shared', files: s.files }, 'a file that was too large lands too, to say so')
  assert.deepEqual(shareRest(s, ['t', 0]), { text: '', files: [s.files[1]] })
  assert.deepEqual(shareRest(null), { text: '', files: [] })
})

test('findTargets: every word, in any case, without accents, in the order given', () => {
  const chats = [{ title: 'Fix the checkout', place: 'Storefront / main', machine: 'Mac Mini' }, { title: 'Revisão do catálogo', place: 'Storefront / catalog', machine: 'cachy' }]
  assert.deepEqual(findTargets(chats, ''), chats)
  assert.deepEqual(findTargets(chats, 'STORE'), chats)
  assert.deepEqual(findTargets(chats, 'catalogo revisao'), [chats[1]])
  assert.deepEqual(findTargets(chats, 'mini checkout'), [chats[0]])
  assert.deepEqual(findTargets(chats, 'nobody'), [])
  assert.deepEqual(findTargets(null, 'x'), [])
})

test('an image is known by its bytes, and named after them', () => {
  const b = (...x) => new Uint8Array([...x, ...Array(12).fill(0)].slice(0, 12)), c = (s) => b(...[...s].map((x) => x.charCodeAt(0)))
  assert.equal(imageKind(b(0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a)), 'png')
  assert.equal(imageKind(b(0xff, 0xd8, 0xff, 0xe0)), 'jpeg')
  assert.equal(imageKind(c('GIF89a')), 'gif')
  assert.equal(imageKind(c('RIFF1234WEBP')), 'webp')
  for (const no of [c('RIFF1234WAVE'), c('<svg xmlns='), c('%PDF-1.7'), c('\0\0\0\x18ftypheic'), new Uint8Array()]) assert.equal(imageKind(no), null)
  assert.equal(imageName('photo.JPG', 'jpeg'), 'photo.JPG')
  assert.equal(imageName('photo.jpg', 'png'), 'photo.jpg.png')
  assert.equal(imageName('1000012345', 'webp'), '1000012345.webp')
  assert.equal(imageName('notes.png', null), 'notes.png')
})

test('pastedFiles: an image, not the picture that comes with copied cells', () => {
  const f = [{ name: 'image.png' }]
  assert.deepEqual(pastedFiles(f, ''), f)
  assert.deepEqual(pastedFiles(f, 'image.png'), f, 'a file copied in a file manager')
  assert.deepEqual(pastedFiles(f, 'A1\tB1'), [])
  assert.deepEqual(pastedFiles([], 'text'), [])
  assert.deepEqual(pastedFiles(undefined, undefined), [])
})

// MARK: Tasks
import { RECORD_MAX, applyTasks, chatTasks, cutWords, mergeTargets, resumeChat, taskEventWords, taskOfHash, taskRecord, tasksView, taskTwin } from './lib.js'

const DAY = 86_400_000, NOW = 100 * DAY
const aTask = (id, state, days, more = {}) => ({ id, title: `Task ${id}`, state, stopped: false, stateAt: NOW - days * DAY, touchedAt: NOW - days * DAY, changedAt: NOW - days * DAY, askedAt: 0, project: 'shop', expects: '', status: '', quiet: false, ...more })
const LEDGER = [aTask('d-old', 'done', 9), aTask('d', 'done', 2), aTask('p', 'parked', 8, { quiet: true, project: 'api' }), aTask('t', 'todo', 1), aTask('w', 'doing', 0.1),
  aTask('s', 'you', 0.2, { stopped: true }), aTask('y1', 'you', 1), aTask('y2', 'you', 0.5, { project: 'api', expects: 'Revisão do botão' }), aTask('yq', 'you', 7, { quiet: true }), aTask('sq', 'you', 6, { stopped: true })]
const ids = (rows) => rows.map((x) => x.id).join(' ')
const view = (o) => tasksView(LEDGER, { now: NOW, ...o })
const byState = (v) => v.groups.map((g) => `${g.state}${g.shut ? '(shut)' : ''} ${g.count}: ${g.parts.map((p) => `${p.kind} [${ids(p.rows)}] older${p.open ? '(open)' : ''} [${ids(p.older)}]`).join(', ')}`)

test('Recent: one list, the last change first, finished tasks hidden; a change moves a task up', () => {
  assert.equal(ids(view().rows), 'w s y2 t y1 sq yq p')
  // The same at every opening, whatever order the tasks came in.
  assert.equal(ids(tasksView([...LEDGER].reverse(), { now: NOW }).rows), ids(view().rows))
  const m = applyTasks(new Map(), { full: true, tasks: LEDGER })
  applyTasks(m, { tasks: [{ ...m.get('yq'), state: 'doing', changedAt: NOW }], removed: [] })
  assert.equal(ids(tasksView(m.values(), { now: NOW }).rows), 'yq w s y2 t y1 sq p')
})

test('Tasks by state: the asks before the stopped, each newest first with the older ones apart and counted', () => {
  assert.deepEqual(byState(view({ view: 'state' })), ['you 5: ask [y2 y1] older [yq], stopped [s] older [sq]', 'doing 1: doing [w] older []', 'todo(shut) 1: todo [t] older []', 'parked(shut) 1: parked [] older [p]'])
  assert.deepEqual(byState(view({ view: 'state', folds: { you: true, parked: false, 'older:parked': true } })).filter((x) => /^(you|parked)/.test(x)),
    ['you(shut) 5: ask [y2 y1] older [yq], stopped [s] older [sq]', 'parked 1: parked [] older(open) [p]'])
  // "Still matters" is a change: the task leaves the older ones and leads.
  const kept = LEDGER.map((x) => (x.id === 'yq' ? { ...x, changedAt: NOW } : x))
  assert.match(byState(tasksView(kept, { view: 'state', now: NOW }))[0], /^you 5: ask \[yq y2 y1\] older \[\],/)
})

test('A task given up: over like a done one, under its own name, hidden until asked for', () => {
  const x = aTask('x', 'done', 1, { dropped: true, chats: [{ cardId: 'c' }] }), all = [...LEDGER, x]
  assert.ok(!ids(tasksView(all, { now: NOW }).rows).includes('x'))
  const v = tasksView(all, { now: NOW, view: 'state', hidden: [], folds: { dropped: false } })
  assert.deepEqual(byState(v).slice(-2), ['done(shut) 1: done [d] older []', 'dropped 1: dropped [x] older []'])
  assert.deepEqual(v.states.slice(-2).map((s) => `${s.kind} ${s.count}`), ['done 1', 'dropped 1'])
  assert.equal(chatTasks([x], 'c').open.length, 0)
  assert.equal(taskEventWords({ by: 'person', what: 'state', state: 'done', dropped: true, text: 'no more' }, (k) => k).sub, 'You · Moved to Dropped')
})

test('Tasks: the badge counts the asks alone, whatever is hidden', () => {
  assert.equal(view().waiting, 3)
  assert.equal(view({ hidden: ['ask'], projects: ['api'] }).waiting, 3)
})

test('Tasks filters: several states and projects at once, in the three views, each count under the other filters', () => {
  const f = { hidden: ['done', 'stopped', 'parked'] }
  assert.equal(ids(view(f).rows), 'w y2 t y1 yq')
  assert.deepEqual(view({ ...f, view: 'state' }).groups.map((g) => `${g.state} ${g.count}`), ['you 3', 'doing 1', 'todo 1'])
  assert.deepEqual(view({ ...f, view: 'project' }).groups.map((g) => `${g.project} ${ids(g.rows)}`), ['api y2', 'shop w t y1 yq'])
  const v = view({ hidden: ['done', 'parked'], projects: ['api'] })
  assert.equal(ids(v.rows), 'y2')
  assert.deepEqual(v.states.map((s) => `${s.kind} ${s.count}${s.on ? '' : ' off'}`), ['ask 1', 'stopped 0', 'doing 0', 'todo 0', 'parked 1 off', 'done 0 off', 'dropped 0'])
  assert.deepEqual(v.projects.map((p) => `${p.project} ${p.count}${p.on ? ' on' : ''}`), ['shop 6', 'api 1 on'])
  assert.deepEqual([v.shown, v.total, v.filtered, view().filtered], [1, 9, true, false])
  assert.equal(ids(view({ projects: ['api', 'shop'] }).rows), ids(view().rows))
  assert.deepEqual(view({ projects: ['gone'] }).projects.at(-1), { project: 'gone', count: 0, on: true }, 'a picked project with no task left can be unpicked')
})

test('Tasks by project: the project he last acted in first, counted by state, folded one by one', () => {
  const acted = LEDGER.map((x) => (x.id === 'p' ? { ...x, actedAt: NOW - DAY } : x.id === 'w' ? { ...x, actedAt: NOW - 2 * DAY } : x))
  const v = tasksView(acted, { now: NOW, view: 'project', folds: { 'project:shop': true } })
  assert.deepEqual(v.groups.map((g) => `${g.project}${g.shut ? '(shut)' : ''} ${ids(g.rows)}`), ['api y2 p', 'shop(shut) w s t y1 sq yq'])
  assert.deepEqual(v.groups[1].counts, [{ kind: 'ask', count: 2 }, { kind: 'stopped', count: 2 }, { kind: 'doing', count: 1 }, { kind: 'todo', count: 1 }])
})

test('tasksView: a search ignores case and accents, folds nothing and reaches finished tasks, old and hidden', () => {
  assert.equal(ids(view({ query: 'revisao BOTAO' }).rows), 'y2')
  assert.equal(ids(view({ query: 'd-old' }).rows), 'd-old')
  assert.deepEqual(byState(view({ query: 'yq', view: 'state' })), ['you 1: ask [yq] older []'])
})

test('applyTasks: another profile drops what is not in it; a full line starts over', () => {
  const m = applyTasks(new Map(), { full: true, tasks: LEDGER })
  applyTasks(m, { full: false, tasks: [aTask('t', 'done', 0)], removed: LEDGER.filter((x) => x.project === 'api').map((x) => x.id) })
  assert.equal(ids(tasksView(m.values(), { now: NOW, hidden: [] }).rows), 't w s y1 d sq yq')
  assert.equal(applyTasks(m, { full: true, tasks: [] }).size, 0)
})

test('a suggested duplicate shows on both tasks, and Keep apart goes to the one that carries it', () => {
  const a = aTask('a', 'doing', 1), b = aTask('b', 'todo', 0, { suggest: 'a' }), all = [a, b, aTask('c', 'done', 0), aTask('e', 'todo', 3, { project: 'api' })]
  assert.deepEqual([taskTwin(all, a), taskTwin(all, b)].map((x) => [x.task.id, x.on]), [['b', 'b'], ['a', 'b']])
  assert.equal(taskTwin([a, aTask('x', 'todo', 0, { suggest: 'gone' })], a), null)
  assert.deepEqual(mergeTargets(all, a).map((x) => x.id), ['b', 'c', 'e'])
})

// Caught: the agent gets a task's name and has to ask for the rest, or gets a wall of text; the engine can't tell whose record it is.
test('taskRecord of a task service: its number, where it stands, the last entries, the links and the request to keep it updated; long ones fit', () => {
  const say = (k, ...a) => { let i = 0; return k.replace(/%[@d]/g, () => a[i++]) }
  const e = (what, text, own) => ({ at: 1_797_163_200_000, by: own ? 'app' : 'agent', what, state: 'doing', text, ...(own ? {} : { agent: 'claude', computer: 'studio' }) })
  const x = { id: '118', number: 118, title: 'Redesign the checkout', state: 'you', stopped: false, expects: 'Pick a provider', status: '', project: 'web-shop', steps: [], chats: [],
    links: [{ kind: 'pr', ref: '#42', url: 'https://github.com/acme/web-shop/pull/42', state: '' }], history: [e('waits', 'Pick a provider'), e('noted', 'blue, not grey', true), e('created', '')] }
  const r = taskRecord(x, say)
  for (const has of ['#118', 'State: Waiting on me', 'Expected of me: Pick a provider', 'claude · studio: Pick a provider', 'Me: blue, not grey', 'https://github.com/acme/web-shop/pull/42', 'keep it updated']) assert.ok(r.includes(has), has)
  assert.deepEqual(splitRecords(`go on\n\n${r}`).records.map(({ id, title, state }) => [id, title, state]), [['118', 'Redesign the checkout', 'Waiting on me']])
  const long = { ...x, title: 'word '.repeat(40), expects: 'word '.repeat(40), links: Array(30).fill(x.links[0]), history: Array(40).fill(e('noted', 'long words '.repeat(90))) }
  for (const max of [RECORD_MAX, 1000]) { const cut = taskRecord(long, say, { max, fresh: true, of: 8 }); assert.ok(cut.length <= max && cut.endsWith('\n[tr-118]') && cut.includes('#118'), `${cut.length}`) }
})

test('taskRecord: what was asked, the steps with proof, the links and the last events, with the request to check first', () => {
  const say = (k, ...a) => format(k, a), at = (d) => Date.UTC(2026, 11, d, 12)
  const e = (d, by, what, text, more = {}) => ({ at: at(d), by, what, text, ...more })
  const x = aTask('t1', 'parked', 1, { title: 'Partial refunds', status: 'Phase 1 is out.', expects: '',
    steps: [{ title: 'Refund one line', done: true, proof: 'v2.3.0' }, { title: 'Refund the shipping', done: false }],
    links: [{ ref: '#51', url: 'https://github.com/acme/pay/pull/51', state: 'merged', step: 1 }],
    chats: [{ id: 'a', title: 'Refund flow', machine: 'Build server', chat: false }],
    history: [e(9, 'app', 'comment', 'not before the keys', { comment: { ref: 'tc-1', outcome: 'read', state: 'parked' } }), e(8, 'agent', 'reply', 'Phase 1 shipped, two are left'), e(7, 'fact', 'merged', 'PR #51'), e(6, 'person', 'state', 'start with phase 1', { state: 'doing' })] })
  const r = taskRecord(x, say), lines = r.split('\n')
  assert.match(lines[0], /^\[Tasks · tr-t1\]$/)
  assert.equal(lines.at(-1), '[tr-t1]')
  assert.match(r, /may be wrong or old: first tell me whether it is right and what is really left\. Then continue, and only with this task\./)
  assert.match(r, /Task: Partial refunds\nState: Parked/)
  assert.match(r, /What I asked:\n- Dec 6, 2026.* · Me → In progress: “start with phase 1”\n- Dec 9, 2026.* · Me → Parked: “not before the keys”\n/)
  assert.match(r, /Steps, 1 of 2 done:\n- \[x\] Refund one line \(v2\.3\.0\)\n- \[ \] Refund the shipping\n/)
  assert.match(r, /- #51, merged, step 1: https:\/\/github\.com\/acme\/pay\/pull\/51\n/)
  assert.match(r, /Last events:\n- Dec 7, 2026.*: PR #51 merged\n- Dec 8, 2026.* · Agent: “Phase 1 shipped, two are left”/)
  assert.ok(!r.includes('Refund flow') && /Its chats, which may be closed:\n- Refund flow · Build server\n/.test(taskRecord(x, say, { fresh: true })))
  const gone = taskRecord({ ...x, state: 'done', dropped: true, history: [e(10, 'app', 'comment', 'no more of this', { comment: { ref: 'tc-2', outcome: 'read', state: 'done', dropped: true } }), ...x.history] }, say)
  assert.match(gone, /State: Dropped\n[\s\S]* · Me → Dropped: “no more of this”/, 'one given up is not told to the agent as done')
  // The most a task can hold still fits, and says what it leaves out.
  const words = 'refunds '.repeat(300), big = { ...x, title: words, status: words, expects: words, steps: Array.from({ length: 30 }, (_, i) => ({ title: words, done: i < 12, proof: words })),
    links: Array.from({ length: 12 }, (_, i) => ({ ref: `#${i}`, url: `https://github.com/acme/pay/pull/${i}`, state: 'open', step: 1 })), chats: Array.from({ length: 9 }, () => ({ title: words, machine: words })),
    history: Array.from({ length: 60 }, (_, i) => e(9, i % 2 ? 'person' : 'agent', 'state', words, { state: 'doing' })) }
  for (const fresh of [false, true]) {
    const long = taskRecord(big, say, { fresh })
    assert.ok(long.length <= RECORD_MAX && /and \d+ more/.test(long) && long.endsWith('\n\n[tr-t1]') && !/refund…|refun…/.test(long), `${long.length}`)
  }
  assert.equal(cutWords('the shipping alone', 13), 'the shipping…')
  assert.equal(cutWords('the shipping alo…', 300), 'the shipping…', 'a quote the list had cut in a word')
})

// Caught: a message with several tasks grows past its limit, loses the lines that tie it to one, or is sent with a record of nothing;
// what was sent, or lay in an old draft, no longer comes back as his words and the tasks.
import { RECORD_MIN, TASKS_MESSAGE_MAX, cutRecord, joinMessages, fitRecords, splitRecords } from './lib.js'
test('several tasks on a message: the records share its size, and it reads back as his words and the tasks', () => {
  const words = 'refunds '.repeat(300), say = (k, ...a) => format(k, a)
  const task = (id, w) => aTask(id, 'doing', 1, { title: `${id}: ${w}`, status: w, expects: w, steps: [{ title: w, done: false }, { title: w, done: true, proof: w }], links: [{ ref: w, url: `https://a.b/${id}`, state: 'open' }],
    chats: Array.from({ length: 9 }, () => ({ title: words, machine: words })), history: Array.from({ length: 20 }, () => ({ at: 1, by: 'person', what: 'state', state: 'doing', text: w })) })
  const make = (said, tasks) => fitRecords(said, tasks.length, (i, max) => taskRecord(tasks[i], say, { max, n: i, of: tasks.length, fresh: true }))
  for (const n of [2, 3, 5, 8]) {
    const tasks = Array.from({ length: n }, (_, i) => task(`t${i}`, words)), text = ['two  words\n\n```\n  code\n```', ...make('two  words\n\n```\n  code\n```', tasks)].join('\n\n'), back = splitRecords(text)
    assert.ok(text.length <= TASKS_MESSAGE_MAX, `${n}: ${text.length}`)
    assert.equal(back.text, 'two  words\n\n```\n  code\n```')
    assert.deepEqual(back.records.map((r) => [r.id, r.title.startsWith(r.id), r.state]), tasks.map((x) => [x.id, true, 'In progress']))
  }
  // A short one leaves its room to the long ones.
  const [a, b, c] = make('', [task('a', 'x'), task('b', words), task('c', words)])
  assert.ok(a.length < 1500 && b.length > 2500 && c.length > 2500, `${[a, b, c].map((r) => r.length)}`)
  assert.equal(make('x'.repeat(TASKS_MESSAGE_MAX - 2 * RECORD_MIN), [task('a', words), task('b', words)]), null)
  assert.equal(make('x'.repeat(20000), [task('a', words)]).length, 1, 'one alone goes whatever the words')
  // His words around one, as an old draft has them; a message cut on its way; one with none is left as it is.
  assert.deepEqual(splitRecords(`before\n\n${a}\n\nafter`).text, 'before\n\nafter')
  assert.equal(splitRecords(a.slice(0, 400)).records[0].id, 'a')
  assert.deepEqual(splitRecords(' no [Tasks · tr-x] here '), { text: ' no [Tasks · tr-x] here ', records: [] })
  // Saved messages sent as one: in order, and a task or a file on two of them once, also when one has the record in its words.
  const card = (task) => ({ task, name: task, text: '' }), file = { path: '/s/a.png', name: 'a.png', image: true }
  assert.deepEqual(joinMessages([{ text: '> quoted\n\nfirst\n', attach: [card('a'), file, card('b')] }, { text: '', attach: [card('b')] }, { text: `second\n\n${a}`, attach: [file] }, { text: a, attach: [] }]),
    { text: `> quoted\n\nfirst\n\nsecond\n\n${a}`, attach: [file, card('b')] })
  const cut = cutRecord(b, 1000)
  assert.ok(cut.length <= 1000 && splitRecords(cut).records[0].text === cut && cut.endsWith('\n[tr-b]'))
})

// Caught: a task that went on in a new chat can't be resumed once its first chat is closed, or Resume goes back to the wrong one.
test('resumeChat: the chat at work, else the one that last moved the task, else the one it was asked in', () => {
  const chat = (id, role, more = {}) => ({ id, role, chat: true, ...more }), of = (chats, moved = []) => resumeChat({ chats, history: moved.map((chat) => ({ chat })) })?.id
  const asked = chat('a', 'asked'), gone = chat('a', 'asked', { chat: false }), next = chat('n', 'works')
  assert.equal(of([gone, next], ['a']), 'n', 'the first chat closed')
  assert.equal(of([asked, next], ['n', 'a']), 'n')
  assert.equal(of([asked, next], ['a', 'n']), 'a', 'a worker that reported back')
  assert.equal(of([asked, { ...next, waiting: 1 }], ['a']), 'n')
  assert.equal(of([asked, { ...next, working: true }, chat('m', 'works', { waiting: 1 })], ['a']), 'a', 'two at work: the one that has the whole')
  assert.equal(of([asked, chat('q', 'consulted')]), 'a')
  assert.equal(of([gone, { ...next, chat: false }], ['a']), undefined)
})

test('taskEventWords: a quote with who and what it changed, a fact, a correction by hand', () => {
  const w = (e) => { const { main, sub } = taskEventWords(e, (k, ...a) => format(k, a)); return `${main} | ${sub}` }
  assert.equal(w({ by: 'person', what: 'state', state: 'parked', text: 'not now' }), '“not now” | You · Moved to Parked')
  assert.equal(w({ by: 'fact', what: 'merged', text: 'PR #20' }), 'PR #20 merged | ')
  assert.equal(w({ by: 'mail', what: 'failed', text: 'Totals' }), 'Worker “Totals” failed | Another agent')
  assert.equal(w({ by: 'fact', what: 'stopped', text: '' }), 'A worker was stopped | ')
  assert.equal(w({ by: 'fact', what: 'step', step: 'Phase 1', text: 'PR #20' }), 'PR #20 | Step done: Phase 1')
  assert.equal(w({ by: 'app', what: 'state', state: 'done', text: '' }), 'Moved to Done | You, by hand')
  assert.equal(w({ by: 'app', what: 'step', state: 'todo', step: 'Phase 1', text: '' }), 'Step reopened: Phase 1 | You, by hand')
  assert.equal(w({ by: 'import', what: 'imported', text: '' }), 'Added from a list | Imported')
})

test('taskOfHash', () => {
  assert.equal(taskOfHash('#task=t%2F1'), 't/1')
  assert.equal(taskOfHash('#task='), null)
  assert.equal(taskOfHash('#task=%E0%A4%A'), null)
  assert.equal(taskOfHash('#chat=x'), null)
})

// MARK: Orca mobile 0.0.89

import { chatPeople, cliNeeds, cliRuns } from './lib.js'

test('a chat app\'s tags read as names, only in a chat somebody wrote in through one', () => {
  const people = chatPeople({ askers: [{ id: 'U1', name: 'Ana <b>' }, { id: 'U2' }], items: new Map([['a', { asker: { id: 'U2', name: 'Bruno' } }], ['b', { asker: { id: 'U1' } }]]) })
  const words = (s, o = { people }) => markdown(s, o).replace(/<\/?(?:span|p|code)[^>]*>/g, '')
  assert.equal(words('<@U1> and <@U2>: see <#C9|general>, <!here>, <@U7>, <@U8|c@d.com>'), '@Ana &lt;b&gt; and @Bruno: see #general, @here, @user, @c@d.com')
  assert.equal(words('`<@U1>` and <@Injectable>'), '&lt;@U1&gt; and &lt;@Injectable&gt;', 'code and other text stay as written')
  assert.equal(words('<@U1>', { people: new Map() }), '&lt;@U1&gt;')
})

test('a hook that sent the agent back shows between the reply before it and the last one', () => {
  const it = (id, seq, o) => ({ id, seq, idx: 0, at: seq, rev: 1, turn: 't', ...o })
  const rows = chatRows([{ id: 't', kind: 'turn', seq: 0, idx: 0, state: 'completed' }, it('a', 1, { kind: 'message', role: 'assistant', text: 'Done.' }),
    it('h', 2, { kind: 'status', notice: 'hook', text: 'Run the tests.', replyEnd: true }), it('c', 3, { kind: 'tool-call', name: 'Bash', state: 'completed' }), it('b', 4, { kind: 'message', role: 'assistant', text: 'They pass.' })])
  assert.deepEqual(rows.map((r) => r.id), ['t:steps', 'a', 'h', 'b'])
})

test('a turn that ends on a failed call shows it under the words; one it got over, or a stop, stays in the steps', () => {
  const call = (id, seq, o) => ({ id, seq, idx: 0, at: seq, rev: 1, turn: 't', kind: 'tool-call', name: 'Bash', state: 'completed', ...o }), failed = { state: 'failed' }
  const said = { id: 'a', seq: 1, idx: 0, at: 1, rev: 1, turn: 't', kind: 'message', role: 'assistant', text: 'Waiting for the checks.' }
  const ids = (turn, ...items) => chatRows([{ id: 't', kind: 'turn', seq: 0, idx: 0, state: 'completed', ...turn }, ...items]).map((r) => r.id).join()
  assert.equal(ids({}, said, call('x', 2), call('y', 3, failed)), 't:steps,a,t:failed')
  assert.equal(ids({}, said, call('x', 2, failed), call('y', 3)), 't:steps,a', 'a later call worked')
  assert.equal(ids({}, call('x', 1, failed), { ...said, seq: 2 }), 't:steps,a', 'the agent spoke after it')
  assert.equal(ids({ outcome: 'cancellation' }, said, call('y', 3, failed)), 't:steps,a', 'the person stopped it')
  assert.equal(ids({ state: 'running' }, said, call('y', 3, failed)), 't:steps,a', 'it may still get over it')
})

test('why the agent could not start leaves the chat once it has run again', () => {
  const fail = (id, seq) => ({ id, seq, idx: 0, at: seq, rev: 1, kind: 'status', text: 'Claude did not start.', startFailed: true }), turn = { id: 't', kind: 'turn', seq: 5, idx: 0, state: 'running' }
  const notes = (...items) => chatRows(items).filter((r) => r.kind === 'note').map((r) => r.id).join()
  assert.equal(notes(fail('f1', 1), fail('f2', 2)), 'f2')
  assert.equal(notes(fail('f1', 1), turn), '')
  assert.equal(notes(turn, fail('f3', 9)), 'f3')
})

test('a CLI too old: what the list lacks, and when an update helps', () => {
  const cli = { installed: '2.1.9', latest: '2.1.290', models: [{ id: 'x', name: 'X', minVersion: '2.1.90' }, { id: 'y', name: 'Y', minVersion: '2.1.290' }, { id: 'z', name: 'Z', minVersion: '3.0.0' }] }
  assert.deepEqual(cliNeeds(cli, [{ value: 'z' }]), { names: 'X, Y', version: '2.1.290' })
  assert.equal(cliNeeds(cli, [{ value: 'x' }, { value: 'y' }, { value: 'z' }]), null)
  assert.deepEqual(cliRuns({ needs: '2.1.280' }, cli), { updated: false, offered: true })
  assert.deepEqual(cliRuns({ needs: '2.1.300' }, cli), { updated: false, offered: false }, 'the latest is too old as well')
  assert.deepEqual(cliRuns({ has: '0.170.0' }, { installed: '0.172.0' }), { updated: true, offered: false })
})

test('what Claude says before a question, or first after a steered message, stays in sight once the turn has its answer', () => {
  let n = 0
  const it = (id, kind, o) => ({ id, kind, seq: ++n, idx: 0, at: n, rev: 1, turn: 't', ...o }), said = (id) => it(id, 'message', { role: 'reasoning', narration: true, text: id })
  const items = [it('t', 'turn', { state: 'completed', turn: undefined }), said('early'), it('c1', 'tool-call', { name: 'Bash', state: 'completed' }), said('lead'), it('ask', 'tool-call', { name: 'AskUserQuestion', state: 'completed' }),
    it('q', 'question', { resolution: 'resolved' }), it('steer', 'message', { role: 'user', text: 'And this?' }), said('answer'), it('c2', 'tool-call', { name: 'Bash', state: 'completed' }), said('more'), it('end', 'message', { role: 'assistant', text: 'Done.' })]
  const ids = chatRows(items).map((r) => r.id)
  assert.ok(ids.indexOf('lead') >= 0 && ids.indexOf('lead') < ids.indexOf('q'), ids.join())
  assert.ok(ids.indexOf('steer') < ids.indexOf('answer') && ids.indexOf('answer') < ids.indexOf('end'), ids.join())
  assert.ok(!ids.includes('more'), 'the rest folds into the steps')
})
