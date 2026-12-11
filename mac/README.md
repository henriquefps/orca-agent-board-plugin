# Agent Board for macOS

A native SwiftUI companion to the Agent Board plugin: the same board (agents across every Orca machine, what
needs you first, parents and children, one project per Git remote) in its own window, drawn like
[`prototype/index.html`](../prototype/index.html), with a window width you set yourself and a menu bar count.

| | Dark | Light |
| --- | --- | --- |
| List | ![List, dark](docs/screenshots/list-dark.png) | ![List, light](docs/screenshots/list-light.png) |
| Projects | ![Projects, dark](docs/screenshots/projects-dark.png) | ![Projects, light](docs/screenshots/projects-light.png) |
| Projects, collapsed | ![Projects collapsed, dark](docs/screenshots/projects-collapsed-dark.png) | |
| Projects, one Bots group (0.4.0) | ![Projects with the Bots group of two hosts, dark](docs/screenshots/projects-bots-dark.png) | |
| List, bots board on (0.4.0) | ![List with the Bots group pinned on top, dark](docs/screenshots/list-bots-board-dark.png) | |
| Tree | ![Tree, dark](docs/screenshots/tree-dark.png) | ![Tree, light](docs/screenshots/tree-light.png) |
| Settings | ![Settings, dark](docs/screenshots/settings-dark.png) | ![Settings, light](docs/screenshots/settings-light.png) |

| Recent filter off / on / period menu (0.4.2) | ![Projects, Recent off](docs/screenshots/projects-recent-off-dark.png) | ![Projects, Recent 7d on](docs/screenshots/projects-recent-on-dark.png) |
| Recent period menu (0.4.2) | ![Right-click menu with 1, 3, 7, 14 and 30 days](docs/screenshots/recent-period-menu-dark.png) | |

Menu bar item: ![Menu bar item with the count of agents that need you](docs/screenshots/menubar.png).

The screenshots use the invented data of demo mode (`AGENTBOARD_DEMO=1`), not anyone's chats.

## Design (0.3)

Roomier, with the [hfps kit](../README.md)'s macOS structure and Orca's own colours: dynamic light and dark colours
from Orca 1.4.304's theme (`Theme/Theme.swift`; Light, Dark or System in Settings), Inter bundled and registered for
the process (`resources/Fonts`, copied into the app by `build-app.sh`), Phosphor icons only (`scripts/icons/icons.txt`
-> `Theme/PhosphorIcons.swift`, the menu bar glyph included), nothing under 12 pt. Each card is its own surface
(hairline border, radius 12, 14x16 padding): status icon, title and time; the last reply (two lines, no prefix);
then project / workspace in mono, a neutral host badge, the children summary, the parent line and the state label.
No coloured bars: the status icon colour and the small state label say what needs you. The List is one flat list by
last activity; Projects groups by project (unified across hosts by Git remote); Tree keeps parents and children.
Text contrast is tested for every pair in both modes (`Tests/AgentBoardAppTests`).

## 0.4.2 notes

- **"Recent · 7d" filter pill**, next to Hide idle (pt-BR "Recentes · 7d"). One click toggles it; it is off by default.
  It hides workspaces whose last activity (`lastAt`) is older than the period, in List, Projects, Tree and the pinned
  Bots group. A project with no recent workspace vanishes. Anything that needs you (`agentNeedsMe`, including a
  parent whose child waits) or has a running agent shows however old. The cut-off is `now - days`, and a workspace
  exactly on it still counts as recent; `now` is the board's clock (`store.now`), never `Date()` inside Core.
- **Period:** right-click the pill for 1, 3, 7, 14 or 30 days (the current one is checked; choosing one also turns
  the filter on). Settings, Board has the same choice ("Recent period"). Default 7 days. On/off and the period are
  saved in `Filters` (`recent`, `recentDays`); filters saved by 0.4.1 still load.
- **Counts follow it** like the other scope rules: the pill counts, the "N agents · N workspaces" row and the
  project header counts only include workspaces that pass. In Tree, a recent child under a hidden old parent shows
  as a root with the "child of ..." line, as with other hidden parents. Hide idle stays separate (it hides
  workspaces with no open agent, not old ones).
- Demo data has three workspaces older than 7 days (one whole project), for the screenshots.

## 0.4.1 notes

- **The ⋯ card button is visible.** `Menu` with `.menuStyle(.borderlessButton)` draws its label through AppKit,
  which ignored the muted colour and drew it faint (worst in dark mode). It now uses `.menuStyle(.button)` with
  `.buttonStyle(.plain)`: `Theme.mutedForeground` at rest, `Theme.foreground` on `Theme.muted` on hover.
- **Right-click anywhere on a card** opens the same actions as the ⋯ button (copy Orca session id, mark workspace as
  read, copy workspace path, the no-session note). Both menus are one view, `CardActions`. Left-click still opens
  the agent in Orca. Right-click on a workspace header offers "Mark workspace as read" and "Copy workspace path".

## 0.4.0 notes

- **One Bots group across hosts.** Orca reports each bot's home workspace with `botHome: true` and the bot's name
  in `bot` (a folder workspace in its "Bots" project, with no Git remote). Those workspaces now share one project
  key, `orca:bots` (`BOTS_PROJECT`), so Projects shows a single "Bots" group with a host badge per machine instead
  of "Bots" per host. The marker is the `botHome` flag, not the name: a folder someone calls "Bots" stays a normal
  project, and the Git worktrees a bot works in (they carry `bot` but not `botHome`) stay in their own projects.
  Inside the group each bot is one workspace block, with no worktree tree: bots that need you first, then by last
  activity. A bot block has a folder icon, not an avatar.
- **Bot chats show the chat's own title**, as Orca's sidebar does, instead of the bot's name on every card.
  `worktree ps` already carries it in each agent's `activity.title` (`conversationName` is the bot's name), so no
  extra calls are made: no `bot list` / `bot chats` polling. The title belongs to the agent record itself, so it is
  keyed by the chat's session id (the same id `bot chats` returns). "Home" or an empty title reads "Home Chat"
  ("Chat principal"); with no `activity` title (an older Orca) the card keeps today's title. Logic:
  `botNameOf`, `botChatTitle` in `AgentBoardCore`.
- **Show bots board** (Settings > Board, off by default): pins the Bots group at the top of List, Projects and
  Tree and takes it out of the regular content, so a bot chat never shows twice. It is a Projects group in every
  view (collapsible with the same state, host badges, status counts, "N ws · age"), and search, filters and the
  host filter apply to it; when nothing matches it hides. "Collapse all" in Projects includes it. The counts row
  and the filter chips still count bot chats. Splitting is `boardContent(_:_:_:pinBots:)`, tested per view.
- **Three chats per bot.** In the Bots group (pinned or as a regular project) each bot shows its 3 newest chats,
  plus every chat that needs you or is running, newest first. A quiet "Show N more" row ("Mostrar mais N", the
  style of "Collapse all") expands that bot to all its chats and then reads "Show less" ("Mostrar menos"). The
  expanded state is remembered per host and bot (`botKey`, `Prefs.expandedBots`). While searching, every matching
  chat shows. Other workspaces are not limited. Logic: `botChats` in `AgentBoardCore`.
- Demo data has a bot on each host (`Researcher` on Local, with six chats; `Release Watcher` on Build server).
- Groups closed under the old per-host keys (`CachyOS:Bots`, …) are not carried over: the merged group starts open.

## 0.3.2 notes

- **Collapse all / Expand all** in Projects: a quiet button next to the "N agents · N workspaces" counts. If any
  visible group is open it collapses them all, otherwise it expands them all; groups hidden by a filter or search
  keep their state. The logic is `allCollapsed` / `toggleAll` in `AgentBoardCore/Model.swift`, with tests.
- **Status counts in each project header**, collapsed or expanded: `2 [running] 1 [needs you] 1 [done]`, with the
  cards' own icons and colours (static, no spinner), only for states with agents (failed and unread too, as the
  cards show them). They replace the "N need you" text; each has a tooltip ("2 running"). Counting is
  `statusCounts` in `AgentBoardCore`. On narrow windows the host badges give way first, then "N ws · age", and the
  counts last.
- No keyboard shortcut: the app has no View menu or view-switching commands, so none was added.

## 0.3.1 notes

- **Cards** are shorter: the title wraps to two lines (time and menu stay on the first), the metadata is two lines
  (`project / workspace`, truncated in the middle, with the host badge; then state, agent and children). In
  Projects and Tree the cards leave out the project, workspace, host and parent, which the headers above them
  already show once. The project name in a group header keeps its room: host badges and counts give way first.
- **"Needs you" is stricter than the plugin's.** The app counts only agents waiting or blocked on you, plus the
  latest chat of a workspace whose child waits. Unread is its own filter. The plugin's `src/model.ts` still
  counts unread as "needs me" (its chip and badge); the Mac app deliberately does not, and the menu bar count
  follows the app's rule.
- **Languages:** English and Brazilian Portuguese, following the system language. Strings are English keys in
  `resources/{en,pt-BR}.lproj/Localizable.strings`, generated by `scripts/gen-strings.py` (it fails when a string
  used in the code has no translation) and copied into the app by `build-app.sh`; code reads them with `L("...")`.
  Try it with `open -n "build/Agent Board.app" --args -AppleLanguages "(pt-BR)"`.

## What it does

- **Three views** (List, Projects, Tree), filters (Needs me, Running, Unread, Hide children, Hide idle), a host
  filter, search, and the **Card elements** switches: all the rules of the plugin's `src/model.ts`, ported to Swift
  (`AgentBoardCore/Model.swift`) with equivalent tests.
- **Press a card to open that agent in this Mac's Orca window**, also when it lives on a paired Orca server
  (CachyOS, Winboat): see [How opening works](#how-opening-works).
- **⋯ on a card:** copy the Orca session id (`orca_session_id:…`), mark the workspace read, copy the workspace path.
- **Window width you control.** Settings > Window has a minimum and a maximum width (default 380 to 520 pt). The window is
  a standard resizable, full-screen-capable window (no hard `contentMaxSize`): the minimum is `contentMinSize`,
  your own drags of the edge stop at the maximum (`ResizeClamp`, an `NSWindowDelegate`), the content always fills
  the window, and height is free. See [AeroSpace](#aerospace).
- **Menu bar item** with the number of agents that need you (the List's "Needs me" count with the default
  filters; a plain icon at zero). Left click shows and focuses the window; right click (or control-click) opens a
  menu with Show, Always on Top, Settings and Quit.
- **Always on top**: a setting, a menu bar item and the Window menu (⌥⌘T); it uses the floating window level
  (off by default; a floating window is left floating by tiling managers).
- **No notifications:** Orca already notifies.
- **Settings** (a list of screens, each explaining what it changes): Appearance (System, Light, Dark), Board
  (default view, refresh, floating chats, show bots board, bring Orca to the front), Window (width limits, always on top, AeroSpace
  width and path), Orca (CLI path).

## AeroSpace

Tiling managers float windows that are not standard (a hard max size or no full-screen support makes AeroSpace
treat them as dialogs). Agent Board is a standard window, so AeroSpace tiles it:

```sh
aerospace list-windows --all --format '%{window-id} | %{app-name} | %{window-layout} | %{workspace}'
# 130695 | Agent Board | h_tiles | 1
```

With **Width in AeroSpace** on (Settings, default on when `aerospace` is found; path override available) the app
runs `aerospace resize --window-id <id> width <n>` for its tiled windows at launch and whenever the width
settings change, `n` being the current width kept between the minimum and the maximum. Without AeroSpace nothing
happens. Always on top makes the window floating, so it is not tiled while it is on. A rule like
`[[on-window-detected]] if.app-id = 'dev.hfps.agent-board' run = 'move-node-to-workspace 1'` in
`~/.aerospace.toml` keeps it on a workspace.

## App icon

`resources/glyph.svg` (three stacked cards, the glyph) and `resources/icon.svg` (hfps blue tile, glyph at 0.60 of
the tile, made with hfps-kit's `build-icons.mjs`) are the sources; `scripts/make-icns.mjs` renders
`resources/AppIcon.icns` (macOS grid: 824 px tile on a 1024 canvas, all sizes 16 to 1024). The menu bar item keeps
its template glyph.

## Build and run

Needs macOS 14+, Swift 6 and Xcode's command line tools. No Xcode project: a SwiftPM package.

```sh
cd mac
swift test                       # board rules, CLI parsing, reveal request/response (fake and real Unix sockets)
scripts/build-app.sh             # release build -> mac/build/Agent Board.app, ad-hoc signed
open "build/Agent Board.app"
scripts/build-app.sh --debug     # debug build; --out <dir> picks the folder
```

The app is ad-hoc signed (development). Notarization is done separately, in a Terminal with the keychain
unlocked; it cannot run over SSH.

Environment switches, for screenshots and checks:

| Variable | Effect |
| --- | --- |
| `AGENTBOARD_DEMO=1` | Invented data (`AgentBoardCore/DemoData.swift`) instead of Orca's. Nothing opens. |
| `AGENTBOARD_SELFTEST=open:<orca session id>` | Reads the board, "presses" that agent's card, prints Orca's reply and quits. |
| `AGENTBOARD_APPEARANCE=light\|dark\|system`, `AGENTBOARD_VIEW=list\|projects\|tree` | Starts in that appearance (saved) and view, for screenshots. Demo mode keeps its own settings. |
| `AGENTBOARD_OPEN_SETTINGS=1` (+ `AGENTBOARD_SETTINGS_SCREEN=appearance\|board\|window\|orca`, `AGENTBOARD_SETTINGS_ONLY=1`) | Opens Settings at start (and hides the board window). |
| `AGENTBOARD_WIDTH=<pt>` | Sizes the window to that width 9 s after launch (float it in AeroSpace first). |
| `AGENTBOARD_STATUS_FRAME=1` | Prints the menu bar item's screen frame, to capture it with `screencapture -R`. |
| `AGENTBOARD_SELFTEST=resize` | Prints the window's width limits and what a programmatic resize ends up as, and quits. |

## How the data comes in

The Orca CLI (`/Applications/Orca.app/Contents/Resources/bin/orca … --json`; override in Settings), polled on
the interval you set. It works from outside Orca. The calls are the plugin's and the prototype's:

- `environment list`, then per host (this Mac and every paired server) `repo list --environment <env>` and
  `worktree ps --limit 10000 --environment <env>`;
- floating workspace chats: their session ids come from Orca's session store, read-only with `/usr/bin/sqlite3`
  (`agent-session-domain.db`), then `agent show <id>` for each;
- card actions: `worktree set --environment <env> --worktree <selector> --read`.

`AgentBoardCore/Sources.swift` turns the answers into the board (projects by Git remote, one Bots project for every bot home, display names,
parents and children across hosts, card status priority). Polling only: live events over the runtime socket
(`agentSession.subscribeStatus`, `runtime.clientEvents.subscribe`) were not tried; polling every 15 s is cheap
because the slow calls (`repo list`, floating chats) are cached.

## How opening works

Orca's CLI can only move the window of the machine it talks to, so for a paired server it moves that server's
window. The app does what Orca's own CLI does in `paired-terminal-desktop-reveal.js` and asks **this Mac's
desktop runtime** to reveal the agent, with the local runtime RPC `terminal.reveal`:

```json
{"id": "<uuid>", "authToken": "<token>", "method": "terminal.reveal",
 "params": {"worktreeId": "<the server's worktree id>", "tabId": "structured-agent-session-<orcaSessionId>",
            "leafId": "<leaf>", "executionHostId": "runtime:<environment id>"}}
```

- `tabId` and `leafId` are the agent's `paneKey` (`<tabId>:<leafId>`, from `worktree ps`); a terminal agent's pane
  key has the same shape.
- `executionHostId` is `local` for this Mac's own workspaces and `runtime:<environment id>` (URI-encoded) for a
  paired server's.
- The transport is the Unix socket named in `~/Library/Application Support/orca/orca-runtime.json`
  (`transports[].kind == "unix"`), newline-delimited JSON, with the `authToken` from that file. The socket's
  folder must be private to the user, as in Orca's own client. The token is read when needed, only written to
  the socket, never logged, stored or printed (its `description` is redacted).
- Success is `result.reveal.navigated: true`. Anything else is shown as a message; for this Mac's own
  workspaces the app then falls back to `orca worktree activate --environment local`. Paired servers have no
  fallback, only the message. A workspace header (no agent) opens its newest agent.
- The floating workspace's chats open the same way.

Code: `AgentBoardCore/Reveal.swift` (request encoding, response decoding, `RuntimeTransport`, the POSIX socket
transport, `RevealClient`). The tests drive it with a fake transport and with a real throw-away Unix socket.

## Layout

```
mac/
  Package.swift
  Sources/AgentBoardCore/   Model, Sources (CLI -> board), OrcaCLI, Reveal, DemoData: no UI, all tested
  Sources/AgentBoard/       SwiftUI app: BoardStore, cards, views, Settings, window and menu bar item
  Tests/AgentBoardCoreTests/
  scripts/build-app.sh      assembles and ad-hoc signs "Agent Board.app"
  scripts/window-id.swift   prints a window id for `screencapture -l`
```

## Window width, checked

With the default limits (380 to 520 pt) an accessibility request to resize the window to 1400 pt wide ended at
**520 pt** (`set size of window 1 to {1400, 800}` through System Events answered `520, 800`). Settings changes
take effect immediately.

## Limits

- Polling, not live events.
- The plugin in the repository root stays in maintenance; this app is the main product from here on.
