// WCAG contrast of the phone PWA's grouped surfaces (sheets and Settings), light and dark, read from
// linux/web/style.css: text on the colour behind the groups and on the group (AA: 4.5 for text), and how far the group
// and its hairline stand from what they sit on. `node linux/tools/check-contrast.mjs` (exits 1 when text fails AA).
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const css = fs.readFileSync(path.join(path.dirname(fileURLToPath(import.meta.url)), '../web/style.css'), 'utf8')
const vars = (sel) => Object.fromEntries([...css.match(new RegExp(`^${sel.replace('.', '\\.')} \\{([^}]*)\\}`, 'm'))[1].matchAll(/--([\w-]+):\s*(#[0-9a-f]{6})/gi)].map((m) => [m[1], m[2]]))
const light = vars(':root'), dark = { ...light, ...vars(':root.dark') }

const lum = (hex) => {
  const c = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255).map((v) => v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4)
  return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
}
const ratio = (a, b) => { const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05) }

let failed = 0
for (const [mode, v] of [['light', light], ['dark', dark]]) {
  console.log(`${mode}: behind the groups ${v['group-back']}, group ${v.group}, hairline ${v.hairline}`)
  for (const bg of ['group-back', 'group']) {
    for (const fg of ['fg', 'muted-fg', 'failed', 'unread']) {
      const r = ratio(v[fg], v[bg])
      if (r < 4.5) failed++
      console.log(`  ${r >= 4.5 ? 'ok  ' : 'FAIL'} --${fg} on --${bg}: ${r.toFixed(2)}`)
    }
  }
  console.log(`  group against behind: ${ratio(v.group, v['group-back']).toFixed(2)}; hairline against the group: ${ratio(v.hairline, v.group).toFixed(2)}, against behind: ${ratio(v.hairline, v['group-back']).toFixed(2)}`)
}
process.exit(failed ? 1 : 0)
