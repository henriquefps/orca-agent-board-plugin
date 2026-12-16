# Inbox

The phone has two tabs in a bottom bar: **Agents** (the board as it is) and **Inbox**. The board answers "where does
each piece of work stand"; the inbox answers "what needs me now", so moving between many projects costs less
attention. Phone first; the desktop apps get it later, from the same engine.

| Inbox (light) | (dark) | A row's detail (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-inbox-light.png) | ![](screenshots/phone-inbox-dark.png) | ![](screenshots/phone-inbox-detail-light.png) | ![](screenshots/phone-inbox-detail-dark.png) |

Demo data (`agent-board-engine --serve <port> --demo`). Using it on the phone: [phone.md](phone.md#the-inbox).

## What it shows

- **One row per conversation**, holding its latest turn end. Each time an agent ends a turn, the conversation's
  row moves to the top with that message; the earlier ones stay inside the row. An active orchestrator gives one
  row, not one per turn.
- **Two groups:** *Waiting on you* (a decision, a plan to approve, a question, blocked) and *For your information*
  (finished). A row leaves *Waiting on you* by itself when a message of yours follows it in the conversation, sent
  from the inbox, the board, Orca or Orca mobile. Nothing is marked by hand; a row can be archived, and comes back
  when the conversation ends another turn.
- **Only conversations on `main` by default** (the orchestrators). A setting adds every branch.
- **Filters:** the board's profiles (the same picker) and state chips: Waiting on you, Decisions, Plans, Finished,
  Answered (and Archived); a chip with no rows is hidden.
- **A row** shows the project, branch, state, age and the message's first lines as plain text, with Reply and Open.
  With AI (stage 2) it shows the summary instead when there is one (short messages always show whole), and the
  options the agent offered become reply buttons. Opening a row shows the whole message, the conversation's earlier
  turn ends, a reply field and a link to the conversation in the chat.
- **Notifications:** a row entering *Waiting on you* notifies, through the existing Web Push and its prefs.

## How it works

The engine keeps the inbox (`linux/engine/Sources/EngineKit/Inbox.swift`), since it already follows every machine's
chats and is always on. Phones read it over the same connection as the board.

### Turn ends and their text

- **Where turn ends come from: the board's snapshots.** Every read of every machine (OrcaLink or the CLI) goes
  through `Inbox.observe`. A conversation that is not working and whose time (`updatedAt`) or state (done, waiting,
  blocked, failed, interrupted) changed since the last read has ended a turn; one whose message and state equal the
  newest kept is not a new one. This covers every machine and every conversation at no extra cost, and the engine
  already reads them. The chat streams the engine holds are no source: the suggestion reader keeps at most 12, only
  for chats the board shows, and machines read through the CLI have none.
- **The text:** the board's preview of the last reply is cut at 400 characters, so for a structured chat on a machine
  connected over OrcaLink the engine reads the chat's newest page once (`agentSession.history` from the tail, 30
  items, no stream; `agentSession.item` when the page cut the message) and keeps the last reply whole (at most 32 000
  characters) with its item id, which lets the phone open the chat at that message. While a new turn already runs,
  and on CLI machines and terminal agents, the preview stays.
- **Answered:** a turn end that ended on a prompt (an approval or a question) is answered when the conversation leaves
  the prompt. Any other is answered when the board shows a newer prompt of the person's (Orca's mail from another
  agent, `──── From: …`, is not an answer), or, without prompts on the board, when a new turn starts. A message sent
  from the phone's chat, the Inbox's reply or the board's reply field answers it at once.
- **Scope:** workspaces on the default branch (the main checkout, or a worktree on `main`/`master`), the floating
  workspace and the bots. **All branches** (phone Settings › Inbox) adds every workspace; it lives on the computer
  (`inbox/settings.json`), so it applies to every phone.
- **The first read** only fills the rows: notes come for turn ends seen later, and never for one more than 10 minutes
  old (a machine coming back).

### The store

`~/.config/agent-board/inbox/` (mode 0700): one file per row (`<hash of the row key>.json`, mode 0600, written
atomically) and `settings.json`. A row is keyed by machine and session and holds project, workspace, branch,
machine, title, the profile member key, `archivedAt`, and its turn ends newest first (at most 20): the message,
when, the state, whether it waits on you, `answeredAt`, the item id when known, and a decision record (what the
person answered, clipped to 240 characters, and the delay) for stage 3; nothing reads it yet. A row untouched for 30
days is dropped. Nothing about the inbox reaches the log but the All branches switch; never message text.

### States

`decision`, `plan` (ready, asks to start), `question`, `blocked`, `finished`. Each has *waiting on you* or not.

- **Without AI** (`classifyTurn`, the one function stage 2 replaces): from what Orca already says. A pending
  approval or question is `question`/waiting; a failed, interrupted or blocked turn is `blocked`/waiting; the rest is
  `finished`.
- **With AI:** a decision model (TypeSafe Jev) answers typed questions on the message and the conversation's last
  few messages: which state, and whether it waits on the person. It answers with calibrated probabilities, so an
  uncertain answer counts as waiting on you. A small text model (Claude Haiku 5.5) writes the two-line summary and
  lifts the options offered, for the reply buttons. Messages under a length threshold are not summarized.

### The phone

- **`inbox` lines** on the board's WebSocket: `{full, rows, removed, allBranches}`. The first (and after each
  `client.hello`) has every row of the browser's profile; then only the rows that changed and the keys that left
  (a profile change counts). A row: `key`, `cardId`, `title`, `project`, `workspace`, `branch`, `machine`,
  `archived`, `chat` (it opens in the phone's chat), `mobile` (Orca mobile's link), `count` (its turn ends) and
  `turn`, the newest (`id`, `text`, `at`, `state`, `waiting`, `answeredAt`, `itemId`).
- **Intents:** `inbox.archive {row}`, `inbox.unarchive {row}`, `inbox.turns {row}` (every turn end the row keeps,
  newest first) and `inbox.setAllBranches {on}`. The detail's reply is the chat's own `chat.send {key: cardId,
  text}`; for a chat the browser has not open, the engine reads its fence from the newest page first.
- **Notifications:** a row entering *Waiting on you* sends a note under the phone's **Needs you** pref (and its
  Which chats and profile choices). A phone that gets it does not also get the board's needs-you or failed note for
  the same card in the same read; the note carries the row (`inbox`) and a tap opens `#inbox=<row key>`.
- **Demo data:** `--demo` has invented rows on the demo board's chats (memory only): a question, a blocked turn,
  finished ones with earlier turn ends, answered ones and an archived one.

### AI analysis switch

The analyses spend paid API tokens, so a switch in Settings (Inbox › AI analysis) turns them off at any moment,
for every phone. While off, the inbox keeps working without AI: new turn ends get the states above and no summary,
and nothing is sent to the models. Turned back on, the next turn ends are analysed again; what arrived while it was
off stays as it came. The API keys live in the engine machine's credential store, never in a file in the repo.

### Decisions

Each turn end keeps what the person answered and how long they took. Later, these become suggestions ("you usually
approve plans in this project"); nothing reads them yet.

## Stages

1. **Inbox without AI** (done): the bottom bar, the store, one row per conversation, the states from Orca, answered
   by itself, profiles and chips, the link to the chat, notifications.
2. **AI analysis:** Jev's states, Haiku's summaries and reply buttons, and the switch.
3. **Suggestions** from the decisions.
