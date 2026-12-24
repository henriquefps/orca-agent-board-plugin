# Orca Agents for macOS: changelog

Newest first. The version is `VERSION` in `scripts/build-app.sh`. Screenshots are in [docs/screenshots](docs/screenshots) and use demo data.

## Unreleased

- **This Mac can serve the phone app.** `mac/install-server.sh` installs the engine as a service and `engine/phone-setup.sh` turns it on
  ([how](../docs/phone.md#setup-on-the-computer)). It shows the computers and profiles this app has, and a project filed from the phone
  shows here at once.
- **Projects and bots in no profile are marked, and quick to file.** With at least one profile saved, a small dashed
  folder shows on the cards, the project header and the bot header of whatever is in none. Click it and pick the
  profile: the mark goes. The picker has a **No profile · 3** entry (while there is at least one) that shows only
  those, with the ones the view or the pills hide listed at the end. After the last one the board says that every
  project and bot is in a profile and offers **Back to All**.
- **A project stays in its profiles when its folder gains a Git remote.** Its key changes from the machine and folder to
  the remote, and the profiles now follow it. A project that fell out of a profile this way comes back by itself while
  the profile still has the old key.
- **A group member's chat takes no message.** A bot's own seat in a group chat gets messages through the group only:
  its card offers no Reply or suggested reply. Answer in Orca stays for its prompts.
- **Cards count background work as Orca does.** The card's "how" row sums up the agent's live background work in
  Orca's words, "2 agents · 1 shell · 1 monitor": shell commands and monitors it left running count too, and finished
  ones no longer do. The card element is now called Background tasks.

## 0.12.1

- **A paired server's chat opens on its tab again.** Orca (1.4.311 and later) selects a chat's tab in the window that
  draws the workspace when the board asks, also on servers that advertise `layout.remoteClient.v1`. The board sends
  the tab selection to every paired server again, then switches the workspace, and says "Opened in Orca" or "Orca
  could not select the chat tab". The 0.11.1 message "select the chat tab in Orca" is gone.

## 0.12.0

- **Agent Board is now Orca Agents, with a new icon.** The app, its menus, Settings, notifications, the Linux app, the
  phone's web app and the Orca plugin all say Orca Agents. The icon is three stacked cards on a black tile, and the
  menu bar shows the same glyph. The app is now `Orca Agents.app`: after installing it, delete the old
  `/Applications/Agent Board.app`. Settings, pairings and logs carry over (same bundle id, `dev.hfps.agent-board`).
- **Mark as read clears the chats too.** "Mark workspace as read" also clears each chat's read mark on the host that
  runs it (this Mac over its runtime socket, a paired server over OrcaLink), so the cards stop showing unread.
- **Quick switcher: ⌥⌘C copies the workspace path.** It replaces ⌘R (reply from the board); reply from the card with
  **Reply…** or Space instead.

## 0.11.1

- **No false "Opened" for a paired server's chat.** Orca now draws a paired server's workspaces from that server's
  own layout (with multiple windows), and its window picks its own tab there: the tab selection the board sent to
  the server no longer moves it, so a chat's card switched to the workspace and kept the old tab while the toast
  said "Opened". Orca has no call that picks that tab from outside, so for a server that advertises
  `layout.remoteClient.v1` the board switches to the workspace and says "Showed <workspace>; select the chat tab in
  Orca". Servers without it still get the tab selected, and this Mac's own chats still open on their tab.

## 0.11.0

- **A notarized download.** Agent Board is now on GitHub's Releases page as a signed and notarized DMG, built with
  `scripts/release.sh` (hardened runtime, Developer ID, notarization ticket stapled to the app and the DMG). The
  same release carries the Linux app. Nothing new on screen.

## 0.10.6

- **Internal: shared reply and close-merged logic.** The reply fields and what a send does next (Sent / Queued, the
  follow with `orca agent wait`), the suggested-reply streams, and the "Close merged worktrees" check and run moved
  into the shared targets (`ReplyController`, `SuggestionFeed`, `CloseMergedController`), with tests, so the Linux app
  has them too. No visible change.

## 0.10.5

- **Internal: a shared core for the Linux app.** The board's rules moved out of the Mac app into `AgentBoardCore`
  (the read cycle and poll cadence, opening an agent and its toast, the settings model, pills, empty states, the
  tray count, notifications, the switcher's actions, rename, the card's contents), with tests. No visible change.

## 0.10.4

- **Opening a chat selects its tab.** Clicking a chat's card (or picking it in the quick switcher, a Runs item, or
  the menu-bar list) used to switch Orca to the chat's workspace and leave whatever tab was showing there, while the
  toast said "Opened". The board now selects the chat's own tab with Orca's `session.tabs.activate`: for this Mac's
  chats after switching the workspace, for a paired server's chats before (no flash of the old tab). The toast says
  "Opened" only when the tab was selected; otherwise "Showed <workspace>; Orca could not select the chat tab" (e.g.
  the server isn't connected over OrcaLink). Terminal agents still open on their own pane.

## 0.10.3

- **Pill row no longer wraps its last pill at fractional zoom.** At 110% the Hide idle pill dropped to a second line and overlapped the header below; the wrap test now tolerates sub-point rounding.

## 0.10.2

- **A compact header.** Three rows before the first card instead of five: the profile picker, the view control, the
  machines chip and ⚙; search; one row of pills. The board reads cleaner and shows more cards.
- **Pills: icon and count.** Needs you, Running and Unread show their icon and count; Main (house), Recent (clock and
  its period, "3d"), Hide children (a struck-through branch) and Hide idle (moon) show their icon. Status pills and
  scope pills sit on one row with a thin divider between them. Hover a pill and its name shows at once in a small
  label under it, drawn over the board so nothing moves; VoiceOver reads the name, the count and on or off. Right-click
  Recent still picks the period. At 150% zoom and up the row may wrap.
- **The machines chip.** `● 4` in the title row replaces the row of dots and the monitor button: green when every
  machine is online, amber `● 3/4` when one is offline (amber `● 4` when one is only slow), red when one fails to
  authenticate. A click opens the machine menu, each machine with its dot, state and OrcaLink or CLI; a picked machine
  shows its name. Hover for each machine's last fetch.
- **Refresh moved.** The refresh button is gone: click "updated …" at the end of the count row, or press ⌘R. ⚙ opens
  the Card elements switches (the sliders button before).
- **Profiles.** The "Agent Board" title is now a profile picker: "All", or a profile, a name and a set of projects
  (merged across machines, as in the Projects view) and bots (by bot). A profile filters every view before the pills,
  counts included; the quick switcher and the menu-bar count still cover everything. Manage them in Settings,
  Profiles, or tick a project in a profile from a project header's or a card's **Profiles ▸** menu. ⌘1 to ⌘9 pick a
  profile, ⌥⌘0 picks All. Saved projects not on the board now stay in the list, muted.

| | Dark | Light |
| --- | --- | --- |
| The header | ![List view with the compact header, dark](docs/screenshots/list-prs-dark.png) | ![List view with the compact header, light](docs/screenshots/list-prs-light.png) |
| The profile picker | ![Profile picker open, dark](docs/screenshots/profile-menu-dark.png) | ![Profile picker open, light](docs/screenshots/profile-menu-light.png) |
| Settings, Profiles | ![Settings Profiles screen, dark](docs/screenshots/settings-profiles-dark.png) | ![Settings Profiles screen, light](docs/screenshots/settings-profiles-light.png) |

## 0.10.1

- **The quick switcher finds projects and workspaces.** Typing a project's name lists the project, one row per
  machine it is on (folder icon, machine chip); Enter opens its main workspace in Orca. A full or prefix match on
  the name puts the project above its own chats, so "pay" and Enter lands on Payments API's main workspace.
  Workspaces with no chat (terminal-only or empty) are rows too (branch icon); Enter opens them. Before typing, the
  list stays as short as before: projects and workspaces only show there when you opened them recently.
- **Recent first.** The last 20 agents, projects and workspaces you opened (from the switcher or the board) are
  remembered. Before typing: what needs you, then Recent (newest first), then the rest, without duplicates. While
  typing, a recent item only wins a tie.
- **The menu-bar count jumps.** When something needs you, a left click on the menu-bar item opens the quick switcher
  with the first agent that needs you selected. A right click still shows the menu; with nothing waiting, a left
  click still shows the board.
- **Optional notification** (Settings, Quick switcher, off by default): a macOS notification when an agent starts
  needing you. Clicking it opens the switcher on that agent.
- A workspace on a paired server with no agent to reveal now opens in this Mac's Orca too.
- Bot chats in the switcher show the bot's avatar (16 pt, like List cards) before "Bots / <bot>".

| | Dark | Light |
| --- | --- | --- |
| Before typing: Needs you, then Recent | ![Switcher before typing, dark](docs/screenshots/switcher-empty-dark.png) | ![Switcher before typing, light](docs/screenshots/switcher-empty-light.png) |
| "pay": the project first, then chats | ![Switcher with a query, dark](docs/screenshots/switcher-query-dark.png) | ![Switcher with a query, light](docs/screenshots/switcher-query-light.png) |

## 0.10.0

| | Dark | Light |
| --- | --- | --- |
| Bots, one sub-group per bot | ![Bots, dark](docs/screenshots/bots-by-bot-dark.png) | ![Bots, light](docs/screenshots/bots-by-bot-light.png) |
| Fork line, and a bot avatar in a "child of" line | ![Fork, dark](docs/screenshots/fork-line-dark.png) | ![Fork, light](docs/screenshots/fork-line-light.png) |
| Main pill on | ![Main, dark](docs/screenshots/filters-main-dark.png) | ![Main, light](docs/screenshots/filters-main-light.png) |
| Rename on the card | ![Rename, dark](docs/screenshots/rename-dark.png) | ![Rename, light](docs/screenshots/rename-light.png) |

- **Main pill.** Shows only each project's primary workspace (Orca's `isMainWorktree`), where work usually starts.
  Bot chats and the floating workspace stay. Saved with the other filters, off by default; the quick switcher
  ignores it, like every pill.
- **Hide children hides only same-project children.** A child is hidden only when its parent is on the board in the
  same project (the key the board groups by). A child of another project's workspace, or of a bot, stays visible
  with its "child of …" line (for example a worktree started from a bot's Home Chat). The counts follow the same rule.
- **Forks.** A forked chat shows Orca's fork icon before its title and "forked from <source> · <age>" (or "forked from
  another chat" when the source is not on the board). The fork comes from `forkedFrom.sessionId` in OrcaLink's chat
  status stream; machines read through the CLI show nothing. New card element: **Fork source**.
- **Rename a chat** from the card: **Rename…** in the ⋯ and right-click menus, or **E** on the selected card. The
  title becomes a field with the text selected; Enter saves, Esc cancels. Sent as `agentSession.rename {sessionId,
  name}` over OrcaLink (checked: `applied`), offered when the machine advertises `agent-session.rename.phone.v1`, as
  Orca's phone client does; disabled with "needs pairing" on CLI machines. The card shows the new title at once and
  Orca's push confirms it. An empty title changes nothing: the name must not be empty, and
  `agentSession.regenerateName` keeps a name the person set, so there is no way back to the automatic name.
- **Bots, organised by bot.** In the Bots group (pinned bots board and Projects view) each bot is a sub-group:
  avatar, name and machine in the header, status counts while collapsed, its **Home Chat** first (house icon,
  however old), then its 3 newest other chats and "Show N more". Bot sub-groups collapse like project groups
  (`closedGroups`, Collapse all, a keyboard stop each). Home Chat and pictures come from `bots.list` over OrcaLink
  (`chatSessionId`, `avatar`); a CLI machine falls back to the chat Orca titles "Home".
- **Avatars.** An uploaded picture (`avatar: "upload:<version>"`, read once per version with `bots.avatar.read
  {botId}` and cached), an emoji, or for Orca's mascots and CLI machines a circle with the bot's initial in a colour
  taken from its name (Orca draws mascots in JavaScript; the board does not copy them). 24 pt in bot headers, 16 pt
  before "Bots / <bot>" on List cards and in "child of" lines. Everything new follows the zoom.
- **Tests:** the children rule, the Main filter, fork lines, bot grouping (Home Chat first, the limit, collapse keys
  and keyboard stops), rename requests, and `bots.list` parsing on frames recorded from three machines
  (`Tests/AgentBoardLinkTests/Fixtures/bots-list.jsonl`, redacted with `AGENTBOARD_BOTS_RECORD`).

## 0.9.3

- **Zoom with ⌘+ / ⌘− / ⌘0.** The board window and the quick switcher zoom like a browser: 80, 90, 100, 110, 125,
  150 and 175%, from the View menu or the keys (⌘= and ⌘⇧= zoom in too, on every keyboard layout). Text, icons,
  spinners, padding, pills and buttons all scale, and the level is remembered. The window keeps its width and the
  content reflows. Text never goes under 12 pt. For about a second after a change, a small "125%" label shows the level.
  Settings stay at 100%.

## 0.9.2

- **The board no longer freezes.** In 0.9.1 the window could lock up at 100% CPU when a card's height changed
  (for example a suggested reply appearing and going away) while the board was refreshing. The board now lays
  out all its cards at once instead of building them while you scroll, which removes the loop. Scrolling to a
  selected card or group works as before.
- **Spinners cost nothing.** The turning icon of a running agent is now drawn by Core Animation instead of redrawing
  the board 60 times a second, which the all-at-once layout would have made expensive (about 98% CPU with 100+ cards).
- **A stall note in the log.** If the app's main thread stops answering for more than 3 seconds, one line
  ("main thread stalled for N s") goes to `~/Library/Logs/Agent Board/agent-board.log`, so the next hang is visible.

## 0.9.1

| | Dark | Light |
| --- | --- | --- |
| Settings, Board (no refresh interval) | ![Board, dark](docs/screenshots/settings-board-dark.png) | ![Board, light](docs/screenshots/settings-board-light.png) |
| Settings, Connection (no suggestions switch) | ![Connection, dark](docs/screenshots/settings-connection-dark.png) | ![Connection, light](docs/screenshots/settings-connection-light.png) |

- **Suggested replies are always on.** The Settings switch is gone, and so is the rule that only watched chats
  while the board window or the quick switcher showed: a suggestion is ready when you look. The cost guards stay:
  at most 12 chats, working ones plus chats that need you or finished unread within 10 minutes, only chats the host
  picker and filters show, only machines that advertise `agent-session.prompt-suggestions.v1`. The Connection
  screen keeps one note saying which machines give suggested replies. The old `suggestedReplies` preference is
  removed at launch, and `AGENTBOARD_SUGGESTIONS` is gone.
- **No refresh interval.** Settings › Board loses "Refresh every" (and `refreshSeconds` is removed at launch). Fixed
  policy (`PollPolicy`): a machine whose OrcaLink pushes changes is read on each push plus a safety poll every
  60 s; a machine on the CLI fallback (or on a link without push) every 15 s. ⌘R still refreshes everything.
- **More push: workspaces, repos and terminal agents.** Each OrcaLink connection also keeps
  `runtime.clientEvents.subscribe` open, the stream Orca's own desktop and phone clients refetch their worktree
  list on. `worktreesChanged`, `reposChanged`, `worktreeRowsChanged`, `agentListChanged`, `pullRequestChanged`,
  `workspaceMetadataSet` and `worktreeTerminalSleepState` feed the same debounced per-machine refetch as chat
  status. Other event kinds (git status, terminal titles, settings, bots, notifications) are ignored. Orca
  advertises no capability for this stream: a host that answers `method_not_found` keeps chat push and falls back
  to the 60 s safety poll for the rest. See [docs/orcalink.md](docs/orcalink.md#phase-4-push-for-workspaces-091).
- **Measured** (Orca 1.4.305, throwaway worktrees, terminals and chats, the board limited to them with
  `AGENTBOARD_ONLY`; time from the `orca` command returning to the board showing the change; 0.9.0 needed up to the
  15 s poll for everything but chat status):

  | Change | This Mac | CachyOS |
  | --- | --- | --- |
  | Worktree created | 0.39 s | 0.32 s |
  | Worktree removed | 0.44 s, 0.75 s | 0.59 s |
  | Workspace metadata: unread, read, kanban column, rename, linked PR set and cleared (CachyOS: unread, kanban, rename) | 0.43–0.45 s | 0.41–0.58 s |
  | Terminal agent started (from the moment Orca reports it, about 4 s after launch while Claude Code starts) | 1.5 s | 0.73 s |
  | Terminal agent stopped (tab closed) | 0.93 s | 0.86 s |
  | Chat status (from the status frame): working, done | 0.49–0.99 s, 0.47–1.03 s | 0.49–0.98 s, 1.0 s |
  | Suggestion with the board window **hidden** (after the turn ended) | 1.15 s, 1.20 s | 2.06 s |

  Winboat streams the same events (connected and pushing). Pinning has no CLI flag, so it was not measured; at
  worst the 60 s safety poll shows it.
- **Debug:** `AGENTBOARD_LINK_DEBUG=1` also logs each client event's type and field names (no values), and
  `AGENTBOARD_ONLY` logs a one-line digest of the matching workspaces whenever it changes, for timing checks.
- **Tests:** the poll policy, the suggestion policy without the visibility rule, and client-event handling on 256
  frames recorded from three hosts (`Tests/AgentBoardLinkTests/Fixtures/client-events.jsonl`, values redacted).

## 0.9.0

### Suggested replies: Orca's suggestion on the cards

| | Dark | Light |
| --- | --- | --- |
| Card with a suggestion | ![Card, dark](docs/screenshots/suggestion-card-dark.png) | ![Card, light](docs/screenshots/suggestion-card-light.png) |
| Reply field, ghost text | ![Ghost text, dark](docs/screenshots/suggestion-ghost-dark.png) | ![Ghost text, light](docs/screenshots/suggestion-ghost-light.png) |
| Quick switcher row | ![Switcher, dark](docs/screenshots/suggestion-switcher-dark.png) | ![Switcher, light](docs/screenshots/suggestion-switcher-light.png) |
| Settings, Connection | ![Settings, dark](docs/screenshots/settings-suggestions-dark.png) | ![Settings, light](docs/screenshots/settings-suggestions-light.png) |

- **Setting:** Settings › Connection › **Suggested replies**, off by default. The help text says it uses Orca's own
  suggestions, makes the board a reader of the chats it watches, and costs one small model request per finished
  turn of those chats. A note under it lists the machines that give suggestions.
- **On the card:** a quiet `↳ <suggestion>` line under the state row (one line, truncated, full text in the
  tooltip, no coloured border). A click opens the reply field with the text selected, so typing replaces it.
- **In the reply field:** empty, it shows the suggestion as ghost text with a `tab` hint; **Tab** takes it. Enter
  sends, nothing is sent without Send or Enter, and the send is the same `orca agent send` (no `--now`) and
  `agent wait` as 0.6.0.
- **Needs-you cards** keep **Answer in Orca**; their suggestion shows only inside the Reply… field, with the queue
  note.
- **Quick switcher:** a second muted line on rows with a suggestion; **⌘R** opens the reply field with it.
- **Freshness:** `promptSuggestion: null`, a frame saying the chat works again, a board read showing it working,
  or the end of its subscription drops the suggestion. A field holding an untouched suggestion that went stale
  says **Outdated** and refuses to send it until the text is edited or cleared.
- **Subscriptions** (`AgentBoardCore/Suggestions.swift`, `AgentBoardLink/SuggestionReader.swift`): one
  `agentSession.subscribe` with `capabilities.promptSuggestions` per chosen chat, on the machine's existing
  OrcaLink connection. Only with the setting on and the board window visible (or the switcher open); only chats on
  machines that advertise `agent-session.prompt-suggestions.v1`; working chats, plus chats that need you or are
  done and unread within 10 minutes; only chats the host picker and filters show; at most 12, newest first, open
  reply fields first. Chats that leave the set get `agentSession.unsubscribe`.
- **Fallback:** a machine without OrcaLink or without the capability shows no suggestions, silently.
- **Logs:** the board's log has subscription counts and, per suggestion, its first two words, its length and the
  delay after the turn ended; never the text. `AGENTBOARD_SUGGESTION_RECORD` (debug) records frames redacted to
  their shape for test fixtures. `AGENTBOARD_SUGGESTIONS=1|0` sets the switch for one launch without saving it.
- **Signing with the Developer ID.** `build-app.sh` now signs with a "Developer ID Application" identity when
  the login keychain has one (by that prefix; `AGENTBOARD_SIGN_IDENTITY` overrides), then "Agent Board Local
  Signing", then ad-hoc, with a warning for the last two. No hardened runtime or notarization yet. Why: an app
  without a Team ID gets Keychain items pinned to one build's code hash (their partition list), so 0.8.0's stable
  self-signed identity still asked for Keychain access after every update. With a Team ID they are pinned to the
  team.
- **Pairings move to the team on their own.** A team-signed build re-creates each saved pairing once, after its
  first read (delete and add with the same data; no re-pairing): one "Always Allow" per paired machine, once, then
  no more prompts on updates.
- **Checked on throwaway chats (this Mac and the Linux server)**, the board limited to their workspaces
  (`AGENTBOARD_ONLY`), Sonnet chats from turn 3:
  - **Latency** from the turn's end to the suggestion on the card: 1.13 and 1.17 s on this Mac, 1.34 and 1.49 s on
    the Linux server.
  - **Tab** took the ghost suggestion into the field and **Enter** sent it: the chat received exactly that text,
    the suggestion was dropped as the turn started, and the next one arrived 1.13 s after it ended.
  - **Stale:** a field prefilled from the card line, then the chat answered another message sent from the CLI: the
    field said Outdated, Send was disabled, and Enter sent nothing.
  - **Cap:** 13 eligible chats (11 more throwaway Haiku chats) gave 12 subscriptions and 12 open streams.
    Minimising the board closed all of them; showing it again reopened 12, and the host re-sent a cached suggestion
    at once. Turning the setting off closed every stream.
  - **Keychain:** the first team-signed build asked once per paired machine and re-created the three items (partition
    `teamid:Q38GR3BZZ2`); a second build with a code change, reinstalled, read them in 11–12 ms without a prompt.
- **Tests:** 279 (249 before). New: the subscription policy, the suggestion book's freshness rules, the ghost
  text and outdated rules of the reply field, the reader against fake streams (open, unsubscribe, reconnect,
  refusal back-off, a chat changing host), frame parsing and redaction, 32 recorded and redacted frames of a real
  chat's turns 3 and 4, and the Keychain move to the team.

## 0.8.0

### The board reads Orca through OrcaLink

| | Dark | Light |
| --- | --- | --- |
| Settings, Connection | ![Connection, dark](docs/screenshots/settings-connection-dark.png) | ![Connection, light](docs/screenshots/settings-connection-light.png) |

- **OrcaLink first, the CLI as fallback, per machine.** Each machine paired with the board has one long-lived
  connection over Orca's pairing protocol (end-to-end encrypted; [docs/orcalink.md](docs/orcalink.md)).
  - Reads `worktree.ps` and `repo.list`, the data `orca worktree ps` and `orca repo list` print, annotated as the
    CLI annotates it. The same model code builds the same board: every view, filter and count is unchanged.
  - **Pushed updates:** `agentSession.subscribeStatus` per machine; a change re-reads that machine after 400 ms of
    quiet (1.5 s at most). Measured over 102 events: median 469 ms from the event to the board, 90th percentile 694 ms, worst 955 ms.
  - A safety poll every 60 s, or the refresh interval when shorter, catches what is not pushed (terminal agents,
    new workspaces, unread marks).
  - Reconnects with exponential backoff (1 s doubling to 60 s). A machine that is not paired, cannot connect, or
    lacks a read is read with the CLI exactly as before, in the same cycle, and goes back to OrcaLink when it
    recovers. Nothing depends on Orca's version: only on capabilities the host advertises.
  - Floating workspace chats come from this Mac's status stream and `agent.show` (the CLI path keeps the session
    store and `agent show`).
- **Settings, Connection.** One row per machine with its state (paired · connected · live updates, reconnecting,
  CLI only), **Pair** and **Unpair**, and **Pair all**.
  - Pair runs `orca pair --json` for that machine; the access link goes straight to the app, never shown, logged or
    written to disk. Servers only take pairing commands from a shell on the server, so for a paired server the app
    runs it over SSH (`BatchMode`, your keys) as the row's SSH login.
  - The device credential lives in the Keychain only (service `dev.hfps.agent-board.link`).
  - Unpair revokes the device on the machine (`orca pair revoke`) and deletes the Keychain item.
  - Machines not paired keep the CLI; nothing asks you to pair.
- **Health strip:** read over OrcaLink is online and the tooltip says "via OrcaLink"; a paired machine whose link is
  down and the CLI covers is degraded ("reconnecting", "via CLI" and why); the CLI failing too is offline.
- **Stable signing.** `scripts/make-signing-identity.sh` creates, once, a self-signed code-signing identity "Agent
  Board Local Signing" in the login keychain. `build-app.sh` signs with it (ad-hoc with a warning when it is
  missing), so every build has the same designated requirement and updates read the saved pairings without a
  Keychain prompt. Not an Apple Developer identity.
- **Still on the CLI:** the list of paired machines (`environment list`, local configuration), every write and open
  (`agent send`, `worktree rm`, marking read, the local reveal socket), and the Runs view: its RPCs exist but have
  not been proven equal to the CLI's answers yet.
- **Parity guard** (`AGENTBOARD_PARITY=1`, debug): each cycle also builds the CLI snapshot of the machines OrcaLink
  read and logs any field difference, redacted, to `~/Library/Logs/Agent Board/parity.log`. Connection events go
  to `~/Library/Logs/Agent Board/agent-board.log`. Test-only switches: `AGENTBOARD_LINK_OUTAGE`,
  `AGENTBOARD_LINK_DEBUG`.
- **Checked on three real machines (this Mac, a Linux server, a Windows VM):** paired all three from Settings, then
  revoked the phase-1 probe's devices. Parity guard: 103 of 103 cycles clean over 9 minutes (121 workspaces and 105–108 agents on three machines, three throwaway chats answering, one chat created mid-run). A simulated 40 s outage of one machine: its
  cards stayed, the strip showed it reconnecting, the CLI read it, and the link came back on the first retry after.
- **Tests:** 249 (203 before). New: `AgentBoardLinkTests` (state machine and backoff, source selection,
  debounce, a real connection against a dead endpoint, pairing routes, status frames, snapshot equivalence on
  recorded and anonymized answers of two real hosts) and the board's fallback per host in `AgentBoardAppTests`.

## 0.7.0

### Part A: machine health strip

| | Dark | Light |
| --- | --- | --- |
| All online | ![All online, dark](docs/screenshots/health-online-dark.png) | ![All online, light](docs/screenshots/health-online-light.png) |
| One host offline, stale cards | ![Offline, dark](docs/screenshots/health-offline-dark.png) | ![Offline, light](docs/screenshots/health-offline-light.png) |
| One host slow | ![Degraded, dark](docs/screenshots/health-degraded-dark.png) | ![Degraded, light](docs/screenshots/health-degraded-light.png) |

- **A strip under the filter pills** has one item per machine (this Mac and every paired Orca server).
  - A dot: green online, yellow degraded, red offline, muted unknown.
  - The name, and when not online a short reason and age: `offline · 4m`, `slow · 12s`, `error · auth`, `partial`.
  - With every machine online it collapses to the dots and "3 machines online".
  - The tooltip has the last successful fetch, the last error, the endpoint's name (never an address) and how long the last fetch took.
  - A click on a dot sets the host picker to that machine; a second click clears it.
- **Health comes from the polling itself** (`AgentBoardCore/HostHealth.swift`).
  - **Offline:** two failed fetches in a row, or at once on a connect error or a timeout (the CLI call is killed after 30 s and now says "timed out").
  - **Degraded:** a fetch over 8 s, a partly failed fetch (the repository list), or one failed fetch that is not a connect error.
  - **Online** again after one good fetch.
  - **Orca signals:** `environment list` (hosts and endpoint names), plus `worktree ps` and `repo list` per host.
    - `environment show` is only saved pairing data (no liveness).
    - `environment status` refuses hosts that are not managed through an orcad SSH deployment (all of ours), so neither is called.
- **Stale data instead of vanishing.**
  - Each host's last good answer is kept in memory.
  - While the host is away its workspaces and cards stay, dimmed, with an offline mark on the host badge and the tooltip "Winboat offline since 14:32, last seen data".
  - Opening one still tries and fails through the usual notice.
  - After 30 minutes offline the stale data goes and the host shows only in the strip.
  - Nothing is saved to disk.
- **Counts leave stale agents out:** the Needs you, Running and Unread pills and the menu bar count; their tooltips say so. A stale child no longer makes its parent "need you".
- The error banner no longer repeats a host's failure; the strip says it.
- **Test-only switches** (never needed in use):
  - `AGENTBOARD_FAKE_OFFLINE=<host>[,<host>]`: after the first good read, that host fails with a simulated connect error.
  - `AGENTBOARD_DEMO_HEALTH=online|offline|degraded` (with `AGENTBOARD_DEMO=1`): three demo hosts, with a scripted outage or a slow host.
- **Tests:** 140 (17 new in `HostHealthTests.swift`).

### Part B: Runs view

| | Dark | Light |
| --- | --- | --- |
| Runs | ![Runs, dark](docs/screenshots/runs-dark.png) | ![Runs, light](docs/screenshots/runs-light.png) |
| A gate, a question, Show older | ![Second Run, dark](docs/screenshots/runs-collapsed-dark.png) | ![Second Run, light](docs/screenshots/runs-collapsed-light.png) |
| Review filter | ![Review, dark](docs/screenshots/runs-review-dark.png) | ![Review, light](docs/screenshots/runs-review-light.png) |

- **A fourth view: List · Projects · Tree · Runs.** One section per orchestration Run, newest activity first.
  - **The header:** the objective (2 lines), host badges, task counts (running, waiting, failed, done) and
    "N to review" in Orca's link blue, and the age of the last activity.
  - It collapses like a project group (the same `closedGroups`), and Collapse all works.
  - **Inside:** the coordinator's chat first, as a normal card, then one card per task, newest first: the title (or
    the spec's first line), the gate's or question's text or the worker's last reply, its workspace, host and PR
    badges, its state, and the agent and model (`claude · opus-5-5`).
  - A Run shows its 5 newest tasks plus every one that runs, waits or awaits review; **Show N more** opens the rest.
  - A click opens the worker's chat in Orca, through the same path as a card (its workspace when the chat is not
    found). The PR number opens the PR.
- **States** (`AgentBoardCore/Runs.swift`, `runItemState`), most urgent first:
  - **needs you:** the worker's own chat waits on a prompt. This is still the only "needs you".
  - **waiting on a gate:** a pending decision gate (`gate-list`). Orca's `blocked` status alone is shown quietly as
    "blocked": old Runs have blocked tasks with no gate.
  - **asked a question / escalated:** a `question` or `escalation` from the worker that nobody handled (`inbox`).
  - **failed / stopped / lost:** the task or dispatch failed; the worker was stopped or abandoned; or its process
    exited or was lost while the task was still dispatched. A finished worker whose process exited is fine.
  - **running, done, queued.**
  - **Awaiting your review:** done (worker_done, succeeded), no pending gate, and an **open** PR on its workspace
    (a draft, a merged or a closed one does not count, nor one `gh` did not answer for). A quiet **Review** tag
    (eye icon, link blue), never the needs-you orange.
- **Needs you stays strict.** Review is not in Needs you or the menu bar count; it has its own **Review** pill,
  shown only in the Runs view (with Needs you, Running and Recent; Unread, Hide children and Hide idle are hidden
  there). In this view the pills count tasks' workers.
- **Which Runs:** activity inside the Recent period when that filter is on, otherwise the last 14 days. A Run with a
  live worker, or one waiting on a person, a gate or a question, shows however old. `run_unbound` only with a live
  worker. **Show N older Runs** at the end lifts the limit until the app quits. Search matches the objective (the
  whole Run), or a task's title, spec, branch and PR number (`#61` or `61`). The host picker keeps Runs that have a
  worker on that host.
- **Data, read-only** (`AgentBoardCore/RunsReader.swift`). Only while the Runs view is on screen, every 30 s
  (and at once when the view opens):
  - per host (this Mac and every paired server): `orchestration run-list --limit 100 --full` and
    `orchestration worker-list --limit 100 --full`;
  - per Run inside the period (or with a worker in that list): `task-list --run <id> --full`, again only when its
    workers changed, it still has work going on, or after 5 minutes;
  - per Run still at work: `gate-list --run <id>` and `inbox --run <id> --limit 50`;
  - the coordinator, once per Run (again after 10 minutes if not found): `coordinator_handle` from `run-list` when
    Orca has it, else `dispatch-show --task <id> --full` (`creator_orca_session_id`), else a message an Orca chat
    sent to one of the Run's workers. It is matched to a board chat by session id (or terminal handle). A Run
    whose coordinator is not found shows without one.
  - Only these six commands can be called (`RUNS_READ_COMMANDS`); a test checks every call. Nothing sends,
    replies, starts, stops, updates or resolves.
  - First read with the real Runs here: about 7 s (three hosts, ~100 Runs); the following ones about 2 s.
- **Paired servers.** Their own Runs are included. A worker that a Run on this Mac started on a paired server
  shows up there as a mirror Run (`coordinator_handle` `peer:…`, objective "Coordinated from …"): the mirror is not
  shown, and its row gives the worker's workspace on that server, matched by dispatch id. A host the health strip
  has as offline is not asked; its last Runs stay, and a worker on a stale host no longer counts as needs you.
- **Learned from real data:** `run-list` has no last-activity time (`updated_at` equals `created_at`), so a Run's
  activity comes from its tasks' `created_at` / `completed_at`; workers often share a worktree, so a worker without
  a session or terminal match gets no chat (never the workspace's newest one); one coordinator chat serves several
  Runs, so its activity does not count as the Run's.
- **Demo data:** two Runs over the demo workspaces (one with a running worker, one that needs you on the build
  server through a mirror, one awaiting review, a failed one and a finished one; one on the build server with a gate
  and a question) and a 40-day-old Run behind Show older. A new demo workspace, `search-filters`, with open PR #61.
- `AGENTBOARD_VIEW=runs`; `AGENTBOARD_SELFTEST=runs` (or `runs-older`) reads the Runs and prints what the view
  would draw, then quits.
- **Tests:** 166 (26 new in `RunsTests.swift`, on recorded CLI answers in `RunsFixtures.swift` and the demo Runs).

## 0.6.0

### Reply from the card

| | Dark | Light |
| --- | --- | --- |
| Reply field | ![Reply field, dark](docs/screenshots/reply-field-dark.png) | ![Reply field, light](docs/screenshots/reply-field-light.png) |
| Sent / queued | ![Sent, dark](docs/screenshots/reply-sent-dark.png) | ![Queued, dark](docs/screenshots/reply-queued-dark.png) |
| Failure keeps the text | ![Failed, dark](docs/screenshots/reply-failed-dark.png) | |
| ⌘R from the quick switcher | ![Reply from the switcher, dark](docs/screenshots/reply-from-switcher-dark.png) | |

- **Chat cards get an inline reply field.**
  - It is multi-line and grows up to 6 lines.
  - **Enter** sends, **Shift+Enter** (or ⌥Enter) adds a new line, and **Esc** cancels.
  - It has visible **Send** and **Cancel** buttons.
- **Which cards offer it** (`replyAffordance` in `AgentBoardCore/Reply.swift`):
  - **A finished, unread turn** (the agent asked and stopped): a quiet **Reply** button in the state row.
  - **Needs you** (blocked on a question tool or a permission prompt): **Answer in Orca**, which opens the chat, because a typed reply would only queue there. **Reply…** stays in the menu, and its field says the message queues until the prompt is answered in Orca.
  - **Every other chat:** **Reply…** in the ⋯ / right-click menu, and the keyboard key.
  - **Terminal agents** get nothing, because `orca agent send` refuses terminals.
- **Keyboard**
  - **Space** opens the selected chat's reply field.
  - **⌘R** in the quick switcher shows the board with that card's field open.
  - While the field has focus, every key goes to it.
- **Sending**
  - It uses `orca agent send --id=<orca_session_id:…> --text=<text> [--environment <host>] --json`, followed by `orca agent wait`.
  - It never uses `--now`.
  - `--text=` keeps a reply that starts with `--` from being read as a flag.
  - Nothing is sent without an explicit Send or Enter.
- **After sending**
  - The card shows **Sent 14:32** when the turn took the message, or **Queued 14:32** when Orca queued it.
  - A queued mark turns into Sent once a turn takes the message.
- **Failures keep the text.**
  - **A lost answer:** the button turns into **Retry**, which replays the same request with `--retry-request` and never sends twice.
  - **`refused` / `fenced` from `agent wait`:** the text goes back into the field with the reason.
  - **The card leaves the board while it holds text:** a banner keeps the text, with Copy and Discard.
  - Nothing is ever retried automatically.
- **Learned from real chats**
  - A chat that ends its turn with a question shows as `done` + unread, not "needs you".
  - Orca accepts a send to a chat whose worktree was removed; only `agent wait` reveals it.
- **Tests:** 123 (18 new in `ReplyTests.swift`).

## 0.5.0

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
  endpoint (`environment list` → `endpoints[].endpoint`, e.g. `ws://<server>:6768`), with this Mac's SSH keys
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

## 0.4.2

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

## 0.4.1

- **The ⋯ card button is visible.** `Menu` with `.menuStyle(.borderlessButton)` draws its label through AppKit,
  which ignored the muted colour and drew it faint (worst in dark mode). It now uses `.menuStyle(.button)` with
  `.buttonStyle(.plain)`: `Theme.mutedForeground` at rest, `Theme.foreground` on `Theme.muted` on hover.
- **Right-click anywhere on a card** opens the same actions as the ⋯ button (copy Orca session id, mark workspace as
  read, copy workspace path, the no-session note). Both menus are one view, `CardActions`. Left-click still opens
  the agent in Orca. Right-click on a workspace header offers "Mark workspace as read" and "Copy workspace path".

## 0.4.0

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

## 0.3.2

- **Collapse all / Expand all** in Projects: a quiet button next to the "N agents · N workspaces" counts. If any
  visible group is open it collapses them all, otherwise it expands them all; groups hidden by a filter or search
  keep their state. The logic is `allCollapsed` / `toggleAll` in `AgentBoardCore/Model.swift`, with tests.
- **Status counts in each project header**, collapsed or expanded: `2 [running] 1 [needs you] 1 [done]`, with the
  cards' own icons and colours (static, no spinner), only for states with agents (failed and unread too, as the
  cards show them). They replace the "N need you" text; each has a tooltip ("2 running"). Counting is
  `statusCounts` in `AgentBoardCore`. On narrow windows the host badges give way first, then "N ws · age", and the
  counts last.
- No keyboard shortcut: the app has no View menu or view-switching commands, so none was added.

## 0.3.1

- **Cards** are shorter: the title wraps to two lines (time and menu stay on the first), the metadata is two lines
  (`project / workspace`, truncated in the middle, with the host badge; then state, agent and children). In
  Projects and Tree the cards leave out the project, workspace, host and parent, which the headers above them
  already show once. The project name in a group header keeps its room: host badges and counts give way first.
- **"Needs you" is stricter than the plugin's.** The app counts only agents waiting or blocked on you, plus the
  latest chat of a workspace whose child waits. Unread is its own filter. The plugin's `plugin/src/model.ts` still
  counts unread as "needs me" (its chip and badge); the Mac app deliberately does not, and the menu bar count
  follows the app's rule.
- **Languages:** English and Brazilian Portuguese, following the system language. Strings are English keys in
  `resources/{en,pt-BR}.lproj/Localizable.strings`, generated by `scripts/gen-strings.py` (it fails when a string
  used in the code has no translation) and copied into the app by `build-app.sh`; code reads them with `L("...")`.
  Try it with `open -n "build/Agent Board.app" --args -AppleLanguages "(pt-BR)"`.

## 0.3.0: design

Roomier, with the hfps kit's macOS structure and Orca's own colours: dynamic light and dark colours
from Orca 1.4.304's theme (`Theme/Theme.swift`; Light, Dark or System in Settings), Inter bundled and registered for
the process (`resources/Fonts`, copied into the app by `build-app.sh`), Phosphor icons only (`scripts/icons/icons.txt`
-> `Theme/PhosphorIcons.swift`, the menu bar glyph included), nothing under 12 pt. Each card is its own surface
(hairline border, radius 12, 14x16 padding): status icon, title and time; the last reply (two lines, no prefix);
then project / workspace in mono, a neutral host badge, the children summary, the parent line and the state label.
No coloured bars: the status icon colour and the small state label say what needs you. The List is one flat list by
last activity; Projects groups by project (unified across hosts by Git remote); Tree keeps parents and children.
Text contrast is tested for every pair in both modes (`Tests/AgentBoardAppTests`).

## 0.2.1

- Spinner fix, the hfps app icon, and a standard window that AeroSpace tiles (see [AeroSpace](README.md#aerospace)).

## 0.2.0

- First version: the SwiftUI companion app in `mac/`, with the board rules ported from the plugin, opening agents through `terminal.reveal`, the menu bar count and window width limits.
