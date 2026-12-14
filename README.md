# Agent Board

The companion for [Orca](https://github.com/stablyai/orca) that shows your coding agents across all your
machines in one place: what needs you first, parents and their children, one project per Git remote. Press an
agent and it opens in your Orca window, also when it runs on a paired server.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="mac/docs/screenshots/projects-prs-dark.png">
  <img src="mac/docs/screenshots/projects-prs-light.png" width="360" alt="Agent Board for macOS, Projects view: agents grouped by Git remote across machines, children nested under their parent, pull request status in the headers">
</picture>

## Versions

- **[Agent Board for macOS](mac/README.md)**, recommended: a native app with its own window, a menu bar count, a
  quick switcher (⌥Space), keyboard navigation, pull request status and closing merged worktrees.
- **[Agent Board for Linux](docs/linux.md)**: the same board as a KDE Plasma app, with a tray item and a global
  quick switcher.
- **[Agent Board for the phone](docs/phone.md)**: the board as an installable web app on Android, served by the
  Linux board's computer over Tailscale; a card opens its chat in Orca mobile, and replies work from the card.
- **[The Orca plugin](plugin/README.md)**: the same board in Orca's right sidebar, on macOS, Windows and Linux.
  It stays in maintenance. Install it with `orca plugin install henriquefps/orca-agent-board-plugin`.

## In this repository

- [`mac/`](mac/): the macOS app (SwiftUI, SwiftPM), its [changelog](mac/CHANGELOG.md) and screenshots.
- [`linux/`](linux/): the Linux app, its engine and the phone's web app ([`linux/web`](linux/web)).
- [`plugin/`](plugin/): the plugin's code and docs. Its manifest, [`orca-plugin.json`](orca-plugin.json), stays at
  the root so Orca can install and update it from this repository.
- [`prototype/`](prototype/): the HTML prototype both versions came from.
- [`docs/`](docs/): [what each Orca source gives](docs/orca-data-sources.md) and the [roadmap](docs/roadmap.md).

## License

[MIT](LICENSE)
