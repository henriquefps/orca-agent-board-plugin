# Inbox

The phone has the Inbox as a tab in its bottom bar, next to **Agents** (the board) and **Tasks** ([tasks.md](tasks.md)). The board answers "where does
each piece of work stand"; the inbox answers "what needs me now", so moving between many projects costs less
attention. Phone first; the desktop apps get it later, from the same engine.

| Inbox (light) | (dark) | The AI card in the chat (light) | (dark) | Settings › Inbox | AI costs |
|---|---|---|---|---|---|
| ![](screenshots/phone-inbox-light.png) | ![](screenshots/phone-inbox-dark.png) | ![](screenshots/phone-inbox-card-light.png) | ![](screenshots/phone-inbox-card-dark.png) | ![](screenshots/phone-inbox-settings-light.png) | ![](screenshots/phone-ai-costs-light.png) |

| Answered row (light) | (dark) |
|---|---|
| ![](screenshots/phone-inbox-answered-light.png) | ![](screenshots/phone-inbox-answered-dark.png) |

Demo data (`agent-board-engine --serve <port> --demo`). Using it on the phone: [phone.md](phone.md#the-inbox).

The whole inbox can be [turned off](#turning-the-inbox-off) in Settings; the rest of this page describes it on.

## What it shows

- **One row per conversation**, holding its latest turn end. Each time an agent ends a turn, the conversation's
  row moves to the top with that message; the earlier ones stay inside the row. An active orchestrator gives one
  row, not one per turn.
- **What waits on you, one state decides it:** a row waits while its newest turn end is not finished (a decision, a
  plan to approve, a question, something for the person to do themselves, blocked) and nothing of the person's
  followed it. A row stops waiting by itself when a message of yours follows it in the conversation, sent from the
  inbox, the board, Orca or Orca mobile. Nothing is marked by hand; a row can be archived, and comes back when the
  conversation ends another turn.
- **Groups, in the plan's order:** with the AI analysis on and a [plan](#the-plan), **Now** (what to do first, and why),
  **Later** (matters, can wait for the next break) and **No pending ask** (folded by default, with its count: the
  plan's stale or nothing-to-do rows, then every row that doesn't wait, finished or answered). A row that waits but
  isn't in the plan yet (it came after it) sits on top of Now, with no reason, until the next plan. Without AI or
  without a plan: *Waiting on you* and *For your information* (every row that doesn't wait), newest first.
- **Only conversations on `main` by default** (the orchestrators). A setting adds every branch.
- **Filters:** the board's profiles (the same picker) and state chips: Waiting on you, Not answered (rows whose newest
  turn end has no answer yet), Decisions, Plans, Finished (and Archived); Decisions, Plans and Finished count only
  rows not answered yet, since an answered decision is no longer one to make. A chip with no rows is hidden.
- **An answered row** (a message of yours followed its newest turn end) drops the old state: its pill says *Answered*
  (or *Working* while the board shows the conversation going again), Go ahead is gone, and its message stays dimmed
  as context. The old state stays in the data.
- **A row** shows the state, title, age and ⋯ (Open in Orca mobile, Archive), the project and branch, then its
  [brief](#the-brief) while it is not answered: the conversation's goal in one dimmed line, the **ask** (what the agent
  needs from you now) as the main line (up to 3 lines) with a chip of the effort and minutes ("Quick · 1 min", "Decide
  · 5 min", "Outside the chat · 10 min"), and the plan's **reason**, dimmed, after a sparkle. Without a brief, the
  message's first three lines as plain text (or, on a row stored by v3, its summary after a sparkle). When the AI
  analysis says a plain yes answers the turn and the row waits, **Go ahead** ("Pode seguir") sends that text to the
  conversation's chat.
- **A tap on a row opens the conversation:** the phone's chat at the message, else Orca mobile; a conversation whose
  agent is gone from the board opens its whole message in place (Markdown) and closes on a second tap. There is no
  screen of its own for a row: the chat is where the person reads and answers.
- **The AI card in the chat:** while a chat's row is not answered and the chat is not working, the chat ends with a
  card after the agent's last message (opened from the Inbox or from the board): the state pill, the effort chip, the
  age, the whole brief (**About**, **Where it stands**, **Needs from you**, and **Unblocks** when it says something;
  never clamped) and Go ahead when the row offers it; with no brief (AI off, a failed first brief) only the pill row,
  small. It is not a message: never copied, quoted or queued, and
  the transcript stays at the bottom under it. It follows the row's `inbox` lines live and goes once the row is
  answered or the chat works again.
- **Notifications:** a row entering *Waiting on you* notifies, through the existing Web Push and its prefs, also when
  the AI analysis is what moved it there; the note's body is the brief's ask when the row has one for that turn end,
  else the message. In the Android app the notification also has Reply and, where the row offers it, Go ahead
  ([phone.md](phone.md#the-android-app)).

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
  from the phone's chat, Go ahead or the board's reply field answers it at once.
- **Scope:** workspaces on the default branch (the main checkout, or a worktree on `main`/`master`), the floating
  workspace and the bots. **All branches** (phone Settings › Inbox) adds every workspace; it lives on the computer
  (`inbox/settings.json`), so it applies to every phone.
- **The first read** only fills the rows: notes come for turn ends seen later, and never for one more than 10 minutes
  old (a machine coming back).

### Turning the inbox off

Settings › Inbox › **Inbox** (on by default) turns all of it off for every phone and browser of this computer; open pages
follow at once. The engine keeps it as `on` in `inbox/settings.json`, apart from the AI analysis switch, which keeps its own
value. While off:

- **The engine does no inbox work:** `Inbox.observe` follows no turn end, no chat is read for a whole message or a
  transcript, and no brief, plan or Jev call starts, not even one already queued. A call already on its way ends, and its
  cost is recorded. The rows, the plan and the costs stay on disk, untouched.
- **Phones get no rows:** the `inbox` line says `on: false`, so there is no Inbox tab and no card in the chat;
  `#inbox` and the tap of an older notification land on the board. Settings › Inbox shows only the switch and AI costs (the
  history, with the monthly limit only while Tasks is on).
- **Notifications come from the board alone** ([phone.md](phone.md#notifications)), with the message's own words. In the
  Android app, one a row gave before stays, and can be answered, until its card moves on; the live notification counts who
  waits from the board.

Turned on again, the engine reads every machine and treats that read as its first: turn ends that came meanwhile fill the
rows without notes, and rows that wait without a brief get one ([the backfill](#the-brief)) when the AI analysis is on.

### The store

`~/.config/agent-board/inbox/` (mode 0700): one file per row (`<hash of the row key>.json`, mode 0600, written
atomically) and `settings.json`. A row is keyed by machine and session and holds project, workspace, branch,
machine, title, the profile member key, `archivedAt`, its [brief](#the-brief) (`brief`: about, status, ask, optional,
effort, minutes, unblocks, stale, `at` the turn end it reflects, and the model that wrote it) and its turn ends newest
first (at most 20): the message, when, the state, `answeredAt`, the item id when known and the AI analysis's
`goAhead` (a row stored by v3 also has its turn ends' `summary`, still read and shown while the row has no brief).
Whether a turn end waits on you is not stored: it is its state (every state but finished). A row untouched for 30
days is dropped. The person's prompt is never stored: the AI analysis gets it in memory when the turn end is seen.
`plan.json` (0600) holds the [plan](#the-plan): `at`, `model`, `order: [{row, group, reason}]` and `seen` (what each
row it read looked like, so a row changed since asks for a new one). `settings.json` holds the inbox's own switch (`on`), All branches, the AI switch
(`ai`), the models (`models: {brief, plan}`), today's counts (`day`, `analysed`, `failed`) and the monthly limit
(`limit`, `limitOff`, `limitOverride`); `costs/` holds the AI analysis's [costs](#costs). Nothing about the inbox
reaches the log but the switches and models and the calls' timings and HTTP statuses (`inbox: analysed 1 (Jev 0.3 s,
brief Haiku 2.1 s)`, `inbox: brief 1 (Haiku 2.1 s)`, `inbox: plan 7 rows (Haiku 5.0 s)`, `Jev failed: HTTP 429`);
never message text, briefs, reasons or prompts.

### States

`decision`, `plan` (ready, asks to start), `question` (needs an answer), `action` (the person has to do something
themselves outside the chat: test on a device, log in, configure, run a command), `blocked`, `finished`. One rule
decides the group: a turn end waits on you unless it is `finished` (`InboxTurn.waiting`), with or without AI, also
for rows stored before this rule.

- **Without AI** (`classifyTurn`): from what Orca already says. A pending approval or question is `question`; a
  failed, interrupted or blocked turn is `blocked`; the rest is `finished`. Every turn end gets this first; the AI
  analysis refines it a moment later.
- **With AI:** see [AI analysis](#ai-analysis).

### The phone

- **`inbox` lines** on the board's WebSocket: `{full, on, rows, removed, allBranches, ai, plan}`. The first (and after each
  `client.hello`) has every row of the browser's profile; then only the rows that changed and the keys that left
  (a profile change counts), or the settings and plan when they changed. Rows whose workspace the last read showed
  outside the inbox's scope (All branches turned off) are not sent. A row: `key`, `cardId`, `title`, `project`,
  `workspace`, `branch`, `machine`, `archived`, `chat` (it opens in the phone's chat), `mobile` (Orca mobile's
  link), `working` (the board shows the conversation working now), `turn`, the newest (`id`, `text`, `at`,
  `state`, `waiting`, `answeredAt`, `itemId`, `summary` (v3's), `goAhead`), and `brief` when it reflects that turn
  end. `ai`: `{on, missing, analysed, failed, usd, unknown, limit, offByLimit, models: {brief, plan}}` (the switch,
  the env keys missing, today's counts, today's spend and calls of unknown cost, the monthly limit and whether it
  turned the switch off, the models). `plan`: `{at, model, order: [{row, group, reason}]}` on the rows the browser
  gets, or null. The phone groups by the plan only while `ai.on`.
- **Intents:** `inbox.setOn {on}` (the whole inbox), `inbox.archive {row}`, `inbox.unarchive {row}`, `inbox.setAllBranches {on}`, `inbox.setAI {on}`,
  `inbox.setModel {part: "brief"|"plan", model: "claude-haiku-5-5"|"claude-sonnet-5-5"}`, `inbox.costs {period}` (the
  AI costs page's totals, see [Costs](#costs)) and `inbox.setLimit {usd}` (null: none).
  Go ahead is the chat's own `chat.send {key: cardId, text}` (in the open chat, through the chat's Send, so it shows
  as a pending message); for a chat the browser has not open, the engine reads its fence from the newest page first.
- **Notifications:** a row entering *Waiting on you* sends a note under the phone's **Needs you** pref (and its
  Which chats and profile choices). A phone that gets it does not also get the board's needs-you or failed note for
  the same card in the same read; the note carries the row (`inbox`) and whether its chat opens on the phone
  (`chat`): a tap opens the chat (`#chat=<cardId>`), else the Inbox tab (`#inbox`).
- **Demo data:** `--demo` has invented rows on the demo board's chats (memory only), each with a brief: a decision, a
  plan, an `action` turn (its brief shown whole in the card), a question a plain yes answers (Go ahead), a blocked
  turn, an optional ask, a stale bot report, a finished one with earlier turn ends, a finished one whose agent is gone
  (no chat: it opens in place, no brief), answered ones and an archived one; and a plan with now, later and clear.
  Settings shows invented counts and the default models, and AI costs a month and a half of invented calls (the last
  week's plans on Sonnet; 3 on an older Jev with no price, so last month shows "unknown").

### AI analysis

`linux/engine/Sources/EngineKit/InboxAI.swift`. Three calls, each behind a protocol (`InboxClassifier` for Jev,
`InboxWriter` for the brief and the plan) so the tests use fakes; no test calls the real APIs (a live check,
`InboxLiveTests`, runs only with `INBOX_LIVE=1`, on an invented conversation).

- **What is analysed:** a turn end seen after the first read (never the backlog the first read fills; that is the
  [backfill](#the-brief)'s), in the inbox's scope, while the switch is on, once its whole text is known (after the
  chat's page is read, or the preview when no whole text can come). Once per turn end, never again; a restart drops
  the ones in flight. Jev and the brief run side by side; at most 2 analyses at a time, off the board's loop. Jev's
  call has 20 s to answer and 30 s in all, the brief's and the plan's 60 s and 90 s.
- **Jev** (TypeSafe, `POST https://api.typesafe.ai/v1/systemone`, model pinned to `jev-1.14.0`): a choice of
  `decision` / `plan` / `question` / `action` / `blocked` / `finished` (criteria written not to overlap: `question`
  needs an answer, `action` needs the person to do something themselves) and a noul `goAhead`, "does the agent only
  ask for permission to go on with what it described (continue, merge, deploy), so that a plain yes is a complete
  answer?", on the message, the conversation's 3 previous turn ends (600 characters each) and the project name. The
  state comes from code (`decideTurn`), with Orca's facts first: a failed, interrupted or blocked turn stays
  `blocked`; a pending approval or question stays a `question` (Jev may call it a decision or a plan, never
  finished); otherwise Jev's state. Go ahead shows when the noul is at least **0.7** (`InboxAI.goAheadFrom`, the
  decision-apis band's clear yes: a wrong button is worse than none), the turn waits and it is not on a pending
  prompt (the chat has that prompt's own buttons). It is not fitted to labels.
- **Failures:** a failed call (HTTP status, timeout, an answer not in the asked shape) leaves what was there: the
  turn end's state without AI, the previous brief, the previous plan. Each counts in today's failed calls. A failed brief is tried once more after 30 s (a bad answer, a timeout, no network,
  HTTP 429 or 5xx), not after another 4xx, with AI off, or when the row was answered or archived or a newer turn end came; a
  second failure stays failed. An empty ask (nothing pending) is accepted: the row shows the about line in its place.
- **Notifications:** a turn end the analysis moves into *Waiting on you* (still unanswered, the row's newest, under
  10 minutes old) notifies then, under Needs you, its body the new brief's ask.
- **Keys:** `TYPESAFE_API_KEY` (Jev) and `ANTHROPIC_API_KEY` (the brief and the plan) from the engine's environment,
  nothing else. They live in the computer's `skv` vault (groups `typesafe` and `anthropic`); the service starts the
  engine through `libexec/agent-board/agent-board-serve.sh`, which runs it under `skv run typesafe,anthropic` when skv
  has those groups and starts it plainly otherwise. The engine never writes a key to a file or a log. Without a key,
  that model is unavailable and Settings names the key; without both, the switch is disabled and the inbox works
  without AI.
- **Privacy:** Jev's request carries only the message, the earlier turn ends and the project name; the brief's the
  conversation's transcript (clipped) or its previous brief, earlier turn ends and the person's last prompt, with the
  project and title; the plan's the waiting rows' projects, ages and briefs (a row without a brief: its title and
  message, clipped at 1 000 characters).

#### The brief

One per conversation, on the row (`InboxBrief`), written in the conversation's language so the person gets back into
it in seconds without opening the chat:

- **about:** what the conversation is for, its larger goal (not the last step), one line;
- **status:** what is done or decided and where it stands now;
- **ask:** every ask of the agent's last message, as an instruction ("Decide whether…", "Test X on the phone and say
  whether…"), or "Nothing: it finished.";
- **optional** (nothing waits on the answer), **effort** (`quick`, `decide`, `review`, `outside`, `none`),
  **minutes** (the person's attention), **unblocks** (what moves once they answer, or "") and **stale** (abandoned or
  outdated);
- **at** (the turn end it reflects) and **model**.

Every analysed turn end writes it, whatever the message's length:

- **The first brief** (the row has none) reads the conversation's transcript: the newest history pages through
  `agentSession.history` (from the tail, back to about 100 items, 4 pages at most), the person's and the agent's
  messages, tool calls and other items left out; the person's messages clipped at 2 500 characters, the agent's at
  3 000, the message the brief is for at 14 000, the newest kept within 60 000 characters (so a prompt stays far
  under Haiku's 100K-token price step). Without history (CLI machines, terminal agents, a failed read), the row's
  stored turn ends (up to 20) and the person's last prompt stand in for it.
- **An update** reads the previous brief, the person's last prompt (2 500 characters, memory only), the row's 3
  previous turn ends (600 characters each) and the new message (14 000); the model keeps what still holds, updates
  what changed and rewrites the ask from the newest message only. A brief never replaces one for a newer turn end.
- **The backfill:** when the engine starts with AI on (after its first read) and when AI or the inbox is switched on, the rows
  that wait without a brief (in scope, not archived, unanswered, newest turn end under 7 days old) get one, newest
  first, at most 30 at a time, through the same queue (Jev not asked). A row is taken once in the engine's life.
- **The call:** the Messages API (`anthropic-version: 2026-10-21`), structured output (`output_config.format`
  JSON schema, every field required, `additionalProperties: false`), `max_tokens` 4 000, effort `low` on Haiku 5.5
  and `medium` on Sonnet 5.5. No `thinking` (Haiku thinks adaptively by default; Sonnet refuses it disabled), no
  temperature, no prefill. The transcript is data, never instructions; the prompt asks for plain sentences, no file
  names or details that don't change the decision. The engine folds each field to one line, as a guard.

#### The plan

One call over the briefs of the rows that wait (not finished, unanswered, not archived, in scope; the newest 40),
for every row on the computer: profiles filter on the phone, and the order stays valid for each subset. Each row
goes as a short id, its project, the hours since its turn end and its brief. The model answers, in order, each row's
`group` (`now`: do it now; `later`: matters but can wait for the next break; `clear`: stale or nothing to do) and a
one-sentence `reason`, in the briefs' language, using only facts from the briefs (unblocks, optional, effort,
minutes, stale): first what is quick and unblocks an agent, then what matters, last what can wait; `now` only for
what unblocks an agent or has a deadline or risk in the briefs; optional asks go to later or clear. How much a
project matters comes from the content itself (client work, a partner, deadlines, broken production weigh more; bots
that only report and stale conversations less). Same call shape as the brief (`max_tokens` 4 000 plus 150 a row).

- **When:** a waiting row missing from the plan, or whose brief changed since, asks for a new one: 60 s after the
  last such change, at most once every 5 minutes, never while one of those rows' briefs is in flight, and only with AI
  on. A row answered or archived leaves the plan at once, with no call; a row the model left out stays unranked.
- **Kept** in `plan.json`; a failed call keeps the previous plan.

#### Models

Settings › Inbox › **Briefs** and **Order** pick each part's model, `claude-haiku-5-5` (the default) or
`claude-sonnet-5-5` (a little better, about 20× the price), kept in `inbox/settings.json` (`models: {brief, plan}`)
for every phone. Haiku 5.5 was judged good enough for both on 10 real waiting chats.

### AI analysis switch

The analyses spend paid API tokens, so a switch in Settings (Inbox › AI analysis, on by default) turns them off at
any moment, for every phone (it lives in `inbox/settings.json` on the computer). While off, the inbox keeps working
without AI: new turn ends get the states above, no brief and no new plan (the phone groups without one), and nothing
is sent to the models, not even what was queued. Turned back on, the next turn ends are analysed and the rows that
wait without a brief get one ([the backfill](#the-brief)); turn ends that arrived while it was off keep their states
from Orca. Under the switch, today's line ("Today US$0.0123 · 14 analysed", and the failed calls when there
are any) opens the AI costs page ([Costs](#costs)); the [monthly limit](#costs) can turn the switch off by itself.

### Costs

The person pays the calls with their own keys, so the engine records what each one costs
(`linux/engine/Sources/EngineKit/InboxCosts.swift`) and the phone shows it (Settings › Inbox › AI costs,
[phone.md](phone.md#settings)).

- **What is recorded:** one record per call the API answered with usage, successful or not (an answer not in the
  asked shape is billed all the same): the time, the provider (`typesafe` or `anthropic`), the model, the input and
  output tokens (Anthropic's cache read and write tokens when there are any), the cost in USD, the row's project
  (none for a plan: "—"), whether it worked, the feature when it is not the Inbox (`tasks`: [tasks.md](tasks.md)), and a random id shared by the calls of one analysis (it counts
  analyses; a plan is one of its own). Never any text. A call
  that got no answer (an HTTP error, a timeout) has no usage and is not billed: it counts only in today's failed calls.
- **Where:** `~/.config/agent-board/inbox/costs/` (0700), one 0600 JSON-lines file per month (`2026-12.jsonl`),
  appended; files older than 13 months are deleted. The engine keeps this month's and last month's records in memory.
- **Prices** (`InboxPrices`, one table with the date and the source in a comment), USD per million tokens, checked
  2026-12-16 (Sonnet 5.5 2026-12-19, Sonnet 5.6 and Jev 1.16 2026-12-24):

  | Model | Input | Output | Cache read | Cache write | Source |
  |---|---|---|---|---|---|
  | `jev-1.14.0` | 0.042 | free | | | https://docs.typesafe.ai/models |
  | `jev-1.16.0` (Tasks only) | 0.042 | free | | | the same page; half until 2026-12-31, recorded at the full price |
  | `claude-haiku-5-5` | 0.10 | 0.50 | 0.01 | 0.125 | https://platform.claude.com/docs/en/about-claude/pricing |
  | `claude-sonnet-5-5` | 2 | 10 | 0.10 | 2.50 | https://platform.claude.com/docs/en/about-claude/pricing |
  | `claude-sonnet-5-6` (Tasks only) | 2 | 10 | 0.10 | 2.50 | https://platform.claude.com/docs/en/about-claude/pricing |

  Haiku's prices are those for prompts up to 100K tokens, which the inbox's never reach; Sonnet has one price for
  every prompt size. Cache writes are the 5-minute ones. A model missing from the
  table records its tokens with the cost unknown: the page shows those calls as "unknown", never a guess.
- **The page's totals** (`inbox.costs {period}`, computed by the engine, never raw records): today, the last 7 days,
  this month and last month (spend and calls of unknown cost); the last 30 days by provider; and for the chosen period
  (`7d`, `month`, `lastMonth`) its calls, failed calls, analyses, average per analysis, and its split by feature, by model and by
  project. The `ai.usd` of an `inbox` line is the Inbox's part of today alone. Days and months are the computer's local time.
- **Monthly limit** (optional, USD, empty by default; `inbox/settings.json`): when this month's spend, the Inbox's and [Tasks](tasks.md)', reaches it, the
  engine turns the AI analysis off by itself (and Tasks stops), logs it, and the switch says "Off: monthly limit of US$X reached".
  Turned back on by hand, it stays on for the rest of the month, until a new limit is set (a limit the spend has
  already reached turns it off again; a higher one lifts the off). A new month turns back on what the limit turned
  off.

## Stages

1. **Inbox without AI** (done): the bottom bar, the store, one row per conversation, the states from Orca, answered
   by itself, profiles and chips, the link to the chat, notifications.
2. **AI analysis** (done): Jev's states and go-ahead, the AI card in the chat, the switch, and each call's cost with
   the AI costs page and a monthly limit.
3. **Briefs and order** (done): a brief per conversation from its transcript, kept up to date at each turn end and
   backfilled; the plan's Now, Later and No pending ask with a reason per row; the models in Settings.
