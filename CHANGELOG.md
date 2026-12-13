# Changelog

All notable changes to Prorata. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- EP/GP correction, from the Standings tab: add or remove EP or GP for chosen players of the roster, members or in its ledger (from the group, your target, or a name with the game's name completion) or the whole roster, with a required note, and a preview of each player's EP, GP and priority after it.
- Decay, from the Standings tab: of EP and GP, or EP only, or GP only; the percentage (the roster's by default) and the required note ("Weekly decay" by default) can be changed, for the whole roster or chosen players, chosen as for a correction, with the last decay and a preview of each player's EP and GP after it.
- The ledger shows a correction's or a decay's note in chat.
- `/prorata gp` is for corrections only: an item link in it points to `/prorata award`.
- `/prorata item`: an item's price, set by hand for the guild in place of the formula's (tokens too), shown on its tooltip and used by awards.
- `/prorata award`: an item to a player at its price for the outcome (need, off-spec, greed) and the winner's use (hunter by class, tank by group role); disenchant and bank cost nothing and are kept in the ledger. Undo takes it back.
- The award window (*Award* in the Standings tab, `/prorata award`, or `/prorata award <item> [outcome]` on that item): an item, shift-clicked or dropped, to a player of the group or of the roster (name completion), in the roster chosen there; in a raid, or later to fix a forgotten award. Its outcomes with their share of the price and their GP; the hunter price from the winner's class, the tank and off-hand prices ticked by hand; the GP can be typed. Disenchant and bank go to the winner, without GP. The award is announced in group chat (its line shown first), and your last award can be undone there.
- The loot window (`/prorata loot`, or on its own when you loot as master looter): the items from the game's loot window (epic and better by default, a setting) or shift-clicked; each item's candidates, the group's players, their response set by hand or answered, ranked by response, minimum EP, priority and a 1 to 100 roll for ties; the award to the first at the GP for their response and use, or to the disenchanter or the bank (chosen once, kept for the session), or to another player of the group. A new boss's loot takes the awarded items off the list; *Clear* removes the awarded items, or all, by hand.
- Answers from the raiders: *Roll all* (or *Send to the group* for one item) sends the items; each raider with Prorata answers in a popup per item, seeing their priority, within the answer time (30 s by default, a setting; the loot window changes it for one loot); answering closes it. Off-spec as a tank and the off-hand (need or off-spec) are ticked there where they change the price; need as a tank comes from the group role. No answer is a pass; the answers close once everyone has answered, and *Close answers now* ends them early; *Send again* starts over without the answers.
- Master loot: the loot window takes the items of the group's loot threshold, those master loot holds; an item taken from a body's loot is given to its winner (or the disenchanter, or the bank) as it's awarded, or once that body's loot is open again; until then, the list shows it "to give".
- An item that leaves the loot without Prorata (given from the game's own menu, taken into your bags, given by the game) shows "In your bags" or "Left the loot"; awarded, group chat tells the winner to trade with you, or whoever has it to trade it to the winner, and an item in your bags shows "to trade" until it is.
- In the loot window, the GP typed for an item without a price can be kept as its price (*Keep the GP typed as its price*, ticked by default), as `/prorata item` does.
- Greed is always at the item's normal price, whatever the use: in the loot window, the award window and `/prorata award`.
- The starting EP, a session's EP and start bonus, and a loot window award count once per player, even if written twice (two officers before their ledgers are shared); the ledger marks the extra one "already counted for".
- Permissions by guild rank, in *Options › AddOns › Prorata › Permissions*: change the permissions, change the GP prices, manage the rosters, handle EP and GP; each to a rank and the ranks above it (ranks 0 to 2 by default), the guild master always. Without one, its buttons are hidden and its commands refuse.
- A date format setting: day, month or year first.
- Without a roster, the Standings and Raid tabs have a *New roster* button, which opens the Rosters tab on the new roster.
- Every ledger entry you write is sent to the guild online once signed, and a raid's entries to the group too; the other players with Prorata add it to their ledger at once. At login, what was written while you were offline comes from the members online, and a missed entry is asked for at once; the History footer says while it syncs, and how many entries are still missing.
- The Raid tab shows each player's Prorata version, "(outdated)" when behind, "Not installed" when they don't answer; a message tells you once when a newer version than yours is out.
- An account key, made at the first login, signs every ledger entry you write, in the background and never in combat; what isn't signed at logout is signed at the next login. The History tab counts the entries left to sign.
- The ledger's entries make a chain: each is named by the hash of its content and names the entries before it, so every player holding the same entries replays them in the same order, and an entry written in the same second as the one it follows still comes after it. The data of earlier test builds is cleared at the first login with this version.
- A session's start and end are ledger entries, and each player present gets an entry of their own: the session EP and the start bonus, or 0 with the reason (offline, other zone, rewarded today, held back). A player who comes online or into the zone, or whom the leader rewards, has their entry amended to the EP: the History tab shows the first greyed and the amend on top. Undoing one player's entry takes back only their EP. The sessions are rebuilt from the ledger; a session opened before this version is gone, its EP kept.
- An undo can be undone, from the History tab: its entry counts again. In a chain of amends and undos, only the last step in effect and the last undo can be undone, like an editor's undo and redo.
- When the group's lead passes, the new leader takes the open session over; only the group's leader writes its entries.
- Every change to the rosters, the rulesets, the GP prices and the permissions is kept in the ledger, ready to be shared, and they are rebuilt from it at each load. The data of earlier test builds is cleared at the first login with this version.
- The History tab: the chosen roster's ledger, newest first, by player and kinds, with the undone entries shown or hidden; hover for the details, *Undo* on the entry chosen after a confirmation.
- The Rosters tab: the rosters with their member count, chosen by a click, archived ones shown on request; new, rename, archive or bring back, and delete (archived only, after a confirmation). The chosen roster's members with their guild rank and joining date, added by name with the game's name completion (the group, the guild, players seen before), the target or the whole group, removed by right-click; its settings and ruleset, saved or reverted together. Read-only without *Manage the rosters*, and on an archived roster.
- The settings are one page per subject under Options › AddOns › Prorata: General, GP formula, Loot, Permissions.
- Rulesets: a GP formula and its prices set by hand, shared by the rosters that use it. A default one, and more created, renamed or deleted on the GP formula page; the Rosters tab or `/prorata roster ruleset <name> confirm` chooses a roster's, after a warning that it changes the GP of the items awarded from then on. Awards price from the roster's ruleset, tooltips from your session's or chosen roster's, named when there are several.
- GP with decimals, when the ruleset keeps some: typed in the award and loot windows, the EP/GP correction and `/prorata item` (a point or a comma, 2 decimals at most), shown in awards, the log and the loot messages as they are, and in the standings and the correction and decay previews at the ruleset's decimals.
- The GP formula page, for a ruleset: base, item level step, GP decimals (0 to 2), quality offsets, slot multipliers (the off-hand weapon has its own), the multipliers by use, each use (hunter, tank, off-hand) with its own multipliers and a checkbox to turn it off, and the share off-spec and greed cost; *Defaults* puts them back, and an item shift-clicked there shows its price. Read-only without *Change the GP prices*.
- GP prices on item tooltips, from epgpweb's formula with the guild's settings (base 48.3, doubling every 26 item levels), and the price for a hunter, a tank or an off-hand where it differs.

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
