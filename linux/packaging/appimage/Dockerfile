# The AppImage's build environment: Ubuntu 24.04 (glibc 2.39, so the AppImage runs on 24.04 and anything newer) with
# Qt 6 and KDE Frameworks 6 from KDE neon. release.sh builds it and runs build-appimage.sh in it.
FROM ubuntu:24.04
ARG UBUNTU_MIRROR=
ENV DEBIAN_FRONTEND=noninteractive
RUN if [ -n "$UBUNTU_MIRROR" ]; then sed -i -E "s#http://(archive|security).ubuntu.com/ubuntu#$UBUNTU_MIRROR#" /etc/apt/sources.list.d/ubuntu.sources; fi \
 && apt-get update -qq && apt-get install -y -qq --no-install-recommends ca-certificates curl gpg >/dev/null \
 && curl -fsSL https://archive.neon.kde.org/public.key | gpg --dearmor -o /usr/share/keyrings/neon.gpg \
 && echo "deb [signed-by=/usr/share/keyrings/neon.gpg] https://archive.neon.kde.org/user noble main" > /etc/apt/sources.list.d/neon.list \
 && apt-get update -qq && apt-get install -y -qq --no-install-recommends \
      build-essential cmake ninja-build pkg-config file patchelf desktop-file-utils binutils squashfs-tools zsync \
      qt6-base-dev qt6-declarative-dev qt6-svg-dev qt6-imageformats qt6-wayland qt6-wayland-dev qt6-tools-dev-tools \
      kf6-extra-cmake-modules kf6-kirigami-dev kf6-kstatusnotifieritem-dev kf6-kglobalaccel-dev \
      kf6-knotifications-dev kf6-kdbusaddons-dev kf6-kirigami-addons-dev kf6-qqc2-desktop-style layer-shell-qt \
      libsecret-1-0 >/dev/null \
 && rm -rf /var/lib/apt/lists/*
