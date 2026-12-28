# Orca Agents for Linux

Orca Agents as a native KDE Plasma app on Wayland, first on CachyOS. It has the same board as the Mac app, built on Linux conventions. Mac-only features are not part of it.

## Install

Every release is on GitHub (`agent-board-v<version>`, now **0.12.0**), with the Mac DMG next to the Linux files. Pick one:

| File | For |
|---|---|
| `Orca-Agents-0.12.0-x86_64.flatpak` | any distro with Flatpak (Fedora, Ubuntu, Arch, openSUSE…) |
| `Orca-Agents-0.12.0-x86_64.AppImage` | any distro with glibc 2.39 or newer (Ubuntu 24.04, Fedora 40, and later) |
| `PKGBUILD` and `orca-agents-0.12.0.tar.gz` | Arch and its derivatives, built on the machine |
| `SHA256SUMS` | the checksums: `sha256sum -c SHA256SUMS --ignore-missing` |

The app id is `dev.hfps.agent-board` for historical reasons (Orca Agents was called Agent Board): the commands and paths below use it, as do the `agent-board` command and `~/.config/agent-board`.

All three need Orca on the computer (its CLI and runtime) and, for pull request states, `gh` signed in.

**Flatpak:**

```sh
flatpak install --user Orca-Agents-0.12.0-x86_64.flatpak     # also installs KDE's runtime 6.11 from Flathub
flatpak run dev.hfps.agent-board
```

- It appears in the menu as Orca Agents. The first start asks the desktop (the Background portal) to start it at login in the tray; System Settings › Autostart lists it. When another install already starts Orca Agents at login, that entry stays.
- The sandbox runs the host's tools (the Orca CLI, `ssh`, `gh`, `git`, `sqlite3`) with `flatpak-spawn --host`, so they are the ones on the computer, with its SSH keys and `gh` login.
- Permissions: the network (OrcaLink), `flatpak-spawn --host`, the Secret Service (the pairings), the tray, KDE's global shortcuts, KWin (bringing Orca to the front), and Orca's folder `~/.config/orca` read-only (its runtime metadata, socket and CLI). Notifications go through the portal.
- Its settings live in `~/.var/app/dev.hfps.agent-board/` (config, state, cache), apart from a source install's. The pairings are in the Secret Service, so every install shares them.
- Update: install the new bundle the same way. Uninstall: `flatpak uninstall --user dev.hfps.agent-board` (add `--delete-data` for the settings), and remove Orca Agents in System Settings › Autostart.

**AppImage:**

```sh
chmod +x Orca-Agents-0.12.0-x86_64.AppImage
./Orca-Agents-0.12.0-x86_64.AppImage
```

- Qt 6, KDE Frameworks 6, the QML modules and the engine are inside. It runs from any folder; `~/Applications` is a good one.
- The first start adds `~/.config/autostart/dev.hfps.agent-board.desktop`, which starts this AppImage (`$APPIMAGE`) in the tray at login. After a move or a newer AppImage, the next start points the entry at the new path. An entry from another install stays as it is; one you removed stays removed.
- Settings, log and cache are where a source install keeps them (see "Where things live").
- No menu entry of its own: AppImageLauncher or Gear Lever add one.

**Arch, CachyOS, Manjaro (PKGBUILD):**

```sh
mkdir agent-board && cd agent-board        # with the release's PKGBUILD in it
makepkg -si
```

- It downloads the source tarball from the release, checks it, and builds the engine and the app (installed under `/usr`). `swift` must be on the PATH (see "Building on Linux"); the package does not depend on it.
- Autostart: add Orca Agents in System Settings › Autostart (`agent-board --hidden` starts it in the tray).

**Other desktops than Plasma:** the board, notifications and replies work everywhere. The tray item needs a StatusNotifierItem host (GNOME: the AppIndicator extension). The quick switcher's global shortcut uses KDE's KGlobalAccel on Plasma and the XDG GlobalShortcuts portal elsewhere, when the desktop offers it (the desktop then asks for the keys); without either, open the switcher from the tray menu or with `agent-board --switcher`.

## Scope

**Same as the Mac app:**
- the views: List, Projects, Tree, Runs;
- the pills, the search and profiles;
- forks and children;
- bots grouped by bot;
- zoom;
- the quick switcher;
- opening an agent on its chat tab in this computer's Orca window, also for paired servers;
- replying to a chat from its card, with Orca's suggested replies (the "↳" line and the ghost text in the reply field);
- renaming a chat;
- closing merged worktrees;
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
  | `ReplySending` | `orca agent send` and `orca agent wait` for a typed reply | `CliReplySender` over the Orca CLI (both apps; `DemoReplySender` for demo data) |

- Shared controllers both apps drive: `ReplyController` (Core: the open reply fields, Sent / Queued, following a send, the text back after a refusal), `CloseMergedController` (Core: the uncommitted check, the confirmation's rows, the run that removes only confirmed, still eligible worktrees) and `SuggestionFeed` (`AgentBoardLink`: the suggested-reply streams over OrcaLink and their book).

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

**`engine/` and `linux/` (the engine, the Linux app)**
- `agent-board-engine` (`engine/`): a Swift process built from the shared targets. It reads Orca, keeps the board state, and speaks JSON lines over stdio (`engine/docs/engine-protocol.md`).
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
6. **The last parity gaps:** replies and suggested replies from the board, Close merged worktrees, and the Recent period picker as on the Mac. The reply and close-merged flows moved into the shared targets.
7. **Packages for any distro (0.11.0):** the Flatpak and the AppImage, the PKGBUILD from a release tarball, and `linux/packaging/release.sh`.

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
- **Build and test:** `cd mac && swift build -j 8 && swift test -j 8`. On Linux `Package.swift` builds `AgentBoardCore`, `OrcaLink`, `AgentBoardLink`, the `agentboard-link` probe and their tests; the app (`AgentBoard`, `AgentBoardAppTests`) is inside `#if os(macOS)`. Counts on 2026-12-13: Core 297, OrcaLink 37, AgentBoardLink 61.
- **The engine:** `cd engine && swift build -j 8 && swift test -j 8` (33 tests on 2026-12-14). It depends on `../mac` as a path package and has its own `Package.resolved` with the same pins; building it leaves `mac/Package.resolved` alone. `UPDATE_GOLDEN=1 swift test` rewrites the golden view models in `Tests/EngineKitTests/Golden/`.
- **cmake and ECM** (for the Plasma app), per user:
  - cmake: the official Linux tarball (`cmake-<version>-linux-x86_64.tar.gz` from github.com/Kitware/CMake, checked against its `SHA-256.txt`) unpacked into `~/.local/opt/cmake-<version>`, with `cmake`, `ctest` and `cpack` linked into `~/.local/bin`. Installed: 4.5.1.
  - ECM (extra-cmake-modules): the release tarball from download.kde.org (`stable/frameworks/<x.y>/extra-cmake-modules-<version>.tar.xz`, the version of the installed KDE Frameworks, checked against its `.sha256`), built with `cmake -S <src> -B <build> -G Ninja -DCMAKE_INSTALL_PREFIX=$HOME/.local -DBUILD_TESTING=OFF -DBUILD_HTML_DOCS=OFF -DBUILD_MAN_DOCS=OFF -DBUILD_QTHELP_DOCS=OFF`, then `cmake --build` and `cmake --install`. Installed: 6.32.0 into `~/.local/share/ECM`.
  - Configure with `-DCMAKE_PREFIX_PATH=$HOME/.local` so cmake finds ECM.
- **System packages for the app** (Arch names, all installed on the development computer): `qt6-base`, `qt6-declarative`, `qt6-svg`, `qt6-imageformats` (the bots' mascots are WebP), `kirigami`, `kirigami-addons`, `qqc2-desktop-style`, `kstatusnotifieritem`, `kglobalaccel`, `knotifications`, `kdbusaddons`, `layer-shell-qt`, `ninja`.
- **The app:** `cd linux/app && cmake -S . -B build -G Ninja -DCMAKE_PREFIX_PATH=$HOME/.local && cmake --build build && (cd build && ctest)`. A build from the source tree finds the engine in `engine/.build/{release,debug}`, Inter in `mac/resources/Fonts` and the strings in `mac/resources`. Tests on 2026-12-13: `tst_bridge` 12, `tst_qml` 8 (QML tests run with `-platform offscreen`).
- **Secret Service tests** need the session bus. Over SSH: `DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus swift test`.

## OrcaLink on Linux

Details in `mac/docs/orcalink.md` ("Linux"). In short:

- **Transport:** SwiftNIO's WebSocket client behind OrcaLink's `SocketTransport`. Foundation's `URLSessionWebSocketTask` reported Orca's close code 4001 as 1003 and failed pings, so it was not used.
- **libsodium:** the system library through a `systemLibrary` target (`CSodium`); swift-crypto replaces CryptoKit and zlib replaces Compression.
- **Secret Service:** pairings live in whatever serves `org.freedesktop.secrets` (gnome-keyring or KWallet; gnome-keyring on the development computer). Items: schema and `service` attribute `dev.hfps.agent-board.link`, `account` = `board:local` or `board:<environment id>`, label `Orca Agents link: <account>`. No session bus means a clear error, never a file.
- **Orca paths:** the CLI is `~/.config/orca/linux-orca-cli-shim/orca` (then `/usr/local/bin/orca`), the runtime metadata `~/.config/orca/orca-runtime.json` (`$XDG_CONFIG_HOME` respected), resolved at run time by `OrcaCLI`.
- **Inside a Flatpak** (`/.flatpak-info`), `HostSpawn` (`AgentBoardCore`, Linux only) runs every child process on the host with `flatpak-spawn --host`: the Orca CLI, `ssh`, `gh`, `/bin/sh` for the uncommitted check, `sqlite3`. It also checks the host for the CLI and `gh`, and reads Orca's folder from the host's config folder (`$HOST_XDG_CONFIG_HOME`, else `~/.config`), not the sandbox's.
- **Paired from this machine (kept for the Linux app):** `board:local` (this machine's Orca, `ws://127.0.0.1:6768`), `board:<environment id>` (the Mac Mini, over Tailscale), `board:<environment id>` (Winboat, over Tailscale) and `board:<environment id>` (the MacBook Air), see "Machines on the development computer". Orca lists the devices as `Runtime <date>`; the name cannot be set from the client.

## The engine

`agent-board-engine` is the whole Linux board without a window. `engine/docs/engine-protocol.md` is its contract with the interface.

- **Layout:** `engine/Sources/EngineKit` (testable) and `Sources/agent-board-engine` (the executable).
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

### Machines on the development computer

The Linux board shows the same machines as the Mac board, each from the other side:

| Mac board (on the Mac Mini) | Linux board (on the development computer) | OrcaLink account here |
|---|---|---|
| Local (the Mac Mini) | Mac Mini | `board:<environment id>` |
| CachyOS | Local | `board:local` |
| Winboat | Winboat | `board:<environment id>` |
| (not paired on the Mac board) | MacBook Air | `board:<environment id>` |

- **Winboat** was not in this machine's `orca environment list`. The engine's `machines.add` added it on 2026-12-13: `orca pair --address <its Tailscale address>` over SSH as `<user>@<its Tailscale address>` (this machine's `~/.ssh/id_ed25519.pub` is in Winboat's `C:\ProgramData\ssh\administrators_authorized_keys`), `orca environment add --name Winboat`, then the OrcaLink pairing.
- **MacBook Air** was added the same way on 2026-12-13: `machines.add` with name `MacBook Air` and an SSH login to its Tailscale address (its own environment, OrcaLink account `board:<environment id>`). Its `/usr/local/bin/orca` is a root-only symlink this login cannot follow; pairing over SSH tries the app bundle first and skips a CLI that does not answer `--version` (`PairingRunner.remoteCandidates`).
- **`Mac` (`ws://127.0.0.1:42559`)** is not a machine. It is an orcad runtime (headless Orca 0.1.0) that this machine's Orca deployed over SSH to the Mac Mini for SSH workspaces (`orcadDeployment`, SSH target `Mac`, the Mac Mini over Tailscale), listening on the Mac Mini's `127.0.0.1:6768` and reached through an SSH tunnel on local port 42559. Its runtime (`95c79e12…`) is separate from the Mac Mini's Orca app (`d2e58fbe…`) and holds two idle workspaces (`tortola-ventures`, `writting-assistant`) with no agents. Core leaves environments with `orcadDeployment` out of the board (`isOrcadDeployment`); the engine lists them under `machines.hidden`. The environment itself is untouched.

### Parity with the Mac board

Checked on 2026-12-13 by running `--once` twice with the same Core rules: once normally (OrcaLink to the three machines), once with `AGENT_BOARD_NO_LINK=1` and Settings' CLI path set to a wrapper that runs the Mac Mini's own Orca CLI over SSH, which reads what the Mac board reads (the Mac Mini as Local, CachyOS, Winboat). Both gave 127 workspaces, 108 agents, needs you 0, running 1, unread 13, the same pill counts, and the same cards with the same status on every machine (floating workspace off in both, since it is per computer).


## The Plasma app

`agent-board` is the Linux board: a Plasma window, a tray item and a global quick switcher, on top of `agent-board-engine`.

| List (dark) | Projects (light) | Runs (dark) |
|---|---|---|
| ![](../linux/docs/screenshots/list-dark.png) | ![](../linux/docs/screenshots/projects-light.png) | ![](../linux/docs/screenshots/runs-dark.png) |

![The quick switcher](../linux/docs/screenshots/switcher-dark.png)

Demo data (`agent-board --demo`), on Plasma 6 (Wayland).

### Build from source

```sh
linux/install.sh
```

- **What it does:** builds the engine (`swift build -c release --static-swift-stdlib`, so it does not depend on the toolchain folder) and the app (cmake, Release), then installs, for this user, with no sudo:

  | Path | What |
  |---|---|
  | `~/.local/bin/agent-board` | the app |
  | `~/.local/libexec/agent-board/agent-board-engine` | the engine the app starts |
  | `~/.local/libexec/agent-board/agent-board-serve.sh` | starts the phone's engine, through `skv run` when skv has the Inbox's AI keys |
  | `~/.local/share/applications/dev.hfps.agent-board.desktop` | the menu entry (actions: Quick switcher, Settings) |
  | `~/.local/share/icons/hicolor/scalable/apps/dev.hfps.agent-board.svg` | the Mac app's icon |
  | `~/.local/share/knotifications6/agent-board.notifyrc` | the notification event (System Settings › Notifications › Orca Agents) |
  | `~/.local/share/agent-board/fonts`, `…/strings` | Inter and the shared `Localizable.strings` |
  | `~/.local/share/agent-board/skills` | the skill the engine keeps up to date at the bots that have it ([`bot-apps.md`](bot-apps.md#a-bot-of-another-computer)) |
  | `~/.config/autostart/dev.hfps.agent-board.desktop` | starts the tray at login (`agent-board --hidden`) |
  | `~/.local/share/agent-board/web`, `~/.config/systemd/user/agent-board-serve.service` | the board for the phone ([`phone.md`](phone.md)), off until `engine/phone-setup.sh` |

- **Update:** run it again. It rebuilds, reinstalls and restarts a running board.
- **Needs:** `swift` (swiftly), `cmake` and ECM in `~/.local`, and the system packages above (see "Building on Linux").

### Releasing

For the maintainer. One tag, `agent-board-v<version>`, carries the Mac DMG and the Linux files.

1. **Version**, the same as the Mac app: `project(agent-board VERSION …)` in `linux/app/CMakeLists.txt`, `ENGINE_VERSION` in `engine/Sources/EngineKit/Engine.swift`, `pkgver` in `linux/packaging/PKGBUILD`, and a `<release>` in `linux/app/data/dev.hfps.agent-board.metainfo.xml`.
2. **Tag** the commit `agent-board-v<version>` and push the tag.
3. **Build:** `linux/packaging/release.sh` (or `release.sh <ref>`; with no argument it builds the tag of the version in CMakeLists, or HEAD when that tag does not exist). Per user, no sudo; it needs git, Docker, Flatpak with the Flathub remote, and curl. Everything is built from the source tarball of that ref, and lands in `linux/dist/` (git-ignored):
   - `orca-agents-<version>.tar.gz`: `git archive` of the ref;
   - the engine: `swift build -c release --static-swift-stdlib` in the `swift:6.4.3-noble` image (`linux/packaging/build-engine.sh`), with libsodium linked statically, so it needs only glibc 2.38+, libsecret, GLib and zlib;
   - `Orca-Agents-<version>-x86_64.flatpak`: `linux/packaging/flatpak/dev.hfps.agent-board.yml` on KDE's runtime 6.11, with layer-shell-qt and the app built from the tarball and that engine added; `flatpak-builder`, or `org.flatpak.Builder` from Flathub (installed per user when missing);
   - `Orca-Agents-<version>-x86_64.AppImage`: the app built on Ubuntu 24.04 with Qt 6 and KF6 from KDE neon (`linux/packaging/appimage/Dockerfile`), packed with linuxdeploy and its Qt plugin (`build-appimage.sh`);
   - `PKGBUILD` with the tarball's checksum, and `SHA256SUMS`.

   Downloads and build state go to `~/.cache/agent-board-release`. `UBUNTU_MIRROR=http://<mirror>/ubuntu` picks a closer Ubuntu mirror for the container builds; `JOBS` sets the parallel jobs and the containers' CPUs (default 6).
4. **Check** on other distros: `linux/packaging/smoke-test.sh` runs both packages in Ubuntu 24.04 and Fedora 43 containers (libraries resolved, the engine's `hello`, the app starting its engine offscreen).
5. **Publish:** attach the files to the GitHub release of the tag, with the Mac DMG and its checksum:

   ```sh
   gh release upload agent-board-v<version> linux/dist/*
   ```

### Using it

- **Start:** from the menu (Orca Agents), or `agent-board`. At login the autostart entry starts it in the tray. One board runs per session: starting it again shows the running one.
- **The window:** a normal Plasma window (KWin draws its frame). It remembers its size; Wayland does not let apps place their windows, so KWin decides where it opens (a KWin window rule can pin it). Closing it keeps the tray running; Quit (tray menu, the settings menu or Ctrl+Q) exits.
- **Header:** the profile picker (All, a profile, or **No profile · N** while something is in none), the view control (List, Projects, Tree, Runs), the machines chip (every machine's health in one dot; a click picks one machine or All machines), and the settings menu (Card elements, Settings…, Refresh, Zoom, Quick switcher, Quit).
- **Pills:** icon and count, the name on hover. A click on Recent turns it on or off; right-click picks its period and turns it on. Settings › Board › Recent period only sets the period.
- **Cards:** a click opens the agent on its chat tab in this computer's Orca window, also for paired servers, and brings Orca to the front (Settings › Board › Bring Orca to the front). Right-click (or ⋯) for Open in Orca, Reply…, Rename…, Copy Orca session id, Mark workspace as read, Copy workspace path and Profiles ▸.
- **In no profile:** while there is at least one profile, a small dashed folder marks a project or bot that is in none, on its cards, on a project's and a bot's header and on a Run's tasks. A click offers the profiles; once filed, the mark goes, here and on the phones. **No profile** in the picker shows only those, with the ones the view, pills, search or machine hide listed at the end (Not shown in this view); after the last one the board says so and offers Back to All. The next start shows All. A folder that gains a Git remote stays in its profiles.

  | The mark | The picker | Filing |
  |---|---|---|
  | ![](../linux/docs/screenshots/no-profile-board.png) | ![](../linux/docs/screenshots/no-profile-picker.png) | ![](../linux/docs/screenshots/no-profile-file.png) |
- **Replies:** a chat card takes a typed reply (`orca agent send`, never `--now`, so a busy chat queues it):
  - Space on the selected card, Reply… in its menu, or the quiet Reply button on a finished, unread chat opens the reply field inside the card. Enter sends, Shift+Enter adds a line, Esc cancels. The text stays while the card scrolls away or the board refreshes.
  - After a send the card shows "Sent 14:32" for a short while, or "Queued 14:32" while the message waits behind a running turn or a prompt.
  - A chat waiting on a prompt (a question or a permission) keeps "Answer in Orca", which opens it; its reply field says the message will queue.
  - A failed send keeps the text with the error; a lost answer offers Retry, which never sends twice. A reply whose chat left the board stays in a banner above the cards (Copy text, Discard).
  - **Suggested replies:** Orca's suggestion for a chat shows as a quiet "↳" line on its card; a click opens the reply field with it, selected, so typing replaces it. In an empty reply field it is ghost text, and Tab takes it. Nothing is sent until Enter or Send. They need the chat's machine on OrcaLink with an Orca that offers them; Settings › Connection says which machines give them. Always on, as on the Mac.
- **Close merged worktrees:** "Close N merged" above the cards (also Close Merged Worktrees… in the settings menu, and Close worktree… in a workspace header's menu) opens a dialog with every worktree whose linked pull requests are all merged and that has no uncommitted changes, all checked, and the ones that can't be verified, unchecked with the reason. Close runs `orca worktree rm --force` on each checked one, after reading Orca and checking for uncommitted changes again; anything that changed is skipped. The uncommitted check runs `git status --porcelain` locally, or over `ssh -o BatchMode=yes` with this computer's keys for a paired server; a Windows machine can't be checked.
- **Tray:** the glyph with a badge counting the agents that need you. Left click: the quick switcher on the first agent that needs you, or the board when none does. Middle click: the board. Right-click: Show Orca Agents, Quick switcher, Settings…, Quit.
- **Quick switcher:** Meta+Space by default (Alt+Space when Meta+Space is taken), from any app. Change it in System Settings › Keyboard › Shortcuts › Orca Agents › Quick switcher. Type to find agents, projects and workspaces; Enter opens; Ctrl+Enter also brings Orca to the front; Ctrl+C copies the Orca session id; Ctrl+Alt+C copies the workspace path; Esc or a click elsewhere closes it.
- **Notifications:** off by default. Settings › Quick switcher › Notify when an agent needs you turns them on; clicking one opens the switcher on that agent.
- **Theme:** Plasma draws the window frames, menus, dialogs and Settings, and its colour scheme picks light or dark. The board itself keeps the Orca Agents design (Orca's colours, Inter). Settings › Appearance can force the board light or dark.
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
| Space | board | reply to the selected chat |
| Enter, Shift+Enter, Tab, Esc | reply field | send, new line, take the suggestion, cancel |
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
| `agent-board --intent '<json>'` | send one engine intent (`engine/docs/engine-protocol.md`) to the running board |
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

The Flatpak keeps its own copies under `~/.var/app/dev.hfps.agent-board/` (`config/agent-board`, `.local/state/agent-board`, `cache/agent-board`).

### The board for the phone

The same computer can serve the board to a phone over Tailscale: `agent-board-engine --serve`, a user service next
to the app, with the PWA in `web/`. `linux/install.sh` installs it; `engine/phone-setup.sh` turns it on. See
[`docs/phone.md`](phone.md).

### Uninstall

The Flatpak and the AppImage: see "Install". A source install:

```sh
pkill -x agent-board
rm -f ~/.local/bin/agent-board ~/.config/autostart/dev.hfps.agent-board.desktop \
      ~/.local/share/applications/dev.hfps.agent-board.desktop \
      ~/.local/share/icons/hicolor/scalable/apps/dev.hfps.agent-board.svg \
      ~/.local/share/knotifications6/agent-board.notifyrc
systemctl --user disable --now agent-board-serve 2>/dev/null; rm -f ~/.config/systemd/user/agent-board-serve.service
rm -rf ~/.local/libexec/agent-board ~/.local/share/agent-board
# Also the settings, the log and the cache:
rm -rf ~/.config/agent-board ~/.local/state/agent-board ~/.cache/agent-board
```

The OrcaLink pairings stay in the Secret Service and on each machine; unpair them first in Settings › Connection to revoke them. The shortcut leaves System Settings once the app is gone (or remove it there).

### Not on Linux

- **Window position:** Wayland lets only KWin place windows; the size is remembered.
- **Pull request states** need `gh` signed in on this computer (`gh auth login`); signed out, PRs show as their plain number.
