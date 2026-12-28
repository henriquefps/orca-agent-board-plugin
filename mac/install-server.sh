#!/bin/bash
# Makes this Mac serve the phone app (docs/phone.md): builds agent-board-engine and installs it for this user, no sudo:
#   ~/Library/Application Support/agent-board/server   the engine, its start script, the web app and the strings
#   ~/Library/LaunchAgents/dev.hfps.agent-board.serve.plist   starts it at login and again when it dies
#   ~/Library/Logs/agent-board   its log (serve.log) and what failed before it could log (start.log)
# Then engine/phone-setup.sh turns it on, once. Re-running this updates the install and restarts it. Needs Xcode's Swift.
#   mac/install-server.sh
#   mac/install-server.sh --remove [--keep-data | --delete-data]
# --remove takes all of it away, with the notification keys and the port on the tailnet. The Mac app's settings and
# pairings stay. When there are Tasks or Inbox data it stops until told what to do with them.
# To try an install apart from the real one: AGENT_BOARD_NAME=<name of its own> AGENT_BOARD_DEMO=1 (invented data).
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
name=${AGENT_BOARD_NAME:-agent-board}
[[ $name =~ ^[a-z0-9-]+$ ]] || { echo "install-server.sh: AGENT_BOARD_NAME takes a-z, 0-9 and -" >&2; exit 2; }
label=dev.hfps.$name.serve
data="$HOME/Library/Application Support/$name"; server="$data/server"
logs="$HOME/Library/Logs/$name"
plist="$HOME/Library/LaunchAgents/$label.plist"
domain=gui/$(id -u)

# launchd takes a moment to let go of a stopped agent.
stop() {
    launchctl bootout "$domain/$label" 2>/dev/null || true
    for _ in {1..50}; do launchctl print "$domain/$label" >/dev/null 2>&1 || return 0; sleep 0.2; done
    echo "install-server.sh: $label did not stop" >&2; exit 1
}

if [[ ${1:-} == --remove ]]; then
    if [[ -z ${2:-} && ( -d "$data/tasks" || -d "$data/inbox" ) ]]; then
        echo "install-server.sh: $data has this computer's Tasks or Inbox. Add --keep-data or --delete-data." >&2; exit 1
    fi
    case "${2:-}" in ''|--keep-data|--delete-data) ;; *) echo "install-server.sh: unknown option $2" >&2; exit 2 ;; esac
    "$root/engine/phone-setup.sh" --off || echo "note: the port may still be on the tailnet (tailscale serve status)" >&2
    stop
    rm -f "$plist"
    rm -rf "$server" "$HOME/Library/Caches/$name" "$logs"
    if [[ ${2:-} != --keep-data ]]; then
        rm -rf "$data"
        while security delete-generic-password -s "dev.hfps.$name.push" >/dev/null 2>&1; do :; done
    fi
    echo "Removed. This Mac no longer serves the phone app."
    exit 0
fi
[[ $# == 0 ]] || { echo "install-server.sh: unknown option $1" >&2; exit 2; }

echo "==> engine (swift build -c release)"
(cd "$root/engine" && nice swift build -c release)
bin="$(cd "$root/engine" && swift build -c release --show-bin-path)/agent-board-engine"

echo "==> install into $server"
mkdir -p "$data" "$logs" "$(dirname "$plist")"
chmod 700 "$data" "$logs"
new="$data/.server.new"; rm -rf "$new"
mkdir -p "$new/bin" "$new/share/agent-board/strings"
cp "$bin" "$root/engine/agent-board-serve.sh" "$new/bin/"
strip "$new/bin/agent-board-engine" 2>/dev/null
# Signed as the Mac app is (build-app.sh), with its identifier: the Keychain then lets the engine read the app's
# pairings without asking. With another signature it asks for each item, again after each update.
identity=${AGENTBOARD_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | grep -oE 'Developer ID Application: [^"]*|Agent Board Local Signing' | sort -r | head -n1 || true)}
codesign --force --sign "${identity:--}" --timestamp=none -i dev.hfps.agent-board "$new/bin/agent-board-engine" 2>/dev/null
[[ $identity == "Developer ID"* ]] || echo "note: no Developer ID identity; macOS asks for access to the notification key and each pairing (Always Allow), and the phone app waits for the answer"
cp -RL "$root/web" "$new/share/agent-board/web"
rm -f "$new/share/agent-board/web/"*.test.mjs
# The skill the engine keeps up to date at the bots that have it.
cp -RL "$root/skills" "$new/share/agent-board/skills"
cp -R "$root/mac/resources/en.lproj" "$root/mac/resources/pt-BR.lproj" "$new/share/agent-board/strings/"
# The Android app, for this computer to offer to phones, when android/scripts/build.sh made a signed one here.
if [[ -f "$root/android/dist/app.json" ]]; then
    mkdir -p "$new/share/agent-board/android"
    cp "$root/android/dist/app.json" "$root/android/dist/orca-agents.apk" "$new/share/agent-board/android/"
fi

stop
rm -rf "$server"; mv "$new" "$server"
rm -f "$plist"
plutil -create xml1 "$plist"
plutil -insert Label -string "$label" "$plist"
plutil -insert ProgramArguments -array "$plist"
plutil -insert ProgramArguments.0 -string "$server/bin/agent-board-serve.sh" "$plist"
plutil -insert EnvironmentVariables -dictionary "$plist"
plutil -insert EnvironmentVariables.AGENT_BOARD_NAME -string "$name" "$plist"
[[ -z ${AGENT_BOARD_DEMO:-} ]] || plutil -insert EnvironmentVariables.AGENT_BOARD_DEMO -string "$AGENT_BOARD_DEMO" "$plist"
plutil -insert RunAtLoad -bool true "$plist"
plutil -insert KeepAlive -dictionary "$plist"
plutil -insert KeepAlive.SuccessfulExit -bool false "$plist"
plutil -insert StandardErrorPath -string "$logs/start.log" "$plist"
launchctl bootstrap "$domain" "$plist"
echo "Orca Agents $("$server/bin/agent-board-engine" --version) installed."
if [[ -f "$data/serve.env" ]]; then echo "The phone app is running again."; else echo "Now turn it on: engine/phone-setup.sh"; fi
