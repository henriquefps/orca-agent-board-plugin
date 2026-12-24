<img src="mac/resources/icon.svg" alt="" width="96" height="96">

# Orca Agents

One list of your coding agents across every host, for [Orca](https://github.com/stablyai/orca).

An independent companion app, not made by the Orca team: what needs you first, parents and their children, one
project per Git remote, across all your machines. Press an agent and it opens in your Orca window, also when it
runs on a paired server.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="mac/docs/screenshots/projects-prs-dark.png">
  <img src="mac/docs/screenshots/projects-prs-light.png" width="360" alt="Orca Agents for macOS, Projects view: agents grouped by Git remote across machines, children nested under their parent, pull request status in the headers">
</picture>

## Versions

- **[Orca Agents for macOS](mac/README.md)**, recommended: a native app with its own window, a menu bar count, a
  quick switcher (⌥Space), keyboard navigation, pull request status and closing merged worktrees.
- **[Orca Agents for Linux](docs/linux.md)**: the same board as a KDE Plasma app, with a tray item and a global
  quick switcher.
- **[Orca Agents for the phone](docs/phone.md)**: an installable web app on Android, served by one of your
  computers, Linux or a Mac, over Tailscale. The board plus its own chat for Orca's structured chats (attachments, queued messages,
  Send now), notifications when an agent needs you, and an Inbox of every conversation's last turn, with an optional
  AI tag and summary. Agents in a terminal open in Orca mobile. [An Android app](android/README.md) around it adds
  notifications you can answer: Reply, Go ahead, Approve and Deny.
- **[The Orca plugin](plugin/README.md)**: the same board in Orca's right sidebar, on macOS, Windows and Linux.
  It stays in maintenance. Install it with `orca plugin install henriquefps/orca-agent-board-plugin`.

## In this repository

- [`mac/`](mac/): the macOS app (SwiftUI, SwiftPM), its [changelog](mac/CHANGELOG.md) and screenshots.
- [`linux/`](linux/): the Linux app and its packaging.
- [`engine/`](engine/): the engine behind the Linux app and the phone, on Linux and macOS.
- [`web/`](web/): the phone's web app.
- [`android/`](android/): the Android app around the phone's web app.
- [`plugin/`](plugin/): the plugin's code and docs. Its manifest, [`orca-plugin.json`](orca-plugin.json), stays at
  the root so Orca can install and update it from this repository.
- [`prototype/`](prototype/): the HTML prototype both versions came from.
- [`docs/`](docs/): [what each Orca source gives](docs/orca-data-sources.md) and the [roadmap](docs/roadmap.md).

## License

[MIT](LICENSE)
