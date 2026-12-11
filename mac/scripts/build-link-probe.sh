#!/bin/bash
# Builds the OrcaLink probe (agentboard-link) and signs it with a stable identity, so the Keychain items it
# creates stay readable after a rebuild without a "wants to use your confidential information" prompt.
# LINK_SIGN_IDENTITY overrides the identity; without one it falls back to ad-hoc signing (expect prompts).
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
swift build -c "$CONFIG" --product agentboard-link >&2
BIN=".build/$CONFIG/agentboard-link"
ID="${LINK_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')}"
if [ -n "$ID" ]; then
  codesign --force --sign "$ID" --timestamp=none -i dev.hfps.agent-board.link "$BIN" >&2
else
  echo "warning: no signing identity found; ad-hoc signing (the Keychain will prompt after each rebuild)" >&2
  codesign --force --sign - -i dev.hfps.agent-board.link "$BIN" >&2
fi
echo "$BIN"
