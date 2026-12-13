# Agent Board for Linux

A native Agent Board for KDE Plasma on Wayland, first on CachyOS. It has the same board as the Mac app, built on Linux conventions. Mac-only features are not part of it.

## Scope

**Same as the Mac app:**
- the views: List, Projects, Tree, Runs;
- the pills, the search and profiles;
- forks and children;
- bots grouped by bot;
- zoom;
- the quick switcher;
- opening an agent on its chat tab in this computer's Orca window, also for paired servers;
- renaming a chat;
- OrcaLink pairing with every machine.

**Linux equivalents:**

| Mac app | Linux app |
|---|---|
| Menu-bar item with the needs-you count; a click jumps to the first agent that needs you | System-tray item (StatusNotifierItem) |
| ⌥Space quick switcher | Global shortcut registered with KDE (KGlobalAccel / the XDG GlobalShortcuts portal); the person picks the keys in System Settings |
| Notifications | freedesktop notifications |
| Keychain | Secret Service (KWallet) |
| ⌘ shortcuts | Ctrl, following KDE's standard shortcuts |
| `/Applications/Orca.app` paths | Orca's Linux install: the AppImage, its CLI and its runtime socket |

**Mac only, so not on Linux:** AeroSpace, always on top, Developer ID signing and notarization.

## Architecture

The board's rules live in Swift and are shared by both apps.

**`AgentBoardCore`**
- Contents: the snapshot, the filters, profiles, grouping, parsing Orca's replies, and the open/reveal requests; the board's state and its transitions: the read cycle, the poll cadence and refresh queue, opening an agent and its toast, the settings model, the pills, empty states, tray count and notification text, the switcher's ranking and actions, rename, the card's contents.
- Dependencies: Foundation only. Mac or Linux specifics sit behind `#if os(...)`.
- Build: compiles and tests on macOS and Linux.
- Platform protocols, which each app implements:

  | Protocol | What it does | Mac |
  |---|---|---|
  | `OrcaOpening` | `terminal.reveal`, `session.tabs.activate`, `worktree activate` | runtime socket, OrcaLink, the CLI (`MacOpener`) |
  | `BoardLinkReads` | the read cycle's view of the OrcaLink connections | `BoardLinkAdapter` over `LinkManager` |
  | `PrefsStorage` | where settings live (`BoardPrefs` holds keys, defaults, codecs) | UserDefaults; on Linux a JSON file under `$XDG_CONFIG_HOME` |
  | `Localization.lookup` | translates every user-facing string Core builds | the bundle's `Localizable.strings` (the default) |
  | `RuntimeTransport` | one request over Orca's runtime socket | `UnixSocketTransport` |

**`OrcaLink` and `AgentBoardLink`**
- Contents: the OrcaLink connection.
- Platform pieces:

  | | Apple | Linux |
  |---|---|---|
  | Network | Network.framework | SwiftNIO |
  | Crypto | CryptoKit | swift-crypto |
  | Secrets | Keychain | Secret Service |
  | Compression | Compression | zlib |
  | libsodium | swift-sodium's xcframework | the system libsodium |

**`mac/` (Mac app)**
- SwiftUI and AppKit, on top of the shared targets.

**`linux/` (Linux app)**
- `agent-board-engine`: a Swift process built from the shared targets. It reads Orca, keeps the board state, and speaks JSON lines over stdio.
- The interface: Qt 6, QML and Kirigami. It starts the engine and draws what the engine sends.

**Feature parity:**
- A feature's logic goes into the shared targets first.
- Each app then draws it.
- A worker spec for a board feature covers both interfaces.

## Milestones

1. **Shared core on Linux.**
   - Swift toolchain on CachyOS, installed per user.
   - `AgentBoardCore` and its tests build and pass on Linux.
   - The Mac-only targets build only on macOS.
2. **Logic out of the Mac app.**
   - Platform-free board logic still in `mac/Sources/AgentBoard` (board state, opening rules) moves into `AgentBoardCore`, with tests.
   - The Mac app keeps working.
3. **OrcaLink on Linux:** the connection, pairing and Secret Service, tested against the paired machines.
4. **The engine:** `agent-board-engine` with its JSON protocol, reading local Orca and the paired machines.
5. **The Linux interface:**
   - the Kirigami window with every view;
   - the tray item;
   - the global switcher shortcut;
   - notifications;
   - packaging for CachyOS.

## Building on Linux

The toolchain is per user, with no sudo.

- **Install:** `swiftly` (from download.swift.org) in `~/.local/share/swiftly`, then `swiftly install latest --use`. Installed: **Swift 6.4.3** (x86_64-unknown-linux-gnu). swiftly doesn't know CachyOS, so `swiftly init` needs `--platform ubuntu24.04`.
- **Shell:** `. ~/.local/share/swiftly/env.sh` puts `swift` on the PATH. `swiftly` writes a `.swift-version` into the current folder; don't commit it.
- **Arch libraries:** the toolchain links `libncurses.so.6` and `libxml2.so.2`; Arch ships `libncursesw.so.6` and `libxml2.so.16`. Per-user symlinks in the toolchain's own folder fix it:

  ```sh
  L=~/.local/share/swiftly/toolchains/<version>/usr/lib/swift/linux
  ln -sf /usr/lib/libncursesw.so.6 $L/libncurses.so.6
  ln -sf /usr/lib/libxml2.so.16 $L/libxml2.so.2
  ```

  Repeat after installing another toolchain version.
- **System libraries:** `libsodium`, `libsecret` and `zlib` (Arch packages of the same names; Debian/Ubuntu `libsodium-dev`, `libsecret-1-dev`, `zlib1g-dev`), found with pkg-config.
- **Build and test:** `cd mac && swift build -j 8 && swift test -j 8`. On Linux `Package.swift` builds `AgentBoardCore`, `OrcaLink`, `AgentBoardLink`, the `agentboard-link` probe and their tests; the app (`AgentBoard`, `AgentBoardAppTests`) is inside `#if os(macOS)`. Counts on 2026-12-13: Core 244, OrcaLink 37, AgentBoardLink 60.
- **Secret Service tests** need the session bus. Over SSH: `DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus swift test`.

## OrcaLink on Linux

Details in `mac/docs/orcalink.md` ("Linux"). In short:

- **Transport:** SwiftNIO's WebSocket client behind OrcaLink's `SocketTransport`. Foundation's `URLSessionWebSocketTask` reported Orca's close code 4001 as 1003 and failed pings, so it was not used.
- **libsodium:** the system library through a `systemLibrary` target (`CSodium`); swift-crypto replaces CryptoKit and zlib replaces Compression.
- **Secret Service:** pairings live in whatever serves `org.freedesktop.secrets` (gnome-keyring or KWallet; gnome-keyring on `cachyos-fps`). Items: schema and `service` attribute `dev.hfps.agent-board.link`, `account` = `board:local` or `board:<environment id>`, label `Agent Board link: <account>`. No session bus means a clear error, never a file.
- **Orca paths:** the CLI is `~/.config/orca/linux-orca-cli-shim/orca` (then `/usr/local/bin/orca`), the runtime metadata `~/.config/orca/orca-runtime.json` (`$XDG_CONFIG_HOME` respected), resolved at run time by `OrcaCLI`.
- **Paired from this machine (kept for the Linux app):** `board:local` (this machine's Orca, `ws://127.0.0.1:6768`) and `board:025c285d-a9a2-4115-9af2-c62498f82212` (the Mac Mini, `ws://100.117.70.116:6768`). Orca lists both devices as `Runtime <date>`; the name cannot be set from the client.
