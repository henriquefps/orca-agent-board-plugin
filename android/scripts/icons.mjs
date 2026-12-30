#!/usr/bin/env node
// Writes android/icons (git-ignored; app/build.gradle.kts adds it to the build): for each bot of this computer's board, a
// name of its window's component (BotWindow.kt) with the bot's picture as its icon, drawn as `Chat.picture` draws it. An
// emoji or a letter gets none: the phone's fonts are not here.
//   node android/scripts/icons.mjs    asks the engine that serves the phone; run by build.sh
// AGENT_BOARD_OWNER and AGENT_BOARD_PORT come from the environment, else from serve.env (engine/phone-setup.sh). It prints
// counts only.
import { createHash } from 'node:crypto'
import { copyFileSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { homedir } from 'node:os'
import { join, resolve } from 'node:path'

const android = resolve(import.meta.dirname, '..'), out = join(android, 'icons'), res = join(out, 'res')
rmSync(out, { recursive: true, force: true })

const conf = process.platform === 'darwin' ? join(homedir(), 'Library/Application Support', process.env.AGENT_BOARD_NAME || 'agent-board')
  : join(process.env.XDG_CONFIG_HOME || join(homedir(), '.config'), 'agent-board')
const env = { ...process.env }
if (!env.AGENT_BOARD_PORT && existsSync(join(conf, 'serve.env'))) {
  for (const l of readFileSync(join(conf, 'serve.env'), 'utf8').split('\n')) if (l.includes('=')) env[l.slice(0, l.indexOf('='))] = l.slice(l.indexOf('=') + 1)
}
const { AGENT_BOARD_OWNER: owner, AGENT_BOARD_PORT: port } = env
if (!owner || !port) { console.log("icons.mjs: this computer serves no phone: no bot's icon in this build"); process.exit() }

const at = `127.0.0.1:${port}`, headers = { 'Tailscale-User-Login': owner, Origin: `https://${at}` }
// Without its answer an update would take away the icons the phones have.
const fail = () => { console.error(`icons.mjs: the engine on port ${port} did not give its board; start it and build again`); process.exit(1) }
const timer = setTimeout(fail, 30_000)
const state = await new Promise((done) => {
  const s = new WebSocket(`ws://${at}/ws`, { headers }), all = {}
  s.onopen = () => s.send(JSON.stringify({ type: 'client.hello', view: null }))
  s.onclose = fail
  s.onmessage = (e) => {
    const m = JSON.parse(e.data)
    if (m.type !== 'state') return
    Object.assign(all, m)
    if (all.board?.loaded && all.bots) { s.onclose = null; s.close(); done(all) }
  }
})
clearTimeout(timer)

mkdirSync(join(res, 'drawable-nodpi'), { recursive: true })
mkdirSync(join(res, 'mipmap-anydpi'))
mkdirSync(join(res, 'values'))
const write = (path, xml) => writeFileSync(join(out, path), `<?xml version="1.0" encoding="utf-8"?>\n${xml}\n`)
const ns = 'xmlns:android="http://schemas.android.com/apk/res/android"'
const drawn = new Set()

/** The icon of a picture, by the name `Chat.icon` gives it on the phone; null when it has none. */
async function icon(v) {
  let key, layers, back
  if (v.kind === 'image') {
    key = v.path?.match(/([0-9a-f]{16})\.png$/)?.[1]
    if (!key || drawn.has(key)) return key
    const r = await fetch(`http://${at}/avatars/${key}.png`, { headers })
    const b = r.ok ? Buffer.from(await r.arrayBuffer()) : Buffer.alloc(0)
    // The computers take other formats under that name; aapt goes by the extension.
    const ext = { '89504e47': 'png', '52494646': 'webp', 'ffd8ffe0': 'jpg', 'ffd8ffe1': 'jpg' }[b.toString('hex', 0, 4)]
    if (!ext) return null
    writeFileSync(join(res, `drawable-nodpi/bot_${key}.${ext}`), b)
    layers = [`bot_${key}`]
    back = '@color/picture_back'
  } else if (v.kind === 'mascot' && /^[A-Z0-9]+$/.test(v.mascot) && /^#[0-9a-f]{6}$/i.test(v.tile)) {
    key = `${v.mascot}_${v.tile.slice(1)}`.toLowerCase()
    if (drawn.has(key)) return key
    layers = [...(v.rim ? [`${v.mascot}-rim`] : []), v.mascot].map((file) => {
      const name = `mascot_${file.toLowerCase().replace('-', '_')}`
      copyFileSync(join(android, `app/src/main/assets/mascots/${file}.webp`), join(res, `drawable-nodpi/${name}.webp`))
      return name
    })
    back = `@color/bot_${key}`
    write(`res/values/bot_${key}.xml`, `<resources><color name="bot_${key}">${v.tile}</color></resources>`)
  } else return null
  // The part every mask shows: 144 of 216, as in Chat.kt.
  write(`res/mipmap-anydpi/bot_${key}.xml`, `<adaptive-icon ${ns}>
    <background android:drawable="${back}" />
    <foreground><inset android:inset="16.6667%"><layer-list>${layers.map((l) => `<item android:drawable="@drawable/${l}" />`).join('')}</layer-list></inset></foreground>
</adaptive-icon>`)
  drawn.add(key)
  return key
}

const aliases = []
for (const b of state.bots.bots) {
  const key = await icon(b.avatar)
  if (key) aliases.push(`<activity-alias android:name="dev.hfps.orcaagents.BotWindow_${createHash('sha256').update(b.id).digest('hex').slice(0, 16)}_${key}" android:targetActivity="dev.hfps.orcaagents.BotWindow" android:exported="false" android:icon="@mipmap/bot_${key}" />`)
}
// In an order of its own: build.sh compares this file to know whether the phones need the new build.
write('AndroidManifest.xml', `<manifest ${ns}>\n<application>\n${aliases.sort().join('\n')}\n</application>\n</manifest>`)
const away = state.machines?.hosts?.filter((h) => h.state !== 'online').length
console.log(`icons.mjs: ${aliases.length} of ${state.bots.bots.length} bots have an icon in this build${away ? `; ${away} computers were not online, and bots the board does not show are not counted` : ''}`)
