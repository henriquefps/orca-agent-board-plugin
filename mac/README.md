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
| Quick switcher, empty / with a query (0.5.0) | ![Switcher before typing: needs you first, then running](docs/screenshots/switcher-empty-dark.png) | ![Switcher with "pay" typed](docs/screenshots/switcher-query-dark.png) |
| Keyboard selection on a card (0.5.0) | ![Selected card, dark](docs/screenshots/selected-card-dark.png) | ![Selected card, light](docs/screenshots/selected-card-light.png) |
| Keyboard selection on a Projects header, Settings (0.5.0) | ![Collapsed Projects group selected with ←](docs/screenshots/projects-header-selected-dark.png) | ![Settings, Quick switcher](docs/screenshots/settings-switcher-dark.png) |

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

## 0.5.0 notes

### Part A: PR status and closing merged worktrees

| | Dark | Light |
| --- | --- | --- |
| List, PR status on cards | ![List with PR status, dark](docs/screenshots/list-prs-dark.png) | ![List with PR status, light](docs/screenshots/list-prs-light.png) |
| Projects, PR status in headers | ![Projects with PR status, dark](docs/screenshots/projects-prs-dark.png) | ![Projects with PR status, light](docs/screenshots/projects-prs-light.png) |
| Close merged worktrees | ![Confirmation sheet, dark](docs/screenshots/close-sheet-dark.png) | ![Confirmation sheet, light](docs/screenshots/close-sheet-light.png) |
| After closing | ![Result summary, dark](docs/screenshots/close-result-dark.png) | |

- **PR status next to every `#number`**, in the workspace header (Projects, Tree) and in the List card's first
  meta row (Card elements: "Pull requests", on by default). One compact badge per PR: a state icon and the number
  (open: `git-pull-request` in Orca's link blue; draft: `circle-dashed`, muted; merged: `git-merge` in Orca's
  purple; closed: muted and struck through), then for open and draft PRs the CI rollup (passing: check in a calm
  emerald; failing: x in `Theme.failed`; pending: clock in the working yellow; none: nothing) and the review
  decision (approved: `seal-check`, emerald; changes requested: `chat-circle-dots`, needs-you orange; review
  required: `eye`, muted). The tooltip has the full text ("#42 · Open · checks passing · approved"). Merged and
  closed PRs show their state only. The number still opens the PR.
- **Which PRs:** Orca's `linkedPR` (the one it linked to the workspace, where most PRs are) and the `pr` entries of
  `linkedItems`, once each. A PR linked by number only (Orca has not looked it up yet) gets its URL from the
  repository's GitHub remote. Only github.com PRs get a status.
- **Data from `gh`**, batched and cached (`AgentBoardCore/PullRequests.swift`): one `gh api graphql` query per
  repository (owner/name) with every PR number the board needs as aliases (`p42: pullRequest(number: 42) { number
  state isDraft reviewDecision commits(last: 1) { nodes { commit { statusCheckRollup { state } } } } }`), at most 4
  at once, for every workspace on the board (also hidden ones, since closing needs them). Open and draft PRs are
  asked again at most every 60 s; merged and closed ones are kept for the session; PRs GitHub did not answer are
  retried after 60 s. The refresh runs after each board read but on its own task: the agent polling never waits for
  it. `gh` prints what GitHub answered and exits 1 when one PR is missing, so the answer is read whatever the exit
  status. Without `gh` (looked for in `/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin`), or signed out
  (`gh auth status --hostname github.com`), nothing shows, one line is logged (`agent-board: pull request status
  off: …`), and the check is tried again after 10 minutes.
- **Close merged worktrees.** A worktree is eligible when it is not a main worktree, not a bot's (neither a bot's
  home, `botHome`, nor a Git worktree a bot works in, `bot`), has at least one linked PR, every one of them merged
  (by `gh`), and has no uncommitted changes. A candidate with a running agent is not offered (`--force` would stop
  it). A quiet "Close N merged" button (broom icon) shows in the counts row only when N > 0; the File menu has
  "Close Merged Worktrees…". Both open a confirmation sheet: every eligible worktree (project / name, host, PR
  numbers) checked by default, then the ones that can't be verified, unchecked and disabled, each with the reason.
  The workspace header's right-click menu has "Close worktree…" for an eligible worktree, with the same sheet for
  that one row.
- **Uncommitted changes** are checked with `git status --porcelain` (changed, staged and untracked files; ignored
  files do not count), one batched `sh -s` script per host (`dirtyCheckScript`), never one call per worktree. Orca
  has no field or command that says whether a worktree is dirty: `worktree show` and `worktree ps` have none, and
  `workspace cleanup preview` only reports the first reason a workspace is kept, so it misses dirty worktrees that
  are kept for another reason. So: on this Mac the script runs locally; on a paired server it runs over
  `ssh -o BatchMode=yes -o ConnectTimeout=5 <host> sh -s`, `<host>` being the host of the server's preferred Orca
  endpoint (`environment list` → `endpoints[].endpoint`, e.g. `ws://100.87.163.92:6768`), with this Mac's SSH keys
  and user. If SSH fails (no key, as on Winboat today), the folder is missing, it is not a Git worktree, or the
  host is Windows, the worktree is "can't verify" and is not offered. The check runs for candidates only, at most
  once a minute each, again when the sheet opens, and again right before removing.
- **Removing:** only the checked rows, one at a time, with `orca worktree rm --worktree <selector> --force
  --environment <env> --json`. Before the first removal the app reads Orca again and re-runs the uncommitted
  check; a confirmed worktree that is gone, no longer eligible or now dirty is skipped with the reason
  (`recheck`). The sheet shows progress per row, then "N worktrees closed · N skipped · N failed", and the board
  refreshes. `--force` keeps the local branch on current Orca hosts.
- 20 new tests for part A. Logic and tests in `AgentBoardCore` (`PullRequests.swift`, `CloseMerged.swift`, `Shell.swift`): parsing recorded
  `gh` answers, the rollups, the cache schedule, candidates and rows, the check script against real temporary Git
  folders, SSH failure, the exact `rm` arguments, and the re-check. Demo data has open, draft and merged PRs in
  every CI and review state, three eligible worktrees, one that can't be verified and one with uncommitted changes.
- Removal was tested on real data with a throwaway worktree of this repository linked to an already-merged PR
  (`orca worktree create --pr 16`), closed from the app's sheet; its branch was then deleted. No other worktree
  was touched.

### Part B: quick switcher and keyboard navigation

- **Global quick switcher, ⌥Space.** From any app, even with the board window hidden or on another AeroSpace
  workspace, ⌥Space opens a Spotlight-like panel on the screen with the mouse: a search field and every agent on
  every host (status icon, title, project / workspace, host badge, age). Before typing the order is people-first:
  needs you, then running, then by last activity. Typing ranks fuzzily over title, project, workspace, bot name
  and last message (`AgentBoardCore/Switcher.swift`: substrings beat scattered letters, word starts count, "rps"
  finds "Rewrite product search", every word of the query has to match, accents fold; the last message only
  matches as a substring). It follows the board's host picker and the Floating workspace chats setting and
  ignores the filter pills.
- **Keys in the switcher:** ↑/↓ (and ⌃N/⌃P, Page Up/Down) move; Enter opens the agent in this Mac's Orca (local,
  CachyOS or Winboat, through the same `terminal.reveal` as a card) and closes the panel; ⌘Enter also brings Orca
  to the front whatever the setting; ⌘C copies the `orca_session_id:` (unless text is selected in the field);
  Esc, or clicking anywhere else, closes it. If Orca cannot open the agent, the panel stays open with the reason
  in its footer. ⌥Space again closes it.
- **Why ⌥Space:** ⌘Space is Spotlight, ⌘⌥Space Finder search, and ⌃Space / ⌃⌥Space are macOS's own
  input-source shortcuts (on by default as soon as a second input source exists), which macOS keeps for itself, so
  ⌃⌥Space would often never reach the app. ⌥Space is no macOS shortcut. Some launchers (ChatGPT, Claude's quick
  entry, Raycast) offer it too: if one of them registered it first, Settings says so and another key can be recorded. The cost
  is ⌥Space no longer typing a non-breaking space.
- **Settings, Quick switcher:** turn the shortcut off, or click the recorder and press new keys (⌘, ⌥ or ⌃
  required, or a function key; Esc cancels; "Default" puts ⌥Space back). It warns when macOS already uses the keys
  (read from the system's symbolic hot keys) or when another app registered them first.
- **How the hotkey works:** Carbon `RegisterEventHotKey` (`HotKey.swift`), so no Accessibility permission.
- **How the panel stays out of AeroSpace:** it is a borderless `NSPanel` with `.nonactivatingPanel`, at the
  `.floating` level, `canJoinAllSpaces` and `fullScreenAuxiliary`. It is not a standard window, so AeroSpace never
  manages it: `aerospace list-windows --all` lists only the board window (`h_tiles`, workspace 1) while the panel is
  open, an `on-window-detected` rule for `dev.hfps.agent-board` does not move it, and it shows over the tiled
  windows of whatever workspace is in front. Non-activating: the app you were in stays frontmost (checked with Orca in
  front) and the panel still takes the keyboard.
- **Keyboard navigation on the board,** in List, Projects and Tree: ↑/↓ or j/k move a selection over the cards
  of the current view (and the Projects group headers, and the pinned Bots group); Enter opens the selected card
  (or toggles a selected group); R marks its workspace read when the card menu would offer it; ←/→ on a group
  header collapse or expand it (← on a card in a group collapses the group and selects its header); ⌘F focuses
  search; Esc clears the search, then the selection. In the search field letters type, only ↑/↓, Enter and Esc
  act. The board window no longer opens with the focus in search. The selection is a 1.5 pt ring in the search
  field's focus colour on the card's hover background (no coloured bar); the order of stops is
  `navStops` in Core, tested. A click on a card or header also moves the selection there.
- 21 new tests for part B: the switcher's order, host and floating rules, fuzzy ranking, the navigation stops of
  each view, and the shortcut model.
- Tests after both parts: 104 (63 before 0.5.0; 20 for part A, 21 for part B).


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
| `AGENTBOARD_OPEN_SETTINGS=1` (+ `AGENTBOARD_SETTINGS_SCREEN=appearance\|board\|switcher\|window\|orca`, `AGENTBOARD_SETTINGS_ONLY=1`) | Opens Settings at start (and hides the board window). |
| `AGENTBOARD_SWITCHER=1` (+ `AGENTBOARD_SWITCHER_QUERY=<text>`) | Opens the quick switcher 2 s after launch, with that text typed. |
| `AGENTBOARD_SELECT=<n>` | Selects the board's n-th keyboard stop (0 is the first) 2 s after launch. |
| `AGENTBOARD_WIDTH=<pt>` | Sizes the window to that width 9 s after launch (float it in AeroSpace first). |
| `AGENTBOARD_STATUS_FRAME=1` | Prints the menu bar item's screen frame, to capture it with `screencapture -R`. |
| `AGENTBOARD_SELFTEST=resize` | Prints the window's width limits and what a programmatic resize ends up as, and quits. |
| `AGENTBOARD_SELFTEST=close-list` | Prints every PR's state, the uncommitted check and the close sheet's rows (eligible or why not), and quits. Removes nothing. |
| `AGENTBOARD_OPEN_CLOSE_SHEET=1` | Opens the "Close merged worktrees" sheet once PR states and the uncommitted check are in. |
| `AGENTBOARD_ONLY=<text>` | Shows only workspaces whose name or path contains the text (for checks on a throwaway worktree). |

## How the data comes in

The Orca CLI (`/Applications/Orca.app/Contents/Resources/bin/orca … --json`; override in Settings), polled on
the interval you set. It works from outside Orca. The calls are the plugin's and the prototype's:

- `environment list`, then per host (this Mac and every paired server) `repo list --environment <env>` and
  `worktree ps --limit 10000 --environment <env>`;
- floating workspace chats: their session ids come from Orca's session store, read-only with `/usr/bin/sqlite3`
  (`agent-session-domain.db`), then `agent show <id>` for each;
- card actions: `worktree set --environment <env> --worktree <selector> --read`.
- pull request status: `gh api graphql`, one query per repository (see [0.5.0 notes](#050-notes));
- closing merged worktrees: `git status --porcelain` locally or over SSH, then
  `worktree rm --worktree <selector> --force --environment <env>`.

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
  Sources/AgentBoardCore/   Model, Sources (CLI -> board), OrcaCLI, Reveal, Switcher (ranking, keyboard stops,
                            shortcut), PullRequests, CloseMerged, DemoData: no UI, all tested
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
