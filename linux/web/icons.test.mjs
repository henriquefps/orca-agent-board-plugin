// The generated icon files follow icons.txt, and every icon name the web and Qt apps spell out has a glyph (the Mac
// app's names are enum cases: its compiler does that). CI also regenerates PhosphorIcons.swift. node --test linux/web
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync, readdirSync } from 'node:fs'
import { paths } from './phosphor.js'

const file = (p) => new URL(`../../${p}`, import.meta.url)
const read = (p) => readFileSync(file(p), 'utf8')

test('the three generated files hold exactly the icons in icons.txt', () => {
  const listed = read('mac/scripts/icons/icons.txt').split('\n').map((l) => l.split('#')[0].trim()).filter(Boolean)
  const camel = (n) => n.replace(/-(.)/g, (_, c) => c.toUpperCase())
  const swift = read('mac/Sources/AgentBoard/Theme/PhosphorIcons.swift')
  assert.deepEqual([...swift.matchAll(/^ {4}case (\w+)(?: = "([\w-]+)")?$/gm)].map((m) => m[2] ?? m[1]), listed)
  assert.deepEqual([...swift.matchAll(/case \.(\w+):/g)].map((m) => m[1]), listed.map(camel))
  // qml/Phosphor.js and web/phosphor.js, byte for byte.
  execFileSync('python3', [file('linux/app/tools/gen-phosphor.py').pathname, '--check'], { stdio: 'pipe' })
})

/** The expression at `from`, up to the `,` `)` `}` `;` or line end that closes it. */
function expression(src, from) {
  let depth = 0, i = from
  for (; i < src.length; i++) {
    const c = src[i]
    if ('([{'.includes(c)) depth++
    else if (')]}'.includes(c)) { if (!depth--) break }
    else if (!depth && (c === ',' || c === ';' || (c === '\n' && !/^\s*[?:]/.test(src.slice(i + 1))))) break
  }
  return src.slice(from, i)
}
/** The names an expression can give: its string literals, but not the ones it only compares with. */
const literals = (e) => [...e.replace(/[!=]==?\s*(['"])[^'"]*\1/g, '').matchAll(/(['"])([a-z0-9]+(?:-[a-z0-9]+)*)\1/g)].map((m) => m[2])

// Where each app writes icon names. A new way of naming one needs its pattern here.
const WEB = {
  calls: [/\bicon\(/g, /\bicon: /g, /\bconst ic = /g],
  tables: [/_ICON = \{([^}]*)\}/g, /\[('[a-z-]+'), 'c-/g, /\['\w+', ('(?!c-)[a-z-]+'), '[A-Z]/g],
}
const QML = {
  calls: [/\bPIcon \{[^{}]*?\bname: /g, /\bicon: /g, /\bproperty string icon: /g],
  tables: [/\breturn ("[a-z-]+")/g, /\[("[a-z-]+"), Theme\./g],
}

function used(dir, ext, { calls, tables }) {
  const out = new Map()
  for (const f of readdirSync(file(dir)).filter((f) => f.endsWith(ext) && !/phosphor\.js|\.test\./i.test(f))) {
    const src = read(`${dir}/${f}`)
    const found = [...calls.flatMap((re) => [...src.matchAll(re)].map((m) => expression(src, m.index + m[0].length))),
      ...tables.flatMap((re) => [...src.matchAll(re)].map((m) => m[1]))]
    for (const name of found.flatMap(literals)) out.set(name, `${dir}/${f}`)
  }
  return out
}

for (const [app, dir, ext, how, some] of [
  ['web', 'linux/web', '.js', WEB, ['arrow-elbow-down-left', 'hand-palm', 'kanban', 'signpost', 'git-merge']],
  ['Qt', 'linux/app/qml', '.qml', QML, ['magnifying-glass', 'hand-palm', 'signpost', 'link-break', 'broom']],
]) test(`every icon name the ${app} app uses has a glyph`, () => {
  const names = used(dir, ext, how)
  for (const n of some) assert.ok(names.has(n), `the scan no longer sees ${n}`)
  assert.deepEqual([...names].filter(([n]) => !paths[n]), [])
})
