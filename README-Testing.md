# Prorata // In-Game Test Plan

Manual tests in the WoW: Forever client, for what can't be checked offline: the real game API and the server. For the code, see [README-Technical.md](README-Technical.md).

## Loading

- The AddOns list at the character selection screen shows Prorata with its icon, and its version (`Dev` from a clone).
- Logging in prints no Lua error (`/console scriptErrors 1`).
- `/prorata help` lists the commands; `/prorata settings` opens Options › AddOns › Prorata.
- The first login with this version clears the data of earlier test builds: no roster, an empty ledger and History, no open session, the GP formula and the permissions back to their defaults. The account's key stays. Later logins and `/reload`s keep everything.
- The account's key: after the first login and a logout, `WTF\Account\<account>\SavedVariables\Prorata.lua` has `["key"]` under `["global"]`, with a `seed` and a `public` of 64 hexadecimal characters each. Another character of the account logging in keeps the same key; deleting `["key"]` from the file (game closed) makes a new one at the next login.
- The chain: after creating a roster and a few entries, then a logout, each entry under `["entries"]` is keyed by 32 hexadecimal characters, and every one but the first has `["parents"]` naming the entry written just before it. A session started right after its roster is created (the same second) opens normally.
- Signing: every entry has `["pubkey"]`, the account's `public`, and, once signed, `["sig"]` of 128 hexadecimal characters. Start a session with several players: the History footer says "N entries, M to sign" and drops back to "N entries" within a few seconds, without a freeze. Enter combat right after writing (a target dummy): the count stays until combat ends. `/reload` (or log out) right after a session start: the entries left unsigned are signed after the login.

## Live sending (two clients)

Both characters in the guild, both with this build; the second one is enough as a level 1 character.

- Each client writes an entry (a correction, a roster created): the other's History shows it within a few seconds, with the author's name; the Standings tab follows. Both footers end at "N entries", the same N. Logged out, then `SavedVariables\Prorata.lua` of both: the same entry IDs.
- In a group: the leader starts a session; the other client's Raid tab shows the open session with its players, and its History the start and each player's entry. An amend, an undo, an award or the end shows up too.
- Out of the group, an officer's correction still reaches the other client (guild channel); a raid entry reaches a group member outside the guild (if a third character is at hand).
- Enter combat right after writing: nothing goes out until combat ends (the entry is signed first), then it arrives.

## Sync (two clients)

- One client logged out; the other writes entries (a roster, a session with its players, an undo). The first logs in: within about 10 s its History shows them all and its standings match, while the footer says "Syncing", then "M to check" counting down (about half a second an entry, after its own entries to sign); at the end "N entries", the same N as the other's. Logged out: both `SavedVariables\Prorata.lua` hold the same entry IDs, and each entry's ID under `checked`.
- Log out while entries are still to check: at the next login the footer counts them again, and they are checked.
- In combat, the count to check stops; it goes on after.
- Write an entry in combat on one client and log out before combat ends: the other client never receives it unsigned; it arrives after the author's next login, signed.
- Both write while apart (each logged in alone in turn), then both log in: each gets the other's entries; the next entry written joins both branches.
- A client that holds entries with gaps (from before this build) fills them at its next login.
- A new character in the guild, on an empty ledger: it gets the whole ledger, rosters and sessions included.
- In a boss fight, the logging-in client's sync waits until the fight ends.
- Joining a guild: a character not in the guild, with no data for it (its guild's data removed from `SavedVariables` while logged out), is invited while logged in. On Forever the guild's add-on channel doesn't work for a new member until they relog: chat says "You joined <guild>: log out and back in so that Prorata syncs with your guild.", the same line shows at the top of the Prorata window on every tab until the relog (or until it leaves the guild), and nothing comes through the guild. A `/reload` after joining hides the message: the character then counts as in the guild at login. Grouped with a guild member, it syncs through the group within about 15 s: invite it, or join it, and its History fills. After a relog, it syncs through the guild and no message shows. `/prorata sync` on both clients tells where a sync stops: no guild shown, heads not sent, the guild message refused by the game, no message received, or the newcomer's messages ignored by the other. If the game doesn't show the guild to the new member (the guild panel empty, a known Forever bug), nothing goes through the guild until it does; the sync starts as soon as it does, or at the next login.
- A live entry counts at once on the other client, and shows in "to check" for about half a second.

## Keys (two clients)

- An officer (a rank that manages the rosters) who has written an entry: within about 20 s of login (after sync), `/prorata keys` lists "<name>, key <8 characters>: the guild's first key" on both clients, the first officer to do so in the guild; nothing new shows in History. Later officers get "waiting for an officer's and a witness's endorsement".
- A player whose rank doesn't manage the rosters gets no key entry, and `/prorata keys` says "Your key <8 characters> isn't registered in this guild yet."; nor does a character who wrote nothing.
- The other client checks the key entry like any entry ("to check" counts it, then drops).
- Rank index check, on any character: `/dump C_Club.GetMemberInfoForSelf(C_Club.GetGuildClubId()).guildRankOrder` is `/dump (select(3, GetGuildInfo("player")))` plus 1 (the guild master: 1 and 0).
- Endorsements (an officer and another member online, both on this build): within about 40 s of the member's login, `/prorata sync` on the officer counts a `K` received and an `N` sent, with "Last whisper, to <member>: sent …", and on the member a `K` sent and an `N` received; the officer's `/prorata keys` says "Endorsements you gave this session: <member>.", the member's "Endorsements of your key waiting for its key entry: <officer>.", kept after a relog (`endorsing` in the saved file). Nothing more with two accounts: a witness needs a third.
- Three accounts (an officer and two members): the first member gets the officer's endorsement, then the other member's as a witness; its `/prorata keys` then lists "<member>, key …: fully endorsed (endorsed by <officer> (officer), <witness>)", the witness marked "(officer)" too when it is one, on every client, and the "waiting" line is gone.
- Three accounts, an officer witnessing: a member holding an officer's endorsement and an officer of a third account online: within about 20 s, the member's client asks that officer to witness and writes its full key entry.
- A witness who doesn't answer: three accounts, the member's only possible witness not seeing them in its guild list (just joined the guild), or its Prorata turned off then back on with a /reload: the member's client asks that witness again about 1 minute later, not 5; once the witness answers, the full key entry is written.
- An alt can't endorse for its own account: with an alt of the officer's account online (the officer offline), the member's key stays waiting for a witness; `/prorata sync` on the member counts no `K` sent to the alt. With only two accounts, no key but the root gets fully endorsed.
- Not confirmed yet: give *Handle EP and GP* to the member's rank, and have the member give EP to someone. On both clients, History shows the ready check's waiting mark in front of the line, and its tooltip "Not confirmed yet: its author's key isn't registered in the guild yet."; no chat alert. Put the permission back after.
- Conflict: with both games closed, an entry under the officer's name, signed with a made-up key, is added to the member's saved file (a scratch script: a correction of 100 EP to the member). The member logs in: History shows the alert mark in front of it ("Conflict: …" in its tooltip), and about 10 minutes after login chat says once "Entries under <officer>'s name (1) are signed with a key not endorsed for them: an officer should check them.". The officer logs in: the entry arrives, with the same mark; chat says once "Entries under your name (1) were signed with another key than this computer's: …", and not after a relog. The officer undoes it: no more conflict alert at the next login (the mark stays on the undone line).
- Audit tab: on an officer (*Manage the rosters*), the window has an *Audit* tab after *Rosters*; on a member without it, no tab (and it goes or comes back at once when the permission changes, the window open). It lists, newest first: the forged test entry ("Conflict, undone", greyed), "Okrag Sorn, key c7adcc69: First key, not endorsed", and a member's key once it signed something in the ledger ("No key entry", or "Not fully endorsed" with the endorsers so far in its tooltip); a member who wrote nothing isn't listed. Clicking a conflict opens History on its roster with the entry chosen and in view, every filter cleared; Undo works from there. The footer counts the conflicts not undone, the keys and the removed entries.
- Standings tooltip: hovering the officer with the root key shows, under Priority, "Key <8 characters>: the guild's first key" (gold); a member with a key entry, "Key …: waiting for an officer's and a witness's endorsement" or "Key …: fully endorsed", then "Endorsed by <names>." (each one whose rank is an officer's marked "(officer)"); a player without a key entry, "No key registered yet." (grey). A player with two keys has a line for each.
- A member who wrote an entry (a session started as group leader) and holds two endorsements writes a provisional key entry ("waiting for an officer's and a witness's endorsement"), then the full one once witnessed: two key entries, never a third.

## Trusting the chain (two clients)

Okrag Sorn (officer, the guild's first key) and the second account's character, Bank Storn.

- After updating both clients, the guilds' data is reset once (this build's format); the account's key stays. Prorata registers the keys again by itself.
- Bank Storn without *Handle EP and GP*: no *Award*, *EP/GP correction*, *Decay* or *Undo*, and `/prorata ep 10 <name>` says "Votre rang de guilde ne permet pas de gérer les EP et les GP.".
- Okrag gives *Handle EP and GP* and *Manage the rosters* to Bank Storn's rank: on Bank Storn, the buttons show at once, with no wait for its key, and what it does (a roster created, a correction) counts on both clients, its name in History.
- Okrag undoes Bank Storn's correction in History: it no longer counts on either client.
- Nothing shows "not allowed" anywhere, and `/prorata keys` says nothing about ranks.

## Witnessed sessions (three accounts)

Every test that starts a session needs this setup: the leader and two other group members with Prorata on this build, on three accounts, in the same guild, each with a key entry in the ledger (`/prorata keys` lists the three; a key waiting for its endorsements counts). Leader A (any rank, *Handle EP and GP* removed from it to check), members B and C.

- After updating the three clients, the guilds' data is reset once (this build's format), then the keys register again by themselves.
- A alone: the Raid tab shows no *Start session*, and the footer says "Form a group to start a session."; `/prorata start` says the same.
- A with B, group loot: "Set the loot method to Master Looter to start a session.". B, not the leader: "Only the group's leader starts a session.".
- A with B only, master loot: "Two other group members with Prorata, on other accounts, must be here to witness the start."; `/prorata start` says the same. With an alt of B's account in place of C: the same.
- A, B and C, master loot set, then back to group loot: *Start session* goes and the master loot line comes back.
- A, B and C grouped, A leader, master loot: *Start session* shows. Click it: the footer says "Waiting for two group members to witness the start." and the button is disabled; within a few seconds the session starts, the chat line as before. `/prorata sync` on A counts two `W` sent and two `V` received; on B and C, one `W` received and one `V` sent.
- In History, hover "Session started": its tooltip says "Witnessed by B, C." (in any order).
- A (no rank for EP and GP) awards an item in its session from the loot window or the award window, then undoes it with *Undo last award* and from History: all work. Out of the session (ended), the award buttons are hidden again.
- Master looter: A sets master loot to B. Within 10 s, B's chat says "You are the master looter of the session on <roster> now."; A's Raid tab shows "…, master looter B". History shows "Master looter of the session taken over", its tooltip "Witnessed by A, C.". B (no rank for EP and GP) awards an item in the loot window; A's and C's History show it.
- Lead: A passes the lead to C. Within 10 s, C's chat says "You lead the session on <roster> now."; History shows "Session taken over", its tooltip "Witnessed by A, B.". C ends the session.
- The previous leader gone: start again with A as leader, then A leaves the group; the game gives the lead to B or C. With only B and C left, nobody takes the session over (one witness at most), so about 30 minutes later A's Prorata ends it: History shows "Session ended" by A. Start again, A leaves the group as before, then C leaves B's group (the group is gone): within seconds, with A online, History shows "Session ended" by A. With a fourth player with Prorata on a fourth account in the group, the new leader takes it over within a minute, witnessed by the two others, and it doesn't end.
- Out of a group, there's no session: start again, then B leaves A's group, then C (the group is gone): at once, History shows "Session ended" by A, with no chat line. Start again, then A leaves the group, B and C staying in it: 30 minutes later, History shows "Session ended" by A; before that, nothing is written in it. Start again, A leaves the group, logs out 10 minutes later, and logs back in alone 10 minutes after that: about 10 minutes after the login (30 minutes since A left), the session ends. Start again, A logs out in the group, then B and C leave: A is offline, so nobody tells A; about 30 minutes after A logs back in alone, the session ends. Rejoining a group before the 30 minutes starts the count over. A /reload in the group, or a disconnect back in the group, doesn't end it.

## Versions

- The Raid tab's *Version* column, in a group: your own version (`Dev` unpackaged); the other client's a few seconds after joining. A player without Prorata: empty, then "Not installed" after about 10 s.
- With two different packaged builds (an older tag on one client): the older one shows "<version> (outdated)" in red, and that client's chat says once "Prorata <newer> is out, you have <older>: update it to stay in step with your guild." Two `Dev` builds: no "outdated", no message.

## Launcher

- The minimap button: click opens or closes the window; right-click opens a menu with *Open Prorata* (the window), *Loot window* (opens or closes it), *Award* (the award dialog) and *Settings*; its tooltip says so. Without a rank that handles EP and GP, and outside a session you lead or are master looter of, the menu has only *Open Prorata* and *Settings*.
- The add-on compartment entry opens or closes the window.
- Unchecking *Show minimap button* or *Show in the add-on compartment* hides it, and it stays hidden after `/reload`.
- *Date format* (General page): three choices with the 31st of December as example, "Day first: 31/12/2026", "Month first: 12/31/2026", "Year first: 2026-12-31"; day first at first. Choose one: the History tab (Time column and tooltips), `/prorata log`, the decay window's last decay and the Rosters tab's joined dates follow at once, the window open or not; it stays after `/reload`. The times stay 24-hour.

## Item tooltips

- An uncommon to legendary item that can be equipped (in your bags, a chat link, the character sheet, a vendor) shows "Prorata: N GP": at item level 65, an epic chest 448, epic shoulders 336, an epic neck 224; a rare one half of that. A shirt, a tabard, a common item or a non-equippable one shows nothing.
- Where the use changes the price, it follows in brackets on the same line: a two-hander "Prorata: N GP (hunter: M)" (half), a one-hand weapon "(hunter, tank or off-hand: M)" (a third), a main-hand one "(hunter or tank: M)" (a third), a shield "(tank: M)" and a bow, gun or crossbow "(hunter: M)" (three times); a wand has no brackets.
- No off-spec or greed line: both cost 0% by default.

## Main window: Standings

- `/prorata` opens the window, `/prorata` again or Escape closes it; it moves by its title bar and comes in front of the game's windows when clicked.
- Without a roster: "No roster yet", "Create one with the button below." and a *New roster* button; it asks for the name, then the Rosters tab opens on the new roster, chosen. Without *Manage the rosters*: no button, "An officer creates the rosters in the Rosters tab.". With rosters but none chosen: "No roster chosen"; the dropdown lists the active rosters and choosing one shows it.
- The list: rank, class icon, name in its class colour, EP, GP, priority; your own row has a thin gold bar on its left; the row under the mouse lights up. Hovering a row shows the exact values, and the player's keys (Keys above).
- Clicking Name, EP, GP or Priority sorts by it (names A to Z, numbers from the highest first), again reverses it; the arrow shows which. The rank stays the priority's.
- A guest in an open session shows "guest"; a player below the minimum EP shows it and keeps their rank. *Show players who aren't members*, right of the roster dropdown (hidden without a roster), adds the others of the ledger, marked "not a member"; the footer counts members and guests.
- With the window open, a command (`/prorata ep 10`, `/prorata roster rename …`, `/prorata roster use …`) or a session reward updates it at once.
- An archived chosen roster shows in the dropdown as "(archived)"; the other archived ones aren't listed.

## Main window: EP/GP correction and decay

- The Standings footer has the counts on the left, *Award*, *EP/GP correction* and *Decay* on the right; on an archived roster (`/prorata roster archive`, then choose it) none of the buttons shows.
- Every checkbox (*Show players who aren't members*, *Session EP once a day*, the award window's *Tank* and *Off-hand*) toggles when its label is clicked too, skinned or not, in English and French; clicking just past the label's end does nothing.
- *EP/GP correction*: the dialog names the roster. *Apply to* is *Whole roster (N members)*, the list shows every member, *Apply* is disabled until an amount is typed. *Chosen players*: the list is empty with how to add players.
- Only the roster's players can be added: its members, and anyone in its ledger (a guest, a former member). *From the group* lists *Everyone in the group* and the group's players of the roster ("No player of this roster in the group." when there's none). *Target* adds your target; a player neither a member nor in the ledger: "<name> isn't in <roster>: not a member, nor in its ledger." in red; no target or a mob: "No player of this roster found.".
- *From the guild* (right of *Target*): the *Choose players* window lists the guild's members who are the roster's players (members, and anyone in its ledger) and not chosen yet, with level, guild rank and status; *Ranks*, *Online only* and the search filter it. Tick some, *Add N players*: they're in the correction's list, and the window closes. Everyone chosen: "No player of this roster in the guild left to choose.". Closing the correction dialog closes it too. The same in *Decay*.
- *Name*: typing shows the game's name completion box (as for whispers) with the roster's players whose name or surname starts with the text, those in the group first in the group's colour; Tab or the arrows move in it, Enter or a click adds the one picked. A name typed whole, or a first name only one of them has, then *Add* or Enter adds them; anything else: "No player of this roster found.". Escape closes the box first, then leaves the field. A player is never listed twice. Hovering a row says a click takes them off; clicking does.
- *Change* *Add EP*, amount 50: every row shows its EP as "new (+50)" and the priority's change; *Remove GP* shows the GP lowered. Only digits, 5 at most; with 0 or empty, *Apply* is disabled.
- *Apply to* *Whole roster (N members)*: the *Add* and *Name* lines hide, the list is every active member, clicks do nothing.
- *Apply* with a note: the chat line, the dialog closes, the Standings tab shows the new values; `/prorata log` shows the correction with its note in brackets, `/prorata undo` reverts it. *Cancel* or Escape closes without a change.
- *Decay*: *Apply to* *Whole roster (N players)*, N counting everyone with EP or GP, the Add and Name lines hidden; the roster's decay percentage, "Weekly decay" as note, the last decay ("Last decay: date by name, today / yesterday / N days ago", or "No decay yet on this roster."), every player with EP or GP and their values after it, the button "Decay 10%" following the typed percentage. Percentage 0 or above 100: the button is disabled. Right of the percentage, a dropdown on *% of EP and GP*; *% of EP only* leaves the GP column unchanged in the preview, *% of GP only* the EP column. Decaying EP only: the chat line and `/prorata log` say "EP decay of 10% …", and only the EP drop in the Standings tab; `/prorata undo` brings them back.
- *Apply to* *Chosen players*: the Add and Name lines appear and work as in the correction dialog (group, target, name completion, click a row to take it off); the empty list says how to add players. Decaying applies to them alone (chat: their name, or "N players"); the last decay line shows it.
- The note is required in both: emptied (or only spaces), the status says "A note is required." and the button is disabled; typing one enables it again.
- Both dialogs open and overlapping: the last opened is whole in front; clicking the other brings it whole in front.
- With either dialog open, a change elsewhere (`/prorata ep 10`) updates its preview at once; archiving the roster closes it.

## Player card

- In Standings, the tooltip ends with "Clic : ouvrir la fiche du joueur."; clicking the row opens the card: the class icon as portrait, the name as title, "<class> · rang de guilde <rank>" in the class colour, then the keys as in the tooltip ("Aucune clé enregistrée pour l'instant." in grey without one).
- *Classement dans chaque roster*: every active roster, by name. Where they're a member: "Membre", EP, GP, priority as in Standings, and "<n> sur <total>" with n their place there; under the roster's minimum EP, "Sous les EP minimum (<min>)" in red instead. A roster where they have entries but aren't a member: "Pas membre", their values, no place. A roster without anything for them: dimmed, "–" and "Aucune entrée". Archived rosters don't show.
- *Objets reçus (tous les rosters)*: date, item (its tooltip on hover), roster, response (with the use: "Besoin, Tank"), GP; disenchant and bank without GP; an undone award dimmed, "…, annulée". Without any: "Aucun objet pour l'instant.".
- *Voir dans l'historique*: the main window opens on History, in the chosen roster if they have entries there, else the first that has, with the player filter on them and every kind shown. Disabled for a player without any entry.
- Choosing a roster in the card: open the card of a player who is in roster B but not in the main window's roster A: B is highlighted. Open one who is in A: A is highlighted. Click another roster's row (tooltip: *Clic : les boutons en bas agissent sur ce roster.*): it is highlighted, the main window's roster doesn't change, and the items still list all rosters.
- *Correction EP/GP* and *Attribuer* (left of the footer, only with *Handle EP and GP*; no decay button on the card): both work on the roster highlighted in the card. The correction opens on it, with *Chosen players* and them alone in the preview; the award window on it, its name without a dropdown, with their name as the winner and their EP, GP and priority under it: shift-click an item, award it, and it shows in the card's items at once. *Voir dans l'historique* opens the History tab on that roster. Without the permission, neither officer button shows.
- With the card open, an award or a correction for them updates it at once; clicking another player in Standings shows theirs. Escape or the close button closes it; it moves by its title bar.
- Raid tab, both lists: hovering a row outside its amount shows the name and "Clic : ouvrir la fiche du joueur."; a click opens the card; a click on the amount still gives or holds back the EP, without opening it.
- Rosters tab, members: the tooltip shows the name, "Clic droit : retirer du roster." (only with *Manage the rosters*, on an active roster) and the hint; a left click opens the card, a right click still opens the menu.
- `/prorata player Okrag`, `/prorata player` with a target: the card; an unknown name: "Aucun joueur trouvé : …".

## Main window: History

Restart the client first: the tab is a new file. On a roster with a session, a few awards, a correction with a note, a decay, and a roster change (`/prorata roster set baseGP 2`).

- The window has four tabs: Standings, Raid, History, Rosters. The History tab's top line: *Roster* (as the other tabs), *All players*, *All kinds*.
- The list's columns: Time, Entry, Players, Amount, Author; the newest entry first.
- Entries: session EP "Session EP", "+100 EP", up to two class-coloured names then "and N more"; the start bonus; an award "[item] Need, tank", "+273.2 GP" (decimals kept); disenchant or bank "[item] Disenchant", no amount; a correction "Correction: <note>", "-50 GP"; the decay "Decay: Weekly decay" (or "EP decay", "GP decay"), "Everyone", "-10%"; a roster change "Setting Base GP: 1 to 2", no amount (the setting named as in the Rosters tab).
- Author: your name, even on a fresh ledger before you were in a group or a roster; not "Player-…". The Amount and Author headers stand apart.
- Hover an entry: the log's line as title, "<date> by <author>", every player when there are more than two, the note; on an undone entry, "Undone by <name> on <date>."; on an entry given twice, "Already counted for <names> by an earlier entry."
- *All players*: lists everyone in the ledger, class-coloured, by name (scrolls when long); choose one: only their entries, the whole decays too. Back to *All players*.
- *All kinds*: a checkbox by kind, all ticked; the menu stays open while ticking. Keep only *Items* ticked: the awards only (with GP or not), the dropdown says "Items"; tick *Corrections* too: both, the dropdown says "2 kinds". *Show none*: "No kind", nothing listed; *Show all*: "All kinds", everything back. An award shows while *GP* or *Items* is ticked. The footer counts the entries shown; a filter with none: "No entry matches." Change tab and come back: the kinds are kept until a reload.
- A raid shown (from the Raids tab: open a raid, *Show in History*): after the kinds, a × and "Raid: <date time>, led by <leader>", ", open" while open, ", undone" once undone; no raid dropdown any more. Only its lines stay (the start, "Session taken over", "Master looter of the session taken over", "Session ended", each player's EP and their amends and undos, its awards and loot); a correction or decay written during it doesn't show. The footer adds "Led by <leader>, master looter <name>" (no master looter without master loot) and "N players, M items", the items undone not counted. Hover the ×: "All sessions"; click it: every entry again, the label and × gone. Choosing another roster does the same; the player and kind filters still apply on top. Without a raid shown, neither shows.
- A session left open (start one, then log out without ending it): open it in the Raids tab, then *Show in History* ("Raid: …, open"). An officer, or its leader, sees *End session* left of *Undo* (or of *Export* when *Undo* is hidden); a player without the rank who didn't lead it doesn't. Click it: "End the session on <roster> led by <leader>, started <date>? Its players keep their EP."; confirm: "Session on <roster> ended.", the line "Session ended" on top, the filter label without ", open", the button gone, the standings unchanged. Its leader can start a new session.
- Raid tab with a session shown: *Show in History* (left of *End session*, or alone at the right when *End session* isn't shown) opens History on that session's roster with "Raid: …" shown and the other filters cleared.
- Click an entry: it's highlighted; click it again: not any more. *Undo* (bottom right) is enabled on an entry that can be undone; disabled on a roster change, a session's start or end, or an undone entry (an undo too, once undone), and on what something else replaces: hovering it then says why (an amended entry: "An amend replaces this entry: undo its last amend first."; any other line of the chain: "Only the last step of this chain can be undone, or its last undo."). In a chain (an entry, its amends and undos), only two lines can be enabled: the step in effect (the entry, or its last amend), and the last undo, when it took back a later step (a redo). Amend an entry, undo the amend: the entry and that undo are enabled, nothing else; undo the undo: the amend counts again, and is the only line enabled. A new amend after an undo: that undo stays disabled. With an entry of a chain selected, the chain's lines that can be undone carry a thin gold bar on their left edge, and their tooltip says "This line of the chain can be undone." *Undo*: a confirmation with the log's line; *Yes*: "Undone: …" in chat, the entry greyed, an "Undo: …" entry on top with no amount (it applies nothing: its entry no longer counts, greyed with its own amount); the Standings tab shows it. *No*: nothing.
- Choose that "Undo: …" line and *Undo*: "Undo: Undo: …" on top, greyed, with the amount given back ("+273.2 GP"); the first undo greyed, the entry white again, counted in the Standings tab. *Undo* on the new line takes it away again. Untick *Show undone entries*: only the entry stays.
- The undone entries, their undos and the amended entries are greyed; the amend that counts is not.
- Click an amend or an undo: it gets the gold bar, and the entry it amends or undoes a fainter one, with every other amend and undo of that entry. Click the entry itself: its amends and undos get the fainter bar. Click a line tied to nothing: only that line.
- Untick *Show undone entries*: the undone entries, their undos and the amended entries leave the list (an amend stays, not its entry); tick it: they're back.
- Choose another roster: the player filter goes back to *All players*. No roster chosen: "Choose a roster above to see its history." An empty ledger: "The ledger of this roster is empty."
- On an archived roster: no *Undo* button. A rank without *Handle EP and GP*: no *Undo* button, the rest works.
- A change from a command (`/prorata ep 10`) shows at once at the top.

## Main window: Rosters

Restart the client first: the tab is a new file. In a guild, with *Manage the rosters*.

- The window has four tabs: Standings, Raid, History, Rosters. The Rosters tab has three columns: *Rosters*, the members, *Settings*.
- One chosen roster: pick one in the Rosters tab, then in Standings, History and (as group leader, no session open) Raid: every other tab, `/prorata roster` and `/prorata standings` show the same.
- At login: with rosters A and B, a member of B only, choose A, then `/reload`: still A. Log out and back in: B. A member of none: the first by name. A new character, or an empty data file, syncing for the first time with the window open: the window shows a roster as soon as they arrive, theirs once its members have come.
- Your rosters: a thin gold bar on the left of their row in the Rosters list, and before their name in the roster dropdowns (Standings, History, Raid, the award and export windows), in the dropdown closed too when it shows one of them. Add yourself to a roster, or remove yourself: the bar follows at once.
- *Mon roster par défaut* (under the *Settings* column, for every rank; hidden on an archived roster; tooltip on hover): tick it on roster A while you're a member of B: A is now chosen at login (log out and back in), not B. Another character of the account: not ticked, its own default. Untick it, log in again: B. Archive A: B at login, the box hidden on A; bring A back: A again.
- No roster yet: "No roster yet" in the list, "Choose a roster on the left, or create one with New." in the middle, no settings.
- *New*: the game's popup asks "The new roster's name:"; *Create* with a name: the roster is listed and chosen (highlighted), and the Standings tab shows it. An empty name, or one longer than 40: "A roster name has 1 to 40 characters."; an existing name in another case: "Another roster already has this name."
- *Rename*: the popup has the current name selected; the new name shows in the list and the Standings dropdown at once.
- Click another roster: it's highlighted, the members and settings follow, and the Standings tab shows it.
- Members: the title says "Members of <roster> (N)"; each row has the class icon, the class-coloured name, the guild rank (empty for a non-member of the guild) and the joining date. Under the list, "A player added gets the starting EP once: N."
- Type a guild member's first name who isn't in the group and never seen (offline is fine), then Enter or *Add*: "<Name> added to <roster>.", the member shows with their class and rank, and the Standings tab shows their starting EP. An unknown name: "No player found: give a name, or target the player." Empty with a player targeted: the target is added.
- Type the first letters of a name in the add field: the game's completion box lists the players who aren't members yet, the group's first (party colour, "Group"), then the guild's (guild colour, "Guild"), then the others seen before; Tab or the arrows move in it, a surname's first letters find it too. Picking one, or Enter on it, adds them at once and empties the field.
- *Add the target*: the target is added; no player targeted: the same message. *Add the group* (disabled outside a group): "N players added to <roster>." for those not members yet.
- *Add from the guild* (right of *Add the group*, disabled outside a guild; hidden without *Manage the rosters* or on an archived roster): a window "Add from the guild" on the chosen roster, listing the guild's members not in it, by rank then name, with their class icon, level, rank and Online/Offline. *Ranks*: a checkbox per rank, the menu staying open ("All ranks", one rank's name, "2 ranks", "No rank"); *Online only*; *Search* by name. Click a row or its box to tick it; *Tick all shown* ticks those listed; *Untick all*. The button reads *Add 12 players*, disabled with none ticked. Click it: "12 players added to <roster>.", they leave the list, the Rosters tab lists them, each with the starting EP once; History shows one "Member added: …" entry with every name and one starting EP entry. Everyone in: "Every guild member is in this roster already."
- Right-click a member: a menu with their name and *Remove from the roster*: they leave the list; `/prorata log` shows the removal.
- Settings: hover a field for its tooltip. Change *Starting EP* and *Decay %*: *Save* and *Revert* enable. *Revert*: the values come back. Change them again, *Save*: the values stay, `/prorata log` shows each change. Type `abc` or `150` in *Decay %*, *Save*: "Not a valid value for Decay %.", the text stays typed, the other changes are saved. `12,5` is taken as 12.5. Typing in a field, then choosing another roster: the typing is dropped.
- With a second ruleset (GP formula page, *New*): *Ruleset* shows under the settings, with the roster's; pick the other one, *Save*: a confirmation names the roster, both rulesets, and warns that the items awarded from now on cost the new ruleset's GP. *No* or Escape: nothing is saved, the *Ruleset* dropdown is back on the roster's ruleset, the values typed stay (*Save* still enabled when there are some). *Yes*: everything is saved, `/prorata roster ruleset` shows it active. *Save* with only other settings changed, or the same ruleset picked back: no confirmation. With one ruleset, no *Ruleset* line.
- *Delete* on an active roster is disabled; its tooltip says "Archive it first." *Archive* (with your session open on it: "A session is open on <roster>: end it first with /prorata end."): the roster is greyed "(archived)", stays listed while chosen, the button turns to *Bring back*, *Rename*, the members' add line and the settings are read-only (fields grey, no *Save*).
- Choose another roster: the archived one leaves the list; tick *Show archived rosters*: it's back (the box isn't kept after `/reload`).
- *Delete* on the archived roster: the confirmation gives its members, ledger entries and sessions; *Yes*: it's gone, no roster chosen. *No*: nothing changes. On the other client too, once it arrives; History and `/prorata log` show nothing of it any more, and the History footer counts no missing entry.
- A change from a command (`/prorata roster add <name>`, `/prorata roster set baseGP 2`) shows in the open tab at once.

## Main window: Prices

- Set two prices first: `/prorata item <link> 150`, and another item from the loot window with *Temporary price* unticked.
- The *Prices* tab, after *Rosters*, shown only to a rank that can change the GP prices (another rank doesn't see the tab): the ruleset dropdown shows the chosen roster's ruleset; both items are listed by name, with their icon, GP, the formula's price (or "-" while the game hasn't the item), who set it and when. Hovering a row shows the item's tooltip. The footer counts them.
- Search: type part of a name, or an item ID: only matching items stay; nothing matches: "No item matches the search."; clear it (×): all come back.
- Another ruleset in the dropdown: its own items; one without any says how to set a price.
- As a rank that changes the GP formula: select an item, *Change price*: the popup has its price selected; type 200 and accept: the row shows 200, and `/prorata item <link>` says so. A word in place of a number: "Type the GP.", nothing changes. *Back to the formula*: the item leaves the list, and its tooltip shows the formula's price again.
- *New price*: the popup asks for an item; shift-click one (its link shows in the field) or type its ID, then *Next*: a second popup asks its GP, the formula's selected (empty for an item without one). Type 120: the item is listed and chosen, at 120. An ID that's no item: "No item with the ID …"; a word: "Shift-click an item, or type its ID and Enter". An item that already has a price: its price is the one shown, and the new one replaces it.
- Without that rank: no *New price*, *Change price* nor *Back to the formula*.
- A price set by another player shows at once when it arrives.

## Temporary prices

- Setup: a token, or any item the formula can't price, in the loot window. Award it as above with *Temporary price* ticked at 120, need to A; then the same item (shift-click it in again) off-spec to B, with off-spec at 50% in the GP formula (60 GP).
- Prices tab: the item reads "[item]  temporary" in orange with 120 in orange; its tooltip ends with "Temporary price: confirm it once you are sure." and "2 awards at a temporary price follow it."; the footer adds ", 1 temporary". *Confirm price* is enabled on it, disabled on a price that isn't temporary.
- *Change price*: "…: its temporary GP price, whatever its use.", type 200 then *Set price*: a popup "[item]: temporary price of 200 GP. Its awards at a temporary price get:" with "A, need: 120 → 200 GP" and "B, off-spec: 60 → 100 GP". *Yes*: the chat says the price and "Awards at a temporary price brought to it: 2."; the Standings show the new GP; History has two "Amended: [item] need, temporary price" lines (filter *GP* keeps them). *No*: nothing changes. Still temporary.
- *Confirm price*: "…: its confirmed GP price, whatever its use.", 250, *Confirm price*: "…: price of 250 GP, confirmed. Its awards…" with 200 → 250 and 100 → 125; *Yes*: the item loses its mark, the awards read "Amended: [item] need" (no "temporary price"), the Audit tab no longer lists them.
- Undo the confirming amend of A's award in History: A's GP goes back to 200 and the Audit tab lists that award again.
- `/prorata item <link> 90 temp`: "…: temporary price set to 90 GP, whatever its use."; `/prorata item <link>` says "…: 90 GP, temporary, set by …"; `/prorata item <link> 90` confirms it.
- Audit tab (an officer): "Temporary price" lines ("[item]: 120 GP") and "Award at a temporary price" lines (the award, its winner), with the waiting mark; the footer counts them ("Temporary prices: 1, awards: 2"). Click a price: the Prices tab opens on its ruleset with the item chosen. Click an award: History opens on it.
- Without *Handle EP and GP* (but with *Change the GP prices*): setting or confirming the price asks nothing more and the awards stay as they were, listed in Audit for another officer.
- A second client on 0.1.0 (protocol 9): its chat says once "Another player runs a newer Prorata whose messages this one can't read: update it.", and the Raid tab shows its version "(outdated)" in red.

## Main window: Raid

Alone, the group is you; with a friend, try the greyed players too. Starting a session needs two other group members with Prorata, on other accounts (Witnessed sessions above).

- In both lists (before and during a session), your own row has a thin gold bar on its left, and the row under the mouse lights up, over its amount too.
- Without an active roster: "No roster yet" with the *New roster* button, as in the Standings tab; the Rosters tab opens on the new roster.
- No session open: the leader has a *Roster* dropdown with the active rosters, set to the chosen roster (the first active one if it's archived). Picking another one changes the amounts below, and the Standings, History and Rosters tabs too. A member who isn't the leader sees the roster as text, and the session EP and the start bonus as a line of text, with no fields and no *Session EP once a day* checkbox.
- The group is listed with its state (short tags on one line: "Guest" for a player who isn't a member, nothing for a member) and the EP at start (session EP + start bonus), white. No row is greyed, only amounts.
- *Standby EP* (leader only, right of *Start bonus*) shows the session EP × the roster's *Standby %*, and follows *Session EP* while typing until typed itself (hover it for what it is). With a standby player on the list, start with 30 typed: the Raid tab's top line says "Session EP …, start bonus …, standby EP 30", and the standby player's EP is 30 once confirmed. A member who isn't the leader sees the three amounts as text.
- *Session EP* and *Start bonus* (leader only) show the roster's settings. Typing changes every amount at once; only digits, at most 4 for the session EP (9999) and 3 for the bonus (999); emptied, it counts as 0. Picking another roster, or starting the session, brings back the roster's settings.
- A player offline, in another zone or already rewarded today has a grey amount, with the reason in the state. As the leader, an amount turns gold under the mouse with a tooltip; a click greys a white amount ("Held back") or whitens a grey one ("Given", after the reason: "Offline, Given"); the footer counts who gets the EP. Unticking *Session EP once a day* whitens the amounts of the players rewarded today.
- As a member who isn't the leader: the amounts don't react to the mouse, no *Start session* button, and the footer says only the leader starts one.
- *Start session* after changing both amounts: the chat line gives the roster and the typed amounts; the roster is now text, no dropdown; the Standings tab shows that roster, and choosing another one there leaves the Raid tab on the session. The tab shows "Started by you at …", the session's amounts after the roster name, every player of the group with "At start" and the EP they got, white; a player skipped stays listed with the reason and a grey amount.
- With the session open, `/prorata start` is refused ("You already have a session open, on …"); `/prorata roster use` another roster, then `/prorata end`: the session ends all the same.
- A player held back at the start shows "Held back" with a grey amount; one who left the group shows "Absent", and doesn't get the EP when the check runs (wait 10 seconds); clicking the amount gives the session EP alone, without the start bonus. A player who joins later shows their arrival time and gets the session's EP, not the roster's (change the roster's with `/prorata roster set sessionEP` to check).
- The Standings tab shows the new EP at once, and the guests as "guest".
- The History tab, after a start with one player offline: "Session started: 100 EP, start bonus 20" (no amount), then one line per player, newest first: "Session EP and start bonus", +120 EP, for each player rewarded; "Session EP: Offline", no amount, for the offline one. When they come online (or with a click on their amount): their line greyed, hovering it says "Amended by <you> on <date>."; on top, "Amended: Session EP", "+100 EP": the amend's own EP, which replaces the line's.
- Undo, in the History tab, a player's line: their EP and bonus are taken back; in the Raid tab they stay listed, "Undone", with the session EP clickable, and the check doesn't reward them again. A click gives the session EP alone: a new line in History.
- With several amends on one entry, only the last one that counts can be undone; undoing it brings the one before back, and the entry itself only once no amend counts.
- Undo an amend: "Undo: Amended: Session EP" on top ("Annulation : Rectifié : EP de session"), the amend greyed; the player is back to 0 and stays there, even online and in the zone (wait 10 seconds): the Raid tab shows them "Held back". A click on their amount gives the EP again.
- *Undo* is disabled on "Session started", "Session ended" and "Session taken over".
- Three accounts (Witnessed sessions above): the leader passes the lead to another player, who keeps the first leader in the group; within 10 seconds the new leader's chat says "You lead the session on <roster> now.", their Raid tab shows the session with "Started by <first> at …, led by <new>", and *End session*.
- *Session EP*, *Start bonus* and *Standby EP* (leader, before a session) are on the line under the roster's, at the right, with *Session EP once a day* at its left.
- With a session open: under its players, *Items (N)* lists the raid's items, the oldest first: the time, the item (its tooltip on hover), the player, how (Need, Off-spec, Greed, Disenchant, Bank, with Tank or Off-hand when that was the use) and the GP (none for disenchant and bank). Award one, disenchant one and bank one from the loot window: the three rows show at once, and N counts 3. Undo one in History: its row greys with ", award undone", and N drops by one. Click a row: the player's card opens. Without an item: "No item yet."
- The disenchanter and the bank: in the loot window, select an item not awarded yet and open *Other award*, right of the award button. *Disenchant* and *Bank* list the group; pick a player for each (it awards the item to them). On the next item, the dropdown offers "Disenchant: <player>, no GP" and "Disenchant: another player"; pick another player there: the item goes to them, and the next item offers that new player. Same for the bank. These players are kept with the session, on the master looter's computer only.
- *End session*: the tab is back to the group, the dropdown back, ready for another session; History shows "Session ended". A member who isn't the leader sees no clickable amount and no *End session*.

## Main window: Raids

Any raids in the ledger do: an open one, ended ones, an undone one. A client restart is needed once (new files).

- The tab sits after Raid. The list shows the chosen roster's raids under one heading per day ("Monday 14/12/2026", in the game's language), the newest day first; within a day, the raids by their start time, the earliest first. Each row: the start time, the name of the leader who started it (class-coloured), its players, its items given (undone ones not counted) and Open, Ended or Undone. The footer: "N raids".
- Hover a raid: who started it and when, who led it and the master looter, ended at or undone; then what it gave. The day headings don't light up under the mouse and do nothing on a click.
- Search a leader's name, part of it, or a date (14/12): only the matching raids stay, under their day; no match: "No raid matches the search." Another roster in the dropdown: its raids. A roster without raids: "No raid yet."
- Click a raid: the roster dropdown, the search and the list give way to its name and day, the line "Started by … on …, …" with what it gave at the right, its players (the EP they got, or why not: Offline, Other zone, Rewarded today, Held back, Not confirmed; nothing clickable) and its items, as in the Raid tab. The footer: *Back*, "N players, M got the session EP.", *Show in History*.
- *Back*: the list again, the search kept. *Show in History*: History on that raid.

## Main window: Standby

The list and the dialog work on one client; parts in a session need a witnessed session (three accounts, above), and confirming from an alt needs a second character of one of these accounts.

- The tab sits after Raid, in a guild only. With nobody on standby: "No player on standby.", the footer "0 players on standby".
- In the Rosters tab, the settings show *Standby %* (100) and *Standby players confirm* (ticked). Type 150: *Save* refuses it; type 50 and untick, *Save*: History shows both settings changed. `/prorata roster set standbyConfirm 2` is refused.
- As an officer (*Handle EP and GP*): *Add standby* opens the window "Add standby"; *Add to* lists "Standby list of <roster>" for each active roster, with the note under it. The list shows the roster's members not on its list today (*Roster members only* ticked); unticking it shows every guild member not on it. The *Ranks*, *Online only* and search filters work as in *Add from the guild*. Tick one, *Add 1 player*: the chat says "<name> is on standby in <roster>.", the player leaves the window's list, and the Standby tab's row shows the roster and "No raid open". Tick three, *Add 3 players*: "3 players on standby in <roster>.". History shows "Standby added: <name>" for each.
- *Clear list* (officers) opens a menu of the rosters whose list has players, "<roster> (N players)"; pick one and confirm: "Standby list of <roster> cleared: N players taken off.", the rows go, History shows "Standby removed: …" with every name. With no list holding anyone, the button is disabled. `/prorata standby clear` tells how many and asks for `confirm`.
- After the daily reset (or the next day), the lists are empty without an entry in History; the rows of the day before are gone.
- Click the row: gold highlight; *Remove*: "… is no longer on standby in …", the row goes, History shows "Standby removed: …". *Remove* is disabled with no row selected, or a row added to a raid only.
- Without the rank and leading no session: no *Add standby*, no *Remove*. `/prorata standby add <name>` refuses.
- `/prorata standby` lists the chosen roster's list; `/prorata standby add|remove <name>` works as the buttons.
- Three accounts, standby player D (a fourth character, not in the group) on the list, *Standby players confirm* ticked: start a session. D's row shows "Led by <leader>", "Not confirmed" and a grey EP (the standby EP: the session EP × the percent). The Raid tab lists D too, "Standby", with the same grey amount; History shows D's line "Standby EP: Not confirmed".
- On D, or any character of D's account: the footer says "You are on standby in <roster>: confirm you are there." and *Confirm my presence* shows. Click it: "<D> confirmed as standby on <roster>.", D's EP turns white, "Confirmed"; History shows "Amended: Standby EP" on top. `/prorata standby confirm` with nothing left: "Nothing of yours to confirm: …".
- Another standby E, unconfirmed: the leader or an officer clicks E's grey EP (gold under the mouse, "Click: confirm this standby player."), here or in the Raid tab: E confirmed. A player without the rank who doesn't lead sees the amount, not clickable.
- Add a player to the list while the session is open: within 10 s, their row shows a part ("Not confirmed"). The leader adds a standby to their own raid from *Add standby*, *Add to* "Your raid on <roster>": the window doesn't list the raid's players; the row says "Added to this raid by its leader." on hover.
- D joins the group (online, same zone): within 10 s D's row shows "In the group" and the whole session EP.
- Untick *Standby players confirm*, then start a session: the standby players get their EP at once, white, "Confirmed". With *Session EP once a day*, a standby rewarded earlier that day gets 0, "Rewarded today".
- Two raids of one roster open at once (two leaders, each with two witnesses), D on the list, not confirmed in either: D's two rows show "Not confirmed". *Confirm my presence*: only the raid started first is confirmed; the other row shows "Rewarded today", its EP no longer clickable, and its tooltip says "Already got EP from another raid today.". Its leader clicking D's amount in the Raid tab: nothing (the amount isn't clickable); `/prorata reward D` says "D already got EP from another raid today.".
- D then joins the second raid's group: still nothing more there. D joins the first raid's group: D's standby EP becomes the whole session EP.
- End the session: rows go back to "No raid open"; confirming is no longer offered.

## Export

- Standings: *Export* at the right of the Standings footer (every rank) opens the window on the chosen roster, *Standings*, *Spreadsheet (tabs)*; the text is selected, the footer says "<n> rows. Press Ctrl+C to copy them.", n the players in the roster's ledger, members or not. Ctrl+C, then paste into a spreadsheet: one column each for roster, roster_id, rank, name, player_id (`Player-…`), class (`MAGE`), member (yes/no), ep, gp, priority (2 decimals), by priority.
- Ledger: *Export* in the History footer opens it on *Ledger*: one row an entry, the oldest first, with roster_id, author_id and player_ids (the GUIDs, in the order of the names); an award has the item's ID and name, without colour codes; an undone entry says "yes" under undone; a decay for everyone has no players; the description column is the `/prorata log` line.
- Ledger: a roster's creation line gives its settings after its name: "Roster created: <name> (Starting EP: 0, Base GP: 500, …, Standby players confirm: yes)".
- *Rosters* › *All rosters*: every active roster's rows, one after another, the roster's name first; an archived roster appears only when it is the one chosen.
- *CSV file (commas)*: the same text with commas; a name or note holding a comma is between quotes. Pasted into a text editor and saved as .csv, a spreadsheet opens it in columns.
- Typing in the text puts it back; *Select all* selects it again after a click in it; Escape leaves the text, then closes the window.
- `/prorata export` opens it on the standings, `/prorata export ledger` on the ledger, both on the chosen roster.

## Import

- With no roster in the guild, the Standings tab shows *New roster* and *Import* (a rank with *Manage the rosters* and *Handle EP and GP*). *Import* opens the window; `/prorata import` too.
- Paste a standings export (Ctrl+V), tabs or commas, one roster or all: the footer says "<roster>: <n> players" for each roster. Text that isn't one: "This isn't a standings export: …", *Import* greyed.
- *Import*: chat says "Imported: <n> players."; each roster is there with its members (those exported as members), and each player's EP and GP are the ones exported. History shows the members added in one line, and one "Imported" correction per player for EP and one for GP.
- *Import* again with the same text: "Imported: 0 players.", nothing more in History.

## Award dialog

Some items in your bags help; a few players in a group, a hunter among them, are best.

- The Standings tab's footer has *Award* left of *EP/GP correction* (not on an archived roster): it opens the window on the roster shown there, even with your session open on another one, its name as plain text with no dropdown (the hint *your session's roster* after it when it is). `/prorata award` still has the dropdown. With the window open from Standings, archive that roster from another window or `/prorata roster archive`: the window closes.
- `/prorata award` with nothing after opens the window empty; with a link and no name, on that item (and the outcome when given); with a name it awards straight away. The roster is your session's ("your session's roster"), else the one chosen in the Standings tab; the dropdown lists the active rosters. A roster with someone else's open session says "in an open session".
- The status line says what is missing, in order: the roster, the item, the winner, the GP; *Award* stays disabled until then.
- Click in the item field, then shift-click an item in your bags: the link goes in, with icon, quality · slot · item level below. Dragging an item from the bags onto the field does the same. Emptying the field clears the item.
- Type an item ID (19019) and Enter: the item loads and goes in as if shift-clicked, even one never seen this session. A number no item has: "No item with the ID …" in chat.
- *Winner*: typing a name offers the game's completion, the group first, then the roster's players (members and anyone in its ledger, offline ones too). Picking one, or typing a whole name or a first name only one player has, shows their EP, GP and priority; a player of the group not yet in the roster's ledger: "Not in this roster's ledger yet."; an unknown name says so. *From the group* lists the group.
- The outcomes table: Need 100%, Off-spec and Greed at the guild's percentages (0% by default), each with its GP; Disenchant and Bank "No GP". Clicking a row lights it; the winner stays.
- A one-hander: *Tank* and *Off-hand*, both unticked; ticking one changes the GP in the table and the GP field to the bracketed price. A shield or a main-hand weapon: *Tank* only. A hunter winner on a two-hander, a one-hander or a bow: "Hunter, by their class", the hunter price, no checkbox. Armour: no *Use* line.
- An item with a set price (`/prorata item <link> 300`): "set price", 300, no *Use* line. A token without a price: "no price: type one", *Award* disabled until a GP is typed; right of it *Temporary price*, ticked (hidden without *Change the GP prices*, disabled for an outcome at 0%). Type 120, *Award*: "[item]: temporary price set to 120 GP, whatever its use.", the Prices tab marks it temporary. Unticked: a final price. Another item: ticked again.
- Typing a GP: "typed" and a *Reset* button, which puts the computed GP back.
- Choosing *Greed* hides the use boxes: greed is always at the normal price's share (0 GP while greed is 0%, the default; no setting changes it yet).
- The line above *Undo* shows the chat line before awarding ("Group chat: Prorata: [item] awarded to Name (need, tank, 224 GP)"), or "Not in a group: no chat line." alone.
- *Award*: the chat line, and the same in raid or party chat when in a group. The item and the winner are cleared, outcome back to *Need*; the Standings tab shows the GP; the last award line shows it. *Disenchant* or *Bank*: "[item] awarded to Name (disenchant)", no GP. The loot window's award says the same: "[item] awarded to Name (need, 45 GP)", in your chat and the group's.
- Left of *Undo last award*, on two lines: "Your last award, at 21:04:" then the award; hovering it shows the item's tooltip.
- *Undo last award*: the game's Yes/No first, "Undo your last award? [item] to Name (need, 224 GP)"; No changes nothing. Yes: "Award undone: …" in chat (and group chat in a group); the GP is taken back; the lines show the award before it, or "No award of yours in this roster yet." with the button disabled.
- Choosing another roster in the dialog: the winner's standing, the last award and the award itself follow it.

## Loot window

Some items in your bags help; a group of a few players, a hunter among them, is best. Lower *Loot window: items from* (Options › AddOns › Prorata › Loot) to Uncommon to try it on green items.

- `/prorata loot` opens and closes it; Escape and × close it. At the top right: *Answer time* (the setting's, 30 s by default), "s, this loot only", *Roll all*.
- With your session open: the roster is the session's, the roster menu is disabled, and "Your session is open on <roster>." beside it; starting or ending the session with the window open switches it at once. Without a session: the chosen roster, which can be changed.
- Without items: "No item yet: loot one (Epic and better), …", with the setting's quality. Shift-click an item into the field at the bottom left: it goes in the list and is chosen. Dragging one onto the field does the same. Typing an item ID and Enter adds it too, once loaded; a number no item has says so in chat. The field keeps the focus after each item: shift-click several in a row, or type several IDs, each with Enter; Enter on the empty field leaves it.
- With the window open, loot a body: its items of the setting's quality and better come in the list, once (looting the same body again doesn't add them twice). Looting a body that adds items first takes the awarded items off the list; those without a winner stay. A body adding nothing (trash below the quality, the same body again) takes nothing off. In a group with master loot set to you, looting such an item opens the window by itself; as another player, or under another loot method, nothing opens.
- *Clear*, right of "Items (n)" (disabled without items): *Remove the awarded items (n)* takes them off (disabled at 0); *Remove every item (n)* empties the list, after the game's Yes/No when some have no winner yet ("… 2 have no winner yet."), at once otherwise. Sent items taken off close their popups for everyone. The first item left without a winner is chosen.
- An item's row: icon, link, quality · slot · price, and its state on the right: "Not sent" (grey), "Rolling 0:18" counting down, "Answers closed", or the winner in green. Hovering shows its tooltip; right-click removes it from the list.
- The candidates: every player of the group, with no response and no roll before sending; each gets their 1 to 100 roll with their response (their answer, yours by right-click, or Pass when the answers close without one); a player joining the group shows up, one leaving without a response goes away. The candidates are ranked: need, off-spec, greed; a player below the roster's minimum EP after the others of the same response, greyed, "Below min EP"; then priority; then the roll. Two players of the same response and the same priority: "Tie, won the roll" for the higher roll, "Tie, lost the roll" for the other. A player who isn't a member: "Guest". Pass: last, no rank, greyed.
- Right-click a candidate: set or change their response. Click one who can win: they're chosen, lit, and *Award to <name>* follows; the first one is chosen by default.
- Each candidate's *Use* column: "Hunter" for a hunter on a two-hander, a one-hander or a bow (by class); "Tank" for a player added with the tank role in the group, on a one-hander, a shield or a main-hand weapon; empty otherwise, for armour, and at Greed or Pass (set a tank to Need, then Pass: the column empties, and comes back at Need). Right-click a candidate: *As a tank* and *In the off-hand* (a one-hander only) tick and untick it, not shown for a hunter, an item with a set price, or a candidate at Greed or Pass (set them to Greed: the two lines go); the column and the GP follow. The GP is the chosen candidate's: their response's price, for their use; it can be typed.
- An item without a price (a token, or `/prorata item <link> reset` on one the formula can't price): "No price for this item: type the GP.", and *Temporary price* on the GP line, right of the GP field, ticked (the award button moves right of it); hover it for what it does. Type 120 and *Award to <name>* for a Need: "[item]: temporary price set to 120 GP, whatever its use."; its tooltip says "120 GP (temporary price)", the next drop shows 120 GP, and the award in History reads "…, temporary price". Unticked: "[item]: price set to 120 GP, whatever its use.", a final price, the award not temporary. For an off-spec at 50%, 60 typed keeps 120. Disabled for an outcome at 0% (off-spec and greed by default). Ticked again on another item; hidden for an item with a price. A character without *Change the GP prices* (a master looter without the rank) doesn't see it: no price is kept, but the award is still temporary.
- *Award to <name>*: the chat line, in group chat too; the item shows the winner in green, greyed; the next item without a winner is chosen. The Standings tab shows the GP.
- *Other award* › *Disenchant*: the group's players; picking one awards it to them, no GP. The next item: *Disenchant: <name>, no GP* awards it to them at once; *Disenchant: another player* changes who. The same for *Bank*, with its own player. The players are kept until the session ends (until logout outside a session).
- *Other award* › *Another player of the group* › a player: each outcome with its GP, as they'd use it by default (hunter by class, tank by their group role), then ", tank" and ", off-hand" where these change the GP (none for off-spec and greed at 0%); picking one awards it to them that way.
- *Undo last award* (bottom right): your last award on two lines to its left, as in the award window, the item's tooltip when hovered; "No award of yours in this roster yet." and the button disabled without one. The game's Yes/No first, as in the award window; Yes: "Award undone: …" in chat and group chat; the item is back without a winner, chosen, and can be awarded again. `/prorata undo` and the award window's *Undo last award* do the same to it.
- An item already awarded: no *Award* or *Other award*; the status line, below the item list, says to whom (on two lines if long).

## Answers from the raiders

Alone, the messages come back to you: you get the popups yourself and answer them as a raider would. In a group, everyone with Prorata gets them; a friend with the add-on is best.

- Options › AddOns › Prorata › Loot: *Answer time*, 10 to 120 s by 5, 30 by default.
- Loot window, a few items in the list, a roster chosen: *Roll all* sends every item without a winner not sent yet; each row shows "Rolling 0:30" counting down. *Send to the group* (top right of the candidates) sends the chosen item alone.
- Typing 15 in *Answer time* before sending: 15 s for that loot; closing and opening the window puts the setting's time back.
- A popup per item, stacked at the top of the screen ("Loot 1 of 3"), its title drags the stack: icon (its tooltip), link, quality · slot · item level · roster, "Your priority 1.23 (#2 of 5)" (or "(guest)"), the buttons Need, Off-spec, Greed, Pass (names only, no GP). On a one-hander, a shield or a main-hand weapon: *Off-spec as a tank*, unticked; *In the off-hand* on a one-hander, unticked. A hunter on a weapon: no boxes (the hunter's price comes from the class). An item with a price set by hand: no boxes.
- Once sent, everyone shows "Waiting"; 2 s later, those whose popup didn't open show "No add-on" (set their response by right-click), and at the close, still without one, Pass. Clicking a button sends the answer and closes the popup; the window shows it. Your own chat (not the group's) reminds you of it: "Your answer for [item]: Off-spec, tank, off-hand." (only what applies).
- The use in the window's *Use* column, on a one-hander: *Need* → "Tank" only with the tank role in the group (the box doesn't count); *Off-spec* with *Off-spec as a tank* ticked → "Tank"; *Need* or *Off-spec* with *In the off-hand* ticked → "Off-hand"; *Greed* → empty, whatever is ticked, and the GP is the normal price's share.
- At the end of the time, the popups still open close; the window's row says "Answers closed", and a player who didn't answer is Pass. *Close answers now* (while it counts down) does the same at once; then the button is *Send again*, which sends it again: the candidates are cleared, everyone answers anew.
- × on a popup passes: "Your answer for [item]: Pass." At the end of the time, nothing is said.
- Once everyone who received the item has answered (or you set the missing ones by hand); players without the add-on aren't waited for, its answers close by themselves, at the earliest 2 s after sending: alone, answering your popup closes it at once (or 2 s after sending); the row says "Answers closed".
- *Award to <name>* (or *Other award*): the item's popups close for everyone.
- A response set by hand on a candidate without an answer: "Set by you". Changing a raider's answer by hand (response, *As a tank*, *In the off-hand*): "Changed by you", and the right-click menu gets *Back to their answer: Need*, which puts their answer back as they sent it and removes the note; setting it back by hand to what they answered removes it too. Their next answer replaces yours.
- Removing a sent item from the list closes its popups.

## Giving the loot by master loot

A group (a friend without the add-on is enough) with master loot set to you. As master looter, the window takes the items of the group's loot threshold and better (your portrait's menu › *Loot Threshold*, Rare for a dungeon), whatever *Loot window: items from* says: the empty list's text names it ("loot one (Rare and better)"). Changing the threshold changes what the next body adds. Items added by hand are never given: only those taken from a body's loot.

- Loot a body: its items come in the list. *Award to <name>* (or *Other award*) with the body's loot still open: the item leaves the game's loot window and goes to the winner ("<name> receives loot: [item]" in chat); the row shows the winner in green.
- Award with the body's loot closed: the row shows "<name>, to give" (yellow), the status line "To give by master loot: open its loot."; opening that body's loot again gives it at once.
- The winner too far away, or not eligible: "<name> can't receive [item] by master loot now (too far away?): open the loot again to give it."; the row stays "to give". Come closer and open the loot again: it's given.
- Another loot method (group loot, free for all) or not the master looter: no giving, the award is written as before, the row shows the winner in green.
- *Undo last award* on an item given: "[item] was already given to <name>: get it back by trade."; the award is undone in the ledger, the item is back without a winner. On an item not given yet: it's no longer to give.
- A new body's loot, and *Clear* › *Remove the awarded items*, keep the items still to give; *Remove every item* or right-click › *Remove from the list* removes them.

Items that leave the loot without Prorata (the friend inside the instance, master loot to you):

- Before the award, give an item from the game's own menu (right-click it in the game's loot window, pick your friend): its row shows "Left the loot" (gray). Awarding it: the award line, then "[item]: whoever has it, trade it to <name>.", in your chat and in group chat; the row shows the winner in green.
- Before the award, click an item in the game's loot window to take it into your bags: the row shows "In your bags" (yellow) within a second. You can still send it to the group and award it. Awarded to your friend: "[item]: <name>, trade with <you> to get it.", in your chat and in group chat (your friend sees it), the row "<name>, to trade" (yellow), the status line "In your bags: trade it to its winner." Trade it: the row turns to the winner in green. Awarded to yourself: no trade line, the winner in green.
- Award an item with the loot closed ("<name>, to give"), then open the loot and take the item into your bags yourself: after a second, "[item]: <name>, trade with <you> to get it." in group chat, and the row "<name>, to trade".
- A new body's loot, and *Clear* › *Remove the awarded items*, keep the items still to trade from your bags; once traded, they go like any awarded item.
- Trading (two accounts): award an item in your bags to your friend ("<name>, to trade"), then trade it to them. Once the trade goes through, the row shows their name in green, and *Clear* › *Remove the awarded items* counts it. Cancel a trade instead: the row stays "to trade".
- *Fill trades*, under the item list, ticked by default: hover it for its tooltip. Award two items in your bags to your friend (one looted into your bags, one shift-clicked into the list), then open a trade with them: within a second, both items are in the trade window. The shift-clicked one's row shows "<name>, to trade" while it's in your bags, and stays in the list when you loot a new body. With the loot window closed, it works the same. With it unticked, nothing goes in by itself. Ticked or not, it's kept after a /reload.
- Kept list: with items in the loot window (one awarded and in your bags, one not awarded, one sent with its answers open), /reload: the list is back as it was, the open answers closed ("Answers closed"), and *Fill trades* still fills the trade. Log out and back in: the same. An item traded, or given by master loot, before the reload doesn't come back; an item added more than 2 hours ago doesn't either.
- Two identical items from one boss, both taken into your bags and awarded to two players: trade one to its winner; that row shows its winner, the other stays "to trade" until traded.
- Loot a body with two items, take the first into your bags, close and reopen the loot: the second item isn't added twice.

## GP formula page

*Options › AddOns › Prorata › GP formula*, between General and Loot.

- The header: the title, *Defaults* at the top right, the *Ruleset* line, *Test an item's GP price* and its field, then the divider. Below it, the sections scroll (mouse wheel, or the bar at the right, shown only when the page doesn't fit), with a gap before each: *Formula*, the formula line in grey, *Base* 100, *Item level step* 30, *GP decimals* 0; *Quality offsets*: Uncommon −2, Rare −1, Epic 0, Legendary 1; *Slot multipliers*: head, chest, legs 1, shoulders… 0.75, neck… 0.5, two-handers 2, one-handers 1.5, off-hand weapons 0.5, shields 0.5, ranged 0.5; *Multipliers by use*: three columns, each headed by a ticked checkbox: *Hunter* (two-handers 1, one-handers 0.5, ranged weapons 1.5), *Tank* (one-handers 0.5, shields 1.5), *Off-hand* (one-handers 0.5); *Off-spec costs* 0 %, *Greed costs* 0 %. Hovering a field explains it (the neck line lists its slots).
- Shift-click an epic chest of item level 65 into *Test an item's GP price* (click the field first): "448 GP". A one-hander shows its price for a hunter, a tank or an off-hand in brackets. An item ID and Enter works too. Hovering the field shows the item's tooltip below it, with its Prorata line; shift-clicking another item while hovering switches the tooltip.
- *Base* 50, Enter: the preview and the item tooltips follow at once (282 for that chest). Type `abc` and leave the field: "Base: not a valid value." in chat, back to 50. Escape while typing: back to the saved value. `0,5` in a multiplier is taken as 0.5.
- *Base* 48.3, *Item level step* 26, *GP decimals* 1: the chest at 273.2; prices with decimals in the tooltips.
- With 1 decimal, award the chest (award window): its GP field shows 273.2; the chat line says "273.2 GP"; the Standings tab's GP shows the decimal, and `/prorata standings` and `/prorata log` too. Type `68,5` in the GP field: *Award* works, the log says 68.5. `68.555`, `-5` or `abc`: *Award* is disabled. In the loot window, the same with its GP field, and *Other award* lists the decimal GP. With decimals back to 0, the standings show whole GP again (a decay of 10% on 273 shows 246, not 245.7). Then *Defaults*.
- `/prorata item <link> 12,5`: "price set to 12.5 GP"; `12.555`: the usage line.
- *EP/GP correction*, *Add GP*, `2,5`: the preview's GP column shows the balance at the ruleset's decimals and "(+2.5)"; *Apply*: the chat line says "Add GP 2.5", `/prorata log` "2.5 GP". `2.555` or `abc`: *Apply* disabled. *Add EP* `0.5`: the EP column "(+0.5)". *Decay* with 1 decimal: the GP column and its change with one decimal; with 0, whole.
- *Rare* −0.5: a rare chest costs more; the epic doesn't move.
- *Off-hand weapons* 1: an off-hand weapon's price changes, a one-hander's off-hand price doesn't.
- *Tank* one-handers 0.75: a one-hander's tooltip splits its brackets, "(hunter or off-hand: M, tank: K)"; a main-hand one "(hunter: M, tank: K)". The loot window and the award window charge a tank that price. Back to 0.5: one group again.
- Untick *Tank*: its two fields grey out; tooltips drop "tank" from their brackets (a shield has none left); in the loot window's right-click menu and the popups nobody gets *As a tank* or *Off-spec as a tank*, and a tank pays a shield's slot price. Hunter and off-hand are unchanged.
- Untick *Hunter*: a hunter pays the slot's price for a bow, and can now be asked the tank or off-hand use. Untick *Off-hand*: *In the off-hand* is no longer asked.
- All three unticked: no brackets on any tooltip, nobody asked any use.
- *Off-spec costs* 50: the tooltips add "Off-spec: N GP, greed: 0 GP".
- *Defaults*, confirm: every value back, the switch ticked. `/reload`: changes stay.
- A rank without *Change the GP prices*: no *Defaults* button, "Read-only: your guild rank can't change the GP prices." in its place, every field and the switch greyed; the item preview still works.

## Rulesets

- *GP formula* page: *Ruleset* shows "Default" ("Par défaut") and *New*, *Rename*, *Delete*; *Delete* is greyed, its tooltip says the default ruleset can't be deleted. The dropdown's tooltip says which rosters use it.
- *New*, "Raid 10": the page shows Raid 10 with the default formula. *New* again with "raid 10" or "default": "Another ruleset already has this name." in chat.
- Change *Base* in Raid 10 to 30; switch the dropdown to Default: its base hasn't moved.
- `/prorata roster ruleset`: both rulesets listed, the chosen roster's marked "(active)" ("(actif)"). `/prorata roster ruleset raid 10`: the warning ("Changing the ruleset of <roster> from Default to Raid 10 changes the GP …"), nothing changed; `/prorata roster ruleset raid 10 confirm`: "<roster> uses the ruleset Raid 10."; the ruleset already used, without `confirm`: no warning; `/prorata roster` adds "Ruleset: Raid 10"; `/prorata log` shows "Ruleset: Default to Raid 10".
- Item tooltips now say "Prorata (Raid 10): N GP", at the lower price. Award window and loot window on that roster: the same price. A roster still on Default: the default price.
- `/prorata item <link> 300`: "<item> (Raid 10): price set to 300 GP…"; Default's price for it unchanged.
- *Delete* on Raid 10 while the roster uses it: greyed, the tooltip names the roster. `/prorata roster ruleset default confirm`, then *Delete*, confirm: gone, the page shows Default; the tooltips lose the ruleset name.
- *Rename* on Default: the name is ready to type over; "Raid 25": shown everywhere, as "Raid 25 (par défaut)" in the page's dropdown, and "Default" is then a free name. *Rename* it "par défaut" (any case): back to no name of its own, "Par défaut" alone in the dropdown, "Default" for an English client.
- Closing and reopening the options keeps the ruleset shown; after `/reload`, the page opens on your session's or chosen roster's ruleset.
- A rank without *Change the GP prices*: no *New*, *Rename*, *Delete*, the dropdown still switches; `/prorata roster ruleset <name>` needs *Manage the rosters*.

## Permissions

In a guild. The guild master always has every permission: to see a refusal, play a character of a lower rank, or (as guild master) set a permission to a rank above an alt's and log the alt.

- *Options › AddOns › Prorata*: the General page (minimap button, compartment, date format), then the *GP formula* page, the *Loot* page (*Loot window: items from*, *Answer time*) and the *Permissions* page in the list under it.
- *Permissions*: the *By guild rank* section, its header tooltip explains it. Four dropdowns, *Change the permissions*, *Change the GP prices*, *Manage the rosters*, *Handle EP and GP*, each on the guild's third rank ("<rank name> and above"); the list shows the guild's own rank names, the first one without "and above". Each tooltip says what it covers.
- Change one: it stays after `/reload`. With a rank that lacks *Change the permissions*, the four dropdowns are greyed.
- Below the guild master, *Change the permissions* lists only your own rank and those below it: you can't take it from your own rank. The guild master's list has every rank; the other three dropdowns have every rank for everyone.
- Outside a guild: the dropdowns are greyed, and everything else is allowed.
- A rank without *Handle EP and GP*:
    - Standings tab: no *Award*, *EP/GP correction* or *Decay* button. `/prorata award <item>` says "Your guild rank can't handle EP and GP." and opens nothing. A window already open when the rank changes hides its *Award*, *Apply*, *Decay* button, and the last award with *Undo last award*.
    - Raid tab as group leader: the start works as for any leader (sessions need no rank, only witnesses), and the amounts can be clicked. In the session, its leader and master looter award and undo their own awards.
    - Loot window: no *Answer time*, *Roll all*, *Send to the group*, *GP*, *Award to*, *Other award*, *Temporary price*, last award or *Undo*: the items, their candidates and *Clear* still show and work.
    - `/prorata ep 10`, `gp 10`, `award`, `award <item> need <name>`, `decay confirm`, `undo`: the message, nothing written (`award` and `undo` work in a session you lead or are master looter of). `start` and `reward` work for the group's leader. `/prorata award` refuses too; `/prorata decay` still shows the last decay; `/prorata end` still ends your session.
- A rank without *Manage the rosters*: `/prorata roster create|rename|archive|delete|set|add|remove` say "Your guild rank can't manage the rosters."; `/prorata roster` and `roster use` still work. The Rosters tab has no *New*, *Rename*, *Archive*, *Delete*, add line, *Save* or *Revert*; the settings are greyed and right-clicking a member opens nothing; clicking a roster still chooses it.
- A rank without *Change the GP prices*: `/prorata item <item> 120` and `reset` refuse; `/prorata item <item>` still shows the price. In the loot window, *Keep the GP typed as its price* isn't shown, and the award keeps no price.
- Promote or demote the character in the guild: the buttons follow at once, without `/reload`.

## Rosters, sessions and the ledger (commands)

Alone, the group is the player; in a group, try it with a friend too.

- `/prorata roster create Main raid`: created and chosen; `/prorata roster` lists it with its settings.
- `/prorata roster set startingEP 50`, then `/prorata roster add` on a target: the player joins with 50 EP; removing and adding them again gives nothing more.
- `/prorata roster add raid`: every group member is added.
- `/prorata start` as the group's leader, with two witnesses (Witnessed sessions above): "Waiting for two group members to witness the start.", then the players online and in your zone get the session EP and the start bonus; an offline player and one in another zone are listed as skipped. As a member who isn't the leader: refused.
- The offline player logs in, the other one comes into your zone: within 10 seconds each gets the session EP, with a line in chat. A player who joins the group gets it too; leaving and joining again gives nothing more.
- `/prorata reward <name>` on a skipped player: the session EP, without the start bonus; a second time: refused.
- `/prorata end`, then `/prorata start` again the same day: the players rewarded by the first session are skipped as "already rewarded today"; with `/prorata start nolimit` they aren't. After the daily reset, they are rewarded again.
- `/prorata log`: the roster's changes are listed (created, settings, members added), and `/prorata undo` skips them.
- `/prorata gp 120` on a target: `/prorata log` shows it as a correction. With an item link in it: "An item is awarded with /prorata award …", nothing charged.
- `/prorata undo`: the last entry is undone, shown "(undone)" in the log, and the standings change back.
- Undo a raid (an officer; the session needs three accounts to start, Witnessed sessions above): after a session with a few players, an award in it and one player's entry undone on its own, `/prorata undo session` shows "Last session of <roster>: <date>, Session started: …" and the confirm line; nothing changes. `/prorata undo session confirm`: "Undone: …"; the Standings drop every EP, amend, award and loot of that session, the correction written before it stays. In History, every line of the session is greyed, its tooltip "Undone by <officer> on …"; *Undo* is disabled on each of them. If the session was open: the Raid tab is back to the start, the leader and master looter lose their buttons, and a player joining writes nothing.
- From History instead: select "Session started" and *Undo*: the confirmation says "Undo this whole session? Its EP, amends, awards and loot stop counting." Then select the undo line and *Undo* it (the redo): the session counts again, except the player's entry undone on its own; an open session is open again.
- A member without *Handle EP and GP*, even the session's leader: no *Undo* on "Session started", and `/prorata undo session confirm` says the rank can't handle EP and GP.
- In normal play, no entry shows "(already counted for …)" in `/prorata log`: the starting EP, the session EP and bonus, and loot window awards count as before. A duplicate needs two officers writing the same thing before sync; the model tests cover it.
- `/prorata award <item link> <name>`: need, at the tooltip's price ("273 GP to … (need) [item]"); the Standings tab shows the GP. `/prorata award <link>` alone opens the award window on the item, need chosen; `/prorata award <link> greed` opens it on greed. An unknown name: "No player found with this name." `/prorata award abc`: the usage line. `/prorata award <link> greed <name>`: 0 GP, "(greed)". `/prorata award <link> disenchant <name>` and `bank`: "[item] to … (disenchant)", no GP, and the player doesn't appear in the standings for it. A hunter winning a two-hander, a bow or a one-hander pays its hunter price, "(need, hunter)"; a player set as tank in the group winning a shield or a one-hander pays the tank price, "(need, tank)". An item without a price (a token, a common item): "No price for …", the `item` command named.
- `/prorata item <link>`: "<item>: N GP, set by the formula.", as the tooltip; a weapon, shield or ranged weapon with the use price in brackets, "N GP (hunter or tank: M), set by the formula." `/prorata item <link> 300`: "price set to 300 GP"; the tooltip now says "Prorata: 300 GP (set price)", without the hunter/tank price; `/prorata item <link>` says "set by <player> on <date>"; `/prorata award <link>` charges 300, to a hunter too, without "(need, hunter)". A token: no price, then `/prorata item <token> 500` gives it one, on its tooltip and in awards. `/prorata item <link> reset`: back to the formula. `/prorata item <link> abc`: the usage line. `/prorata undo` takes back the last award.
- `/prorata decay`, then `/prorata decay confirm`: EP and GP drop by the roster's percentage; `/prorata decay` then shows its date.
- `/prorata standings`: a guest of the session is marked "guest"; after `/prorata end`, it shows only with `/prorata standings all`.
- A player with a space in their name, by whole name and by first name, in `roster add`, `ep` and `gp`.
- `/prorata roster archive Main raid` with a session open: refused until `/prorata end`. Archived, the roster is frozen: `ep`, `gp`, `decay`, `undo`, `start`, `roster add`, `remove`, `set` and `rename` each say it is archived; `standings` and `log` still read it.
- `/prorata roster archive Main raid`: hidden from `/prorata roster` (a line counts the archived ones), shown by `/prorata roster all`; archiving it again brings it back.
- `/prorata roster delete Main raid` on an active roster: refused, asking to archive it first. Archived: it says what goes, and `/prorata roster delete Main raid confirm` deletes it; the chosen roster is cleared when it was this one, and the name can be used again.
- `/reload`: everything is still there: the rosters with their names, settings, members and ruleset, the archived and deleted ones as they were, the rulesets with their formula and item prices, the permissions. They are rebuilt from the ledger at each load.

## Sandbox

What you do in a sandbox never reaches the real data, so these steps are safe on the live guild: the sandbox goes away by itself 3 days after its last entry. Two accounts, both in the guild.

- As an officer (*Manage the rosters*): the minimap button's right-click menu has *Sandbox*, then *Start a sandbox*. The chat says "[Sandbox] Sandbox started: …"; the main window shows "Sandbox: what you do here is for testing…" at the top.
- In the sandbox: give a player 100 EP (*Correction*). The Standings tab shows it. *Sandbox*, *Back to the real data*: the player's EP is back to what it was, History has no line for it; the top line is gone.
- On the second account: *Sandbox* shows "Join: <officer>'s sandbox, last entry …". Join it: the 100 EP shows there too, synced.
- In the sandbox, archive then delete a roster: it's gone in the sandbox only; back to the real data, it's there, untouched.
- `/prorata sandbox` lists the sandboxes going on and says which one you play.
- *Sandbox*, *End this sandbox*, *Yes*: "Sandbox ended: its entries go away for everyone."; the second account, in it, gets "The sandbox is over: you see the real data again." and its *Sandbox* menu no longer lists it.
- In a raid with a real session open, being in sandbox mode: within a few seconds, "Sandbox mode is off: you are in a raid." in chat.
