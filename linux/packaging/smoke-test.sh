#!/bin/sh
# Smoke-tests the release in linux/dist/ on other distros, in Docker: Ubuntu 24.04 and Fedora 43.
# For each: the AppImage's libraries resolve (ldd), its engine answers `hello`, the app starts (offscreen, with a
# session bus) and starts its engine; the same for the Flatpak bundle, installed per user from Flathub's KDE runtime
# (kept in the Docker volume agent-board-flatpak between runs). The Flatpak needs a privileged container (bubblewrap).
# UBUNTU_MIRROR as in release.sh.
#
#   linux/packaging/smoke-test.sh [image...]      default: ubuntu:24.04 fedora:43
set -eu

here=$(cd "$(dirname "$0")" && pwd)
dist="$here/../dist"
version=$(sed -n 's/^project(agent-board VERSION \([0-9.]*\).*/\1/p' "$here/../app/CMakeLists.txt")
[ $# -gt 0 ] || set -- ubuntu:24.04 fedora:43

# A desktop's libraries (graphics, fonts, D-Bus, X11/Wayland clients) and Flatpak: a cached image per distro.
deps='
if command -v apt-get >/dev/null; then
    export DEBIAN_FRONTEND=noninteractive
    [ -n "$UBUNTU_MIRROR" ] && sed -i -E "s#http://(archive|security).ubuntu.com/ubuntu#$UBUNTU_MIRROR#" /etc/apt/sources.list.d/ubuntu.sources
    apt-get update -qq && apt-get install -y -qq --no-install-recommends flatpak dbus libgl1 libegl1 libfontconfig1 \
        libfreetype6 libx11-6 libx11-xcb1 libxkbcommon0 libxkbcommon-x11-0 libwayland-client0 libwayland-cursor0 \
        libwayland-egl1 libxcb-cursor0 libopengl0 libharfbuzz0b libsm6 libice6 ca-certificates file >/dev/null && rm -rf /var/lib/apt/lists/*
else
    dnf install -y -q flatpak dbus-daemon mesa-libGL mesa-libEGL fontconfig freetype libX11 libX11-xcb libxkbcommon \
        libxkbcommon-x11 libwayland-client libwayland-cursor libwayland-egl xcb-util-cursor libglvnd-opengl harfbuzz libSM libICE file findutils >/dev/null && dnf clean all
fi'

inner='
set -eu
. /etc/os-release; echo "== $PRETTY_NAME"

echo "-- AppImage"
cd /tmp && /dist/Orca-Agents-$V-x86_64.AppImage --appimage-extract >/dev/null && cd squashfs-root
missing=$(find usr -type f \( -name "*.so*" -o -perm -u+x \) -exec sh -c "file -b \"\$1\" | grep -q ELF && LD_LIBRARY_PATH=$PWD/usr/lib ldd \"\$1\" 2>/dev/null | grep \"not found\" | sed \"s|^|\$1: |\"" _ {} \; | sort -u)
[ -z "$missing" ] && echo "ldd: every library found" || { echo "ldd: missing"; echo "$missing"; exit 1; }
usr/libexec/agent-board/agent-board-engine </dev/null 2>/dev/null | head -1 | grep "\"type\":\"hello\"" | cut -c1-60
timeout 12 dbus-run-session -- env QT_QPA_PLATFORM=offscreen ./AppRun --hidden >/tmp/ai.log 2>&1 || true
grep -m1 "agent-board-engine $V started" /tmp/ai.log || { echo "app did not start its engine"; cat /tmp/ai.log; exit 1; }

echo "-- Flatpak"
mkdir -p /run/dbus && dbus-daemon --system --fork      # flatpak run needs a system bus
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak uninstall --user -y --noninteractive dev.hfps.agent-board >/dev/null 2>&1 || true
flatpak install --user -y --noninteractive /dist/Orca-Agents-$V-x86_64.flatpak >/dev/null
flatpak run --command=/app/libexec/agent-board/agent-board-engine dev.hfps.agent-board </dev/null 2>/dev/null | head -1 | grep "\"type\":\"hello\"" | cut -c1-60
timeout 12 dbus-run-session -- flatpak run --env=QT_QPA_PLATFORM=offscreen dev.hfps.agent-board --hidden >/tmp/fp.log 2>&1 || true
grep -m1 "agent-board-engine $V started" /tmp/fp.log || { echo "app did not start its engine"; cat /tmp/fp.log; exit 1; }
flatpak uninstall --user -y --noninteractive dev.hfps.agent-board >/dev/null
echo "ok"
'

ctx=$(mktemp -d)
trap 'rm -rf "$ctx"' EXIT
printf '%s\n' "$deps" > "$ctx/deps.sh"
for image in "$@"; do
    tag="agent-board-smoke:$(echo "$image" | tr ':/' '--')"
    printf 'FROM %s\nARG UBUNTU_MIRROR=\nCOPY deps.sh /deps.sh\nRUN sh -e /deps.sh\n' "$image" > "$ctx/Dockerfile"
    docker build -q --build-arg UBUNTU_MIRROR="${UBUNTU_MIRROR:-}" -t "$tag" "$ctx" >/dev/null
    docker run --rm --privileged --cpus=4 --memory=4g -e V="$version" -v "$(cd "$dist" && pwd):/dist:ro" \
        -v agent-board-flatpak:/root/.local/share/flatpak "$tag" sh -c "$inner"
done
