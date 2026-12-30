#!/bin/sh
# Builds the Android app (android/README.md):
#   android/scripts/build.sh          with a signing key: the APK the computer offers to phones, in android/dist
#                                     (orca-agents.apk and app.json); without one: a debug build, as CI makes it
#   android/scripts/build.sh debug    a debug build in any case
# ANDROID_KEYSTORE, ANDROID_KEYSTORE_PASSWORD and GOOGLE_SERVICES_JSON come from the environment, else from the skv group
# `orca-agents` when this computer has it. All may be absent. The unit tests and lint run first.
# The signed build also takes the bots' pictures from this computer's engine (scripts/icons.mjs).
set -eu
self=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")
if [ -z "${ANDROID_KEYSTORE:-}${GOOGLE_SERVICES_JSON:-}${ORCA_AGENTS_SKV:-}" ] && command -v skv >/dev/null && skv ls orca-agents >/dev/null 2>&1; then
    export ORCA_AGENTS_SKV=1
    exec skv run orca-agents -- "$self" "$@"
fi
unset FCM_SERVICE_ACCOUNT # the engine's, not the build's
cd "$(dirname "$self")/.."
gradle="nice ./gradlew --max-workers=${JOBS:-6} -q"
commits=$(git rev-list --count --full-history HEAD -- .)
[ "$commits" -gt 0 ] || commits=1
version=$commits
[ -n "${GOOGLE_SERVICES_JSON:-}" ] || echo "build.sh: no GOOGLE_SERVICES_JSON: notifications are off in this build"

# The bots' pictures as their windows' icons. A debug build has them only from an engine named in the environment.
rm -rf icons
signed=
[ "${1:-}" = debug ] || [ -z "${ANDROID_KEYSTORE:-}" ] || signed=1
if [ -n "$signed${AGENT_BOARD_PORT:-}" ]; then
    if command -v node >/dev/null; then node scripts/icons.mjs; else echo "build.sh: no node: no bot's icon in this build"; fi
fi

if [ -z "$signed" ]; then
    $gradle -PappVersion="$version" :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
    echo "debug build 1.0.$version: android/app/build/outputs/apk/debug/app-debug.apk"
    exit 0
fi
# A newer version than the last one built or offered here when a commit touched android/ or the icons changed, else the same;
# changes elsewhere never ask for a new APK.
icons=none
[ ! -f icons/AndroidManifest.xml ] || icons=$(cksum < icons/AndroidManifest.xml | tr ' ' -)
last=$(cat dist/app.json "${XDG_DATA_HOME:-$HOME/.local/share}/agent-board/android/app.json" \
    "$HOME/Library/Application Support/${AGENT_BOARD_NAME:-agent-board}/server/share/agent-board/android/app.json" 2>/dev/null |
    sed -n -e 's/.*"versionCode":\([0-9]*\).*"commits":\([0-9]*\),"icons":"\([^"]*\)".*/\1 \2 \3/p' -e t -e 's/.*"versionCode":\([0-9]*\).*/\1 \1 none/p' | sort -n | tail -n 1)
if [ -n "$last" ]; then
    set -- $last
    if [ "$commits" -eq "$2" ] && [ "$icons" = "$3" ]; then version=$1
    # An older checkout stays below what the phones have.
    elif [ "$commits" -ge "$2" ] && [ "$version" -le "$1" ]; then version=$(($1 + 1)); fi
fi
$gradle -PappVersion="$version" :app:testDebugUnitTest :app:lintDebug :app:assembleRelease
mkdir -p dist
cp app/build/outputs/apk/release/app-release.apk dist/orca-agents.apk
printf '{"versionCode":%s,"versionName":"1.0.%s","commits":%s,"icons":"%s"}\n' "$version" "$version" "$commits" "$icons" > dist/app.json
echo "1.0.$version: android/dist/orca-agents.apk (linux/install.sh puts it where the computer offers it)"
