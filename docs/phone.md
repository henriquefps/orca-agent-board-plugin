# Agent Board for the phone

The board on an Android phone, as an installed web app (PWA). A Linux computer that runs Agent Board's engine
serves it over Tailscale; it shows every machine the Linux board reads. Tapping a card opens that chat in Orca
mobile. Replies, Orca's suggested replies and closing merged worktrees work from the cards, as on the Mac and Linux
apps.

| List (light) | Projects (dark) |
|---|---|
| ![](screenshots/phone-list-light.png) | ![](screenshots/phone-projects-dark.png) |

Demo data (`agent-board-engine --serve <port> --demo`).

## Using it

### Install on the phone

1. Install Tailscale on the phone and sign in with the same Tailscale account as the computer.
2. Open the board's address in Chrome: `https://<computer>.<tailnet>.ts.net:<port>` (the address
   `linux/phone-setup.sh` printed).
3. Chrome menu (⋮) › **Install app** (in some versions **Add to Home screen** › **Install**). Agent Board appears
   among the apps and opens without Chrome's address bar.

Only your own Tailscale login gets in. Anyone else on the tailnet gets "Forbidden".

### Open chats in Orca mobile: one id per machine

A card opens its chat in Orca mobile with a link to `orca://h/<host id>/session/<workspace>`. Orca mobile names
each computer it paired with by an id of its own (`host-` and a number), chosen on the phone at pairing time. The
board cannot read it, and Orca mobile does not show it today.

- **Settings › Orca mobile** has one field per machine. Paste the machine's id, or any `orca://h/<id>/…` link that
  names it, and **Test** opens that computer in Orca mobile.
- A bot's cards need no id: they open `orca://bot/<bot id>`, and Orca mobile finds the bot's computer itself and
  opens the bot's Home chat (the id comes over OrcaLink, so a machine read through the CLI has none).
- Until a machine has its id, tapping one of its other cards opens Orca mobile's home, where the computer and its
  workspaces are one tap away.
- The ids stay in this browser (they are the phone's, not the computer's).

### What works

- **Views:** List, Projects and Runs. Tree is left out on the phone (its indentation does not fit).
- **Header:** the profile picker, the machines chip (every machine's health; a tap picks one machine), Settings,
  the search, and the pills (Needs you, Running, Unread, Main, Recent, Hide children, Hide idle). A long press on
  Recent picks its period.
- **Rows in Projects and Runs:** the name on one line (an ellipsis when long), under it small count tokens (icon and
  number, 99+ above that; a screen reader reads the full phrase) and one short meta line: the machine's
  name, or "3 machines" when a project spans several, then the workspace count and time. Nothing in the PWA scrolls
  sideways: long names, branches and pull-request lists wrap or end in an ellipsis.
- **Sheets:** Settings, the ⋯ menus, the machines and profiles pickers and the close-merged confirmation drag down to
  close, from the grab handle at the top or from the body when it is scrolled to the top (fields, range inputs and
  horizontal scrollers never start a drag). Past 40% of its height, or with a fast flick, the sheet leaves; otherwise
  it snaps back. The backdrop tap and Escape close them as well.
- **Cards:** as on the board: status, title, time, the last message, Orca's suggested reply (↳), project and
  workspace, the machine, pull requests with checks and review, the state, children, parent and fork lines.
  A tap opens the chat in Orca mobile; **⋯** has Open in Orca mobile, Reply…, Mark workspace as read and Copy Orca
  session id.
- **Replies:** Reply (or the ↳ line, which fills the field with the suggestion, selected) opens the field inside
  the card. Send sends it with `orca agent send` on the computer; the card then shows "Sent 14:32", or
  "Queued 14:32" while the chat is busy. A failed send keeps the text with the error. Nothing is sent without Send.
- **Close merged worktrees:** "Close N merged" above the cards, or **⋯ › Close worktree…** on a workspace, opens
  the same confirmation as the desktop, every ready worktree checked.
- **Live:** the board updates as agents change; pull down at the top to read every machine now. The connection
  closes 20 s after the app leaves the screen and comes back when it returns.
- **Per phone:** the view, pills, search, machine, profile and open groups, the theme (System, Light, Dark) and
  the text size. Profiles, card elements and the machines come from the Linux board's settings; edit them there.
- **Language:** the computer's (`LANG`), English or Portuguese.

## Maintaining it

### How it works

`agent-board-engine --serve <port>` (`linux/engine/Sources/EngineKit/Serve.swift`) is a second engine next to the
Linux app's: the same read cycle, OrcaLink links and Core rules, without stdio.

- **HTTP on 127.0.0.1 only:** the PWA's files (`linux/web`, installed to `~/.local/share/agent-board/web`), bot
  pictures (`/avatars/<hash>.png`) and `/strings.json` (the shared strings table in the computer's language).
- **WebSocket `/ws`:** the stdio protocol's messages (`linux/docs/engine-protocol.md`) and a subset of its intents:
  the board's view and pills, profiles.set, replies, mark read, close merged, refresh. Never pairing, settings,
  profile editing, renaming, opening on the computer or `quit`.
- **Each browser has its own view.** A browser starts with `client.hello` and its saved view; the engine computes
  the board for each browser and sends its view back as `client.view` after every change, which the browser keeps.
  Reply fields and the close dialog are the engine's, shared by every browser.
- **Cards carry `mobile`** (`machine`, `worktreeId`, `paneKey`, and `botId` for a bot's chats) in this mode, what
  Orca mobile's links need.
- **One writer of the settings:** this engine reads `~/.config/agent-board/settings.json` and never writes it (the
  Linux app's engine does). It reads it again within a few seconds after the Linux app saves.
- **The pairings** are the Linux board's, from the Secret Service; both engines hold their own OrcaLink connections
  with them at the same time. That is why the service starts with the Plasma session, where the keyring is
  unlocked.
- **Logs:** the journal and `~/.local/state/agent-board/serve.log` (its own, as `engine.log` is the Linux app's).
  Never tokens, pairing codes, access links or the owner's login.

### Why the host ids can't be found

Checked against Orca's source (2026-12-14) and on a phone:

- Orca mobile takes the id as `host-<Date.now()>` when the phone first pairs with a computer and keeps it when it
  pairs again with the same computer key. Nothing in its UI, diagnostics report, logs or Android data shows it.
- The computer's `orca pair devices --json` lists each phone's `pairedAt` to the millisecond, but that is when the
  QR offer was created (the phone scans later), and a credential migration rewrites it. The first pairings are also
  older than Orca's logs. So the id can't be narrowed down to a range small enough to try.
- The desktop can't move a phone to a workspace: Orca mobile ignores the `activateWorktree` event that
  `worktree.activate` / `session.tabs.activate` send to clients.
- The only host-free links are a bot's (`orca://bot/<id>`), which the board uses.

[`orca-mobile-link-proposal.md`](orca-mobile-link-proposal.md) drafts a small change to Orca that would let a link
name the computer by its key fingerprint, which the engine can compute from its pairings.

### Access

- `tailscale serve` publishes the port on the tailnet over HTTPS and adds `Tailscale-User-Login` to each request.
  The engine answers 403 to every request (files and the WebSocket) whose login is not `AGENT_BOARD_OWNER`, and to
  a WebSocket whose `Origin` is not the board's own address (another page in the same browser).
- The engine listens on 127.0.0.1, so only `tailscale serve` and local programs reach it.
- The owner's login lives only in the service's config file, never in the repository.

### Setup on the computer

After `linux/install.sh` (which also installs the web files and the service):

```sh
linux/phone-setup.sh          # or: linux/phone-setup.sh <port>; the default is 8445
```

It writes `~/.config/agent-board/serve.env` (mode 0600):

```sh
AGENT_BOARD_OWNER=<your Tailscale login, from tailscale status --json>
AGENT_BOARD_PORT=8445
```

then enables and starts the user service and runs `tailscale serve --bg --https=8445 http://127.0.0.1:8445`.
`tailscale serve` without sudo needs `tailscale set --operator=$USER` once. Pick an HTTPS port that
`tailscale serve status` does not list yet.

| What | Where |
|---|---|
| The service | `~/.config/systemd/user/agent-board-serve.service`, wanted by `graphical-session.target` |
| Its config | `~/.config/agent-board/serve.env` |
| The PWA | `~/.local/share/agent-board/web` |
| Its log | `~/.local/state/agent-board/serve.log`, and `journalctl --user -u agent-board-serve` |

```sh
systemctl --user status agent-board-serve       # is it running
systemctl --user restart agent-board-serve      # after editing serve.env (linux/install.sh restarts it on update)
tailscale serve status                          # the published ports
```

Turn it off: `systemctl --user disable --now agent-board-serve` and `tailscale serve --https=<port> off`.

### Development

```sh
cd linux/engine && swift build
AGENT_BOARD_OWNER=me@example.com .build/debug/agent-board-engine --serve 8445 --demo   # invented data, nothing real
node --test linux/web/lib.test.mjs                                                       # the PWA's pure parts
```

- `linux/web` needs no build: `index.html`, `app.js` (drawing, the connection, sheets), `lib.js` (strings,
  Orca mobile's link, the sheet drag's decisions), `sheet.js` (`initSheetDrag(sheet, { backdrop, onDismiss })`, the drag
  to close, reusable for any bottom sheet), `style.css`, `sw.js` (network first, the shell offline), `manifest.webmanifest`, `icons/`
  (made from `mac/resources/glyph.svg` with the hfps icon builder), `phosphor.js` (generated by
  `linux/app/tools/gen-phosphor.py`) and `fonts` (a link to the Mac app's Inter).
- `linux/tools/check-phone.mjs` drives the served PWA in touch-emulated Chromium (Playwright): no horizontal overflow in
  List, Projects and Runs at 360 and 390 px, light and dark, on the demo board and with worst-case rows added on top,
  and the sheet drag (60% closes, 15% snaps back, a fast 15% flick closes). Run it against `--demo` engines started
  with `LANG=en_US.UTF-8` and `LANG=pt_BR.UTF-8`; its header comment has the command.
- The PWA's own words go through `t("…")` and are checked by `mac/scripts/gen-strings.py` like the apps' strings.
- `tailscale serve` must sit in front for any request to pass: without `Tailscale-User-Login`, even a local `curl`
  gets 403. To try it locally, add the header: `curl -H 'Tailscale-User-Login: me@example.com' http://127.0.0.1:8445/`.
