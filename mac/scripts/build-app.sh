#!/usr/bin/env bash
# Builds "Agent Board.app" from the SwiftPM package: no Xcode project to edit.
# Signed with the local identity "Agent Board Local Signing" when it exists (scripts/make-signing-identity.sh, once),
# so every build keeps the same designated requirement and the Keychain items the app saved (its OrcaLink pairings)
# stay readable after an update. Without it the build is ad-hoc signed and warns: each update then asks for Keychain
# access again. Never uses Apple Developer identities. Notarization is done separately.
#   mac/scripts/build-app.sh [--debug] [--out <dir>]      -> <dir>/Agent Board.app (default mac/build)
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=release; OUT=build; VERSION=0.8.0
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
IDENTITY="Agent Board Local Signing"
if security find-identity -p codesigning 2>/dev/null | grep -q "\"$IDENTITY\""; then
  codesign --force --sign "$IDENTITY" --timestamp=none -i dev.hfps.agent-board "$APP" >/dev/null
  SIGNED="signed with \"$IDENTITY\""
else
  echo "warning: no \"$IDENTITY\" in the keychain (run scripts/make-signing-identity.sh once); ad-hoc signing, so" >&2
  echo "warning: the app will ask for Keychain access to its pairings after every update" >&2
  codesign --force --sign - --timestamp=none -i dev.hfps.agent-board "$APP" >/dev/null
  SIGNED="ad-hoc signed"
fi
echo "Built $APP ($CONFIG, $VERSION, $SIGNED)"
