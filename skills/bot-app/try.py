#!/usr/bin/env python3
"""Shows a draft's page in a browser before it is published: python3 skills/bot-app/try.py app-draft [port] [--actions]

Open the address it prints at 390 and 320 px wide; `?dark` is the dark theme and `#name` opens a screen. The page gets a stand-in of the phone's `orca`, with the
data and parts of the draft, and the lines the app puts over it: what waits, and the change when screen.json tells one (your first screen has none on the phone). `orca.open` refuses
what the phone would and says in the console what it would open. Queries run the draft's program for real; actions only with --actions, because what they change is yours, not a copy.
What the phone adds (the sandbox, the font, the touch an action needs) is not here, so an `ok` of the check still comes first."""
import http.server, json, os, subprocess, sys
from urllib.parse import unquote, urlparse

args = [a for a in sys.argv[1:] if not a.startswith("--")]
DRAFT = os.path.abspath(args[0] if args else "app-draft")
PORT, ACTIONS = int(args[1]) if len(args) > 1 else 8770, "--actions" in sys.argv
LIGHT = "--background:#ffffff;--foreground:#0a0a0a;--muted:#ebebeb;--muted-foreground:#606060;--border:#d9d9d9;--attention:#b23a0a;--progress:#8a5300;--good:#006045;--bad:#b91c1c;--series-1:#257de0;--series-2:#f47230;--behind:#f0f0f0;--primary:#171717;--primary-foreground:#fafafa;--link:#1d4ed8;color-scheme:light"
DARK = "--background:#1e1e1e;--foreground:#f0f0f0;--muted:#262626;--muted-foreground:#acacac;--border:#333333;--attention:#fdba74;--progress:#facc15;--good:#00d294;--bad:#f87171;--series-1:#338ced;--series-2:#e76624;--behind:#0a0a0a;--primary:#e5e5e5;--primary-foreground:#171717;--link:#60a5fa;color-scheme:dark"
STAND_IN = """(() => {
  const on = { data: [], screen: [], part: [], button: [], done: [] }, B = __START__, asked = new Set(), get = (p, o) => fetch(p, o).then((r) => r.json())
  const inside = (v, s) => v === s || (v !== null && typeof v === 'object' && Object.values(v).some((x) => inside(x, s))), no = (code, m) => Promise.reject(Object.assign(new Error(m), { code })), held = new Map(), typed = []
  let touch = false
  for (const e of ['pointerdown', 'keydown']) addEventListener(e, () => { touch = true }, true)
  let screen = decodeURIComponent(location.hash.slice(1)), deep = 0, live = false, memory = JSON.parse(localStorage.tryMemory || '{}')
  const listen = (list, now) => (fn) => { list.push(fn); if (live && now) fn(now()) }, tell = (list, ...a) => list.forEach((f) => f(...a))
  window.orca = Object.freeze({
    get data() { return live ? B.data : null }, get parts() { return B.parts }, get screen() { return screen }, get memory() { return memory },
    onData: listen(on.data, () => B.data), onScreen: listen(on.screen, () => screen), onPart: listen(on.part), onButton: listen(on.button), onDone: listen(on.done),
    part: async (name) => { asked.add(name); if (!B.parts.includes(name)) return null; const p = await get('/part/' + name); held.set(name, p); return p },
    go(to, o) { if (to === screen) return; screen = String(to); history[o?.replace ? 'replaceState' : 'pushState']({}, '', '#' + encodeURIComponent(screen)); if (!o?.replace) deep++; tell(on.screen, screen) },
    back() { if (deep) history.back() }, remember(o) { memory = o; localStorage.tryMemory = JSON.stringify(o) },
    bar(o) { bar.replaceChildren(o?.title || B.title, ...(o?.buttons || []).map((b) => { const e = document.createElement('button'); e.textContent = b.label + (b.dot ? ' (dot)' : ''); e.onclick = () => tell(on.button, b.id); return e })) },
    async request(name, params = {}) {
      if (B.actions.includes(name)) typed.push(...Object.values(params).flatMap((v) => String(v).split(/\\s+/)).filter((w) => /https:/i.test(w) && !inside([B.data, ...held.values()], w)))
      const r = await get('/request', { method: 'POST', body: JSON.stringify({ name, params }) })
      if (r.error) throw Object.assign(new Error(r.error), { code: 'failed' })
      if (r.kind === 'action') { console.info('said:', r.said, 'undo:', JSON.stringify(r.undo)); tell(on.done, name, params, r.result); setTimeout(again, 1500) }
      return r.result
    },
    async open(url) {
      url = String(url)
      if (!touch || !navigator.userActivation.isActive) return no('touch', 'An address needs a touch in the page just before it, and each touch opens one.')
      if (!/^https:/i.test(url) || /\\s/.test(url) || typed.includes(url) || !inside([B.data, ...held.values()], url)) return no('address', 'Only an https address that is, whole, a text of what "data" binds or of a part the page asked for opens, and none that the page sent in an action.')
      touch = false; console.info('the app would open the address', url)
    },
    ask(item) { console.info('the app would open', item) }, openList() { console.info('the app would open the list') },
  })
  // As on the phone: a moment after an action, the parts the page asked for and the data.
  const again = async () => { Object.assign(B, await get('/start')); for (const p of asked) { const v = B.parts.includes(p) ? await get('/part/' + p) : null; if (v) held.set(p, v); else held.delete(p); tell(on.part, p, v) }; lines(); tell(on.data, B.data) }
  const lines = () => { over.replaceChildren(...B.lines.map(([text, whole]) => { const e = document.createElement('button'); e.textContent = text; e.onclick = () => console.info('the app would open', whole); return e })); document.documentElement.style.paddingTop = 48 + 44 * B.lines.length + 'px' }
  const bar = Object.assign(document.createElement('div'), { id: 'try-bar' }), over = Object.assign(document.createElement('div'), { id: 'try-lines' })
  addEventListener('popstate', () => { deep = Math.max(0, deep - 1); screen = decodeURIComponent(location.hash.slice(1)); tell(on.screen, screen) })
  addEventListener('load', () => { document.documentElement.append(bar, over); lines(); live = true; bar.textContent = B.title; tell(on.data, B.data); tell(on.screen, screen) })
})()"""


def read(path):
    with open(os.path.join(DRAFT, path), encoding="utf-8-sig") as f:
        return f.read()


def root():
    return next(c for c in json.loads(read("screen.json"))["createSurface"]["components"] if c["id"] == "root")


def bound(path, data):
    for key in path["@path"].strip("/").split("/"):
        data = data[int(key)] if isinstance(data, list) else (data or {}).get(key)
    return data


def lines(data):
    """What the app says over the page, in its order: [the line, what a tap opens]."""
    screen, r = json.loads(read("screen.json")), root()
    parts, change = {c["id"]: c for c in screen["createSurface"]["components"]}, screen.get("change")
    out = [["I changed the screen  " + change["title"] + "  >", change["why"]]] if change else []
    filters = [f for c in parts.get(r.get("list"), {}).get("children", []) for f in parts[c].get("filters", []) if f.get("decide")]
    n = sum(i["state"] in f["states"] for f in filters for i in data.get("items", []))
    if n and not r.get("showsList"):
        out.append([f"{n} {data['noun']['one' if n == 1 else 'other']} to decide  >", "the things to decide"])
    return out


def start():
    r, data, parts = root(), json.loads(read("data.json")), os.path.join(DRAFT, "parts")
    return {"title": r["title"] if isinstance(r["title"], str) else bound(r["title"], data), "data": {k: bound(v, data) for k, v in r.get("data", {}).items()},
             "parts": sorted(n[:-5] for n in os.listdir(parts) if n.endswith(".json")) if os.path.isdir(parts) else [],
             "lines": lines(data), "actions": [k for k, q in r.get("requests", {}).items() if q["kind"] == "action"]}


def page(dark):
    text = json.dumps(start()).replace("<", "\\u003c")
    return ("<!doctype html><html lang='en'><meta charset='utf-8'><meta name='viewport' content='width=device-width'><style>:root{" + (DARK if dark else LIGHT) + ";--safe-bottom:0px}*{box-sizing:border-box}"
            "html{height:100%;padding-top:48px;background:var(--behind);color:var(--foreground);font:400 15px/1.4 Inter,system-ui,sans-serif}body{margin:0;height:100%;overflow-wrap:anywhere}button,input,textarea,select{font:inherit;color:inherit}input,textarea,select{font-size:max(16px,1em)!important}"
            "#try-bar{position:fixed;inset:0 0 auto;height:48px;padding:12px 16px;font-weight:600;display:flex;gap:12px}"
            "#try-lines{position:fixed;inset:48px 0 auto}#try-lines button{display:block;width:100%;height:44px;padding:0 14px;border:0;border-top:1px solid var(--border);background:var(--background);font-weight:500;text-align:left;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}</style><script>" + STAND_IN.replace("__START__", text) + "</script>" + read(root()["page"]))


def request(asked):
    r = root()
    q = r.get("requests", {}).get(asked["name"])
    if q is None:
        return {"error": "The app declares no such request."}
    if q["kind"] == "action" and not ACTIONS:
        return {"error": "Actions change your real data: start with --actions to try them."}
    home, mine = os.path.dirname(DRAFT), os.path.basename(DRAFT)
    command = [mine + w[3:] if w.startswith("app/") else w for w in r["program"]]
    if "/" in command[0]:
        command[0] = os.path.join(home, command[0])
    env = {k: os.environ[k] for k in ("HOME", "USER", "LOGNAME", "SHELL", "PATH", "LANG", "TZ") if k in os.environ}
    done = subprocess.run(command, input=json.dumps({"request": asked["name"], "params": asked["params"], "id": "try"}), capture_output=True, text=True, cwd=home, env=env, timeout=q.get("seconds", 10))
    if done.returncode:
        return {"error": "The program failed: " + done.stderr[-600:]}
    return {**json.loads(done.stdout), "kind": q["kind"]}


class Handler(http.server.BaseHTTPRequestHandler):
    def reply(self, make, kind):
        try:
            body, code = make(), 200
        except Exception as e:
            body, code, kind = f"{type(e).__name__}: {e}", 500, "text/plain"
        body = (body if isinstance(body, str) else json.dumps(body)).encode()
        self.send_response(code)
        self.send_header("Content-Type", kind + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Content-Security-Policy", "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; font-src data:; connect-src 'self'")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        url = urlparse(self.path)
        if url.path.startswith("/part/"):
            return self.reply(lambda: read("parts/" + os.path.basename(unquote(url.path)) + ".json"), "application/json")
        if url.path == "/start":
            return self.reply(start, "application/json")
        self.reply(lambda: page("dark" in url.query), "text/html")

    def do_POST(self):
        # Only the page itself: another site open in the same browser can't run the program.
        if self.headers.get("Origin") != f"http://127.0.0.1:{PORT}":
            return self.reply(lambda: {"error": "not this page"}, "application/json")
        asked = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.reply(lambda: request(asked), "application/json")

    def log_message(self, *a):
        pass


print(f"http://127.0.0.1:{PORT}/  (stop it when you are done)", flush=True)
http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
