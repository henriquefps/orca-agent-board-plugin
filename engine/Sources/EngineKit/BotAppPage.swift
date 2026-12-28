import Crypto
import Foundation

// A page of a bot's app (docs/bot-apps.md): a Custom block's, or the one that is the whole app. The bot wrote it, and it is drawn in a sandboxed frame. Its policy lets nothing
// load, and lets only its own scripts run: each by its hash, after a line that takes WebRTC away, the one way out a policy
// does not close. A script this file does not recognise has no hash and does not run.

enum BotAppPage {
    static let maxScripts = 20
    static func named(_ s: String) -> Bool { s.range(of: #"^[A-Za-z0-9_-]{1,40}\.html$"#, options: .regularExpression) != nil }

    private static let script = try! NSRegularExpression(pattern: #"(<script\b([^>]*)>)(.*?)</script\s*>"#, options: [.caseInsensitive, .dotMatchesLineSeparators])
    /// A script the browser would run, not a block of data.
    private static func runs(_ attributes: String) -> Bool {
        attributes.range(of: #"\btype\s*="#, options: [.regularExpression, .caseInsensitive]) == nil
            || attributes.range(of: #"\btype\s*=\s*["']?(module|text/javascript|application/javascript)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// What in a page would silently not work.
    static func problems(_ html: String) -> [String] {
        let s = html as NSString, all = NSRange(location: 0, length: s.length)
        let scripts = script.matches(in: html, range: all)
        var out: [String] = []
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        if scripts.count > maxScripts { out.append("has more than \(maxScripts) scripts.") }
        if scripts.contains(where: { has(s.substring(with: $0.range(at: 2)), #"\bsrc\s*="#) }) { out.append("loads a script with \"src\"; write the script in the page.") }
        let markup = script.stringByReplacingMatches(in: html, range: all, withTemplate: "")
        if has(markup, #"<[a-z][^>]*\son[a-z]+\s*="#) { out.append("has a handler in an attribute (\"onclick=…\"), which does not run; use addEventListener in a script.") }
        if has(markup, #"<(link|iframe|frame|object|embed|base|form)\b"#) { out.append("has a <link>, <iframe>, <object>, <embed>, <base> or <form>, which a Custom page can't use.") }
        if has(markup, #"\b(src|href)\s*=\s*["']?\s*(https?:)?//"#) { out.append("points outside (\"src\" or \"href\" with an address); nothing loads and no link opens there. Put images in the page as data: addresses.") }
        return out
    }

    private static let alone = "delete globalThis.RTCPeerConnection;delete globalThis.webkitRTCPeerConnection;"
    /// `orca.data`, `orca.onData(fn)` and `orca.ask(item)`; its height, and that it broke, to the app. The data comes as a message, never as markup.
    private static let bridge = alone + "(()=>{let d=null,ok=true;const f=[],tell=(m)=>parent.postMessage(m,'*'),bad=()=>{ok=false;tell({type:'bot-page-failed'})},give=(fn)=>{try{fn(d)}catch(e){bad();throw e}};"
        + "Object.defineProperty(window,'orca',{value:Object.freeze({get data(){return d},onData(fn){f.push(fn);if(d)give(fn)},ask(item){tell({type:'bot-page-ask',item:String(item)})}})});"
        + "addEventListener('error',()=>{if(!d)bad()});"
        + "addEventListener('message',(e)=>{if(e.source!==parent||!e.data||e.data.type!=='bot-page-data')return;d=e.data.data;f.forEach(give)});"
        + "addEventListener('load',()=>{if(!ok)return;const b=document.body,r=document.createRange(),s=()=>{r.selectNodeContents(b);tell({type:'bot-page-size',height:Math.ceil(Math.max(r.getBoundingClientRect().bottom,b.getBoundingClientRect().bottom)+scrollY)})};s();new ResizeObserver(s).observe(b)})})()"

    /// The bridge of a page that is the whole app: what format.md tells of `orca`. The phone (web/botpage.js) starts it with the data,
    /// the fonts and where the owner is; what a page redraws when its data changes keeps the scroll and the field in use, by their ids.
    private static let wholeBridge = alone + #"""
    (() => {
      let data = null, names = [], decided = {}, screen = '', memory = {}, live = false, ok = true, n = 0
      const on = { data: [], screen: [], part: [], button: [], done: [] }, parts = new Map(), calls = new Map(), root = document.documentElement
      const tell = (m) => parent.postMessage(m, '*'), bad = () => { ok = false; tell({ type: 'bot-page-failed' }) }
      const give = (fns, ...a) => { for (const f of fns) try { f(...a) } catch (e) { bad(); throw e } }
      const call = (kind, m) => new Promise((done, fail) => { calls.set(++n, { done, fail }); tell({ ...m, type: 'bot-page-call', call: n, kind }) })
      const look = (m) => {
        root.classList.toggle('dark', m.dark); root.classList.toggle('light', !m.dark); root.toggleAttribute('data-keyboard', !!m.keyboard)
        root.style.setProperty('--safe-bottom', (m.safe || 0) + 'px')
      }
      const keep = (run) => {
        const a = document.activeElement, field = a?.id && 'value' in a ? [a.id, a.value, a.selectionStart, a.selectionEnd] : null, y = scrollY
        const tops = [...document.querySelectorAll('[id]')].filter((e) => e.scrollTop || e.scrollLeft).map((e) => [e.id, e.scrollTop, e.scrollLeft])
        run()
        for (const [id, top, left] of tops) { const e = document.getElementById(id); if (e) { e.scrollTop = top; e.scrollLeft = left } }
        scrollTo(0, y)
        const e = field && document.getElementById(field[0])
        if (e && e !== document.activeElement) { e.value = field[1]; e.focus({ preventScroll: true }); try { e.setSelectionRange(field[2], field[3]) } catch {} }
      }
      const listen = (list, now) => (fn) => { list.push(fn); if (live && now) give([fn], now()) }
      Object.defineProperty(window, 'orca', { value: Object.freeze({
        get data() { return data }, get parts() { return [...names] }, get decided() { return decided }, get screen() { return screen }, get memory() { return memory },
        onData: listen(on.data, () => data), onScreen: listen(on.screen, () => screen), onPart: listen(on.part), onButton: listen(on.button), onDone: listen(on.done),
        part(name) {
          name = String(name)
          if (!names.includes(name)) return Promise.resolve(null)
          if (!parts.has(name)) { const p = call('part', { name }); parts.set(name, p); p.catch(() => parts.delete(name)) }
          return parts.get(name)
        },
        go(to, o) { screen = String(to ?? '').slice(0, 200); tell({ type: 'bot-page-go', screen, replace: !!o?.replace }); give(on.screen, screen) },
        back() { tell({ type: 'bot-page-back' }) },
        bar(o) { tell({ type: 'bot-page-bar', title: o?.title, buttons: o?.buttons }) },
        request: (name, params) => call('request', { name: String(name), params: params || {} }),
        open: (url) => call('open', { name: String(url) }),
        remember(o) { memory = JSON.parse(JSON.stringify(o ?? {})); tell({ type: 'bot-page-memory', memory }) },
        ask(item) { tell({ type: 'bot-page-ask', item: String(item) }) }, openList() { tell({ type: 'bot-page-list' }) },
      }) })
      addEventListener('error', () => { if (!live) bad() })
      addEventListener('input', () => tell({ type: 'bot-page-typed' }), { capture: true, once: true })
      addEventListener('message', async (e) => {
        const m = e.data
        if (e.source !== parent || !m) return
        switch (m.type) {
          case 'bot-page-start':
            root.lang ||= m.lang; look(m)
            await Promise.all((m.fonts || []).map(([weight, bytes]) => new FontFace('Inter', bytes, { weight }).load().then((f) => document.fonts.add(f), () => {})))
            data = m.data; names = m.parts; decided = m.decided || {}; screen = m.screen; memory = m.memory; live = true
            give(on.data, data); give(on.screen, screen)
            return tell({ type: 'bot-page-live' })
          case 'bot-page-data':
            data = m.data; names = m.parts; decided = m.decided || {}
            for (const [k, v] of m.changed) if (v === null) parts.delete(k); else parts.set(k, Promise.resolve(v))
            return keep(() => { for (const [k, v] of m.changed) give(on.part, k, v); give(on.data, data) })
          case 'bot-page-screen': screen = m.screen; return give(on.screen, screen)
          case 'bot-page-look': return look(m)
          case 'bot-page-button': return on.button.forEach((f) => f(m.button))
          case 'bot-page-done': return on.done.forEach((f) => f(m.name, m.params, m.result))
          case 'bot-page-answer': {
            const c = calls.get(m.call)
            calls.delete(m.call)
            if (m.error) c?.fail(Object.assign(new Error(m.error.message), { code: m.error.code })); else c?.done(m.value)
          }
        }
      })
      // The keyboard came up: the field stays in sight.
      addEventListener('resize', () => { const a = document.activeElement; if (a && a !== document.body) a.scrollIntoView({ block: 'nearest' }) })
      addEventListener('load', () => { if (ok) tell({ type: 'bot-page-ready' }) })
    })()
    """#

    // The app's own colours (web/style.css).
    private static let light = "--background:#ffffff;--foreground:#0a0a0a;--muted:#ebebeb;--muted-foreground:#606060;--border:#d9d9d9;--attention:#b23a0a;--progress:#8a5300;--good:#006045;--bad:#b91c1c;--series-1:#257de0;--series-2:#f47230"
    private static let dark = "--background:#1e1e1e;--foreground:#f0f0f0;--muted:#262626;--muted-foreground:#acacac;--border:#333333;--attention:#fdba74;--progress:#facc15;--good:#00d294;--bad:#f87171;--series-1:#338ced;--series-2:#e76624"

    /// The page as the frame gets it, and its policy. `whole`: the page is the whole app, with its own bridge and a theme that changes under it.
    static func document(_ html: String, dark: Bool, whole: Bool = false) -> (body: String, csp: String) {
        let bridge = whole ? wholeBridge : bridge
        // As the browser reads it: the hashes are of the text it sees.
        let page = html.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var hashes = [hash(bridge)], out = "", at = 0
        let s = page as NSString
        for m in script.matches(in: page, range: NSRange(location: 0, length: s.length)) where runs(s.substring(with: m.range(at: 2))) {
            let code = alone + s.substring(with: m.range(at: 3))
            hashes.append(hash(code))
            out += s.substring(with: NSRange(location: at, length: m.range.location - at)) + s.substring(with: m.range(at: 1)) + code + "</script>"
            at = NSMaxRange(m.range)
        }
        out += s.substring(from: at)
        let theme = dark ? Self.dark : light
        let head = whole ? "<!doctype html><html class=\"\(dark ? "dark" : "light")\"><meta charset=\"utf-8\"><style>"
            + ":root{\(light);--behind:#f0f0f0;--primary:#171717;--primary-foreground:#fafafa;--link:#1d4ed8;--safe-bottom:0px;color-scheme:light}"
            + ":root.dark{\(Self.dark);--behind:#0a0a0a;--primary:#e5e5e5;--primary-foreground:#171717;--link:#60a5fa;color-scheme:dark}*{box-sizing:border-box}"
            + "html,body{height:100%}html{background:var(--behind);color:var(--foreground);font:400 15px/1.4 Inter,system-ui,sans-serif;-webkit-text-size-adjust:100%;-webkit-tap-highlight-color:transparent}body{margin:0;overflow-wrap:anywhere}"
            + "button,input,textarea,select{font:inherit;color:inherit}button{touch-action:manipulation}input,textarea,select{font-size:max(16px,1em)!important}</style><script>\(bridge)</script>"
            : "<!doctype html><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width\"><style>:root{\(theme);color-scheme:\(dark ? "dark" : "light")}*{box-sizing:border-box}"
            + "html{background:var(--background);color:var(--foreground);font:400 14px/1.4 Inter,system-ui,sans-serif;-webkit-text-size-adjust:100%}body{margin:0;padding:0 14px 12px;overflow-wrap:anywhere}button{font:inherit;color:inherit}</style><script>\(bridge)</script>"
        let csp = "sandbox allow-scripts; default-src 'none'; script-src \(hashes.joined(separator: " ")); style-src 'unsafe-inline'; img-src data:; font-src data:; "
            + "form-action 'none'; base-uri 'none'; frame-ancestors 'self'"
        return (head + out, csp)
    }

    private static func hash(_ s: String) -> String { "'sha256-\(Data(SHA256.hash(data: Data(s.utf8))).base64EncodedString())'" }
}
