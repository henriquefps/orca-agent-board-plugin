# Orca watch: backlog

Orca mobile features that a run of the [Orca watch](orca-watch.md) found and did not ship. Every run reads this file
(step 1), works on what is marked **next run**, and updates it in its PR (step 4): what shipped leaves the file, and
what it found and did not ship comes in. All of these are official Orca mobile features; the ones that need the
protocol are gated on the capability the host advertises.

States:

- **next run:** a small or medium feature to implement in the next run that has room for it.
- **waiting for a decision:** the owner decides whether and when; a run does not implement it. Big features always
  start here, as a proposal.

## Medium

| Feature | Orca | Capability | State |
|---|---|---|---|
| Step details in sheets (each step is one line; a sheet rises from below with its full input and output, or an edit's diff with Copy diff and Open file) | #71165, #76535, #76685 | none (UI only) | waiting for a decision |
| Attachments when answering an agent's question | #57313 | `question-answer-attachments.v1` | waiting for a decision |
| Syntax colours and changed-word highlights in diffs | #57266 | none (UI only) | waiting for a decision |
| A bot whose chat only waits on its own background task says so in the Bots tab ("Waiting on its background task" in place of Working); the engine's bot rows are outside a run's paths | #85010 | none (`waitsOnBackground` in the bot's chat list) | waiting for a decision |
| The model that answers in place of the picked one, beside it on the model chip (an OMP chat's retry fallback; Claude's own fallback) | #94355 | none (`current.answeringModel`, `fallbackModel` in the chat's options) | next run |
| The computer's push notifications and the Mac and Linux apps' cards leave out a bare `NO_REPLY` (the phone's cards do); outside a run's paths | #87436 | none | waiting for a decision |

## Big (proposals)

| Feature | Orca | Capability | State |
|---|---|---|---|
| `/mcp` screen: the chat's MCP servers, sign in and reconnect (Claude and Codex chats) | #42224, #51236 | `agent-session.mcp.v1` | waiting for a decision |
| Switch the agent inside a chat (Claude ↔ Codex), queued while it works; with it, stopping a Codex chat's background commands that hold a queued switch | #54304, #68844, #68972, #83675, #85940, #77990 | `switch-provider.v2`, `staged-target-selection.v1`, `confirmed-home-switch.v1` | waiting for a decision |
| `/fork`: a new chat from this one, with its history | #44250 | chat command | waiting for a decision |
| One box behind + that starts a chat, a workspace or a bot's chat: the message first, then where it goes (computer, project, agent or bot, model), with its own draft and files | #89260, #92380, #93065 | none for a chat in a workspace (`agentSession.create`, `send`); the workspace and bot parts follow the host's methods | waiting for a decision |
| The Agents list as Orca's Threads: snooze a chat until a time, mark it done, reopen a closed one, filter by project, and snoozed, done and closed chats at the end of the list | #93580, #93581, #93919, #95080, #96789, #96809, #95797 | `threads.records.v1` (`threads.list`, `threads.change`) | waiting for a decision |
| Move a chat to another computer, with its workspace; the old copy then only reads and says where it goes on | #94219, #93832, #93884, #93888, #94007, #94296 | none advertised yet: Orca has no button for it | waiting for a decision |
| Switch account from the usage-limit card | #69188, #76833 | host accounts | waiting for a decision |
| A bot's chat as Orca mobile draws it: its question on a card answered right in the chat, a line for what it changed in its items, and the updates that came while you were away folded into a line each | #79361, #79391, #79445, #79484, #79488, #79564, #79570, #79598, #79886; #79269, #79272, #79325 | `bots.items.v1`, `bots.item-comment-question-id.v1`, `bots.item-comment-request-id.v1`; the folding needs none | waiting for a decision |
