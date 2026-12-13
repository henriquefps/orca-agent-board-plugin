#!/bin/sh
# Runs inside the swift:<version>-noble container (release.sh): builds agent-board-engine from the source tarball
# /in/agent-board-src.tar.gz into /out, with the Swift runtime and libsodium linked statically, so it needs only
# glibc 2.39+, libsecret, GLib and zlib, which every Flatpak runtime and current distro has.
set -eu
export DEBIAN_FRONTEND=noninteractive
[ -n "${UBUNTU_MIRROR:-}" ] && sed -i -E "s#http://(archive|security).ubuntu.com/ubuntu#$UBUNTU_MIRROR#" /etc/apt/sources.list.d/ubuntu.sources
apt-get update -qq
apt-get install -y -qq --no-install-recommends libsodium-dev libsecret-1-dev zlib1g-dev pkg-config binutils >/dev/null
# Only the static libsodium.a left for the linker.
rm -f /usr/lib/x86_64-linux-gnu/libsodium.so
mkdir -p /src && tar -xzf /in/agent-board-src.tar.gz -C /src --strip-components=1
cd /src/linux/engine
swift build -c release --static-swift-stdlib -j "${JOBS:-6}"
install -Dm755 .build/release/agent-board-engine /out/agent-board-engine
strip /out/agent-board-engine
chown "${OWNER:-0:0}" /out/agent-board-engine
/out/agent-board-engine --version
