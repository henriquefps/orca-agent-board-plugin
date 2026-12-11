> Spike from PR #18 (closed without merge). The probe scripts were not kept: they rely on Orca internals. Decision: no prompt suggestions in the board until Orca offers a passive, documented read; 0.6.0 ships a plain card reply through `orca agent send`.
>
> Update, 0.9.0: OrcaLink (a native client of the pairing protocol, [orcalink.md](orcalink.md)) removed the transport problem, and the board now shows suggestions opt-in, with the cost limits from the end of this report ([orcalink.md, phase 3](orcalink.md#phase-3-suggested-replies-090)).

# Report: Orca's prompt suggestion from outside the Orca window

Orca 1.4.305 on macOS, paired host Winboat (Windows). Investigation only: no app changes. Sources read in
`app.asar` (`out/main/chunks/packed-backend-*.js`, `packed-backend-startup-*.js`), the renderer
(`client-*.js`, `NativeChatView-*.js`, `NativeChatComposer-*.js`) and
`shared/agent-session/capabilities/agent-session-runtime-capabilities.js`. Experiments used only throwaway
chats the spike launched itself (one local, two on Winboat), all closed afterwards.

## Short answer

- The suggestion is readable from outside the window, but **only over a streaming transport**, and Orca
  serves streams only to its own window (IPC) and to **paired clients** (an end-to-end-encrypted WebSocket).
  The local unix socket that Agent Board already uses is **unary only**.
- On Winboat it works: frames arrive and a suggestion shows up about **1–2 s after a turn ends**.
- Reading it is not passive. Declaring interest **unpauses Claude Code's suggestion** while you are attached,
  and for **Codex it can start a `thread/sample` model call**.
- **Recommendation: do not build the card reply on this path in 0.6.0.** Ask Orca for an official read (see
  the end of this report). Meanwhile, a free-text card reply through `orca agent send` can ship without the
  suggestion.

## 1. Which RPC, which params, who may call it

- **Method:** `agentSession.subscribe`. It is a streaming method, has `permission: 'workspace'` and is
  shared with teammate views.
- **Params** (strict schema):

  ```ts
  {
    sessionId: string,
    cursor?: { epoch, sequence },
    capabilities?: {
      textAppend?: 1,
      toolOutputAppend?: 1,
      promptSuggestions?: 1,
      liveTextViewer?: { id, shown, seq },
    },
  }
  ```

  - `capabilities.promptSuggestions: 1` makes the subscriber `showsPromptSuggestions`. Without it, the
    suggestion is never sent to that subscriber.
- **Other streams nearby:**
  - `agentSession.subscribeStatus` (params `null`)
  - `agentSession.subscribeTurnCompletions` (`{includePrompts}`)
  - `agentSession.subscribeAvailability`
  - `agentSession.unsubscribe`
- **The handler itself has no `clientKind` refusal**, unlike `terminal.reveal`. Phones only get bounded
  frames.
- **The transport is what blocks it.** The dispatcher refuses streaming methods on unary transports:

  ```json
  {"ok":false,"error":{"code":"method_not_supported","message":"Method agentSession.subscribe requires a streaming transport"}}
  ```

  - That is the exact reply on the local unix socket (`probe-local.mjs`). The socket server only calls
    `dispatcher.dispatch`.
  - `dispatchStreamingObjects` is called only from desktop IPC (`runtime-subscribe.start`), the paired
    WebSocket server, and teammate-view relays.
- **Paired callers have a `clientKind`**, so the host gates `agentSession.*` on declared client
  capabilities. Without `agent-session.structured.v1` the reply is
  `structured_agent_session_unsupported / clientCapabilityMissing`. The probe declares:
  - `agent-session.structured.v1`
  - `agent-session.turn-item.v1`
  - `agent-session.current-requests.v1`
  - `agent-session.queued-image-cards.v1`
- **Subscription ids are per connection** (`agentSession:<connectionId>:<sessionId>`). A second reader does
  not displace the window's stream.

## 2. Did we receive it?

### (a) Local chat: not over the unix socket

- `agentSession.subscribe` is refused as shown above.
- This Mac's runtime also listens on its pairing WebSocket (`ws://0.0.0.0:6768`). Reaching it means pairing
  this Mac with itself, which adds a device grant with full workspace access.
- I did not create that grant: it changes Orca's security state and was not asked for.
- The host-side code is the same one that served Winboat, so the same probe would work locally once paired.

### (b) Chat on the paired Winboat host: yes

`probe-remote.cjs` runs in Orca's bundled Node ("Orca Agents"). It uses Orca's own pairing and E2EE
modules from the app bundle, and hooks the response router so that every stream frame is reported.

Two chats were tested:

| Chat | Turns | Suggestion seen |
| --- | --- | --- |
| Haiku 5.5 | 3 | none |
| Sonnet 5.5 (Winboat default) | 1, 2 | none |
| Sonnet 5.5 | 3 | `"Which tool is Trello's …"`, under 2 s after the turn ended |
| Sonnet 5.5 | 4 | none |
| Sonnet 5.5 | 6 | `"Done, you can close …"`, under 2 s after the turn ended |
| Sonnet 5.5 | 7 | `"Now read the command …"`, 1.3 s after the turn ended |

Claude Code's own suppression rules explain the gaps. Its binary lists these reasons: `early_conversation`,
`cache_cold`, `unused_streak`, `last_response_error`, `not_user_started`, `unfocused`, `bg_unattached`,
`elicitation_active`.

**Frame shape** (one stream frame on the wire after E2EE; text redacted to its first words):

```json
{
  "id": "<request id>",
  "ok": true,
  "streaming": true,
  "result": {
    "type": "batch",
    "sessionId": "de26d6fb-b092-47ee-aa08-1160be63695a",
    "batch": {
      "cursor": { "epoch": "f05aa223-…", "sequence": 41 },
      "items": [],
      "removedItemIds": [],
      "submissions": []
    },
    "fence": 2,
    "hostNow": 1796996609105,
    "promptSuggestion": {
      "id": "28378548-54ba-4aac-8deb-e826cab361aa",
      "text": "Now read the command …[30 chars]"
    }
  },
  "_meta": { "runtimeId": "00e8d170-5502-4b7b-8800-ec6afb63bf01" }
}
```

- **When `promptSuggestion: null` arrives:**
  - on every turn start;
  - right after subscribing when there is none;
  - after the chat is closed.
- **The `id`:** for Claude it is the uuid of Claude Code's `prompt_suggestion` message; for Codex it is the
  `responseId` of the sample.
- **Text checks:** at most 1,000 characters, trimmed, never JSON. Codex's `NO_PREDICTION` is dropped.
- **Other frame types:**
  - `snapshot`: the first frame, 15–60 KB, with history, `commands`, `queuedMessages`, `activity`, and so on.
  - `batch`: items, `latestTurn`, `working`, `activity`, `contextUsage`.
  - `reset` and `end`.

## 3. Trigger or receive? Cost, model, passive mode, window not viewing

### Host-side mechanics

From the code:

- The host keeps the **latest suggestion per session** (`subscribers.promptSuggestions.bySession`).
  - A new subscriber that declares the capability gets it immediately on open.
  - Then the host re-evaluates **interest**: is any subscriber of that session `showsPromptSuggestions`?
  - When interest changes it calls `adapter.promptSuggestionInterestChanged(sessionId, wanted)`.
- **Claude.**
  - Orca launches Claude Code with the SDK option `promptSuggestions: true`. This is the
    `nativeChatPromptSuggestions` setting, which is **on unless turned off**.
  - Orca sends `set_prompt_suggestions_paused` to **pause** it when nobody is interested and to unpause it
    when someone is.
  - Claude Code generates the suggestion itself, with a forked request after the turn. The `cache_cold`
    suppression shows it reuses the conversation's prompt cache, so it runs on the chat's own model, mostly
    as cache reads plus a few dozen output tokens.
  - Orca keeps a suggestion only if it arrives while no turn is open.
- **Codex.**
  - On `turn/completed`, if a reader is attached, Orca calls `thread/sample` with:
    - a fixed prompt ("Write the message the user is most likely to send you next… at most 20 words");
    - `effort: 'low'`, on the thread's own model;
    - `generation_trigger: composer_prediction`.
  - With no reader, it only remembers `unreadTurnId`. **When a reader subscribes later, it samples then.**
  - So for Codex, subscribing *triggers* one model call per completed turn, once.

### What we observed (Claude, Winboat)

- **Turn with no reader**, then subscribe 15 s later: `promptSuggestion: null`, and nothing was generated in
  the next 12 s. So for Claude, subscribing does not trigger a late suggestion: it must be attached when the
  turn ends.
- **Turn with a reader, then disconnect and resubscribe:** the same suggestion `id` arrived in 0.1 s. The
  cache survives the reader leaving, until the next turn starts or the chat closes.
- **Subscribing to a closed chat** returns its history and `null`. It does not reopen the chat or start a
  process (`agent show` still lists no places).

### Answers

- **Trigger or receive?**
  - Claude: interest enables generation for turns that end while you are attached. Subscribing afterwards
    only receives what is cached.
  - Codex: subscribing triggers generation for the last unread turn.
- **Cost:** one extra model request per completed turn that ends with a reader attached.
  - Claude: the chat's model (Sonnet 5.5 here), forked on the warm cache.
  - Codex: the thread's model at low effort, on the conversation so far.
  - I did not verify this against billing. It is inferred from the code and Claude Code's suppression
    reasons.
- **Passive read-only mode: none exists.**
  - Without the capability the host never sends the suggestion.
  - With it you are a reader: Claude unpauses; Codex may sample.
  - The nearest thing is a short subscribe that closes right after the first `promptSuggestion` field. That
    reads the cache cheaply for Claude, but it still triggers a Codex sample.
- **When the window isn't viewing the chat:**
  - A suggestion exists only if *some* reader was attached when the turn ended. That can be the Orca window
    with that chat's view mounted, the phone app, or us.
  - The renderer only asks for suggestions from a mounted chat view, whose composer shows them only when the
    draft is empty and the chat is idle.
  - With no reader at turn end, there is none to read.

## 4. Cost of keeping the stream open; could it replace polling?

Measured on Winboat (`probe-remote.cjs` summaries):

| Stream | Idle | While a turn works | Opening snapshot |
| --- | --- | --- | --- |
| `agentSession.subscribe`, one chat | 0 frames (no keepalives seen over 60–240 s) | peak 9 frames/s, 25 frames per 10 s; a 13 s tool-using turn was 33 frames, 90 KB | 15–60 KB |
| `agentSession.subscribeStatus`, every chat on the host | 0 frames | about 3 `status` frames per turn, about 1 KB each | two snapshots, 63 KB + 27 KB, for 31 chats and 387 names |

- **Client CPU:** 50–100 ms in total for a 6–240 s probe run, including the E2EE handshake. That is
  negligible.
- **Host CPU:** I could not measure the Orca main process locally, since there is no local stream. Its added
  work is serializing and sealing about 1–5 KB frames at under 10 frames/s per watched chat while it works,
  and nothing while idle.
- **Live updates (idea 5): yes, but with `agentSession.subscribeStatus`, not per-chat `subscribe`.**
  - One stream per host gives a snapshot of every chat, then `status` events.
  - Each event carries `status`, `latestPrompt`, `conversationName`, `model`, `updatedAt`, and, from the
    code, `awaitingUser` and `failure`.
  - It has no suggestion interest and no model cost.
  - `agentSession.subscribeTurnCompletions` complements it.
  - It has the same transport problem: paired hosts only, never this Mac's own chats.
  - The plugin worker already gets `agent.status.changed` events from the plugin host. The Mac app is the one
    that lacks a push channel.

## 5. Stability

- **What is versioned.** Hosts advertise capabilities in `status.get`:
  - `agent-session.prompt-suggestions.v1`
  - `agent-session.text-append.v1`
  - `agent-session.live-text-viewer.v1`
  - `agent-session.subscribe-installs-host.v1`
  - `agent-session.turn-item.v1`

  The params schema is `.strict()`, so a client must send `capabilities.promptSuggestions` only to hosts that
  advertise `prompt-suggestions.v1`. Older hosts refuse the whole subscribe. The renderer has a per-host
  capability probe for exactly this. Frames are tolerant: the envelope schema strips unknown fields.
- **What is not a contract:**
  - The methods are internal. They are not in the CLI, not in `orca skills get orca-cli`, and not in the
    plugin API.
  - The paired transport (E2EE handshake, v2 framing latch, device credentials) is reachable only through
    Orca's bundled modules. A Swift reimplementation would be a large, fragile copy of an evolving crypto
    protocol.
  - The probe also leans on more internals:
    - a 13-positional-argument internal function;
    - a prototype patch on the response router;
    - `useInlineEnvironmentStoreForCli`;
    - file paths in `app.asar.unpacked`.

  Any of these can change in any Orca update; `ORCA_APP_VERSION` moves almost daily.
- **Judgement:**
  - The RPC and frame shape are moderately stable (capability-gated, versioned).
  - The way an outside process reaches them is unstable.
  - Expect breakage on updates without notice.

## 6. Privacy and safety

- **Local auth token:** the unix socket path stays as today. Read `orca-runtime.json`, check that the socket
  folder is private, never log the token. The spike scripts follow this.
- **Paired device token:** this is the real concern.
  - To stream from a paired host, the board must act as a paired device. That is either Orca's stored
    credential used through Orca's modules (what the spike does) or a new pairing.
  - That credential has **full workspace permission** on the host: it can send to chats, launch agents, run
    terminals.
  - Putting it inside a helper the board runs widens what a bug in Agent Board can do.
- **Self-pairing for local streams:** this would add a device grant on this Mac and expose the same
  power-level credential. Orca's pairing server also listens on `0.0.0.0:6768`.
- **Model cost and behaviour:** subscribing with suggestion interest is a write-like effect. It unpauses
  Claude Code's suggestions and can spend a Codex model call, so it must be opt-in and scoped.
- **Sending is a write.** `orca agent send` must happen only on an explicit click, with the exact text
  visible and editable.
  - Drop the suggestion when a `promptSuggestion: null` arrives, or when the chat's turn state changes,
    because it is stale after the next turn starts.
  - Never use `--now`.
  - Keep the `requestId` and use `--retry-request` on a lost reply.
- **Content exposure:** suggestion text comes from the conversation. Treat it like the last reply already
  shown on cards: in memory only, never logged or persisted.

## Recommendation

**Do not build the card reply with suggestions in 0.6.0.** The only working path for an outside app is to
run Orca's internal E2EE client inside a helper process with the paired device token. It works only for
paired hosts, never for this Mac's own chats, and it will break on Orca updates.

**What to do instead:**

1. **0.6.0 can ship a plain card reply.** It is a text box on cards that need the person, sent with
   `orca agent send <id> <text> [--environment <host>]`, which is official, with `--retry-request` on lost
   replies.
2. **Ask Orca upstream for a passive read** (stablyai/orca). Any of these would do:
   - `promptSuggestion` in `orca agent show/list --json`;
   - an `orca agent suggestion <id> [--environment]` command;
   - the field in the plugin host's `agents.list`.

   All read the host's cached `bySession` value and **do not declare interest**, so they cost nothing.
3. **For live updates, ask for one CLI stream** (for example `orca agent watch --json`, NDJSON over
   `agentSession.subscribeStatus`). Through `--environment` it would cover local and paired hosts with the
   official transport. This would replace polling in the Mac app.

**If the suggestion is wanted before Orca exposes it, limit the cost like this:**

- **Scope:**
  - Only paired hosts.
  - Only while the board window is visible.
  - Only chats whose card is "needs you" or idle.
  - Only hosts that advertise `agent-session.prompt-suggestions.v1`.
- **Claude:**
  - To get a suggestion at all you must be attached when the turn ends. That means subscribing while the
    chat is *running* and closing the stream after the first non-null `promptSuggestion` or after about
    10 s idle.
  - This costs one forked, cache-warm request per watched turn, which the Orca window already pays when it
    shows the chat.
- **Codex:** subscribe only on demand, when the person opens the reply box. That costs one low-effort
  sample per turn, deduplicated by Orca.
- **Kill switch:** a setting, off by default.
