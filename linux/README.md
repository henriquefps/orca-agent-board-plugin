# Orca Agents for Linux

Orca Agents as a native KDE Plasma app (Wayland first, on CachyOS): the board window, a tray item with the
needs-you count, a global quick switcher and notifications, with the Mac board's features: replies and suggested replies
from the cards, Close merged worktrees, profiles, rename. The user guide, the build and the design notes are in
[`docs/linux.md`](../docs/linux.md).

## Install

From the GitHub release (`agent-board-v0.12.0`), on any distro:

```sh
flatpak install --user Orca-Agents-0.12.0-x86_64.flatpak && flatpak run dev.hfps.agent-board   # Flatpak
chmod +x Orca-Agents-0.12.0-x86_64.AppImage && ./Orca-Agents-0.12.0-x86_64.AppImage             # AppImage
makepkg -si                                                  # Arch: in a folder with the release's PKGBUILD
```

Details, autostart and other desktops than Plasma: [`docs/linux.md`](../docs/linux.md), "Install".

## Build from source

The app runs on [`engine/`](../engine/) (`agent-board-engine`: the whole board without a window, in Swift on the shared
targets, JSON lines over stdio: [`engine-protocol.md`](../engine/docs/engine-protocol.md)), which also serves the phone's
web app, [`web/`](../web/) ([`docs/phone.md`](../docs/phone.md)). In this folder:

| Folder | What |
|---|---|
| `app/` | `agent-board`: C++, Qt 6, QML and Kirigami. `src/` holds the bridge (keyed models updated in place, intents, the engine process with restart) and the Plasma side (tray, global shortcut, notifications); `qml/` the board, the switcher and Settings |
| `app/tests/` | `tst_bridge` (C++) and `tst_qml` (QML against the engine's golden view models) |
| `install.sh` | builds the engine and the app and installs them for this user under `~/.local`, with autostart and the phone's service |
| `phone-setup.sh` | turns the board for the phone on: the service's config, the service, `tailscale serve` |
| `packaging/` | the release: `release.sh` (Flatpak, AppImage, source tarball, PKGBUILD, checksums into `dist/`), `smoke-test.sh` (both packages on Ubuntu and Fedora in Docker), `flatpak/`, `appimage/`, `PKGBUILD` |

```sh
linux/install.sh                      # install or update for this user
agent-board                           # start it (or from the menu)
agent-board --demo                    # invented data, for screenshots
```

Development build and tests:

```sh
cd engine && swift build && swift test
cd linux/app && cmake -S . -B build -G Ninja -DCMAKE_PREFIX_PATH=$HOME/.local && cmake --build build
cd build && ctest
```

`linux/app/qml/Phosphor.js` and `web/phosphor.js` are generated from the Mac app's icons. To add one, append its name to
`mac/scripts/icons/icons.txt`, run the command at the top of that file, then `python3 linux/app/tools/gen-phosphor.py`.
`web/icons.test.mjs` and CI fail on a stale generated file or a name with no icon.

## Releasing

```sh
linux/packaging/release.sh            # builds the tag agent-board-v<version> into linux/dist/ (Docker, Flatpak, per user)
linux/packaging/smoke-test.sh         # Ubuntu 24.04 and Fedora 43 containers
gh release upload agent-board-v<version> linux/dist/*
```

The steps and what each build uses: [`docs/linux.md`](../docs/linux.md), "Releasing".
