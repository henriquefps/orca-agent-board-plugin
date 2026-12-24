# Roadmap

## M0: prototype (done)

`prototype/`: a local Node server that reads Orca through its CLI and serves the board as one page, sized
like Orca's right sidebar (about 470 px). Used to settle what the board shows.

## M1: plugin skeleton (done)

- `worker-panel` plugin at the repository root: a right-sidebar panel drawn with Orca's components, backed
  by a Node worker, one typed protocol (`plugin/src/protocol.ts`).
- The worker builds the snapshot the prototype builds: the Orca CLI for parents, Git remotes, other hosts,
  linked PRs and last replies; the host API for events, opening and focusing, and as the whole source when
  the CLI is missing (with a notice saying what is off).
- List view with the filters (Needs me, Running, Unread, Hide children, Hide idle), host filter and search.
- Live updates from `agent.status.changed`, `workspace.changed`, `workspace.created` and
  `workspace.removed`, plus a poll only while a panel shows.
- Click opens the workspace (`workspace.open`, `terminal.focus`; the CLI for other Orca servers).

## M2: all views (done)

- Projects and Tree views.
- Status bar item: how many agents need you, hidden at zero; pressing it shows the panel.
- Settings: default view, refresh interval, floating workspace chats.

## M3: publish

- Done: tests (`orca plugin test`: board rules, worker and panel), `orca plugin check` scenarios (List,
  Projects, Tree, needs-you child, CLI unavailable, empty), screenshots from invented fixtures,
  `orca plugin validate`.
- Next: release tag `v0.1.0`, the `orca-plugin` topic and the catalog entry
  (`orca plugin release-entry`).

## v0.1.2 (done)

- One status icon per card (the badge is text only), a colour per machine (pressable host chips,
  remembered), a parent line on child cards, other machines' agents open in this computer's window
  (`workspace.open` with `runtime:<environment id>` rows; this never worked, see v0.1.4), and a message when the floating workspace is
  closed.

## v0.1.3 (done)

- Host chips are the plain host name again, everywhere (the v0.1.2 colour circles and their cycling are
  gone); on cards they are plain badges inside the card's press.
- **Card elements**: a header button opens a section with one switch per card element (project, machine,
  parent, last reply, status label, children summary, agent kind, time, subagents, terminal tag) and
  Show all; the choice applies to every card in every view and persists. Rows with nothing left collapse.
  Same capabilities as v0.1.2.

## v0.1.4 (done)

- Other machines' workspaces through the CLI's `terminal switch --environment <server>` (the agent's or
  the workspace's terminal, or a temporary "Orca Agents" terminal for a chat-only workspace). Tried on the
  desktop: it moves the other machine's own window, not this one, so opening a paired server's agent in
  this window stays a known limit ([plugin README](../plugin/README.md#known-limits)). Same capabilities as v0.1.3.

## v0.1.7 (done)

- Paired servers' agents, chats included, open in **this** computer's Orca window: the worker calls the
  local runtime's `terminal.reveal` over its socket (`plugin/src/reveal.ts`), falling back to `terminal switch`
  with a notice that it opened on the other machine. Chats on this computer focus their own tab with the
  same call. Same capabilities as v0.1.6.

## M4: macOS app (`mac/`)

- A SwiftUI companion app, built with SwiftPM (`mac/scripts/build-app.sh`), becomes the main product; the plugin
  stays in maintenance in the same repository.
- The repository is split in two: `mac/` (the app) and `plugin/` (the plugin's code and docs). The plugin's
  `orca-plugin.json` stays at the root, because Orca's Git installs read the manifest there.
- Done: the board rules ported to Swift with tests, List / Projects / Tree, filters, search, card elements, card
  actions, a window with a configurable minimum and maximum width, a menu bar count, always on top, Settings.
- Opening an agent in this Mac's Orca window, also on paired servers, through the local runtime `terminal.reveal`
  (the limit that v0.1.4 of the plugin could not get past).
- Next: live updates over the runtime socket instead of polling, an app icon, notarized release builds.

## Inbox (phone first)

A tab, Inbox: every orchestrator's turn ends in one place, what waits on you first, with optional AI
states, a brief per conversation and an order of what to do first, all switched off with one switch. Design in
[inbox.md](inbox.md). The tab, the AI analysis and the briefs and order are done.
Next:

- The Inbox in the desktop apps, read from the computer that serves it (an "Inbox server" setting with its Tailscale
  address), so the analysis runs, and is paid for, once.

## Tasks (phone first)

What the person asked their agents to do, across every chat they type in, with each task's state: to do, in progress, waiting on
them, parked, done, dropped. Design in [tasks.md](tasks.md). The engine's ledger is done: kept turn by turn, moved by merged pull requests
and releases, linked across chats by Orca's ids, corrected from the apps, with a switch in Settings (off by default). The phone's screens are done: the list by state and by
project, a task's page, the corrections and the old chats.

## Serve the phone app from any computer (after the Inbox review)

The phone app and the server it talks to become their own modules, apart from the Linux app, so either a Linux
computer or a Mac can serve them. One computer serves at a time: it holds the Inbox and runs its analysis.

- `web/` at the root for the phone app, and `engine/` at the root for the headless engine, with one adapter per
  platform: folders (XDG on Linux, Application Support on macOS), the notification key (Secret Service or the
  Keychain) and starting it (a systemd user service, or a launchd agent or the Mac app itself). `linux/` keeps the Qt
  app and its packaging; `mac/` keeps the Mac app.
- `phone-setup.sh` works on both (`tailscale serve`).
- Why: someone with only a Mac can use the phone app; today it needs a Linux computer.

## Android app (Capacitor shell)

A native Android shell around the phone app, for what a web app can't do. The shell loads the pages from the
computer that serves them (`server.url`), so screen and chat changes still arrive by reopening the app; only the
native parts need a new APK, offered by the engine inside the app. The web app keeps working without it, and turns
the extras on when it runs inside the shell. In order:

1. The shell, with notifications moved to the native layer (done: [phone.md](phone.md#the-android-app)).
2. Replies from the notification (inline reply) and buttons on it: Go ahead, Approve and Deny (done).
3. One ongoing live notification (Android Live Updates): how many agents work and wait on you, the
   most urgent conversation, the running time of the turn you started. Gone when nothing runs or waits (done).
4. Conversation-style notifications (each agent as a person, grouped by project) and bubbles that open the chat over
   any app (done).
5. Sharing into a chat: text, links and one or more images or files shared from any app go to the draft of the
   conversation you pick (recent conversations are direct targets in Android's share sheet) and stay there until
   sent; an image pasted in the message field is attached (done).
6. A Quick Settings tile with the waiting count.

Not planned: home screen widgets, and work for Samsung's Now Bar. The live notification is a standard Android Live
Update, which One UI shows in the shade; whether its Now Bar takes it is the phone's choice, with nothing for the app to add.

## Later

- Drop the CLI and the session-store read as Orca's host API grows (see the gaps in
  [orca-data-sources.md](orca-data-sources.md)).
- Replace the local socket call with a plugin host API for revealing a pane when Orca has one.
