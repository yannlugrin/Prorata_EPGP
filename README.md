# Prorata

An EPGP system using a dynamic formula, made to handle multiple rosters and raids.

For **World of Warcraft: Forever** only. Source code, issues and releases: [github.com/yannlugrin/Prorata_EPGP](https://github.com/yannlugrin/Prorata_EPGP).

> **Beta.** A first version to try: rosters, raid sessions and the EP they give, standings, and EP and GP by command. Not there yet: the loot window and the GP formula (GP is charged by command), sharing the data between players (each player keeps their own for now), the history window. Please report what goes wrong or any suggestion (see [Reporting a problem](#reporting-a-problem)).

## Features

The Prorata window (`/prorata`, the minimap button or the add-on compartment) has two tabs:

- **Standings**: the chosen roster's rank, EP, GP and priority, sortable by column. Its guests (players in one of its sessions who aren't members) are marked; *Show players who aren't members* lists everyone in its ledger. Below the list, *Award* opens the award window on this roster; *EP/GP correction* adds or removes EP or GP for chosen players or the whole roster, with a required note; *Decay* reduces the EP and GP (or EP only, or GP only) of the whole roster, or of chosen players, by a percentage, with a required note ("Weekly decay" by default) and the last decay as a safeguard. Both choose players the same way: from the group, your target, or a name with the game's name completion, among the roster's members and everyone in its ledger. Both show each player's values after the change before you apply it.
- **GP prices** on item tooltips, from [epgpweb's formula](http://www.epgpweb.com/help/gearpoints): GP = 48.3 × 2^(item level / 26 + rarity − 4) × slot modifier (an epic chest of item level 65 costs 273 GP, a neck 136). One price list for the guild, shared by its rosters. For two-handers, one-handers, shields and ranged weapons, the price for the uses epgpweb prices differently (hunter, tank, off-hand) follows in brackets, the uses of the same price together; Forever has no two-hander in the off-hand. Off-spec and greed cost 0% of the price by default. An item's price can be set by hand (`/prorata item`), in place of the formula's: the tooltip says "set price".
- **Award an item** (`/prorata award`): shift-click or drop the item into the window, choose the roster (your session's by default) and the winner, from the group or the roster with the game's name completion; in a raid, or later to fix a forgotten award. The outcomes are listed with their share of the price and their GP; click one. The price follows the winner's use: hunter by their class, tank or off-hand ticked by hand. The GP can be typed. Disenchant and bank go to the winner without GP. The award goes in the ledger and in group chat (the line is shown before); *Undo last award* takes your last one back.
- **Loot window** (`/prorata loot`; it opens by itself when you loot as the group's master looter): on your session's roster while it's open, else the one chosen. The items to award, taken from the game's loot window (as master looter, those of the group's loot threshold, which master loot holds; otherwise epic and better by default, in the settings) or shift-clicked into it; a new boss's loot takes the awarded items off the list, and *Clear* removes them, or all, by hand. For the item chosen, its candidates, every player of the group, ranked: need, then off-spec, then greed; the players below the roster's minimum EP after the others; then priority; then a 1 to 100 roll, which breaks ties. *Roll all* sends the items to the group (or *Send to the group* one item): each raider with Prorata gets a popup per item, with their priority, and answers Need, Off-spec, Greed or Pass within the answer time (30 s by default, in the settings, changeable for one loot); answering closes the popup. Where it changes the price, they tick *Off-spec as a tank* (need as a tank comes from the group role) or *In the off-hand* (need or off-spec) first; greed is always at the normal price. No answer is a pass; the answers close by themselves once everyone has answered, *Close answers now* ends them early, and *Send again* starts over without the answers. For raiders without the add-on ("No add-on"), you set the response by right-clicking them, as you can change anyone's. *Award to* the first one at the GP for their response and use (hunter by class; tank from the group role, or set on the candidate by right-click, as off-hand is), or *Other award*: disenchant or bank, to a player chosen the first time and kept for the session, or another player of the group. The award goes in the ledger and in group chat, and the item shows its winner. As master looter, an item taken from a body's loot is given to its winner by master loot as you award it, or as soon as you open that body's loot again. An item that leaves the loot another way shows "In your bags" when you took it, to trade to its winner, or "Left the loot" when someone else has it.
- **Rulesets**: a GP formula and its prices set by hand, shared by the rosters that use it. A guild has a default one; more can be created, renamed and deleted (not the default one, nor one a roster uses) at the top of the GP formula page, and `/prorata roster ruleset <name>` chooses the chosen roster's. With one ruleset, there's nothing to choose.
- **GP formula** in *Options › AddOns › Prorata › GP formula*, for the ruleset chosen at the top of the page: the base, the item level step, the GP decimals (0 to 2), the quality offsets (uncommon −2, rare −1, epic 0, legendary 1), the slot multipliers, the multipliers by use, one section each for the hunter (two-handers, one-handers, ranged weapons), the tank (one-handers, shields) and the off-hand (one-handers), each with a checkbox to turn it off (that use then pays the slot's price, and nobody is asked about it), and the share off-spec and greed cost. Each value is saved when its field is left; *Defaults* puts them all back. At the top, *Test an item's GP price*: shift-click an item there to see its price with the formula as it stands. The ranks without *Change the GP prices* see the page read-only.
- **Permissions** by guild rank, in *Options › AddOns › Prorata › Permissions*: who can change the permissions, change the GP prices (the formula, an item's price), manage the rosters (create, rename, archive, delete, settings, members), and handle EP and GP (give, charge, award, decay, undo, sessions). Each goes to a rank and every rank above it, ranks 0 to 2 by default; the guild master always has them all, and no one can take *Change the permissions* from their own rank. Without a permission, its buttons are hidden and its commands refuse; everyone can still read the standings, the ledger and the prices, and answer in the loot popups. Outside a guild, everything is allowed.
- **Raid**: your group, always. Before a session, the group's leader picks its roster (the others see it as text), and the tab lists the EP each player gets at the start. The amount of a player offline, in another zone or already rewarded today is greyed: not given. The group's leader clicks an amount to give it or hold it back, can change the session EP (up to 9999) and the start bonus (up to 999) for this session only, then starts the session: its roster can no longer change, and the Standings tab switches to it (you can still choose another there). One session at a time for a group. During it, the attendees, when they joined and the EP they got; a greyed amount is still waiting, and the leader clicks it to give it. The leader ends the session.

The settings are in Options › AddOns › Prorata, one page per subject (General, GP formula, Loot, Permissions); right-click the minimap button for a menu.

## Commands

| Command | What it does |
|---|---|
| `/prorata` | Open or close the window |
| `/prorata help` | List the commands |
| `/prorata roster [all]` | The rosters, and the chosen one's settings; `all` shows the archived ones too |
| `/prorata roster create <name>` | Create a roster and choose it |
| `/prorata roster use <name>` | Choose the roster the other commands work on |
| `/prorata roster rename <name>` | Rename the chosen roster |
| `/prorata roster archive [name]` | Archive a roster, the chosen one without a name, or bring it back. An archived roster is frozen: nothing changes in it, and it is left out of the lists and the player's balances |
| `/prorata roster delete [name]` | Delete an archived roster, the chosen one without a name, with its ledger and sessions; `/prorata roster delete [name] confirm` deletes it |
| `/prorata roster ruleset [name]` | The chosen roster uses that ruleset; without a name, the rulesets |
| `/prorata roster set <setting> <number>` | Change a setting of the chosen roster: `startingEP`, `baseGP`, `minEP`, `sessionEP`, `startBonusEP`, `decayPercent` |
| `/prorata roster add [name]` | Add a player to the chosen roster: by name, the target without one; `add raid` adds the whole group |
| `/prorata roster remove [name]` | Remove a player from the chosen roster |
| `/prorata start [nolimit]` | Group leader: start a session on the chosen roster. The players online and in your zone get the session EP and the start bonus, once a day each (`nolimit`: even if already rewarded today); the others are listed. A player coming online or into your zone, or joining later, gets the session EP. Refused while you have a session open |
| `/prorata reward [name]` | Group leader: give your open session's EP, on any roster, to a player it skipped (offline, in another zone, rewarded today), without the start bonus: it is given at the start only |
| `/prorata end` | Group leader: end your open session, on any roster |
| `/prorata ep <amount> [name\|raid]` | Give EP to a player, the target or the whole group; a negative amount takes EP away |
| `/prorata gp <amount> [name]` | Correct a player's or the target's GP; a negative amount takes GP away. Not for items: they go through `/prorata award` |
| `/prorata item <item link> [GP\|reset]` | The item's price; with a whole number, set it in place of the formula's, in the ruleset of your session's roster, else of the chosen roster, whatever its use (a token gets a price this way); `reset` puts the formula's back |
| `/prorata award [<item link> [need\|offspec\|greed\|disenchant\|bank] [name]]` | Award an item to a player, need by default, at its price for that outcome (off-spec and greed are a percentage of it, 0% by default) and for the winner's use: hunter by class, tank by group role. Disenchant and bank cost nothing and are kept in the ledger for the record. In your open session's roster, else the chosen one; `/prorata undo` takes it back. Without a name, the award window opens on the item and the outcome; without anything, empty |
| `/prorata decay` | The date of the last decay; `/prorata decay confirm` reduces everyone's EP and GP by the roster's percentage |
| `/prorata undo` | Undo your last entry in the chosen roster |
| `/prorata standings [all]` | The standings in chat; `all` shows the players who aren't members too |
| `/prorata log` | The last ten entries of the chosen roster's ledger, roster changes included |
| `/prorata loot` | Open or close the loot window |
| `/prorata settings` | Open the Prorata settings |

A name is the whole name, "First Surname", or the first name alone, in any case.

## Looks

The windows use the default game look. With EllesmereUI installed, they take your EllesmereUI theme.

## Reporting a problem

Open an issue on [GitHub](https://github.com/yannlugrin/Prorata_EPGP/issues) with what you did, what you expected and what happened.
