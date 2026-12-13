# Agent Board for Linux

The Agent Board as a native KDE Plasma app (Wayland first, on CachyOS): the board window, a tray item with the
needs-you count, a global quick switcher and notifications, with the Mac board's features: replies and suggested replies
from the cards, Close merged worktrees, profiles, rename. The user guide, the build and the design notes are in
[`docs/linux.md`](../docs/linux.md).

| Folder | What |
|---|---|
| `engine/` | `agent-board-engine`: the whole board without a window, in Swift on the shared targets; JSON lines over stdio ([`docs/engine-protocol.md`](docs/engine-protocol.md)) |
| `app/` | `agent-board`: C++, Qt 6, QML and Kirigami. `src/` holds the bridge (keyed models updated in place, intents, the engine process with restart) and the Plasma side (tray, global shortcut, notifications); `qml/` the board, the switcher and Settings |
| `app/tests/` | `tst_bridge` (C++) and `tst_qml` (QML against the engine's golden view models) |
| `install.sh` | builds both and installs them for this user under `~/.local`, with autostart |
| `packaging/PKGBUILD` | a system-wide package for later |

```sh
linux/install.sh                      # install or update for this user
agent-board                           # start it (or from the menu)
agent-board --demo                    # invented data, for screenshots
```

Development build and tests:

```sh
cd linux/engine && swift build && swift test
cd linux/app && cmake -S . -B build -G Ninja -DCMAKE_PREFIX_PATH=$HOME/.local && cmake --build build
cd build && ctest
```

`qml/Phosphor.js` is generated from the Mac app's icon list: `python3 linux/app/tools/gen-phosphor.py`.
