# Changelog

All notable changes to Prorata. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- The README is rewritten for guild leaders, raid leaders and master looters: how EPGP works in Prorata, setting up the guild, running a raid and handing out loot, step by step.

### Fixed

- The *Handle EP and GP* permission's tooltip no longer says it is needed to run sessions: starting a session needs no permission, the group's leader starts it.

## [0.7.0] - 2027-01-01

The loot window decides what happens to an item when it drops (to the bank, to disenchant, ignored), the raid shares its bank and disenchanter, and an award can be edited after it was given.

Please report what goes wrong, with what you did and what you saw.

### Added

- The bank and the disenchanter are shared: written in the session, everyone sees them in the Raid and Raids tabs, on a line over the players and as a tag on their row, and a new master looter keeps them. Right-click a player in the Raid tab to make them the bank or the disenchanter, also before the session starts: the start keeps them. The session's leader, its master looter and the ranks that handle EP and GP can set them. History shows each change made in the Raid tab; players on an older version see it as "Session ended" until they update. Chosen in the loot window while awarding an item, the bank or the disenchanter rides on that award, with no entry of its own; undoing the award leaves them as they are.
- *When it drops*, in the loot window under the award line: what happens to the chosen item each time it drops. *Roll as usual*, or given at once to the bank or to disenchant, with no click. Each choice is for this raid only, written in the session, so a new master looter keeps it. Unticking *This raid only*, by the ranks that change the prices, asks "From now on, … in every raid?" and saves it in the ruleset; the box then stays unticked and greyed for that choice, with no ticking it back, and a choice made in the menu after it is for this raid only. Picking *Bank* or *Disenchant* also gives the item now; with nobody yet, it asks who first. In a session that is one ledger entry, the award: it carries this raid's choice and the player chosen then, which show in History as the award only; undoing the award undoes the award only, the choices stay. Saving for every raid writes the ruleset only. An item given this way is announced like any award, can be undone like any award, and isn't given again on its own once undone; a body holding only such items doesn't open the loot window. Players on an older version see each choice of a raid as "Session ended" in History until they update.
- *Disenchant automatically*, on the GP formula page: off by default, else uncommon, rare or epic and below. Armor and weapons of that quality or below go to the raid's disenchanter as they drop; *When it drops* says "Disenchant (rule)" for them. An item set to *Roll as usual* or *Bank* keeps that choice; *Roll as usual* saved for good (unticking *This raid only*) leaves that item out of the rule for good.
- *Ignore*, in *When it drops*: the item stays in the loot, shows "Ignored" in the list, and is never sent nor awarded, for a quest item everyone has, say. For this raid only or for good, like the other choices; set it back to *Roll as usual* to send it. Ignored items go with the awarded ones, on the next body or with *Clear*, and a body holding only ignored or automatic items doesn't open the loot window.
- The Items tab (the Prices tab before) lists the items with a choice saved for every raid too, with a *When it drops* column; right-click › *When it drops: take the choice off*, asked first, and *Set price* for an item without one. *Check other items' prices* names an item's choice under its price, saved or by the disenchant rule.
- Edit an award: *Edit* in History, or right-click an item in the Raid or Raids tab › *Edit the award*. Its winner, outcome (given and random too), GP and use change in one entry, which stays in the award's raid, even once that raid has ended. The raid's items list it as it is now, below each version it had, greyed with ", changed". Group chat says "Award changed: [item], need, 84 GP to Name → off-spec, 42 GP to Other". Whoever may undo the award may edit it. Undoing an award changed this way takes back its last change first, in History, the loot window and *Undo last award*. Players on an older version see a change in part until they update: the new GP on the first winner, and no GP for a bank or disenchant award changed to need, off-spec or greed.
- The loot window shows the sandbox's alert line on top while a sandbox is played, as the main window does, so what is done there isn't taken for real.

### Changed

- The Prices tab is now *Items*: it holds the items' choices when they drop too. Its GP columns read *Manual GP* (the price set by hand) and *Formula GP*, a little further from *Set by*.
- Loot window: right-click an awarded item to undo its award, whichever item of the list it is, not only your last award. The last award line and its *Undo last award* button are gone, and the award line moves down in their place.
- Player card: the items given to the bank or to disenchant are hidden, to keep the items players won in sight. *Show disenchanted and banked items (N)*, at the right of the item list's title when the player has some, lists them too; it is unticked each time the card opens.

### Fixed

- No error any more in battlegrounds and during boss encounters, where the game keeps the guild list hidden: Prorata reads it again once it can.
- Loot window: an item awarded again after an undo stays in the raid it dropped in, even once that raid has ended. It went to the raid open at that moment, or to none, and so left the raid's list.
- Nothing done in a sandbox carries over to the real data any more. The items listed in the loot window during a sandbox leave the list when you leave the sandbox, even after a reload; whoever held one to trade it on is told it no longer is. The bank, the disenchanter and the *This raid only* choices picked in a sandbox before a session go away with it, and never go into a real raid.
- The loot messages (the master looter's items, a popup's answer) wait while the game blocks add-on messages, and go once it allows them again, instead of being lost. A message the game refuses for good is noted in the diagnostics (*Options › Diagnostic*).
- An item sent while its message waits to go shows "Waiting to send" in the loot window, and its answer time starts once it goes, so the master looter's countdown and the players' popups end together. Removed from the list while it waits, it isn't sent.
- The answers no longer close by themselves before a player with Prorata has answered when their "received" comes late or gets lost: they wait for every group member online whose Prorata was heard (the guild sync or a "received"), shown "Waiting", until they've answered or the time is up. A player who disconnects isn't waited for.
- An item the master looter no longer has no longer stays in a player's loot window all evening when the message removing it was lost: with each new loot (looted or added by hand), and with the whole list (asked after a loading screen, or by a player joining), the master looter tells the group its list, and the windows take off the other items.
- A player whose add-on messages the game blocked while the master looter sent items gets their popups once the block ends, with the time left, instead of missing them. The master looter answers only while answers are open. The diagnostics note each of the game's add-on blocks (chat, combat, encounter…) as it starts and ends.

## [0.6.1] - 2026-12-29

A fix for the raid of 28 December, moved out of a sandbox: it shows on the day and at the time it began.

Please report what goes wrong, with what you did and what you saw.

### Fixed

- A raid whose start was written after the raid, as the raid of 28 December moved out of a sandbox, shows and sorts by when it began, in the Raids tab, the raid's page and History.

## [0.6.0] - 2026-12-25

A new way to send an item: a random roll, for an item everyone may want, ranked by the roll alone and given with no GP.

Please report what goes wrong, with what you did and what you saw.

### Added

- *Random* in the loot window, left of *Send to the group*: ticked before sending, the item goes out as a random roll, for an item everyone may want. The popups have only *Want* and *Pass*, with no priority and no GP; those who want it are ranked by their roll alone, and the note says who already got that item. It's awarded with no GP, and History says "Random". Players on an older version answer *Need* or *Pass*, *Need* counting as *Want*.

## [0.5.2] - 2026-12-24

A fix for battlegrounds: Prorata no longer acts on the game's group there.

Please report what goes wrong, with what you did and what you saw.

### Fixed

- In a battleground or an arena, Prorata leaves the game's group alone: it counts you as out of a group there, sends nothing to it, and the raid you lead waits for your return, nobody of the battleground getting into it.

## [0.5.1] - 2026-12-23

Loot fixes from the last raids: rolls are never equal, an item can be given to a player with no GP, and an item given already can be traded to someone else after an undo.

Please report what goes wrong, with what you did and what you saw.

### Fixed

- After a `/reload` or a loading screen, the master looter's loot no longer opens by itself for the items you already had: only for new ones.
- Two players never get the same 1 to 100 roll on an item: each roll is drawn among the numbers nobody has on it yet.
- A player who can't get an item no longer sees the answer buttons for a second in its roll popup: the popup opens straight with why.
- An item already given, then awarded to another player after an undo, is traded to them by whoever got it: the group is told who trades it, and *Fill trades* puts it in the trade window, on the master looter's side or the other player's (who needs this version).
- The loot window's *Other award* › *Another player of the group* gives the item to the player chosen, with no GP, as *Disenchant* and *Bank* do, even without a price or a roll. Players on an older version see it as "given" in History.

## [0.5.0] - 2026-12-20

Sync is much faster and lighter on the game, and a raid left open is no longer taken over by another group. Players who haven't updated still sync with those who have.

Please report what goes wrong, with what you did and what you saw.

### Added

- *Off-spec rolls* and *Greed rolls* in *Options › GP formula*, per ruleset, ticked by default: unticked, that answer's button is gone from the loot popups, the master looter can't choose it, and an older version's answer of it counts as a pass.
- *Options › Diagnostic*: *Record sync diagnostics*, unticked by default, records what Prorata's sync costs and exchanges, and the page shows it, ready to copy, to look into a sync problem.

### Changed

- Sync is faster and much lighter on the game. At login, everyone online says which entries they have last; a player missing some asks one player who has them, by whisper, and gets only what comes after their own last entries; if that player doesn't answer, another one is asked. A player who logs in with entries nobody else has is asked for them by everyone online, answered once on the guild channel. What a player sends no longer grows with the ledger. Entries are asked for one by one only once sync is quiet, and batches are packed one at a time, so the player answering no longer freezes for a moment. Players who haven't updated still sync as before, among themselves and with those who have.
- Signature checks take half as much time a frame, and so last twice as long.
- A batch of entries lost on the way during a sync no longer leaves entries missing: Prorata asks the same player again for just what's missing. The same when the player stops answering, or never answers (the ask lost). A player still sending isn't asked again: each part of their answer counts, so a slow answer no longer comes twice.
- A player missing many entries gets them from several players at once, each sending a share: one player for each 20 entries missing, 10 at most. A new player's whole ledger comes up to 10 times faster.
- While Prorata catches up with your guild, the line at the top of its window says so, with the entries received so far, on every tab, even before you have a roster.

### Fixed

- A raid nobody ended is no longer taken over by another group, even a day later, giving its EP again. A raid is taken over only by the group its leader is in, and never silently once its leader is gone: when they leave the group, they alone are asked whether to end it; when they're offline, or left without answering, for more than 5 minutes, the group's leader is asked whether to continue it as its leader, and it ends otherwise. A leader back within 5 minutes goes on silently; back later, nobody having taken it over, their raid ends. Meanwhile the master looter keeps awarding into it. These popups wait for the end of a fight, and 5 seconds more. The 30-minute end out of a group is gone.
- Everyone in the group gets a popup and a chat line when a raid starts (or when they join it) and when it ends, and the new leader one when they take it over.
- An award no longer goes into a raid another group plays: only into your group's.
- The group's master looter can send and award the items in the loot window whatever their guild rank, also when no open session names them, and undo their own awards: before, a master looter who wasn't an officer saw the window without its buttons.
- An officer ends a raid nobody ended straight from the Raids tab: open it, then *End session*. Before, the button only showed in History, once the raid was picked there.
- The Raids list leaves a space between the *Items* and *State* columns: they touched ("13Open").
- After a sandbox ends, the History footer no longer counts one entry as missing, unless you are in that sandbox.

## [0.4.0] - 2026-12-17

Every player of the group can now follow the master looter's loot: its items, the answers and rolls once closed, and the winners. To see it, update Prorata; an older version still answers the loot popups as before.

### Added

- The master looter's loot, for every player of the group: a window that opens by itself when the master looter lists an item, with the items, who answered what and their rolls, and the winners. *Show the master looter's loot*, in the window and in *Options › Loot*, keeps it closed when unticked.
- Players who can't get an item pass, "Not eligible": for a soulbound item, those the game won't give it to (not there when the boss died); for an item of certain classes, the players of other classes. Their popup says why, with only *Close*, and closes with the others; their answer doesn't count unless the master looter sets it by hand.

### Changed

- The *Prices* tab shows to every player again, with *Check other items' prices*: shift-click, drop or type the ID of any item to see its type, its price and where it comes from (set by hand, temporary, the formula, or none).
- The *Prices* tab: *Change price*, *Confirm price* and *Back to the formula* move to an item's right-click menu.
- The *Prices* tab and the *Check prices* window: shift-click an item to link it in the chat, ctrl-click to try it on.
- The *Prices* tab shows the chosen roster's ruleset, the roster chosen at its top as in the other tabs, in place of a ruleset dropdown.
- The *Rosters* tab: *Rename*, *Archive* and *Delete* move to a roster's right-click menu; *My default roster* moves to the members' title line; the buttons line up with their columns.
- An item awarded to a player who can't receive it by master loot (too far away, out of the instance) goes to the master looter's bags, to trade to them, in place of waiting for the loot to be opened again.
- *EP/GP correction* and *Decay* get *From the guild*: the roster's players among the guild's members, in a list to tick, as *Add from the guild* shows them.

## [0.3.0] - 2026-12-16

A clean start before the guild uses Prorata for real. Everyone in the guild who uses Prorata must update: this version doesn't talk with older ones. At the first login with it, your Prorata data is cleared once: the rosters, the history, the GP formula and item prices, the permissions and the keys registered all go. Your account's key stays: it is registered and endorsed again by itself.

An officer then brings the rosters back with *Import* (a standings export made before updating), or creates them, and sets the GP formula, the item prices and the permissions again.

Please report what goes wrong, with what you did and what you saw.

### Added

- Sandbox: test without touching the real data. From the minimap button's menu or `/prorata sandbox`, an officer starts a sandbox and the others join it: you see the real rosters and standings, and what you do stays in the sandbox. It syncs, and goes away for everyone 3 days after its last entry, or when ended. Being in a raid turns sandbox mode off.
- *Import* (beside *New roster* while the guild has no roster, or `/prorata import`): paste a standings export, and its rosters are created, their members added, and each player gets the EP and GP exported.

### Changed

- Each roster has its own ledger, and the guild one for the rulesets, the permissions and the keys. Deleting a roster now removes its ledger for good, on every player's Prorata.
- The data is cleared once, and this version talks on its own: an older version's entries can't come back.
- At login, sync brings the guild's settings first, then the rosters you're in, then the others.
- The ledger export tells a roster's creation with the settings it was made with.
- *Add standby* opens a list of the guild's members, as *Add from the guild* does: tick several and put them on standby at once.
- The *Prices* tab shows only to the ranks that can change the GP prices: it lists only the items priced by hand, which misled the members.
- An entry signed with a key nobody endorsed, while its author already has an endorsed key, shows as a conflict in History and the Audit tab: someone writing under another player's name can no longer hide it by registering their own key for them. It clears once that key is endorsed (a second computer of the player's). A conflict is told in chat after 10 minutes, not one.

## [0.2.0] - 2026-12-15

Everyone in the guild who uses Prorata must update: older versions can't read this version's messages, and they tell you so. Your data is kept.

- Temporary prices: a token nobody priced before the raid can be awarded at a GP you type, kept as its price until an officer confirms it; its awards follow the price until then.
- Adding many players to a roster at once, from the guild's members.

Please report what goes wrong, with what you did and what you saw.

### Added

- *Add from the guild* in the Rosters tab: the guild's members not in the roster, with their level, filtered by rank, online or not, and by name; tick them (or *Tick all shown*) and add them all at once, in one entry, each with the starting EP once.
- Temporary prices, for items the formula can't price (no item level, a token nobody priced before the raid): in the loot window and the award dialog, *Temporary price* (right of the GP field, ticked by default) keeps the GP typed as the item's price, marked temporary; `/prorata item <link> <GP> temp` sets one too. Its awards are temporary as well, and follow the price until it is confirmed with *Confirm price* in the Prices tab, which marks the temporary prices. The Audit tab lists the temporary prices and their awards. Everyone needs this version.

### Changed

- In the loot window, *Keep the GP typed as its price* becomes *Temporary price*: the GP typed is always kept as the item's price, temporary while ticked.

## [0.1.0] - 2026-12-15

The first stable version of Prorata, an EPGP system for World of Warcraft: Forever, with a GP formula and several rosters per guild. Your data from the betas is kept. Everyone in the guild who uses Prorata should have this version.

- Raids: the group's leader starts a raid on a roster, witnessed by two other group members. Its players get the session EP, its standby players a share, once a day; it ends by hand, or by itself once its group is gone.
- Loot: the master looter's loot window asks the group who wants each item, awards it with its GP price, and fills the trades with the winners.
- Prices: GP from a formula on the item level, slot and use, with prices set by hand for some items, shared by the rosters that use the same ruleset.
- Sharing: every entry is signed and shared with the guild's players, so everyone sees the same standings, and an officer can undo any of them.
- The window: Standings, Raid, Raids, Standby, History, Rosters, Prices and, for officers, Audit.

Please report what goes wrong, with what you did and what you saw.

### Added

- The Raid tab lists the raid's items under its players: when, which item, who got it, how (need, off-spec, greed, disenchant, bank) and for how many GP.
- A *Raids* tab: the roster's raids grouped by day, each named after the leader who started it, searched by leader or date. Click one for its players, the EP they got or why not, and its items, as the Raid tab shows them. Its *Show in History* shows the raid in History.
- A *Prices* tab: the items whose GP price is set by hand in a ruleset, with the formula's price beside it, searched by name or ID. Officers who change the GP formula add a price there, change one, or put the item back to the formula.

### Changed

- In the Raid tab, the leader's *Session EP*, *Start bonus* and *Standby EP* moved to the line under the roster's.
- History has no *Session* dropdown any more, too long with many raids: a raid is picked in the Raids tab (*Show in History*), and History names it on its top bar, with a × back to every entry.
- An award says so in chat: "Prorata: [item] awarded to Name (need, 45 GP)", in place of "Prorata: [item] to Name (…)".
- Answering a loot popup reminds you of your answer in your own chat: "Your answer for [item]: Need."

## [0.1.0-beta.4] - 2026-12-15

A beta to test the master looter's trades and raids that end by themselves. Your data is kept. Everyone in the test should update: a new player's key, and a raid's start and end, depend on the other players' Prorata too.

- Trades: with *Fill trades* (on by default), opening a trade with a winner puts the items they won from your bags in the trade window. Once traded, the item shows as given in the loot window, whose list is now kept across a /reload or a logout.
- Raids: starting one needs a group, its lead and master loot, then two witnesses. A raid ends by itself when its group is gone, or when its leader has been out of any group for 30 minutes. An officer can end a forgotten raid from the History tab.
- The GP formula's defaults changed again: an epic chest of item level 70 costs about 500 GP. A ruleset still on the defaults gets the new prices.
- The minimap button's menu opens the loot window and the award dialog.

Please report what goes wrong, with what you did and what you saw.

### Added

- *Fill trades* in the loot window, on by default: when you trade with a winner, the items they won that are in your bags go in the trade window by themselves, items shift-clicked into the list included.
- The loot window's list is kept across a /reload or a logout, for 2 hours, without the items already traded or given; answers still open are closed.
- The loot window follows your trades: an item traded to its winner shows as given, even with two identical items from one boss.
- An officer can end a raid nobody ended: in the History tab, pick it in the *Session* filter, then *End session*. Its players keep their EP.

### Changed

- A new player's key is registered sooner: when only one player can witness it and didn't answer (they may not see the new player in the guild yet), they are asked again after 1 minute instead of 5.
- The minimap button's menu: *Open Prorata* in place of *Standings*, and *Loot window* and *Award* for who awards loot.
- Out of a group, there's no session: when the session's leader has been out of any group for 30 minutes (they left it, the group broke up, or they logged back in alone; counted across logins) and nobody took the session over, it ends by itself, so that raids nobody ended don't stay open. When the last two players of its group part, the group is gone, and the session ends at once: its leader's Prorata ends it, told by theirs if the leader is elsewhere and online.
- The GP formula's defaults: base 100 and item level step 30, for phases 10 item levels apart. An epic chest of item level 70 costs 503 GP, the previous phase's items cost 79% of the new ones, and a phase's items twice those of three phases before. When a new phase comes out, multiply the base by 0.794 to keep its chest at about 500. A ruleset still on the defaults gets the new prices.
- A new roster's defaults: 1000 session EP, a start bonus of 100 EP, a weekly decay of 15%.
- Starting a session needs a group with master loot as its loot method. The Raid tab and `/prorata start` say what to do first: form a group, then set master loot, then have two other group members with Prorata to witness it.

## [0.1.0-beta.3] - 2026-12-15

A beta to test the bench and a raid's history. Your data is kept this time. Everyone in the test should update: a raid's standby players come from its leader's Prorata.

- The bench: officers put players on a roster's standby list for the day, in the new Standby tab. They get a share of each raid's EP without being in the group, from one raid a day. When the roster asks for it, they click *Confirm my presence*, from any of their characters.
- A raid's history: in the History tab, the new *Session* filter shows everything of one raid.
- The GP formula's defaults changed: an epic chest of item level 65 costs 500 GP. A ruleset still on the defaults gets the new prices.

Please report what goes wrong, with what you did and what you saw.

### Added

- A session's history: the History tab's *Session* filter shows everything of one raid (its start, leader and master looter changes, each player's EP, its awards and loot, and what was amended or undone), with its leader, master looter, players and items given in the footer. The Raid tab's *Show in History* opens it on the session shown.
- The bench: a roster's standby list, kept by officers, gives its players a part in each of its raids without being in the group, whatever raid they end up in; a leader can also add a standby player to their own raid. Two roster settings: *Standby %*, the share of the session EP they get (100% by default, no start bonus), and *Standby players confirm* (on by default): they get 0 at first, and the EP once they confirm they are there, from any character of their account. The Raid tab's *Standby EP* field lets the leader change what they get in that raid, like the session EP and the start bonus. The lists are for the day: they start empty at the daily reset, and *Clear list* empties one at once. The new Standby tab lists them for every active roster and open raid, with *Confirm my presence*, *Add standby*, *Remove* and *Clear list*; an officer or the raid's leader confirms a player by clicking their EP. Like the others, they get EP from one raid a day: the other raids that day list them with 0. A standby player who joins the group of that raid gets the whole session EP in place of their share. `/prorata standby [add|remove <name>]`, `/prorata standby clear [confirm]` and `/prorata standby confirm` do the same.

### Changed

- The GP formula's defaults: base 5.525 and item level step 10, so an epic chest of item level 65 costs 500 GP and the previous raid's items, 5 item levels lower, cost 71% of the new ones. When a new raid comes out, multiply the base by 0.707 to keep its chest at 500. A new roster's base GP is 500.

## [0.1.0-beta.2] - 2026-12-14

A beta to test the shared ledger with your guild. Everyone in the test needs this version: older ones can't read its messages. Your Prorata data is cleared once at the first login, so start fresh together.

- Every entry is shared with the guild and checked by every player's Prorata: everyone sees the same standings.
- To start a raid session, the group leader needs two other group members with Prorata, on two other accounts, to witness it. Any group leader can start one.
- Officers can undo a whole raid in one go, from History or `/prorata undo session`.
- New: the loot window with the raiders' answers, the award window, the GP formula and rulesets, the History, Rosters and Audit tabs, the player card, and export.

Please report what goes wrong, with what you did and what you saw.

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
- Every ledger entry you write is sent to the guild online once signed, and a raid's entries to the group too; the other players with Prorata add it to their ledger at once. At login, what was written while you were offline comes from the members online, and a missed entry is asked for at once; the History footer says while it syncs, and how many entries are still missing. A character who just joined a guild is told to log out and back in, the game opening the guild's add-on channel to them only then; until then, it syncs through its group with the guild's members in it. `/prorata sync` says what sync knows, to find why it doesn't happen.
- Every entry received counts at once, so every player holding the same entries has the same standings; its signature is checked afterwards, in the background and never in combat, and a forged or altered one is removed, the same on every client, and named in chat. The History footer counts the entries left to check. An entry not signed yet is never sent.
- Each player's key is registered in the guild's ledger, endorsed by other players: Prorata asks an officer online, then another member to witness the officer's endorsement, and registers the key once it holds both. An officer's key is registered as soon as they have written an entry (the guild's first one needs no endorsement), a member's with two endorsements, then again once fully endorsed. `/prorata keys` lists the guild's keys, who endorsed them, and the endorsements of yours still waiting.
- History marks an entry whose author's key isn't registered yet ("not confirmed yet"), and an entry signed with a key not registered for its author while another is (a conflict), saying why in its tooltip. A conflict not undone is told in chat on every client after a minute; entries under your name signed with another key than your computer's, one the ledger doesn't vouch for, are told to you once.
- The player card, opened by clicking a player in the Standings, Raid or Rosters tab, or `/prorata player [name]`: their class and guild rank, their keys, their EP, GP, priority and place in every active roster (member, guest or not), and the items they got across rosters; click a roster in the card to choose it: *Show in History*, *EP/GP correction* and *Award* work on it, opening the History tab on their entries, the correction on them alone, and the award window with them as the winner. The award window opened from Standings or the card shows its roster without a dropdown: the award goes to that roster; `/prorata award` keeps the dropdown. The card first chooses the main window's roster when they are in it, else the first they are in.
- Export, from the Standings and History tabs or `/prorata export [ledger]`: the standings or the ledger of the chosen roster, or of all of them, as text selected to copy, with tabs to paste into a spreadsheet or commas for a CSV file; fixed columns and plain values, so the same ledger gives the same text; each roster's and player's name comes with their ID, which a rename doesn't change.
- The Standings tooltip shows the player's keys: whether each is registered and who endorsed it, or that none is yet.
- An Audit tab, for officers: the entries in conflict, the keys not fully endorsed and who endorsed them so far, and the entries removed for a bad signature; clicking a conflict opens it in History, to undo it there.
- The Raid tab shows each player's Prorata version, "(outdated)" when behind, "Not installed" when they don't answer; a message tells you once when a newer version than yours is out.
- An account key, made at the first login, signs every ledger entry you write, in the background and never in combat; what isn't signed at logout is signed at the next login. The History tab counts the entries left to sign.
- The ledger's entries make a chain: each is named by the hash of its content and names the entries before it, so every player holding the same entries replays them in the same order, and an entry written in the same second as the one it follows still comes after it. The data of earlier test builds is cleared at the first login with this version.
- A session's start and end are ledger entries, and each player present gets an entry of their own: the session EP and the start bonus, or 0 with the reason (offline, other zone, rewarded today, held back). A player who comes online or into the zone, or whom the leader rewards, has their entry amended to the EP: the History tab shows the first greyed and the amend on top. Undoing one player's entry takes back only their EP. The sessions are rebuilt from the ledger; a session opened before this version is gone, its EP kept.
- An undo can be undone, from the History tab: its entry counts again. In a chain of amends and undos, only the last step in effect and the last undo can be undone, like an editor's undo and redo.
- When the group's lead passes, the new leader takes the open session over, witnessed; only the group's leader writes its entries.
- Every change to the rosters, the rulesets, the GP prices and the permissions is kept in the ledger, ready to be shared, and they are rebuilt from it at each load. The data of earlier test builds is cleared at the first login with this version.
- The History tab: the chosen roster's ledger, newest first, by player and kinds, with the undone entries shown or hidden; hover for the details, *Undo* on the entry chosen after a confirmation.
- The Rosters tab: the rosters with their member count, chosen by a click, archived ones shown on request; new, rename, archive or bring back, and delete (archived only, after a confirmation). The chosen roster's members with their guild rank and joining date, added by name with the game's name completion (the group, the guild, players seen before), the target or the whole group, removed by right-click; its settings and ruleset, saved or reverted together. Read-only without *Manage the rosters*, and on an archived roster.
- The settings are one page per subject under Options › AddOns › Prorata: General, GP formula, Loot, Permissions.
- Rulesets: a GP formula and its prices set by hand, shared by the rosters that use it. A default one, and more created, renamed or deleted on the GP formula page; the Rosters tab or `/prorata roster ruleset <name> confirm` chooses a roster's, after a warning that it changes the GP of the items awarded from then on. Awards price from the roster's ruleset, tooltips from your session's or chosen roster's, named when there are several.
- GP with decimals, when the ruleset keeps some: typed in the award and loot windows, the EP/GP correction and `/prorata item` (a point or a comma, 2 decimals at most), shown in awards, the log and the loot messages as they are, and in the standings and the correction and decay previews at the ruleset's decimals.
- The GP formula page, for a ruleset: base, item level step, GP decimals (0 to 2), quality offsets, slot multipliers (the off-hand weapon has its own), the multipliers by use, each use (hunter, tank, off-hand) with its own multipliers and a checkbox to turn it off, and the share off-spec and greed cost; *Defaults* puts them back, and an item shift-clicked there shows its price. Read-only without *Change the GP prices*.
- GP prices on item tooltips, from epgpweb's formula with the guild's settings (base 48.3, doubling every 26 item levels), and the price for a hunter, a tank or an off-hand where it differs.
- Witnessed sessions: any group leader can start a session, whatever their guild rank, once two other group members with Prorata, on other accounts, witness it; without them, the Raid tab hides *Start session* and says why. A new leader or a new master looter takes the session over the same way, witnessed by the previous leader (or the leader) and another member when they can. The session's leader and master looter award loot in it and undo their own entries in it, without a guild rank for it. The History tooltip names the witnesses. The data is reset once with this format, and every player needs this version.
- Undo a raid: an officer undoes a whole session in one entry, from History (*Undo* on "Session started") or `/prorata undo session confirm`: its EP, amends, awards and loot stop counting, on every client, and an open session is over. Undoing that undo brings the session back. Every player needs this version.
- A key's witness can be another officer. The officer, the witness and the key's owner must be three different accounts: an account's characters share one key, so an alt can't endorse for its own account. The data is reset once with this format, and every player needs this version: older ones' endorsements don't check.

### Changed

- One chosen roster for every tab and the commands: the Raid tab's, before a session, is no longer apart; once started, the session keeps its roster whatever the other tabs show. At login, the first roster you are a member of is chosen (the first one if you are in none, until a sync brings yours); a reload keeps the one you chose.
- *My default roster*, in the Rosters tab: the roster chosen at login for this character, instead of the first you are a member of.
- The rosters you are a member of have a thin gold bar on their left, in the Rosters tab and the roster dropdowns.

## [0.1.0-beta.1] - 2026-12-11

### Added

- Rosters, each with its own members, settings and ledger: create, rename, archive (frozen, and hidden from the lists), delete once archived, add and remove players.
- Raid sessions, started and ended by the group's leader: the players online and in the leader's zone get the session EP and the start bonus, once a day each; the others get it once online and in the zone, or when the leader gives it.
- Every roster change recorded in its ledger: created, renamed, settings, members, archived.
- EP and GP by command, decay, undo, standings (EP / (base GP + GP)) and the ledger's last entries in chat.
- The Prorata window, with the Standings tab: the chosen roster's standings, sortable by column, guests marked, the players who aren't members on demand.
- The Raid tab: your group and its one session. Start it on the roster you pick there, with its session EP and start bonus, clicking the amounts to give or hold back the EP (those of offline, other-zone and already-rewarded players greyed), then follow its attendees, give the EP to one still waiting, and end it.
- Settings in Options › AddOns, a minimap button, an add-on compartment entry and the `/prorata` commands.

[Unreleased]: https://github.com/yannlugrin/Prorata_EPGP/compare/0.7.0...HEAD
[0.7.0]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.7.0
[0.6.1]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.6.1
[0.6.0]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.6.0
[0.5.2]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.5.2
[0.5.1]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.5.1
[0.5.0]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.5.0
[0.4.0]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.4.0
[0.3.0]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.3.0
[0.2.0]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.2.0
[0.1.0]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.1.0
[0.1.0-beta.4]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.1.0-beta.4
[0.1.0-beta.3]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.1.0-beta.3
[0.1.0-beta.2]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.1.0-beta.2
[0.1.0-beta.1]: https://github.com/yannlugrin/Prorata_EPGP/releases/tag/0.1.0-beta.1
