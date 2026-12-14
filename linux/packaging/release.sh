#!/bin/sh
# Builds the Linux release of Orca Agents into linux/dist/ (git-ignored), from one git ref (default: the tag
# agent-board-v<version> when it exists, else HEAD), all per user, no sudo:
#   orca-agents-<version>.tar.gz           the source tarball (git archive of the ref); everything below is built from it
#   Orca-Agents-<version>-x86_64.flatpak   single-file Flatpak bundle (KDE runtime from Flathub)
#   Orca-Agents-<version>-x86_64.AppImage  Qt 6, KF6 and the QML modules inside
#   PKGBUILD                               for Arch, with the tarball's checksum
#   SHA256SUMS
# Needs: git, docker, flatpak with the flathub remote (per user), curl. flatpak-builder, or else org.flatpak.Builder
# from Flathub, which this script installs per user. Downloads go to ~/.cache/agent-board-release.
# UBUNTU_MIRROR=http://<mirror>/ubuntu picks a closer Ubuntu mirror for the container builds.
#
#   linux/packaging/release.sh [ref]
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
version=$(sed -n 's/^project(agent-board VERSION \([0-9.]*\).*/\1/p' "$root/linux/app/CMakeLists.txt")
tag="agent-board-v$version"
ref=${1:-$(git -C "$root" rev-parse -q --verify "refs/tags/$tag" >/dev/null && echo "$tag" || echo HEAD)}
jobs=${JOBS:-6}
limits="--cpus=$jobs --memory=8g"
dist="$root/linux/dist"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/agent-board-release"
work="$cache/work"
src="orca-agents-$version.tar.gz"

echo "==> Orca Agents $version from $ref ($(git -C "$root" rev-parse --short "$ref"))"
rm -rf "$work"
mkdir -p "$dist" "$work/out" "$cache/swiftpm"

echo "==> source tarball"
git -C "$root" archive --prefix="orca-agents-$version/" -o "$dist/$src" "$ref"
cp "$dist/$src" "$work/agent-board-src.tar.gz"

echo "==> engine (Swift 6.4.3 on Ubuntu 24.04, static Swift runtime and libsodium)"
docker build -q --build-arg UBUNTU_MIRROR="${UBUNTU_MIRROR:-}" -t agent-board-engine-build -f "$here/engine.Dockerfile" "$here" >/dev/null
docker run --rm $limits -e JOBS="$jobs" -e OWNER="$(id -u):$(id -g)" \
    -v "$work:/in:ro" -v "$work/out:/out" -v "$cache/swiftpm:/root/.cache/org.swift.swiftpm" \
    -v "$here/build-engine.sh:/build-engine.sh:ro" agent-board-engine-build sh /build-engine.sh

echo "==> Flatpak"
if command -v flatpak-builder >/dev/null; then
    builder=flatpak-builder
else
    flatpak info --user org.flatpak.Builder >/dev/null 2>&1 || flatpak install --user -y --noninteractive flathub org.flatpak.Builder
    builder="flatpak run org.flatpak.Builder"
fi
mkdir -p "$work/flatpak"
cp "$here/flatpak/dev.hfps.agent-board.yml" "$work/agent-board-src.tar.gz" "$work/out/agent-board-engine" "$work/flatpak/"
(cd "$work/flatpak" && nice $builder --user --install-deps-from=flathub --force-clean --disable-rofiles-fuse \
    --jobs="$jobs" --state-dir="$cache/flatpak-builder" --repo="$work/repo" build dev.hfps.agent-board.yml)
flatpak build-bundle --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo \
    "$work/repo" "$dist/Orca-Agents-$version-x86_64.flatpak" dev.hfps.agent-board

echo "==> AppImage (KDE neon, Ubuntu 24.04)"
docker build -q --build-arg UBUNTU_MIRROR="${UBUNTU_MIRROR:-}" -t agent-board-appimage "$here/appimage" >/dev/null
mkdir -p "$cache/appimage-tools"
docker run --rm $limits -e JOBS="$jobs" -e VERSION="$version" \
    -e OWNER="$(id -u):$(id -g)" -v "$work:/in:ro" -v "$dist:/out" -v "$cache/appimage-tools:/tools" \
    -v "$here/appimage/build-appimage.sh:/build-appimage.sh:ro" agent-board-appimage sh /build-appimage.sh

echo "==> PKGBUILD"
sum=$(sha256sum "$dist/$src" | cut -d' ' -f1)
sed -e "s/^pkgver=.*/pkgver=$version/" -e "s/^sha256sums=.*/sha256sums=('$sum')/" "$here/PKGBUILD" > "$dist/PKGBUILD"

echo "==> SHA256SUMS"
(cd "$dist" && sha256sum "$src" "Orca-Agents-$version-x86_64.flatpak" "Orca-Agents-$version-x86_64.AppImage" PKGBUILD > SHA256SUMS)
cat "$dist/SHA256SUMS"
