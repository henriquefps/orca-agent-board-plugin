#!/usr/bin/env bash
# The daily "follow Orca mobile" automation's precheck (docs/orca-watch.md). Cheap, no agent: fetches Orca's upstream
# in Orca's clone and says whether anything our phone chat follows is new since the last finished run.
#   exit 0  run the automation (Orca's --precheck: 0 continues)
#   exit 1  skip it (any other exit skips); also on errors, which print why
# First run with no state file: the current mobile tag and upstream/main become the baseline (written), skip.
#   precheck.sh            check
#   precheck.sh --status   print the state and what is new, change nothing
#   precheck.sh --paths    print the protocol paths it watches
# Env: ORCA_CLONE (default ~/orca/projects/orca), ORCA_WATCH_STATE (default ~/.local/state/agent-board/orca-watch.json),
#      ORCA_WATCH_NO_FETCH=1 (skip the fetch, for tests).
set -euo pipefail

CLONE="${ORCA_CLONE:-$HOME/orca/projects/orca}"
STATE="${ORCA_WATCH_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/agent-board/orca-watch.json}"
REMOTE=upstream
TAGS='mobile-android-v*'
# What our chat calls and gates on (mac/Sources/OrcaLink/AgentSession.swift, Capabilities.swift): the phone's method
# list, the structured-session methods, their RPC contract, the capability names, and the link features we gate on.
PATHS=(
  src/main/runtime/rpc/server/runtime-rpc-mobile-agent-session-methods.ts
  src/main/runtime/rpc/methods/structured-sessions
  src/shared/rpc-contract/structured-agent-session
  src/shared/agent-session/capabilities
  src/shared/remote-runtime/e2ee/paired-e2ee-compressed-frame.ts
  src/shared/remote-runtime/rpc/runtime-rpc-staged-reply.ts
)
EXCLUDE=(':(exclude)*.test.ts' ':(exclude)*.test.tsx')

die() { echo "orca-watch: $*" >&2; echo "orca-watch: error, skipping: $*"; exit 1; }
command -v jq >/dev/null || die "jq not found"
git -C "$CLONE" rev-parse --git-dir >/dev/null 2>&1 || die "no git clone at $CLONE"

case "${1:-}" in
  --paths) printf '%s\n' "${PATHS[@]}"; exit 0 ;;
  --status|"") ;;
  *) echo "usage: precheck.sh [--status|--paths]" >&2; exit 2 ;;
esac

if [[ "${ORCA_WATCH_NO_FETCH:-}" != 1 && "${1:-}" != --status ]]; then
  # Only remote-tracking refs and tags change: never the clone's checkout or branches.
  git -C "$CLONE" fetch --quiet --no-write-fetch-head "$REMOTE" \
    "+refs/heads/main:refs/remotes/$REMOTE/main" "+refs/tags/mobile-android-v*:refs/tags/mobile-android-v*" \
    || die "git fetch $REMOTE failed"
fi

latest_tag=$(git -C "$CLONE" tag -l "$TAGS" --sort=-v:refname | head -n1)
head=$(git -C "$CLONE" rev-parse "refs/remotes/$REMOTE/main")
[[ -n "$latest_tag" ]] || die "no $TAGS tag in $CLONE"
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)

if [[ ! -f "$STATE" ]]; then
  if [[ "${1:-}" == --status ]]; then echo "no state yet ($STATE); latest $latest_tag, $REMOTE/main ${head:0:11}"; exit 0; fi
  mkdir -p "$(dirname "$STATE")"
  jq -n --arg t "$latest_tag" --arg c "$head" --arg at "$now" '{mobileTag: $t, protocolCommit: $c, checkedAt: $at}' > "$STATE.tmp"
  mv "$STATE.tmp" "$STATE"
  echo "baseline written: $latest_tag, $REMOTE/main ${head:0:11}; skip"
  exit 1
fi

state_tag=$(jq -r '.mobileTag // empty' "$STATE")
state_commit=$(jq -r '.protocolCommit // empty' "$STATE")
[[ -n "$state_tag" && -n "$state_commit" ]] || die "state file $STATE lacks mobileTag or protocolCommit"

new_tags=()
while IFS= read -r t; do
  if [[ "$t" == "$state_tag" ]]; then break; fi
  new_tags+=("$t")
done < <(git -C "$CLONE" tag -l "$TAGS" --sort=-v:refname)
git -C "$CLONE" cat-file -e "$state_commit^{commit}" 2>/dev/null || die "protocolCommit ${state_commit:0:11} not in $CLONE"
protocol=$(git -C "$CLONE" rev-list --count "$state_commit..$head" -- "${PATHS[@]}" "${EXCLUDE[@]}")

plural() { if (( $1 == 1 )); then echo "$1 $2"; else echo "$1 $2s"; fi; }
parts=()
if (( ${#new_tags[@]} )); then parts+=("mobile $state_tag..${new_tags[0]} ($(plural ${#new_tags[@]} 'new tag'))"); fi
if (( protocol > 0 )); then parts+=("$(plural "$protocol" 'protocol commit') in ${state_commit:0:11}..${head:0:11}"); fi

if [[ "${1:-}" == --status ]]; then
  jq -c . "$STATE"
  if (( ${#parts[@]} )); then echo "new: $(IFS=';'; echo "${parts[*]}" | sed 's/;/; /g')"; else echo "nothing new (latest $latest_tag, $REMOTE/main ${head:0:11})"; fi
  exit 0
fi

if (( ${#parts[@]} )); then
  echo "new: $(IFS=';'; echo "${parts[*]}" | sed 's/;/; /g'); run"
  exit 0
fi
echo "nothing new since $state_tag and ${state_commit:0:11} ($REMOTE/main ${head:0:11}); skip"
exit 1
