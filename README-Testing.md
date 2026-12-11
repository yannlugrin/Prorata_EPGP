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

## Rosters, sessions and the ledger (commands)

Alone, the group is the player; in a group, try it with a friend too.

- `/prorata roster create Main raid`: created and chosen; `/prorata roster` lists it with its settings.
- `/prorata roster set startingEP 50`, then `/prorata roster add` on a target: the player joins with 50 EP; removing and adding them again gives nothing more.
- `/prorata roster add raid`: every group member is added.
- `/prorata start` as the group's leader: the players online and in your zone get the session EP and the start bonus; an offline player and one in another zone are listed as skipped. As a member who isn't the leader: refused.
- The offline player logs in, the other one comes into your zone: within 10 seconds each gets the session EP, with a line in chat. A player who joins the group gets it too; leaving and joining again gives nothing more.
- `/prorata reward <name>` on a skipped player: the session EP, and the start bonus for one there at the start; a second time: refused.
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
