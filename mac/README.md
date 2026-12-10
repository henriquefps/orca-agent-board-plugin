# Agent Board for macOS

A native SwiftUI companion to the Agent Board plugin: the same board (agents across every Orca machine, what
needs you first, parents and children, one project per Git remote) in its own window, drawn like
[`prototype/index.html`](../prototype/index.html), with a window width you set yourself and a menu bar count.

| | Dark | Light |
| --- | --- | --- |
| List | ![List, dark](docs/screenshots/list-dark.png) | ![List, light](docs/screenshots/list-light.png) |
| Projects | ![Projects, dark](docs/screenshots/projects-dark.png) | ![Projects, light](docs/screenshots/projects-light.png) |
| Tree | ![Tree, dark](docs/screenshots/tree-dark.png) | ![Tree, light](docs/screenshots/tree-light.png) |
| Settings | ![Settings, dark](docs/screenshots/settings-dark.png) | ![Settings, light](docs/screenshots/settings-light.png) |

Menu bar item: ![Menu bar item with the count of agents that need you](docs/screenshots/menubar.png) (screenshot from 0.2; the glyph is now Phosphor's kanban).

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
  (default view, refresh, floating chats, bring Orca to the front), Window (width limits, always on top, AeroSpace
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
| `AGENTBOARD_SELFTEST=resize` | Prints the window's width limits and what a programmatic resize ends up as, and quits. |

## How the data comes in

The Orca CLI (`/Applications/Orca.app/Contents/Resources/bin/orca … --json`; override in Settings), polled on
the interval you set. It works from outside Orca. The calls are the plugin's and the prototype's:

- `environment list`, then per host (this Mac and every paired server) `repo list --environment <env>` and
  `worktree ps --limit 10000 --environment <env>`;
- floating workspace chats: their session ids come from Orca's session store, read-only with `/usr/bin/sqlite3`
  (`agent-session-domain.db`), then `agent show <id>` for each;
- card actions: `worktree set --environment <env> --worktree <selector> --read`.

`AgentBoardCore/Sources.swift` turns the answers into the board (projects by Git remote, display names,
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
