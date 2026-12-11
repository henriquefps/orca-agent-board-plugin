# Spike: Orca's prompt suggestion from outside the Orca window

Throwaway proof-of-concept scripts for reading the suggested next reply that Orca's chat composer shows
as ghost text (accepted with Tab). They are not part of the app. The findings are in [REPORT.md](REPORT.md).

Written against Orca **1.4.305** (macOS). They use Orca internals that are not a public API, so they can
break on any Orca update.

## What is here

| File | What it does |
| --- | --- |
| `probe-remote.cjs` | Opens `agentSession.subscribe` (or `agentSession.subscribeStatus`) on a **paired Orca host** over Orca's end-to-end-encrypted WebSocket and reports every frame, with message text cut to its first words. Uses Orca's own pairing code from the app bundle. |
| `probe-local.mjs` | The same against **this computer's** runtime over the unix socket. Today it only shows the refusal: the socket serves unary calls only (`method_not_supported`, "requires a streaming transport"). Kept because it documents the refusal and works as a unary client. |
| `close-own-chat.mjs` | Closes a throwaway chat that the spike created (`session.tabs.close`, then `agentSession.close`). `orca terminal close` does not take chat tabs. |
| `lib.mjs` | Local socket client: reads `orca-runtime.json`, checks that the socket folder is private, sends `{id, authToken, method, params}\n`, skips `_keepalive` frames. |

## Run

The paired-host scripts must run in Orca's bundled Node ("Orca Agents", the same runtime the `orca` CLI
uses), because they load Orca's own modules from `app.asar.unpacked`:

```sh
NODE="/Applications/Orca.app/Contents/Helpers/Orca Agents.app/Contents/MacOS/Orca Agents"
cd mac/spikes/prompt-suggestion

# One chat on the paired Winboat host, with the suggestion capability, for 60 seconds:
"$NODE" probe-remote.cjs --environment Winboat <sessionId> --seconds 60 --raw-sample

# Control run, no suggestion interest:
"$NODE" probe-remote.cjs --environment Winboat <sessionId> --seconds 60 --no-suggestions

# All chats' status on that host (no suggestion, no per-chat interest):
"$NODE" probe-remote.cjs --environment Winboat --status --seconds 60

# This computer (shows the refusal):
node probe-local.mjs <sessionId> --seconds 5
```

`--raw-sample` prints the first frame of each kind, redacted. The summary at the end gives frames, bytes,
frames per second, the suggestions seen, and the probe's own CPU time.

## Rules the scripts follow

- **Read only.** No `agent send`, no stream writes. `close-own-chat.mjs` is the only write, and it is meant
  only for chats the spike launched itself.
- **Subscribing with `capabilities.promptSuggestions: 1` is not free.** It tells the host that someone wants
  suggestions: Claude Code's suggestion is unpaused while you are attached, and a Codex chat may run one
  `thread/sample` model call for its last completed turn. Use your own throwaway chats (`orca agent launch`).
- **Secrets stay where they are.** The local auth token is read from disk and written only to the socket.
  The paired-host device token never leaves Orca's own modules. Neither is printed or saved.
- The paired transport declares the client capabilities `agent-session.structured.v1`,
  `agent-session.turn-item.v1`, `agent-session.current-requests.v1` and
  `agent-session.queued-image-cards.v1`. The host refuses `agentSession.*` to a paired client that lacks the
  first one.

## How the hook works

`probe-remote.cjs` calls Orca's own one-shot `sendRemoteRuntimeRequestOnOwnSocket` (dial, E2EE handshake,
device auth, one request) and patches `RemoteRuntimeRequestResponseRouter.prototype.handleRpcFrame` so that
the streaming reply's frames are reported one by one instead of settling the call on the first one. The
abort signal ends the stream. It also switches Orca's paired-host store to in-process mode
(`useInlineEnvironmentStoreForCli`), as the CLI does, because the worker-thread entry it would otherwise
spawn ships only inside `app.asar`.
