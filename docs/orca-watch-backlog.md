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
| One card above the message box says the chat's state and the way on: no connection (Reconnect), a message waiting, a paused bot (Resume), a message not sent (Try again), a start that failed, a usage limit. Ours has each in its own place: the connection and the failed message at the end of the transcript, the limit in it, a paused bot only in the computer's refusal | #101545, #101546, #101547, #102787 | none (UI only; resuming a bot needs the host's bot methods) | waiting for a decision |
| Models of your own Codex providers (a local server, a gateway) in a Codex chat's list; a chat that has started stays on its provider. The engine has to declare that it reads them, in `Capabilities.swift`, outside a run's paths | #100585, #102379 | the client declares `agent-session.codex-provider-models.v1` | waiting for a decision |
| After Update on a model Claude Code was too old for, the computer goes on with the refused message by itself (the update names the chat). Orca's own phone app does not ask for it yet | #94350 | `agent-cli-update.chat.v1` | next run |
| The computer's push notifications and the Mac and Linux apps' cards leave out a bare `NO_REPLY` (the phone's cards do); outside a run's paths | #87436 | none | waiting for a decision |

## Big (proposals)

| Feature | Orca | Capability | State |
|---|---|---|---|
| `/mcp` screen: the chat's MCP servers, sign in and reconnect (Claude and Codex chats) | #42224, #51236 | `agent-session.mcp.v1` | waiting for a decision |
| Switch the agent inside a chat (Claude ↔ Codex), queued while it works; with it, stopping a Codex chat's background commands that hold a queued switch | #54304, #68844, #68972, #83675, #85940, #77990, #101828 | `switch-provider.v2`, `staged-target-selection.v1`, `confirmed-home-switch.v1` | waiting for a decision |
| `/fork`: a new chat from this one, with its history | #44250 | chat command | waiting for a decision |
| One box behind + that starts a chat, a workspace or a bot's chat: the message first, then where it goes (computer, project, agent or bot, model), with its own draft and files | #89260, #92380, #93065 | none for a chat in a workspace (`agentSession.create`, `send`); the workspace and bot parts follow the host's methods | waiting for a decision |
| The Agents list as Orca's Threads: snooze a chat until a time, mark it done, reopen a closed one, filter by project, and snoozed, done and closed chats at the end of the list. Orca now announces it to everyone on the phone: every computer's chats in one list, those that need you on top, a swipe marks one done and closes its tab, a snoozed one comes back at its time or sooner if it needs you; deleting one removes it from every device | #93580, #93581, #93919, #95080, #96789, #96809, #95797, #96355, #97452, #98681 | `threads.records.v1` (`threads.list`, `threads.change`) | waiting for a decision |
| Move a chat to another computer, with its workspace; the old copy then only reads and says where it goes on: opening it leads to the new one with the unsent draft, and with the other computer out of reach it offers a separate copy here | #94219, #93832, #93884, #93888, #94007, #94296, #94351, #94386 | none advertised yet: no computer offers it | waiting for a decision |
| Install a missing agent from its chat: "Install Codex to start chatting" in an empty chat, a card above the box in one with messages; the computer downloads Claude or Codex with progress and Cancel, others run their maker's installer in a terminal; the box is locked while the agent is missing | #95019, #96240 | `managed-runtime.install.mobile.v1` for the download; `agentSession.agents` says what is missing | waiting for a decision |
| Switch account from the usage-limit card | #69188, #76833 | host accounts | waiting for a decision |
| A bot's chat as Orca mobile draws it: its question on a card answered right in the chat, another bot's answer on the card where it was asked, a line for what it changed in its items, and the updates that came while you were away folded into a line each | #79361, #79391, #79445, #79484, #79488, #79564, #79570, #79598, #79886; #79269, #79272, #79325, #100436, #102411 | `bots.items.v1`, `bots.item-comment-question-id.v1`, `bots.item-comment-request-id.v1`; the folding needs none | waiting for a decision |
