#!/bin/sh
# Runs inside the agent-board-appimage container (Dockerfile here; release.sh): builds the app from the source
# tarball /in/agent-board-src.tar.gz, adds the engine /in/out/agent-board-engine, and packs Qt 6, KF6 and the QML
# modules with linuxdeploy and its Qt plugin into /out/Orca-Agents-$VERSION-x86_64.AppImage.
# linuxdeploy's tools are downloaded once into /tools (release.sh mounts its cache there).
set -eu
: "${VERSION:?}"
export APPIMAGE_EXTRACT_AND_RUN=1

for t in linuxdeploy-x86_64.AppImage linuxdeploy-plugin-qt-x86_64.AppImage; do
    case $t in linuxdeploy-x86_64*) repo=linuxdeploy ;; *) repo=linuxdeploy-plugin-qt ;; esac
    [ -x "/tools/$t" ] || { curl -fsSL -o "/tools/$t" "https://github.com/linuxdeploy/$repo/releases/download/continuous/$t"; chmod +x "/tools/$t"; }
done
export PATH="/tools:$PATH"

mkdir -p /src && tar -xzf /in/agent-board-src.tar.gz -C /src --strip-components=1
cmake -S /src/linux/app -B /build -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF -DCMAKE_INSTALL_PREFIX=/usr
cmake --build /build -j "${JOBS:-6}"
app=/AppDir
DESTDIR=$app cmake --install /build
install -Dm755 /in/out/agent-board-engine $app/usr/libexec/agent-board/agent-board-engine
patchelf --set-rpath '$ORIGIN/../../lib' $app/usr/libexec/agent-board/agent-board-engine  # the bundled libsecret, GLib

# Plugins the Qt plugin does not pick up by itself: Kirigami's platform plugins, the KDE notification and
# global-shortcut helpers, and Wayland's shell integrations (layer-shell for the quick switcher).
qt=$(qmake6 -query QT_INSTALL_PLUGINS)
mkdir -p $app/usr/plugins
for d in kf6/kirigami wayland-shell-integration wayland-decoration-client wayland-graphics-integration-client; do
    [ -d "$qt/$d" ] && mkdir -p "$app/usr/plugins/$(dirname $d)" && cp -a "$qt/$d" "$app/usr/plugins/$d"
done

# AppRun execs the app through a symlink, where Qt does not find usr/bin/qt.conf: name the plugins and QML here.
# Data from the AppImage first (the notification event, icons), then the system's.
mkdir -p $app/apprun-hooks
cat > $app/apprun-hooks/agent-board.sh <<'EOF'
export QT_PLUGIN_PATH="$this_dir/usr/plugins" QML_IMPORT_PATH="$this_dir/usr/qml"
export XDG_DATA_DIRS="$this_dir/usr/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
EOF

# The QML the app imports, plus org.kde.desktop: the Controls style main() picks, which no QML file imports.
export QML_SOURCES_PATHS="/src/linux/app/qml:$(qmake6 -query QT_INSTALL_QML)/org/kde/desktop"
# Wayland and X11 come with the Qt plugin; offscreen too, for headless runs and the smoke test.
export EXTRA_PLATFORM_PLUGINS="libqwayland.so;libqoffscreen.so"
[ -e "$qt/platforms/libqwayland-egl.so" ] && EXTRA_PLATFORM_PLUGINS="libqwayland-egl.so;libqwayland-generic.so;libqoffscreen.so"
export EXTRA_QT_MODULES="waylandclient;svg"
export LDAI_OUTPUT="/out/Orca-Agents-$VERSION-x86_64.AppImage"
export LINUXDEPLOY_OUTPUT_VERSION="$VERSION"
cd /tmp
linuxdeploy-x86_64.AppImage --appdir $app \
    -d $app/usr/share/applications/dev.hfps.agent-board.desktop \
    -i $app/usr/share/icons/hicolor/scalable/apps/dev.hfps.agent-board.svg \
    -e $app/usr/bin/agent-board -e $app/usr/libexec/agent-board/agent-board-engine \
    $(find $app/usr/plugins -name '*.so' -printf '-l %p ' 2>/dev/null | sed 's/-l /--deploy-deps-only=/g') \
    --plugin qt --output appimage
chown "${OWNER:-0:0}" "$LDAI_OUTPUT"
ls -la "$LDAI_OUTPUT"
