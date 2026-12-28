# agent-board-engine protocol

`agent-board-engine` runs Orca Agents on Linux and serves the phone on Linux and macOS: it reads this machine's Orca and every paired machine, keeps the board's state and computes everything the board shows with the shared Swift targets (`AgentBoardCore`, `AgentBoardLink`). The Qt/QML interface starts it, draws what it sends and sends back what the person does. The interface holds no board rules: no filtering, grouping, counting, ranking or wording of board text.

- **Transport:** the engine's stdin and stdout, one JSON object per line (UTF-8, `\n`-terminated, no pretty printing).
- **Direction:** the engine sends *messages* (`hello`, `state`, `reply`, `toast`, `notify`). The interface sends *intents*.
- **Logs:** stderr and `$XDG_STATE_HOME/agent-board/engine.log` (default `~/.local/state/agent-board/engine.log`). Never part of the protocol. Tokens, access links and pairing codes are never logged.
- **Protocol version:** `1`. Every change that breaks an existing field bumps it. New fields and new intents do not; the interface ignores fields it does not know.
- **Missing fields:** a field with no value is left out of the line. Read a missing field as null (or an empty list).

## Starting

```sh
agent-board-engine                          # the protocol on stdio
agent-board-engine --once [--view projects]  # one board snapshot from the real machines, printed as one `state` line, then exit
agent-board-engine --demo                   # the protocol on stdio with invented data (screenshots, checks)
agent-board-engine --serve <port> [--web <dir>] [--demo]  # the board for a phone over HTTP and a WebSocket (below)
agent-board-engine --check-app <folder>     # what is wrong with a bot app's files (docs/bot-apps.md), then exit
agent-board-engine --version
```

Environment (on Linux; on a Mac the folders are in `~/Library`, see [`phone.md`](../../docs/phone.md#setup-on-the-computer)):

| Variable | Effect |
|---|---|
| `XDG_CONFIG_HOME` | settings at `$XDG_CONFIG_HOME/agent-board/settings.json` (default `~/.config`) |
| `XDG_CACHE_HOME` | bot pictures at `$XDG_CACHE_HOME/agent-board/avatars/` (default `~/.cache`) |
| `XDG_STATE_HOME` | the log (default `~/.local/state`) |
| `AGENT_BOARD_STRINGS` | folder holding `en.lproj/` and `pt-BR.lproj/` (`Localizable.strings`); otherwise `<prefix>/share/agent-board/strings` (the engine in `<prefix>/bin` or `<prefix>/libexec/agent-board`), then the repo's `mac/resources` |
| `LC_ALL`, `LC_MESSAGES`, `LANG` | pt-BR text when the first one set starts with `pt`; English otherwise |
| `DBUS_SESSION_BUS_ADDRESS` | Secret Service (OrcaLink credentials); without a session bus every machine is read through the Orca CLI |
| `AGENT_BOARD_DEMO=1` | the same as `--demo` |
| `AGENT_BOARD_NO_LINK=1` | checks only: no OrcaLink, every machine through the Orca CLI (see "Parity" in `docs/linux.md`) |

`--demo` serves Core's demo board (the Mac app's `AGENTBOARD_DEMO` data: two machines, three projects, bots, a fork, children, pull requests, Runs). Nothing is read from Orca; opening, renaming, marking read, replying and closing worktrees answer as if they worked (a rename shows on the card, a closed worktree leaves the board, suggested replies are invented) and change nothing; pairing answers `unavailable`. Its settings live in a temporary file, never in `settings.json`.

`--once` reads every machine, waits up to 10 s (`--wait <s>`) for the paired links to connect, reads again with `gh`'s pull request states, prints the full `state` for the view (`--view`, else Settings' default view) and a summary on stderr: counts, needs you, each machine's health and path, the size.

The engine exits when stdin closes or on the `quit` intent.

## `--serve`: the board for a phone

`--serve <port>` speaks this protocol over a WebSocket at `/ws` on `127.0.0.1:<port>`, next to the PWA's files
(`--web`, `$AGENT_BOARD_WEB`, `<prefix>/share/agent-board/web` or the repo's `web/`). Setup and access:
[`docs/phone.md`](../../docs/phone.md).

- **Access:** every request needs `Tailscale-User-Login` equal to `$AGENT_BOARD_OWNER` (set by `tailscale serve`);
  a WebSocket also needs `Origin` equal to `https://<Host>`. Anything else gets 403.
- **Settings:** `settings.json` is read, and read again when it changes; only its `profiles` are written (`profiles.toggleMember`, and a folder that
  gained its Git remote).
- **Each WebSocket frame is one line.** The browser's first line is `{"type":"client.hello","view":ClientView|null}`;
  the engine answers `hello` (`protocol`, `engine`, `locale` and `web`, the hash of its web files, only) and a full `state` computed with that view (a new
  browser gets the settings' view). After every change in the browser's view it sends
  `{"type":"client.view","view":ClientView}`, which the browser keeps and sends back on its next `client.hello`.
- **ClientView:** `{"view","search","host","filters","profile","closedGroups","expandedBots","expandedRuns","showOlderRuns"}`
  (`filters` as in `settings.json`). Each browser's `state` lines follow its own view; reply fields, marks and the
  `close` dialog are shared.
- **Intents allowed:** `board.*`, `runs.toggleTasks`, `runs.showOlder`, `profiles.set`, `profiles.toggleMember`, `agent.markRead`,
  `agent.rename`, `reply.*`, `close.*`, the chat's `chat.*` the Inbox's `inbox.*` (with its `inbox` lines:
  [`docs/inbox.md`](../../docs/inbox.md#the-phone)) and the ledger's `tasks.*` (with its `tasks` lines:
  [`docs/tasks.md`](../../docs/tasks.md#what-the-apps-get)) and `silence.*` (with its `silence` lines:
  [`docs/phone.md`](../../docs/phone.md#notifications-web-push)) and `app.*` (with its `app` lines:
  [`docs/bot-apps.md`](../../docs/bot-apps.md#how-it-works)). Any other answers `unknown_intent`. A `reply` goes only to the browser that asked, with its
  own `id`; `toast` and `notify` go to every browser.
- **`mobile`** on cards and `workspace` items: `{"machine","worktreeId","paneKey","botId"}` (`paneKey` only on cards,
  `botId` only for a bot's home, when its machine is on OrcaLink), for Orca mobile's
  `orca://h/<host id>/session/<worktreeId>?paneKey=…`, or `orca://bot/<botId>`. Absent on stdio and for the floating workspace.
- **Other paths:** `/strings.json` (`{"locale","strings"}`, the translation table for the engine's language) and
  `/avatars/<16 hex>.png` (bot pictures; an `Avatar`'s `path` file name).

## Messages (engine → interface)

### `hello`

The first line, before anything else.

```json
{"type":"hello","protocol":1,"engine":"0.12.0","locale":"pt-BR","settingsPath":"/home/me/.config/agent-board/settings.json","logPath":"/home/me/.local/state/agent-board/engine.log","avatarDir":"/home/me/.cache/agent-board/avatars"}
```

### `state`

The board as render-ready view models, in sections. The first `state` after `hello` has `"full": true` and every section. After that the engine sends a `state` whenever something changes, with only the sections that changed (`"full": false`); the interface replaces each section it receives as a whole and keeps the others. A clock tick every 20 s refreshes the relative times ("2m"), so a quiet board still sends `board` and `machines` then.

```json
{"type":"state","full":true,"seq":1,"header":{…},"board":{…},"machines":{…},"profiles":{…},"settings":{…},"tray":{…},"close":{…}}
```

`seq` grows by one with every `state`.

#### `header`

```json
{
  "views": [{"id":"list","title":"List"},{"id":"projects","title":"Projects"},{"id":"tree","title":"Tree"},{"id":"runs","title":"Runs"}],
  "view": "projects",
  "profile": {"id":"", "title":"All"},
  "machines": {"text":"3", "tone":"ok", "picked":false, "tooltip":"Local: online\n…"},
  "searchPlaceholder": "Search agents, projects or messages",
  "search": "",
  "zoom": 100
}
```

- `machines` is the machines chip: `text` is `3` (all online), `2/3` (one offline) or the picked machine's name; `tone` is `ok` (green), `warning` (amber), `error` (red) or `unknown` (grey).

#### `board`

What the board area draws for the current view.

```json
{
  "view": "projects",
  "loaded": true,
  "refreshing": false,
  "updated": "updated 1m",
  "count": "41 agents · 23 workspaces",
  "notices": [],
  "errors": [],
  "pills": {"status":[Pill…], "scope":[Pill…]},
  "recentPeriods": [1,3,7,14,30],
  "collapseAll": {"keys":["github.com/acme/web", "orca:bots", "bot:Local|Researcher"], "allCollapsed": false, "label":"Collapse all"},
  "items": [Item…],
  "stops": ["group:github.com/acme/web", "card:Local|wt1|sess-1", …],
  "closeMerged": {"count":3,"text":"Close 3 merged","tooltip":"Close the worktrees whose pull requests are all merged and that have no uncommitted changes"},
  "orphans": [{"id":"Local|wt1|sess-9","title":"Fix the checkout flow","text":"Use Stripe","error":null}]
}
```

- `notices` (amber banners) and `errors` (red banners): text to show above the cards as is.
- `staleNote`: "Not counted: Winboat is offline and its agents are stale." when a machine's cards are its last seen data; also the Needs you pill's `detail`.
- `collapseAll`: only in Projects and Runs (absent elsewhere). The button sends `board.toggleAll`.
- `empty`: `{"kind":"plain"|"profile"|"filed", "text":"Nothing matches these filters."}`, absent when something shows. `profile` means the active profile shows nothing: offer "Edit profiles…". `filed`: "No profile" is picked and nothing is in none; offer "Back to All".
- `unshown`: under "No profile", the projects and bots in none that this view does not show (as in `candidates`), absent when it shows them all.
- `pinned`: the Bots group pinned on top (Settings › Show Bots on top), a `group` item; absent otherwise.
- `stops`: the keyboard selection's stops top to bottom, as drawn (`group:<key>` for a header, `card:<agent id>` for a card). ↑/↓ move along it; ←/→ on a group send `board.setGroup`; Enter on a card sends `agent.open`, on a group toggles it.
- `closeMerged` (not in Runs): the "Close 3 merged" button, absent when no worktree can be closed. It sends `close.open`.
- `orphans`: reply fields with text whose chat left the board (it closed, or its machine went away). Show each as a banner with the text, Copy text and Discard (`reply.cancel` with its `id`).
- `showOlder` (Runs only): `{"text":"Show 3 older Runs","on":false}` or `{"text":"Hide older Runs","on":true}`; absent when no Run is older; it sends `runs.showOlder`.

**Pill**

```json
{"key":"needsMe","label":"Needs you","count":3,"on":false,"slashed":false}
```

`key` is one of `needsMe`, `running`, `unread`, `review` (Runs), `main`, `recent`, `hideChildren` (List), `hideBotHomes`, `hideIdle`. The interface picks the icon and colour from `key`. `recent` shows `text` ("7d"); its right-click menu lists `recentPeriods` and sends `board.setRecentDays`. `slashed`: draw the icon struck through.

**Items.** `items` is a list whose shape follows the view:

| View | `items` holds |
|---|---|
| List | `card` items, newest first |
| Tree | `workspace` items (depth-first, `depth` indents) |
| Projects | `group` items |
| Runs | `run` items |

Every item has a `kind`.

**`card`** (one agent)

```json
{
  "kind": "card",
  "id": "Mac Mini|8f3e…::/Users/me/src/web|5b1c…",
  "workspaceId": "Mac Mini|8f3e…::/Users/me/src/web",
  "title": "Fix the checkout flow",
  "status": "waiting",
  "emphasis": "waiting",
  "statusLabel": "needs you",
  "strong": true,
  "homeChat": false,
  "forked": false,
  "time": "5m",
  "message": "Which payment provider should I keep?",
  "projectLine": "web-shop / checkout",
  "avatar": {"kind":"initial","text":"R","color":3},
  "host": "Mac Mini",
  "prs": [{"number":42,"url":"https://github.com/acme/web/pull/42","state":"open","ci":"passing","review":"none"}],
  "showStatus": true,
  "answerInOrca": true,
  "canReply": true,
  "replyButton": false,
  "suggestion": "Keep Stripe",
  "mark": {"text":"Sent 14:32","queued":false,"tooltip":"The chat took the reply."},
  "draft": {"text":"","rev":0,"editable":true,"sending":false,"canSend":false,"ghost":"Keep Stripe","send":"Send","hint":"⇥ accept · ↩ send · esc cancel","placeholder":"Reply to this chat…","focus":3,"selectAll":false},
  "tail": "claude · 2 subagents",
  "children": {"count":2,"working":1,"waiting":0,"failed":0,"unread":0},
  "parent": {"before":"child of ","label":"web-shop/main","after":" · Checkout redesign"},
  "fork": "forked from Checkout redesign · 2h",
  "agentKind": "chat",
  "rename": {"available":true,"help":"Rename chat"},
  "canMarkRead": false,
  "path": "/Users/me/src/web",
  "sessionRef": "orca_session_id:5b1c…",
  "profileKey": "github.com/acme/web"
}
```

- `status` sets the icon and colour: `waiting`, `failed`, `working`, `unread`, `done`. `emphasis` is the card's highlight (the same, or `waiting` when a child needs the person).
- `strong`: draw the title in the strong weight.
- Optional parts are left out when hidden (Settings › Card elements) or absent: `time`, `message`, `projectLine` (List only), `host` (List only), `tail`, `children`, `parent`, `fork`, `stale`, `path`, `sessionRef`. `prs` is an empty list when there are none or Pull requests is hidden.
- `showStatus`: draw `statusLabel`.
- `answerInOrca`: the chat waits on a prompt (a question or a permission): offer "Answer in Orca", which opens it (`agent.open`). False while the card's reply field is open or its mark shows.
- `canReply`: a chat with an Orca session id: offer "Reply…" in the menu and Space (`reply.open`). Terminal agents take no reply.
- `replyButton`: the quiet "Reply" button in the state row (a finished, unread chat), when no field is open and no mark shows.
- `suggestion`: Orca's suggested reply, drawn as the quiet "↳" line under the message; a click sends `reply.open` with `prefill: true`. Absent while the reply field is open, for chats blocked on a prompt or working, and for stale cards.
- `mark`: "Sent 14:32" (a short while) or "Queued 14:32" (while the message waits) after a reply.
- `draft`: the open reply field.
  - `text` is the engine's copy of the text. The interface keeps its own copy while the person types (sending `reply.setText`) and takes `text` only when `rev` changes (the engine replaced it: a prefill, Tab, the text back after a refusal) or when the field first shows.
  - `editable` false while sending or after a lost answer (Send becomes Retry, `send`); `canSend`: Send is possible now.
  - `ghost`: the suggestion as ghost text in the empty field; Tab sends `reply.acceptGhost`.
  - `queueNote`: the chat waits on a prompt, so the message will queue. `outdated`: the text is an untouched suggestion the chat moved past (it can't be sent). `error`: the last failure, under the field.
  - `hint`, `placeholder`, `send` (Send / Sending… / Retry): the words to show.
  - `focus` changes when the field must take the keyboard focus; `selectAll`: select the text then (a prefill, so typing replaces it).
- `avatar`: the bot's picture before `projectLine`, when the card's workspace is a bot's (List only).
- `profileKey`: the member key of the card's workspace for "Profiles ›" (`profiles.toggleMember`).
- `noProfile`: `true` while there is a profile and this project or bot is in none, else absent: the mark that files it. Also on project groups (their `key` is the member key), bots, Run tasks (with `profileKey`) and, in Tree, workspaces with no agent.
- `prs[].state`: `open`, `draft`, `merged`, `closed`, or `unknown` (not read from GitHub yet, or `gh` is missing or signed out: the engine logs why once); `ci`: `passing`, `failing`, `pending`, `none`; `review`: `approved`, `changesRequested`, `reviewRequired`, `none`.
- `stale`: the tooltip when the card is its machine's last seen data ("Winboat offline since 14:32, last seen data"); draw it dimmed.
- `rename.available` false: show Rename… disabled with `rename.help` as the reason. `available` is only true for chats on a machine connected over OrcaLink that lets paired devices rename.
- `canMarkRead`: offer "Mark workspace as read" (`agent.markRead`).
- `path` (absent for the floating workspace): "Copy workspace path". `sessionRef` (absent when none): "Copy Orca session id".
- `parent.avatar`: an `Avatar` when the parent is a bot's home.

**`workspace`** (Tree and Projects)

```json
{
  "kind": "workspace",
  "id": "Local|…",
  "name": "web-shop / checkout",
  "icon": "branch",
  "unread": false,
  "host": "Local",
  "prs": [],
  "pinned": false,
  "time": "2h",
  "depth": 1,
  "foreignParent": "child of shop/main",
  "tooltip": "Open workspace in Orca",
  "canMarkRead": false,
  "canClose": false,
  "path": "/home/me/src/web",
  "profileKey": "github.com/acme/web",
  "cards": [Card…]
}
```

- `canClose`: every linked pull request is merged and nothing is uncommitted: offer "Close worktree…" in the header's menu (`close.open` with its `id`).
- `icon`: `branch`, `main` (a house) or `bot` (a folder). `kanban` is shown as a tag when present. `empty`: "no open agent" when there are no cards. A click sends `agent.open` with only `workspaceId`.
- `profileKey`: the member key for the "Profiles ›" context menu (`profiles.toggleMember`).

**`group`** (a Projects group, and the Bots group)

```json
{
  "kind": "group",
  "key": "github.com/acme/web",
  "name": "web-shop",
  "hosts": ["Local","Mac Mini"],
  "open": true,
  "isBots": false,
  "counts": [{"status":"working","count":2,"label":"2 running"},{"status":"waiting","count":1,"label":"1 needs you"}],
  "meta": "3 ws · 2h",
  "children": [Workspace… | Bot…]
}
```

`children` holds `workspace` items, or `bot` items when `isBots`. Closed groups have `"open": false` and an empty `children`.

**`bot`** (one bot in the Bots group)

```json
{
  "kind": "bot",
  "key": "bot:Local|Researcher",
  "expandKey": "Local|Researcher",
  "workspaceId": "Local|…",
  "name": "Researcher",
  "avatar": {"kind":"image","path":"/home/me/.cache/agent-board/avatars/5e1f….png"},
  "unread": false,
  "host": "Local",
  "open": true,
  "counts": [],
  "time": "12m",
  "tooltip": "Hide this bot's chats",
  "more": {"text":"Show 4 more","expanded":false},
  "canMarkRead": false,
  "path": "/home/me/.orca/bots/researcher",
  "profileKey": "bot:Researcher",
  "cards": [Card…]
}
```

- A header click sends `board.setGroup` with `key`. `more` (absent when every chat shows) sends `board.toggleBot` with `expandKey`. `counts` is filled only while the bot is closed.

**Avatar**: `{"kind":"image","path":"…png"}`, `{"kind":"emoji","text":"🦊"}` `{"kind":"mascot","mascot":"A1","tile":"#1f2126","rim":true,"text":"R","color":3}` or `{"kind":"initial","text":"R","color":3}`. A mascot is `mac/resources/mascots/<mascot>.webp` on the colour `tile`, over `<mascot>-rim.webp` when `rim`; `text` and `color` are its initial, for an app without the picture. `color` (0–5) picks the initial circle's colour, in the Mac app's order: unread blue, merged purple, passing green, working, waiting, failed. The PNG files are written once per picture version and never change.

**`run`** (one orchestration Run)

```json
{
  "kind": "run",
  "key": "run:Local|run_12ab",
  "title": "Ship the Linux engine",
  "runId": "run_12ab",
  "hosts": ["Local"],
  "open": true,
  "time": "4m",
  "counts": [{"status":"working","count":1,"label":"1 running"}],
  "review": "1 to review",
  "coordinator": Card,
  "tasksLabel": "5 tasks",
  "tasks": [RunTask…]
}
```

- `title` is the objective (the Run id when it has none). A header click sends `board.setGroup` with `key`.
- `review`: finished tasks whose pull request waits for the person (absent when none). `tasksLabel`: the label above the task cards (absent with no task).
- `coordinator`: the coordinator's chat card, when it is on the board and passes the pills and search.
- `more` ("Show 4 more" / "Show less", absent when every task shows) sends `runs.toggleTasks` with `key`. `empty`: "No tasks yet.".
- `counts` labels the waiting count "2 waiting (gate, question or a prompt)": in Runs only a worker's own prompt is "needs you".

**RunTask**

```json
{"id":"run:Local|run_12ab|task_1","title":"Linux M4: agent-board-engine","label":"running","state":"running","status":"working","strong":true,"muted":false,"time":"1m","model":"claude · opus-5-5","note":"Writing the tests","where":"orca-agent-board-plugin / agent-board-linux-m4","host":"Local","agentId":"…","workspaceId":"…","prs":[],"taskId":"task_1","dispatchId":"ctx_1","sessionRef":"orca_session_id:…"}
```

- `state`: `needsYou`, `gate`, `question`, `running`, `failed`, `review`, `done`, `queued`, `blocked`; `status` is the card status whose icon and colour it borrows. `muted` (done, queued, blocked): draw the title muted. `strong`: the strong title weight.
- `note`: the gate's or the question's text, else the worker's last reply.
- `agentId`/`workspaceId` are absent when the worker's chat is not on the board (`where` then says "workspace not on the board"). A click with a `workspaceId` sends `agent.open`. `stale` as on a card.

#### `machines`

Every machine the board reads, its health, and its OrcaLink pairing.

```json
{
  "linked": "3 of 3 machines on OrcaLink",
  "hosts": [
    {
      "label": "Local",
      "key": "local",
      "isLocal": true,
      "display": "Local (this computer)",
      "state": "online",
      "statusText": "",
      "line": "Local · OrcaLink",
      "tooltip": "Local: online\nLast successful fetch: 14:32\nvia OrcaLink\nEndpoint: this computer",
      "via": "link",
      "picked": false,
      "link": {"phase":"connected","paired":true,"stateText":"Paired · connected · live updates","busy":false,"canRename":true},
      "login": null,
      "defaultLogin": null
    }
  ],
  "hidden": [{"name":"Mac","reason":"Orca's SSH-managed runtime on another machine, not a machine of its own"}],
  "suggestions": "Suggested replies come from: Local, Mac Mini. Not from: Winboat (not on OrcaLink, or its Orca doesn't offer them)."
}
```

- `state`: `unknown`, `online`, `degraded`, `offline`; `statusText`: "offline · 4m", "slow · 12s", "reconnecting", "" when online.
- `line` is the machines menu's line. Picking a machine sends `board.setHost`; "All machines" sends `board.setHost` with `""`.
- `link` is absent for a machine OrcaLink does not know yet. `link.phase`: `unpaired`, `connecting`, `connected`, `waiting`, `refused`, `stopped`. `paired` decides between Pair and Unpair. `busy` while a pairing runs. `note`: `{"text":…, "tone":"success"|"warning"|"danger"|"info"}` after Pair/Unpair. `canRename`: the machine lets paired devices rename chats.
- `login` is the SSH login saved for a paired server, `defaultLogin` the one used when it is empty (both absent for this computer).
- `hidden`: saved Orca environments the board leaves out, with why (see "Machines" below).
- `suggestions`: which machines give suggested replies now (Settings › Connection).

#### `profiles`

```json
{
  "active": "",
  "activeName": "All",
  "list": [{"id":"6F1…","name":"Work","members":["github.com/acme/web","bot:Researcher"]}],
  "candidates": [{"key":"github.com/acme/web","name":"web-shop","kind":"project","seen":true}],
  "unfiled": 0
}
```

`candidates` is the Profiles screen's checklist: projects by name, then bots, then saved keys not on the board now (`seen: false`, muted). `unfiled` counts the ones on the board that are in no profile (0 with no profile saved): the picker's "No profile · N", hidden at 0.

#### `settings`

```json
{
  "values": {
    "defaultView":"list","floatingChats":true,"appearance":"system","cliPath":"","bringOrcaToFront":true,
    "showBotsBoard":false,"switcherEnabled":true,"notifyNeedsYou":false,"zoom":100,"minWidth":380,"maxWidth":520,
    "hidden":["agent"],"recentDays":3
  },
  "cliResolved": "/home/me/.config/orca/linux-orca-cli-shim/orca",
  "zoomSteps": [80,90,100,110,125,150,175],
  "widthRange": [300,1400],
  "appearances": [{"id":"system","title":"System"},{"id":"light","title":"Light"},{"id":"dark","title":"Dark"}],
  "elements": [{"id":"project","label":"Project / workspace","shown":true}, …],
  "elementsTooltip": "Card elements (1 hidden)"
}
```

`recentDays` is Recent's period (Settings › Board › Recent period); setting it does not turn Recent on.

`elements` lists every card element with its label and whether it shows; the panel sends `settings.set` with key `hidden`.

#### `tray`

```json
{"count":2,"title":" 2","tooltip":"Orca Agents: 2 need you","header":"2 need you","first":{"key":"agent:…","agentId":"…","workspaceId":"…","title":"Fix the checkout flow","subtitle":"web-shop / checkout · Mac Mini"}}
```

A left click on the tray item opens the switcher on `first` (`switcher.query` with `""`, then select `first.key`), or the board when there is no `first`.

#### `bots`

`--serve` only: the phone's Bots tab. Every bot, whatever the browser's view is; the ones that need the person first, then by last activity.

```json
{
  "groups": [{"key":"Local|f1","name":"Storefront helpers"}],
  "bots": [{"id":"Local|folder:bot-price","name":"Price Checker","avatar":{…},"host":"Local","state":"needsYou","group":"Local|f1",
            "line":"The two suppliers list different prices…","time":"42m","home":{"id":"Local|folder:bot-price|b1","chat":true,"mobile":{…}},
            "ask":{"text":"The two suppliers list different prices…","time":"42m","more":1,"open":{"id":"Local|folder:bot-price|b2","chat":true,"mobile":{…}}}}]
}
```

- `state`: `needsYou`, `working`, `paused` or `idle`. `group` and `groups`: Orca's own (`bots.list`'s `botSidebarFolders`).
- `ask`: the latest chat that waits, and how many others do. `home` and `open` have `id`, `chat` and `mobile` as on a card. `stale`: its computer is away.

#### `close`

The "Close merged worktrees" dialog. Always present in a full `state`; `{"open":false}` when it is closed.

```json
{
  "open": true,
  "single": false,
  "title": "Close merged worktrees",
  "intro": "Every linked pull request is merged and there are no uncommitted changes. …",
  "readyLabel": "Ready to close · 2",
  "blockedLabel": "Can't verify · 1",
  "ready": [{"id":"Local|…","title":"web-shop / promo-banner","host":"Local","prs":"#47 #48","eligible":true,"current":false}],
  "blocked": [{"id":"Winboat|…","title":"web-shop / coupon-codes","host":"Winboat","prs":"#51","eligible":false,"blocker":"can't check a Windows host (Winboat)","current":false}],
  "running": false,
  "finished": false
}
```

- Open the dialog when `open` turns true, with every `ready` row checked; `blocked` rows are unchecked and disabled, with `blocker` as the reason. Close it when `open` turns false.
- Confirm sends `close.confirm` with the checked ids in the order shown; Cancel and Done send `close.dismiss`. While `running` it can't be dismissed.
- During the run: `progress` ("Closing promo-banner (1 of 2)…"), each row's `current`, then its `outcome` (`closed`, `skipped`, `failed`) with `outcomeText`. At the end `finished` and `summary` ("2 worktrees closed · 1 skipped"), and a `toast`.

### `reply`

The answer to an intent that carried an `id`.

```json
{"type":"reply","id":"7","ok":true,"result":{…}}
{"type":"reply","id":"8","ok":false,"error":{"code":"not_found","message":"No agent with this id on the board."}}
```

Error codes:

| Code | Meaning |
|---|---|
| `bad_request` | the line is not JSON, or a parameter is missing or has the wrong type |
| `unknown_intent` | the engine does not know this `type` |
| `not_ready` | `app.*`: the engine just started and has not read the bots yet; ask again |
| `not_found` | the agent, workspace, group, profile or machine is not on the board |
| `unavailable` | the action is not possible now (Rename on a machine read through the CLI, no Orca CLI, `close.confirm` with no dialog open) |
| `busy` | the same machine is already pairing |
| `failed` | it ran and failed; `message` says why (already scrubbed of tokens and links) |

### `toast`

```json
{"type":"toast","text":"Opened in Orca: web-shop/checkout","tone":"success","seconds":3}
```

`tone`: `info`, `success`, `warning`, `danger`. Show one at a time; a new toast replaces the old one.

### `notify`

Sent when an agent starts needing the person and Settings › Notify is on (never for the first read).

```json
{"type":"notify","title":"Fix the checkout flow","subtitle":"web-shop / checkout · Mac Mini","body":"needs you","key":"agent:…"}
```

Clicking the notification opens the switcher on `key`.

## Intents (interface → engine)

```json
{"id":"7","type":"agent.open","agentId":"…","workspaceId":"…"}
```

`id` is optional; with it the engine answers with a `reply`. Board changes come back as a `state`.

### Board

| Intent | Parameters | Effect |
|---|---|---|
| `board.setView` | `view`: `list` `projects` `tree` `runs` | switches the view (Runs starts reading Runs) |
| `board.togglePill` | `key` | toggles a pill |
| `board.setRecentDays` | `days`: 1, 3, 7, 14 or 30 | sets Recent's period and turns it on (the pill's right-click menu) |
| `board.search` | `text` | the search text |
| `board.setHost` | `host` (`""` = all) | the machines chip's pick |
| `board.setGroup` | `key`, `open` | opens or closes a group (project, Bots, bot, Run) |
| `board.toggleGroup` | `key` | flips it |
| `board.toggleAll` | | Collapse all / Expand all for the current view |
| `board.toggleBot` | `key` (a bot's `expandKey`) | Show N more / Show less |
| `runs.toggleTasks` | `key` (a Run's `key`) | a Run's Show N more / Show less |
| `runs.showOlder` | `on` | Runs older than the period |
| `board.refresh` | | reads every machine now (and the Runs in the Runs view) |
| `usage.accounts` | optional `refresh` | what is left of each account's plan limits, one entry per account over every machine, and the machines that gave none with the reason (docs/phone.md, "Usage of each account"). `refresh: true` makes each machine read its Claude accounts again first |

### Agents

| Intent | Parameters | Result |
|---|---|---|
| `agent.open` | `workspaceId`, optional `agentId`, optional `bringToFront` | opens the agent on its chat tab in this computer's Orca window (without `agentId`: a bot's Home Chat, else the workspace's newest agent). `{"opened":bool,"activate":bool,"reply":"…"}` plus a `toast`. `activate`: raise Orca's window (Settings › Bring Orca to front). |
| `agent.rename` | `agentId`, `title` | renames a chat over its machine's OrcaLink; the card shows the new title at once. `{"sent":true}`, or `{"sent":false}` for no change. An empty title is refused with a `toast`. |
| `agent.markRead` | `workspaceId`, `quiet`? | marks the workspace read: its flag (`orca worktree set --read`) and every chat's and agent's read mark (`agentActivity.setRead` on the host that runs them); `quiet: true` sends no toast |

### Replies

| Intent | Parameters | Result |
|---|---|---|
| `reply.open` | `agentId`, optional `prefill` | opens the card's reply field (or focuses the open one, keeping its text). `prefill: true` (the "↳" line): an empty field takes the chat's current suggestion, selected. `{"opened":bool}`; false for a terminal agent. |
| `reply.setText` | `agentId`, `text` | what the person typed (ignored while the field is read-only) |
| `reply.acceptGhost` | `agentId` | Tab: the empty field takes the ghost suggestion. `{"accepted":bool}` |
| `reply.cancel` | `agentId` | Esc, Cancel or Discard: closes the field and drops its text, not while a send runs. `{"cancelled":bool}` |
| `reply.send` | `agentId` | sends the field's text with `orca agent send` (never `--now`; `--environment` for a paired machine). `{"sent":true,"queued":bool}`; `{"sent":false}` when there was nothing to send; `failed` with the reason otherwise (the text stays in the field with the error). The engine then follows the send with `orca agent wait` ("Queued" → "Sent", or the text back in the field when the chat refused it). |

Nothing is ever sent without `reply.send`.

### Close merged worktrees

| Intent | Parameters | Result |
|---|---|---|
| `close.open` | optional `workspaceId` | checks the candidates for uncommitted changes again, then opens the `close` dialog with every worktree, or only that one ("Close worktree…"). `{"opened":bool}`; false with a `toast` when there is nothing to close. |
| `close.confirm` | `ids` | removes those of the dialog's ready rows (any other id is ignored), one at a time with `orca worktree rm --force`, after reading Orca and checking for uncommitted changes again; a row that changed is skipped. Replies when the run ends: `{"closed","skipped","failed"}` counts. |
| `close.dismiss` | | closes the dialog (not while a run goes on) |

### Switcher

| Intent | Parameters | Result |
|---|---|---|
| `switcher.query` | `text` | `{"entries":[Entry…],"empty":"Nothing matches “x”."}` |
| `switcher.choose` | `key`, optional `bringToFront` | opens it, like `agent.open`; remembered in Recent |
| `switcher.copyPath` | `key` | Ctrl+Alt+C: the row's workspace path. `{"path","message","danger"}`: copy `path` and show `message` in the switcher; `path` is missing (and `danger` true) for a project with several workspaces or a path the board does not know. |

**Entry**

```json
{"key":"agent:…","kind":"agent","title":"Fix the checkout flow","detail":"web-shop / checkout","host":"Mac Mini","time":"5m","status":"waiting","strong":true,"section":"needsYou","sectionLabel":"Needs you","agentId":"…","workspaceId":"…","sessionRef":"orca_session_id:…"}
```

`suggestion`: the chat's current suggested reply, drawn under the title. `kind`: `agent`, `project` (`time` is "project"), `workspace` (`time` is "workspace"). With an empty query the list is in sections (`needsYou`, `recent`, `rest`, labelled "Needs you", "Recent", "Agents"); draw a section label where `section` changes, only when there is a `recent` section. With a query `section` is `rest` and the order is the rank.

### Profiles

| Intent | Parameters | Effect |
|---|---|---|
| `profiles.set` | `profile` (`""` = All, `"no-profile"` = No profile) | the active profile |
| `profiles.save` | `profiles`: `[{"id"?, "name", "members"}]` | replaces the whole list (create, rename, delete, reorder, members); a missing `id` gets one. Deleting the active profile picks All. |
| `profiles.toggleMember` | `profile`, `key`, `on`? | adds or removes one project or bot; with `on`, it ends in (`true`) or out (`false`) whatever it was. `not_found` for a key that is no candidate |

### Settings

| Intent | Parameters | Effect |
|---|---|---|
| `settings.set` | `key`, `value` | one of the `settings.values` keys; `hidden` takes a list of element ids, `zoom` is snapped to a step, `recentDays` only sets the period |
| `settings.zoom` | `action`: `in` `out` `actual` | Ctrl+= / Ctrl+- / Ctrl+0 |

### Machines

| Intent | Parameters | Result |
|---|---|---|
| `machines.list` | | the `machines` section, as the result |
| `machines.pair` | `key` | runs `orca pair` on the machine (an SSH shell for a server), saves the credential in Secret Service, starts its OrcaLink. `{"label","device","route":"local"|"environment"|"ssh"}`. |
| `machines.unpair` | `key` | revokes this device on the machine and deletes the credential; the board reads it through the CLI. `{"label","device","revokeError"}` |
| `machines.setLogin` | `key`, `login` | the SSH login (`user@host`) for a server; `""` uses `defaultLogin` |
| `machines.add` | `name`, `login`, optional `address` | adds an Orca machine this computer's Orca does not know yet: runs `orca pair --address <address> --json` on it over SSH (key-based, `BatchMode`, `StrictHostKeyChecking=accept-new`), saves it with `orca environment add --name <name> --pairing-code …` (the link stays in memory, never logged), then pairs its OrcaLink like `machines.pair` and remembers `login` for it. `address` defaults to the login's host. `{"label","key","device","route"}` |

Pair and add run one at a time per machine (`busy` otherwise) and can take up to a minute.

### Lifecycle

| Intent | Effect |
|---|---|
| `quit` | stops the links and exits (status 0) |

## Machines

- The board reads this computer (`Local`) and every saved Orca environment (`orca environment list`), each over OrcaLink when it is paired and connected, through the Orca CLI otherwise.
- **Left out:** an environment with `orcadDeployment` (`connectionDependency: "ssh-tunnel"`) is a runtime Orca deployed over SSH for SSH workspaces on another machine, not a machine of its own; the board lists it under `machines.hidden` and does not read it.
- **Opening:** this computer's chats and terminals through its runtime socket (`~/.config/orca/orca-runtime.json`), a paired server's chat tab over its OrcaLink, and `worktree activate` through the Orca CLI (`~/.config/orca/linux-orca-cli-shim/orca`, then `/usr/local/bin/orca`, or Settings › CLI path).

## Size

Measured with `--once` on the development computer on 2026-12-13 (four machines' worth of Orca: 127 workspaces, 108 agents; Projects view):

| View | Full `state` | `board` section |
|---|---|---|
| Projects | 135 KB | 125 KB |
| Tree | 127 KB | 118 KB |
| List | 98 KB | 88 KB |
| Runs (22 Runs, 282 tasks) | 64 KB | 54 KB |

The other sections are small: `profiles` 6.5 KB (the candidates checklist), `settings` 1.2 KB, `machines` 1.1 KB, `header` 0.6 KB, `tray` 0.1 KB. A partial `state` carries only the sections that changed: a status change is usually `board` and `tray`; the 20 s clock tick re-sends `board` (its relative times) and `machines`. At most a few hundred KB a minute over a local pipe, so the engine sends whole sections and no finer diffs. Cards, groups and Runs keep stable `id`/`key` values between states, so a QML model can update rows in place instead of rebuilding the list.

## Example session

```
→ {"type":"hello","protocol":1,"engine":"0.12.0",…}
→ {"type":"state","full":true,"seq":1,…}
← {"id":"1","type":"board.setView","view":"projects"}
→ {"type":"state","full":false,"seq":2,"header":{…},"board":{…}}
→ {"type":"reply","id":"1","ok":true,"result":{}}
← {"id":"2","type":"agent.open","workspaceId":"Local|…","agentId":"Local|…|5b1c…"}
→ {"type":"toast","text":"Opened in Orca: web-shop/checkout","tone":"success","seconds":3}
→ {"type":"reply","id":"2","ok":true,"result":{"opened":true,"activate":true,"reply":"selected; navigated"}}
← {"type":"quit"}
```
