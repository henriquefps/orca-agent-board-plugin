#!/usr/bin/env bash
# The daily "follow Orca mobile" automation's precheck (docs/orca-watch.md). Cheap, no agent: fetches Orca's upstream
# in Orca's clone and says whether anything our phone chat follows is new (mobile/ and the protocol paths) since the last finished run.
#   exit 0  run the automation (Orca's --precheck: 0 continues)
#   exit 1  skip it (any other exit skips); also on errors, which print why
# First run with no state file: the current mobile version and upstream/main become the baseline (written), skip.
#   precheck.sh            check
#   precheck.sh --status   print the state and what is new, change nothing
#   precheck.sh --paths    print the protocol paths it watches
# Env: ORCA_CLONE (default ~/orca/projects/orca), ORCA_WATCH_STATE (default ~/.local/state/agent-board/orca-watch.json),
#      ORCA_WATCH_NO_FETCH=1 (skip the fetch, for tests).
set -euo pipefail

CLONE="${ORCA_CLONE:-$HOME/orca/projects/orca}"
STATE="${ORCA_WATCH_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/agent-board/orca-watch.json}"
REMOTE=upstream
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
  # Only the remote-tracking ref changes: never the clone's checkout or branches.
  git -C "$CLONE" fetch --quiet --no-write-fetch-head "$REMOTE" \
    "+refs/heads/main:refs/remotes/$REMOTE/main" \
    || die "git fetch $REMOTE failed"
fi

head=$(git -C "$CLONE" rev-parse "refs/remotes/$REMOTE/main")
# The mobile version is in mobile/app.json on upstream/main (Orca no longer tags mobile releases).
latest=$(git -C "$CLONE" show "$head:mobile/app.json" | jq -r '"\(.expo.version) \(.expo.android.versionCode)"') || die "no mobile/app.json at $REMOTE/main"
latest_version=${latest% *}; latest_code=${latest#* }
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)

if [[ ! -f "$STATE" ]]; then
  if [[ "${1:-}" == --status ]]; then echo "no state yet ($STATE); mobile $latest_version, $REMOTE/main ${head:0:11}"; exit 0; fi
  mkdir -p "$(dirname "$STATE")"
  jq -n --arg v "$latest_version" --arg c "$head" --arg at "$now" \
    '{mobileVersion: $v, mobileCommit: $c, protocolCommit: $c, checkedAt: $at}' > "$STATE.tmp"
  mv "$STATE.tmp" "$STATE"
  echo "baseline written: mobile $latest_version, $REMOTE/main ${head:0:11}; skip"
  exit 1
fi

# Older state files held mobileTag (mobile-android-vX): keep its place as that version, started at the commit on
# upstream/main that bumped mobile/app.json to it (the tags are not on main).
if jq -e 'has("mobileTag") and (has("mobileVersion") | not)' "$STATE" >/dev/null; then
  v=$(jq -r '.mobileTag | sub("^mobile-android-v"; "")' "$STATE")
  bump=$(git -C "$CLONE" log --reverse --format=%H -S"\"version\": \"$v\"" "$head" -- mobile/app.json | sed -n 1p)
  [[ -n "$bump" ]] || die "no commit bumping mobile/app.json to $v at $REMOTE/main"
  jq --arg v "$v" --arg c "$bump" 'del(.mobileTag) | .mobileVersion = $v | .mobileCommit = $c' "$STATE" > "$STATE.tmp"
  if [[ "${1:-}" == --status ]]; then STATE_JSON=$(cat "$STATE.tmp"); rm "$STATE.tmp"; else mv "$STATE.tmp" "$STATE"; fi
fi
STATE_JSON=${STATE_JSON:-$(cat "$STATE")}

state_version=$(jq -r '.mobileVersion // empty' <<<"$STATE_JSON")
state_mobile=$(jq -r '.mobileCommit // empty' <<<"$STATE_JSON")
state_commit=$(jq -r '.protocolCommit // empty' <<<"$STATE_JSON")
[[ -n "$state_version" && -n "$state_mobile" && -n "$state_commit" ]] || die "state file $STATE lacks mobileVersion, mobileCommit or protocolCommit"

git -C "$CLONE" cat-file -e "$state_commit^{commit}" 2>/dev/null || die "protocolCommit ${state_commit:0:11} not in $CLONE"
git -C "$CLONE" cat-file -e "$state_mobile^{commit}" 2>/dev/null || die "mobileCommit ${state_mobile:0:11} not in $CLONE"
protocol=$(git -C "$CLONE" rev-list --count "$state_commit..$head" -- "${PATHS[@]}" "${EXCLUDE[@]}")
mobile=$(git -C "$CLONE" rev-list --count "$state_mobile..$head" -- mobile/)
newer=$(printf '%s\n%s\n' "$state_version" "$latest_version" | sort -V | tail -n1)

plural() { if (( $1 == 1 )); then echo "$1 $2"; else echo "$1 $2s"; fi; }
parts=()
if [[ "$newer" != "$state_version" ]]; then parts+=("mobile $state_version..$latest_version (versionCode $latest_code)"); fi
if (( mobile > 0 )); then parts+=("$(plural "$mobile" 'mobile commit') in ${state_mobile:0:11}..${head:0:11}"); fi
if (( protocol > 0 )); then parts+=("$(plural "$protocol" 'protocol commit') in ${state_commit:0:11}..${head:0:11}"); fi

if [[ "${1:-}" == --status ]]; then
  jq -c . <<<"$STATE_JSON"
  if (( ${#parts[@]} )); then echo "new: $(IFS=';'; echo "${parts[*]}" | sed 's/;/; /g')"; else echo "nothing new (mobile $latest_version, $REMOTE/main ${head:0:11})"; fi
  exit 0
fi

if (( ${#parts[@]} )); then
  echo "new: $(IFS=';'; echo "${parts[*]}" | sed 's/;/; /g'); run"
  exit 0
fi
echo "nothing new since mobile $state_version and ${state_commit:0:11} ($REMOTE/main ${head:0:11}); skip"
exit 1
