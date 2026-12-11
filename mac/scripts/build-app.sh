#!/usr/bin/env bash
# Builds "Agent Board.app" from the SwiftPM package: no Xcode project to edit.
# Ad-hoc signed (development). Notarization is done separately, in a Terminal with the keychain unlocked.
#   mac/scripts/build-app.sh [--debug] [--out <dir>]      -> <dir>/Agent Board.app (default mac/build)
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=release; OUT=build; VERSION=0.5.0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug) CONFIG=debug ;;
    --out) OUT="$2"; shift ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/AgentBoard"
APP="$OUT/Agent Board.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AgentBoard"
mkdir -p "$APP/Contents/Resources/Fonts" && cp resources/Fonts/*.ttf resources/Fonts/*LICENSE* "$APP/Contents/Resources/Fonts/"
python3 scripts/gen-strings.py >/dev/null
for l in en pt-BR; do mkdir -p "$APP/Contents/Resources/$l.lproj"; cp "resources/$l.lproj/Localizable.strings" "$APP/Contents/Resources/$l.lproj/"; done
[[ -f resources/AppIcon.icns ]] && cp resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Agent Board</string>
  <key>CFBundleDisplayName</key><string>Agent Board</string>
  <key>CFBundleIdentifier</key><string>dev.hfps.agent-board</string>
  <key>CFBundleExecutable</key><string>AgentBoard</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>pt-BR</string></array>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSRequiresAquaSystemAppearance</key><false/>
</dict></plist>
PLIST
codesign --force --sign - --timestamp=none "$APP" >/dev/null
echo "Built $APP ($CONFIG)"
