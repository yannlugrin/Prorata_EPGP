-- luacheck: ignore 211
---@diagnostic disable: undefined-global
-- Offline suite: characters, rosters, the ledger, sessions and standings on a fresh guild table.
-- Run from the add-on root: lua Tests/Model-Test.lua [root]

local root = (arg and arg[1]) or "."

local ns = {}
for _, file in ipairs({
    "Core/Store.lua", "Core/Ids.lua", "Core/Characters.lua", "Core/Ledger.lua", "Core/Rosters.lua", "Core/Sessions.lua",
    "Core/Standings.lua",
}) do
    assert(loadfile(root .. "/" .. file))("Prorata", ns)
end

local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then
        failures = failures + 1
        print("FAIL " .. label)
    end
end

local function near(a, b)
    return math.abs(a - b) < 1e-9
end

local OFFICER, OTHER = "Player-1-0000000A", "Player-1-0000000B"
local P1, P2, P3, P4 = "Player-1-00000001", "Player-1-00000002", "Player-1-00000003", "Player-1-00000004"
local T0 = 1800000000

local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

---A guild with one roster, "Main", its settings set as given.
local function fresh(settings)
    local guild = ns.Store.NewGuild()
    local roster = ns.Rosters.Create(guild, "Main", T0, OFFICER)
    for key, value in pairs(settings or {}) do assert(ns.Rosters.SetSetting(guild, roster, key, value)) end
    return guild, roster
end

---The standing of a player in a list, by GUID.
local function find(list, guid)
    for _, s in ipairs(list) do
        if s.guid == guid then return s end
    end
end

-- IDs --------------------------------------------------------------------------------------------

do
    local a, b = ns.Ids.New(OFFICER, T0), ns.Ids.New(OFFICER, T0)
    check(a ~= b, "two IDs in the same second differ")
    check(a:find("^1%-0000000A%-") ~= nil, "an ID starts with the author's GUID, without Player-")
    check(ns.Ids.New(OFFICER, T0) ~= ns.Ids.New(OTHER, T0), "two authors' IDs differ")
end

-- Characters -------------------------------------------------------------------------------------

do
    local guild = ns.Store.NewGuild()
    ns.Characters.Record(guild, P1, "Lyra Moonfield", "MAGE")
    check(ns.Characters.Name(guild, P1) == "Lyra Moonfield", "a character's name")
    ns.Characters.Record(guild, P1, "Lyra Starfield")
    check(ns.Characters.Name(guild, P1) == "Lyra Starfield" and guild.characters[P1].class == "MAGE",
        "a renamed character keeps its GUID and class")
    check(ns.Characters.Name(guild, P2) == P2, "an unknown character's name is its GUID")
end

-- Rosters ----------------------------------------------------------------------------------------

do
    local guild = ns.Store.NewGuild()
    local main = ns.Rosters.Create(guild, "  Main   raid ", T0, OFFICER)
    check(main ~= nil and guild.rosters[main].name == "Main raid", "a roster's name is trimmed")
    check(guild.rosters[main].settings.baseGP == ns.Rosters.DEFAULT_SETTINGS.baseGP, "a new roster has the default settings")
    check(select(2, ns.Rosters.Create(guild, "main RAID", T0, OFFICER)) == "taken", "a name taken in any case is refused")
    check(select(2, ns.Rosters.Create(guild, "   ", T0, OFFICER)) == "name", "an empty name is refused")
    check(select(2, ns.Rosters.Create(guild, string.rep("x", 41), T0, OFFICER)) == "name", "a 41-character name is refused")
    local alt = ns.Rosters.Create(guild, "Alt raid", T0, OFFICER)
    check(select(2, ns.Rosters.Rename(guild, alt, "MAIN RAID")) == "taken", "renaming to another roster's name is refused")
    check(ns.Rosters.Rename(guild, alt, "Alts"), "renaming")
    check(ns.Rosters.List(guild)[1] == alt and ns.Rosters.List(guild)[2] == main, "rosters listed by name")
    ns.Rosters.SetArchived(guild, alt, true)
    check(#ns.Rosters.List(guild) == 1 and #ns.Rosters.List(guild, true) == 2, "an archived roster is listed only when asked")

    check(select(2, ns.Rosters.SetSetting(guild, main, "baseGP", 0)) == "value", "base GP below 1 is refused")
    check(select(2, ns.Rosters.SetSetting(guild, main, "decayPercent", 101)) == "value", "a decay above 100% is refused")
    check(select(2, ns.Rosters.SetSetting(guild, main, "nope", 1)) == "setting", "an unknown setting is refused")
    check(ns.Rosters.SetSetting(guild, main, "minEP", 50) and guild.rosters[main].settings.minEP == 50, "a setting changed")
end

-- Deleting a roster ------------------------------------------------------------------------------

do
    local guild, main = fresh()
    local alt = ns.Rosters.Create(guild, "Alts", T0, OFFICER)
    ns.Rosters.AddMember(guild, main, P1, T0, OFFICER)
    ns.Rosters.AddMember(guild, alt, P1, T0, OFFICER)
    local session = ns.Sessions.Start(guild, main, { P1, P2 }, T0 + 1, OFFICER)
    ns.Ledger.ChargeGP(guild, main, P1, 50, "loot", T0 + 2, OFFICER)
    ns.Ledger.AwardEP(guild, alt, { P1 }, 30, "correction", T0 + 2, OFFICER)
    local members, entries, sessions = ns.Rosters.Contents(guild, main)
    check(members == 1 and entries == 2 and sessions == 1, "what deleting a roster would remove")

    check(select(2, ns.Rosters.Delete(guild, main, T0 + 3, OFFICER)) == "active", "an active roster can't be deleted")
    check(select(2, ns.Rosters.SetArchived(guild, main, true)) == "session", "a roster with an open session can't be archived")
    ns.Sessions.End(guild, session, T0 + 3)
    check(ns.Rosters.SetArchived(guild, main, true), "archiving once its sessions are ended")
    check(ns.Rosters.Delete(guild, main, T0 + 3, OFFICER), "deleting an archived roster")
    check(guild.rosters[main] == nil and count(guild.sessions) == 0, "the roster and its sessions are gone")
    check(count(guild.entries) == 1 and near(ns.Standings.Balances(guild, alt)[P1].ep, 30), "the other rosters' entries stay")
    check(guild.deletedRosters[main].at == T0 + 3 and guild.deletedRosters[main].by == OFFICER, "the deletion is recorded")
    check(ns.Rosters.Create(guild, "Main", T0 + 4, OFFICER) ~= nil, "a deleted roster's name is free again")
    check(select(2, ns.Rosters.Delete(guild, main, T0 + 5, OFFICER)) == "roster", "deleting it twice is refused")

    local old = { characters = {}, rosters = {}, entries = {}, sessions = {} }
    local id = ns.Rosters.Create(old, "Old", T0, OFFICER)
    ns.Rosters.SetArchived(old, id, true)
    check(ns.Rosters.Delete(old, id, T0 + 1, OFFICER) and old.deletedRosters[id] ~= nil,
        "deleting from a guild saved before deletions existed")
end

-- An archived roster is frozen ------------------------------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100 })
    ns.Rosters.AddMember(guild, main, P1, T0, OFFICER)
    local charge = ns.Ledger.ChargeGP(guild, main, P1, 40, "loot", T0 + 1, OFFICER)
    local alt = ns.Rosters.Create(guild, "Alts", T0, OFFICER)
    ns.Ledger.AwardEP(guild, alt, { P1 }, 10, "correction", T0 + 1, OFFICER)
    ns.Rosters.SetArchived(guild, main, true)
    local before = count(guild.entries)
    check(select(2, ns.Ledger.AwardEP(guild, main, { P1 }, 10, "correction", T0 + 2, OFFICER)) == "archived", "no EP in an archived roster")
    check(select(2, ns.Ledger.ChargeGP(guild, main, P1, 10, "loot", T0 + 2, OFFICER)) == "archived", "no GP in an archived roster")
    check(select(2, ns.Ledger.Decay(guild, main, 10, T0 + 2, OFFICER)) == "archived", "no decay in an archived roster")
    check(select(2, ns.Ledger.Revert(guild, charge, T0 + 2, OFFICER)) == "archived", "no undo in an archived roster")
    check(select(2, ns.Rosters.Rename(guild, main, "Old")) == "archived", "an archived roster can't be renamed")
    check(select(2, ns.Rosters.SetSetting(guild, main, "baseGP", 50)) == "archived", "an archived roster's settings can't change")
    check(select(2, ns.Rosters.AddMember(guild, main, P2, T0 + 2, OFFICER)) == "archived", "no member added to an archived roster")
    check(select(2, ns.Rosters.RemoveMember(guild, main, P1, T0 + 2, OFFICER)) == "archived", "no member removed from an archived roster")
    check(count(guild.entries) == before, "an archived roster's ledger is unchanged")
    local rows = ns.Standings.ForPlayer(guild, P1)
    check(#rows == 1 and rows[1].roster == alt, "a player's card leaves out the archived rosters")
    check(ns.Rosters.SetArchived(guild, main, false) and ns.Ledger.Revert(guild, charge, T0 + 3, OFFICER) ~= nil,
        "brought back, the roster changes again")
end

-- Members and starting EP ------------------------------------------------------------------------

do
    local guild, main = fresh({ startingEP = 30 })
    check(ns.Rosters.AddMember(guild, main, P1, T0, OFFICER), "adding a member")
    check(select(2, ns.Rosters.AddMember(guild, main, P1, T0, OFFICER)) == "member", "adding a member twice is refused")
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 30), "a new member gets the starting EP")
    ns.Rosters.RemoveMember(guild, main, P1, T0 + 1, OFFICER)
    check(not ns.Rosters.IsMember(guild, main, P1), "a removed member is no longer a member")
    check(guild.rosters[main].members[P1].active == false, "a removal is kept, for sharing it")
    ns.Rosters.AddMember(guild, main, P1, T0 + 2, OFFICER)
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 30), "the starting EP is given once")
    local starting = ns.Ledger.LastByAuthor(guild, main, OFFICER)
    ns.Ledger.Revert(guild, starting, T0 + 3, OFFICER)
    ns.Rosters.RemoveMember(guild, main, P1, T0 + 4, OFFICER)
    ns.Rosters.AddMember(guild, main, P1, T0 + 5, OFFICER)
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 30), "a reverted starting EP is given again")
end

-- Ledger and standings ---------------------------------------------------------------------------

do
    local guild, main = fresh({ baseGP = 100, minEP = 100 })
    for _, guid in ipairs({ P1, P2, P3 }) do ns.Rosters.AddMember(guild, main, guid, T0, OFFICER) end
    ns.Characters.Record(guild, P1, "Ann First")
    ns.Characters.Record(guild, P2, "Bob Second")
    ns.Characters.Record(guild, P3, "Cid Third")
    ns.Ledger.AwardEP(guild, main, { P1, P2, P3 }, 500, "correction", T0 + 1, OFFICER)
    ns.Ledger.ChargeGP(guild, main, P1, 150, "loot", T0 + 2, OFFICER, { item = "[Sword]", roll = 42 })
    ns.Ledger.AwardEP(guild, main, { P3 }, -450, "correction", T0 + 3, OFFICER)

    local list = ns.Standings.List(guild, main)
    check(#list == 3, "standings list every member")
    check(list[1].guid == P2 and near(list[1].priority, 5), "highest priority first: 500 / (100 + 0)")
    check(list[2].guid == P1 and near(list[2].priority, 2), "priority with GP: 500 / (100 + 150)")
    check(near(find(list, P3).ep, 50) and find(list, P3).belowMinEP, "EP taken away, below the minimum EP")
    check(not find(list, P1).belowMinEP, "above the minimum EP")
    local loot = guild.entries[ns.Ledger.LastByAuthor(guild, main, OFFICER)]
    check(loot.reason == "correction", "the last entry by author")

    check(select(2, ns.Ledger.AwardEP(guild, main, {}, 10, "correction", T0, OFFICER)) == "players", "EP to no one is refused")
    check(select(2, ns.Ledger.AwardEP(guild, main, { P1 }, 0 / 0, "correction", T0, OFFICER)) == "amount", "NaN EP is refused")
    check(select(2, ns.Ledger.ChargeGP(guild, main, P1, 0, "loot", T0, OFFICER)) == "amount", "0 GP is refused")
    check(select(2, ns.Ledger.ChargeGP(guild, "nope", P1, 10, "loot", T0, OFFICER)) == "roster", "an unknown roster is refused")

    -- GP below 0 counts as 0 in the priority.
    ns.Ledger.ChargeGP(guild, main, P2, -50, "correction", T0 + 4, OFFICER)
    check(near(find(ns.Standings.List(guild, main), P2).priority, 5), "negative GP counts as 0 in the priority")
end

-- Decay ------------------------------------------------------------------------------------------

do
    local guild, main = fresh({ baseGP = 100 })
    ns.Ledger.AwardEP(guild, main, { P1, P2 }, 1000, "correction", T0 + 1, OFFICER)
    ns.Ledger.ChargeGP(guild, main, P1, 200, "loot", T0 + 2, OFFICER)
    local decay = ns.Ledger.Decay(guild, main, 10, T0 + 3, OFFICER)
    local b = ns.Standings.Balances(guild, main)
    check(near(b[P1].ep, 900) and near(b[P1].gp, 180), "a decay reduces EP and GP")
    check(near(ns.Standings.Priority(b[P1].ep, b[P1].gp, 100), 900 / 280), "the base GP doesn't decay")
    check(ns.Ledger.LastDecay(guild, main) == T0 + 3, "the last decay's time")

    -- An entry written before the decay but received after it takes its place by time.
    ns.Ledger.AwardEP(guild, main, { P2 }, 100, "correction", T0 + 2, OTHER)
    check(near(ns.Standings.Balances(guild, main)[P2].ep, 990), "entries replayed by time, not by arrival")

    ns.Ledger.Decay(guild, main, 50, T0 + 4, OFFICER, { P2 })
    b = ns.Standings.Balances(guild, main)
    check(near(b[P2].ep, 495) and near(b[P1].ep, 900), "a decay of one player leaves the others")
    check(ns.Ledger.LastDecay(guild, main) == T0 + 3, "a decay of one player isn't the roster's last decay")

    ns.Ledger.Revert(guild, decay, T0 + 5, OFFICER)
    b = ns.Standings.Balances(guild, main)
    check(near(b[P1].ep, 1000) and near(b[P1].gp, 200), "a reverted decay is undone")
    check(ns.Ledger.LastDecay(guild, main) == nil, "a reverted decay isn't the last decay")

    check(select(2, ns.Ledger.Decay(guild, main, 0, T0, OFFICER)) == "percent", "a 0% decay is refused")
    check(select(2, ns.Ledger.Decay(guild, main, 101, T0, OFFICER)) == "percent", "a decay above 100% is refused")
end

-- Revert -----------------------------------------------------------------------------------------

do
    local guild, main = fresh()
    local charge = ns.Ledger.ChargeGP(guild, main, P1, 120, "loot", T0 + 1, OFFICER)
    local revert = ns.Ledger.Revert(guild, charge, T0 + 2, OFFICER)
    check(near(ns.Standings.Balances(guild, main)[P1] and ns.Standings.Balances(guild, main)[P1].gp or 0, 0),
        "a reverted GP charge is undone")
    check(select(2, ns.Ledger.Revert(guild, charge, T0 + 3, OFFICER)) == "reverted", "reverting twice is refused")
    check(select(2, ns.Ledger.Revert(guild, revert, T0 + 3, OFFICER)) == "revert", "reverting a revert is refused")
    check(select(2, ns.Ledger.Revert(guild, "nope", T0 + 3, OFFICER)) == "missing", "reverting an unknown entry is refused")
    check(ns.Ledger.LastByAuthor(guild, main, OFFICER) == nil, "nothing left to undo")
    check(count(guild.entries) == 2, "a revert adds an entry, and removes none")
end

-- Sessions ---------------------------------------------------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 20 })
    ns.Rosters.AddMember(guild, main, P1, T0, OFFICER)
    ns.Rosters.AddMember(guild, main, P2, T0, OFFICER)
    local session = ns.Sessions.Start(guild, main, { P1, P3 }, T0 + 1, OFFICER)
    local b = ns.Standings.Balances(guild, main)
    check(near(b[P1].ep, 120) and near(b[P3].ep, 120), "players at the start get the session EP and the bonus")
    check(b[P2] == nil, "a member not in the raid gets nothing")

    check(ns.Sessions.Join(guild, session, P4, T0 + 2, OFFICER), "a player joining later")
    check(near(ns.Standings.Balances(guild, main)[P4].ep, 100), "a player joining later gets the session EP, no bonus")
    check(select(2, ns.Sessions.Join(guild, session, P4, T0 + 3, OFFICER)) == "attendee", "joining twice gives nothing more")

    local list = ns.Standings.List(guild, main)
    check(find(list, P3) and find(list, P3).attending and not find(list, P3).member,
        "a guest in an open session is shown with the roster")
    check(find(list, P2) ~= nil, "a member with no entries is shown")

    local second = ns.Sessions.Start(guild, main, { P2 }, T0 + 4, OTHER)
    check(#ns.Sessions.Open(guild, main) == 2 and ns.Sessions.Open(guild)[1] == session, "two open sessions, oldest first")

    check(ns.Sessions.End(guild, session, T0 + 5), "ending a session")
    check(select(2, ns.Sessions.End(guild, session, T0 + 6)) == "ended", "ending it twice is refused")
    check(select(2, ns.Sessions.Join(guild, session, P2, T0 + 6, OFFICER)) == "ended", "joining an ended session is refused")
    list = ns.Standings.List(guild, main)
    check(find(list, P3) == nil, "a guest is hidden once the session ends")
    check(find(ns.Standings.List(guild, main, true), P3) ~= nil, "a guest is shown when asked for everyone")
    ns.Sessions.End(guild, second, T0 + 6)

    ns.Rosters.SetArchived(guild, main, true)
    check(select(2, ns.Sessions.Start(guild, main, { P1 }, T0 + 7, OFFICER)) == "archived", "no session on an archived roster")
end

do
    local guild, main = fresh({ sessionEP = 0, startBonusEP = 0 })
    ns.Sessions.Start(guild, main, { P1 }, T0 + 1, OFFICER)
    check(count(guild.entries) == 0, "a session with no EP writes no entry")
end

-- A player across rosters ------------------------------------------------------------------------

do
    local guild, main = fresh()
    local alt = ns.Rosters.Create(guild, "Alts", T0, OFFICER)
    ns.Rosters.AddMember(guild, main, P1, T0, OFFICER)
    ns.Ledger.AwardEP(guild, alt, { P1 }, 70, "correction", T0 + 1, OFFICER)
    local rows = ns.Standings.ForPlayer(guild, P1)
    check(#rows == 2 and rows[1].roster == alt and near(rows[1].ep, 70) and not rows[1].member,
        "a player's balance in a roster they aren't a member of")
    check(rows[2].roster == main and rows[2].member, "and in their own roster")
    check(near(ns.Standings.Balances(guild, main)[P1] and ns.Standings.Balances(guild, main)[P1].ep or 0, 0),
        "each roster has its own ledger")
end

print(("%d checks, %d failed"):format(checks, failures))
if failures > 0 then os.exit(1) end
print("ALL MODEL CHECKS PASSED")
