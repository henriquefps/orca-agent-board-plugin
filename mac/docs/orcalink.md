# OrcaLink: a native client of Orca's pairing protocol

Phase 1 (this document): the `OrcaLink` library and the `agentboard-link` probe. Nothing in the app uses
OrcaLink yet. Phase 2 moves the board's data layer to it, with the CLI as fallback.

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
| `Sources/OrcaLink/Connection.swift` | `OrcaLinkConnection` (Network.framework WebSocket), staged replies |
| `Sources/OrcaLink/Credentials.swift` | `HostCredential`, `CredentialStore` (Keychain) |
| `Sources/OrcaLink/Pairing.swift` | Pairing flow and stored-host connect |
| `Sources/OrcaLink/Capabilities.swift` | Capability names, client capability list, typed read helpers |
| `Sources/OrcaLink/WorkspaceAddress.swift` | Port of the CLI's `address`/`parent` annotation of `worktree ps` rows |
| `Sources/OrcaLinkProbe/` | `agentboard-link`, the probe CLI (with the parity check against the CLI path) |
| `Tests/OrcaLinkTests/` | 37 tests: spec vectors, cross-language vectors, a simulated host, router, staged replies, Keychain |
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
| `agentSession.subscribe` | `{sessionId, capabilities?: {promptSuggestions: 1}}` | One chat's stream, with the suggestion |
| `agentSession.unsubscribe` | `{sessionId}` | Drop the reader at once |
| `rpc.readStagedReply` | `{replyId, offset}` | Parts of a large reply |

Host capabilities checked: `agent-session.prompt-suggestions.v1` (the subscribe params are strict, so
`capabilities.promptSuggestions` is sent only when advertised), `pairing.ticket-exchange.v1`,
`pairing.e2ee-v2-aes256gcm.v1`, `pairing.e2ee-v2-token-capabilities.v1`.

Client capabilities declared at auth (`ClientCapabilities.reader`). Each one only shapes what the host sends:
`agent-session.structured.v1`, `agent-session.structured.claude.v1`, `agent-session.turn-item.v1`,
`bots.item-waiting.v1`, `items.wait-ended.v1`, `rpc.staged-reply.v1`, `transport.compressed-frames.v1`.

Stream shapes observed on Orca 1.4.305:

- `agentSession.subscribeStatus`: a `snapshot` with `conversationNames` only, a `removed {sessionIds}`, a
  `snapshot` with `sessions`, then one `status {session}` per change and `removed` when a chat closes. A session
  carries `sessionId, workspaceId, agent, status (working|idle|…), statusStartedAt, turnOutcome, conversationName,
  latestPrompt, lastAssistantMessage, model, effort, permissionMode, runtimePermission, forkedFrom, updatedAt`.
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
  pairing, data = JSON `{name, endpoint, hostPublicKeyB64, deviceToken, pairedDeviceId, runtimeId, pairedAt,
  aes256Gcm}`, accessibility `AfterFirstUnlockThisDeviceOnly` (never synced).
- The token is in memory only while connected. It is never written to files, defaults, logs or test fixtures.
  `description`s redact it, the probe scrubs every loaded token from all output, and `pair` reads the link from
  stdin so it never appears on a command line (`orca pair --json | agentboard-link pair --name <host>`).
- **Signing matters.** The login keychain grants an item to the binary that created it. An ad-hoc signed binary
  gets a new identity on every build, so the next build triggers "wants to use your confidential information"
  prompts. `scripts/build-link-probe.sh` signs the probe with the first Apple Development or Developer ID
  identity (override with `LINK_SIGN_IDENTITY`). **The app is ad-hoc signed today (`build-app.sh`)**: phase 2
  must sign it with a stable identity, or each update will prompt once per host.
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
CLI (`repo list` + `worktree ps` per environment, as `BoardStore.read` does) and from OrcaLink at the same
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
- **Keychain prompts** if the app stays ad-hoc signed (see Credentials).
- **Suggestion cost:** declaring `promptSuggestions` makes the board a reader. For Claude it unpauses
  suggestions while attached: one forked, cache-warm request per turn that ends with the board subscribed. For
  Codex, subscribing triggers one low-effort `thread/sample` per completed turn.
- **Large hosts:** `worktree.ps` of this Mac is about 0.5 MB on the wire (gzip-compressed). Staged replies cover
  replies above 4 MiB.
- **Not covered yet:** relay-only hosts (no direct route), legacy-framing hosts, reconnection with backoff (the
  probe dials once per command), and the floating workspace (the CLI path's sqlite + `agent show` reader).

## Phase 2: what each RPC replaces in the board

| Board today (CLI path) | OrcaLink |
| --- | --- |
| `orca environment list` (hosts) | Stored credentials (`CredentialStore.names()`), matched to Orca environments by `runtimeId` for CLI writes |
| `orca repo list --environment X`, cached 60 s | `repo.list` on the host's connection |
| `orca worktree ps --limit 10000 --environment X`, polled per host | `worktree.ps` + `WorkspaceAddress.annotate`, refreshed when `subscribeStatus` reports a change (debounced), with a slow poll as safety net |
| Polling for live chat states | `agentSession.subscribeStatus`: one stream per host, push |
| Floating workspace: sqlite read + `orca agent show` per chat | `subscribeStatus` snapshot entries whose `workspaceId` is the floating workspace (to verify) |
| Prompt suggestion: not available | `agentSession.subscribe` + `promptSuggestions`, capability-gated |
| Writes: `agent send`, `worktree rm`, `worktree activate`, `terminal.reveal` | Stay on the CLI / local socket in phase 2 (OrcaLink stays read-only) |

Suggested shape: one long-lived `OrcaLinkConnection` per paired host, owned by an actor that reconnects with
backoff and reports per-host health. The CLI remains the fallback for hosts that are not paired with the board
or whose connection fails. Every snapshot should say which path produced it.

### Suggestions in the board

- Opt-in setting, off by default; only hosts that advertise `agent-session.prompt-suggestions.v1`.
- Subscribe with `promptSuggestions` only while the board window is visible, and only to chats that are working
  or need the person (Claude needs the reader attached when the turn ends). Unsubscribe when the card leaves
  that state.
- Show the text as a ghost reply in the card's reply field; Tab accepts it, and sending stays an explicit
  `orca agent send`. Drop the suggestion on `promptSuggestion: null` or when the chat starts a new turn.
- Keep suggestion text in memory only, like the last message on cards.
