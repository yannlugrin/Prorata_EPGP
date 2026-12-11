# Prorata // In-Game Test Plan

Manual tests in the WoW: Forever client, for what can't be checked offline: the real game API and the server. For the code, see [README-Technical.md](README-Technical.md).

## Loading

- The AddOns list at the character selection screen shows Prorata with its icon, and its version (`Dev` from a clone).
- Logging in prints no Lua error (`/console scriptErrors 1`).
- `/prorata help` lists the commands; `/prorata settings` opens Options › AddOns › Prorata.

## Launcher

- The minimap button: click opens or closes the window; right-click opens a menu with Standings and Settings; its tooltip says so.
- The add-on compartment entry opens or closes the window.
- Unchecking *Show minimap button* or *Show in the add-on compartment* hides it, and it stays hidden after `/reload`.

## Item tooltips

- An uncommon to legendary item that can be equipped (in your bags, a chat link, the character sheet, a vendor) shows "Prorata: N GP": at item level 65, an epic chest 273, epic shoulders 204, an epic neck 136; a rare one half of that. A shirt, a tabard, a common item or a non-equippable one shows nothing.
- Where the use changes the price, it follows in brackets on the same line: a two-hander "Prorata: N GP (hunter: M)" (half), a one-hand weapon "(hunter, tank or off-hand: M)" (a third), a main-hand one "(hunter or tank: M)" (a third), a shield "(tank: M)" and a bow, gun or crossbow "(hunter: M)" (three times); a wand has no brackets.
- No off-spec or greed line: both cost 0% by default.

## Main window: Standings

- `/prorata` opens the window, `/prorata` again or Escape closes it; it moves by its title bar and comes in front of the game's windows when clicked.
- Without a roster: "No roster yet" and how to create one. With rosters but none chosen: "No roster chosen"; the dropdown lists the active rosters and choosing one shows it.
- The list: rank, class icon, name in its class colour, EP, GP, priority; your own row has the gold bar. Hovering a row shows the exact values.
- Clicking Name, EP, GP or Priority sorts by it (names A to Z, numbers from the highest first), again reverses it; the arrow shows which. The rank stays the priority's.
- A guest in an open session shows "guest"; a player below the minimum EP shows it and keeps their rank. *Show players who aren't members* adds the others of the ledger, marked "not a member"; the footer counts members and guests.
- With the window open, a command (`/prorata ep 10`, `/prorata roster rename …`, `/prorata roster use …`) or a session reward updates it at once.
- An archived chosen roster shows in the dropdown as "(archived)"; the other archived ones aren't listed.

## Main window: EP/GP correction and decay

- The Standings footer has *EP/GP correction* and *Decay* on the right, the counts left of them; on an archived roster (`/prorata roster archive`, then choose it) neither button shows.
- *EP/GP correction*: the dialog names the roster. *Apply to* is *Whole roster (N members)*, the list shows every member, *Apply* is disabled until an amount is typed. *Chosen players*: the list is empty with how to add players.
- Only the roster's players can be added: its members, and anyone in its ledger (a guest, a former member). *From the group* lists *Everyone in the group* and the group's players of the roster ("No player of this roster in the group." when there's none). *Target* adds your target; a player neither a member nor in the ledger: "<name> isn't in <roster>: not a member, nor in its ledger." in red; no target or a mob: "No player of this roster found.".
- *Name*: typing shows the game's name completion box (as for whispers) with the roster's players whose name or surname starts with the text, those in the group first in the group's colour; Tab or the arrows move in it, Enter or a click adds the one picked. A name typed whole, or a first name only one of them has, then *Add* or Enter adds them; anything else: "No player of this roster found.". Escape closes the box first, then leaves the field. A player is never listed twice. Hovering a row says a click takes them off; clicking does.
- *Change* *Add EP*, amount 50: every row shows its EP as "new (+50)" and the priority's change; *Remove GP* shows the GP lowered. Only digits, 5 at most; with 0 or empty, *Apply* is disabled.
- *Apply to* *Whole roster (N members)*: the *Add* and *Name* lines hide, the list is every active member, clicks do nothing.
- *Apply* with a note: the chat line, the dialog closes, the Standings tab shows the new values; `/prorata log` shows the correction with its note in brackets, `/prorata undo` reverts it. *Cancel* or Escape closes without a change.
- *Decay*: *Apply to* *Whole roster (N players)*, N counting everyone with EP or GP, the Add and Name lines hidden; the roster's decay percentage, "Weekly decay" as note, the last decay ("Last decay: date by name, today / yesterday / N days ago", or "No decay yet on this roster."), every player with EP or GP and their values after it, the button "Decay 10%" following the typed percentage. Percentage 0 or above 100: the button is disabled. Right of the percentage, a dropdown on *% of EP and GP*; *% of EP only* leaves the GP column unchanged in the preview, *% of GP only* the EP column. Decaying EP only: the chat line and `/prorata log` say "EP decay of 10% …", and only the EP drop in the Standings tab; `/prorata undo` brings them back.
- *Apply to* *Chosen players*: the Add and Name lines appear and work as in the correction dialog (group, target, name completion, click a row to take it off); the empty list says how to add players. Decaying applies to them alone (chat: their name, or "N players"); the last decay line shows it.
- The note is required in both: emptied (or only spaces), the status says "A note is required." and the button is disabled; typing one enables it again.
- Both dialogs open and overlapping: the last opened is whole in front; clicking the other brings it whole in front.
- With either dialog open, a change elsewhere (`/prorata ep 10`) updates its preview at once; archiving the roster closes it.

## Main window: Raid

Alone, the group is you; with a friend, try the greyed players too.

- Without a roster: "No roster yet" and how to create one.
- No session open: the leader has a *Roster* dropdown with the active rosters, set to the roster chosen in the Standings tab. Picking another one changes the amounts below but not the Standings tab. A member who isn't the leader sees the roster as text, and the session EP and the start bonus as a line of text, with no fields and no *Session EP once a day* checkbox.
- The group is listed with its state (short tags on one line: "Guest" for a player who isn't a member, nothing for a member) and the EP at start (session EP + start bonus), white. No row is greyed, only amounts.
- *Session EP* and *Start bonus* (leader only) show the roster's settings. Typing changes every amount at once; only digits, at most 4 for the session EP (9999) and 3 for the bonus (999); emptied, it counts as 0. Picking another roster, or starting the session, brings back the roster's settings.
- A player offline, in another zone or already rewarded today has a grey amount, with the reason in the state. As the leader, an amount turns gold under the mouse with a tooltip; a click greys a white amount ("Held back") or whitens a grey one ("Given", after the reason: "Offline, Given"); the footer counts who gets the EP. Unticking *Session EP once a day* whitens the amounts of the players rewarded today.
- As a member who isn't the leader: the amounts don't react to the mouse, no *Start session* button, and the footer says only the leader starts one.
- *Start session* on a roster other than the chosen one, after changing both amounts: the chat line gives that roster and the typed amounts; the roster is now text, no dropdown; the Standings tab shows that roster, and choosing another one there leaves the Raid tab on the session. The tab shows "Started by you at …", the session's amounts after the roster name, every attendee with "At start" and the EP they got, white.
- With the session open, `/prorata start` is refused ("You already have a session open, on …"); `/prorata roster use` another roster, then `/prorata end`: the session ends all the same.
- A player held back at the start shows "Held back" with a grey amount; one who left the group shows "Absent", and doesn't get the EP when the check runs (wait 10 seconds); clicking the amount gives the session EP alone, without the start bonus. A player who joins later shows their arrival time and gets the session's EP, not the roster's (change the roster's with `/prorata roster set sessionEP` to check).
- The Standings tab shows the new EP at once, and the guests as "guest".
- *End session*: the tab is back to the group, the dropdown back, ready for another session. A member who isn't the leader sees no clickable amount and no *End session*.

## Rosters, sessions and the ledger (commands)

Alone, the group is the player; in a group, try it with a friend too.

- `/prorata roster create Main raid`: created and chosen; `/prorata roster` lists it with its settings.
- `/prorata roster set startingEP 50`, then `/prorata roster add` on a target: the player joins with 50 EP; removing and adding them again gives nothing more.
- `/prorata roster add raid`: every group member is added.
- `/prorata start` as the group's leader: the players online and in your zone get the session EP and the start bonus; an offline player and one in another zone are listed as skipped. As a member who isn't the leader: refused.
- The offline player logs in, the other one comes into your zone: within 10 seconds each gets the session EP, with a line in chat. A player who joins the group gets it too; leaving and joining again gives nothing more.
- `/prorata reward <name>` on a skipped player: the session EP, without the start bonus; a second time: refused.
- `/prorata end`, then `/prorata start` again the same day: the players rewarded by the first session are skipped as "already rewarded today"; with `/prorata start nolimit` they aren't. After the daily reset, they are rewarded again.
- `/prorata log`: the roster's changes are listed (created, settings, members added), and `/prorata undo` skips them.
- `/prorata gp 120` on a target: `/prorata log` shows it as a correction. With an item link in it: "An item is awarded with /prorata award …", nothing charged.
- `/prorata undo`: the last entry is undone, shown "(undone)" in the log, and the standings change back.
- `/prorata award <item link>` on a target: need, at the tooltip's price ("273 GP to … (need) [item]"); the Standings tab shows the GP. `/prorata award <link> greed <name>`: 0 GP, "(greed)". `/prorata award <link> disenchant <name>` and `bank`: "[item] to … (disenchant)", no GP, and the player doesn't appear in the standings for it. A hunter winning a two-hander, a bow or a one-hander pays its hunter price, "(need, hunter)"; a player set as tank in the group winning a shield or a one-hander pays the tank price, "(need, tank)". An item without a price (a token, a common item): "No price for …", the `item` command named.
- `/prorata item <link>`: "<item>: N GP, set by the formula.", as the tooltip; a weapon, shield or ranged weapon with the use price in brackets, "N GP (hunter or tank: M), set by the formula." `/prorata item <link> 300`: "price set to 300 GP"; the tooltip now says "Prorata: 300 GP (set price)", without the hunter/tank price; `/prorata item <link>` says "set by <player> on <date>"; `/prorata award <link>` charges 300, to a hunter too, without "(need, hunter)". A token: no price, then `/prorata item <token> 500` gives it one, on its tooltip and in awards. `/prorata item <link> reset`: back to the formula. `/prorata item <link> abc`: the usage line. `/prorata undo` takes back the last award.
- `/prorata decay`, then `/prorata decay confirm`: EP and GP drop by the roster's percentage; `/prorata decay` then shows its date.
- `/prorata standings`: a guest of the session is marked "guest"; after `/prorata end`, it shows only with `/prorata standings all`.
- A player with a space in their name, by whole name and by first name, in `roster add`, `ep` and `gp`.
- `/prorata roster archive Main raid` with a session open: refused until `/prorata end`. Archived, the roster is frozen: `ep`, `gp`, `decay`, `undo`, `start`, `roster add`, `remove`, `set` and `rename` each say it is archived; `standings` and `log` still read it.
- `/prorata roster archive Main raid`: hidden from `/prorata roster` (a line counts the archived ones), shown by `/prorata roster all`; archiving it again brings it back.
- `/prorata roster delete Main raid` on an active roster: refused, asking to archive it first. Archived: it says what goes, and `/prorata roster delete Main raid confirm` deletes it; the chosen roster is cleared when it was this one, and the name can be used again.
- `/reload`: everything is still there.
