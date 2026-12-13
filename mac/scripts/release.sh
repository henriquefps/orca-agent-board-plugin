#!/usr/bin/env bash
# Builds the notarized release: dist/Agent-Board-<version>-mac.dmg and its .sha256. Run it in your own Terminal,
# with the login keychain unlocked (codesign and notarytool read it; over SSH it is locked).
#   1. build-app.sh --release: Developer ID, hardened runtime, secure timestamp;
#   2. notarize the app and staple it, so the copy dragged to /Applications opens offline too;
#   3. a DMG with the app and an /Applications link, signed, notarized and stapled;
#   4. check both with spctl and stapler.
# One-time setup: the notarytool keychain profile below (README, Releasing).
#   mac/scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."
PROFILE=agent-board-notary
VERSION="$(sed -n 's/.*VERSION=\([0-9.]*\).*/\1/p' scripts/build-app.sh | head -n1)"
DIST=dist; APP="$DIST/Agent Board.app"; DMG="$DIST/Agent-Board-$VERSION-mac.dmg"

if ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
  cat >&2 <<EOF
error: notarytool cannot use the keychain profile "$PROFILE" (missing, or the keychain is locked).
Store it once, in this Terminal:
  xcrun notarytool store-credentials $PROFILE --apple-id <apple id> --team-id Q38GR3BZZ2
It asks for an app-specific password: create one at https://account.apple.com (Sign-In and Security).
EOF
  exit 1
fi

notarize() {  # $1: file to submit; fails unless Apple accepts it, and prints Apple's log when it does not
  local out id
  out="$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait 2>&1)" || true
  echo "$out"
  id="$(sed -n 's/^ *id: \([0-9a-f-]*\).*/\1/p' <<<"$out" | head -n1)"
  # A dropped connection while waiting (e.g. HTTPClientError.connectTimeout) leaves the submission running at
  # Apple: wait for that same submission again rather than failing.
  for _ in 1 2 3 4 5 6; do
    grep -q -E "status: (Accepted|Invalid|Rejected)" <<<"$out" || [[ -z "$id" ]] && break
    sleep 10
    out="$(xcrun notarytool wait "$id" --keychain-profile "$PROFILE" 2>&1)" || true
    echo "$out"
  done
  grep -q "status: Accepted" <<<"$out" && return 0
  [[ -n "$id" ]] && xcrun notarytool log "$id" --keychain-profile "$PROFILE" >&2 || true
  echo "error: notarization of $1 was not accepted" >&2
  exit 1
}

rm -rf "$DIST" && mkdir -p "$DIST"
scripts/build-app.sh --release --out "$DIST"
IDENTITY="$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=\(Developer ID Application: .*\)/\1/p')"

echo "Notarizing the app…"
ditto -c -k --keepParent "$APP" "$DIST/app.zip"
notarize "$DIST/app.zip"
rm "$DIST/app.zip"
xcrun stapler staple "$APP"

echo "Packaging and notarizing the DMG…"
STAGE="$DIST/dmg"; mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Agent Board.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Agent Board" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
rm -rf "$STAGE"
codesign --force --sign "$IDENTITY" --timestamp "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"

echo "Checking…"
xcrun stapler validate "$APP"
xcrun stapler validate "$DMG"
spctl -a -vv -t exec "$APP"
spctl -a -vv -t install "$DMG"
(cd "$DIST" && shasum -a 256 "$(basename "$DMG")" | tee "$(basename "$DMG").sha256")
echo "Release ready: mac/$DMG"
