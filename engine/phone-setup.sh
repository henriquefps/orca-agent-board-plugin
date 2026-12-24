#!/bin/sh
# One-time setup of the board for the phone (docs/phone.md), after linux/install.sh or mac/install-server.sh. Per user, no sudo:
#   serve.env   AGENT_BOARD_OWNER (this machine's Tailscale login) and AGENT_BOARD_PORT, in ~/.config/agent-board
#               (on a Mac ~/Library/Application Support/agent-board)
#   starts the service: systemctl --user enable --now agent-board-serve (on a Mac the launchd agent dev.hfps.agent-board.serve)
#   tailscale serve --bg --https=<port> http://127.0.0.1:<port>   (Linux needs `tailscale set --operator=$USER` once)
# Usage: engine/phone-setup.sh [port]   (default 8445; pick an HTTPS port `tailscale serve status` does not list)
#        engine/phone-setup.sh --off    takes the port off the tailnet again
# $TAILSCALE names the tailscale command when it is not on the PATH or in Tailscale's app.
set -eu
port=${1:-8445}
if [ "$(uname)" = Darwin ]; then
    name=${AGENT_BOARD_NAME:-agent-board}
    conf="$HOME/Library/Application Support/$name"
    unit="$HOME/Library/LaunchAgents/dev.hfps.$name.serve.plist"; install=mac/install-server.sh
    # The app is its own command line when asked to be.
    export TAILSCALE_BE_CLI=1
    app=/Applications/Tailscale.app/Contents/MacOS/Tailscale
else
    conf="${XDG_CONFIG_HOME:-$HOME/.config}/agent-board"
    unit="$HOME/.config/systemd/user/agent-board-serve.service"; install=linux/install.sh
    app=
fi
ts=${TAILSCALE:-$(command -v tailscale || echo "$app")}
command -v "$ts" >/dev/null || { echo "phone-setup.sh: tailscale not found" >&2; exit 1; }
taken() { "$ts" serve status 2>/dev/null | grep -q ":$port "; }
ours() { "$ts" serve status 2>/dev/null | grep -A1 ":$port " | grep -q "127.0.0.1:$port"; }

if [ "$port" = --off ]; then
    port=$(sed -n 's/^AGENT_BOARD_PORT=//p' "$conf/serve.env" 2>/dev/null) || true
    if [ -n "$port" ] && ours; then "$ts" serve --https="$port" off && echo "Port $port is off the tailnet."; fi
    exit 0
fi
[ -f "$unit" ] || { echo "phone-setup.sh: run $install first" >&2; exit 1; }

owner=$("$ts" status --json | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["User"][str(d["Self"]["UserID"])]["LoginName"])')
[ -n "$owner" ] || { echo "phone-setup.sh: no Tailscale login (is tailscale up?)" >&2; exit 1; }
if taken && ! ours; then
    echo "phone-setup.sh: tailscale serve already uses $port for something else; pick another port" >&2; exit 1
fi

mkdir -p "$conf"
umask 077
printf 'AGENT_BOARD_OWNER=%s\nAGENT_BOARD_PORT=%s\n' "$owner" "$port" > "$conf/serve.env"
if [ "$(uname)" = Darwin ]; then
    launchctl kickstart -k "gui/$(id -u)/dev.hfps.$name.serve"
else
    systemctl --user daemon-reload
    systemctl --user enable agent-board-serve.service
    systemctl --user restart agent-board-serve.service
fi
"$ts" serve --bg --https="$port" "http://127.0.0.1:$port" >/dev/null
host=$("$ts" status --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')
echo "Orca Agents for the phone: https://$host:$port (only your Tailscale login gets in)"
