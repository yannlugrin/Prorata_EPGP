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

## Main window: Standings

- `/prorata` opens the window, `/prorata` again or Escape closes it; it moves by its title bar and comes in front of the game's windows when clicked.
- Without a roster: "No roster yet" and how to create one. With rosters but none chosen: "No roster chosen"; the dropdown lists the active rosters and choosing one shows it.
- The list: rank, class icon, name in its class colour, EP, GP, priority; your own row has the gold bar. Hovering a row shows the exact values.
- Clicking Name, EP, GP or Priority sorts by it (names A to Z, numbers from the highest first), again reverses it; the arrow shows which. The rank stays the priority's.
- A guest in an open session shows "guest"; a player below the minimum EP shows it and keeps their rank. *Show players who aren't members* adds the others of the ledger, marked "not a member"; the footer counts members and guests.
- With the window open, a command (`/prorata ep 10`, `/prorata roster rename …`, `/prorata roster use …`) or a session reward updates it at once.
- An archived chosen roster shows in the dropdown as "(archived)"; the other archived ones aren't listed.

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
- `/prorata gp 120` on a target, then with an item link: `/prorata log` shows both, the second with its item.
- `/prorata undo`: the last entry is undone, shown "(undone)" in the log, and the standings change back.
- `/prorata decay`, then `/prorata decay confirm`: EP and GP drop by the roster's percentage; `/prorata decay` then shows its date.
- `/prorata standings`: a guest of the session is marked "guest"; after `/prorata end`, it shows only with `/prorata standings all`.
- A player with a space in their name, by whole name and by first name, in `roster add`, `ep` and `gp`.
- `/prorata roster archive Main raid` with a session open: refused until `/prorata end`. Archived, the roster is frozen: `ep`, `gp`, `decay`, `undo`, `start`, `roster add`, `remove`, `set` and `rename` each say it is archived; `standings` and `log` still read it.
- `/prorata roster archive Main raid`: hidden from `/prorata roster` (a line counts the archived ones), shown by `/prorata roster all`; archiving it again brings it back.
- `/prorata roster delete Main raid` on an active roster: refused, asking to archive it first. Archived: it says what goes, and `/prorata roster delete Main raid confirm` deletes it; the chosen roster is cleared when it was this one, and the name can be used again.
- `/reload`: everything is still there.
