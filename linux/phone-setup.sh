#!/bin/sh
# One-time setup of the board for the phone (docs/phone.md), after linux/install.sh. Per user, no sudo:
#   ~/.config/agent-board/serve.env   AGENT_BOARD_OWNER (this machine's Tailscale login) and AGENT_BOARD_PORT
#   systemctl --user enable --now agent-board-serve
#   tailscale serve --bg --https=<port> http://127.0.0.1:<port>   (needs `tailscale set --operator=$USER` once)
# Usage: linux/phone-setup.sh [port]   (default 8445; pick an HTTPS port `tailscale serve status` does not list)
set -eu
port=${1:-8445}
conf="${XDG_CONFIG_HOME:-$HOME/.config}/agent-board"
command -v tailscale >/dev/null || { echo "phone-setup.sh: tailscale not found" >&2; exit 1; }
[ -f "$HOME/.config/systemd/user/agent-board-serve.service" ] || { echo "phone-setup.sh: run linux/install.sh first" >&2; exit 1; }

owner=$(tailscale status --json | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["User"][str(d["Self"]["UserID"])]["LoginName"])')
[ -n "$owner" ] || { echo "phone-setup.sh: no Tailscale login (is tailscale up?)" >&2; exit 1; }
if tailscale serve status 2>/dev/null | grep -q ":$port " && ! tailscale serve status 2>/dev/null | grep -A1 ":$port " | grep -q "127.0.0.1:$port"; then
    echo "phone-setup.sh: tailscale serve already uses $port for something else; pick another port" >&2; exit 1
fi

mkdir -p "$conf"
umask 077
printf 'AGENT_BOARD_OWNER=%s\nAGENT_BOARD_PORT=%s\n' "$owner" "$port" > "$conf/serve.env"
systemctl --user daemon-reload
systemctl --user enable agent-board-serve.service
systemctl --user restart agent-board-serve.service
tailscale serve --bg --https="$port" "http://127.0.0.1:$port" >/dev/null
name=$(tailscale status --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')
echo "Agent Board for the phone: https://$name:$port (only your Tailscale login gets in)"
