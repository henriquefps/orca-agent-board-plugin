# OrcaLink: a native client of Orca's pairing protocol

Phase 1: the `OrcaLink` library and the `agentboard-link` probe. Phase 2 (Orca Agents 0.8.0): the board reads
every paired machine through it, with the CLI as fallback per machine ([below](#phase-2-the-board-on-orcalink-080)).
Phase 3 (0.9.0): Orca's suggested replies on the cards, read per chat over the same connections
([below](#phase-3-suggested-replies-090)). Phase 4 (0.9.1): workspace, repo and terminal-agent changes pushed too,
suggestions always on, a fixed poll ([below](#phase-4-push-for-workspaces-091)).

OrcaLink speaks the wire protocol that Orca's phone app and paired desktops use: a WebSocket with its own
end-to-end encryption, carrying JSON-RPC-like requests, replies and streams. It was written from Orca 1.4.305's
own clients (`out/shared/remote-runtime/**` and the mobile web bundle), which were read but are never loaded
or run. It does not depend on Orca's JavaScript, its file layout or its version: it depends only on the
protocol, and every optional part of the protocol is gated on a capability the host advertises.

## Layout

| Path | What |
| --- | --- |
| `Sources/OrcaLink/PairingCode.swift` | `orca://pair?code=…` parsing (`PairingOffer`), redaction helpers (`Redact`) |
| `Sources/OrcaLink/Crypto.swift` | Primitives: CryptoKit (X25519 keys, SHA-256, HKDF, AES-256-GCM) and libsodium (`box.beforenm`, `secretbox`) |
| `Sources/OrcaLink/E2EE.swift` | E2EE v2: hello, ready validation, transcript, key schedule, frame codec, auth |
| `Sources/OrcaLink/CompressedFrame.swift` | Gzip-compressed frames (`transport.compressed-frames.v1`) |
| `Sources/OrcaLink/RPC.swift` | Envelope parsing, request serialization, the id router for replies and streams |
| `Sources/OrcaLink/Connection.swift` | `OrcaLinkConnection` over a `SocketTransport`, staged replies |
| `Sources/OrcaLink/Transport+Network.swift` | The macOS transport: Network.framework WebSocket |
| `Sources/OrcaLink/Transport+NIO.swift` | The Linux transport: SwiftNIO WebSocket ([Linux](#linux)) |
| `Sources/OrcaLink/Credentials.swift` | `HostCredential`, `CredentialStore` (Keychain) |
| `Sources/OrcaLink/CredentialStore+SecretService.swift` | `CredentialStore` on Linux (Secret Service) |
| `Sources/CSodium`, `Sources/CZlib`, `Sources/CLibSecret` | Linux only: the system libsodium, zlib and libsecret through pkg-config |
| `Sources/OrcaLink/Pairing.swift` | Pairing flow and stored-host connect |
| `Sources/OrcaLink/Capabilities.swift` | Capability names, client capability list, typed read helpers |
| `Sources/OrcaLink/WorkspaceAddress.swift` | Port of the CLI's `address`/`parent` annotation of `worktree ps` rows |
| `Sources/OrcaLinkProbe/` | `agentboard-link`, the probe CLI (parity, floating, stream and raw commands) |
| `Sources/AgentBoardLink/Policy.swift` | Phase 2. Pure rules: backoff, the per-host connection state machine, source selection |
| `Sources/AgentBoardCore/Cadence.swift` | The debounce window, `PollPolicy` and the refresh queue (shared with the Linux app) |
| `Sources/AgentBoardCore/ReadCycle.swift` | The board's read cycle (`BoardRead.fetch`): the host list, each host over OrcaLink or the CLI, the floating workspace; `BoardLinkReads`, which `BoardLinkAdapter` implements over `LinkReading` |
| `Sources/AgentBoardLink/HostLink.swift` | Phase 2. One long-lived connection per host (actor): dial, reconnect, `subscribeStatus`, reads; `SessionList`. Phase 4: `runtime.clientEvents.subscribe`, `ClientEvent` |
| `Sources/AgentBoardLink/LinkManager.swift` | Phase 2. One `HostLink` per machine in `orca environment list`; pair and unpair; `LinkReading` for the board |
| `Sources/AgentBoardLink/LinkRead.swift` | Phase 2. `worktree.ps` + `repo.list` annotated like the CLI, floating chats via `agent.show`, `LinkTarget` |
| `Sources/AgentBoardLink/PairingRunner.swift` | Phase 2. `orca pair` / `pair revoke` / `pair devices` locally, by `--environment`, or over SSH |
| `Sources/AgentBoardLink/SuggestionReader.swift` | Phase 3. One `agentSession.subscribe` per watched chat on the host's `HostLink`, frame parsing (`SuggestionFrame`), redaction for fixtures |
| `Sources/AgentBoardCore/Suggestions.swift` | Phase 3. Pure rules: which chats to watch, the suggestion book (freshness), ghost text and outdated replies |
| `Sources/AgentBoardLink/SnapshotDiff.swift` | Phase 2. Field-by-field snapshot comparison with redacted examples (probe parity, app parity guard) |
| `Tests/OrcaLinkTests/` | 37 tests: spec vectors, cross-language vectors, a simulated host, router, staged replies, Keychain |
| `Tests/AgentBoardLinkTests/` | Phase 2: state machine and backoff, debounce, a real `HostLink` against a dead endpoint, pairing routes, status frames, snapshot equivalence on recorded fixtures |
| `scripts/build-link-probe.sh` | Builds the probe and signs it with a stable identity (see Credentials) |

### Why libsodium

Orca's E2EE starts from NaCl's `box.before` (X25519 followed by HSalsa20) and, unless both sides negotiate
AES-256-GCM, seals frames with NaCl `secretbox` (XSalsa20-Poly1305). CryptoKit has X25519 and AES-GCM but no
Salsa20 family, and hand-rolling HSalsa20/XSalsa20/Poly1305 is the kind of crypto code a project should not
own. The dependency is [swift-sodium](https://github.com/jedisct1/swift-sodium) 0.9.1 (pinned with `exact:`),
by libsodium's author. OrcaLink uses only its `Clibsodium` product, the C library shipped as a prebuilt
xcframework, and calls three functions: `crypto_box_beforenm`, `crypto_secretbox_easy` and
`crypto_secretbox_open_easy`. libsodium's output is byte-identical to the tweetnacl the hosts use. Everything
else (keys, hashing, HKDF, AES-GCM, randomness) is CryptoKit or Security.

## The protocol as implemented

### 1. Pairing code

`orca pair [--address <host>] --json` on the host prints `pairingUrl`, `orca://pair?code=<base64url>`. The
payload is JSON (pairing offer v2):

```json
{ "v": 2, "endpoint": "ws://<host>:6768", "deviceToken": "<secret>", "publicKeyB64": "<32-byte Curve25519 key>",
  "pairedDeviceId": "<uuid>", "scope": "runtime" }
```

The parser accepts the deep link (query `code` or fragment) or the bare code, base64url with or without
padding, and ignores unknown fields (Orca's schema strips them too). It refuses `v` ≠ 2, `scope: "mobile"`
(phone-only links), a key that is not 32 bytes, and endpoints that are not `ws://` or `wss://`.

`orca pair` runs against the Orca already running on that machine ("Nothing restarts and existing clients stay
connected"). An unused offer is reused until `--rotate`. Paired clients cannot create offers, but anything with a
terminal on the host can, so pairing needs a shell on each host and no click in Orca's UI.

### 2. Pairing flow (`Pairing.pair`)

1. Connect with the offer's token (steps 3–5 below) and read `status.get`.
2. If the host advertises `pairing.ticket-exchange.v1`, call `pairing.exchangeTicket {deviceToken}` with 24
   random bytes as lowercase hex (the host requires 48–128 hex characters). The link's token stops working the
   first time the new one signs in, so the link printed on the host is useless afterwards.
3. Save the credential to the Keychain, then sign in once with the new token to retire the link.

A host without the capability keeps the link's own token, which still works.

### 3. Transport

One WebSocket per host, opened with Network.framework (`NWProtocolWebSocket`, automatic pong replies, 8 MiB
message limit). Network.framework is not subject to App Transport Security, so `ws://` to a LAN or Tailscale
address works from the app without ATS exceptions. Text messages carry base64 (standard, padded) of a sealed
frame. Binary messages carry sealed frame bytes. The client sends WebSocket pings every 20 s and closes the
socket when nothing (no pong and no frame) has arrived for 50 s.

### 4. E2EE v2 handshake

Client → host, plain text:

```json
{ "type": "e2ee_hello", "v": 2, "clientPublicKeyB64": "<fresh X25519 key>", "clientNonceB64": "<32 random bytes>",
  "capabilities": { "framing": [2], "payloadKinds": ["text", "binary"], "ciphers": ["aes-256-gcm", "xsalsa20-poly1305"] },
  "context": { "protocol": "orca-mobile-e2ee", "initiator": "mobile", "responder": "desktop", "transport": "direct" } }
```

`ciphers` is sent only when the host advertised `pairing.e2ee-v2-aes256gcm.v1` on the last connection (a hint
stored with the credential). Without the field both sides use XSalsa20-Poly1305.

Host → client, plain text: `e2ee_ready` with exactly `type, v, desktopPublicKeyB64, clientNonceB64,
desktopNonceB64, selection {framing, payloadKinds[, cipher]}, context`. The client checks it the way Orca's
client does: exact keys, `v: 2`, the echoed client nonce, a selection matching what was offered, an identical
context, canonical base64, and **`desktopPublicKeyB64` equal to the key pinned at pairing**. Any other key ends
the connection.

Keys:

- `shared = crypto_box_beforenm(hostKey, clientSecret)` (HSalsa20 of the X25519 point);
- `transcript` = length-prefixed `(name, value)` fields (u32 big-endian lengths) covering every hello and ready
  field, in Orca's order (`E2EEHandshakeRecord.transcript()`), starting with the domain
  `orca-mobile-e2ee/v2/transcript`;
- `salt = SHA-256("orca-mobile-e2ee/v2/salt\0" ‖ clientNonce ‖ hostNonce)`;
- `okm = HKDF-SHA256(shared, salt, "orca-mobile-e2ee/v2/session\0" ‖ SHA-256(transcript), 96)`;
- client→host key `okm[0..32]`, host→client key `okm[32..64]`, session id `okm[64..96]`.

Auth, the first sealed frame:

```json
{ "type": "e2ee_auth", "v": 2, "transcriptHashB64": "<SHA-256(transcript)>", "deviceToken": "<secret>",
  "clientCapabilities": ["…"] }
```

The host answers exactly `{type: "e2ee_authenticated", v: 2, transcriptHashB64}` echoing the same hash, or an
error with a `code` (`unauthorized` means a revoked or unknown token).

### 5. Frames

Every frame has a 42-byte header: `sessionId(32) ‖ direction(1: 0 client→host, 1 host→client) ‖ kind(1: 0
text, 1 binary) ‖ counter(u64 BE)`. Each direction has one counter, starting at 0 and shared by text and binary
frames. A frame that does not open at the expected counter ends the connection.

- XSalsa20-Poly1305: `nonce(24) ‖ secretbox(header ‖ payload)`, nonce = `sessionId[0..12] ‖ 2 ‖ direction ‖
  kind ‖ 0 ‖ counter`.
- AES-256-GCM: `iv(12) ‖ tag(16) ‖ ciphertext`, iv = `sessionId[0] ‖ sessionId[1] ‖ 2 ‖ (direction<<1 | kind) ‖
  counter`, header as AAD.

Compressed frames (client capability `transport.compressed-frames.v1`): the host may send a text reply as a
*binary* frame whose plaintext is `0x7a ‖ kind (1 text, 2 binary) ‖ inflated length (u32 LE) ‖ gzip member`.
OrcaLink inflates it with the Compression framework and checks the length and CRC-32. Other binary frames
(terminal and screencast channels, which OrcaLink never opens) are ignored.

### 6. RPC

Request (sealed text): `{"id": "<uuid>", "deviceToken": "<secret>", "method": "…", "params": …}`. `params` is
left out when there are none. Replies:

- `{id, ok: true, result, _meta: {runtimeId}}` or `{id, ok: false, error: {code, message, data?}}`;
- streams: `{id, ok: true, streaming: true, result}` for every event of a subscription, all with the request's
  id; a `result.type == "end"` frame or an error ends the stream;
- keepalives: `{"_keepalive": true}` (long requests);
- large replies (client capability `rpc.staged-reply.v1`): `error.code == "reply_staged"` with `data {replyId,
  length}`, read back with `rpc.readStagedReply {replyId, offset}` until `length`. Lengths and offsets count
  **UTF-16 code units** (JavaScript string length), not bytes or Swift characters.

Unknown envelope fields are ignored. Replies whose id is unknown are counted and dropped. `RPCRouter`
demultiplexes all of this by id on the connection's serial queue. A subscription ends when the client cancels
it (for `agentSession.subscribe`, also send `agentSession.unsubscribe {sessionId}`) or when the socket closes:
the host scopes subscriptions to the connection.

## Methods and capabilities

| Method | Params | Used for |
| --- | --- | --- |
| `status.get` | – | On every connect: `runtimeId`, `capabilities` (≈480 strings), `deviceScope`, `appVersion` (displayed, never compared) |
| `pairing.exchangeTicket` | `{deviceToken}` | Once, at pairing, if `pairing.ticket-exchange.v1` |
| `worktree.ps` | `{limit}` | Workspaces and their agents: what `orca worktree ps` prints before annotation |
| `repo.list` | – | Repositories (projects, Git remote identity) |
| `worktree.lineageList` | – | This machine's `installationId`, for parents stored on another host |
| `agentSession.subscribeStatus` | `{}` | Live status of every chat on the host |
| `runtime.clientEvents.subscribe` | `{}` | Phase 4: the host's sidebar events (worktrees, repos, terminal agent rows, metadata, PR links) |
| `agentSession.subscribe` | `{sessionId, capabilities?: {promptSuggestions: 1}}` | One chat's stream, with the suggestion |
| `agentSession.unsubscribe` | `{sessionId}` | Drop the reader at once |
| `agent.show` | `{id}` | One chat's card data, as `orca agent show` prints it (the board's floating-workspace chats) |
| `rpc.readStagedReply` | `{replyId, offset}` | Parts of a large reply |
| `bots.list` | – | 0.10.0: each bot's `id, name, folderWorkspaceId, avatar` (`mascot:<id>`, `upload:<version>`, an emoji or null) and `chatSessionId` (its Home Chat), with `botsEnabled` |
| `bots.avatar.read` | `{botId}` | 0.10.0: an uploaded picture, `{png: <base64> \| null}`, read once per `upload:` version |
| `agentSession.rename` | `{sessionId, name}` | 0.10.0, the one write: renames a chat (`name` 1–4096 characters; answer `{name, applied}`), offered when the host advertises `agent-session.rename.phone.v1` |

Host capabilities checked: none for `runtime.clientEvents.subscribe` (Orca advertises none for it; a host without
it answers `method_not_found`, and its own clients treat that the same way), `agent-session.prompt-suggestions.v1` (the subscribe params are strict, so
`capabilities.promptSuggestions` is sent only when advertised), `pairing.ticket-exchange.v1`,
`pairing.e2ee-v2-aes256gcm.v1`, `pairing.e2ee-v2-token-capabilities.v1`.

Client capabilities declared at auth (`ClientCapabilities.reader`). Each one only shapes what the host sends:
`agent-session.structured.v1`, `agent-session.structured.claude.v1`, `agent-session.turn-item.v1`,
`bots.item-waiting.v1`, `items.wait-ended.v1`, `rpc.staged-reply.v1`, `transport.compressed-frames.v1`.

Stream shapes observed on Orca 1.4.305:

- `agentSession.subscribeStatus`: a naming `snapshot` (`conversationNames`, `namingActiveSessionIds` and an
  **empty** `sessions`), a `removed {sessionIds}`, a `snapshot` with `sessions` (the full list), then one
  `status {session}` per change and `removed` when a chat closes. A naming snapshot comes again whenever a chat is
  created or renamed: its `sessions` must never replace the list (phase 2's parity guard caught exactly that). A session
  carries `sessionId, workspaceId, agent, status (working|idle|…), statusStartedAt, turnOutcome, conversationName,
  latestPrompt, lastAssistantMessage, model, effort, permissionMode, runtimePermission, forkedFrom, updatedAt`.
  `forkedFrom` is `{sessionId[, plainName]}` on a forked chat (also in the naming snapshot's `conversationNames`);
  0.10.0 keeps it per session (`SessionList.forks`) for the cards' fork line.
- `agentSession.subscribe`: a `snapshot` (`page, activity, commands, queuedMessages, backgroundTasks, …`), then
  `batch` frames with `working`, `latestTurn` and `batch {items, …}`. The suggestion arrives as a `batch` with
  `promptSuggestion: {id, text}`; `promptSuggestion: null` clears it (on subscribe when there is none, and at
  every turn start).

## Version skew

Desktops already talk to hosts on other releases, and OrcaLink follows the same rules:

- **No version checks, no allow-lists.** `appVersion` is never compared. Features depend on capabilities.
- **Optional protocol parts are retried without them**, as Orca's clients do: an AES-GCM offer refused with close
  code 4001 is redialed without `ciphers`; `bad_auth` on token auth with capabilities is redialed without
  `clientCapabilities`.
- **Tolerant reads:** unknown fields in pairing offers, envelopes and results are ignored; `LinkJSON` returns
  neutral values for missing fields; the board's existing tolerant mapping (`snapshotFromCli`) is reused as is.
- **Strict where security needs it:** the hello/ready pair and the auth reply are checked exactly, like Orca's
  client. A future handshake change would bump `v` and fail loudly rather than silently.
- **Not implemented:** the legacy (pre-v2) E2EE framing, the relay transport (phones only) and device-key
  credentials (`pairing.device-key.v1`, Ed25519 signatures over the transcript; the token credential is what
  desktops use). A host that only speaks legacy framing gets a clear error.

## Credentials

- One Keychain generic-password item per host: service `dev.hfps.agent-board.link`, account = the name given at
  pairing (the app uses `board:local` and `board:<environment id>`; the probe used plain names), data = JSON `{name, endpoint, hostPublicKeyB64, deviceToken, pairedDeviceId, runtimeId, pairedAt,
  aes256Gcm}`, accessibility `AfterFirstUnlockThisDeviceOnly` (never synced).
- The token is in memory only while connected. It is never written to files, defaults, logs or test fixtures.
  `description`s redact it, the probe scrubs every loaded token from all output, and `pair` reads the link from
  stdin so it never appears on a command line (`orca pair --json | agentboard-link pair --name <host>`).
- **Signing matters.** The login keychain checks two things before it hands an item to an app: the item's access
  list (the creating app's designated requirement) and its **partition list**. For an app with a Team ID the
  partition is `teamid:<team>`; for an app without one (ad-hoc, or a self-signed identity such as 0.8.0's "Agent
  Board Local Signing") it is `cdhash:<that build's code hash>`, so every new build asks "wants to access key"
  even with an unchanged designated requirement (0.9.0 found this: each item listed the code hashes of six earlier
  builds). Since 0.9.0 `build-app.sh` signs with a Developer ID Application identity when there is one, falling back
  to the local identity, then ad-hoc, with a warning. A team-signed build re-creates each item once after its first
  read (`KeychainRepin`: delete and add with the same data, recorded per item and team in the app's defaults), so
  the item moves to the team partition without re-pairing; after that, updates read it silently.
  `scripts/build-link-probe.sh` signs the probe with the first Apple Development or Developer ID identity
  (override with `LINK_SIGN_IDENTITY`).
- Revoking: `orca pair devices` on the host lists the device, and `orca pair revoke <deviceId>` removes it.
  `agentboard-link forget <host>` deletes the local item only.

## What phase 1 measured (Orca 1.4.305, three hosts)

| | This Mac (self-paired, `ws://127.0.0.1:6768`) | CachyOS | Winboat |
| --- | --- | --- | --- |
| `pair` | 96 ms, ticket exchanged | 119 ms, ticket exchanged | 97 ms, ticket exchanged |
| `status` (dial + handshake + auth + `status.get`) | 19–26 ms, AES-256-GCM | 24–38 ms, AES-256-GCM | 31–33 ms, AES-256-GCM |
| `snapshot` read (`worktree.ps` + `repo.list`) | 22–27 ms | 20 ms | 16 ms |
| `watch` | snapshot of 70 chats, live `status` events | snapshot of 58 chats, live events | live events |
| `suggestion` (own throwaway Sonnet chat) | turn 3: 1.09 s after the turn ended | turn 3: 1.40 s after the turn ended | not tested |

The parity check (`agentboard-link parity local cachy winboat`) builds the board's `BoardSnapshot` from the
CLI (`repo list` + `worktree ps` per environment, as `BoardRead.fetch` does) and from OrcaLink at the same
moment, then compares 32 fields: workspace env, selector, environment id, project, repo, name, branch, path,
kanban, unread, pinned, main, PR links, parent, parent-missing, bot, work bot, `lastAt`, agent count, and per
agent kind, agent, state, outcome, interrupted, title, prompt, last message, subagents, `updatedAt`, unread,
terminal and pane. **Result: 121 workspaces and 100 agents, no differences in any field.** The CLI read took
482–710 ms, OrcaLink 22–144 ms. Two things make the snapshots identical: the address/parent annotation is ported
(`WorkspaceAddress`), and the host is matched to its Orca environment by `runtimeId`.

As with the spike, Claude Code only suggests from the third turn of a conversation (`early_conversation`
suppression), and only for turns that end while a reader with `promptSuggestions` is attached.

## Known risks

- **The protocol is internal.** It is versioned and capability-gated, but not documented. A breaking change
  would show up as a refused hello (4001), a refused auth or an unknown frame, so phase 2 must fall back to the
  CLI on any connect error and show it.
- **A paired device has full workspace access** on its host. OrcaLink only reads, but the token could do
  anything the phone or a paired desktop can. That is why it lives in the Keychain only, is redacted
  everywhere, and the board should offer "unpair" (revoke).
- **Self-pairing this Mac.** The local Orca already listened on all interfaces (`*:6768`); pairing did not
  change that. The board's local device uses `127.0.0.1`.
- **Keychain prompts** if the app is built without the local identity (ad-hoc fallback; see Credentials).
- **First launch after an install:** the first Keychain reads of a freshly installed build took 4–18 s (in
  `securityd`, while macOS checks the new binary); later launches read in about 5 ms. The CLI reads each machine
  until its link is up, so the board shows no gap.
- **Suggestion cost:** declaring `promptSuggestions` makes the board a reader. For Claude it unpauses
  suggestions while attached: one forked, cache-warm request per turn that ends with the board subscribed. For
  Codex, subscribing triggers one low-effort `thread/sample` per completed turn.
- **Large hosts:** `worktree.ps` of this Mac is about 0.5 MB on the wire (gzip-compressed). Staged replies cover
  replies above 4 MiB.
- **Not covered:** relay-only hosts (no direct route) and legacy-framing hosts; both stay on the CLI.

## Phase 2: the board on OrcaLink (0.8.0)

### What each read uses now

| Board read | Before (CLI) | 0.8.0 |
| --- | --- | --- |
| Machines | `orca environment list` every cycle | The same command, reused for up to 60 s while OrcaLink serves reads; each environment becomes a `LinkTarget` (key = environment id, expected `runtimeId`, pairing address) |
| Repositories | `orca repo list --environment X`, cached 60 s | `repo.list`, every read |
| Workspaces and agents | `orca worktree ps --limit 10000 --environment X` | `worktree.ps {limit: 10000}` + `WorkspaceAddress.annotate`, with this Mac's `installationId` (`worktree.lineageList`) for parents in another store |
| Changes | Polling at the refresh interval | `agentSession.subscribeStatus` per machine: a change refetches that machine (400 ms quiet, 1.5 s at most), plus a safety poll every 60 s or the refresh interval when shorter (0.9.1: also `runtime.clientEvents.subscribe`, a fixed 60 s safety poll and 15 s for CLI machines; see phase 4) |
| Floating workspace | sqlite read of the session store + `orca agent show` per chat | Chats whose `workspaceId` is `global-floating-terminal` in this Mac's status stream, then `agent.show` per chat (verified: the same ids as the store) |
| Writes, opening, Runs view | CLI and the local reveal socket | Unchanged (OrcaLink stays read-only) |

Both paths feed the same `CliHostData` into the same `snapshotFromCli`, so every view, filter, count and test is
the CLI path's. The recorded fixtures in `Tests/AgentBoardLinkTests/Fixtures/recorded-hosts.json` (two real hosts,
anonymized) prove the two answers build an identical `BoardSnapshot`.

### Connections

- **One `HostLink` actor per machine**, owned by `LinkManager`. A credential in the Keychain (account
  `board:<key>`) means it dials; the host must answer with the `runtimeId` that `orca environment list` gives for
  that environment, or the link is refused.
- **State machine** (`LinkMachine`): unpaired → connecting → connected; a failed dial or a dropped socket waits
  with exponential backoff (1 s doubling to 60 s, ±20 % jitter) and dials again; a refusal (revoked device,
  another host key, another runtime) retries every 5 minutes; Unpair returns it to unpaired. Late events from an
  old socket are ignored (a generation counter).
- **Source per machine** (`readSource`): connected → OrcaLink; anything else → the CLI, in the same cycle. A link
  read that fails is retried through the CLI at once. A host answering `method_not_found` for a read stays on
  the CLI until it reconnects. A host without `subscribeStatus` keeps OrcaLink reads and relies on the poll.
- **Health strip:** OrcaLink read → online, tooltip "via OrcaLink"; paired, link down, CLI fine → degraded,
  "reconnecting", tooltip "via CLI" and the reason; link down and the CLI failing too → offline.
- **Per-chat readers (0.9.0):** `HostLink.handle` gives the live connection and a generation. The suggestion reader
  opens `agentSession.subscribe` on that handle; a reconnect ends those streams, and the board's next cycle opens
  them again on the new connection, without changing the manager.

### Pairing from the app

- **This Mac:** `orca pair --address 127.0.0.1 --json`, stdout kept in memory and handed to `Pairing.pair`.
- **A paired server:** `orca pair --environment <name>` is tried first, but servers refuse pairing commands from
  paired clients (`forbidden`: "Run this command in a shell on the server … An SSH shell works";
  `pairing.createOffer` needs `pairing-admin`). The app then runs the same command over
  `ssh -o BatchMode=yes <login>`: `orca` from the PATH on Windows (cmd), and on other systems the first of Orca's
  Linux CLI shim, `/usr/local/bin/orca` or the CLI inside Orca.app (never a bare `orca`, which on Linux can be
  the screen reader). The SSH login is a per-server setting (default: this Mac's user at the server's endpoint
  host). `--address` is the host the board already reaches the server at.
- **Unpair:** `orca pair revoke <device id>` the same way, then the Keychain item is deleted.
- The access link and the CLI's output never touch disk or logs; error texts are scrubbed of links and long
  tokens before they are shown.

### What phase 2 measured (Orca 1.4.305, the same three hosts, 2026-12-11)

- **Pairing from Settings:** this Mac (local CLI), CachyOS (over SSH as the Mac's user) and Winboat (over SSH as
  its own user), each with the ticket exchange. The probe's three devices were then revoked on each host and its
  Keychain items deleted.
- **Connect:** 4–33 ms (dial, E2EE, auth, `status.get`), Keychain read about 5 ms (see the first-launch note in
  Known risks).
- **Pushed change to the board:** median 469 ms, 90th percentile 694 ms, worst 955 ms over 102 events (400 ms of
  it is the debounce). A reply sent to a throwaway chat showed on its card 0.5–0.7 s after `orca agent send`
  returned.
- **Parity guard** (`AGENTBOARD_PARITY=1`, the CLI snapshot built beside every OrcaLink cycle): 121 workspaces and
  105–108 agents across three hosts, with chats working, created and answering: 103 of 103 cycles clean over
  9 minutes. Before that it found one real bug (the naming snapshot above), fixed and covered by a test.
- **Fallback:** `AGENTBOARD_LINK_OUTAGE=CachyOS:35:25` dropped CachyOS's link and pointed it at a dead endpoint for
  25 s: the board read CachyOS through the CLI from the next cycle (no cards left), the strip showed it degraded
  ("reconnecting", via CLI), the link retried after 1.2, 2.2, 3.6, 6.8 and 18 s, and switched back to OrcaLink
  on the first retry after the outage.

### Still on the CLI, and why

- `orca environment list`: which machines are paired with this Mac's Orca is local Orca configuration, not
  something a host serves.
- Writes and opening: `agent send`, `agent wait`, `worktree rm`, `worktree set --read`, `worktree activate` and the
  local `terminal.reveal` socket. OrcaLink stays read-only by design, except renaming a chat (0.10.0) and selecting
  a paired server's chat tab with `session.tabs.activate` (0.10.4, see the README's "Opening an agent").
- The Runs view (`orchestration run-list`, `worker-list`, `task-list`, `gate-list`, `inbox`, `dispatch-show`, read
  only while it shows, every 30 s). Each command has a matching RPC (`orchestration.runList`, `workerList`,
  `taskList`, `gateList`, `inbox`, `dispatchShow`, permission `workspace` like `worktree.ps`), but their answers
  have not been checked field by field against the CLI's `--full` output, and some CLI handlers add their own
  shaping. Until a parity check like the agents' one proves them equal, the Runs view stays on the CLI. Moving it
  later needs no change to the connection layer.
- `gh` and `ssh` for pull requests and the uncommitted check: not Orca data.

## Phase 3: suggested replies (0.9.0)

The board shows the suggestion Orca's chat composer offers (ghost text, Tab accepts), read the way Orca's own
window reads it: `agentSession.subscribe {sessionId, capabilities: {promptSuggestions: 1}}` on a paired
connection that declared `agent-session.structured.v1`. `capabilities.promptSuggestions` is sent only to hosts
that advertise `agent-session.prompt-suggestions.v1` (the params are strict). Never gated on Orca versions.

### What the host does

- A suggestion is generated only for a turn that **ends while a reader with `promptSuggestions` is attached**. For
  Claude, Orca unpauses Claude Code's own suggestion (one forked, cache-warm request on the chat's model) and
  Claude skips turns 1–2 and some others (`early_conversation`, `cache_cold`, …). For Codex, a reader makes Orca
  run one low-effort `thread/sample` per completed turn.
- The host keeps the last suggestion per chat: a later reader gets it at once, until the next turn starts.
- Frames: the first is a `snapshot`; then `batch` frames. `promptSuggestion: {id, text}` sets it;
  `promptSuggestion: null` clears it (on subscribe when there is none, and at every turn start).

### What the board does

| Rule | Where |
| --- | --- |
| ~~Setting **Suggested replies**, off by default~~ Always on since 0.9.1 | – |
| ~~Watch only while the board window is visible or the quick switcher is open~~ Removed in 0.9.1: watched whether or not the window shows | – |
| Only `kind: chat` with an Orca session id, on hosts connected over OrcaLink that advertise the capability | `suggestionWorth`, `LinkStatus.suggestionsReady` |
| Working chats (attached when the turn ends); chats that need the person or are done and unread, within 10 minutes of their last activity (to pick up the cached one) | `suggestionWorth` |
| Only chats the host picker and filters show (not the search text) | `BoardStore.syncSuggestions` |
| At most 12 (`SUGGESTION_SUBSCRIPTION_CAP`), chats with an open reply field first, then newest activity | `suggestionTargets` |
| One stream per session; a chat that leaves the set gets `agentSession.unsubscribe`; a refused or empty stream is not retried for 30 s | `SuggestionReader` |
| Drop on `null`, on a frame with `working: true`, on a board read (begun after the suggestion came) showing the chat working, and when the stream ends | `SuggestionBook` |
| A reply field seeded with a suggestion that went stale is **Outdated** and cannot send it unedited | `ReplyDraft.outdated` |
| Sending is `orca agent send` (no `--now`) + `agent wait`, as 0.6.0 | `ReplyDraft.request` |

Suggestion text lives in memory only. Logs keep two words and the length (`redactedSuggestion`); recorded
fixtures keep the frames' shape with every text replaced by its length (`SuggestionFrame.redacted`).

### Cost

One small model request per turn that ends while the board watches the chat, on that chat's model: for Claude a
cache-warm fork that the Orca window pays anyway when it shows the chat; for Codex a low-effort sample. Bounded by
the rules above: at most 12 chats at a time, only working ones and those that just finished. Since 0.9.1 this runs
whether or not the board window shows (the user's choice: a suggestion ready when they look, for a bounded cost).

### What phase 3 measured

Orca 1.4.305, 2026-12-11, throwaway Sonnet chats (turns 3 and 4) on this Mac and CachyOS; the board limited to
their workspaces with `AGENTBOARD_ONLY`.

| | This Mac | CachyOS |
| --- | --- | --- |
| Turn end to suggestion on the board (the stream's `working: false` to `promptSuggestion`) | 1.17 s, 1.13 s | 1.49 s, 1.34 s |
| Resubscribe after the board was hidden | – | cached suggestion in the first frames |

- Frames per chat (from `AGENTBOARD_SUGGESTION_RECORD`): one `snapshot`, then `batch` frames; `working` is a
  top-level field of the frames that carry `latestTurn`; `promptSuggestion` comes in its own `batch`, `null` right
  after subscribing and at each turn start. 32 frames for a subscribe plus two short turns.
- Tab, send, stale and the cap were checked in the app (see the 0.9.0 changelog); turning the setting off and
  hiding the window both took the open streams from 12 to 0 (logged 3 s later).

## Phase 4: push for workspaces (0.9.1)

### What Orca's own clients listen to

Read from Orca 1.4.305's mobile web bundle (`out/mobile-web/assets/*.js.br`, decompressed with `brotli -dc`) and
the desktop's remote-runtime client inside `app.asar` (read as text, never loaded):

- Both open **`runtime.clientEvents.subscribe`** (params: none, or `{browserHostRequests?}`; `permission:
  workspace`, the same as `worktree.ps`). The host answers `{type: "ready", subscriptionId, snapshot}`, then one
  `{type, …}` frame per event, and `{type: "end"}` when the subscription is cleaned up (socket closed, or
  `runtime.clientEvents.unsubscribe {subscriptionId}`).
- The phone client's `worktree.ps` query refetches on exactly these types: `worktreesChanged`, `reposChanged`,
  `worktreeRowsChanged`, `agentListChanged`, `pullRequestChanged`, `worktreeTerminalSleepState`,
  `workspaceMetadataSet`. The desktop maps `worktreeRowsChanged` and `agentListChanged` to its agent rows and
  `worktreesChanged`/`reposChanged` to its worktree catalog. The board refetches on the same seven
  (`ClientEvent.refetchTypes`).
- Where the host emits them: `worktreesChanged {repoId[, sortOrderOnly, sortOrders]}` on create, remove, rename,
  folder moves and every `worktree.set` (unread, read, kanban status, display name, linked PR, comment);
  `reposChanged` on repo add/remove; `worktreeRowsChanged` from a coalescer (500 ms, 2 s at most) whenever a
  worktree's agent rows change, which is how terminal agents (hook-reported) start, change and stop;
  `agentListChanged` when the agent list publication changes; `pullRequestChanged {repoId, worktreeId, branch}`;
  `workspaceMetadataSet`; `worktreeTerminalSleepState` for sleeping or woken terminals.
- Other types on the same stream are ignored by the board: `gitStatusChanged`, `terminalSideEffects`,
  `activityMarksChanged`, `notificationAttentionAcknowledged`, `workspaceCleanupRunFinished`, `botsChanged`,
  `settingsChanged` and more.
- No capability names the stream. The board subscribes on every connection; `method_not_found`,
  `invalid_params` or `forbidden` mark it absent for that connection (chat push stays, the rest waits for the safety
  poll); any other end on a live socket reconnects, as for `subscribeStatus`.

Other streams in the clients (`session.tabs.subscribe`, `terminal.subscribe`, `nativeChat.subscribe`,
`accounts.subscribe`, `orchestration.workerDockSubscribe`, …) carry tab, terminal and account detail the board
does not show.

### What the board does

| Rule | Where |
| --- | --- |
| One `runtime.clientEvents.subscribe` per connection, beside `subscribeStatus`; a refetch type emits `.changed`, the same event as a chat status change | `HostLink.startEventsStream`, `ClientEvent` |
| Debounced per host: 400 ms quiet, 1.5 s at most | `Debouncer` (unchanged) |
| Poll: a host with OrcaLink push every 60 s (safety); a host on the CLI, or a link without push, every 15 s; ⌘R reads everything | `PollPolicy`, `BoardStore.pollTick` |
| No refresh setting: `refreshSeconds` is removed from the defaults at launch | `Prefs` |

A paired device has `clientKind: "runtime"` on the host, so the host counts the board as a consumer of terminal side
effects (`terminalSideEffects` frames, title scanning). Each listener gets its own copy, so nothing is taken from
Orca's window; on a host with no window open it turns on the host's terminal title scanning while the board is
connected, as a paired desktop does.

### What phase 4 measured

Orca 1.4.305, 2026-12-11; throwaway worktrees (`ab091-scratch-*`), a Claude Code terminal agent and Sonnet chats in
them, removed afterwards; the board limited to them with `AGENTBOARD_ONLY`; time from the `orca` command returning
to the board's digest line changing (event to board in brackets).

| Change | This Mac | CachyOS |
| --- | --- | --- |
| Worktree created | 0.39 s (0.51 s) | 0.32 s (0.46 s) |
| Worktree removed | 0.44 s, 0.75 s | 0.59 s (0.93 s) |
| Unread, read, kanban, rename, linked PR set and cleared (CachyOS: unread, kanban, rename) | 0.43–0.45 s | 0.41–0.58 s |
| Terminal agent started, from Orca's `agentListChanged` (Orca reports it about 4–5 s after the launch, while Claude Code starts) | 1.52 s | 0.73 s |
| Terminal agent stopped (tab closed) | 0.93 s | 0.86 s |
| Chat working, from its status frame | 0.49–0.99 s | 0.49–0.98 s |
| Chat done, from its status frame | 0.47–1.03 s | 1.0 s |
| Suggestion with the board window hidden, after the turn ended | 1.15 s, 1.20 s (turns 3, 4) | 2.06 s (turn 4; Claude gave none for turn 3) |

Before, everything except chat status waited for the poll: up to 15 s. Winboat streamed the same events (connected,
`ready`, `worktreesChanged`, `agentListChanged`, `worktreeRowsChanged`) but was not timed.

**Still on the 60 s safety poll:** nothing that was tried. Pinning has no CLI flag and was not measured; if it does
not raise one of the seven events, the safety poll shows it within 60 s. Hosts without `runtime.clientEvents.subscribe`
get chat push only.

Recorded frames for the tests: `Tests/AgentBoardLinkTests/Fixtures/client-events.jsonl` (256 frames from the three
hosts during these checks, types and field names as received, values redacted).

## Linux

OrcaLink, AgentBoardLink and `agentboard-link` build and pass their tests on Linux (CachyOS, Swift 6.4.3; build steps
in `docs/linux.md`). The protocol code is shared; four platform pieces differ, each behind `#if canImport(...)`, so the
macOS build is unchanged.

| | macOS | Linux |
| --- | --- | --- |
| WebSocket | Network.framework (`Transport+Network.swift`) | SwiftNIO 2.99 `NIOWebSocket` client (`Transport+NIO.swift`) |
| X25519, SHA-256, HKDF, AES-GCM | CryptoKit | swift-crypto 4.5 (`import Crypto`, the same API) |
| `box.beforenm`, `secretbox` | swift-sodium's `Clibsodium` xcframework | the system libsodium (`Sources/CSodium`, pkg-config `libsodium`) |
| Gzip frames | Compression | zlib raw inflate (`Sources/CZlib`) |
| Credentials | Keychain | Secret Service over D-Bus (libsecret, `Sources/CLibSecret`) |
| Randomness | `SecRandomCopyBytes` | `SystemRandomNumberGenerator` (`getrandom`) |

All three dependencies (swift-sodium, swift-crypto, swift-nio) are declared on both platforms so `Package.resolved`
is the same everywhere; each platform builds only what it uses (SwiftPM warns on Linux that swift-sodium is unused).

### Transport: SwiftNIO

`OrcaLinkConnection` talks to a small `SocketTransport` protocol (start, send text, ping, close, cancel; events open,
text, binary, closed with code, failed, pong, delivered on the connection's queue). Foundation's
`URLSessionWebSocketTask` on Linux (libcurl) was tried first against this machine's Orca and dropped: it reported a
host close with code 4001 as 1003, and `sendPing` failed. OrcaLink needs the exact close code (4001 drives the
AES-GCM fallback), binary frames and a working ping. The NIO client reads the close code from the close frame, answers
pings, sends masked pings for the 20 s keepalive, reassembles fragmented messages and caps them at 8 MiB. It dials
`ws://` only, which is what Orca hosts serve (E2EE protects the frames); a `wss://` endpoint fails with a clear error.

### Credentials: Secret Service

- One item per host in the default collection of whatever owns `org.freedesktop.secrets` on the session bus:
  gnome-keyring or KWallet (on `cachyos-fps` it is gnome-keyring). The code only speaks the Secret Service API.
- Item: schema `dev.hfps.agent-board.link`, attributes `service = dev.hfps.agent-board.link` and `account = <name>`
  (the board uses `board:local` and `board:<environment id>`), label `Orca Agents link: <name>`, secret = the same
  JSON as the Keychain item. Find them with `secret-tool search --all service dev.hfps.agent-board.link` (it prints
  the secret too); remove one with `secret-tool clear service dev.hfps.agent-board.link account <name>`, or
  `agentboard-link forget <name>`.
- `SecretService` is called directly (`secret_service_get_sync`), never libsecret's password API, so its file backend
  is never used. With no session bus the store fails with "the Secret Service is not reachable", naming the fix: run
  in the desktop session, or over SSH set `DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus`.
- The credential tests use a throwaway `service` value per run and delete their items.
- `KeychainRepin` does nothing on Linux (`teamId` is always nil).

### Orca's paths on Linux

Orca runs from its AppImage, mounted at a new `/tmp/.mount_orca-*` on every launch, so nothing points into it:

- **CLI:** `$XDG_CONFIG_HOME/orca/linux-orca-cli-shim/orca` (default `~/.config/orca/...`), a script Orca writes when it
  registers its CLI; it execs the CLI inside the running AppImage and refuses when that mount is gone. Then
  `/usr/local/bin/orca`. Never a bare `orca` from the PATH (it can be the screen reader). `OrcaCLI.resolve()`; the
  SSH pairing command already tried the same paths.
- **Runtime metadata:** `$XDG_CONFIG_HOME/orca/orca-runtime.json` (`OrcaCLI.userDataDir`, Electron's userData), with
  the unix socket and token as on the Mac. `~/.cache/orca/appimage/` holds the extracted AppImage and the background
  node runtimes, not the CLI.

### What the Linux build measured (2026-12-13)

- `swift test` on CachyOS: OrcaLink 37, AgentBoardLink 60, AgentBoardCore 244, all passing (the Secret Service tests
  against gnome-keyring).
- `agentboard-link board-pair` (`PairingRunner`, as the app pairs): this machine through the local CLI (397 ms,
  `board:local`, `ws://127.0.0.1:6768`) and the Mac Mini over SSH (868 ms, `board:<its environment id>`,
  `ws://100.117.70.116:6768`), both with the ticket exchange. Orca names every paired runtime device
  `Runtime <date>` and takes no name from the client, so the hosts list them as "Runtime 13/12/2026" (here) and
  "Runtime 12/13/2026" (Mac Mini).
- `status`: 18–37 ms, AES-256-GCM on both. A bogus hello came back closed with 4001 through the NIO transport, and a
  ping got its pong.
- `parity board:local board:<Mac Mini>`: 101 workspaces, 85 agents, no differences; CLI 1013 ms, OrcaLink 124 ms. The
  Mac Mini's `worktree.ps` came gzip-compressed (518 KB over 3 compressed frames, zlib).
