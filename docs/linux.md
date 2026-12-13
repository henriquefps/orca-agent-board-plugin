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
  | `OrcaOpening` | `terminal.reveal`, `session.tabs.activate`, `worktree activate` | runtime socket, OrcaLink, the CLI (`BoardOpener` in `AgentBoardLink`, used by both apps) |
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
- `agent-board-engine` (`linux/engine/`): a Swift process built from the shared targets. It reads Orca, keeps the board state, and speaks JSON lines over stdio (`linux/docs/engine-protocol.md`).
- `agent-board` (`linux/app/`): the interface in C++, Qt 6, QML and Kirigami. It starts the engine, draws what the engine sends and sends back what the person does. See "The Plasma app".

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
5. **The Linux interface** (see "The Plasma app"):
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
- **Build and test:** `cd mac && swift build -j 8 && swift test -j 8`. On Linux `Package.swift` builds `AgentBoardCore`, `OrcaLink`, `AgentBoardLink`, the `agentboard-link` probe and their tests; the app (`AgentBoard`, `AgentBoardAppTests`) is inside `#if os(macOS)`. Counts on 2026-12-13: Core 288, OrcaLink 37, AgentBoardLink 61.
- **The engine:** `cd linux/engine && swift build -j 8 && swift test -j 8` (24 tests on 2026-12-13). It depends on `../../mac` as a path package and has its own `Package.resolved` with the same pins; building it leaves `mac/Package.resolved` alone. `UPDATE_GOLDEN=1 swift test` rewrites the golden view models in `Tests/EngineKitTests/Golden/`.
- **cmake and ECM** (for the Plasma app), per user:
  - cmake: the official Linux tarball (`cmake-<version>-linux-x86_64.tar.gz` from github.com/Kitware/CMake, checked against its `SHA-256.txt`) unpacked into `~/.local/opt/cmake-<version>`, with `cmake`, `ctest` and `cpack` linked into `~/.local/bin`. Installed: 4.5.1.
  - ECM (extra-cmake-modules): the release tarball from download.kde.org (`stable/frameworks/<x.y>/extra-cmake-modules-<version>.tar.xz`, the version of the installed KDE Frameworks, checked against its `.sha256`), built with `cmake -S <src> -B <build> -G Ninja -DCMAKE_INSTALL_PREFIX=$HOME/.local -DBUILD_TESTING=OFF -DBUILD_HTML_DOCS=OFF -DBUILD_MAN_DOCS=OFF -DBUILD_QTHELP_DOCS=OFF`, then `cmake --build` and `cmake --install`. Installed: 6.32.0 into `~/.local/share/ECM`.
  - Configure with `-DCMAKE_PREFIX_PATH=$HOME/.local` so cmake finds ECM.
- **System packages for the app** (Arch names, all installed on `cachyos-fps`): `qt6-base`, `qt6-declarative`, `qt6-svg`, `kirigami`, `kirigami-addons`, `qqc2-desktop-style`, `kstatusnotifieritem`, `kglobalaccel`, `knotifications`, `kdbusaddons`, `layer-shell-qt`, `ninja`.
- **The app:** `cd linux/app && cmake -S . -B build -G Ninja -DCMAKE_PREFIX_PATH=$HOME/.local && cmake --build build && (cd build && ctest)`. A build from the source tree finds the engine in `linux/engine/.build/{release,debug}`, Inter in `mac/resources/Fonts` and the strings in `mac/resources`. Tests on 2026-12-13: `tst_bridge` 11, `tst_qml` 6 (QML tests run with `-platform offscreen`).
- **Secret Service tests** need the session bus. Over SSH: `DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus swift test`.

## OrcaLink on Linux

Details in `mac/docs/orcalink.md` ("Linux"). In short:

- **Transport:** SwiftNIO's WebSocket client behind OrcaLink's `SocketTransport`. Foundation's `URLSessionWebSocketTask` reported Orca's close code 4001 as 1003 and failed pings, so it was not used.
- **libsodium:** the system library through a `systemLibrary` target (`CSodium`); swift-crypto replaces CryptoKit and zlib replaces Compression.
- **Secret Service:** pairings live in whatever serves `org.freedesktop.secrets` (gnome-keyring or KWallet; gnome-keyring on `cachyos-fps`). Items: schema and `service` attribute `dev.hfps.agent-board.link`, `account` = `board:local` or `board:<environment id>`, label `Agent Board link: <account>`. No session bus means a clear error, never a file.
- **Orca paths:** the CLI is `~/.config/orca/linux-orca-cli-shim/orca` (then `/usr/local/bin/orca`), the runtime metadata `~/.config/orca/orca-runtime.json` (`$XDG_CONFIG_HOME` respected), resolved at run time by `OrcaCLI`.
- **Paired from this machine (kept for the Linux app):** `board:local` (this machine's Orca, `ws://127.0.0.1:6768`), `board:025c285d-a9a2-4115-9af2-c62498f82212` (the Mac Mini, `ws://100.117.70.116:6768`) and `board:b403ad49-58b7-4fe6-bb32-2b7fb0b46fa1` (Winboat, `ws://100.104.128.114:6768`, see "Machines on `cachyos-fps`"). Orca lists the devices as `Runtime <date>`; the name cannot be set from the client.

## The engine

`agent-board-engine` is the whole Linux board without a window. `linux/docs/engine-protocol.md` is its contract with the interface.

- **Layout:** `linux/engine/Sources/EngineKit` (testable) and `Sources/agent-board-engine` (the executable).
  - `Engine`: the Mac app's `BoardStore` loop with Core's rules: the read cycle (`BoardRead.fetch`), the poll cadence, the OrcaLink debouncer, the Runs read, pull requests through `gh`, opening, rename, mark read, needs-you notifications, pairing.
  - `ViewModels`: the render-ready sections (`header`, `board`, `machines`, `profiles`, `settings`, `tray`, switcher results), pure.
  - `Intents`: the interface's intents and their structured replies.
  - `Platform`: XDG paths, the settings file, the log, the strings, the bot picture cache.
- **Platform protocols on Linux:**

  | Protocol | Linux |
  |---|---|
  | `PrefsStorage` | `FilePrefsStorage`: `$XDG_CONFIG_HOME/agent-board/settings.json` (default `~/.config`), plain JSON, written atomically (temporary file renamed over it), mode 0600. Settings only. |
  | `BoardLinkReads` | `BoardLinkAdapter` over `LinkManager`; credentials in Secret Service. |
  | `OrcaOpening` | `BoardOpener`: this machine's runtime socket (`~/.config/orca/orca-runtime.json`), OrcaLink for a paired server's chat tab, `worktree activate` through the Orca CLI, all resolved at run time by `OrcaCLI`. |
  | `Localization.lookup` | the Mac app's `Localizable.strings` (`mac/resources`, or `$AGENT_BOARD_STRINGS`, or `<prefix>/share/agent-board/strings`): English, pt-BR when `LC_ALL`/`LC_MESSAGES`/`LANG` starts with `pt`. `mac/scripts/gen-strings.py` also checks the engine's strings. |
  | `RuntimeTransport` | `UnixSocketTransport` (the same code builds on Linux). |

- **Bot pictures:** `bots.avatar.read` PNGs in `$XDG_CACHE_HOME/agent-board/avatars/<hash of host|bot|version>.png`, sent as paths.
- **Logs:** stderr and `$XDG_STATE_HOME/agent-board/engine.log` (rotated at 2 MB). Never tokens, access links or pairing codes.
- **Smoke check:** `agent-board-engine --once [--view projects]` prints one full `state` line from the real machines and a summary on stderr.

### Machines on `cachyos-fps`

The Linux board shows the same machines as the Mac board, each from the other side:

| Mac board (on the Mac Mini) | Linux board (on `cachyos-fps`) | OrcaLink account here |
|---|---|---|
| Local (the Mac Mini) | Mac Mini | `board:025c285d-a9a2-4115-9af2-c62498f82212` |
| CachyOS | Local | `board:local` |
| Winboat | Winboat | `board:b403ad49-58b7-4fe6-bb32-2b7fb0b46fa1` |

- **Winboat** was not in this machine's `orca environment list`. The engine's `machines.add` added it on 2026-12-13: `orca pair --address 100.104.128.114` over SSH as `henrique@100.104.128.114` (this machine's `~/.ssh/id_ed25519.pub` is in Winboat's `C:\ProgramData\ssh\administrators_authorized_keys`), `orca environment add --name Winboat`, then the OrcaLink pairing (device `410964e1`).
- **MacBook Air** (`henriquesilvatw@100.120.133.17`): not paired yet; it went offline on Tailscale before the pairing ran. When it is up: `machines.add` with name `MacBook Air` and that login.
- **`Mac` (`ws://127.0.0.1:42559`)** is not a machine. It is an orcad runtime (headless Orca 0.1.0) that this machine's Orca deployed over SSH to the Mac Mini for SSH workspaces (`orcadDeployment`, SSH target `Mac` = `henriquefps@100.117.70.116`), listening on the Mac Mini's `127.0.0.1:6768` and reached through an SSH tunnel on local port 42559. Its runtime (`95c79e12…`) is separate from the Mac Mini's Orca app (`d2e58fbe…`) and holds two idle workspaces (`tortola-ventures`, `writting-assistant`) with no agents. Core leaves environments with `orcadDeployment` out of the board (`isOrcadDeployment`); the engine lists them under `machines.hidden`. The environment itself is untouched.

### Parity with the Mac board

Checked on 2026-12-13 by running `--once` twice with the same Core rules: once normally (OrcaLink to the three machines), once with `AGENT_BOARD_NO_LINK=1` and Settings' CLI path set to a wrapper that runs the Mac Mini's own Orca CLI over SSH, which reads what the Mac board reads (the Mac Mini as Local, CachyOS, Winboat). Both gave 127 workspaces, 108 agents, needs you 0, running 1, unread 13, the same pill counts, and the same cards with the same status on every machine (floating workspace off in both, since it is per computer).


## The Plasma app

`agent-board` is the Linux board: a Plasma window, a tray item and a global quick switcher, on top of `agent-board-engine`.

| List (dark) | Projects (light) | Runs (dark) |
|---|---|---|
| ![](../linux/docs/screenshots/list-dark.png) | ![](../linux/docs/screenshots/projects-light.png) | ![](../linux/docs/screenshots/runs-dark.png) |

![The quick switcher](../linux/docs/screenshots/switcher-dark.png)

Demo data (`agent-board --demo`), on Plasma 6 (Wayland).

### Install and update

```sh
linux/install.sh
```

- **What it does:** builds the engine (`swift build -c release --static-swift-stdlib`, so it does not depend on the toolchain folder) and the app (cmake, Release), then installs, for this user, with no sudo:

  | Path | What |
  |---|---|
  | `~/.local/bin/agent-board` | the app |
  | `~/.local/libexec/agent-board/agent-board-engine` | the engine the app starts |
  | `~/.local/share/applications/dev.hfps.agent-board.desktop` | the menu entry (actions: Quick switcher, Settings) |
  | `~/.local/share/icons/hicolor/scalable/apps/dev.hfps.agent-board.svg` | the Mac app's icon |
  | `~/.local/share/knotifications6/agent-board.notifyrc` | the notification event (System Settings › Notifications › Agent Board) |
  | `~/.local/share/agent-board/fonts`, `…/strings` | Inter and the shared `Localizable.strings` |
  | `~/.config/autostart/dev.hfps.agent-board.desktop` | starts the tray at login (`agent-board --hidden`) |

- **Update:** run it again. It rebuilds, reinstalls and restarts a running board.
- **Needs:** `swift` (swiftly), `cmake` and ECM in `~/.local`, and the system packages above (see "Building on Linux").
- **System-wide:** `linux/packaging/PKGBUILD` builds a package that installs under `/usr` (`cd linux/packaging && makepkg -si`; `swift` must be on the PATH). It is documented here and not installed.

### Using it

- **Start:** from the menu (Agent Board), or `agent-board`. At login the autostart entry starts it in the tray. One board runs per session: starting it again shows the running one.
- **The window:** a normal Plasma window (KWin draws its frame). It remembers its size; Wayland does not let apps place their windows, so KWin decides where it opens (a KWin window rule can pin it). Closing it keeps the tray running; Quit (tray menu, the settings menu or Ctrl+Q) exits.
- **Header:** the profile picker (All or a profile), the view control (List, Projects, Tree, Runs), the machines chip (every machine's health in one dot; a click picks one machine or All machines), and the settings menu (Card elements, Settings…, Refresh, Zoom, Quick switcher, Quit).
- **Pills:** icon and count, the name on hover. Right-click Recent to pick its period.
- **Cards:** a click opens the agent on its chat tab in this computer's Orca window, also for paired servers, and brings Orca to the front (Settings › Board › Bring Orca to the front). Right-click (or ⋯) for Open in Orca, Rename…, Copy Orca session id, Mark workspace as read, Copy workspace path and Profiles ▸.
- **Tray:** the glyph with a badge counting the agents that need you. Left click: the quick switcher on the first agent that needs you, or the board when none does. Middle click: the board. Right-click: Show Agent Board, Quick switcher, Settings…, Quit.
- **Quick switcher:** Meta+Space by default (Alt+Space when Meta+Space is taken), from any app. Change it in System Settings › Keyboard › Shortcuts › Agent Board › Quick switcher. Type to find agents, projects and workspaces; Enter opens; Ctrl+Enter also brings Orca to the front; Ctrl+C copies the Orca session id; Esc or a click elsewhere closes it.
- **Notifications:** off by default. Settings › Quick switcher › Notify when an agent needs you turns them on; clicking one opens the switcher on that agent.
- **Theme:** Plasma draws the window frames, menus, dialogs and Settings, and its colour scheme picks light or dark. The board itself keeps the Agent Board design (Orca's colours, Inter). Settings › Appearance can force the board light or dark.
- **Language:** pt-BR when `LANG` starts with `pt`, English otherwise.

### Shortcuts

| Keys | Where | What |
|---|---|---|
| Meta+Space (configurable) | anywhere | quick switcher |
| Ctrl+= / Ctrl+− / Ctrl+0 | board, switcher | zoom in, out, actual size (80, 90, 100, 110, 125, 150, 175%) |
| Ctrl+R, F5 | board | refresh now (also a click on "updated …") |
| Ctrl+1 … Ctrl+9, Ctrl+Alt+0 | board | show a profile; All |
| Ctrl+F | board | search |
| ↑ ↓, j k | board | move the selection |
| Enter | board | open the selected card |
| R | board | mark the selected card's workspace read |
| F2 | board | rename the selected chat |
| ← → | board | close or open the selected group |
| Esc | board | clear the search, then the selection |
| Ctrl+Shift+, | board | Settings |
| Ctrl+W | board | hide the window |
| Ctrl+Q | board | quit |

### From the command line

| Command | What |
|---|---|
| `agent-board --hidden` | start in the tray only |
| `agent-board --switcher` | open the quick switcher |
| `agent-board --settings [--screen connection]` | open Settings (on a screen) |
| `agent-board --choose agent:<agent id>` | jump to a switcher row, as Enter does |
| `agent-board --intent '<json>'` | send one engine intent (`linux/docs/engine-protocol.md`) to the running board |
| `agent-board --demo` | invented data, for screenshots: nothing real is read or changed |

The options also work while a board runs: they go to it.

### Where things live

| What | Where |
|---|---|
| Settings (filters, profiles, view, zoom, machines' SSH logins, …) | `~/.config/agent-board/settings.json` (the engine's) |
| Window size, the switcher keys while the shortcut is off | `~/.config/agent-board/agent-board.conf` |
| The global shortcut | KDE's `~/.config/kglobalshortcutsrc` (component `agent-board`) |
| OrcaLink credentials (secrets) | Secret Service (`dev.hfps.agent-board.link` items), never a file |
| Engine log | `~/.local/state/agent-board/engine.log` (rotated at 2 MB); the app logs to the journal / stderr |
| Bot pictures | `~/.cache/agent-board/avatars/` |

### Uninstall

```sh
pkill -x agent-board
rm -f ~/.local/bin/agent-board ~/.config/autostart/dev.hfps.agent-board.desktop \
      ~/.local/share/applications/dev.hfps.agent-board.desktop \
      ~/.local/share/icons/hicolor/scalable/apps/dev.hfps.agent-board.svg \
      ~/.local/share/knotifications6/agent-board.notifyrc
rm -rf ~/.local/libexec/agent-board ~/.local/share/agent-board
# Also the settings, the log and the cache:
rm -rf ~/.config/agent-board ~/.local/state/agent-board ~/.cache/agent-board
```

The OrcaLink pairings stay in the Secret Service and on each machine; unpair them first in Settings › Connection to revoke them. The shortcut leaves System Settings once the app is gone (or remove it there).

### Not on Linux

- **Typed replies from the board** (the Mac's reply field, suggested replies, ⌘R from the switcher): not in the Linux scope; "Answer in Orca" opens the chat instead.
- **Close merged worktrees:** a Mac board action, not in the Linux scope.
- **Window position:** Wayland lets only KWin place windows; the size is remembered.
- **Pull request states** need `gh` signed in on this computer (`gh auth login`); signed out, PRs show as their plain number.
