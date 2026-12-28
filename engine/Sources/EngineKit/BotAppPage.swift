import Crypto
import Foundation

// A bot app's Custom block (docs/bot-apps.md, "Custom pages"): a page the bot wrote, drawn in a sandboxed frame. Its policy lets nothing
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

    /// The page as the frame gets it, and its policy.
    static func document(_ html: String, dark: Bool) -> (body: String, csp: String) {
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
        // The app's own colours (web/style.css).
        let theme = dark
            ? "--background:#1e1e1e;--foreground:#f0f0f0;--muted:#262626;--muted-foreground:#acacac;--border:#333333;--attention:#fdba74;--progress:#facc15;--good:#00d294;--bad:#f87171;--series-1:#338ced;--series-2:#e76624"
            : "--background:#ffffff;--foreground:#0a0a0a;--muted:#ebebeb;--muted-foreground:#606060;--border:#d9d9d9;--attention:#b23a0a;--progress:#8a5300;--good:#006045;--bad:#b91c1c;--series-1:#257de0;--series-2:#f47230"
        let head = "<!doctype html><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width\"><style>:root{\(theme);color-scheme:\(dark ? "dark" : "light")}*{box-sizing:border-box}"
            + "html{background:var(--background);color:var(--foreground);font:400 14px/1.4 Inter,system-ui,sans-serif;-webkit-text-size-adjust:100%}body{margin:0;padding:0 14px 12px;overflow-wrap:anywhere}button{font:inherit;color:inherit}</style><script>\(bridge)</script>"
        let csp = "sandbox allow-scripts; default-src 'none'; script-src \(hashes.joined(separator: " ")); style-src 'unsafe-inline'; img-src data:; font-src data:; "
            + "form-action 'none'; base-uri 'none'; frame-ancestors 'self'"
        return (head + out, csp)
    }

    private static func hash(_ s: String) -> String { "'sha256-\(Data(SHA256.hash(data: Data(s.utf8))).base64EncodedString())'" }
}
