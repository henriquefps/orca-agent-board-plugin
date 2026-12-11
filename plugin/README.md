# Agent Board for Orca: the plugin

An [Orca](https://github.com/stablyai/orca) plugin that lists your coding agents the way you work with them:
one list of chats across every machine Orca reaches, newest first, with what each one needs from you.

Orca lets one agent start many workers in their own worktrees, often on other machines, and merge their
work back. The built-in sidebar shows workspaces; Agent Board shows **agents**:

- **One list across hosts.** This computer and every paired Orca server, in one place.
- **Parents, not workers.** "Hide children" keeps only the chats you talk to. Each one says how many child
  workspaces it has and whether any of them is running, failed or waiting for you.
- **One project per repository.** Clones of the same Git remote on different machines are one project.
- **What needs you first.** Needs you, failed, running and unread each have their own icon, colour and
  label; finished and seen agents fade back.
- **Cards your way.** The **Card elements** button in the header picks which parts of a card show (project,
  machine, parent, last reply, status label, children, agent kind, time, subagents, terminal tag).
- **Card actions.** The ⋯ button on each card copies the agent's Orca session id
  (`orca_session_id:…`, ready to message it), marks its workspace read, or copies the workspace's folder.
- **Click to open.** An agent opens in this computer's Orca window, also one on another machine (see
  [Known limits](#known-limits)).
- **Three views:** List (agents by last activity), Projects (grouped by repository, children nested under
  their parent) and Tree (the full parent/child chain across hosts and projects).

| List | Projects | Tree | Every status |
| --- | --- | --- | --- |
| ![List view: agents by last activity, children hidden](docs/screenshots/list.png) | ![Projects view: one group per Git repository](docs/screenshots/projects.png) | ![Tree view: the parent and child chain](docs/screenshots/tree.png) | ![Cards in each status: running, needs you, blocked, a parent whose child needs you](docs/screenshots/statuses.png) |

Rendered by `orca plugin shot` from the invented fixtures in [`src/fixtures.ts`](src/fixtures.ts).

> **This plugin runs its own code.** It is a `trusted-worker` plugin: a small Node.js process on your
> computer that reads your agents through the Orca CLI, the only source of parent and child workspaces,
> other machines and last replies. It sends nothing over the network and collects no data. Orca asks you
> to approve it before it loads; [What Orca asks you to approve](#what-orca-asks-you-to-approve) lists
> everything it is granted and why.

## The Mac app is the recommended version

The native [Agent Board for macOS](../mac/README.md) shows the same board in its own window and goes further:
opening any agent, also one on a paired Orca server, in this Mac's Orca window, a quick switcher, keyboard
navigation, pull request status and closing merged worktrees. This plugin stays in maintenance.

## Where the files are

The plugin's code and docs are in this folder, `plugin/`. Its manifest, `orca-plugin.json`, stays at the
repository root, with `main` and the panel `entry` pointing into `plugin/src/`: Orca installs a plugin from a Git
repository by reading the manifest at the repository root (only catalogs can name a subfolder), so the root keeps
installs and `orca plugin update` working.

## Install

Agent Board runs its own code (a worker), so Orca asks you to approve it before it loads. It needs Orca
1.4.259 or newer.

**From GitHub:** in Orca, Settings → Plugins → Install from link, and paste
`https://github.com/henriquefps/orca-agent-board-plugin`. Or from a terminal:

```sh
orca plugin install henriquefps/orca-agent-board-plugin --json
# exits 3 (approval_required) and prints what it would grant and a fingerprint; after reading it:
orca plugin install henriquefps/orca-agent-board-plugin --approve <fingerprint>
```

Orca installs the newest `vX.Y.Z` tag, else the default branch, pinned to the exact commit.

**From a local folder:** clone the repository and run `orca plugin install /path/to/orca-agent-board-plugin`,
the repository root, where the manifest is (the same approval follows). Orca refuses a plugin folder that
contains symlinks, so install from a clone where you have not run `npm install`, or delete `plugin/node_modules/`
first; it is only needed for type checking.

On Linux the CLI is `orca-ide` outside Orca's own terminals.

### What Orca asks you to approve

- **Runs its own code** in a separate Node.js process on the Orca host, with your user account's access to
  that machine (`trusted-worker`). The worker runs the Orca CLI, for floating workspace chats the
  `sqlite3` command (read-only), and, when you press a ⋯ copy action, the platform's clipboard tool.
- The capabilities below.
- What it contributes: the **Agent Board** panel in the right sidebar, the **Agent Board: Show** command,
  the **need you** status bar item, the events it listens to and three settings.

### Capabilities and why

| Capability | Used for |
| --- | --- |
| `workspace:read` | `workspace.list` and `project.list` (the board when the Orca CLI is missing, and finding a workspace to open); `workspace.changed`, `workspace.created`, `workspace.removed` events to refresh. |
| `agent:read` | `agents.list` (agents when the CLI is missing, and the terminal of a terminal agent); `agent.status.changed` to refresh live. |
| `workspace:write` | `workspace.open` and `terminal.focus` to show an agent in Orca; `commands.run` to show the floating workspace and, as a fallback, the right sidebar. (Mark workspace as read goes through the Orca CLI, like the board itself.) |
| `settings:own` | The three settings below. |

The status bar item and the panel ↔ worker requests need no capability. Panel state (view, filters, host,
card elements, collapsed groups) is kept by Orca for the plugin and needs no `storage:own`.

## Features

- **Header:** "updated Xs ago", the host filter (All hosts or one host), **Card elements** and Refresh.
- **Card elements** (the layers button, next to Refresh): opens a section under the header with one
  switch per card element, all on by default: Project / workspace, Machine (the host chip), Parent (the
  "child of …" line), Last reply ("Agent: …" / "You: …"), Status label (the badge text), Children summary,
  Agent kind, Time, Subagents and Terminal tag. **Show all** turns them all back on; the button again, or
  the close button, closes the section. The status icon, the left bar and tint and the title always show.
  The choice applies to every card in every view and is remembered across reloads and Orca restarts.
  When some are hidden the button is accent-toned and its tooltip says how many ("Card elements (3
  hidden)"). A row whose elements are all hidden goes away (no empty chip line or meta row).
- **Views:** List (default), Projects and Tree, and search over titles, projects, workspaces and messages.
- **Filters**, matched per agent, not per workspace: **Needs me** (waiting, blocked or unread, or the most
  recent chat of a workspace whose child waits), **Running**, **Unread**, **Hide children** (List only, on
  by default) and **Hide idle** (workspaces without an open agent; on by default). Chip counts count agents.
- **Agent cards:** project/workspace and host chips first (plain badges with the host name; pressing
  them opens the agent like the rest of the card); for a child workspace, a muted line
  `⑂ child of <project>/<workspace>`, `on <the parent's host>` (only when it is another machine) and
  `· <the parent's most recent chat>`, which opens the parent when pressed; then the status icon (an
  animated spinner while running) beside the title, the card's only status icon; "Agent: <last reply>";
  then the status badge (text only), the children summary (on the workspace's most recent chat only: how
  many descendant workspaces, and how many of them need you, failed, are running or unread, each in its
  tone), agent kind, relative time, subagents and "terminal" for a terminal agent. The parent line shows
  in every view. Any of these can be hidden with **Card elements**.
- **One status per card**, most urgent first, with the prototype's signals (left bar, card surface, icon,
  title weight, badge), all in Orca's theme tones:
  - needs you: warning bar, tinted and outlined card, warning icon, semibold title, warning badge. The
    most recent chat of a workspace whose child needs you looks the same.
  - failed or interrupted: danger bar and outline, error icon, semibold, danger badge.
  - running: accent bar, spinner beside the title, semibold, accent badge.
  - unread: amber (warning) bar like Orca's bell, bell icon, semibold, warning badge.
  - done: no bar, a neutral check, regular title, muted reply, the word "done" as quiet text.
- **Projects:** one collapsible group per Git remote across hosts. A display name you set in Orca (one
  that differs from the folder name) wins on any host, else this computer's. Children nest under their
  parent; a child whose parent is in another project says "child of …".
- **Tree:** the whole parent/child chain across hosts and projects.
- **⋯ Actions** (the button at the right of each card's title, in every view; it never opens the agent):
  pressing it shows an actions row at the bottom of that card, pressing it again hides it, and only one
  card's row is open at a time (not remembered across reloads).
  - **Copy Orca session id** copies exactly `orca_session_id:<id>` (for example
    `orca_session_id:0b1c2d3e-4f50-4617-8a9b-c0d1e2f30415`), the address other agents and the `orca`
    CLI take. It is disabled, with "This agent has no Orca session id yet", for a terminal agent that has
    not reported to Orca, and when the board runs without the CLI.
  - **Mark workspace as read** runs `orca worktree set --environment <host> --worktree <workspace> --read`
    and refreshes the board. Orca keeps read state per workspace, so it clears the workspace's unread dot
    for every agent in it, on whichever machine it lives. Shown only on an unread card or a card in an
    unread workspace; not for floating workspace chats, and it needs the CLI.
  - **Copy workspace path** copies the workspace's folder on its machine (the tooltip names the machine).
    Not for floating workspace chats.
  - Copying: the host API has no clipboard, so the worker writes it with the platform's tool, the text on
    stdin and never in a command line: `pbcopy` on macOS, `clip.exe` on Windows, and on Linux `wl-copy`,
    else `xclip -selection clipboard`, else `xsel --clipboard --input` (only those found on `PATH`). The
    card then says "Copied …" for a few seconds. When no tool works it shows the text in a code box to
    select and copy by hand, and why.
- **Click** an agent or workspace to show it in Orca.
  - This computer: it opens in this window: `terminal.focus` for a terminal agent, else
    `workspace.open`, else `orca worktree activate`.
  - This computer's chat: its own tab is focused with Orca's local `terminal.reveal`, else the workspace.
  - A paired Orca server: since 0.1.7 it opens **in this window**, chats included: the board asks this
    computer's own Orca (over its local socket, the same call the Orca CLI falls back to) to reveal the
    agent's pane, or one of the workspace's terminals. If that fails, it falls back to the CLI's
    `orca terminal switch --environment <server>` (a workspace with only chats gets a temporary
    terminal titled "Agent Board", closed again right away) and says so: that moves the Orca window **on
    that machine**, not this one.
- **Floating workspace:** a click on one of its chats maximizes it. When it is closed, Orca does not let
  plugins open it, so the panel says: "The floating workspace is closed. Press ⌘⌥A (Ctrl+Alt+A on
  Windows/Linux) to open it, then click the chat again." (dismissible).
- **Status bar:** "N need you", hidden at zero: the List's **Needs me** chip with the default filters, on
  every host (children count once, through their parent's summary). Pressing it shows the panel.
- View, filters, host filter, card elements, collapsed groups and the last open failure (until dismissed)
  are remembered.

## Settings

| Setting | Default | |
| --- | --- | --- |
| Default view | List | The view a panel opens with until you pick one; changing it switches open panels. |
| Refresh every (seconds) | 15 | How often an open panel re-reads Orca, on top of live events. |
| Include floating workspace chats | on | Lists this computer's floating workspace chats (see Known limits). |

## How it gets its data

The worker prefers the plugin host API for what it covers (events, opening, focusing) and reads the
board from the Orca CLI, because the host API has no parent/child links, Git remote identity, linked PRs,
per-agent unread or outcome, last replies or other Orca servers. One `orca worktree ps` per host gives all
of that in one call; `environment list` names the hosts and `repo list` the projects (cached for two
minutes). [docs/orca-data-sources.md](../docs/orca-data-sources.md) lists what each source gives.

- **The Orca CLI** is found without configuration: `ORCA_CLI_COMMAND` when set, else the CLI launcher in
  the resources of the Orca app that runs the worker (`bin/orca` on macOS, `bin/orca-ide` on Linux,
  `bin/orca.exe` on Windows), else the usual install places, else `orca-ide` on Linux (never a bare `orca`,
  which can be the GNOME screen reader) or `orca.exe` on Windows from `PATH`.
- **Without the CLI**, or when it cannot read this computer, the board falls back to `workspace.list`,
  `project.list` and `agents.list` and says which features are off.
- **Refresh:** live on agent and workspace events, plus a poll while a panel shows (the setting above).
  With no panel open nothing polls except the status bar count: at most one `worktree ps` per host per
  minute.

## Known limits

- **Floating workspace chats** are listed on this computer only. Neither the CLI nor the host API lists
  them, so the worker reads their ids from Orca's local session store (`agent-session-domain.db` in Orca's
  user data folder, read-only, with the `sqlite3` command) and asks `orca agent show` for each. Without
  `sqlite3` or the file, the floating workspace is left out silently. Clicking one shows the floating
  workspace if it is open; plugins cannot open it, so when it is closed the panel tells you its shortcut.
- **Agents on other machines open here through a local Orca call that is not part of the plugin API.**
  The host API's `workspace.list` leaves paired servers out, and the CLI's `--environment <server>`
  commands move **that server's** window, so the board uses `terminal.reveal` on this computer's own Orca
  runtime (it reads the socket file in Orca's user data folder; the token is never logged). It needs Orca's
  window to be running here, and a later Orca may change it. When it fails, the board falls back to
  `terminal switch` and tells you the agent opened on the other machine. Checked on Orca 1.4.304. In that
  fallback a chat-only remote workspace may briefly get a temporary "Agent Board" terminal; if a crash
  ever leaves one behind, its title says where it came from and you can close it.
- **Chat-tab focus** uses the same call; when it fails, the window shows the agent's workspace with
  whatever tab was last active there.
- **Windows:** Orca starts plugin workers without `APPDATA`/`LOCALAPPDATA`, which the Orca CLI needs. Since 0.1.6
  the board derives them from your user profile folder for the CLI and clipboard tools (see
  [docs/orca-data-sources.md](../docs/orca-data-sources.md)).
- **Needs the Orca CLI:** parent and child workspaces, other Orca servers, one project per Git remote,
  display names from other hosts, linked PRs, last replies, per-agent unread and failed/interrupted
  outcomes.
- Pressing the status bar item shows the panel through `orca plugin open`; if that fails it toggles the
  right sidebar.
- The panel draws at most 60 agent cards at a time; **Show more** adds 60 more.
- **No right-click menu.** Orca's plugin components have no context menu or secondary click, so the card
  actions sit behind the ⋯ button, like the ⋯ on Orca's own Agent Session History cards.
- **Copying on Linux** needs `wl-copy` (Wayland) or `xclip`/`xsel` (X11) installed; without one, the board
  shows the text to copy by hand.

## Develop

In this folder:

```sh
npm install          # TypeScript and Node typings, for type checking only
npm run types        # writes Orca's typings to ../.orca/types (orca plugin dev load does it too)
npm run typecheck    # tsc -p .
npm test             # orca plugin test, run from the repository root
npm run check        # orca plugin validate and check: renders src/panel.check.ts scenarios from invented fixtures
```

The `orca plugin` commands take the repository root, where the manifest is: `orca plugin validate . --json`,
`orca plugin dev watch .` and so on, run from there.

- `src/model.ts`: the board's rules (status, filters, children, views, project names), shared by worker and panel.
- `src/sources.ts`: Orca's answers (CLI JSON, host API) → the board snapshot.
- `src/cli.ts`: finding and running the Orca CLI; floating chats.
- `src/clipboard.ts`: copying from the worker with the platform's clipboard tool.
- `src/reveal.ts`: opening an agent in this computer's window through Orca's local `terminal.reveal`.
- `src/worker.ts`: refresh, events, opening, status bar.
- `src/panel.tsx`: the panel, drawn with Orca's components so it follows Orca's theme.
- [`../prototype/`](../prototype/): the HTML prototype the plugin was ported from, shared with the Mac app (see below).
- [`../docs/roadmap.md`](../docs/roadmap.md): milestones of the plugin and the app.

### The prototype

Needs Node 20+ and the Orca desktop app running. It reads Orca through its CLI
(`ORCA_CLI_COMMAND`, default the macOS app's CLI). From the repository root:

```sh
node prototype/server.mjs    # or npm run prototype in this folder
# open http://localhost:4870
```

It has the same ⋯ card actions: the copies use the browser's clipboard (falling back to the text in a
box), and Mark workspace as read asks the server, which runs `orca worktree set … --read`.

## License

[MIT](../LICENSE)
