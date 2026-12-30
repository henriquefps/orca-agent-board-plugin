#!/bin/sh
# Starts the board for the phone: agent-board-serve.service on Linux, the launchd agent on a Mac. The AI analysis reads
# TYPESAFE_API_KEY and ANTHROPIC_API_KEY from the environment: when skv has the groups `typesafe` / `anthropic`, the
# engine runs through `skv run`, so the keys never touch a file. Without skv or the groups it starts the same, without AI.
# A task service (docs/tasks.md) comes the same way: AGENT_BOARD_TASKS_URL and AGENT_BOARD_TASKS_TOKEN in the group `agent-board-tasks`.
engine="$(dirname "$0")/agent-board-engine"
skv="$HOME/.local/bin/skv"
if [ "$(uname)" = Darwin ]; then
    # launchd gives a bare PATH and has no EnvironmentFile: serve.env (engine/phone-setup.sh) is read here.
    export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
    skv=$(command -v skv)
    conf="$HOME/Library/Application Support/${AGENT_BOARD_NAME:-agent-board}/serve.env"
    [ -f "$conf" ] || { echo "not set up yet: run engine/phone-setup.sh" >&2; exit 0; }
    while IFS= read -r line; do case "$line" in AGENT_BOARD_*=*) export "$line" ;; esac; done < "$conf"
    set -- --serve "$AGENT_BOARD_PORT"
    # macOS keeps a launchd agent out of external disks: an skv linked from one fails here and works in a Terminal.
    if [ -n "$skv" ] && ! "$skv" groups >/dev/null 2>&1; then echo "$(date): started without the AI keys and the task service, $skv did not run" >&2; fi
fi
groups=""
if [ -x "$skv" ]; then
    for g in typesafe anthropic agent-board-tasks; do "$skv" ls "$g" >/dev/null 2>&1 && groups="${groups:+$groups,}$g"; done
fi
if [ -n "$groups" ] && "$skv" run "$groups" -- true >/dev/null 2>&1; then
    exec "$skv" run "$groups" -- "$engine" "$@"
fi
exec "$engine" "$@"
