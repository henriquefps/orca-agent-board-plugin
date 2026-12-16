#!/bin/sh
# Starts the board for the phone (agent-board-serve.service). The Inbox's AI analysis reads TYPESAFE_API_KEY and
# ANTHROPIC_API_KEY from the environment: when skv (~/.local/bin/skv) has the groups `typesafe` / `anthropic`, the
# engine runs through `skv run`, so the keys never touch a file. Without skv or the groups it starts the same, without AI.
engine="$(dirname "$0")/agent-board-engine"
skv="$HOME/.local/bin/skv"
groups=""
if [ -x "$skv" ]; then
    for g in typesafe anthropic; do "$skv" ls "$g" >/dev/null 2>&1 && groups="${groups:+$groups,}$g"; done
fi
if [ -n "$groups" ] && "$skv" run "$groups" -- true >/dev/null 2>&1; then
    exec "$skv" run "$groups" -- "$engine" "$@"
fi
exec "$engine" "$@"
