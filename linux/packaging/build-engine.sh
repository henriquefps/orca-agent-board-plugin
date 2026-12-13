#!/bin/sh
# Runs inside the agent-board-engine-build image (engine.Dockerfile; release.sh): builds agent-board-engine from the
# source tarball /in/agent-board-src.tar.gz into /out, with the Swift runtime and libsodium linked statically, so it
# needs only glibc 2.38+, libsecret, GLib and zlib, which every Flatpak runtime and current distro has.
set -eu
mkdir -p /src && tar -xzf /in/agent-board-src.tar.gz -C /src --strip-components=1
cd /src/linux/engine
swift build -c release --static-swift-stdlib -j "${JOBS:-6}"
install -Dm755 .build/release/agent-board-engine /out/agent-board-engine
strip /out/agent-board-engine
chown "${OWNER:-0:0}" /out/agent-board-engine
/out/agent-board-engine --version
