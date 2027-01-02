# Prorata

An EPGP system using a dynamic formula, made to handle multiple rosters and raids.

For **World of Warcraft: Forever** only. Source code, issues and releases: [github.com/yannlugrin/Prorata_EPGP](https://github.com/yannlugrin/Prorata_EPGP).

> Everyone in your guild who uses Prorata should have the same version: the ledger is shared and checked by every player's Prorata. Please report what goes wrong or any suggestion (see [Reporting a problem](#reporting-a-problem)).

- [How EPGP works in Prorata](#how-epgp-works-in-prorata)
- [Setting up your guild](#setting-up-your-guild) (guild leader)
- [Running a raid](#running-a-raid) (raid leader)
- [Handing out loot](#handing-out-loot) (master looter)
- [What raiders see](#what-raiders-see)
- [Between raids](#between-raids) (officers)
- [Item prices](#item-prices)
- [A ledger everyone can trust](#a-ledger-everyone-can-trust)
- [The Prorata window](#the-prorata-window)
- [Settings](#settings) · [Commands](#commands) · [Reporting a problem](#reporting-a-problem)

## How EPGP works in Prorata

- **EP** (effort points) reward being there: each raid gives EP to its players, and to the players on standby.
- **GP** (gear points) are what items cost: winning an item adds its price to your GP.
- **Priority** = EP ÷ (base GP + GP). The higher your priority, the sooner you get loot. Someone who raids a lot and has won little comes first.
- The **base GP** (500 by default) keeps a new player from jumping to the top with a single raid.
- **Decay** lowers everyone's EP and GP by a percentage (15% by default), usually once a week, so that recent raids count more than old ones.
- A **minimum EP** can be set: players below it get loot only after everyone above it.

Example, with the default settings: after a raid worth 1,100 EP, a player who won nothing has a priority of 1,100 ÷ 500 = 2.2. If they then win an item worth 250 GP, it drops to 1,100 ÷ 750 ≈ 1.47.

Prices come from a formula based on the item's level, quality and slot, so you don't need a price list: every item has a price as soon as it drops. See [Item prices](#item-prices).

Everything (EP given, items won, corrections, decay) is written to a **ledger** shared by the whole guild. The standings are computed from it, on every player's computer, so everyone sees the same numbers.

## Setting up your guild

1. **Everyone installs Prorata**, in the same version. Players without it can still be given loot, but they don't see the standings, and the master looter has to enter their answers by hand.
2. **Check the permissions** in *Options › AddOns › Prorata › Permissions*. Four permissions, each given to a guild rank and every rank above it (ranks 0 to 2 by default):
   - *Change the permissions*
   - *Change the GP prices*: the formula and the prices set by hand
   - *Manage the rosters*: create, rename, archive, delete, change their settings and members
   - *Handle EP and GP*: give or take EP and GP, award items, decay, undo

   The guild master always has them all. A player without a permission doesn't see its buttons; everyone can still read the standings, the history and the prices, and answer loot rolls. If you move or remove a guild rank, check the permissions again.

   Running a raid needs no permission: any group leader can start one, and the raid's leader and master looter hand out its loot and undo their own awards. The group's master looter can also use the loot window without a raid started.
3. **Create a roster** in the **Rosters** tab (*New*). A roster is a group of players with its own standings: one for your main raid team, another for an alt run, and so on. If you come from another EPGP tool, *Import* (shown while the guild has no roster yet) creates the rosters from a standings export, with each player's EP and GP.
4. **Add the members**: by name, your target, the whole group, or many at once with *Add from the guild* (filter by rank, online or not, or by name; tick them, then *Add N players*). Each new member gets the roster's starting EP.
5. **Check the roster's settings**, on the right of the Rosters tab, then *Save*:

   | Setting | Default | What it does |
   |---|---|---|
   | Starting EP | 0 | EP given to a new member |
   | Base GP | 500 | Added to GP when computing priority |
   | Minimum EP | 0 | Below it, a player gets loot after the others |
   | Session EP | 1000 | EP each player gets for a raid |
   | Start bonus | 100 | Extra EP for being there when the raid starts |
   | Decay % | 15 | How much a decay takes off |
   | Standby % | 100 | Share of the session EP a standby player gets |
   | Standby players confirm | Yes | Standby players must click to confirm they are there |

6. **Check the GP formula** in *Options › AddOns › Prorata › GP formula* (see [Item prices](#item-prices)). The defaults work out of the box.
7. **Try it safely** with a sandbox (below) before your first real raid.

### Try it in a sandbox

A sandbox lets you test everything (raids, loot, EP, settings, even deleting a roster) without touching the real data. A rank that manages the rosters starts one from the minimap button's menu (*Sandbox*, *Start a sandbox*); the others join it from the same menu. Everyone in it sees the real rosters and standings, but nothing done there reaches them. A line at the top of the windows and "[Sandbox]" in chat remind you that you're in one.

A sandbox goes away by itself 3 days after its last use; whoever started it, or a rank that manages the rosters, can end it sooner. Being in a real raid turns sandbox mode off, so that nothing of the raid goes into the sandbox.

## Running a raid

In Prorata, a raid is a **session**: it gives EP to its players and collects the items given during it.

### Before the start

1. Form the group and set the loot method to **master loot**.
2. Open the **Raid** tab. It lists your group and the EP each player will get.
3. As group leader, pick the roster. You can change the session EP, the start bonus and the standby EP for this raid only.
4. Right-click a player to make them the raid's **bank** or **disenchanter**, if you already know who: the items sent to the bank or to disenchant go to them.
5. Click *Start session*. Two other group members with Prorata, on other accounts, confirm the start by themselves (their Prorata checks that you lead the group); you have nothing to ask them. If something is missing (no group, no master loot, not enough players with Prorata), the tab says what to do first.

Everyone in the group gets a popup when the raid starts.

### Who gets EP

- Players **online and in your zone** get the session EP and the start bonus.
- A player **offline, in another zone, or already rewarded today** on this roster is greyed and gets nothing for now. Click their amount to give it anyway, or to hold back someone's EP.
- A player who **comes online, enters your zone, or joins the group later** gets the session EP (not the start bonus).
- Players not in the roster can raid too: they show as guests in the standings.

A player gets a roster's EP from **one raid a day**. If a second raid on the same roster happens that day, they show "Rewarded today" and get nothing more.

### Standby

Players on call outside the group can still earn EP. Officers keep each roster's **standby list** in the **Standby** tab (*Add standby*); the raid leader can also add a player to their own raid only. The lists start empty every day at the daily reset.

A standby player gets the roster's *Standby %* of the session EP (or the standby EP the leader set), without the start bonus, from one raid a day. When the roster asks standby players to confirm (the default), they get their EP only once they click *Confirm my presence*, from any of their characters, while the raid is open; the raid leader or an officer can also confirm them by clicking their greyed EP. A standby player who then joins the raid's group gets the full session EP instead.

### During and after the raid

- The Raid tab shows who joined, when, the EP they got, and every item given.
- Click *End session* at the end. Players get a popup.
- If you forgot to end it, an officer or you can end it later from the **Raids** tab: players keep their EP.
- If the **master looter changes**, the new one takes the raid over by themselves.
- If the **raid leader leaves the group**, they are asked whether to end the raid or leave it to the new group leader.
- If the **raid leader goes offline** and isn't back within 5 minutes, the group leader is asked whether to continue the raid as its leader. Meanwhile the master looter keeps handing out loot.
- These popups never show during a fight.

## Handing out loot

The **loot window** opens by itself when you loot a boss as master looter. It lists the boss's items (those at or above the group's loot threshold); you can also shift-click any item into it.

### Rolling

1. Click *Roll all* to send every item to the group, or choose one item and click *Send to the group*.
2. Each raider with Prorata gets a popup per item, with their priority, and answers **Need**, **Off-spec**, **Greed** or **Pass** within the answer time (30 seconds by default). No answer counts as a pass. Where it changes the price, they tick *Off-spec as a tank* or *In the off-hand* first.
3. The answers close once everyone has answered, or when the time is up. *Close answers now* ends them early; *Send again* starts over.
4. For raiders without Prorata ("No add-on"), right-click them to set their answer. You can change anyone's answer the same way.

### Who wins

The candidates are ranked:

1. **Need**, then **Off-spec**, then **Greed**
2. Players below the roster's minimum EP come after the others
3. Then by **priority**, highest first
4. Then by a **1 to 100 roll**, to break ties (two players never get the same number on an item)

Players who can't get the item (wrong class for it, or not there when the boss died for a soulbound item) are marked "Not eligible", and their popup says why.

Click *Award to* to give the item to the first candidate. They are charged the price for their answer: the full price for need; off-spec and greed are free by default. Hunters, tanks and off-hand users may pay a different price for some weapons and shields; Prorata works it out from their class, their group role or what they ticked. The award is announced in group chat.

*Other award* gives the item to the **bank** or the **disenchanter** (no GP), or to another player of your choice (no GP).

### Getting the item to the winner

Prorata gives the item by master loot as you award it. If the winner can't receive it (too far, out of the instance), it goes to your bags: open a trade with the winner and, with *Fill trades* ticked (the default), their items are put in the trade window for you. The list is kept for 2 hours, across a `/reload` or a logout, so that nothing is forgotten.

### Random rolls

For an item everyone may want, such as a bag or a mount, tick *Random* before sending it. Players only choose *Want* or *Pass*, the winner is decided by the roll alone, and the item costs no GP. The list says who in the guild already got that item, and when.

### What happens when an item drops

*When it drops*, under the award line, sets what happens to the chosen item each time it drops: *Roll as usual*, send it straight to the bank or to disenchant, or *Ignore* it (left in the loot and never rolled: a quest item everyone has, for example). The choice is for this raid; untick *This raid only* to keep it for every raid (ranks that change the prices).

*Disenchant automatically*, on the GP formula page, sends all armor and weapons up to a chosen quality to the disenchanter as they drop.

### Mistakes

- **Undo**: right-click an awarded item in the loot window to take its award back.
- **Edit**: right-click an item in the Raid or Raids tab › *Edit the award* (or *Edit* in History) to change its winner, outcome or GP, even after the raid. Group chat announces the change.
- **Forgotten award**: the **Award** window (*Award* in the Standings tab, or the minimap button's menu) gives any item to any player, during or after a raid.

## What raiders see

- **Loot popups**: one per item, with their priority and the GP each answer would cost.
- **The master looter's loot**: a window that opens by itself when the master looter lists items, showing each item's state and, once the answers close, the ranking and the winner. Untick *Show the master looter's loot* to keep it closed.
- **Standings**, **History** and their own **player card**, like anyone.
- A popup when the raid starts and ends, and *Confirm my presence* when they are on standby.

## Between raids

These need *Handle EP and GP*, unless said otherwise.

- **Decay**: in the Standings tab, *Decay* lowers the EP and GP of the whole roster (or EP only, or GP only) by a percentage. It shows the last decay, so it isn't applied twice by mistake.
- **Corrections**: *EP/GP correction* adds or removes EP or GP for chosen players or the whole roster, with a required note. Both show each player's values after the change before you apply it.
- **History**: every entry of the roster, newest first, filtered by player, by kind or by raid. Click an entry, then *Undo* to revert it; an undo is itself kept in the history.
- **Player card**: click a player anywhere to see their EP, GP, priority and place in every roster, and every item they got.
- **Export**: *Export*, in the Standings or History tab, gives the standings or the history as text to paste into a spreadsheet, or to save as a CSV file.
- **Rosters** (*Manage the rosters*): add or remove members, change settings, *Archive* a roster you no longer use (it is frozen and hidden, and can be brought back), or *Delete* an archived one for good.

## Item prices

By default, an item's price comes from [epgpweb's formula](http://www.epgpweb.com/help/gearpoints): it grows with item level, quality and slot. For example, an epic chest of item level 70 costs 503 GP and an epic neck 251; every 30 item levels (three phases) the prices double. Prices show on every item tooltip.

In *Options › AddOns › Prorata › GP formula* (*Change the GP prices*), you can:

- change the formula's numbers, the weight of each slot, and the price for hunters, tanks and off-hand users;
- set what share of the price off-spec and greed cost (0% by default), or turn those answers off;
- turn on *Disenchant automatically*;
- test an item's price by shift-clicking it at the top of the page.

**Prices set by hand.** The **Items** tab lists the items whose price was set by hand, in place of the formula's, and those with a *When it drops* choice kept for every raid. *New price* adds one; right-click an item to change its price or go back to the formula. *Check other items' prices* shows any item's price without changing anything.

**Temporary prices.** For an item the formula can't price (a token, for example), type a GP in the loot or award window with *Temporary price* ticked. Its awards follow the price until someone confirms it in the Items tab: changing the price updates the GP of every award at that price.

**Rulesets.** A ruleset is a GP formula with its prices set by hand. A guild has one by default; create more at the top of the GP formula page if different rosters need different prices, and choose each roster's in the Rosters tab. Changing a roster's ruleset changes the price of items awarded from then on only.

## A ledger everyone can trust

- Every entry you write is shared with the guild's players who have Prorata. When you log in, you get what was written while you were away.
- Each entry is signed by its author's account. A forged or altered entry is thrown away by everyone's Prorata.
- A new player's account is registered once an officer and another player endorse it. Prorata asks them by itself while they are online; until then, that player's entries show "not confirmed yet".
- So the author of every entry is certain: if someone does something their rank shouldn't, officers see who did it in History and undo it. An entry written under someone else's name is flagged as a conflict.
- The **Audit** tab (officers) lists the conflicts, the accounts not fully endorsed yet, and the temporary prices still to confirm. A conflict left for 10 minutes is also told in chat.

## The Prorata window

Open it with `/prorata`, the minimap button, or the add-on compartment. The roster chosen at the top is the same in every tab.

| Tab | What you find there |
|---|---|
| **Standings** | Each player's EP, GP and priority, with *Award*, *EP/GP correction*, *Decay* and *Export* |
| **Raid** | Your group and the raid going on: EP, standby, bank and disenchanter, items given |
| **Raids** | Past and open raids of the roster, by day: their players, EP and items |
| **Standby** | The standby lists of every roster and open raid |
| **History** | Every entry of the roster, with filters, *Undo* and *Edit* |
| **Rosters** | The rosters, their members and their settings |
| **Items** | Prices set by hand and the items' *When it drops* choices |
| **Audit** | For officers: conflicts, accounts to endorse, temporary prices |

Right-click the minimap button for a quick menu: *Open Prorata*, the loot window, *Award*, the sandbox and *Settings*.

## Settings

In *Options › AddOns › Prorata*:

- **General**: the minimap button, the add-on compartment, and how dates are written.
- **GP formula**: the rulesets and their prices (see [Item prices](#item-prices)).
- **Loot**: the answer time, which items the loot window picks up when you aren't master looter, and whether the master looter's loot opens for you.
- **Permissions**: who can do what (see [Setting up your guild](#setting-up-your-guild)).
- **Diagnostic**: records how Prorata syncs, to help when reporting a problem.

The windows use the default game look. With EllesmereUI installed, they take your EllesmereUI theme.

## Commands

Everything can be done from the window; the commands are shortcuts. `/prorata help` lists them in game. A name is "First Surname", or the first name alone.

| Command | What it does |
|---|---|
| `/prorata` | Open or close the window |
| `/prorata loot` | Open or close the loot window |
| `/prorata award [item] [need\|offspec\|greed\|disenchant\|bank] [name]` | Award an item |
| `/prorata undo` | Undo your last entry in the chosen roster |
| `/prorata undo session [confirm]` | Undo the roster's last raid as a whole |
| `/prorata player [name]` | Open a player's card (your target without a name) |
| `/prorata standings [all]` | The standings in chat |
| `/prorata log` | The last ten entries in chat |
| `/prorata start [nolimit]` | Start a raid (`nolimit`: even for players already rewarded today) |
| `/prorata reward [name]` | Give the raid's EP to a player it skipped |
| `/prorata end` | End your raid |
| `/prorata standby [add\|remove <name>]` | Show or change the standby list |
| `/prorata standby clear [confirm]` | Empty the standby list |
| `/prorata standby confirm` | Confirm you are there as a standby player |
| `/prorata ep <amount> [name\|raid]` | Give EP to a player, your target or the whole group (negative to take some) |
| `/prorata gp <amount> [name]` | Correct a player's GP (not for items: use award) |
| `/prorata decay [confirm]` | The last decay; with `confirm`, apply the roster's decay |
| `/prorata item <item> [GP [temp]\|reset]` | An item's price; set it by hand, as temporary, or back to the formula |
| `/prorata roster [all]` | The rosters and the chosen one's settings |
| `/prorata roster create\|use\|rename <name>` | Create, choose or rename a roster |
| `/prorata roster archive\|delete [name]` | Archive (or bring back) a roster; delete an archived one |
| `/prorata roster ruleset [name] [confirm]` | Choose the roster's ruleset |
| `/prorata roster set <setting> <number>` | Change a setting: `startingEP`, `baseGP`, `minEP`, `sessionEP`, `startBonusEP`, `decayPercent`, `standbyPercent`, `standbyConfirm` |
| `/prorata roster add\|remove [name]` | Add or remove a player (`add raid`: the whole group) |
| `/prorata export [ledger]` | Export the standings or the history |
| `/prorata import` | Import a standings export |
| `/prorata sandbox [start \| join [n] \| leave \| end confirm]` | Start, join, leave or end a sandbox |
| `/prorata settings` | Open the settings |
| `/prorata sync` | What sync knows, to find why entries don't arrive |
| `/prorata keys` | The registered accounts and who endorsed them |

## Reporting a problem

Open an issue on [GitHub](https://github.com/yannlugrin/Prorata_EPGP/issues) with what you did, what you expected and what happened.
