# Changelog

All notable changes to Prorata. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0-beta.1] - 2026-12-11

### Added

- Rosters, each with its own members, settings and ledger: create, rename, archive (frozen, and hidden from the lists), delete once archived, add and remove players.
- Raid sessions, started and ended by the group's leader: the players online and in the leader's zone get the session EP and the start bonus, once a day each; the others get it once online and in the zone, or when the leader gives it.
- Every roster change recorded in its ledger: created, renamed, settings, members, archived.
- EP and GP by command, decay, undo, standings (EP / (base GP + GP)) and the ledger's last entries in chat.
- The Prorata window, with the Standings tab: the chosen roster's standings, sortable by column, guests marked, the players who aren't members on demand.
- The Raid tab: your group and its one session. Start it on the roster you pick there, with its session EP and start bonus, clicking the amounts to give or hold back the EP (those of offline, other-zone and already-rewarded players greyed), then follow its attendees, give the EP to one still waiting, and end it.
- Settings in Options › AddOns, a minimap button, an add-on compartment entry and the `/prorata` commands.

[Unreleased]: https://github.com/yannlugrin/Prorata_EPGP/compare/0.1.0-beta.1...HEAD
[0.1.0-beta.1]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.1.0-beta.1
