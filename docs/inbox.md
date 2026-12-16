# Inbox

The phone has two tabs in a bottom bar: **Agents** (the board as it is) and **Inbox**. The board answers "where does
each piece of work stand"; the inbox answers "what needs me now", so moving between many projects costs less
attention. Phone first; the desktop apps get it later, from the same engine.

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
  Answered.
- **A row** shows the project, branch, state, age and the message: its summary when there is one, else the text
  (short messages always show whole). The options the agent offered become reply buttons. Opening a row shows the
  summary, the whole message, a reply field, and a link to the conversation in the chat.
- **Notifications:** a row entering *Waiting on you* notifies, through the existing Web Push and its prefs.

## How it works

The engine keeps the inbox, since it already follows every machine's chats and is always on. It writes each turn
end to the inbox store (`~/.config/agent-board/inbox/`, mode 0600): conversation, project, branch, machine, the
message, the state, when it arrived and when it was answered. Phones read it over the same connection as the
board; their own copy is a cache.

### States

`decision`, `plan` (ready, asks to start), `question`, `blocked`, `finished`. Each has *waiting on you* or not.

- **Without AI:** from what Orca already says. A pending approval or question is `question`/waiting; a failed or
  interrupted turn is `blocked`/waiting; the rest is `finished`.
- **With AI:** a decision model (TypeSafe Jev) answers typed questions on the message and the conversation's last
  few messages: which state, and whether it waits on the person. It answers with calibrated probabilities, so an
  uncertain answer counts as waiting on you. A small text model (Claude Haiku 5.5) writes the two-line summary and
  lifts the options offered, for the reply buttons. Messages under a length threshold are not summarized.

### AI analysis switch

The analyses spend paid API tokens, so a switch in Settings (Inbox › AI analysis) turns them off at any moment,
for every phone. While off, the inbox keeps working without AI: new turn ends get the states above and no summary,
and nothing is sent to the models. Turned back on, the next turn ends are analysed again; what arrived while it was
off stays as it came. The API keys live in the engine machine's credential store, never in a file in the repo.

### Decisions

Each row keeps what the person answered and how long they took. Later, these become suggestions ("you usually
approve plans in this project"); nothing reads them yet.

## Stages

1. **Inbox without AI:** the bottom bar, the store, one row per conversation, the states from Orca, answered by
   itself, profiles and chips, the link to the chat, notifications.
2. **AI analysis:** Jev's states, Haiku's summaries and reply buttons, and the switch.
3. **Suggestions** from the decisions.
