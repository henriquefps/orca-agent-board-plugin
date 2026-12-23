# Orca Agents for macOS

A native Mac app for [Orca](https://github.com/stablyai/orca). It shows your coding agents across every machine
Orca reaches, in one window: what needs you first, parents and their children, one project per Git remote. Press
a card and the agent opens in this Mac's Orca window, also when it runs on a paired server.

This is the recommended version of Orca Agents. The [Orca plugin](../plugin/README.md) shows the same board inside
Orca's sidebar and stays in maintenance.

<table>
  <tr>
    <th>List</th>
    <th>Projects</th>
    <th>Tree</th>
    <th>Runs</th>
  </tr>
  <tr>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/list-prs-dark.png">
        <img src="docs/screenshots/list-prs-light.png" width="260" alt="List view: every agent by last activity, needs you first in colour, PR badges on cards">
      </picture>
    </td>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/projects-prs-dark.png">
        <img src="docs/screenshots/projects-prs-light.png" width="260" alt="Projects view: one group per Git remote across machines, children nested under their parent">
      </picture>
    </td>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/tree-dark.png">
        <img src="docs/screenshots/tree-light.png" width="260" alt="Tree view: the parent and child chain across machines and projects">
      </picture>
    </td>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/runs-dark.png">
        <img src="docs/screenshots/runs-light.png" width="260" alt="Runs view: one section per orchestration Run, the coordinator first, then each worker's task, state, workspace and PR">
      </picture>
    </td>
  </tr>
</table>

The screenshots follow your GitHub theme (light or dark). They use the invented data of demo mode
(`AGENTBOARD_DEMO=1`), not anyone's chats.

## Install

It needs macOS 14 or newer and the Orca desktop app on this Mac.

**Download.** Get `Orca-Agents-<version>-mac.dmg` from the newest Orca Agents release (tag `agent-board-v…`) on the
[Releases page](https://github.com/henriquefps/orca-agent-board-plugin/releases), open it and drag **Orca Agents** to
**Applications**. It is signed with a Developer ID and notarized by Apple, so it opens without a warning. The
`.sha256` file next to it has its checksum (`shasum -a 256 -c Orca-Agents-<version>-mac.dmg.sha256`).
Coming from a version called Agent Board, delete `/Applications/Agent Board.app`: the settings carry over, since the
bundle id stays `dev.hfps.agent-board` for historical reasons (also the `defaults` domain and the Keychain service).

**Build from source.** It needs Swift 6 (Xcode or its command line tools).

```sh
git clone https://github.com/henriquefps/orca-agent-board-plugin
cd orca-agent-board-plugin/mac
scripts/build-app.sh              # -> build/Orca Agents.app, signed (see below)
open "build/Orca Agents.app"      # or copy it to /Applications first
```

**Signing.** `build-app.sh` signs with the first of:

1. **A "Developer ID Application" identity** in your login keychain (found by that name; `AGENTBOARD_SIGN_IDENTITY`
   picks another). Its Team ID matters: macOS pins the Keychain items the app saves (its OrcaLink pairings) to the
   team, so every later build reads them without asking. The first build asks once whether codesign may use the
   key: type your login password and choose **Always Allow**.
2. **"Agent Board Local Signing"**, a self-signed identity `scripts/make-signing-identity.sh` creates once, with a
   warning. It has no Team ID, so macOS pins Keychain items to one build's code hash: each new build asks once per
   paired machine for access to its pairing.
3. **Ad-hoc**, with the same warning.

A local build has no hardened runtime and is not notarized; `--release` adds the hardened runtime and a secure
timestamp and needs a Developer ID ([Releasing](#releasing)).

**Moving from an older build.** Pairings saved by a build without a Team ID stay pinned to that build. The first
team-signed build asks once per paired machine ("Orca Agents wants to access key Orca Agents link: board:…"): type
your login password and choose **Always Allow**. The app then re-creates that item under its team (same data, no
re-pairing), and later builds read it silently.

It finds Orca's CLI at `/Applications/Orca.app/Contents/Resources/bin/orca` (Settings, Orca, to change it). Paired
Orca servers show up on their own and are read with the CLI until you pair them in Settings, Connection
([below](#connection-orcalink)). Optional: [`gh`](https://cli.github.com), signed in, for pull request status,
and [AeroSpace](https://github.com/nikitabobko/AeroSpace) if you tile windows.

## Features

### Four views

- **List:** every agent by last activity. "Hide children" keeps only the chats you talk to; each one says how many
  child workspaces it has and how many of them need you, run, or are unread. It hides a child only when its parent
  is in the **same project** (the key the board groups by): a child of another project's workspace, or of a bot,
  stays on the list with its "child of …" line.
- **Projects:** one group per Git remote, merged across machines, with children nested under their parent.
- **Tree:** the whole parent and child chain across machines and projects.
- **Runs:** Orca's orchestration Runs: the coordinator, then every worker it dispatched, with which ones are
  finished and waiting for your review ([below](#runs-view)).
- **Header:** the profile picker ("All ▾", [below](#profiles)), the view control, the machines chip and ⚙ on one
  row; search; then one row of filter pills: **Needs you**, **Running** and **Unread** with their counts, a thin
  divider, then **Main** (house), **Recent** (clock and its period, "3d"), **Hide children** (a struck-through branch,
  List only) and **Hide idle** (moon). A pill shows only its icon and count; hover it and its name shows at once in a
  small label under it, without moving anything. A pill that is on is filled. At 150% zoom and up the row may wrap.
- **Search** over titles, projects, workspaces and messages. **⚙** opens the **Card elements** switches, which pick
  which parts of a card show. "updated 2m" at the end of the count row refreshes on a click (so does ⌘R).
- **Needs you** means an agent waiting or blocked on you, or the latest chat of a workspace whose child waits.
  Unread is its own filter.

### Main: only the primary workspaces

<table>
  <tr><th>Main on</th><th>Light</th></tr>
  <tr>
    <td><img src="docs/screenshots/filters-main-dark.png" width="300" alt="The filter row with Main on: only Storefront's main workspace and the bots remain"></td>
    <td><img src="docs/screenshots/filters-main-light.png" width="300" alt="The same in light mode"></td>
  </tr>
</table>

Orca marks each project's primary workspace (`isMainWorktree`), where work usually starts. The **Main** pill shows
only those. Bot chats always stay, and so does the floating workspace when it is shown. The pill is saved with the
other filters and is off by default; the quick switcher ignores it, like every pill.

### Profiles

<table>
  <tr><th>The picker</th><th>Settings, Profiles</th></tr>
  <tr>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/profile-menu-dark.png"><img src="docs/screenshots/profile-menu-light.png" width="300" alt="The profile picker open at the top of the board: All, Personal, Client work (checked) and Side business with ⌘1 to ⌘3, then Edit profiles…"></picture></td>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/settings-profiles-dark.png"><img src="docs/screenshots/settings-profiles-light.png" width="420" alt="Settings, Profiles: three profiles with their shortcuts, move and delete buttons, and the selected profile's projects and bots as checkboxes"></picture></td>
  </tr>
</table>

A profile is a name and a set of projects (the key the Projects view groups by, so a project counts on every machine
it is on) and bots (by bot). Pick one where the title used to be: the board then shows only its projects and bots, in
every view, before the pills, and the pill counts and the group headers count only them. **All** is the board as
before. A project can be in several profiles.

- **Pick:** the picker at the top left, the **Profiles** menu, or ⌘1 to ⌘9 (⌥⌘0 for All).
- **Edit:** Settings, Profiles adds, renames, reorders and deletes profiles, each with a checklist of the projects and
  bots on the board. A project saved in a profile but not on the board now stays in the list, muted, until you untick
  it. On the board, right-click a project header in Projects, or use a card's ⋯ or right-click menu, then
  **Profiles ▸** to tick or untick it in each profile.
- **In no profile:** with at least one profile saved, a project or bot that is in none has a small dashed folder on its
  cards and on its header. Click it and pick a profile. **No profile · 3** in the picker shows only those, and lists at
  the end the ones the current view, pills, search or machine hide, so all of them can be filed there. It is there while
  at least one is in no profile, and lasts until you pick another entry or quit. After the last one, **Back to All**.
- **A folder that gains a Git remote** keeps its profiles: its key changes to the remote and the profiles follow. A
  folder that moves, a machine that is renamed and a remote that changes or is removed make a new key, so the project
  shows as in no profile.
- **Not filtered:** the quick switcher and the menu-bar count always cover everything, like the pills.
- A Run shows in the Runs view when its coordinator or one of its workers is in the profile. A profile with nothing
  to show says so, with an **Edit profiles…** button.

<table>
  <tr><th>Marked cards</th><th>No profile</th><th>After the last one</th></tr>
  <tr>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/no-profile-board-dark.png"><img src="docs/screenshots/no-profile-board-light.png" width="300" alt="The List: the two chats of the Release Watcher bot, which is in no profile, have a small dashed folder next to their time"></picture></td>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/no-profile-only-dark.png"><img src="docs/screenshots/no-profile-only-light.png" width="300" alt="No profile picked: only the cards in no profile, then the notes project under Not shown in this view"></picture></td>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/no-profile-done-dark.png"><img src="docs/screenshots/no-profile-done-light.png" width="300" alt="No profile picked with none left: Every project and bot is in a profile, and Back to All"></picture></td>
  </tr>
</table>

### Forks

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/fork-line-dark.png">
  <img src="docs/screenshots/fork-line-light.png" width="340" alt="A forked chat: Orca's fork icon before the title and the line forked from Checkout redesign · 4m; above it a child of a bot with the bot's avatar in its child of line">
</picture>

A chat forked in Orca shows the fork icon before its title and a line "forked from <source chat> · <age>" (the
source chat's last activity), like the "child of …" line. When the source chat is not on the board it says "forked
from another chat". The fork comes from OrcaLink's chat status (`forkedFrom.sessionId`); a machine read through the
CLI shows nothing, rather than guessing. The line is the **Fork source** card element.

### Machines chip

<table>
  <tr>
    <th>All online, menu open</th>
    <th>One machine offline</th>
    <th>One machine slow</th>
  </tr>
  <tr>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/health-online-dark.png"><img src="docs/screenshots/health-online-light.png" width="260" alt="The machines chip with a green dot and 3, its menu open: All machines, then each machine with its dot and OrcaLink or CLI"></picture></td>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/health-offline-dark.png"><img src="docs/screenshots/health-offline-light.png" width="260" alt="The chip amber with 2/3, its menu saying Build server offline for 4 minutes; its cards stay on the board, dimmed, with an offline mark"></picture></td>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/health-degraded-dark.png"><img src="docs/screenshots/health-degraded-light.png" width="260" alt="The chip amber with 3, its menu saying Home server slow 12s"></picture></td>
  </tr>
</table>

The chip in the title row sums up every machine in one dot: **● 4** green when all are online, **● 3/4** amber when one
is offline (amber **● 4** when one is only slow or reconnecting), red when one fails to authenticate. It is also the
machine picker: a click opens the menu with **All machines** and each machine with its dot, what is wrong ("offline ·
4m", "slow · 12s", "error · auth") and how the board reads it (OrcaLink or CLI). With one machine picked the chip shows
its name ("● Build server"). Hover the chip for each machine's last good fetch, last error and how long the fetch took.

When a machine drops off, its workspaces and cards stay on the board, dimmed and marked offline, instead of
vanishing. They leave the Needs you, Running and Unread counts and the menu bar count, and go after 30 minutes.

### Runs view

<table>
  <tr>
    <th>A Run and its workers</th>
    <th>A gate, a question, older Runs</th>
    <th>Review filter</th>
  </tr>
  <tr>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/runs-dark.png"><img src="docs/screenshots/runs-light.png" width="260" alt="A Run: its objective, hosts and task counts, the coordinator's card, then a running worker, one that needs you, one awaiting review, a failed one and a finished one"></picture></td>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/runs-collapsed-dark.png"><img src="docs/screenshots/runs-collapsed-light.png" width="260" alt="The first Run collapsed; the second Run has a worker that asked a question, a task waiting on a gate and a finished one; Show 1 older Run at the end"></picture></td>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/runs-review-dark.png"><img src="docs/screenshots/runs-review-light.png" width="260" alt="The Review pill on: only the worker that finished with an open pull request"></picture></td>
  </tr>
</table>

For working as coordinator → workers → PR → review → merge. Each orchestration Run gets a section: its objective,
the machines it uses, how many tasks run, wait, failed or are done, and **"N to review"**. Inside, the
coordinator's chat comes first, then one card per task with its worker's state, agent and model, workspace and PR.
A click opens the worker's chat in Orca.

- **Review:** a worker that finished, with an open pull request on its workspace and no pending gate, gets a quiet
  blue **Review** tag. The **Review** pill (Runs view only) keeps just those. They are not "needs you" and not in
  the menu bar count: Needs you is still only an agent waiting on a prompt.
- **Waiting on a gate**, **asked a question** or **escalated** (nobody answered yet), and **failed**, **stopped** or
  **lost** workers get the board's waiting and failed colours.
- Runs with activity in the Recent period (14 days with Recent off) show, plus any Run with a live worker or
  something waiting; **Show older Runs** brings the rest. Search matches the objective, task text, branch and PR
  number. Long Runs show their 5 newest tasks and everything still going on; **Show N more** opens the rest.
- Runs on paired servers are included, and a worker a Run here started on a paired server shows with its
  workspace there. Runs are read only while the view is on screen, every 30 s, and never changed.

### Status counts and Collapse all

<img src="docs/screenshots/projects-collapsed-dark.png" width="300" alt="Projects view with every group collapsed: status counts in each header, Expand all next to the counts">

Each project header shows how many of its agents run, need you, failed, are unread or are done, with the cards'
own icons and colours, also when the group is collapsed. **Collapse all** (or **Expand all**) next to the counts
closes or opens every visible group at once.

### Bots

<table>
  <tr><th>Dark</th><th>Light</th></tr>
  <tr>
    <td><img src="docs/screenshots/bots-by-bot-dark.png" width="300" alt="The Bots group: Release Watcher collapsed with its status counts, Researcher open with its picture, its Home Chat first, three newer chats and Show 2 more"></td>
    <td><img src="docs/screenshots/bots-by-bot-light.png" width="300" alt="The same in light mode"></td>
  </tr>
</table>

- **One Bots group.** Orca's bots from every machine share one "Bots" group, with a host badge per machine, and
  each chat shows its own title, as in Orca's sidebar.
- **One sub-group per bot.** Its header has the bot's avatar, name and machine, and its status counts while
  collapsed. Bots collapse like project groups (remembered, and **Collapse all** covers them); on the keyboard each
  bot header is a stop, and ← on a bot's chat collapses that bot.
- **Home Chat first.** Each bot has one Home Chat (Orca's house icon), shown first however old or idle it is. A bot
  without one shows nothing there. The Home Chat obeys the filters like any chat.
- **Then three chats.** After the Home Chat, the bot's 3 newest other chats, plus every chat that needs you or is
  running. "Show N more" opens the rest, "Show less" closes them again, remembered per bot.
- **Avatars.** The picture you uploaded in Orca (read once per version over OrcaLink and cached), or the emoji you
  picked. Orca draws its mascots itself, so a mascot (and any bot on a machine read through the CLI) shows a circle
  with the bot's initial in a colour taken from its name. List cards and the "child of …" line show the same avatar,
  smaller, before "Bots / <bot>".
- **Show bots board** (Settings, Board): pins the Bots group at the top of every view and takes it out of the
  regular list, so a bot chat never shows twice.

### Recent filter

<table>
  <tr>
    <th>Recent on (7d)</th>
    <th>Right-click for the period</th>
  </tr>
  <tr>
    <td><img src="docs/screenshots/projects-recent-on-dark.png" width="300" alt="Projects view with the Recent pill on: the clock and 7d, filled"></td>
    <td><img src="docs/screenshots/recent-period-menu-dark.png" width="360" alt="The Recent pill's menu: 1, 3, 7, 14 and 30 days"></td>
  </tr>
</table>

The **Recent** pill (a clock and its period, "7d") hides workspaces with no activity in the period. Anything that needs you or is running
shows however old it is, and the counts follow the filter. Right-click the pill to pick 1, 3, 7, 14 or 30 days;
Settings, Board has the same choice.

### Card actions: the ⋯ button and right-click

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/list-dark.png">
  <img src="docs/screenshots/list-light.png" width="300" alt="List view with the ⋯ button at the right of each card title">
</picture>

The ⋯ at the right of each card title, or a right-click anywhere on the card, offers:

- **Reply…**, on chat cards: opens the [reply field](#reply-from-the-card).
- **Rename…**, on chat cards: [renames the chat](#rename-a-chat) in Orca.
- **Copy Orca session id:** `orca_session_id:…`, the address other agents and the `orca` CLI take.
- **Mark workspace as read**, when the card or its workspace is unread: clears the workspace's unread flag
  (`orca worktree set --read`) and the read mark of every chat and agent in it (`agentActivity.setRead` on the machine
  that runs them: this Mac's Orca over its runtime socket, a paired server over OrcaLink). Without OrcaLink to that
  server its chats stay unread, and the toast says so.
- **Copy workspace path:** the folder on its machine.

A right-click on a workspace header offers the last two, and "Close worktree…" when the worktree can be closed.
A left click still opens the agent.

<table>
  <tr>
    <th>The ⋯ menu</th>
    <th>Right-click on a card</th>
  </tr>
  <tr>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/card-menu-dark.png">
        <img src="docs/screenshots/card-menu-light.png" width="340" alt="The ⋯ menu open on a card: Reply, Copy Orca session id, Copy workspace path">
      </picture>
    </td>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/card-context-menu-dark.png">
        <img src="docs/screenshots/card-context-menu-light.png" width="300" alt="The right-click menu open on a card, with the same actions">
      </picture>
    </td>
  </tr>
</table>

### Rename a chat

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/rename-dark.png">
  <img src="docs/screenshots/rename-light.png" width="340" alt="A card's title turned into a field with the current title selected">
</picture>

**Rename…** (⋯ menu, right-click, or **E** on the selected card) turns the title into a field with the current title
selected. Enter saves, Esc or a click elsewhere cancels. The card shows the new title at once, and Orca's own window,
sidebar and phone get it too. The board sends `agentSession.rename` over the machine's OrcaLink, offered when the
machine advertises renaming for paired devices (`agent-session.rename.phone.v1`). A machine read through the CLI
shows the item disabled, with "needs pairing". An empty title changes nothing: Orca has no way back to its automatic
name once a chat is renamed.

### Reply from the card

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/reply-field-dark.png">
  <img src="docs/screenshots/reply-field-light.png" width="340" alt="A card with the reply field open: a short answer typed, Send and Cancel below">
</picture>

Answer an agent without leaving the board.
- A chat that finished its turn with a question shows a quiet **Reply** button.
- A chat blocked on a prompt in Orca (needs you) shows **Answer in Orca** instead, because a typed message would only queue behind the prompt.
- Every chat has **Reply…** in the ⋯ and right-click menu, and **Space** opens it on the selected card.

In the field:
- **Enter** sends, **Shift+Enter** adds a line, and **Esc** cancels.
- The card then says **Sent** or **Queued**.
- If sending fails, the text stays in the field with the reason.

Nothing is sent without Send or Enter. The app uses `orca agent send`, never `--now`, followed by `orca agent wait`.

### Suggested replies

<table>
  <tr><th>Card with a suggestion</th><th>Reply field, ghost text</th><th>Quick switcher</th></tr>
  <tr>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/suggestion-card-dark.png">
        <img src="docs/screenshots/suggestion-card-light.png" width="260" alt="Cards with a quiet line under the state row: an arrow and Orca's suggested reply, truncated">
      </picture>
    </td>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/suggestion-ghost-dark.png">
        <img src="docs/screenshots/suggestion-ghost-light.png" width="260" alt="The reply field open on a card, the suggestion as grey ghost text with a tab key hint">
      </picture>
    </td>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/suggestion-switcher-dark.png">
        <img src="docs/screenshots/suggestion-switcher-light.png" width="320" alt="Quick switcher rows with the suggestion as a second muted line">
      </picture>
    </td>
  </tr>
</table>

Orca's chat composer suggests your next reply (ghost text, Tab accepts it). The board shows that same suggestion,
always (no setting since 0.9.1), on machines connected over OrcaLink:

- **On the card:** one quiet line, `↳ <suggestion>`, under the state row, truncated, the full text in the tooltip.
  A click opens the reply field with the text, all selected, so typing replaces it.
- **In the reply field:** when the field is empty, the suggestion is ghost text; **Tab** takes it. Enter sends,
  as always; nothing is sent without Send or Enter, through the same `orca agent send` (never `--now`).
- **Only for an idle chat:** a chat that is working or blocked on a prompt shows no suggestion (needs-you cards keep
  **Answer in Orca**), as Orca's composer.
- **Quick switcher:** a row with a suggestion shows it as a second muted line.
- **Kept until it is answered:** a suggestion stays after you read the chat, as in Orca's composer, and goes away
  when Orca clears or replaces it, the chat starts a new turn, or you send the chat a message. If that happens while
  the field holds the untouched suggestion, the field says **Outdated** and won't send it until you edit or clear it.

**What it costs.** Orca only makes a suggestion for a turn that ends while some reader (its window, the phone app,
or now the board) watches the chat, so the board subscribes to chats over OrcaLink. Each turn that ends while the
board watches a chat costs one small model request on that chat's model (Claude Code's own suggestion, on the warm
cache; for Codex a low-effort sample). It watches whether or not the board window shows, so the suggestion is
ready when you look, and keeps the cost bounded:

- only chats on machines on OrcaLink that advertise `agent-session.prompt-suggestions.v1`;
- only chats that are working (so the board is attached when the turn ends), and chats that need you or finished
  unread within the last 10 minutes (to pick up the suggestion Orca keeps);
- only chats the board shows (machine picker, profile and filters), at most 12, newest first; a chat with an open reply field
  comes first. Everything else is unsubscribed; a suggestion already received stays on its card.

A machine without OrcaLink or without the capability shows no suggestions; a note in Settings › Connection says
which machines give them. Suggestion text stays in memory: the log only has its first two words and length.

### Quick switcher

<table>
  <tr>
    <th>⌥Space, before typing</th>
    <th>With a query</th>
  </tr>
  <tr>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/switcher-empty-dark.png">
        <img src="docs/screenshots/switcher-empty-light.png" width="400" alt="Quick switcher before typing: Needs you first, then Recent with a project, a chat and a workspace">
      </picture>
    </td>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/switcher-query-dark.png">
        <img src="docs/screenshots/switcher-query-light.png" width="400" alt="Quick switcher with pay typed: the Payments API project first, then matching chats across machines">
      </picture>
    </td>
  </tr>
</table>

**⌥Space** from any app opens a Spotlight-like panel to find something and go there, on any machine, even when the
board window is hidden or on another AeroSpace workspace. It is not a second board: no previews, no new chats.

- **Before you type:** what needs you comes first, then **Recent** (the last 20 agents, projects and workspaces you
  opened from the switcher or the board, newest first), then the other agents: running first, then by last activity.
- **Typing** ranks fuzzily over title, project, workspace, bot name and last message ("rps" finds "Rewrite product
  search"). It also lists **projects** (folder icon, one row per machine) and **workspaces with no chat**
  (branch icon: terminal-only or empty). A full or prefix match on a project's name puts the project above its
  chats. A recent item only wins a tie.
- **Enter** opens the agent in this Mac's Orca. On a project it opens the project's main workspace on that machine;
  on a workspace, that workspace. Both work for this Mac and for paired servers: the workspace's newest agent is
  revealed when it has one, otherwise the workspace itself is focused. **⌘C** copies an agent's session id (agents only)
  and **⌥⌘C** the workspace's path (not for a project with several workspaces, or a path the board doesn't know).
- **The menu-bar item** shows how many agents need you. When that is above 0, a left click opens the switcher with
  the first of them selected; a right click shows the menu.
- **Settings › Quick switcher** changes or turns off the shortcut, and turns on a macOS notification when an agent
  starts needing you (off by default); clicking it opens the switcher on that agent.

The switcher follows the board's machine picker (the chip) and the Floating workspace chats setting, not the filter pills or the profile. It
needs no Accessibility permission, and the panel is not a window AeroSpace tiles.

### Keyboard selection

<table>
  <tr>
    <th>A selected card</th>
    <th>A selected Projects header</th>
  </tr>
  <tr>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/selected-card-dark.png">
        <img src="docs/screenshots/selected-card-light.png" width="340" alt="A card selected with the keyboard: a thin ring on the hover background">
      </picture>
    </td>
    <td><img src="docs/screenshots/projects-header-selected-dark.png" width="340" alt="A collapsed Projects group header selected with the left arrow"></td>
  </tr>
</table>

↑/↓ or j/k move a selection over the cards and group headers of the current view. Enter opens the card (or
toggles the group), R marks its workspace read, and ←/→ collapse or expand a group. The selection is a thin ring,
no coloured bar. See [Keyboard shortcuts](#keyboard-shortcuts).

### Pull request status

Every `#number` in a workspace header (Projects, Tree) and in a List card gets a badge: its state, and for open
and draft PRs the CI checks and the review decision. The List and Projects screenshots at the top show each kind:

| Badge | Meaning | In the screenshots |
| --- | --- | --- |
| Pull request icon, blue | Open | #42 (checks passing, approved), #55 (checks failing, changes requested), #57 (checks pending, review required) |
| Dashed circle, muted | Draft | #58 |
| Merge icon, purple | Merged | #47, #48, #49, #53 |
| Struck through, muted | Closed | |

The tooltip has the full text ("#42 · Open · checks passing · approved"), and the number opens the PR. The data
comes from `gh`, one batched query per repository, cached. Without `gh`, or signed out, nothing shows.

### Close merged worktrees

<table>
  <tr>
    <th>The confirmation sheet</th>
    <th>After closing</th>
  </tr>
  <tr>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/close-sheet-dark.png">
        <img src="docs/screenshots/close-sheet-light.png" width="320" alt="Close merged worktrees sheet: three ready to close, one that can't be verified">
      </picture>
    </td>
    <td><img src="docs/screenshots/close-result-dark.png" width="320" alt="The same sheet after closing: 3 worktrees closed"></td>
  </tr>
</table>

A worktree can be closed when every PR linked to it is merged, it has no uncommitted changes, no agent is running
in it, and it is neither a main worktree nor a bot's. When there are some, a quiet **Close N merged** button shows
next to the counts (also File, Close Merged Worktrees…). The sheet lists them, checked, and the ones it can't
verify, with the reason. The app checks everything again right before it runs `orca worktree rm --force` on each
worktree's own machine; the local branch stays.

### Menu bar, window and languages

- **Menu bar item** ![Menu bar item with the count of agents that need you](docs/screenshots/menubar.png) with
  the number of agents that need you (a plain icon at zero). Left click shows the window; right click has Show,
  Always on Top, Settings and Quit.
- **Window width you control:** a minimum and a maximum (default 380 to 520 pt). Your own drags stop at the
  maximum; the height is free.
- **Always on top** (⌥⌘T, also in the menu bar item and Settings).
- **English and Brazilian Portuguese**, following the system language.
- **No notifications:** Orca already notifies.

## Keyboard shortcuts

| Keys | Where | What it does |
| --- | --- | --- |
| ⌥Space | Anywhere | Opens or closes the quick switcher (changeable in Settings) |
| Left click on the menu-bar count | Anywhere | When something needs you: opens the quick switcher on the first agent that needs you (otherwise the board) |
| ↑ ↓, ⌃N ⌃P, Page Up/Down | Quick switcher | Move between rows |
| Enter | Quick switcher | Opens the agent, the project's main workspace or the workspace in this Mac's Orca and closes the panel |
| ⌘Enter | Quick switcher | Opens it and brings Orca to the front |
| ⌘C | Quick switcher | Copies the agent's `orca_session_id:` (agents only) |
| ⌥⌘C | Quick switcher | Copies the selected row's workspace path |
| Esc | Quick switcher | Closes it (so does clicking elsewhere) |
| ↑ ↓ or j k | Board | Move the selection over cards and group headers |
| Enter | Board | Opens the selected card, or toggles the selected group |
| R | Board | Marks the selected card's workspace read |
| E | Board | Renames the selected chat (Enter saves, Esc cancels) |
| ← → | Board | Collapse or expand the selected group (← on a card in a group collapses it and selects its header) |
| ⌘F | Board | Focuses search |
| Esc | Board | Clears the search, then the selection |
| ⌘R | Board | Refreshes now (so does a click on "updated …") |
| ⌘1 … ⌘9 | Board | Shows that profile (in the order of Settings, Profiles) |
| ⌥⌘0 | Board | Shows All (no profile) |
| ⌥⌘T | Board | Always on top |
| ⌘, | Board | Settings |
| ⌘+ (also ⌘= and ⌘⇧=) | Board, quick switcher | Zoom in: 80, 90, 100, 110, 125, 150, 175% (View menu) |
| ⌘− | Board, quick switcher | Zoom out |
| ⌘0 | Board, quick switcher | Actual size (100%) |

In the search field letters type; only ↑/↓, Enter and Esc act.

Zoom scales the board's and the switcher's text, icons, spinners and spacing, and is remembered. The window keeps its
width; the content reflows. Text never goes under 12 pt, so at 80% the smallest text stays at 12. Settings stay at 100%.

## Settings

<img src="docs/screenshots/settings-switcher-dark.png" width="520" alt="Settings, Quick switcher screen: the global shortcut and the keys in the switcher">

| Screen | What it changes |
| --- | --- |
| Appearance | System, Light or Dark |
| Board | Default view, Recent period, floating workspace chats, show bots board, bring Orca to the front when opening |
| Profiles | Add, rename, reorder and delete profiles; each profile's projects and bots ([Profiles](#profiles)) |
| Quick switcher | The global shortcut: on or off, and its keys |
| Connection | Each machine's OrcaLink state, Pair and Unpair, Pair all, the SSH login used to pair a server, and which machines give suggested replies |
| Window | Minimum and maximum width, always on top, width in AeroSpace and its path |
| Orca | The Orca CLI path |

### Connection (OrcaLink)

<table>
  <tr><th>Dark</th><th>Light</th></tr>
  <tr>
    <td><img src="docs/screenshots/settings-connection-dark.png" width="400" alt="Settings, Connection: two machines paired and connected with live updates, one read with the CLI and a Pair button, Pair all at the top"></td>
    <td><img src="docs/screenshots/settings-connection-light.png" width="400" alt="The same Connection screen in light mode"></td>
  </tr>
</table>

One row per machine: this Mac and every paired Orca server (`orca environment list`). Each says how the board
reads it: **Paired · connected · live updates** (OrcaLink), **reconnecting · CLI meanwhile**, or **CLI only: not
paired**.

- **Pair** runs `orca pair --json` for that machine and hands the access link straight to the app: it is never
  shown, logged or written to disk. This Mac pairs with its own Orca at `127.0.0.1`. A paired server only takes
  pairing commands from a shell on the server, so the app runs the same command over SSH (`ssh -o BatchMode=yes`,
  your keys, no password prompt) as the **SSH login** of that row; empty means your user at the server's address.
  The device credential goes to the Keychain only (service `dev.hfps.agent-board.link`).
- **Unpair** revokes this Mac's device on that machine (`orca pair revoke <id>`, over SSH for a server) and deletes
  the Keychain item. The machine goes back to the CLI.
- **Pair all** pairs every machine not paired yet. Nothing asks you to: an unpaired machine just keeps the CLI.

## How it works

### Reading Orca: OrcaLink first, the CLI as fallback

Since 0.8.0 the board reads each paired machine over **OrcaLink**, a native client of the pairing protocol that
Orca's phone app and paired desktops use (end-to-end encrypted WebSocket; [docs/orcalink.md](docs/orcalink.md)).
Per machine, one long-lived connection:

- reads `worktree.ps` and `repo.list`, the same data `orca worktree ps` and `orca repo list` print, and annotates
  the rows the way the CLI does, so the same model code builds the same board;
- keeps two streams open: `agentSession.subscribeStatus` (every chat's status) and `runtime.clientEvents.subscribe`
  (workspaces created, removed or renamed, unread, kanban, linked PRs, repos, terminal agents starting and
  stopping). On a change that machine is read again after 400 ms of quiet (1.5 s at most during a burst): a change
  reaches the board in about half a second, a terminal agent in 1–1.5 s;
- still reads every machine every 60 s, as a safety net (for anything a stream might miss, or a host without the
  event stream);
- reconnects on its own with exponential backoff (1 s doubling to 60 s), and the machines chip says how each machine
  is read: "via OrcaLink" or "via CLI" in the tooltip, **degraded · reconnecting** while a paired machine's link is
  down and the CLI covers it, **offline** when the CLI fails too.

A machine that is not paired, cannot connect, or lacks a read the board needs is read with the **Orca CLI** every
15 s, as before 0.8.0, and switches back when OrcaLink recovers. There is no refresh setting; ⌘R reads everything
now. Nothing is gated on Orca's version: features are
used when the host advertises them. The CLI path: per machine, `environment list`, `repo list --environment <env>`
and `worktree ps --limit 10000 --environment <env>`. The Runs view, while it shows, reads `orchestration run-list`,
`worker-list`, `task-list`, `gate-list`, `inbox` and `dispatch-show` every 30 s (read-only; see the 0.7.0 notes in
the [changelog](CHANGELOG.md)). Floating workspace chats come from this Mac's status stream and `agent.show` over
OrcaLink, or without it from Orca's local session store, read-only with `/usr/bin/sqlite3`, then `agent show <id>`
for each. Marking read runs
`worktree set --environment <env> --worktree <selector> --read`. The slow calls are cached, so the 15 s CLI poll is
cheap. Writes stay on the CLI and the local socket: opening, replies (`agent send`), marking read, closing
worktrees and the Runs view; the one write over OrcaLink is renaming a chat (0.10.0). Each read over OrcaLink also
asks `bots.list` (each bot's Home Chat and picture) and keeps the forks the status stream reports. `Sources/AgentBoardCore/Sources.swift` turns the answers into the board.

### Opening an agent: the local reveal socket

Orca's CLI can only move the window of the machine it talks to, so for a paired server it would move that
server's window. The app does what Orca's own CLI does after `terminal switch`: it asks **this Mac's** Orca to
reveal the agent with the local runtime call `terminal.reveal`.

```json
{"id": "<uuid>", "authToken": "<token>", "method": "terminal.reveal",
 "params": {"worktreeId": "<the server's worktree id>", "tabId": "structured-agent-session-<orcaSessionId>",
            "leafId": "<leaf>", "executionHostId": "runtime:<environment id>"}}
```

- `tabId` and `leafId` come from the agent's `paneKey` in `worktree ps`. `executionHostId` is `local` for this
  Mac's own workspaces and `runtime:<environment id>` for a paired server's.
- The transport is the Unix socket named in `~/Library/Application Support/orca/orca-runtime.json`,
  newline-delimited JSON, with the `authToken` from that file. The token is only written to the socket, never
  logged, stored or printed.
- Success is `result.reveal.navigated: true`. Otherwise the app shows the message; for this Mac's own workspaces
  it falls back to `orca worktree activate`.

`terminal.reveal` only focuses **terminal** panes. For a chat it switches the window to the workspace and leaves
whatever tab was showing (while still answering `navigated: true`). So a chat is opened by selecting its tab with
`session.tabs.activate`, the call Orca's phone client makes, and switching the window with a placeholder
`terminal.reveal` (a tab id that matches nothing, so the window keeps showing the selected tab):

```json
{"method": "session.tabs.activate",
 "params": {"worktree": "id:<worktree id>", "tabId": "agent-session:<orcaSessionId>", "navigation": "host" | "clients"}}
```

- **This Mac's chat:** sent over the same local socket with `navigation: "host"`, **after** the switch. The host's
  window only follows a chat-tab selection while it is on that workspace, so the old tab can show for a moment.
- **A paired server's chat:** sent over that server's OrcaLink with `navigation: "clients"`, **before** the switch.
  The Orca window that owns and draws that workspace selects the tab, also while it is elsewhere, so it lands on the
  chat with no flash. `clients` moves every view paired to that server that shows its tab list (another Mac viewing
  it follows too); it never moves the server's own window.
- The toast says "Opened" only when the host selected the tab; otherwise "Showed <workspace>; Orca could not select
  the chat tab" (e.g. the server isn't connected over OrcaLink). Terminal agents and the floating workspace keep
  `terminal.reveal` with their own pane.

Code: `Sources/AgentBoardCore/Reveal.swift`. The tests drive it with a fake transport and a real throwaway Unix
socket. [docs/orca-data-sources.md](../docs/orca-data-sources.md) has what each Orca source gives.

### Pull requests and uncommitted changes

PR status is one `gh api graphql` query per repository, at most 4 at once. Open PRs are asked again at most every
60 s; merged and closed ones are kept for the session. Uncommitted changes are checked with
`git status --porcelain`, in one batched script per machine: locally on this Mac, over
`ssh -o BatchMode=yes` with this Mac's keys for a paired server. If SSH fails, the worktree is "can't verify" and
is not offered for closing.

### AeroSpace

Orca Agents is a standard window, so AeroSpace tiles it. With **Width in AeroSpace** on (Settings, Window; on when
`aerospace` is found) the app runs `aerospace resize --window-id <id> width <n>` at launch and when the width
settings change. Always on top makes the window floating, so it is not tiled while it is on. To keep it on a
workspace, add a rule to `~/.aerospace.toml`:

```toml
[[on-window-detected]]
if.app-id = 'dev.hfps.agent-board'
run = 'move-node-to-workspace 1'
```

The quick switcher is a non-activating panel, not a window, so AeroSpace never moves it.

## Develop

```sh
cd mac
swift test                       # board rules, CLI parsing, reveal, switcher, PR status, closing, Runs
scripts/build-app.sh             # release build -> build/Orca Agents.app, signed with the local identity
scripts/build-app.sh --debug     # debug build; --out <dir> picks the folder
```

The app is signed with a Developer ID Application identity when there is one, else "Agent Board Local Signing"
(`scripts/make-signing-identity.sh`), else ad-hoc, with a warning for the last two (see [Install](#install)).

### Releasing

The release is one GitHub release of this repository, tagged `agent-board-v<version>` (the `v0.1.x` tags are the
Orca plugin's), with the Mac DMG and the Linux packages. The Mac part runs in your own Terminal on the Mac that has the
Developer ID, with the login keychain unlocked:

```sh
# once: store the notarization credentials in the keychain (asks for an app-specific password from account.apple.com)
xcrun notarytool store-credentials agent-board-notary --apple-id <apple id> --team-id Q38GR3BZZ2

cd mac
scripts/release.sh               # -> dist/Orca-Agents-<version>-mac.dmg and .sha256
```

`release.sh` builds with `build-app.sh --release` (hardened runtime, no entitlements: the app needs none), notarizes
and staples the app, packs it with an `/Applications` link into a DMG, signs, notarizes and staples the DMG, and checks
both with `spctl` and `stapler validate`. It stops with the command above when the `agent-board-notary` profile is
missing. The version is `VERSION` in `scripts/build-app.sh`.

Environment switches, for screenshots and checks:

| Variable | Effect |
| --- | --- |
| `AGENTBOARD_DEMO=1` | Invented data (`AgentBoardCore/DemoData.swift`) instead of Orca's. Nothing opens. |
| `AGENTBOARD_SELFTEST=open:<orca session id>` | Reads the board, "presses" that agent's card, prints Orca's reply and quits. |
| `AGENTBOARD_SELFTEST=runs\|runs-older` | Reads the orchestration Runs (read-only), prints what the Runs view would draw (with older Runs for `runs-older`) and quits. |
| `AGENTBOARD_APPEARANCE=light\|dark\|system`, `AGENTBOARD_VIEW=list\|projects\|tree\|runs` | Starts in that appearance (saved) and view, for screenshots. Demo mode keeps its own settings. |
| `AGENTBOARD_ZOOM=<percent>` | Starts at that zoom (saved, moved to the nearest step). |
| `AGENTBOARD_RENDER_TIMING=1` | Logs how long the main thread takes from each refresh's new snapshot to the committed frame ("render after refresh"). |
| `AGENTBOARD_OPEN_SETTINGS=1` (+ `AGENTBOARD_SETTINGS_SCREEN=appearance\|board\|profiles\|switcher\|connection\|window\|orca`, `AGENTBOARD_SETTINGS_ONLY=1`) | Opens Settings at start (and hides the board window). |
| `AGENTBOARD_SWITCHER=1` (+ `AGENTBOARD_SWITCHER_QUERY=<text>`, `AGENTBOARD_SWITCHER_MOVE=<n>`) | Opens the quick switcher 2 s after launch, with that text typed and the selection moved down n rows. |
| `AGENTBOARD_SELECT=<n>` | Selects the board's n-th keyboard stop (0 is the first) 2 s after launch. |
| `AGENTBOARD_WIDTH=<pt>` (+ `AGENTBOARD_HEIGHT=<pt>`, `AGENTBOARD_ORIGIN=<x>,<y>`) | Sizes the window to that width (and height, and moves its top-left corner there) 9 s after launch (float it in AeroSpace first). |
| `AGENTBOARD_PROFILE=<id or name>` | Demo data only: starts on that profile (`no-profile` for No profile, empty for All). |
| `AGENTBOARD_STATUS_FRAME=1` | Prints the menu bar item's screen frame, to capture it with `screencapture -R`. |
| `AGENTBOARD_SELFTEST=resize` | Prints the window's width limits and what a programmatic resize ends up as, and quits. |
| `AGENTBOARD_SELFTEST=close-list` | Prints every PR's state, the uncommitted check and the close sheet's rows (eligible or why not), and quits. Removes nothing. |
| `AGENTBOARD_OPEN_CLOSE_SHEET=1` | Opens the "Close merged worktrees" sheet once PR states and the uncommitted check are in. |
| `AGENTBOARD_ONLY=<text>` | Shows only workspaces whose name or path contains the text (for checks on a throwaway worktree), and logs a one-line digest of them (agents and states, unread, kanban, PRs) whenever it changes, for timing pushed changes. |
| `AGENTBOARD_PARITY=1` | Parity guard: each cycle also builds the CLI snapshot of the machines OrcaLink read and logs any field difference, redacted, to `~/Library/Logs/Agent Board/parity.log`. |
| `AGENTBOARD_LINK_OUTAGE=<host>:<after s>:<for s>` | Test only: that machine's OrcaLink drops after a while and cannot reconnect for a while, to watch the CLI take over and the link come back. |
| `AGENTBOARD_LINK_DEBUG=1` | Logs the status stream's frame types and counts, and each client event's type and field names (no content). |
| `AGENTBOARD_BOTS_RECORD=<file>` | Debug: appends each `bots.list` answer, redacted (no names, texts, ids or pictures), one JSON line each, for test fixtures. |
| `AGENTBOARD_SUGGESTION_RECORD=<file>` | Debug: appends every chat-stream frame, redacted to its shape (texts become their length), one JSON line each, for test fixtures. |
| `AGENTBOARD_REPLY=<title>` (+ `AGENTBOARD_REPLY_TEXT`, `AGENTBOARD_REPLY_PREFILL=1`, `AGENTBOARD_REPLY_SEND=1`) | Demo data only: opens that card's reply field, types the text or takes the suggestion as a click on its line would, and sends (simulated). |

Connection events (each machine's OrcaLink state, how long after a pushed change the board updated, pairing
results) go to `~/Library/Logs/Agent Board/agent-board.log`: host names, states and timings only.

```
mac/
  Package.swift
  Sources/AgentBoardCore/   Model, Sources (CLI -> board), OrcaCLI, Reveal, Switcher, PullRequests,
                            CloseMerged, HostHealth, Runs, RunsReader, DemoData, and the board's state shared with
                            the Linux app: ReadCycle and Cadence (reads, poll, refresh queue), Opening (open an
                            agent, toasts), BoardPrefs (settings model), BoardText (pills, empty states, tray,
                            notifications, switcher), BoardState, CardModel: Foundation only, no UI, all tested
  Sources/AgentBoardLink/   the connection layer: one OrcaLink per machine, reconnect and backoff, reads shaped
                            like the CLI's, per-host fallback rules, pairing, the parity comparison
  Sources/OrcaLink/         native client of Orca's pairing protocol (docs/orcalink.md)
  Sources/OrcaLinkProbe/    agentboard-link, a probe CLI for OrcaLink
  Sources/AgentBoard/       SwiftUI app: BoardStore (an ObservableObject over Core's state and functions), cards,
                            views, Settings, window and menu bar item
  Tests/                    AgentBoardCoreTests, AgentBoardLinkTests (state machine, fallback, recorded
                            snapshot equivalence), OrcaLinkTests, AgentBoardAppTests
  resources/                Inter, the app icon, en and pt-BR strings. The icon's source is icon.designer.json (open it
                            in the Designer); `designer icons resources/icon.designer.json` exports glyph.svg, icon.svg
                            (black #0b0b0b tile) and the web icons in linux/web/icons
  scripts/build-app.sh      assembles and signs "Orca Agents.app" (--release: hardened runtime, for release.sh)
  scripts/release.sh        the notarized DMG for a GitHub release (Releasing)
  scripts/make-signing-identity.sh  creates the local signing identity (fallback without a Developer ID), once
  scripts/gen-strings.py    generates the strings files; fails on a missing translation
  scripts/make-icns.mjs     renders resources/AppIcon.icns from resources/icon.svg
  scripts/window-id.swift   prints a window id for `screencapture -l`
```

- Strings are English keys in `resources/{en,pt-BR}.lproj/Localizable.strings`; try Portuguese with
  `open -n "build/Orca Agents.app" --args -AppleLanguages "(pt-BR)"`.
- [docs/spike-prompt-suggestion.md](docs/spike-prompt-suggestion.md): the 0.6.0 spike on Orca's prompt suggestions,
  which 0.9.0's suggested replies build on (over OrcaLink instead of Orca's bundled modules).

## Limits

- Live events cover chats, workspaces, repos and terminal agents over OrcaLink. A machine on the CLI is polled
  every 15 s, and anything a stream misses (pinning was not measured) shows within the 60 s safety poll.
- OrcaLink speaks an internal Orca protocol. It is capability-gated and every failure falls back to the CLI, but
  a breaking change in Orca would put the board back on the CLI until the app is updated.
- Pairing a paired server needs key-based SSH from this Mac to it (Orca only runs pairing commands in a shell on
  the server).
- Opening an agent on a paired server uses Orca's local `terminal.reveal`, which is not a public API; a later Orca
  may change it. It needs Orca's window running on this Mac. Selecting a chat's tab (`session.tabs.activate`) is not
  public either; on a paired server it moves every view paired to it that shows that workspace.
- Closing merged worktrees on a paired server needs SSH from this Mac to that machine; Windows hosts can't be
  verified.

## Changelog

[CHANGELOG.md](CHANGELOG.md) has the notes of every release, newest first.

## License

[MIT](../LICENSE)
