# The engine's build environment (release.sh): Swift on Ubuntu 24.04 with the libraries the engine links. Only
# libsodium's static archive is left for the linker, so the engine carries libsodium inside.
FROM swift:6.4.3-noble
ARG UBUNTU_MIRROR=
RUN if [ -n "$UBUNTU_MIRROR" ]; then sed -i -E "s#http://(archive|security).ubuntu.com/ubuntu#$UBUNTU_MIRROR#" /etc/apt/sources.list.d/ubuntu.sources; fi \
 && apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      libsodium-dev libsecret-1-dev zlib1g-dev pkg-config binutils >/dev/null \
 && rm -f /usr/lib/x86_64-linux-gnu/libsodium.so && rm -rf /var/lib/apt/lists/*
