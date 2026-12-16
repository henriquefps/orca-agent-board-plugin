# Inbox

The phone has two tabs in a bottom bar: **Agents** (the board as it is) and **Inbox**. The board answers "where does
each piece of work stand"; the inbox answers "what needs me now", so moving between many projects costs less
attention. Phone first; the desktop apps get it later, from the same engine.

| Inbox (light) | (dark) | A row's detail (light) | (dark) | Settings › Inbox | AI costs |
|---|---|---|---|---|---|
| ![](screenshots/phone-inbox-light.png) | ![](screenshots/phone-inbox-dark.png) | ![](screenshots/phone-inbox-detail-light.png) | ![](screenshots/phone-inbox-detail-dark.png) | ![](screenshots/phone-inbox-settings-light.png) | ![](screenshots/phone-ai-costs-light.png) |

| Answered row (light) | (dark) |
|---|---|
| ![](screenshots/phone-inbox-answered-light.png) | ![](screenshots/phone-inbox-answered-dark.png) |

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
- **Filters:** the board's profiles (the same picker) and state chips: Waiting on you, Not answered (rows whose newest
  turn end has no answer yet), Decisions, Plans, Finished (and Archived); Decisions, Plans and Finished count only
  rows not answered yet, since an answered decision is no longer one to make. A chip with no rows is hidden.
- **An answered row** (a message of yours followed its newest turn end) drops the old state: its pill says *Answered*
  (or *Working* while the board shows the conversation going again), the reply buttons are gone, in the row and in
  the detail, and its summary or text stays dimmed as context. The old state stays in the data for stage 3.
- **A row** shows the project, branch, state, age and the message's first lines as plain text, with Reply and Open.
  With the AI analysis it shows the summary instead when there is one (short messages always show whole), marked
  with a sparkle, and the options the agent offered become reply buttons: a tap puts the reply in the chat's composer
  (or, in a row's detail, its reply field), never sends it. Opening a row shows the summary above the whole message,
  the conversation's earlier turn ends, a reply field and a link to the conversation in the chat.
- **Notifications:** a row entering *Waiting on you* notifies, through the existing Web Push and its prefs, also when
  the AI analysis is what moved it there.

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
when, the state, whether it waits on you, `answeredAt`, the item id when known, the AI analysis's `summary` and
`options`, and a decision record (what the person answered, clipped to 240 characters, and the delay) for stage 3;
nothing reads it yet. A row untouched for 30 days is dropped. `settings.json` holds All branches, the AI switch (`ai`)
today's counts (`day`, `analysed`, `failed`) and the monthly limit (`limit`, `limitOff`, `limitOverride`); `costs/`
holds the AI analysis's [costs](#costs). Nothing about the inbox reaches the log but the two switches and the
analyses' timings and HTTP statuses (`inbox: analysed 1 (Jev 0.3 s, Haiku 2.1 s)`, `Jev failed: HTTP 429`); never
message text, summaries, options or prompts.

### States

`decision`, `plan` (ready, asks to start), `question`, `blocked`, `finished`. Each has *waiting on you* or not.

- **Without AI** (`classifyTurn`): from what Orca already says. A pending approval or question is
  `question`/waiting; a failed, interrupted or blocked turn is `blocked`/waiting; the rest is `finished`. Every turn
  end gets this first; the AI analysis refines it a moment later.
- **With AI:** see [AI analysis](#ai-analysis).

### The phone

- **`inbox` lines** on the board's WebSocket: `{full, rows, removed, allBranches, ai}`. The first (and after each
  `client.hello`) has every row of the browser's profile; then only the rows that changed and the keys that left
  (a profile change counts), or the settings when they changed. A row: `key`, `cardId`, `title`, `project`,
  `workspace`, `branch`, `machine`, `archived`, `chat` (it opens in the phone's chat), `mobile` (Orca mobile's
  link), `count` (its turn ends), `working` (the board shows the conversation working now) and `turn`, the newest
  (`id`, `text`, `at`, `state`, `waiting`, `answeredAt`, `itemId`, `summary`, `options`). `ai`: `{on, missing,
  analysed, failed, usd, unknown, limit, offByLimit}` (the switch, the env keys missing, todays counts, todays
  spend and calls of unknown cost, the monthly limit and whether it turned the switch off).
- **Intents:** `inbox.archive {row}`, `inbox.unarchive {row}`, `inbox.turns {row}` (every turn end the row keeps,
  newest first), `inbox.setAllBranches {on}`, `inbox.setAI {on}`,
  `inbox.costs {period}` (the AI costs page's totals, see [Costs](#costs)) and `inbox.setLimit {usd}` (null: none). The detail's reply is the chat's own `chat.send {key: cardId,
  text}`; for a chat the browser has not open, the engine reads its fence from the newest page first.
- **Notifications:** a row entering *Waiting on you* sends a note under the phone's **Needs you** pref (and its
  Which chats and profile choices). A phone that gets it does not also get the board's needs-you or failed note for
  the same card in the same read; the note carries the row (`inbox`) and a tap opens `#inbox=<row key>`.
- **Demo data:** `--demo` has invented rows on the demo board's chats (memory only): a decision and a plan with
  summaries and reply buttons, an answered decision that had options, a blocked turn, finished ones with earlier
  turn ends, answered ones and an archived one; Settings shows invented counts and AI costs a month and a half of
  invented calls (3 on an older Jev with no price, so last month shows "unknown").

### AI analysis

`linux/engine/Sources/EngineKit/InboxAI.swift`. Two models, each behind a protocol (`InboxClassifier`,
`InboxSummarizer`) so the tests use fakes; no test calls the real APIs.

- **What is analysed:** a turn end seen after the first read (never the backlog the first read fills), in the
  inbox's scope, while the switch is on, once its whole text is known (after the chat's page is read, or the preview
  when no whole text can come). Once per turn end, never again; a restart drops the ones in flight. At most 2 at a
  time, off the board's loop; each call has 20 s to answer and 30 s in all.
- **Jev** (TypeSafe, `POST https://api.typesafe.ai/v1/systemone`, model pinned to `jev-1.14.0`): a choice of
  `decision` / `plan` / `question` / `blocked` / `finished` and a noul "the agent waits for the person to answer,
  choose, approve or act", on the message, the conversation's 3 previous turn ends (600 characters each) and the
  project name. The state comes from code (`decideTurn`), with Orca's facts first: a failed, interrupted or blocked
  turn stays `blocked`/waiting; a pending approval or question stays waiting (Jev may call it a decision or a plan,
  never finished); otherwise Jev's state, and waiting unless the noul is below **0.3**
  (`InboxAI.notWaitingBelow`). That line is the decision-apis band (yes above 0.7, no below 0.3, unsettled between)
  with the unsettled side counted as waiting, since a missed question costs more than one extra row. It is not fitted
  to labels yet; the decisions each turn end keeps are the labeled set for later.
- **Haiku** (Claude Haiku 5.5, `claude-haiku-5-5` on the Messages API, `output_config.format` JSON schema, effort
  low): only for a message longer than **280 characters**; shorter ones show whole. It returns a summary of at most
  two short lines in the message's own language and the replies the agent offered (0 to 4, each short), only when it
  really offered choices. The engine keeps at most 2 lines (120 characters each) and 4 options.
- **Failures:** a failed call (HTTP status, timeout, an answer not in the asked shape) leaves the turn end as it was
  without AI; Jev and Haiku fail separately. Each counts in today's failed calls.
- **Notifications:** a turn end the analysis moves into *Waiting on you* (still unanswered, the row's newest, under
  10 minutes old) notifies then, under Needs you.
- **Keys:** `TYPESAFE_API_KEY` and `ANTHROPIC_API_KEY` from the engine's environment, nothing else. They live in the
  computer's `skv` vault (groups `typesafe` and `anthropic`); the service starts the engine through
  `libexec/agent-board/agent-board-serve.sh`, which runs it under `skv run typesafe,anthropic` when skv has those
  groups and starts it plainly otherwise. The engine never writes a key to a file or a log. Without a key, that model
  is unavailable and Settings names the key; without both, the switch is disabled and the inbox works without AI.
- **Privacy:** a request carries only the message, the earlier turn ends and the project name.

### AI analysis switch

The analyses spend paid API tokens, so a switch in Settings (Inbox › AI analysis, on by default) turns them off at
any moment, for every phone (it lives in `inbox/settings.json` on the computer). While off, the inbox keeps working
without AI: new turn ends get the states above and no summary, and nothing is sent to the models, not even what was
queued. Turned back on, the next turn ends are analysed; nothing is backfilled, and what arrived while it was off
stays as it came. Under the switch, today's line ("Today US$0.0123 · 14 analysed", and the failed calls when there
are any) opens the AI costs page ([Costs](#costs)); the [monthly limit](#costs) can turn the switch off by itself.

### Costs

The person pays the calls with their own keys, so the engine records what each one costs
(`linux/engine/Sources/EngineKit/InboxCosts.swift`) and the phone shows it (Settings › Inbox › AI costs,
[phone.md](phone.md#settings)).

- **What is recorded:** one record per call the API answered with usage, successful or not (an answer not in the
  asked shape is billed all the same): the time, the provider (`typesafe` or `anthropic`), the model, the input and
  output tokens (Anthropic's cache read and write tokens when there are any), the cost in USD, the row's project,
  whether it worked, and a random id shared by the calls of one analysis (it counts analyses). Never any text. A call
  that got no answer (an HTTP error, a timeout) has no usage and is not billed: it counts only in today's failed calls.
- **Where:** `~/.config/agent-board/inbox/costs/` (0700), one 0600 JSON-lines file per month (`2026-12.jsonl`),
  appended; files older than 13 months are deleted. The engine keeps this month's and last month's records in memory.
- **Prices** (`InboxPrices`, one table with the date and the source in a comment), USD per million tokens, checked
  2026-12-16:

  | Model | Input | Output | Cache read | Cache write | Source |
  |---|---|---|---|---|---|
  | `jev-1.14.0` | 0.042 | free | | | https://docs.typesafe.ai/models |
  | `claude-haiku-5-5` | 0.10 | 0.50 | 0.01 | 0.125 | https://platform.claude.com/docs/en/about-claude/pricing |

  Haiku's prices are those for prompts up to 100K tokens, which the inbox's never reach. A model missing from the
  table records its tokens with the cost unknown: the page shows those calls as "unknown", never a guess.
- **The page's totals** (`inbox.costs {period}`, computed by the engine, never raw records): today, the last 7 days,
  this month and last month (spend and calls of unknown cost); the last 30 days by provider; and for the chosen period
  (`7d`, `month`, `lastMonth`) its calls, failed calls, analyses, average per analysis, and its split by model and by
  project. Days and months are the computer's local time.
- **Monthly limit** (optional, USD, empty by default; `inbox/settings.json`): when this month's spend reaches it, the
  engine turns the AI analysis off by itself, logs it, and the switch says "Off: monthly limit of US$X reached".
  Turned back on by hand, it stays on for the rest of the month, until a new limit is set (a limit the spend has
  already reached turns it off again; a higher one lifts the off). A new month turns back on what the limit turned
  off.

### Decisions

Each turn end keeps what the person answered and how long they took. Later, these become suggestions ("you usually
approve plans in this project"); nothing reads them yet.

## Stages

1. **Inbox without AI** (done): the bottom bar, the store, one row per conversation, the states from Orca, answered
   by itself, profiles and chips, the link to the chat, notifications.
2. **AI analysis** (done): Jev's states, Haiku's summaries and reply buttons, the switch, and each call's cost with
   the AI costs page and a monthly limit.
3. **Suggestions** from the decisions.
