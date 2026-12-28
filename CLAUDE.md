# Orca Agents

A companion app for [Orca](https://github.com/stablyai/orca): one list of your coding agents across every host. This
repository is public.

## Layout

- `mac/`: the macOS app (SwiftUI, SwiftPM) and the shared Swift packages (`AgentBoardCore`, `OrcaLink`,
  `AgentBoardLink`) that the engine also builds on. `install-server.sh` makes a Mac serve the phone.
- `engine/`: the engine (`EngineKit`, the `agent-board-engine` binary), on Linux and macOS. It serves the phone and feeds the
  Linux app. What differs by platform is behind `EnginePlatform`. `phone-setup.sh` turns the serving on, on both.
- `web/`: the phone's web app (plain JavaScript, no build step), served by the engine.
- `linux/`: the Linux app (`linux/app/`: Qt, QML), its packaging and `install.sh`.
- `tools/`: the web app's checks and badge, and the Orca Watch precheck.
- `android/`: the Android app around the phone's web app.
- `plugin/`: the Orca plugin, in maintenance. Its manifest `orca-plugin.json` stays at the root.
- `skills/bot-app/`: the skill a bot installs to keep an app; its `format.md` is the only description of the app's files.
- `docs/`: how each part works. `docs/phone.md`, `docs/bot-apps.md`, `docs/tasks.md`, `docs/inbox.md` and `docs/linux.md` describe what is
  true now; a change in behaviour updates them in the same pull request.

## Verify

CI (`.github/workflows/ci.yml`) is the check that counts, and it has three jobs. Run the one your change touches
before opening a pull request and paste its output there; anything under `web/`, `engine/`, `linux/` or the shared
packages needs the Linux steps.

**Linux steps**, from the repository root (Swift 6.4, Node 22, Python 3):

```sh
python3 mac/scripts/gen-strings.py && git diff --exit-code -- mac/resources
python3 mac/scripts/icons/generate_icons.py --names mac/scripts/icons/icons.txt \
  --out mac/Sources/AgentBoard/Theme/PhosphorIcons.swift --check
node --test web/*.test.mjs && node tools/check-contrast.mjs
(cd mac && swift build && swift test)
(cd engine && swift build && swift test)
```

Then the phone check, against the demo engine in English and in Portuguese. It needs Playwright with Chromium
(`NODE_PATH` pointing at a folder where `playwright` is installed):

```sh
export AGENT_BOARD_OWNER=me@example.com
for lang in en_US.UTF-8:8445 pt_BR.UTF-8:8446; do
  LANG=${lang%%:*} AGENT_BOARD_STRINGS=mac/resources \
    engine/.build/debug/agent-board-engine --serve ${lang##*:} --demo --web web &
done
for p in 8445 8446; do node tools/check-phone.mjs http://127.0.0.1:$p; done
```

Use other ports when 8445 is taken, and stop the two demo engines afterwards.

**macOS steps**, on a Mac: `swift build && swift test` in `mac/` and in `engine/`, then `cd engine && swift build -c release` (what
`mac/install-server.sh` installs; the optimizer has failed where the debug build passed).

**Android app:** `android/scripts/build.sh` (unit tests, lint, debug build).

## Rules

- **Strings:** every string a person sees exists in English and pt-BR, added together
  (`mac/scripts/gen-strings.py` generates the files under `mac/resources`).
- **Icons:** Phosphor only. A new icon goes into `mac/scripts/icons/icons.txt`, then the generators run.
- **Nothing private in the repository:** no hostnames, IP addresses, logins, session ids, employer or client names,
  or cloud project ids, in code, docs, tests, screenshots or pull requests. Demo data is invented.
- **Logs carry no text:** never a token, a pairing code, an access link, a message, a prompt, a brief, a task's title, a
  quote or a push endpoint; only counts, timings and statuses.
- **Models are faked in tests.** A run against a real model uses invented chats, has a spending cap, and is off by
  default.
- **Tests and checks never touch a person's own chats or workspaces:** only the demo engine and throwaway ones.
- **A flaky check is fixed or deleted,** never retried or loosened.
- **Orca's own code** is read, not copied, unless its licence notice comes along.
