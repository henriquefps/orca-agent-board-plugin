# Proposal for Orca: links that name a computer by its key

A draft issue for Orca (stablyai/orca), not filed. It would let Orca Agents for the phone (`docs/phone.md`) open any
chat in Orca mobile with no setup on the phone.

## Issue text

**Title:** Mobile deep links: let `orca://h/…` name the computer by its key fingerprint

Orca mobile's session route is `orca://h/<hostId>/session/<worktreeId>?paneKey=…`. `<hostId>` is the phone's own id
for a paired computer (`host-<Date.now()>`, chosen in `pre-profile-pairing-coordinator.ts` when the phone first
pairs, and kept on re-pairing by `resolvePairingHostIdentity`). Nothing outside the phone can know it:

- Orca mobile does not show it (not in Edit host, the diagnostics report, or a copy-link).
- The desktop does not record when the phone took it: its device row's `pairedAt` is the offer's creation time
  (`device-credential.ts`), the phone scans later, and a credential migration (`device-key-fork.ts`) resets
  `pairedAt`.

So a tool on another device (a dashboard, a notification from a script, a bot outside Orca) can link to a chat on a
given computer only through the phone's home screen. Bot links already avoid this: `orca://bot/<botId>` finds the
bot's computer by itself.

The phone already maps a desktop's key fingerprint to its host id for push notifications:
`deriveHostFingerprint(publicKeyB64)` (the first 16 base64url characters of SHA-256 of the desktop's E2EE public key)
and `resolveHostIdForFingerprint` in `mobile/src/notifications/payload-identity/push-host-fingerprint.ts`. Every
paired client knows that public key (it is pinned at pairing; for a paired Orca runtime it is the same
`publicKeyB64` as in `orca-e2ee-keypair.json`), so it can derive the same fingerprint.

**Proposal:** accept `fp:<hostFingerprint>` wherever a link names a host:

```
orca://h/fp:<hostFingerprint>/session/<worktreeId>?paneKey=<paneKey>
orca://h/fp:<hostFingerprint>
```

The phone rewrites it to its own host id before routing. A fingerprint the phone does not know opens Home, as an
unknown bot link does. Nothing about trust changes: the phone still connects only to computers it paired with, with
its stored credentials; the link only picks one of them.

## Patch sketch (Orca mobile)

`mobile/app/+native-intent.tsx`, whose `redirectSystemPath` already filters incoming links (Expo Router accepts an
async result):

```ts
import { parseBotLinkTarget } from '../src/bots/bot-link-target'
import { isConnectorReturnLink } from '../src/bots/connectors/connector-return-link'
import { loadHosts } from '../src/host-catalog/host-store'
import { resolveHostIdForFingerprint } from '../src/notifications/payload-identity/push-host-fingerprint'

// orca://h/fp:<fingerprint>/… names a paired computer by its key, which any of its other clients can derive.
const FINGERPRINT_HOST = /^(?:orca:\/\/)?\/?h\/fp:([A-Za-z0-9_-]{16})(\/[^?#]*)?(\?[^#]*)?$/

export async function redirectSystemPath({ path }: { path: string | null }): Promise<string | null> {
  if (path === null || isConnectorReturnLink(path) || parseBotLinkTarget(path) !== null) {
    return path === null ? path : null
  }
  const m = path.match(FINGERPRINT_HOST)
  if (!m) return path
  const hostId = resolveHostIdForFingerprint(m[1], await loadHosts())
  return hostId ? `/h/${encodeURIComponent(hostId)}${m[2] ?? ''}${m[3] ?? ''}` : '/'
}
```

Tests: a known fingerprint becomes that host's route with the rest of the path and the query kept; an unknown or
malformed one goes Home; `orca://bot/…` and connector links stay as they are.

## What Orca Agents would change

Nothing on the phone. The engine already holds each machine's pinned key (`HostCredential.hostPublicKeyB64`); it
would add the fingerprint to each card's `mobile`, and the PWA would build
`orca://h/fp:<fingerprint>/session/<worktreeId>?paneKey=…`, keeping the per-machine host ids in Settings only for an
Orca mobile without this change.
