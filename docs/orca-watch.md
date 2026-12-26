# Orca watch: keeping the phone chat in step with Orca

The phone's chat ([`phone.md`](phone.md)) imitates Orca mobile's chat over Orca's structured-chat protocol. Orca ships
a mobile release or two a week (the version in `mobile/app.json`) and several desktop releases a day; the desktop runtime
serves the protocol. A daily Orca automation on the Linux computer that serves the phone follows those releases:

- **Precheck** (`tools/orca-watch/precheck.sh`, cheap, no agent): fetches Orca's upstream in Orca's clone and
  exits 0 (run) when there is a newer mobile version, a commit under `mobile/` or a protocol commit since the last finished run, else 1 (skip).
- **Run:** the Orca Watch bot on that computer starts a new chat, which makes a fresh worktree of this repository and
  follows the runbook below. Being a chat, each run opens in the phone's chat like any other.

The automation, on that computer:

```sh
orca automations create --name "Orca watch: follow Orca mobile" --bot "Orca Watch" --agent claude \
  --trigger "FREQ=DAILY;BYHOUR=4;BYMINUTE=0" --timezone <IANA zone> \
  --precheck ~/orca/projects/orca-agent-board-plugin/tools/orca-watch/precheck.sh --precheck-timeout 120 \
  --prompt "Unattended run: follow docs/orca-watch.md of ~/orca/projects/orca-agent-board-plugin, from step 0 to the end, without asking questions. Orca released something new since the last finished run (the precheck said so). Big features get a proposal only, never an implementation. When done, send the phone notice as the runbook says."
```

## The precheck

```sh
tools/orca-watch/precheck.sh            # fetch, compare, exit 0 = run, 1 = skip; one line says what is new
tools/orca-watch/precheck.sh --status   # the state and what is new (no fetch, changes nothing)
tools/orca-watch/precheck.sh --paths    # the protocol paths it watches
```

- **Orca's clone:** `$ORCA_CLONE` (default `~/orca/projects/orca`), remote `upstream` = Orca's public repository. The
  precheck only runs `git fetch upstream main`: it never changes the clone's
  checkout or branches.
- **State:** `$ORCA_WATCH_STATE` (default `~/.local/state/agent-board/orca-watch.json`):
  `{"mobileVersion": "0.0.65", "mobileCommit": "<sha on upstream/main>", "protocolCommit": "<sha on upstream/main>", "checkedAt": "<UTC ISO time>"}`.
  With no state file, the precheck writes the current mobile version and `upstream/main` as the baseline and skips.
  The precheck never moves the state; the run does, when it finishes (step 6).
- **Mobile:** the version is `expo.version` (and Android `versionCode`) in `mobile/app.json` on `upstream/main`;
  Orca ships mobile releases as version bumps there. The app's own code, everything under `mobile/`, is read from
  `mobileCommit` (the commit that set `mobileVersion`) up to `upstream/main`.
- **Protocol paths** (what `mac/Sources/OrcaLink/AgentSession.swift` and `Capabilities.swift` call and gate on), test
  files left out:
  - `src/main/runtime/rpc/server/runtime-rpc-mobile-agent-session-methods.ts`: the methods a paired phone may call;
  - `src/main/runtime/rpc/methods/structured-sessions/`: the structured-session methods;
  - `src/shared/rpc-contract/structured-agent-session/`: their params, schemas and the mutation envelope;
  - `src/shared/agent-session/capabilities/`: the `agent-session.*` capability names;
  - `src/shared/remote-runtime/e2ee/paired-e2ee-compressed-frame.ts`, `src/shared/remote-runtime/rpc/runtime-rpc-staged-reply.ts`:
    the link features we gate on (`transport.compressed-frames.v1`, `rpc.staged-reply.v1`).
- **Exit codes,** as Orca's `--precheck` reads them: 0 runs the automation; anything else (including an error, which
  prints why) skips it. Raise `--precheck-timeout` if the fetch is slow.

## Runbook (for the agent that runs unattended)

You run in a chat of the Orca Watch bot, with nobody watching. Work through these steps in order. Never ask a
question: when something is unclear, leave the PR open and say so in it and in the notice.

### 0. Make your worktree

The bot starts in its own folder. Work in a fresh worktree of this repository, made from the current `main`:

```sh
cd ~/orca/projects/orca-agent-board-plugin && git pull --ff-only -q
W=$(orca worktree create --repo path:$PWD --name orca-watch-$(date +%Y%m%d) --base-branch main --setup skip \
  --no-parent --json | jq -r .result.worktree.path)
cd "$W"
```

Run every later step from `$W`. If `git pull --ff-only` refuses, go on from the checkout's `main` and say so in step 7.

### 1. Read what is new

```sh
tools/orca-watch/precheck.sh --status      # the state and what is new
O=~/orca/projects/orca                            # Orca's clone (read only: git log, git show, reading files)
jq -r '.mobileVersion, .mobileCommit, .protocolCommit' ~/.local/state/agent-board/orca-watch.json
NEW_COMMIT=$(git -C $O rev-parse upstream/main)
NEW_VERSION=$(git -C $O show $NEW_COMMIT:mobile/app.json | jq -r .expo.version)
git -C $O log --oneline <mobileCommit>..$NEW_COMMIT -- mobile/                              # the phone app
git -C $O log --oneline <protocolCommit>..$NEW_COMMIT -- $(tools/orca-watch/precheck.sh --paths)   # the protocol
```

- Read [the backlog](orca-watch-backlog.md): its **next run** items are part of this run's work, next to what is new.
  Items **waiting for a decision** are not.
- Read the commits and the code they touch with `git show` and by reading files at `upstream/main`
  (`git -C $O show <ref>:<path>`). Never check out, reset, switch branches in or build Orca's clone.
- Learn from Orca's source; write our own code. Never copy, vendor, `import` or load Orca's JavaScript.
- Never pin or compare Orca versions in our code. New behaviour is gated on what the host advertises (a capability
  in `Capabilities.swift`, or the method in the host's list), so older hosts keep working.

### 2. Classify each relevant change

| Class | What | Do |
|---|---|---|
| **protocol fix** | something we call or read changed: a method's params or result, an item's shape, a capability renamed or retired, the mutation envelope | must adapt |
| **feature** | a small or medium chat feature worth having in our chat (a new item kind, a new action on a message, a new option chip) | implement |
| **big feature** | a new screen or a large flow (a new sheet with its own navigation, a new kind of session) | do not implement; write a proposal (step 5) and add it to the backlog as **waiting for a decision** |
| **ignore** | not the chat, cosmetic in Orca's own UI, Orca-only (desktop, bots, billing, its own stores) | nothing |

**New mascots are ours to carry over.** A mascot id added to `BOT_MASCOT_IDS` (`src/shared/bot-avatar.ts`), or a mascot's picture that changed, is a
**feature** of the run: a bot with an id we lack shows its initial. Compare the ids with `MASCOT_IDS` on every run and refresh the pictures as
[phone.md](phone.md#how-it-works) says.

Kept as ours, whatever Orca does: the finished-turn line says what the turn did and how long it took ("2 files edited · 3
commands · 31m").

### 3. Implement fixes and small/medium features

**Allowed paths** (a run may change only these):

- `web/**`
- the phone check: `tools/check-phone.mjs` (add or adapt checks for what the run ships; never remove or weaken a check to make it pass)
- the engine's chat: `engine/Sources/EngineKit/Chat*.swift` and their tests (`engine/Tests/EngineKitTests/Chat*.swift`)
- `mac/Sources/OrcaLink/AgentSession.swift`, its tests (`mac/Tests/OrcaLinkTests/AgentSessionTests.swift`) and fixtures (`mac/Tests/OrcaLinkTests/Fixtures/`)
- `docs/phone.md`, `docs/orca-watch-backlog.md`, `docs/screenshots/phone-*`
- the bots' mascots: `mac/resources/mascots/**` and `MASCOT_IDS` in `mac/Sources/AgentBoardCore/Model.swift`
- strings: the table in `mac/scripts/gen-strings.py` and the files it writes (`mac/resources/*.lproj/Localizable.strings`)

Implement the backlog's **next run** items as well. A feature you leave for later goes in the backlog as **next run**,
with its Orca PR or commit and the capability it needs. Follow the repository's style; keep each change as small as the feature allows. Then test:

1. **CI's checks, locally** (see `.github/workflows/ci.yml`): `python3 mac/scripts/gen-strings.py` (and commit what it
   writes), `node --test web/*.test.mjs`, `node tools/check-contrast.mjs`, `cd mac && swift build && swift
   test`, `cd engine && swift build && swift test`, and `tools/check-phone.mjs` against `--demo` engines in
   English and Portuguese (its header has the command). Use `nice` and `-j 6` at most: this computer is in use.
2. **Live, on a throwaway chat in a throwaway workspace** on this computer's Orca: create a workspace for the test
   (`orca worktree create --repo <this repository> --name orca-watch-probe --no-parent`), create a chat in it
   (`mac/.build/debug/agentboard-link chat <host> create <worktree id> claude`, `<host>` this computer's name in
   `agentboard-link hosts`; pair it with `agentboard-link pair --name <host>` from `orca pair --json` on stdin if it
   is missing), exercise what changed with
   `agentboard-link chat <host> send|option|capture …` and the PWA on a local `--serve` of your build, then delete the
   chat and the workspace (`orca worktree rm --force`). Never open, send to, rename or close the user's own chats or
   workspaces. `capture` prints chat text: only on the throwaway chat.

### 4. Open the PR, merge it when it is safe, install

One PR per run, at most, to `main`. Its body has:

- the range read (mobile `<mobileVersion>..<NEW_VERSION>`, `<mobileCommit>..<newCommit>` and `<protocolCommit>..<newCommit>`, short shas);
- the classification table: each relevant Orca commit, its class, and what this PR does about it;
- the evidence: the test counts, the live check's steps and results (no chat text);
- proposals for big features (step 5);
- the backlog changes: what shipped left `docs/orca-watch-backlog.md`, what came in.

Then:

- **Merge** when every changed file is in the allowed paths and each of the three CI jobs (macOS, Linux, Android) says
  `pass`. A job that was cancelled or never started has not passed: GitHub often has no macOS runner and cancels the
  job after 15 minutes, so run it again (`gh run rerun <run id> --failed`) and wait, as many times as it takes.

  ```sh
  gh pr checks <n> --watch && test "$(gh pr checks <n> | grep -c "$(printf '\tpass\t')")" -eq 3
  git diff --name-only origin/main...HEAD      # every path in the allowed list
  gh pr merge <n> --merge                      # only after the first line succeeded
  ```

- **Install** on this computer:

  ```sh
  cd ~/orca/projects/orca-agent-board-plugin && git pull --ff-only && linux/install.sh
  systemctl --user is-active agent-board-serve                     # active
  set -a; . ~/.config/agent-board/serve.env; set +a
  curl -fsS -o /dev/null -w '%{http_code}\n' -H "Tailscale-User-Login: $AGENT_BOARD_OWNER" "http://127.0.0.1:$AGENT_BOARD_PORT/"   # 200
  ```

  Then open a throwaway chat over the installed engine (as in step 3: a throwaway workspace and chat, opened through
  the served PWA or `agentboard-link`), and delete both. If `git pull --ff-only` refuses (local changes or a diverged
  checkout), do not force anything: report it.
- **If the install check fails:** revert the merge on `main` with a revert PR (`git revert -m 1 <merge sha>` on a new
  branch, PR, `gh pr merge --merge` once CI is green), pull and run `linux/install.sh` again, check again, and report
  the failure.
- **Leave the PR open, do not merge,** when any changed file is outside the allowed paths, CI is red, or a test or
  the live check failed. Say why in the PR.

### 5. Big features: a proposal

For each big feature: what Orca added (the user-visible behaviour), where in Orca's code (paths and commits), what it
would take here (engine, PWA, protocol calls, capabilities), and a rough size. Put it in the PR's body. With nothing
else to ship, open an issue on this repository labelled `orca-watch` instead, with the proposal as a markdown file
attached (or as its body), and no PR. Either way, add it to the backlog; with no PR, the backlog line goes in the next
run's PR.

### 6. Record the run

Only when the run finished: merged, left open on purpose, proposed, or nothing to do. Not when it stopped on an error.

```sh
S=~/.local/state/agent-board/orca-watch.json
jq --arg v "$NEW_VERSION" --arg c "$NEW_COMMIT" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '.mobileVersion = $v | .mobileCommit = $c | .protocolCommit = $c | .checkedAt = $at' "$S" > "$S.tmp" && mv "$S.tmp" "$S"
```

In the same PR (or, with no PR, not at all), refresh the line under the screenshots in `docs/phone.md`:
"Follows Orca mobile up to <version> (<YYYY-MM-DD>)".

### 7. Tell the user's phone

One short line, with the PR (or issue) link:

```sh
~/.local/libexec/agent-board/agent-board-engine --push-notice --title "Orca watch" \
  --body "<shipped X | left PR open: why | proposed Y | nothing to do>" --url "<PR or issue https link>"
```

Then remove your worktree, unless it holds a PR left open: `orca worktree rm --worktree "path:$W" --force`.

### 8. Rules

- No `sudo`. Docker only with `--user "$(id -u):$(id -g)"`.
- Never log or write tokens, access links, pairing codes or chat text.
- Public repository: no hostnames, IPs, logins, emails or other personal data in code, docs, PRs, issues or commit
  messages; write paths under the home folder as `~/...`.
- No Mac releases, tags, version bumps or signing.
- At most one PR per run (a revert PR in step 4 is the only exception).
- This computer is in use: no unbounded builds or CPU loops; never restart or kill the user's apps (restarting
  `agent-board-serve` through `linux/install.sh` is part of the install).
