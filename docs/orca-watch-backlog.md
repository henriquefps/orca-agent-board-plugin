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

## Big (proposals)

| Feature | Orca | Capability | State |
|---|---|---|---|
| `/mcp` screen: the chat's MCP servers, sign in and reconnect (Claude and Codex chats) | #42224, #51236 | `agent-session.mcp.v1` | waiting for a decision |
| Switch the agent inside a chat (Claude ↔ Codex), queued while it works | #54304, #68844, #68972 | `switch-provider.v2`, `staged-target-selection.v1` | waiting for a decision |
| `/fork`: a new chat from this one, with its history | #44250 | chat command | waiting for a decision |
| Switch account from the usage-limit card | #69188 | host accounts | waiting for a decision |
| A bot's chat as Orca mobile draws it: its question on a card answered right in the chat, a line for what it changed in its items, and the updates that came while you were away folded into a line each | #79361, #79391, #79445, #79484, #79488, #79564, #79570, #79598, #79886; #79269, #79272, #79325 | `bots.items.v1`, `bots.item-comment-question-id.v1`, `bots.item-comment-request-id.v1`; the folding needs none | waiting for a decision |
| What a chat's workflows and subagents did, in the Running sheet: a workflow's phases and agents with their counts, and finished ones kept as "N done" | #80399, #81184, #81794 | `agent-session.background-task-child-views.v1` and `agent-session.background-task-finished-runs.v1`, both declared by the client at sign-in (`Capabilities.swift`, outside a run's paths) | waiting for a decision |
