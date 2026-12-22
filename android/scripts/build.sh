#!/bin/sh
# Builds the Android app (android/README.md):
#   android/scripts/build.sh          with a signing key: the APK the computer offers to phones, in android/dist
#                                     (orca-agents.apk and app.json); without one: a debug build, as CI makes it
#   android/scripts/build.sh debug    a debug build in any case
# ANDROID_KEYSTORE, ANDROID_KEYSTORE_PASSWORD and GOOGLE_SERVICES_JSON come from the environment, else from the skv group
# `orca-agents` when this computer has it. All may be absent. The unit tests and lint run first.
set -eu
self=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")
if [ -z "${ANDROID_KEYSTORE:-}${GOOGLE_SERVICES_JSON:-}${ORCA_AGENTS_SKV:-}" ] && command -v skv >/dev/null && skv ls orca-agents >/dev/null 2>&1; then
    export ORCA_AGENTS_SKV=1
    exec skv run orca-agents -- "$self" "$@"
fi
unset FCM_SERVICE_ACCOUNT # the engine's, not the build's
cd "$(dirname "$self")/.."
gradle="nice ./gradlew --max-workers=${JOBS:-6} -q"
# Every commit that touches android/ is a newer version; changes elsewhere never ask for a new APK.
version=$(git rev-list --count --full-history HEAD -- .)
[ "$version" -gt 0 ] || version=1
[ -n "${GOOGLE_SERVICES_JSON:-}" ] || echo "build.sh: no GOOGLE_SERVICES_JSON: notifications are off in this build"

if [ "${1:-}" = debug ] || [ -z "${ANDROID_KEYSTORE:-}" ]; then
    $gradle -PappVersion="$version" :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
    echo "debug build 1.0.$version: android/app/build/outputs/apk/debug/app-debug.apk"
    exit 0
fi
$gradle -PappVersion="$version" :app:testDebugUnitTest :app:lintDebug :app:assembleRelease
mkdir -p dist
cp app/build/outputs/apk/release/app-release.apk dist/orca-agents.apk
printf '{"versionCode":%s,"versionName":"1.0.%s"}\n' "$version" "$version" > dist/app.json
echo "1.0.$version: android/dist/orca-agents.apk (linux/install.sh puts it where the computer offers it)"
