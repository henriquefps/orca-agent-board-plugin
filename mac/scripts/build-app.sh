#!/usr/bin/env bash
# Builds "Agent Board.app" from the SwiftPM package: no Xcode project to edit.
# Signing, first found wins:
#   1. a "Developer ID Application" identity (matched by that prefix; AGENTBOARD_SIGN_IDENTITY overrides). It has a
#      Team ID, so the Keychain items the app saves (its OrcaLink pairings) are pinned to the team and every later
#      build reads them without a prompt;
#   2. the local identity "Agent Board Local Signing" (scripts/make-signing-identity.sh), with a warning: no Team ID,
#      so macOS pins Keychain items to one build's code hash and each new build asks for access again;
#   3. ad-hoc, with the same warning.
# --release (used by scripts/release.sh): Developer ID only, hardened runtime and a secure timestamp, as notarization
# requires. The app needs no hardened runtime entitlements: Keychain, network, subprocesses (orca, gh, ssh, git,
# aerospace), the global hotkey and notifications all work without one.
#   mac/scripts/build-app.sh [--debug] [--release] [--out <dir>]      -> <dir>/Agent Board.app (default mac/build)
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=release; OUT=build; VERSION=0.11.0; SIGN_OPTS=(--timestamp=none)
while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug) CONFIG=debug ;;
    --out) OUT="$2"; shift ;;
    --release) SIGN_OPTS=(--options runtime --timestamp) ;;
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
LOCAL_IDENTITY="Agent Board Local Signing"
IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
IDENTITY="${AGENTBOARD_SIGN_IDENTITY:-$(printf '%s\n' "$IDENTITIES" | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n1)}"
if [[ "${SIGN_OPTS[0]}" == --options && "$IDENTITY" != "Developer ID Application: "* ]]; then
  echo "error: --release needs a \"Developer ID Application\" identity in the login keychain (found: ${IDENTITY:-none})" >&2
  exit 1
fi
if [[ -n "$IDENTITY" ]]; then
  codesign --force --sign "$IDENTITY" "${SIGN_OPTS[@]}" -i dev.hfps.agent-board "$APP" >/dev/null
  SIGNED="signed with \"$IDENTITY\""
elif printf '%s\n' "$IDENTITIES" | grep -q "\"$LOCAL_IDENTITY\""; then
  echo "warning: no Developer ID Application identity; signing with \"$LOCAL_IDENTITY\" (no Team ID): each new build" >&2
  echo "warning: will ask once for Keychain access to the saved pairings" >&2
  codesign --force --sign "$LOCAL_IDENTITY" "${SIGN_OPTS[@]}" -i dev.hfps.agent-board "$APP" >/dev/null
  SIGNED="signed with \"$LOCAL_IDENTITY\""
else
  echo "warning: no signing identity; ad-hoc signing, so each new build asks for Keychain access to its pairings" >&2
  codesign --force --sign - "${SIGN_OPTS[@]}" -i dev.hfps.agent-board "$APP" >/dev/null
  SIGNED="ad-hoc signed"
fi
echo "Built $APP ($CONFIG, $VERSION, $SIGNED)"
