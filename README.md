# Prorata

EPGP for WoW: Forever guilds.

For **World of Warcraft: Forever** only. Source code, issues and releases: [github.com/yannlugrin/Prorata_EPGP](https://github.com/yannlugrin/Prorata_EPGP).

> **Status: in development.** Nothing to play with yet. Please report what goes wrong or any suggestion (see [Reporting a problem](#reporting-a-problem)).

## Features

Coming.

The settings are in Options › AddOns › Prorata. The minimap button and the add-on compartment next to the minimap open them; right-click the minimap button for a menu.

## Commands

| Command | What it does |
|---|---|
| `/prorata` | List the commands |
| `/prorata roster [all]` | The rosters, and the chosen one's settings; `all` shows the archived ones too |
| `/prorata roster create <name>` | Create a roster and choose it |
| `/prorata roster use <name>` | Choose the roster the other commands work on |
| `/prorata roster rename <name>` | Rename the chosen roster |
| `/prorata roster archive [name]` | Archive a roster, the chosen one without a name, or bring it back. An archived roster is frozen: nothing changes in it, and it is left out of the lists and the player's balances |
| `/prorata roster delete [name]` | Delete an archived roster, the chosen one without a name, with its ledger and sessions; `/prorata roster delete [name] confirm` deletes it |
| `/prorata roster set <setting> <number>` | Change a setting of the chosen roster: `startingEP`, `baseGP`, `minEP`, `sessionEP`, `startBonusEP`, `decayPercent` |
| `/prorata roster add [name]` | Add a player to the chosen roster: by name, the target without one; `add raid` adds the whole group |
| `/prorata roster remove [name]` | Remove a player from the chosen roster |
| `/prorata start` | Start a session on the chosen roster: the group gets the session EP and the start bonus; players joining later get the session EP |
| `/prorata end` | End your session on the chosen roster |
| `/prorata ep <amount> [name\|raid]` | Give EP to a player, the target or the whole group; a negative amount takes EP away |
| `/prorata gp <amount> [item link] [name]` | Charge GP to a player or the target; with an item link, for that loot |
| `/prorata decay` | The date of the last decay; `/prorata decay confirm` reduces everyone's EP and GP by the roster's percentage |
| `/prorata undo` | Undo your last entry in the chosen roster |
| `/prorata standings [all]` | The standings in chat; `all` shows the players who aren't members too |
| `/prorata log` | The last ten entries of the chosen roster's ledger |
| `/prorata settings` | Open the Prorata settings |

A name is the whole name, "First Surname", or the first name alone, in any case.

## Looks

The windows use the default game look. With EllesmereUI installed, they take your EllesmereUI theme.

## Reporting a problem

Open an issue on [GitHub](https://github.com/yannlugrin/Prorata_EPGP/issues) with what you did, what you expected and what happened.
