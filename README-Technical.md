# Prorata // Technical Reference

Architecture notes and contribution guidance for developers working on Prorata. For end-user documentation, see [README.md](README.md).

> **Status: beta.** Update this file as the add-on changes.

## File Map

```
Prorata_EPGP/
├── .github/ISSUE_TEMPLATE/
│   └── bug_report.yml             Bug report form: version, game build, steps, Lua error
├── .github/workflows/
│   ├── checks.yml                 luacheck and the offline suites on every push to main and every pull request
│   ├── package.yml                BigWigs packager on tag push: the GitHub release with this version's changelog, then the Discord post
│   └── announce.yml               Posts a release on Discord again, by its tag (run by hand)
├── .github/scripts/
│   └── announce-discord.sh        The Discord post: the version's changelog section, linked to the GitHub release (and CurseForge and Wago once set)
├── .githooks/
│   └── pre-push                   Refuses to push a release tag before its Checks passed
├── .vscode/
│   ├── settings.json              Lua language server: Lua 5.1, Ketho WoW API annotations
│   └── extensions.json            Recommended extensions
├── .luacheckrc                    Lint config, skips Libs/
├── .pkgmeta                       Package name (Prorata); library externals; the developer documents, Tests and Media/Source stripped from the package
├── Core/
│   ├── Core.lua                   The add-on's namespace: the translated texts (ns.L), the version, chat printing, change listeners (ns.OnChange, ns.Changed), the events, /prorata
│   ├── Store.lua                  The saved data (AceDB): defaults, ns.db, ns.data and ns.settings, set on ADDON_LOADED; an empty guild
│   ├── Canonical.lua              An entry's canonical bytes, the same on every client, and its ID: their hash
│   ├── Keys.lua                   The account's Ed25519 key pair, made at the first login; signing with it
│   ├── Sync.lua                   Sync's model: a Bloom filter of the IDs held, what a player whose heads and filter are given lacks
│   ├── Versions.lua               Add-on versions: the packager's versions compared, the version each player's messages gave this session
│   ├── Ids.lua                    IDs unique without asking anyone, for rosters, rulesets and loot drops: the author's GUID, the time, a counter never reset in a session
│   ├── Characters.lua             The characters by GUID, with the name and class last seen
│   ├── Ledger.lua                 The append-only ledger: EP, GP, decay, revert and amend entries, a player's part in a session, and the changes to the rosters, rulesets, permissions and sessions; undo, amend, last decay, starting EP given
│   ├── State.lua                  The rosters, rulesets, permissions and sessions made from the ledger's changes: applied as written, rebuilt at load and when an older change arrives
│   ├── Rosters.lua                The rosters: create, rename, archive, delete, settings, members (the starting EP on joining), as roster entries, and how each is applied
│   ├── Sessions.lua               Raid sessions made from the ledger: start, lead taken over, end; one entry per player (the EP, or 0 and why), amended when they get it; the leader's rewards
│   ├── Standings.lua              Balances replayed from the ledger, priority, the standings list, a player across the active rosters
│   ├── Prices.lua                 GP prices: epgpweb's formula, slots and their modifiers by use, a ruleset's price settings with defaults
│   ├── Rulesets.lua               The rulesets: the default one and named ones, each with its price settings and item prices; created, renamed, deleted, chosen by the rosters; as ruleset entries, and how each is applied
│   ├── Permissions.lua            Who may do what: each permission's lowest guild rank allowed (ranks 0 to 2 by default), the guild master always; as permission entries
│   ├── Registry.lua               Who uses which key: key entries, endorsements (signed, checked), the root, fully endorsed keys; made from the ledger
│   ├── Loot.lua                   An item's candidates ranked: response, minimum EP, priority, roll; ties; the 1 to 100 roll; the loot messages, built and read
│   ├── Comm.lua                   Add-on messages with the group (raid or party), queued through the game's throttle; alone, back to the player
│   ├── Current.lua                What the game says now: the guild, the chosen roster, the group (online, zone), the server time, the daily reset; session checks
│   ├── Signing.lua                The signing queue: this account's entries signed in the background, a few milliseconds a frame, never in combat, then sent
│   ├── Checking.lua               The checking queue: every entry received counts at once, its signature checked afterwards in the background
│   ├── Live.lua                   Live sending and sync: each signed entry to the guild, and to the group for a raid's; heads, batches and GETs; the inbox; hellos with the add-on's version
│   ├── Endorsing.lua              This character's key registration in the guild played: endorsements asked for by whisper, checked, held, the key entry written; endorsements given to others
│   └── Commands.lua               The /prorata commands, on the chosen roster
├── Crypto/                        From Who's Who
│   ├── Slicing.lua                ns.Crypto, and its slicing: Slice (yields inside a coroutine), Protected (pcall that lets yields through)
│   ├── SHA512.lua                 ns.Crypto.SHA512, ToHex, FromHex
│   └── Ed25519.lua                ns.Crypto.Ed25519: PublicKey, Sign, Verify
├── Locales/
│   ├── enUS.lua                   English texts (AceLocale default)
│   └── frFR.lua                   French texts
├── Media/
│   ├── Icon.tga                   Add-on icon, 128×128, 32-bit uncompressed: the TOC's IconTexture, the minimap button and the window's portrait
│   └── Source/prorata_epgp.png    The icon's source image (not packaged)
├── Tests/
│   ├── Crypto-Test.lua            Offline suite: SHA-512 and Ed25519 against OpenSSL and RFC 8032 vectors, sliced; an entry's canonical bytes and ID
│   ├── Data/Crypto-Vectors.lua    The vectors, generated with OpenSSL
│   ├── Support/Bit.lua            An offline stand-in for the game's bit library
│   ├── Locale-Test.lua            Offline suite: every key used is in enUS, every enUS key is used, frFR has exactly the enUS keys
│   └── Model-Test.lua             Offline suite: characters, rosters, the ledger and its chain (hash IDs, parents, the same order whatever the arrival, a branch joined), decay (EP and GP, EP only, GP only), revert, amends, sessions (one part per player, the lead taken over, rebuilt from the ledger), standings, GP prices (epgpweb's examples, the guild's settings: decimals, quality offsets, uses), loot ranking and the loot messages; the state made from the ledger: rebuilt the same, the last change winning whatever order it arrived in, what doesn't fit skipped
├── UI/
│   ├── Skin.lua                   Bridge to EllesmereUI's skinning functions, applied once it hands them over
│   ├── Settings.lua               The settings in the game's Options › AddOns, one page per subject: General and Loot (the game's settings list, bound to ns.settings), Permissions, and the GP formula's page registered for FormulaSettings.lua
│   ├── Launcher.lua               The minimap button and the add-on compartment entry (LibDBIcon), registered on PLAYER_LOGIN
│   ├── FormulaSettings.lua        The GP formula's page in the game's options, a canvas: the guild's price settings, saved field by field, read-only without the config permission; an item's price with them
│   ├── Tooltip.lua                The GP price on item tooltips (TooltipDataProcessor)
│   ├── Loot.lua                   The loot window: the items from the game's loot window or shift-clicked, the chosen one's candidates ranked, the award to the first, to the disenchanter, the bank or another player; sending items to the group, the answer time, the answers; giving the awarded items by master loot; the items that left the loot another way, into your bags (counted against the bags when looted) or elsewhere
│   ├── LootPopups.lua             The raiders' popups, one per item sent, stacked: each answer's GP, their priority, tank and off-hand, the time left
│   ├── Dialogs/
│   │   ├── Dialogs.lua            The dialogs' frame (DefaultPanelFlatTemplate, closes on Escape), labelled lines, inputs, dropdowns, buttons, the player choice (Apply to, from the group, target, name completion)
│   │   ├── Correction.lua         The EP/GP correction dialog: chosen players or the whole roster, EP or GP added or removed, note, preview
│   │   ├── Decay.lua              The decay dialog: the whole roster or chosen players, percentage of EP and GP, EP only or GP only, note, last decay, preview
│   │   └── Award.lua              The award dialog: roster, item link, winner from the group or the roster, outcomes with their GP, use, GP, chat line, undo the last award
│   └── Main/
│       ├── Lists.lua              The tabs' lists: columns laid out right to left, sortable headers, class names and icons, footer, the roster dropdown
│       ├── Window.lua             The main window (ButtonFrameTemplate, closes on Escape) and its tabs (PanelTabButtonTemplate)
│       ├── Standings.lua          The Standings tab: the standings in a ScrollBox list, sortable, the non-members checkbox, the correction and decay buttons
│       ├── History.lua            The History tab: the roster's ledger newest first, by player and kind, undone entries shown or not, Undo of the entry chosen
│       ├── Raid.lua               The Raid tab: the group with the EP each gets (click an amount to give or hold it back) and the start, or the open session's players (with or without EP, undone ones too), End
│       └── Rosters.lua            The Rosters tab: the rosters (choose, new, rename, archive, delete), the chosen one's members (add by name, target or group; remove by right-click), its settings and ruleset (save, revert)
├── Libs.xml                       Library load order (Libs/ is generated by the packager, not committed)
└── Prorata_Camelot.toc            WoW Forever (interface 16001), the only flavor
```

The repository is `Prorata_EPGP`, but the add-on's folder, TOC and package are `Prorata`: link the clone into `Interface\AddOns\Prorata`.

## Flavor

Prorata runs on WoW: Forever only, through its single `_Camelot` TOC, which no other client loads. Forever runs the retail API with Forever's own differences: characters are named "First Surname" with no realm, `UnitName` gives the first name only, and registering an event the client doesn't know throws (check it with `C_EventUtils.IsEventValid` first).

## Model

The model files (`Ids`, `Characters`, `Ledger`, `State`, `Rosters`, `Sessions`, `Standings`, `Prices`, `Rulesets`, `Loot`, `Permissions`) never call the game: they take the guild's data table, the time and the author as arguments, so `Tests/Model-Test.lua` runs them under plain Lua. `Current.lua` reads the game for them, and `Commands.lua` calls them.

- **State.** The ledger holds every change: the rosters (`rosters`, `deletedRosters`), the rulesets (`rulesets`, `deletedRulesets`), the permissions (`permissions`) and the sessions (`sessions`) are made from it and never changed otherwise. Each module checks a change, writes it as an entry (`roster`, `ruleset`, `permission`, `session`), and `Ledger` hands it to `State`, which applies it with the module's `Apply` when it comes last in the replay (an entry written here always does); otherwise (an entry received) it rebuilds the whole by replaying every change in the chain's order (`Ledger.Order`). The last change wins, so every player holding the same entries gets the same result whatever order they arrived in. `Apply` checks each change again and skips what doesn't fit (an unknown or deleted roster or ruleset, a value out of bounds, a key it doesn't know), and copies what it keeps: the state never holds an entry's own tables. A roster's creation carries its settings, so later defaults don't change it. `Store.Init` rebuilds each guild's state at load; the saved tables are only a copy of it.
- **Rosters.** Each has its members, settings and ledger. A removed member stays in `members` with `active = false`. An archived roster is frozen: the model refuses every change to it (EP, GP, decay, revert, rename, settings, members, sessions) until it is brought back, and it can't be archived while one of its sessions is open. Only an archived roster can be deleted: its sessions go (its deletion's `Apply` drops them), its entries stay in the ledger, which only grows; `deletedRosters` keeps its ID, when and by whom, and a deleted roster takes no later change, not even a creation with its ID.
- **Ledger.** Entries are never changed. They make one chain per guild: each names its `parents`, the guild's heads when it was written (`Ledger.Heads`, the entries no other names), sorted; its ID is the hash of its canonical bytes, parents included (`Canonical.Id`), so a changed entry, or one moved in the chain, is another entry. Two authors writing apart make a branch, and the next entry joins it. `Ledger.Order` is the replay order, every client holding the same entries gets the same: Kahn's topological sort, an entry after its parents, the ready entries by time, then ID; a parent not held yet is skipped, and a loop (only forged IDs make one) goes last by time. It is kept per guild, not saved: an entry written here descends from every entry held, so it goes last and becomes the only head; one received (`Ledger.Receive`, which checks it hashes, for sync) makes it again. A mistake is fixed by a `revert` entry. A revert can be reverted: an entry is reverted while one of its reverts isn't reverted itself (`Ledger.RevertedSet` follows the chain), so a revert of a revert gives the entry back, whatever order they arrived in. An entry with its amends and reverts is a chain (`Ledger.Chains`), undone like an editor's undo (`Ledger.CanRevert`): only its top can be reverted, the last step in effect (the entry, or its last amend not reverted), and only its last revert in effect that took back a step, while that step comes after the top (a redo). A new amend drops the redo. Everything else is refused: the entry while an amend counts ("amended"), any other amend or revert ("superseded"). A redo isn't reverted itself: the step it gave back is. The History tab's *Undo* follows it; `/prorata undo` (`Ledger.LastByAuthor`) never reverts a revert. A player's part in a session can also be fixed by an `amend` entry (`Ledger.Amend`): its `target` and new `amount`, `bonus` and `skip`. An amend or a revert copies its target's `session`, so a session's entries are all found by that field (its start by its ID). The replay uses the last amend not reverted (`Ledger.Amends`, `Ledger.Values`) in the entry's place, as if it had been right from the start: a decay written after the entry applies to the amended EP. Reverting the amend that counts brings the one before back; the entry can be reverted once no amend counts. An entry for several players (a correction, a decay) is never amended (`Ledger.CanAmend`). Every change to a roster (creation with its settings, rename, a setting with its value before and after, its ruleset, a member added or removed, archive, brought back, deletion) is a `roster` entry; every change to a ruleset a `ruleset` entry, to a permission a `permission` entry, a session's start, lead and end a `session` entry (State). They change no standing, can't be reverted (another change undoes them), and undo skips them. The standings are replayed from the roster's entries in that order, skipping the reverted ones: an entry written apart (offline) and received later takes its place by time among those it doesn't descend from, and reverting a decay undoes it whole. What is given once per player carries a `unique` key: the starting EP (`starting`), a player's part in a session (`session:<id>`; `bonus:<id>` in earlier test builds), a loot window award (`drop:<id>`, the item's own ID in the window). The replay counts each key once per player, the first entry in the replay not reverted; another entry with that key counts only for the players it hasn't counted for yet (`Ledger.Skipped`, `Ledger.Counts`), and `/prorata log` marks it "already counted for". Two officers writing the same thing before sharing their entries can't double it.
- **Priority** = EP / (base GP + GP). The base GP is added when computing, never stored, so it never decays (the roster's base GP, not the price formula's base); GP taken below 0 by a correction counts as 0. A decay multiplies EP and GP, or only the one its `only` names, by (1 − percent / 100). Values are kept exact and rounded only for display.
- **Awards.** Need, off-spec or greed is a `gp` entry (reason `loot`) with the item, its `outcome` and the winner's `use` when it changed the price; it can be 0 GP (off-spec and greed are free by default). Disenchant and bank are a `loot` entry: the item and who got it, no amount, no standing changed. Both are reverted like any entry; `Ledger.LastAward` finds the last one not reverted.
- **GP shown and typed.** `Prices.Show` gives an amount with 2 decimals at most, trailing zeros dropped (awards, the log, the loot messages, the GP fields); `Prices.Format` a balance at its roster's ruleset's decimals (the standings, the correction and decay previews; `Dialogs.Changed` takes a formatter for the value and another for the change), as decay leaves decimals a ruleset of whole GP doesn't show; `Prices.Parse` reads typed GP: digits, then a point or a comma and 1 or 2 digits.
- **Prices.** GP = base × 2^(ilvl / ilvl step + quality offset) × slot modifier, rounded down to the guild's decimals (0 by default, up to 2): epgpweb's formula, its constant 0.483 × 100 as the default base (48.3), the item level step 26, the quality offsets epgpweb's rarity − 4 (uncommon −2 to legendary 1). Uncommon to legendary only (quality 2 to 5). `Prices.UsePrices` gives each use's price, the uses of the same price together, for the tooltip's brackets. The slot comes from the item's equip location, a wand counting as a minor slot, an off-hand weapon having its own modifier; two-handers, one-hand and main-hand weapons, shields and ranged weapons have a modifier by use in place of the slot's, each use its own (`hunterTwoHand`, `hunterOneHand`, `hunterRanged`, `tankOneHand`, `tankShield`, `offHandOneHand`; one-hand and main-hand weapons share the hunter's and the tank's; neither a main-hand weapon nor, in Forever, a two-hander goes in the off-hand; for several uses at once, the hunter's comes first, then the tank's), unless the guild turns that use off (`uses.hunter`, `uses.tank`, `uses.offHand`): then it pays the slot's price and `Prices.Uses` leaves it out, so no one is asked about it. The settings live in each ruleset's `priceSettings`, by key (`base`, `decimals`, `mods.twoHand`, `offsets.rare`, `uses.tank`): `{ value, at, by }`, the value nil when back to its default from `Prices.DEFAULTS`; `Rulesets.SetPriceSetting` changes one, after `Prices.CheckSetting` checks the type and limits, and `Rulesets.ResetPriceSettings` puts them all back in one entry. A change to the value already set writes nothing. Off-spec and greed are a percentage of the price, 0 by default, rounded to the nearest at the guild's decimals. A price set by hand is kept in the ruleset's `itemPrices` by item ID (`gp`, `at`, `by`), in place of the formula's whatever the use; set back to the formula, it keeps `at` and `by` without `gp`. `Rulesets.SetItemPrice` changes it, after `Prices.CheckItemPrice`.
- **Starting EP** is an `ep` entry (reason `starting`) written once when a player joins a roster; a reverted one is given again on the next join.
- **History tab.** It lists `Ledger.Entries` backwards; `Ledger.Skipped` marks what an earlier entry already counted for, and each revert's `target` marks its entry undone, and each amend its entry amended (greyed, "Amended by"); an amend shows the EP before and after it. Its tooltip and the undo confirmation use `Commands.Describe`, the `/prorata log` line. *Undo* calls `Ledger.Revert`, which refuses an undo, a change to a roster, a ruleset, a permission or a session, an entry already undone and an archived roster's; the button follows the same rules (`canUndo`).
- **Rosters tab.** Clicking a roster chooses it (`Current.SetRoster`), as `/prorata roster use` does. Its settings are edited together: what's typed stays pending (per roster, dropped on choosing another) until *Save*, which calls `Rosters.SetSetting` for each changed field and `Rosters.SetRuleset`; a refused value stays typed and is named in chat. A name typed in the members' field is looked up by `Current.FindPlayer`: the group, then the guild's known characters, then the guild's members from the game's guild list (`Current.GuildMembers`, read with `C_Club`, which also gives the members list its ranks; the tab asks the server for it with `C_GuildInfo.GuildRoster` when shown, as the guild window does, and refreshes on `GUILD_ROSTER_UPDATE`); empty, it takes the target. Its completion lists, among those not members yet, the group's players, the guild's members and the guild's known characters, through `Dialogs.SetNameCompletion`, which the award dialog and the player choice use too.
- **Sessions.** A session is made from the ledger: its `session` entries (`change` `start` with its roster, `sessionEP`, `startBonusEP` and `onceADay`; `lead`; `end`) build `guild.sessions` (`Sessions.Apply`), and its ID is its start's. Each player's part is an `ep` entry of their own (reason `session`, the session's ID, one player): `amount` (the session EP), `bonus` (the start bonus, at the start only), or 0 and `skip`, why they got nothing (`offline`, `zone`, `today`, `withheld`). The session's players are those entries (`Sessions.Players`): everyone who was there, with or without EP, late arrivals too; nothing else lists them. Only the group's leader writes a session's entries, and leads one session at most, on any roster (`Sessions.OpenBy`; a second start is refused with "open"): a group has one session. The Raid tab shows that session whatever roster is chosen; before the start, the leader picks its roster there, apart from the chosen roster, and the start chooses it for the Standings tab. At the start, the players online and in the leader's zone get the session EP and the start bonus; with `onceADay` (on by default), not a player who got a session EP in that roster since the last daily reset (`C_DateAndTime.GetSecondsUntilDailyReset`). The others get 0 with the reason. Afterwards, `Current.CheckSessions` looks on `GROUP_ROSTER_UPDATE` and every 10 seconds, on the group leader's client only (`Sessions.Update`): a player who joins gets their part (the session EP alone, or 0 and why); a skipped player now online and in the leader's zone, unless rewarded today, has their part amended to the session EP. The leader can reward a skipped player (`Sessions.Reward`): an amend to the session EP alone, the start bonus is for the start only; a player whose part was undone gets a new part. In the Raid tab, `Sessions.Preview` tells who the start would skip, and the amounts the leader clicked go to `Sessions.Start` as `choices`: a skipped player given the EP is rewarded at the start, one held back is `withheld`, never rewarded on their own, until the leader gives them the EP. A session keeps its own `sessionEP` and `startBonusEP`, the roster's settings unless the leader typed others (whole numbers up to `MAX_SESSION_EP` 9999 and `MAX_START_BONUS_EP` 999): its late players get those, whatever the roster's settings become (`Sessions.Amounts`). `Sessions.Waiting` tells why a player not rewarded waits. When the lead passes, the new leader's client takes over the session whose leader is still in the group (`Sessions.TakeOver`, a `lead` entry); the old leader's client writes nothing once it isn't the group's leader. In a raid, online and zone come from `GetRaidRosterInfo`; in a party, from `UnitIsConnected` and `C_Map.GetBestMapForUnit` (an unknown map counts as the same zone). A player in an open session of a roster counts as one of its members in the standings (`Sessions.Attending`); outside sessions, non-members show only when asked.
- **Rulesets.** Each holds a GP formula's settings and the prices set by hand; the rosters that use it share them. Every guild has the default one, ID `default` in every player's data so that sync finds it, without a name of its own until renamed (each player sees it under their language's "Default"); `Rulesets.All` makes it. More are created with a name (1 to 40 characters, unique, any case) and start from the default formula; any can be renamed (`at`, `by` kept); the default one given its name in the player's language goes back to having none. A roster's `ruleset` is its choice, the default one without it or once its ruleset is gone; `Rosters.SetRuleset` records the change in the roster's ledger. A ruleset is deleted only if it isn't the default one and no roster uses it, archived ones included; `deletedRulesets` keeps its ID. Awards, the loot window and the award window price from the awarded roster's ruleset; tooltips and `/prorata item` from the ruleset of your open session's roster, else of the chosen roster (`Current.Ruleset`). The GP formula page shows one ruleset at a time, that one when first opened.
- **Permissions.** Four: `permissions`, `config` (the GP formula and item prices), `rosters`, `epgp` (EP, GP, awards, decay, undo, sessions). Each is the lowest rank index allowed, the ranks above (lower indexes) included; rank 0, the guild master, always has them all. No one can set `permissions` above their own rank (`Permissions.HighestRank`; refused with "own"), so no rank takes it from itself. `guild.permissions` keeps only those changed from `Permissions.DEFAULT_RANK` (2), each with `rank`, `at` and `by`; a change to the rank already set writes nothing. `Current.Can` reads the player's rank (`GetGuildInfo`): everything outside a guild, nothing while the game doesn't give the rank yet. The commands check it before writing (`permitted`), with `Current.Denied` as the message, and the windows hide the controls the rank can't use with `Lists.SetAllowed`. Reading stays open to all. The model doesn't check: it takes the author as given, and sync will check the author's rank on what it receives.
- **Players** are keyed by GUID; the name is what was last seen. Times are the server's (`GetServerTime`), so every player's entries share one clock.

## Saved Data

One account-wide SavedVariables table, `ProrataDB`, kept by AceDB (`Core/Store.lua`): the data in `global`, the settings in one "Default" profile shared by every character. AceDB saves only the values that differ from their defaults. Each guild's data is under its key, `club:<guild club ID>` (`none` outside a guild). `version` is the data format, `Store.DATA_VERSION` (4: entries named by their hash, with their parents, their author's key and signature): with another one, `Store.Init` drops the guilds' data and the rosters chosen, and keeps the key.

```lua
ProrataDB = {
    global = {
        guilds = {
            ["club:12345"] = {
                characters = { ["Player-1-00000001"] = { name = "Lyra Moonfield", class = "MAGE" } },
                -- Made from the entries (State) at every load: rosters, deletedRosters, rulesets, deletedRulesets, permissions,
                -- sessions.
                rosters = {
                    ["1-0000000A-6b49d200-00000001"] = {
                        name = "Main raid", created = 1800000000, createdBy = "Player-1-0000000A",
                        settings = { startingEP = 0, baseGP = 100, minEP = 0, sessionEP = 100, startBonusEP = 0, decayPercent = 10 },
                        members = { ["Player-1-00000001"] = { active = true, at = 1800000000, by = "Player-1-0000000A" } },
                        ruleset = "1-0000000A-6b49d100-00000001",   -- the default ruleset without
                    },
                },
                rulesets = {
                    default = { created = 0, createdBy = "",   -- name only once renamed
                        priceSettings = { base = { value = 60, at = 1800000100, by = "Player-1-0000000A" } },
                        itemPrices = { [12345] = { gp = 300, at = 1800000100, by = "Player-1-0000000A" } } },
                    ["1-0000000A-6b49d100-00000001"] = { name = "Raid 10", created = 1800000050, createdBy = "Player-1-0000000A" },
                },
                deletedRulesets = {},
                entries = {
                    ["5f0c2a9e4b7d1c3e8a6f0b2d4c6e8a1f"] = { roster = "1-0000000A-6b49d200-00000001", kind = "session", change = "start",
                        sessionEP = 100, startBonusEP = 20, onceADay = true, time = 1800000240, author = "Player-1-0000000A",
                        parents = { "c41e7b3a9f0d2e6b8a5c1f7d3e9b0a46" },
                        pubkey = "4b1e…", sig = "d07a…" },   -- every entry: the account's public key, its signature (128 hex)
                    ["a83d1e6c0f2b4a7d9e5c1b3f7a0d2e64"] = { roster = "1-0000000A-6b49d200-00000001", kind = "ep", reason = "session",
                        players = { "Player-1-00000001" }, amount = 100, bonus = 20, session = "5f0c2a9e4b7d1c3e8a6f0b2d4c6e8a1f",
                        unique = "session:5f0c2a9e4b7d1c3e8a6f0b2d4c6e8a1f", time = 1800000240, author = "Player-1-0000000A",
                        parents = { "5f0c2a9e4b7d1c3e8a6f0b2d4c6e8a1f" } },
                    ["0c7e5a3b9d1f6e2a4c8b0d7f3e5a1c92"] = { roster = "1-0000000A-6b49d200-00000001", kind = "ep", reason = "session",
                        players = { "Player-1-00000002" }, amount = 0, skip = "offline", session = "5f0c2a9e4b7d1c3e8a6f0b2d4c6e8a1f",
                        unique = "session:5f0c2a9e4b7d1c3e8a6f0b2d4c6e8a1f", time = 1800000240, author = "Player-1-0000000A",
                        parents = { "a83d1e6c0f2b4a7d9e5c1b3f7a0d2e64" } },
                    ["e14b8d2f6a0c3e7b5d9a1f4c8e2b6d03"] = { roster = "1-0000000A-6b49d200-00000001", kind = "amend",
                        target = "0c7e5a3b9d1f6e2a4c8b0d7f3e5a1c92", session = "5f0c2a9e4b7d1c3e8a6f0b2d4c6e8a1f", amount = 100, time = 1800000256, author = "Player-1-0000000A",
                        parents = { "0c7e5a3b9d1f6e2a4c8b0d7f3e5a1c92" } },
                    ["7d2f9b4e1a6c0d8f3b5e7a2c4d9f1b68"] = { roster = "1-0000000A-6b49d200-00000001", kind = "gp", reason = "loot",
                        players = { "Player-1-00000001" }, amount = 120, item = "|cffa335ee|Hitem:...|h[Sword]|h|r",
                        time = 1800000512, author = "Player-1-0000000A",
                        parents = { "e14b8d2f6a0c3e7b5d9a1f4c8e2b6d03" } },
                    ["3a9e1c7f5b2d8a4e0c6f9b1d3a7e5c20"] = { roster = "1-0000000A-6b49d200-00000001", kind = "roster", change = "setting",
                        key = "baseGP", old = 100, new = 50, time = 1800000600, author = "Player-1-0000000A",
                        parents = { "7d2f9b4e1a6c0d8f3b5e7a2c4d9f1b68" } },
                    ["b6c0e4a8f2d7b1c5e9a3d0f6b4c8e2a7"] = { kind = "ruleset", ruleset = "default", change = "price", itemID = 12345,
                        new = 300, time = 1800000700, author = "Player-1-0000000A",
                        parents = { "3a9e1c7f5b2d8a4e0c6f9b1d3a7e5c20" } },
                    ["94f7a1d5c9e3b0f8a2d6c4e1b7f9a35d"] = { kind = "permission", key = "epgp", old = 2, new = 4,
                        time = 1800000800, author = "Player-1-0000000A",
                        parents = { "b6c0e4a8f2d7b1c5e9a3d0f6b4c8e2a7" } },
                    -- kind "gp" for an award: item, outcome, use; kind "loot" (disenchant, bank): players, item, outcome;
                    -- kind "decay": percent, players only for a decay of some players, only ("ep" or "gp") for a decay of one of them; kind "revert": target;
                    -- kind "amend": target, amount, bonus, skip; kind "session": change ("start" with sessionEP, startBonusEP, onceADay;
                    -- "lead", "end" with session);
                    -- kind "roster": change ("create" with new and settings, "rename", "setting", "ruleset", "add", "remove",
                    -- "archive", "unarchive", "delete"), key, old, new, players;
                    -- kind "ruleset": ruleset, change ("create", "rename", "delete", "setting" with key, "reset", "price" with itemID),
                    -- old, new (nil: back to the default or the formula); kind "permission": key, old, new;
                    -- kind "key": guild, rank, endorsements (Registry)
                    ["c3d7a1e5b9f2c6d0a4e8b1f5c9d3a7e2"] = { kind = "key", guild = "club:12345", rank = 4,
                        time = 1800001000, author = "Player-1-00000001", parents = { "94f7a1d5c9e3b0f8a2d6c4e1b7f9a35d" },
                        endorsements = { { by = "Player-1-00000002", rank = 6, pubkey = "7d2e…", sig = "c41a…",
                            officer = { by = "Player-1-0000000A", rank = 1, pubkey = "e09b…", sig = "5b7f…" } } } },
                },
                keys = {   -- made from the key entries: by character, then key
                    ["Player-1-00000001"] = { ["4b1e…"] = { entries = { "c3d7a1e5b9f2c6d0a4e8b1f5c9d3a7e2" },
                        full = "c3d7a1e5b9f2c6d0a4e8b1f5c9d3a7e2" } },   -- root = true for the root's
                },
                endorsing = {   -- this account's endorsements held for a character's key, checked, until its key entry; not shared
                    ["Player-1-00000003"] = { key = "4b1e…", held = { { by = "Player-1-0000000A", rank = 1, pubkey = "e09b…", sig = "5b7f…" } } },
                },
                root = "a1b2…",   -- the root key entry's ID; made from the key entries
                checked = { ["5f0c2a9e4b7d1c3e8a6f0b2d4c6e8a1f"] = true },   -- signatures checked, and this account's own once signed
                rejected = { ["2e8b4d0f6a1c7e3b9d5f0a2c8e4b6d17"] = true },  -- removed for a bad signature, refused from then on
                sessions = {   -- made from the entries; its players are its "ep" entries
                    ["5f0c2a9e4b7d1c3e8a6f0b2d4c6e8a1f"] = { roster = "1-0000000A-6b49d200-00000001", started = 1800000240,
                        startedBy = "Player-1-0000000A", leader = "Player-1-0000000A", onceADay = true,
                        sessionEP = 100, startBonusEP = 20 },          -- ended = time once ended
                },
                recipients = {   -- this player's loot window: who gets disenchant and bank, by session; not shared
                    ["5f0c2a9e4b7d1c3e8a6f0b2d4c6e8a1f"] = { disenchant = "Player-1-00000001" },
                },
                deletedRosters = { ["1-0000000A-6b49c100-00000001"] = { at = 1800000900, by = "Player-1-0000000A" } },
            },
        },
        chosenRosters = { ["club:12345"] = "1-0000000A-6b49d200-00000001" },  -- the roster the commands work on
        version = 2,
        key = { seed = "9f2c…", public = "4b1e…" },  -- the account's key pair, 32 bytes each in hex (Keys)
    },
    profileKeys = { ["Lyra Moonfield - Forever"] = "Default" },
    profiles = {
        Default = {
            launcher = { hide = false, showInCompartment = true, minimapPos = 220 },
            dateFormat = "dmy",  -- "dmy", "mdy" or "ymd": every date shown goes through Store.FormatDate
        },
    },
}
```

## Signatures

The groundwork for sharing the ledger: entries are signed by their author, chained by their parents and identified by their hash (the trust model is in the design document; checking what others send comes with sync). Built so far:

- **Crypto** (`Crypto/`, from Who's Who): Ed25519 (RFC 8032) over SHA-512 in pure Lua 5.1, TweetNaCl algorithms, not constant-time. In game (Who's Who, build 1.60.1): public key 120 ms, sign 122 ms, verify 249 ms. Inside a coroutine, the code yields every 4 slice points (`Crypto.Slice`, about 1.5 to 2.4 ms of work in a frame); outside one, it runs whole. Lua 5.1 can't yield across `pcall`: sliced work that may fail runs under `Crypto.Protected`, in a coroutine of its own that counts for the caller's and passes its yields on (receiving checks each entry's hash this way inside the inbox).
- **Keys** (`Core/Keys.lua`): one key pair per installation, account-wide, made at `PLAYER_LOGIN` the first time (about 120 ms once). Forever has no `math.randomseed`: the seed is SHA-512 over local values that differ on every machine and moment. The seed sits in SavedVariables, which any add-on can read. A reinstall or a second computer makes another key, so a character can have several.
- **Canonical bytes** (`Core/Canonical.lua`): `Canonical.Bytes(entry)` is the domain `Prorata entry 1\n`, then the entry without `id` and `sig`: each value a type letter then its content, a string's length before its bytes (`s4:kind`), a whole number whole (`i50;`), another with 17 significant digits (`n12.5;`), `t` or `f`, a table's keys sorted by their own bytes between `{` and `}`. Nothing else is accepted: a function, NaN, an infinity or a key that is neither a string nor a number is an error. `Canonical.Id(entry)` is the first 16 bytes of their SHA-512 in hex: it doesn't depend on the signature, so the author knows it before signing. The format is pinned by a test, as a change changes every ID. `Canonical.Verify(entry)` checks its `sig` with the `pubkey` it carries; whether that key is its author's is for sync to know.
- **Signing** (`Core/Signing.lua`): every entry written carries the account's public key (`pubkey`, part of its bytes, so of its ID; `key` is a setting's or a permission's name). `Ledger` hands it to `Signing.Add`, which queues it; an `OnUpdate` frame, shown while the queue holds something, resumes a coroutine for up to 8 ms a frame (one slice more at most), not in combat (`InCombatLockdown`), and `Keys.SignEntry` sets its `sig`, 64 bytes in hex. About 120 ms an entry: a session start with 25 players signs in about 3 s. An entry not signed at logout is saved without `sig`; `Signing.Start` queues them at the next login, after `Keys.Ensure`. An entry written with another key (the key deleted, another computer's) isn't signed here. The History tab's footer counts what is left (`Signing.Pending`); `ns.Changed` fires when the queue empties.

## Keys

Who uses which key (`Core/Registry.lua`), made from the ledger by the replay (`State`, kind `key`) into the guild's `keys` (by character GUID, then public key: its key entries in replay order, `root`, `full`) and `root`:

- **Key entry**: written by the key's owner, signed with it (which proves they hold it): `guild` (the guild's key), `rank` (the owner's rank index), `endorsements`. Hidden from the History's lines (no roster); can't be undone (a change, like the permissions). At most two per key (`Registry.MAX_ENTRIES`): one written before an officer and a witness endorsed it, then the full one.
- **Endorsement** (`Prorata.Endorsement`): `by` (GUID), `rank`, `pubkey`, `sig` over `Registry.Bytes`: the domain `Prorata endorsement 1\n`, then (canonical encoding) the guild, the character, the key, `by` and `rank`; a witness's also holds and signs the officer's (`officer`: its `by`, `rank`, `pubkey`, `sig`). `Ledger.Confirm` checks a key entry's endorsements with its signature (`Registry.Verify`, 250 ms each): one that doesn't check, or a key entry naming another guild than the one it is in, was forged by its owner, and the whole entry is rejected.
- **Fully endorsed** (`Registry.IsFull`): an endorsement by an officer, witnessed by a player who isn't one, neither of them the owner nor each other. An officer is a rank that manages the rosters, with the permissions as the replay has them at that key entry: a later permission change doesn't change it.
- **Root**: the first key entry, in replay order, whose rank manages the rosters at that point; it needs no endorsement.
- **What a key needs** (`Registry.Plan`, from the ledger and the endorsements held): nothing once fully endorsed or after two key entries; the full key entry as soon as a witness's endorsement makes it so (only that endorsement, which holds the officer's); for a key used to write entries (`Registry.Wrote`) without a key entry, one at once with the endorsements at hand for an officer (the root when there is none), with two endorsers for another player (provisional; `Registry.Endorsers` counts a witnessed officer); else an officer's endorsement, then a witness for it (a player who isn't an officer), any member for a key needed at once when no officer can be asked.
- **Asking and giving** (`Core/Endorsing.lua`): every 20 s, out of combat, once the guild is greeted and sync is quiet (`Live.Greeted`, `Live.Syncing`: a key entry written before the guild's entries arrive could take a root that exists already), the plan is followed: a key entry is written, or one guild member is whispered a key ask (`K`): online in the guild list (`Current.GuildMembers`: `rankIndex` from the game's `guildRankOrder` minus 1, `online` for online, away and busy), their Prorata on this protocol (`Versions.Of`), not asked in the last 5 minutes; the next one 15 s later without an answer. The asked member endorses the key the ask's message carries for its sender, whom the game guarantees, if they are in its guild list; as a witness only when it isn't an officer itself and the officer's rank shows in its own guild list. It signs in the signing queue (`Signing.Run`: tasks in turn with the entries, never in combat), whispers the endorsement back (`N`) to the name the guild list gives (as asks go: replying to the name the message came with didn't arrive on Forever), keeps it for the session to send again, and answers the same player once every 10 s at most. The asker checks the endorsement (`Registry.Checks`, in the queue too) before holding it in the guild's `endorsing` (saved, not shared; `Registry.Hold`: one per endorser and kind), then looks again at once. Held endorsements go once the key is fully endorsed or has its two key entries.
- `/prorata keys` prints the guild's keys, their state and endorsers, this character's own when it isn't registered, the endorsements held for it, and those given this session.

## Live sending and sync

- **Messages** (`Core/Live.lua`): on their own prefix, `ProrataL`, through AceComm, which cuts long ones in parts and goes through ChatThrottleLib; the loot's short messages keep `Prorata` (`Comm`). Every message is `<type>;<protocol>;<version>;<public key>;<fields>`: `Versions.PROTOCOL` (3), the sender's add-on version (`ns.Version`, `Dev` unpackaged) and the account's public key in hex (the key a key ask asks to endorse). The type, protocol and version are read from a message of any protocol, and a hello's ask (its last field); the rest only from this protocol's.
- **Entries** (`E`): once `Signing` signs an entry, `Live.SendEntry` sends the guild's key, its ID and the entry, serialized (LibSerialize), compressed and encoded for the channel (LibDeflate): to `GUILD`, and to the group (`RAID` or `PARTY`) too for a raid's entry (a `session` entry, one with a `session`, an award or a loot entry), which reaches its players outside the guild. Nothing is sent outside a guild. The receiver takes the message's sender, whom the game guarantees, to a GUID through the group, else the guild list (`Current.GuildMembers`), and drops the entry unless it is the entry's `author`; on `GUILD`, unless its guild key is the receiver's. `Ledger.Receive` refuses an entry whose content doesn't hash to the ID it came with, adds it once (the guild copy and the group copy are one entry), records the author's name, and refreshes the windows once after a burst. An entry on top of every entry held goes last without a replay; another rebuilds. It counts at once; its signature is checked afterwards, as for a synced one. A protocol other than this one's: no entry is read.
- **Sync** (`S`, `B`, `G`; `Core/Sync.lua` for what to send): 5 s after login, a player sends the guild their heads (`Ledger.Heads`) and a Bloom filter of the IDs they hold (`Sync.Filter`: 10 bits an entry, 7 positions by double hashing over the ID's first two 32-bit words, about 1% of the IDs not held passing for held; sent packed, a byte a character). Every member online answers with what the filter surely lacks, their heads aside (`Sync.Lacks`), in replay order, in batches of 10 (`B`) after 1 to 4 s; an entry seen in someone's batch in the last 15 s isn't sent again, so one batch serves several players. Not the ancestors of their heads: an entry received live may have come without its parents. A member who doesn't hold all the heads they got sends theirs too (at most every 30 s). The login's heads go once per guild a session: on joining a guild, or when the game knows it at last (`PLAYER_GUILD_UPDATE`, `GUILD_ROSTER_UPDATE`), and while the game doesn't know the guild's ID yet, tried again every 10 s, 12 times, after login or joining (on Forever, a new member sometimes isn't in their guild for the game until they log out of Battle.net). On Forever, a character that joins a guild gets no guild add-on messages, either way, until it logs out and back in (guild chat works): a character out of a guild at login that joins one (Forever doesn't send the joining player the game's "You have joined the guild."; one in its guild at login that leaves and comes back keeps the channel) is told to relog, in chat and in a notice at the top of the main window (`Main.SetNotice`), and until then syncs through the group: its heads go to the group (when the guild is greeted, and on joining a group), its GETs too, and the guild's members in the group answer there (answers go back on the channel the heads or GET came on; heads, batches and GETs are taken on `RAID` and `PARTY` too, for the guild played only). A sender found neither in the group nor in the guild list (a member who just joined, before the others' guild list shows them) still has their heads, batches and GETs answered on `GUILD`, which only the guild hears; their hellos and live entries, which need their character, are ignored. `/prorata sync` prints what sync knows: the guild as the game shows it, when the heads went, the messages received and sent by type, the last whisper's result, whether the game took the last guild message (AceComm's callback), and the senders ignored. The filter's mistakes, and the gap a lost live message leaves, show as parents named and not held (`Ledger.Missing`): asked for by ID (`G`, 40 IDs a message) 2 s after the inbox empties, again every 15 s, 3 times each until the next login; whoever holds them answers as for heads. Everything goes on `GUILD`, for the guild played only (whispers to "First Surname" aren't checked on Forever yet). During a boss fight (`C_InstanceEncounter.IsEncounterInProgress`) heads, batches and GETs wait; live entries still go. Batches carry the names and classes of the characters their entries name, recorded when unknown. Data is trusted by default: received entries, live or by sync, go through an inbox, hashed a few milliseconds a frame in a coroutine (`Ledger.Check`), inserted (`Ledger.Insert`: one on top of every entry held is applied at once), and the state replayed once when the inbox is empty (`Ledger.Settle`). They count at once. An entry not signed yet is never sent (`Ledger.Shareable`: batches and GET answers skip it; it goes out live once signed) and never taken in. The checking queue (`Core/Checking.lua`) then checks each signature with the key the entry carries (`Ledger.Confirm`, `Canonical.Verify`, about 250 ms in game): good, its ID goes into the guild's `checked`; bad, the entry was forged or altered: `Ledger.Reject` removes it, records its ID in `rejected` (never inserted again, never asked for as a missing parent, put in the Bloom filter so nobody sends it), replays the state, and chat says whose entry it was. The entries naming it stay. This account's own entries are marked checked when signed. Same frame budget as signing (8 ms), not in combat, and only once `Signing` has nothing left (`Signing.Busy`). At login, every signed entry not checked yet is queued (`Checking.Start`, replay order). The History footer counts what is left to check (`Checking.Pending`). The History footer says "Syncing" while waiting for answers (8 s after sending heads, 3 s more after each batch received), while entries come in and GETs or answers wait, and how many entries are missing after (`Live.SyncStatus`); the windows refresh when the wait starts and ends.
- **Hellos** (`H`, a last field `1` to ask for the others'): to the guild 5 s after login, and to the group when it has a player this session hasn't asked yet (`GROUP_ROSTER_UPDATE`). A hello that asks is answered on its channel after 1 to 4 s, once for all those asking meanwhile.
- **Keys** (`K`, `N`): whispered (`Live.Whisper`) between guild members: a key ask carries the guild's key and, to a witness, the officer's endorsement; an endorsement, the guild's key, the asker's GUID and key, and the endorsement (Keys above). Taken from a whisper only, from a sender found in the group or the guild list.
- **Versions** (`Core/Versions.lua`): `Versions.Parse` reads the packager's versions (`1.2.3`, `v1.2.3`, `1.2.3-beta.1`, a build after a tag `1.2.3-beta.1-26-g8372d25`); `Versions.Compare` orders them as semantic versioning, a build after its tag by its commits; `Dev` compares with none. Every message's version is noted by GUID (`Versions.Seen`). The first newer one than the player's prints once that an update is out; a higher protocol, that this one can't read the others'. The Raid tab's *Version* column (`Live.VersionText`): the player's version, "(outdated)" in red behind the newest seen (the player's own included) or on an older protocol, "Not installed" 10 s after asking without an answer, empty until then.

## Libraries

From `.pkgmeta`, in the order `Libs.xml` loads them: LibStub, CallbackHandler-1.0, AceLocale-3.0, AceDB-3.0, AceComm-3.0 (with ChatThrottleLib), LibSerialize, LibDeflate, LibDataBroker-1.1, LibDBIcon-1.0.
