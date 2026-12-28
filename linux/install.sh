#!/bin/sh
# Builds agent-board-engine and the Plasma app and installs them for this user under ~/.local (no sudo):
#   ~/.local/bin/agent-board                              the app
#   ~/.local/libexec/agent-board/agent-board-engine       the engine it starts
#   ~/.local/share/applications/dev.hfps.agent-board.desktop, the icon, the notifyrc, fonts and strings
#   ~/.config/autostart/dev.hfps.agent-board.desktop      starts the tray at login (--hidden)
#   ~/.local/share/agent-board/web, ~/.config/systemd/user/agent-board-serve.service   the board for the phone
#     (docs/phone.md; engine/phone-setup.sh turns it on once)
#   ~/.local/share/agent-board/skills                     the skill it keeps up to date at the bots that have it (docs/bot-apps.md)
#   ~/.local/share/agent-board/android                    the Android app it offers, when built here (android/README.md)
# Re-running it updates the install and restarts a running board. Needs: swift (swiftly), cmake and ECM in ~/.local
# (docs/linux.md, "Building on Linux"), Qt 6, Kirigami and the KDE Frameworks listed there.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
prefix=${PREFIX:-$HOME/.local}
jobs=${JOBS:-6}
export PATH="$HOME/.local/bin:$PATH"
[ -f "$HOME/.local/share/swiftly/env.sh" ] && . "$HOME/.local/share/swiftly/env.sh"

for tool in swift cmake; do
    command -v "$tool" >/dev/null || { echo "install.sh: $tool not found (see docs/linux.md)" >&2; exit 1; }
done

echo "==> engine (swift build -c release, static Swift runtime)"
(cd "$root/engine" && nice swift build -c release --static-swift-stdlib -j "$jobs")

echo "==> app (cmake)"
build="$here/app/build-release"
cmake -S "$here/app" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF \
      -DCMAKE_PREFIX_PATH="$prefix" -DCMAKE_INSTALL_PREFIX="$prefix" >/dev/null
nice cmake --build "$build" -j "$jobs"

echo "==> install into $prefix"
cmake --install "$build" >/dev/null
install -Dm755 "$root/engine/.build/release/agent-board-engine" "$prefix/libexec/agent-board/agent-board-engine"
strip "$prefix/libexec/agent-board/agent-board-engine" 2>/dev/null || true
install -Dm755 "$root/engine/agent-board-serve.sh" "$prefix/libexec/agent-board/agent-board-serve.sh"

# The board for the phone: its files and its user service (enabled by engine/phone-setup.sh, restarted here when on).
rm -rf "$prefix/share/agent-board/web"
mkdir -p "$prefix/share/agent-board"
cp -RL "$root/web" "$prefix/share/agent-board/web"
rm -f "$prefix/share/agent-board/web/"*.test.mjs
# The skill the engine keeps up to date at the bots that have it.
rm -rf "$prefix/share/agent-board/skills"
cp -RL "$root/skills" "$prefix/share/agent-board/skills"
# The Android app, for the computer to offer to phones, when android/scripts/build.sh made a signed one here.
if [ -f "$root/android/dist/app.json" ]; then
    install -Dm644 "$root/android/dist/orca-agents.apk" "$prefix/share/agent-board/android/orca-agents.apk"
    install -Dm644 "$root/android/dist/app.json" "$prefix/share/agent-board/android/app.json"
fi
units="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
mkdir -p "$units"
sed "s|@PREFIX@|$prefix|" "$here/app/data/agent-board-serve.service" > "$units/agent-board-serve.service"
if command -v systemctl >/dev/null && systemctl --user is-enabled -q agent-board-serve.service 2>/dev/null; then
    systemctl --user daemon-reload && systemctl --user restart agent-board-serve.service && echo "==> restarted the board for the phone"
fi

# Autostart: the tray at login, without the window.
autostart="${XDG_CONFIG_HOME:-$HOME/.config}/autostart"
mkdir -p "$autostart"
sed -e "s|^Exec=agent-board$|Exec=$prefix/bin/agent-board --hidden|" -e '/^Actions=/d' -e '/^\[Desktop Action/,$d' \
    "$here/app/data/dev.hfps.agent-board.desktop" > "$autostart/dev.hfps.agent-board.desktop"
echo "X-KDE-autostart-phase=2" >> "$autostart/dev.hfps.agent-board.desktop"

# Menus and the icon: refresh the caches when the tools are there.
command -v update-desktop-database >/dev/null && update-desktop-database -q "$prefix/share/applications" || true
command -v kbuildsycoca6 >/dev/null && kbuildsycoca6 >/dev/null 2>&1 || true
touch "$prefix/share/icons/hicolor" 2>/dev/null || true

case ":$PATH:" in *":$prefix/bin:"*) ;; *) echo "note: $prefix/bin is not on your PATH" ;; esac

# A running board is replaced by the new build (its engine stops with it).
if pgrep -x agent-board >/dev/null 2>&1; then
    echo "==> restarting the running board"
    pkill -x agent-board || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x agent-board >/dev/null || break; sleep 0.3; done
    if [ -z "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ] && command -v systemd-run >/dev/null; then
        # Over SSH there is no display here: the user manager starts it in the Plasma session's environment.
        systemd-run --user --quiet --collect "$prefix/bin/agent-board" --hidden
    else
        nohup "$prefix/bin/agent-board" --hidden >/dev/null 2>&1 &
    fi
fi
echo "Orca Agents $("$prefix/libexec/agent-board/agent-board-engine" --version) installed. Start it from the menu, or: agent-board"
