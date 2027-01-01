-- luacheck: ignore 211
---@diagnostic disable: undefined-global
-- Offline suite: characters, rosters, the ledger, sessions, standings, GP prices and loot ranking on a fresh guild table.
-- Run from the add-on root: lua Tests/Model-Test.lua [root]

local root = (arg and arg[1]) or "."
dofile(root .. "/Tests/Support/Bit.lua")

local ns = {}
for _, file in ipairs({
    "Crypto/Slicing.lua", "Crypto/SHA512.lua", "Crypto/Ed25519.lua", "Core/Canonical.lua", "Core/Keys.lua", "Core/Store.lua", "Core/Ids.lua", "Core/Versions.lua", "Core/Sync.lua", "Core/Characters.lua", "Core/Ledger.lua", "Core/State.lua", "Core/Sandbox.lua", "Core/Rosters.lua",
    "Core/Sessions.lua", "Core/Standings.lua", "Core/Prices.lua", "Core/Rulesets.lua", "Core/Loot.lua",
    "Core/Permissions.lua", "Core/Registry.lua", "Core/Export.lua", "Core/Import.lua",
}) do
    assert(loadfile(root .. "/" .. file))("Prorata", ns)
end

-- Sessions need two witnesses (Sessions.Witnessed): the suite takes them as given, but for the block that tests them.
local realWitnessed = ns.Sessions.Witnessed
ns.Sessions.Witnessed = function() return true end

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
local P5, P6 = "Player-1-00000005", "Player-1-00000006"
local T0 = 1800000000

local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

---The players given, online and in the leader's zone.
local function here(...)
    local group = {}
    for _, guid in ipairs({ ... }) do group[#group + 1] = { guid = guid, online = true, inZone = true } end
    return group
end

---An entry another player wrote apart, as sync will bring it: it names none of ours as a parent.
local function receive(guild, entry)
    return (ns.Ledger.Receive(guild, entry))
end

---The number of entries that aren't roster changes.
local function ledgerCount(guild)
    local n = 0
    for _, entry in pairs(guild.entries) do
        if entry.kind ~= "roster" then n = n + 1 end
    end
    return n
end

---A guild with one roster, "Main", its settings set as given.
local function fresh(settings)
    local guild = ns.Store.NewGuild()
    local roster = ns.Rosters.Create(guild, "Main", T0, OFFICER)
    for key, value in pairs(settings or {}) do assert(ns.Rosters.SetSetting(guild, roster, key, value, T0, OFFICER)) end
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
    local ids, inOrder = {}, true
    for i = 1, 40 do ids[i] = ns.Ids.New(OFFICER, T0) end
    for i = 2, 40 do inOrder = inOrder and ids[i - 1] < ids[i] end
    check(inOrder, "an author's IDs of the same second sort in the order they were made")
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
    check(select(2, ns.Rosters.Rename(guild, alt, "MAIN RAID", T0, OFFICER)) == "taken", "renaming to another roster's name is refused")
    check(ns.Rosters.Rename(guild, alt, "Alts", T0, OFFICER), "renaming")
    check(ns.Rosters.List(guild)[1] == alt and ns.Rosters.List(guild)[2] == main, "rosters listed by name")
    ns.Rosters.SetArchived(guild, alt, true, T0, OFFICER)
    check(#ns.Rosters.List(guild) == 1 and #ns.Rosters.List(guild, true) == 2, "an archived roster is listed only when asked")

    check(select(2, ns.Rosters.SetSetting(guild, main, "baseGP", 0, T0, OFFICER)) == "value", "base GP below 1 is refused")
    check(select(2, ns.Rosters.SetSetting(guild, main, "decayPercent", 101, T0, OFFICER)) == "value", "a decay above 100% is refused")
    check(select(2, ns.Rosters.SetSetting(guild, main, "nope", 1, T0, OFFICER)) == "setting", "an unknown setting is refused")
    check(ns.Rosters.SetSetting(guild, main, "minEP", 50, T0, OFFICER) and guild.rosters[main].settings.minEP == 50, "a setting changed")
end

-- Deleting a roster ------------------------------------------------------------------------------

do
    local guild, main = fresh()
    local alt = ns.Rosters.Create(guild, "Alts", T0, OFFICER)
    ns.Rosters.AddMember(guild, main, P1, T0, OFFICER)
    ns.Rosters.AddMember(guild, alt, P1, T0, OFFICER)
    local session = ns.Sessions.Start(guild, main, here(P1, P2), T0 + 1, OFFICER, 0, true)
    ns.Ledger.ChargeGP(guild, main, P1, 50, "loot", T0 + 2, OFFICER)
    ns.Ledger.AwardEP(guild, alt, { P1 }, 30, "correction", T0 + 2, OFFICER)
    local members, entries, sessions = ns.Rosters.Contents(guild, main)
    -- Its creation, the member added, the session's start, its two players' parts and the GP charge.
    check(members == 1 and entries == 6 and sessions == 1, "what deleting a roster would remove")

    check(select(2, ns.Rosters.Delete(guild, main, T0 + 3, OFFICER)) == "active", "an active roster can't be deleted")
    check(select(2, ns.Rosters.SetArchived(guild, main, true, T0, OFFICER)) == "session", "a roster with an open session can't be archived")
    ns.Sessions.End(guild, session, T0 + 3, OFFICER)
    check(ns.Rosters.SetArchived(guild, main, true, T0, OFFICER), "archiving once its sessions are ended")
    check(ns.Rosters.Delete(guild, main, T0 + 3, OFFICER), "deleting an archived roster")
    check(guild.rosters[main] == nil and count(guild.sessions) == 0, "the roster and its sessions are gone")
    local left = 0
    for _, entry in pairs(guild.entries) do
        if entry.roster == main then left = left + 1 end
    end
    -- Only the deletion, in the guild's chain: the roster's chain is gone.
    check(left == 1 and near(ns.Standings.Balances(guild, alt)[P1].ep, 30), "its chain is removed, the other rosters' stays")
    check(guild.deletedRosters[main].at == T0 + 3 and guild.deletedRosters[main].by == OFFICER, "the deletion is recorded")
    check(ns.Rosters.Create(guild, "Main", T0 + 4, OFFICER) ~= nil, "a deleted roster's name is free again")
    check(select(2, ns.Rosters.Delete(guild, main, T0 + 5, OFFICER)) == "roster", "deleting it twice is refused")
    ns.State.Rebuild(guild)
    check(guild.rosters[main] == nil and guild.deletedRosters[main] ~= nil, "rebuilt, the roster stays deleted")
end

-- A deleted roster's chain, on other clients ----------------------------------------------------

do
    local guild, main = fresh()
    local alt = ns.Rosters.Create(guild, "Alts", T0, OFFICER)
    ns.Rosters.AddMember(guild, alt, P1, T0 + 1, OFFICER)
    ns.Ledger.AwardEP(guild, alt, { P1 }, 30, "correction", T0 + 2, OFFICER)
    ns.Ledger.AwardEP(guild, main, { P1 }, 10, "correction", T0 + 2, OFFICER)
    local before = {}
    for _, id in ipairs(ns.Ledger.Order(guild)) do before[#before + 1] = guild.entries[id] end
    ns.Rosters.SetArchived(guild, alt, true, T0 + 3, OFFICER)
    ns.Rosters.Delete(guild, alt, T0 + 4, OFFICER)
    ns.Ledger.AwardEP(guild, main, { P1 }, 5, "correction", T0 + 5, OFFICER)
    local after = {}
    for _, id in ipairs(ns.Ledger.Order(guild)) do after[#after + 1] = guild.entries[id] end

    -- B held the roster's entries before the deletion came; C gets the deletion first, then the old entries.
    local b, c = ns.Store.NewGuild(), ns.Store.NewGuild()
    for _, entry in ipairs(before) do receive(b, entry) end
    for i = #after, 1, -1 do receive(b, after[i]) end
    for i = #after, 1, -1 do receive(c, after[i]) end
    local refused = 0
    for _, entry in ipairs(before) do
        if entry.roster == alt and select(2, ns.Ledger.Receive(c, entry)) == false then refused = refused + 1 end
    end
    local function same(x, y)
        local ox, oy = ns.Ledger.Order(x), ns.Ledger.Order(y)
        if #ox ~= #oy then return false end
        for i, id in ipairs(ox) do
            if oy[i] ~= id then return false end
        end
        return true
    end
    check(same(guild, b) and same(guild, c), "every client ends with the same entries, in the same order")
    local altLeft = 0
    for _, client in ipairs({ guild, b, c }) do
        for _, entry in pairs(client.entries) do
            if entry.roster == alt and entry.change ~= "delete" then altLeft = altLeft + 1 end
        end
    end
    check(altLeft == 0 and refused == 3, "the deleted roster's entries are gone everywhere, and refused when sent again")
    check(b.deletedRosters[alt] and c.deletedRosters[alt] and b.rosters[alt] == nil and c.rosters[alt] == nil,
        "the roster is deleted everywhere")
    check(near(ns.Standings.Balances(b, main)[P1].ep, 15) and near(ns.Standings.Balances(c, main)[P1].ep, 15),
        "the other roster is untouched")
    check(#ns.Ledger.Missing(b) == 0 and #ns.Ledger.Missing(c) == 0, "and nothing is missing")
end

-- Every kind of entry in its chain, and what a deletion leaves ------------------------------------

do
    local guild, main = fresh()
    local alt = ns.Rosters.Create(guild, "Alts", T0, OFFICER)
    ns.Rosters.AddMember(guild, alt, P1, T0 + 1, OFFICER)
    ns.Rosters.SetSetting(guild, alt, "sessionEP", 500, T0 + 1, OFFICER)
    ns.Rosters.SetStandby(guild, alt, P1, true, T0 + 1, OFFICER, T0)
    local ep = ns.Ledger.AwardEP(guild, alt, { P1 }, 30, "correction", T0 + 2, OFFICER)
    ns.Ledger.ChargeGP(guild, alt, P1, 10, "correction", T0 + 2, OFFICER)
    local award = ns.Ledger.Award(guild, alt, P1, "[Sword]", "need", 40, T0 + 3, OFFICER, { temporary = true })
    ns.Ledger.Decay(guild, alt, 10, T0 + 4, OFFICER)
    ns.Ledger.Amend(guild, award, { amount = 50 }, T0 + 5, OFFICER)
    ns.Ledger.Revert(guild, ep, T0 + 5, OFFICER)
    local ruleset = ns.Rulesets.Create(guild, "Rules", "Default", T0 + 6, OFFICER)
    ns.Rulesets.SetItemPrice(guild, ruleset, 1234, 80, T0 + 6, OFFICER)
    ns.Permissions.Set(guild, "epgp", 4, T0 + 6, OFFICER, 0)
    ns.Ledger.AwardEP(guild, main, { P1 }, 10, "correction", T0 + 6, OFFICER)
    local wrong = {}
    for _, entry in pairs(guild.entries) do
        local scope = ns.Ledger.Scope(entry)
        local expected = (entry.kind == "ruleset" or entry.kind == "permission") and ns.Ledger.GUILD
            or entry.roster
        if scope ~= expected or (entry.roster ~= nil and scope ~= entry.roster) then wrong[#wrong + 1] = entry.kind end
    end
    check(ruleset ~= nil and #wrong == 0, "each entry is in its roster's chain, a ruleset's or a permission's in the guild's")
    local altCount = 0
    for _, entry in pairs(guild.entries) do
        if entry.roster == alt then altCount = altCount + 1 end
    end
    check(altCount == 10, "the roster's chain holds its 10 entries")
    guild.rejected = { bad = { author = OFFICER, time = T0, kind = "ep", roster = alt },
        kept = { author = OFFICER, time = T0, kind = "ep", roster = main } }
    ns.Rosters.SetArchived(guild, alt, true, T0 + 7, OFFICER)
    ns.Rosters.Delete(guild, alt, T0 + 8, OFFICER)
    local left, kinds = 0, {}
    for _, entry in pairs(guild.entries) do
        if entry.roster == alt then left = left + 1 end
        kinds[entry.kind] = (kinds[entry.kind] or 0) + 1
    end
    check(left == 1 and kinds.ruleset == 2 and kinds.permission == 1 and kinds.ep == 1,
        "deleting it leaves only the deletion; the guild's chain and the other roster stay")
    check(guild.rejected.bad == nil and guild.rejected.kept ~= nil,
        "a rejected entry's record goes with its roster")
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 10), "the other roster's standings are untouched")
end

-- Sync sends the guild's chain, then the asker's rosters ------------------------------------------

do
    local guild, main = fresh()
    local other = ns.Rosters.Create(guild, "Other", T0, OFFICER)
    ns.Rosters.AddMember(guild, main, P1, T0 + 1, OFFICER)
    ns.Rosters.AddMember(guild, other, P2, T0 + 1, OFFICER)
    ns.Permissions.Set(guild, "epgp", 4, T0 + 2, OFFICER, 0)
    ---Whether each chain comes whole, after the one before it.
    local function inTurn(askers, chains)
        local rank = {}
        for i, scope in ipairs(chains) do rank[scope] = i end
        local at = 1
        for _, id in ipairs(ns.Sync.SendOrder(guild, askers)) do
            local r = rank[ns.Ledger.Scope(guild.entries[id])]
            if r < at then return false end
            at = r
        end
        return at == #chains
    end
    check(inTurn({ [P1] = true }, { ns.Ledger.GUILD, main, other }) and inTurn({ [P2] = true }, { ns.Ledger.GUILD, other, main }),
        "sync sends the guild's chain first, then the asker's rosters, then the others")
    check(#ns.Sync.SendOrder(guild) == #ns.Ledger.Order(guild), "and every entry, asked by anyone")
end

-- Sandboxes --------------------------------------------------------------------------------------

do
    local Sandbox, Ledger = ns.Sandbox, ns.Ledger
    local savedCurrent, clock = ns.Current, T0 + 100
    ns.Current = { Now = function() return clock end }
    local guild, main = fresh()
    ns.Rosters.AddMember(guild, main, P1, T0 + 1, OFFICER)
    ns.Ledger.AwardEP(guild, main, { P1 }, 10, "correction", T0 + 2, OFFICER)
    local real = count(guild.entries)
    local id, view = Sandbox.Start(guild, T0 + 3, OFFICER)
    local ep = Ledger.AwardEP(view, main, { P1 }, 100, "correction", T0 + 4, OFFICER)
    ns.Rosters.AddMember(view, main, P2, T0 + 4, OFFICER)
    check(count(guild.entries) == real and count(guild.sandboxEntries) == 3 and guild.sandboxEntries[ep].sandbox == id,
        "a sandbox's entries stay out of the ledger, marked with their sandbox")
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 10) and near(ns.Standings.Balances(view, main)[P1].ep, 110),
        "the real standings don't move; the sandbox shows the real data and its own")
    check(not ns.Rosters.IsMember(guild, main, P2) and ns.Rosters.IsMember(view, main, P2),
        "a member added in the sandbox is there only")
    local realEP = Ledger.AwardEP(guild, main, { P1 }, 5, "correction", T0 + 5, OFFICER)
    local namesSandbox = false
    for _, parent in ipairs(guild.entries[realEP].parents or {}) do
        if guild.sandboxEntries[parent] then namesSandbox = true end
    end
    local namesReal = false
    for _, parent in ipairs(guild.sandboxEntries[ep].parents or {}) do
        if guild.entries[parent] then namesReal = true end
    end
    check(not namesSandbox and namesReal, "a real entry names no sandbox entry; a sandbox entry names the real ones")
    check(near(ns.Standings.Balances(Sandbox.View(guild, id), main)[P1].ep, 115),
        "the sandbox follows the real data written after it started")

    -- Another client: the sandbox syncs, nothing missing.
    local other = ns.Store.NewGuild()
    for _, entry in pairs(guild.entries) do receive(other, entry) end
    for _, entry in pairs(guild.sandboxEntries) do receive(other, entry) end
    check(count(other.sandboxEntries) == 3 and #Ledger.Missing(other) == 0
        and near(ns.Standings.Balances(Sandbox.View(other, id), main)[P1].ep, 115)
        and near(ns.Standings.Balances(other, main)[P1].ep, 15),
        "a sandbox syncs, and shows the same on the other client; its real data stays real")
    check(Sandbox.Heads(guild)[1] ~= nil and #Sandbox.Order(guild) == 3, "sync knows the sandbox's heads and entries")
    -- A sandbox entry naming a parent nobody holds: missing only for the sandbox played.
    local leftover = ns.Store.NewGuild()
    for _, entry in pairs(guild.entries) do receive(leftover, entry) end
    -- Kept as an ended sandbox keeps its end: alone, its sandbox's other entries gone.
    local last
    for sandboxID, entry in pairs(guild.sandboxEntries) do
        for _, parent in ipairs(entry.parents or {}) do
            if guild.sandboxEntries[parent] then last = sandboxID end
        end
    end
    leftover.sandboxEntries = { [last] = guild.sandboxEntries[last] }
    check(#Ledger.Missing(leftover) == 0 and #Ledger.Missing(leftover, "other sandbox") == 0
        and #Ledger.Missing(leftover, id) > 0,
        "a sandbox entry's missing parent counts only for the sandbox played")

    -- Deleting a roster in the sandbox: the real one stays.
    local sandboxView = Sandbox.View(guild, id)
    ns.Rosters.SetArchived(sandboxView, main, true, T0 + 6, OFFICER)
    ns.Rosters.Delete(sandboxView, main, T0 + 6, OFFICER)
    check(guild.rosters[main] ~= nil and count(guild.entries) == real + 1 and Sandbox.View(guild, id).rosters[main] == nil,
        "a roster deleted in a sandbox is deleted there only")

    -- A witness's signature on a sandbox's claim doesn't count for the real data.
    local claim = { session = "S", roster = main, change = "start", leader = OFFICER, time = T0 }
    local bytes = ns.Sessions.Bytes("club:1", claim, P1)
    claim.sandbox = id
    check(ns.Sessions.Bytes("club:1", claim, P1) ~= bytes, "a sandbox's claim signs its sandbox too")

    -- Ending it: its entries go, the end stays, an old entry comes back refused.
    local old = guild.sandboxEntries[ep]
    Sandbox.End(guild, id, T0 + 7, OFFICER)
    check(count(guild.sandboxEntries) == 1 and Sandbox.List(guild, clock)[1] == nil,
        "ending a sandbox drops its entries, but the end")
    check(receive(other, select(2, next(guild.sandboxEntries))) and count(other.sandboxEntries) == 1,
        "the end syncs, and drops them on the other client")
    local stranger = ns.Store.NewGuild()
    receive(stranger, select(2, next(guild.sandboxEntries)))
    check(select(2, Ledger.Receive(stranger, old)) == false, "an entry of an ended sandbox is refused")

    -- 3 days after its last entry, a sandbox goes, the end with it; its entries are refused.
    local id2, view2 = Sandbox.Start(guild, T0 + 10, OFFICER)
    local late = Ledger.AwardEP(view2, main, { P1 }, 1, "correction", T0 + 20, OFFICER)
    clock = T0 + 20 + Sandbox.LIFETIME - 1
    Sandbox.Prune(guild, clock)
    check(Sandbox.Find(guild, id2, clock) ~= nil and guild.sandboxEntries[late] ~= nil,
        "a sandbox lasts 3 days after its last entry")
    clock = T0 + 20 + Sandbox.LIFETIME
    check(Sandbox.Prune(guild, clock) and next(guild.sandboxEntries) == nil, "then it goes, its end too")
    local fresh2 = ns.Store.NewGuild()
    check(select(2, Ledger.Receive(fresh2, old)) == false and next(fresh2.sandboxEntries or {}) == nil,
        "and its entries are refused")
    ns.Current = savedCurrent
end

-- Importing standings ---------------------------------------------------------------------------

do
    local source, main = fresh()
    ns.Characters.Record(source, P1, "Aa Bb", "WARRIOR")
    ns.Characters.Record(source, P2, "Cc, Dd", "PRIEST")
    ns.Rosters.AddMember(source, main, P1, T0, OFFICER)
    ns.Ledger.AwardEP(source, main, { P1 }, 120.5, "correction", T0 + 1, OFFICER)
    ns.Ledger.ChargeGP(source, main, P1, 40, "loot", T0 + 2, OFFICER)
    ns.Ledger.AwardEP(source, main, { P2 }, 15, "correction", T0 + 2, OFFICER)
    local options = { separator = ",", date = function(t) return tostring(t) end }
    local text = ns.Export.Standings(source, { main }, options)
    local rows = ns.Import.Parse(text)
    check(rows and #rows == 2 and ns.Import.Rosters(rows)[1].name == "Main" and ns.Import.Rosters(rows)[1].players == 2,
        "a standings export is read back: its roster and players")
    local tabs = ns.Import.Parse((ns.Export.Standings(source, { main }, { separator = "\t" })))
    check(tabs and #tabs == 2, "tabs too")
    check(select(2, ns.Import.Parse("hello\nworld")) == "header" and select(2, ns.Import.Parse("")) == "empty",
        "what isn't an export is refused")

    local target = ns.Store.NewGuild()
    local done = ns.Import.Apply(target, rows, T0 + 10, OFFICER)
    local id = ns.Rosters.FindByName(target, "Main")
    local balances = id and ns.Standings.Balances(target, id)
    check(done == 2 and balances and near(balances[P1].ep, 120.5) and near(balances[P1].gp, 40)
        and near(balances[P2].ep, 15), "imported: the roster made, each player's EP and GP as exported")
    check(target.rosters[id].members[P1] and target.rosters[id].members[P1].active and not target.rosters[id].members[P2],
        "the members added, the others not")
    check(ns.Characters.Name(target, P2) == "Cc, Dd", "the players' names kept, a comma in one too")
    check(ns.Import.Apply(target, rows, T0 + 11, OFFICER) == 0, "imported twice: nothing more")
end

-- An archived roster is frozen ------------------------------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100 })
    ns.Rosters.AddMember(guild, main, P1, T0, OFFICER)
    local charge = ns.Ledger.ChargeGP(guild, main, P1, 40, "loot", T0 + 1, OFFICER)
    local alt = ns.Rosters.Create(guild, "Alts", T0, OFFICER)
    ns.Ledger.AwardEP(guild, alt, { P1 }, 10, "correction", T0 + 1, OFFICER)
    ns.Rosters.SetArchived(guild, main, true, T0, OFFICER)
    local before = count(guild.entries)
    check(select(2, ns.Ledger.AwardEP(guild, main, { P1 }, 10, "correction", T0 + 2, OFFICER)) == "archived", "no EP in an archived roster")
    check(select(2, ns.Ledger.ChargeGP(guild, main, P1, 10, "loot", T0 + 2, OFFICER)) == "archived", "no GP in an archived roster")
    check(select(2, ns.Ledger.Decay(guild, main, 10, T0 + 2, OFFICER)) == "archived", "no decay in an archived roster")
    check(select(2, ns.Ledger.Revert(guild, charge, T0 + 2, OFFICER)) == "archived", "no undo in an archived roster")
    check(select(2, ns.Rosters.Rename(guild, main, "Old", T0, OFFICER)) == "archived", "an archived roster can't be renamed")
    check(select(2, ns.Rosters.SetSetting(guild, main, "baseGP", 50, T0, OFFICER)) == "archived", "an archived roster's settings can't change")
    check(select(2, ns.Rosters.AddMember(guild, main, P2, T0 + 2, OFFICER)) == "archived", "no member added to an archived roster")
    check(select(2, ns.Rosters.RemoveMember(guild, main, P1, T0 + 2, OFFICER)) == "archived", "no member removed from an archived roster")
    check(count(guild.entries) == before, "an archived roster's ledger is unchanged")
    local rows = ns.Standings.ForPlayer(guild, P1)
    check(#rows == 1 and rows[1].roster == alt, "a player's card leaves out the archived rosters")
    check(ns.Rosters.SetArchived(guild, main, false, T0, OFFICER) and ns.Ledger.Revert(guild, charge, T0 + 3, OFFICER) ~= nil,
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

-- Given once per player: uniqueness keys ---------------------------------------------------------

do
    local guild, main = fresh({ startingEP = 30 })
    ns.Rosters.AddMember(guild, main, P1, T0, OFFICER)
    -- Another officer added them too before the entries were shared: a second starting EP, later.
    local second = ns.Ledger.AwardEP(guild, main, { P1 }, 50, "starting", T0 + 5, OTHER, { unique = "starting" })
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 30), "a second starting EP doesn't count: the first does")
    local skipped = ns.Ledger.Skipped(guild, main)
    check(not ns.Ledger.Counts(skipped, second, P1), "the second starting EP is skipped for the player")
    -- One written earlier, received later: it takes the first place.
    receive(guild, { roster = main, kind = "ep", reason = "starting", players = { P1 }, amount = 20, unique = "starting",
        time = T0 - 5, author = OTHER })
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 20), "the earliest starting EP counts, whatever the order received")
    -- Reverting the one that counts lets the next one count.
    local first
    for _, id in ipairs(ns.Ledger.Entries(guild, main)) do
        if guild.entries[id].amount == 20 then first = id end
    end
    ns.Ledger.Revert(guild, first, T0 + 6, OTHER)
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 30), "a reverted first starting EP lets the next one count")

    -- Keys count per player: a duplicate session EP counts only for the players it hasn't counted for.
    ns.Rosters.AddMember(guild, main, P2, T0, OFFICER)
    ns.Ledger.AwardEP(guild, main, { P1 }, 100, "session", T0 + 10, OFFICER, { session = "S", unique = "session:S" })
    local both = ns.Ledger.AwardEP(guild, main, { P1, P2 }, 100, "session", T0 + 11, OTHER, { session = "S", unique = "session:S" })
    local balances = ns.Standings.Balances(guild, main)
    check(near(balances[P1].ep, 130) and near(balances[P2].ep, 130), "a session's EP counts once per player")
    skipped = ns.Ledger.Skipped(guild, main)
    check(not ns.Ledger.Counts(skipped, both, P1) and ns.Ledger.Counts(skipped, both, P2),
        "the duplicate is skipped for the player already counted only")
    ns.Ledger.AwardEP(guild, main, { P1 }, 100, "session", T0 + 12, OFFICER, { session = "T", unique = "session:T" })
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 230), "another session's EP counts")
    ns.Ledger.AwardEP(guild, main, { P1 }, 10, "correction", T0 + 13, OFFICER)
    ns.Ledger.AwardEP(guild, main, { P1 }, 10, "correction", T0 + 14, OFFICER)
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 250), "entries without a key all count")

    -- A drop's award counts once.
    ns.Ledger.Award(guild, main, P2, "[Sword]", "need", 40, T0 + 20, OFFICER, { unique = "drop:D" })
    ns.Ledger.Award(guild, main, P2, "[Sword]", "need", 40, T0 + 21, OTHER, { unique = "drop:D" })
    check(near(ns.Standings.Balances(guild, main)[P2].gp, 40), "a drop's award counts once")
end

do
    -- A session writes one entry per player, with its key; a player's part counts once.
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 10, startingEP = 0 })
    local id = ns.Sessions.Start(guild, main, here(P1, P2), T0, OFFICER, 0, true)
    assert(id)
    local keys, parts, startEntry = {}, {}, nil
    for _, entry in pairs(guild.entries) do
        if entry.unique then keys[entry.unique] = (keys[entry.unique] or 0) + 1 end
        if entry.session == id and entry.players then parts[entry.players[1]] = entry end
        if entry.kind == "session" and entry.change == "start" then startEntry = entry end
    end
    check(keys["session:" .. id] == 2 and parts[P1].amount == 100 and parts[P1].bonus == 10 and #parts[P1].players == 1,
        "one entry per player, with the session EP, the start bonus and the session's key")
    check(startEntry and startEntry.session == id and startEntry.sessionEP == 100,
        "a session's ID is chosen at its start, whose entry names it and keeps its amounts")
    ns.Ledger.SessionEP(guild, main, id, P1, 100, 10, nil, T0 + 1, OTHER)
    check(ns.Sessions.Players(guild, id)[P1].earned == 110 and near(ns.Standings.Balances(guild, main)[P1].ep, 110),
        "a player's part written twice counts once")
end

-- Permissions ------------------------------------------------------------------------------------

do
    local guild = { characters = {}, rosters = {}, entries = {}, sessions = {} }
    local P = ns.Permissions
    for _, key in ipairs(P.KEYS) do
        check(P.Rank(guild, key) == 2, "by default, " .. key .. " goes to ranks 0 to 2")
    end
    check(P.Allows(guild, "epgp", 0) and P.Allows(guild, "epgp", 2) and not P.Allows(guild, "epgp", 3),
        "a rank and every rank above it")
    check(P.Set(guild, "epgp", 4, T0, OFFICER) and P.Rank(guild, "epgp") == 4, "lowering the rank allowed")
    check(P.Allows(guild, "epgp", 4) and not P.Allows(guild, "epgp", 5), "the new lowest rank")
    check(guild.permissions.epgp.at == T0 and guild.permissions.epgp.by == OFFICER, "who set it and when, for sync")
    check(P.Set(guild, "permissions", 1, T0, OFFICER) and not P.Allows(guild, "permissions", 2), "raising the rank allowed")
    P.Set(guild, "config", 0, T0, OFFICER)
    check(P.Allows(guild, "config", 0) and not P.Allows(guild, "config", 1), "the guild master alone")
    check(select(2, P.Set(guild, "loot", 1, T0, OFFICER)) == "permission", "an unknown permission is refused")
    check(select(2, P.Set(guild, "epgp", -1, T0, OFFICER)) == "rank"
        and select(2, P.Set(guild, "epgp", 10, T0, OFFICER)) == "rank"
        and select(2, P.Set(guild, "epgp", 1.5, T0, OFFICER)) == "rank", "a rank is 0 to 9")
    check(P.Rank(guild, "epgp") == 4, "a refused change changes nothing")

    -- No one takes the permission to change the permissions from their own rank.
    P.Set(guild, "permissions", 3, T0, OFFICER)
    check(select(2, P.Set(guild, "permissions", 1, T0, OFFICER, 2)) == "own" and P.Rank(guild, "permissions") == 3,
        "a rank 2 can't give the permissions to ranks above it only")
    check(P.Set(guild, "permissions", 2, T0, OFFICER, 2), "a rank 2 can keep it to its own rank")
    check(P.Set(guild, "permissions", 0, T0, OFFICER, 0) and P.Rank(guild, "permissions") == 0,
        "the guild master can keep it for themselves")
    check(P.Set(guild, "epgp", 0, T0, OFFICER, 2), "the other permissions have no such limit")
    check(P.Set(guild, "permissions", 1, T0, OFFICER), "an author of unknown rank isn't limited")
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

    -- An entry written apart before the decay, received after it, takes its place by time.
    receive(guild, { roster = main, kind = "ep", reason = "correction", players = { P2 }, amount = 100, time = T0 + 2,
        author = OTHER })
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
    assert(revert)
    local function gp()
        local balance = ns.Standings.Balances(guild, main)[P1]
        return balance and balance.gp or 0
    end
    local redo = ns.Ledger.Revert(guild, revert, T0 + 3, OFFICER)
    assert(redo)
    check(near(gp(), 120) and ns.Ledger.RevertedSet(guild, main)[revert] and not ns.Ledger.RevertedSet(guild, main)[charge],
        "reverting a revert gives its entry back")
    check(select(2, ns.Ledger.Revert(guild, revert, T0 + 4, OFFICER)) == "reverted", "a revert reverted already is refused")
    -- A third revert, as another client could have written it: it takes the entry away again.
    guild.entries.third = { roster = main, kind = "revert", target = redo, time = T0 + 4, author = OTHER }
    check(ns.Ledger.RevertedSet(guild, main)[charge], "a third revert takes the entry away again")
    guild.entries.third = nil
    check(select(2, ns.Ledger.Revert(guild, redo, T0 + 4, OFFICER)) == "superseded",
        "this client undoes a redo through the entry it gave back, not itself")
    check(ns.Ledger.Revert(guild, charge, T0 + 4, OFFICER) ~= nil and near(gp(), 0), "the entry given back is undone again")
    check(select(2, ns.Ledger.Revert(guild, charge, T0 + 5, OFFICER)) == "reverted", "the entry undone again can't be undone twice")
    check(select(2, ns.Ledger.Revert(guild, "nope", T0 + 3, OFFICER)) == "missing", "reverting an unknown entry is refused")
    check(ns.Ledger.LastByAuthor(guild, main, OFFICER) == nil, "nothing left to undo")
    check(ledgerCount(guild) == 4, "each revert adds an entry, and removes none")
end

-- Sessions ---------------------------------------------------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 20 })
    ns.Rosters.AddMember(guild, main, P1, T0, OFFICER)
    ns.Rosters.AddMember(guild, main, P2, T0, OFFICER)
    local group = {
        { guid = P1, online = true, inZone = true },
        { guid = P3, online = true, inZone = true },
        { guid = P4, online = false, inZone = true },
        { guid = P5, online = true, inZone = false },
    }
    local session, skipped = ns.Sessions.Start(guild, main, group, T0 + 1, OFFICER, T0, true)
    local b = ns.Standings.Balances(guild, main)
    check(near(b[P1].ep, 120) and near(b[P3].ep, 120), "players online in the zone get the session EP and the bonus")
    check(skipped[P4] == "offline" and skipped[P5] == "zone" and near(b[P4].ep, 0) and near(b[P5].ep, 0),
        "offline and other-zone players are skipped")
    local players = ns.Sessions.Players(guild, session)
    check(players[P4].skip == "offline" and players[P4].amount == 0 and players[P1].atStart and players[P1].bonus == 20,
        "a skipped player's part is 0 with the reason")
    check(b[P2] == nil, "a member not in the raid gets nothing")

    -- The offline player comes online, the other-zone one comes into the zone, a new one joins: session EP, no bonus.
    local rewarded = ns.Sessions.Update(guild, session, {
        { guid = P1, online = true, inZone = true },
        { guid = P4, online = true, inZone = true },
        { guid = P5, online = true, inZone = true },
        { guid = P6, online = true, inZone = true },
    }, T0 + 2, OFFICER, T0)
    b = ns.Standings.Balances(guild, main)
    check(#rewarded == 3 and near(b[P4].ep, 100) and near(b[P5].ep, 100) and near(b[P6].ep, 100),
        "players coming online, into the zone, or joining get the session EP, without the bonus")
    check(near(b[P1].ep, 120), "a player rewarded already gets nothing more")
    players = ns.Sessions.Players(guild, session)
    check(players[P4].skip == nil and players[P4].amount == 100 and players[P4].atStart and not players[P6].atStart
        and players[P6].joined == T0 + 2, "the skipped players' parts are amended, a late player gets their own")
    check(count(players) == 5, "everyone who was there is in the session, with or without EP")

    -- An amend undone sticks: the check doesn't give the EP again, the leader does.
    for amendId, entry in pairs(guild.entries) do
        if entry.kind == "amend" and entry.target == players[P4].entry then ns.Ledger.Revert(guild, amendId, T0 + 3, OFFICER) end
    end
    check(#ns.Sessions.Update(guild, session, here(P4), T0 + 3, OFFICER, T0) == 0, "an amend undone isn't written again by the check")
    players = ns.Sessions.Players(guild, session)
    check(players[P4].skip == "offline" and players[P4].amendUndone
        and ns.Sessions.Waiting(guild, session, players[P4], here(P4)[1], T0) == "withheld", "the player waits for the leader")
    check(ns.Sessions.Reward(guild, session, P4, T0 + 3, OFFICER) and near(ns.Standings.Balances(guild, main)[P4].ep, 100),
        "the leader gives the EP again")
    check(#ns.Sessions.Update(guild, session, here(P4), T0 + 3, OFFICER, T0) == 0, "an update gives nothing twice")

    local list = ns.Standings.List(guild, main)
    check(find(list, P3) and find(list, P3).attending and not find(list, P3).member,
        "a guest in an open session is shown with the roster")
    check(find(list, P2) ~= nil, "a member with no entries is shown")

    check(ns.Sessions.End(guild, session, T0 + 5, OFFICER), "ending a session")
    check(guild.sessions[session].ended == T0 + 5, "the end is an entry")
    check(select(2, ns.Sessions.End(guild, session, T0 + 6, OFFICER)) == "ended", "ending it twice is refused")
    check(#ns.Sessions.Update(guild, session, here(P2), T0 + 6, OFFICER, T0) == 0, "an ended session gives nothing")
    check(select(2, ns.Sessions.Reward(guild, session, P2, T0 + 6, OFFICER)) == "ended", "no reward in an ended session")
    list = ns.Standings.List(guild, main)
    check(find(list, P3) == nil, "a guest is hidden once the session ends")
    check(find(ns.Standings.List(guild, main, true), P3) ~= nil, "a guest is shown when asked for everyone")

    ns.Rosters.SetArchived(guild, main, true, T0 + 7, OFFICER)
    check(select(2, ns.Sessions.Start(guild, main, here(P1), T0 + 7, OFFICER, T0, true)) == "archived",
        "no session on an archived roster")
end

-- Once a day, and the leader's rewards -----------------------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 20 })
    local first = ns.Sessions.Start(guild, main, here(P1), T0 + 1, OFFICER, T0, true)
    ns.Sessions.End(guild, first, T0 + 2, OFFICER)

    -- A second session the same day: P1 is skipped, P2 not.
    local second, skipped = ns.Sessions.Start(guild, main, here(P1, P2), T0 + 3, OFFICER, T0, true)
    check(skipped[P1] == "today" and skipped[P2] == nil, "a player rewarded today is skipped")
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 120), "no second session EP the same day")
    check(#ns.Sessions.Update(guild, second, here(P1, P2), T0 + 4, OFFICER, T0) == 0,
        "a player rewarded today isn't rewarded by an update either")

    -- The leader rewards them anyway: the session EP alone, the bonus is for the start only.
    check(ns.Sessions.Reward(guild, second, P1, T0 + 5, OFFICER), "the leader rewards a skipped player")
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 220), "the leader's reward gives no start bonus")
    check(select(2, ns.Sessions.Reward(guild, second, P1, T0 + 6, OFFICER)) == "rewarded", "rewarding twice is refused")
    check(select(2, ns.Sessions.Reward(guild, second, P3, T0 + 6, OFFICER)) == "absent",
        "rewarding a player never in the session is refused")

    -- One who joined later and was skipped gets the session EP alone.
    ns.Sessions.Update(guild, second, { { guid = P3, online = false, inZone = true } }, T0 + 7, OFFICER, T0)
    ns.Sessions.Reward(guild, second, P3, T0 + 8, OFFICER)
    check(near(ns.Standings.Balances(guild, main)[P3].ep, 100), "a player who joined later gets no bonus")
    ns.Sessions.End(guild, second, T0 + 9, OFFICER)

    -- The next day, and without the rule.
    local third, skippedNext = ns.Sessions.Start(guild, main, here(P1), T0 + 86400, OFFICER, T0 + 86000, true)
    check(skippedNext[P1] == nil, "rewarded again after the daily reset")
    ns.Sessions.End(guild, third, T0 + 86401, OFFICER)
    local _, skippedFree = ns.Sessions.Start(guild, main, here(P1), T0 + 86402, OFFICER, T0 + 86000, false)
    check(skippedFree[P1] == nil, "without the once-a-day rule, rewarded again the same day")

    -- A reverted session EP doesn't count.
    local guild2, main2 = fresh({ sessionEP = 100 })
    local s1 = ns.Sessions.Start(guild2, main2, here(P1), T0 + 1, OFFICER, T0, true)
    ns.Ledger.Revert(guild2, ns.Ledger.LastByAuthor(guild2, main2, OFFICER), T0 + 2, OFFICER)
    ns.Sessions.End(guild2, s1, T0 + 3, OFFICER)
    local _, again = ns.Sessions.Start(guild2, main2, here(P1), T0 + 4, OFFICER, T0, true)
    check(again[P1] == nil, "a reverted session EP doesn't count for the day")
end

-- The leader's choices at the start -------------------------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 20 })
    local group = {
        { guid = P1, online = true, inZone = true },
        { guid = P2, online = true, inZone = true },
        { guid = P3, online = false, inZone = true },
        { guid = P4, online = true, inZone = false },
    }
    local preview = ns.Sessions.Preview(guild, main, group, T0, true)
    check(preview[P1] == nil and preview[P3] == "offline" and preview[P4] == "zone", "the preview tells who is skipped")
    check(ledgerCount(guild) == 0, "the preview writes nothing")

    -- Ticked: P4, in another zone. Unticked: P2, there.
    local id, skipped = ns.Sessions.Start(guild, main, group, T0 + 1, OFFICER, T0, true, { [P4] = true, [P2] = false })
    local b = ns.Standings.Balances(guild, main)
    check(near(b[P4].ep, 120) and skipped[P4] == nil, "a ticked player in another zone gets the EP and the bonus")
    check(near(b[P2].ep, 0) and skipped[P2] == "withheld", "an unticked player gets nothing")
    check(ns.Sessions.Players(guild, id)[P1].joined == T0 + 1, "a player's arrival is kept")

    -- Later, P2 is held back, P3 comes online: only P3 gets it.
    local rewarded = ns.Sessions.Update(guild, id, here(P1, P2, P3), T0 + 2, OFFICER, T0)
    check(#rewarded == 1 and rewarded[1] == P3, "a held back player isn't rewarded on their own")
    local players = ns.Sessions.Players(guild, id)
    check(ns.Sessions.Waiting(guild, id, players[P2], { guid = P2, online = true, inZone = true }, T0) == "withheld",
        "a held back player waits for the leader")
    check(ns.Sessions.Waiting(guild, id, players[P2], nil, T0) == nil, "a player out of the group waits for nothing")
    check(ns.Sessions.Reward(guild, id, P2, T0 + 3, OFFICER), "the leader rewards a held back player")
    check(near(ns.Standings.Balances(guild, main)[P2].ep, 100), "without the start bonus")
    players = ns.Sessions.Players(guild, id)
    check(players[P3].joined == T0 + 1 and players[P3].atStart, "a player's first arrival stays")
    check(near(players[P1].earned, 120) and near(players[P3].earned, 100) and near(players[P2].earned, 100),
        "the EP each got from the session")

    -- Undoing the leader's reward, an amend, goes back to the part before it.
    ns.Ledger.Revert(guild, ns.Ledger.LastByAuthor(guild, main, OFFICER), T0 + 4, OFFICER)
    players = ns.Sessions.Players(guild, id)
    check(players[P2].earned == 0 and players[P2].skip == "withheld", "undoing an amend goes back to the value before it")

    -- Undoing a player's part: they stay in the session without EP, and aren't rewarded again on their own.
    ns.Ledger.Revert(guild, players[P1].entry, T0 + 5, OFFICER)
    players = ns.Sessions.Players(guild, id)
    check(players[P1].undone and players[P1].earned == 0 and ns.Standings.Balances(guild, main)[P1] == nil,
        "an undone part takes back the player's EP and bonus")
    check(#ns.Sessions.Update(guild, id, here(P1), T0 + 6, OFFICER, T0) == 0, "an undone player isn't rewarded again")
    check(ns.Sessions.Reward(guild, id, P1, T0 + 7, OFFICER), "the leader gives the EP again")
    players = ns.Sessions.Players(guild, id)
    check(not players[P1].undone and near(players[P1].earned, 100) and players[P1].joined == T0 + 1,
        "a new part, the session EP alone, the arrival kept")
end

-- Corrections and decay notes ------------------------------------------------------------------

do
    local guild, main = fresh({ baseGP = 100 })
    ns.Rosters.AddMember(guild, main, P1, T0, OFFICER)
    ns.Rosters.AddMember(guild, main, P2, T0, OFFICER)
    ns.Rosters.AddMember(guild, main, P3, T0, OFFICER)
    ns.Rosters.RemoveMember(guild, main, P3, T0 + 1, OFFICER)
    local members = ns.Rosters.Members(guild, main)
    check(#members == 2 and members[1] == P1 and members[2] == P2, "the active members, removed ones left out")

    local before = ledgerCount(guild)
    local id = ns.Ledger.Correct(guild, main, { P1, P2 }, "gp", 30, T0 + 2, OFFICER, "Missed loot")
    check(ledgerCount(guild) == before + 1, "a correction of several players is one entry")
    local b = ns.Standings.Balances(guild, main)
    check(near(b[P1].gp, 30) and near(b[P2].gp, 30), "a GP correction for several players")
    check(guild.entries[id].reason == "correction" and guild.entries[id].note == "Missed loot", "a correction keeps its note")
    ns.Ledger.Correct(guild, main, { P1 }, "ep", -10, T0 + 3, OFFICER)
    check(near(ns.Standings.Balances(guild, main)[P1].ep, -10), "a negative correction takes EP away")
    check(select(2, ns.Ledger.Correct(guild, main, {}, "ep", 5, T0 + 4, OFFICER)) == "players", "a correction needs players")
    check(select(2, ns.Ledger.Correct(guild, main, { P1 }, "ep", 0, T0 + 4, OFFICER)) == "amount", "a correction needs an amount")
    check(select(2, ns.Ledger.Correct(guild, main, { P1 }, "xp", 5, T0 + 4, OFFICER)) == "kind", "a correction is EP or GP")
    check(ns.Ledger.Correct(guild, main, { P2 }, "ep", 5, T0 + 4, OFFICER, "") and
        guild.entries[ns.Ledger.LastByAuthor(guild, main, OFFICER)].note == nil, "an empty note isn't kept")

    local decay = ns.Ledger.Decay(guild, main, 10, T0 + 5, P1, nil, "Weekly decay")
    check(guild.entries[decay].note == "Weekly decay", "a decay keeps its note")
    local at, by = ns.Ledger.LastDecay(guild, main)
    check(at == T0 + 5 and by == P1, "the last decay's time and author")
end

-- Decay of EP only or GP only ---------------------------------------------------------------------

do
    local guild, main = fresh()
    ns.Ledger.Correct(guild, main, { P1, P2 }, "ep", 100, T0 + 1, OFFICER)
    ns.Ledger.Correct(guild, main, { P1, P2 }, "gp", 100, T0 + 1, OFFICER)
    check(select(2, ns.Ledger.Decay(guild, main, 10, T0 + 2, OFFICER, nil, nil, "xp")) == "only", "a decay is of EP, GP or both")
    local epOnly = ns.Ledger.Decay(guild, main, 10, T0 + 2, OFFICER, nil, nil, "ep")
    local b = ns.Standings.Balances(guild, main)[P1]
    check(near(b.ep, 90) and near(b.gp, 100), "an EP decay leaves GP alone")
    ns.Ledger.Decay(guild, main, 50, T0 + 3, OFFICER, { P2 }, nil, "gp")
    local b1, b2 = ns.Standings.Balances(guild, main)[P1], ns.Standings.Balances(guild, main)[P2]
    check(near(b1.gp, 100) and near(b2.ep, 90) and near(b2.gp, 50), "a GP decay of one player leaves EP and the others alone")
    ns.Ledger.Revert(guild, epOnly, T0 + 4, OFFICER)
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 100), "reverting an EP decay brings the EP back")
end

-- A session's own amounts -----------------------------------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 20 })
    local id = ns.Sessions.Start(guild, main, here(P1), T0 + 1, OFFICER, T0, true, nil,
        { sessionEP = 9999, startBonusEP = 999 })
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 9999 + 999), "a session gives its own amounts at the start")
    ns.Rosters.SetSetting(guild, main, "sessionEP", 50, T0 + 2, OFFICER)
    ns.Sessions.Update(guild, id, here(P1, P2), T0 + 3, OFFICER, T0)
    check(near(ns.Standings.Balances(guild, main)[P2].ep, 9999), "a late player gets the session's EP, not the roster's")
    local sessionEP, bonus = ns.Sessions.Amounts(guild, id)
    check(sessionEP == 9999 and bonus == 999, "the session keeps its amounts")
    ns.Sessions.End(guild, id, T0 + 4, OFFICER)

    check(select(2, ns.Sessions.Start(guild, main, here(P3), T0 + 5, OFFICER, T0, true, nil,
        { sessionEP = 10000, startBonusEP = 0 })) == "amount", "a session EP over 9999 is refused")
    check(select(2, ns.Sessions.Start(guild, main, here(P3), T0 + 5, OFFICER, T0, true, nil,
        { sessionEP = 10, startBonusEP = 1000 })) == "amount", "a start bonus over 999 is refused")
    check(select(2, ns.Sessions.Start(guild, main, here(P3), T0 + 5, OFFICER, T0, true, nil,
        { sessionEP = 1.5, startBonusEP = 0 })) == "amount", "an amount with decimals is refused")
    check(#ns.Sessions.Open(guild, main) == 0, "a refused start opens nothing")
    local zero = ns.Sessions.Start(guild, main, here(P3), T0 + 6, OFFICER, T0, true, nil, { sessionEP = 0, startBonusEP = 0 })
    check(zero ~= nil and near(ns.Standings.Balances(guild, main)[P3].ep, 0), "a session of 0 EP gives nothing")

    -- One session for a group: a second start by the same leader is refused, on any roster.
    local other = ns.Rosters.Create(guild, "Other", T0 + 6, OFFICER)
    check(select(2, ns.Sessions.Start(guild, other, here(P4), T0 + 6, OFFICER, T0, true)) == "open",
        "a leader with an open session can't start another one")
    check(ns.Sessions.OpenBy(guild, OFFICER) == zero, "the leader's open session is found on any roster")
    check(ns.Sessions.Start(guild, other, here(P4), T0 + 7, P1, T0, true) ~= nil, "another leader starts their own")
    ns.Sessions.End(guild, zero, T0 + 7, OFFICER)
    check(ns.Sessions.OpenBy(guild, OFFICER) == nil, "an ended session is no one's open session")
    local _, defaultBonus = ns.Sessions.Amounts(guild, ns.Sessions.Start(guild, main, here(P4), T0 + 7, OFFICER, T0, true))
    check(defaultBonus == 20, "without amounts, the roster's settings")
end

do
    local guild, main = fresh({ sessionEP = 0, startBonusEP = 0 })
    ns.Sessions.Start(guild, main, here(P1), T0 + 1, OFFICER, T0, true)
    check(ledgerCount(guild) == 2, "a session with no EP still writes its start and the player's part")
end

-- Sessions made from the ledger, and the lead taken over ------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 20 })
    local id = ns.Sessions.Start(guild, main, here(P1, P2), T0 + 1, OFFICER, T0, true)
    assert(id)
    check(guild.sessions[id].leader == OFFICER and guild.sessions[id].startedBy == OFFICER, "the leader starts it")
    check(select(2, ns.Sessions.TakeOver(guild, id, T0 + 2, OFFICER)) == "leader", "the leader can't take it over")
    check(ns.Sessions.TakeOver(guild, id, T0 + 2, P1), "the group's new leader takes it over")
    check(guild.sessions[id].leader == P1 and guild.sessions[id].startedBy == OFFICER, "the session's leader changed")
    check(ns.Sessions.OpenBy(guild, P1) == id and ns.Sessions.OpenBy(guild, OFFICER) == nil, "it is the new leader's")
    check(select(2, ns.Ledger.Revert(guild, ns.Ledger.LastByAuthor(guild, main, P1) or "", T0 + 3, P1)) == "missing",
        "a lead taken over is no entry to undo")
    ns.Sessions.Update(guild, id, here(P1, P2, P3), T0 + 3, P1, T0)
    check(near(ns.Standings.Balances(guild, main)[P3].ep, 100), "the new leader's client rewards a late player")
    local other = ns.Rosters.Create(guild, "Other", T0 + 3, OFFICER)
    local second = ns.Sessions.Start(guild, other, here(P4), T0 + 4, OFFICER, T0, true)
    assert(second)
    check(select(2, ns.Sessions.TakeOver(guild, second, T0 + 5, P1)) == "open", "a leader of another session can't take one over")

    -- Rebuilt from the entries alone: the same sessions.
    ns.Sessions.End(guild, id, T0 + 6, P1)
    guild.sessions = { stale = { roster = main, started = T0, startedBy = OFFICER, leader = OFFICER, onceADay = true,
        sessionEP = 1, startBonusEP = 1 } }
    ns.State.Rebuild(guild)
    check(guild.sessions.stale == nil and guild.sessions[id].ended == T0 + 6 and guild.sessions[id].leader == P1
        and guild.sessions[second].leader == OFFICER, "the sessions are rebuilt from the ledger alone")
    check(count(ns.Sessions.Players(guild, id)) == 3, "with their players")
    local endId
    for entryId, entry in pairs(guild.entries) do
        if entry.kind == "session" and entry.change == "end" and entry.session == id then endId = entryId end
    end
    check(select(2, ns.Ledger.Revert(guild, endId, T0 + 7, OFFICER)) == "change", "a session's end can't be undone")
end

-- A session's start written after the raid: it began earlier than its entry ----------------------

do
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 20 })
    local function start(session, began, time)
        return ns.Ledger.Record(guild, { kind = "session", change = "start", session = session, roster = main,
            sessionEP = 100, startBonusEP = 20, onceADay = true, looter = OFFICER, began = began,
            witnesses = { { by = P2 }, { by = P3 } } }, time, OFFICER)
    end
    -- Its start written at T0 + 100, witnessed then; the raid began at T0 + 1, its players' parts written then.
    local startId = start("late", T0 + 1, T0 + 100)
    ns.Ledger.AwardEP(guild, main, { P1 }, 100, "session", T0 + 1, OFFICER,
        { session = "late", bonus = 20, unique = "session:late" })
    ns.Ledger.Record(guild, { kind = "session", change = "end", session = "late", roster = main }, T0 + 50, OFFICER)
    local entry = guild.entries[startId]
    check(guild.sessions.late and guild.sessions.late.started == T0 + 1, "a start's began: when the session began")
    check(entry.time == T0 + 100 and ns.Sessions.Claim(entry).time == T0 + 100,
        "its witnesses' claim: the entry's own time")
    check(ns.Sessions.When(entry) == T0 + 1, "History shows the start when the raid began")
    check(ns.Sessions.Players(guild, "late")[P1].atStart, "a part written when it began: at the start")
    check(guild.sessions.late.ended == T0 + 50, "its end, at its own time")
    ns.State.Rebuild(guild)
    check(guild.sessions.late.started == T0 + 1, "the same once rebuilt")

    -- A began later than the entry, or not a time: the entry's time.
    start("future", T0 + 300, T0 + 200)
    check(guild.sessions.future.started == T0 + 200, "a began after the entry's time is ignored")
    ns.Sessions.End(guild, "future", T0 + 201, OFFICER)
    start("odd", "yesterday", T0 + 210)
    check(guild.sessions.odd.started == T0 + 210, "a began that isn't a time is ignored")
    ns.Sessions.End(guild, "odd", T0 + 211, OFFICER)

    -- A session started from the Raid tab: its start's time, as before.
    local id = ns.Sessions.Start(guild, main, here(P4), T0 + 220, OFFICER, T0, true)
    assert(id)
    local startOf = guild.entries[guild.sessions[id].start]
    check(guild.sessions[id].started == T0 + 220 and ns.Sessions.When(startOf) == T0 + 220, "a start without began")
    local part = guild.entries[ns.Ledger.LastByAuthor(guild, main, OFFICER)]
    check(ns.Sessions.When(part) == part.time, "any other entry shows its own time")
end

-- Standby ---------------------------------------------------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 20, standbyPercent = 50 })
    check(not ns.Rosters.SetSetting(guild, main, "standbyConfirm", 2, T0, OFFICER)
        and not ns.Rosters.SetSetting(guild, main, "standbyConfirm", 0.5, T0, OFFICER)
        and not ns.Rosters.SetSetting(guild, main, "standbyPercent", 101, T0, OFFICER), "standby settings in bounds")
    check(guild.rosters[main].settings.standbyConfirm == 1, "standby players confirm by default")
    check(ns.Rosters.SetStandby(guild, main, P3, true, T0 + 1, OFFICER, T0)
        and ns.Rosters.SetStandby(guild, main, P4, true, T0 + 1, OFFICER, T0), "players put on standby")
    check(select(2, ns.Rosters.SetStandby(guild, main, P3, true, T0 + 1, OFFICER, T0)) == "unchanged", "once")
    check(#ns.Rosters.Standby(guild, main, T0) == 2 and ns.Rosters.IsStandby(guild, main, P3, T0), "the roster's standby list")

    local id = ns.Sessions.Start(guild, main, here(P1, P4), T0 + 2, P1, T0, true)
    assert(id)
    local players = ns.Sessions.Players(guild, id)
    check(guild.sessions[id].standbyEP == 50 and guild.sessions[id].standbyConfirm, "the session keeps its standby EP")
    check(players[P3] and players[P3].standby and players[P3].skip == "unconfirmed" and players[P3].earned == 0,
        "a standby player gets 0 until they confirm")
    check(players[P4] and not players[P4].standby and players[P4].earned == 120, "one in the group is a player")

    check(ns.Sessions.Confirm(guild, id, P3, T0 + 3, P3, T0), "they confirm they are there")
    players = ns.Sessions.Players(guild, id)
    check(players[P3].standby and players[P3].skip == nil and players[P3].earned == 50, "and get the standby EP, no bonus")
    check(select(2, ns.Sessions.Confirm(guild, id, P3, T0 + 3, P3, T0)) == "confirmed", "once")
    check(select(2, ns.Sessions.Confirm(guild, id, P1, T0 + 3, P1, T0)) == "absent", "only a standby player confirms")

    ns.Rosters.SetStandby(guild, main, P5, true, T0 + 4, OFFICER, T0)
    local _, written = ns.Sessions.Update(guild, id, here(P1, P4), T0 + 5, P1, T0)
    check(written and ns.Sessions.Players(guild, id)[P5].skip == "unconfirmed",
        "put on standby during the session: the leader's client gives them a part")
    check(ns.Sessions.AddStandby(guild, id, P6, T0 + 5, P1, T0)
        and ns.Sessions.Players(guild, id)[P6].standby, "the leader adds a standby player to their session")
    check(select(2, ns.Sessions.AddStandby(guild, id, P6, T0 + 5, P1, T0)) == "player", "once")
    check(not ns.Rosters.IsStandby(guild, main, P6, T0), "only to that session")
    check(ns.Sessions.Reward(guild, id, P5, T0 + 6, P1) and ns.Sessions.Players(guild, id)[P5].earned == 50,
        "the leader confirms one: the standby EP")
    check(#ns.Sessions.StandbyParts(guild) == 3, "the standby parts of the open sessions")

    ns.Sessions.Update(guild, id, here(P1, P4, P3), T0 + 7, P1, T0)
    players = ns.Sessions.Players(guild, id)
    check(not players[P3].standby and players[P3].earned == 100, "a standby player who joins the group gets the session EP")

    ns.Sessions.End(guild, id, T0 + 8, P1)
    check(select(2, ns.Sessions.Confirm(guild, id, P6, T0 + 8, P6, T0)) == "ended", "no confirming once the session ended")
    local second = ns.Sessions.Start(guild, main, here(P1), T0 + 9, P1, T0, true)
    check(ns.Sessions.Players(guild, second)[P5].skip == "today", "a standby player rewarded that day waits for tomorrow")

    assert(ns.Rosters.SetSetting(guild, main, "standbyConfirm", 0, T0 + 10, OFFICER))
    ns.Sessions.End(guild, second, T0 + 10, P1)
    local third = ns.Sessions.Start(guild, main, here(P1), T0 + 11, P1, T0, false)
    check(ns.Sessions.Players(guild, third)[P4].earned == 50 and ns.Sessions.Players(guild, third)[P4].standby,
        "without confirming, a standby player gets the EP at once")

    ns.Rosters.SetStandby(guild, main, P4, false, T0 + 12, OFFICER, T0)
    ns.State.Rebuild(guild)
    check(not ns.Rosters.IsStandby(guild, main, P4, T0) and ns.Rosters.IsStandby(guild, main, P3, T0)
        and guild.sessions[id].standbyEP == 50, "the standby list and the sessions rebuilt from the ledger")

    -- The list is for the day: after the daily reset, it starts empty.
    local tomorrow = T0 + 24 * 60 * 60
    check(ns.Rosters.Standby(guild, main, tomorrow)[1] == nil and not ns.Rosters.IsStandby(guild, main, P3, tomorrow),
        "the list starts empty after the daily reset")
    local fourth = ns.Sessions.Start(guild, main, here(P2), tomorrow + 1, P2, tomorrow, true)
    check(fourth and ns.Sessions.Players(guild, fourth)[P3] == nil, "so the next day's raids leave them out")
    check(ns.Rosters.SetStandby(guild, main, P3, true, tomorrow + 2, OFFICER, tomorrow),
        "and they can be put on it again")
    check(select(2, ns.Rosters.SetStandby(guild, main, P5, false, tomorrow + 2, OFFICER, tomorrow)) == "unchanged",
        "yesterday's player is no longer on it")

    -- Cleared at once by an officer.
    ns.Rosters.SetStandby(guild, main, P5, true, tomorrow + 3, OFFICER, tomorrow)
    local ok, _, cleared = ns.Rosters.ClearStandby(guild, main, tomorrow + 4, OFFICER, tomorrow)
    check(ok and cleared == 2 and ns.Rosters.Standby(guild, main, tomorrow)[1] == nil, "an officer clears the list")
    check(select(2, ns.Rosters.ClearStandby(guild, main, tomorrow + 5, OFFICER, tomorrow)) == "empty",
        "an empty list isn't cleared")
end

-- A session left open, ended by an officer ---------------------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 0 })
    local id = ns.Sessions.Start(guild, main, here(P1, P2), T0 + 1, P1, T0, true)
    assert(id)
    check(ns.Sessions.End(guild, id, T0 + 3600, OFFICER) and guild.sessions[id].ended == T0 + 3600,
        "an officer ends a session its leader left open")
    check(ns.Sessions.OpenBy(guild, P1) == nil and near(ns.Standings.Balances(guild, main)[P2].ep, 100),
        "its leader can start another; its players keep their EP")
    ns.State.Rebuild(guild)
    check(guild.sessions[id].ended == T0 + 3600, "rebuilt from the ledger: ended")
end

-- A session's items, and the roster's sessions ------------------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 0 })
    local link = "|cffa335ee|Hitem:19019::::|h[Thunderfury]|h|r"
    local first = ns.Sessions.Start(guild, main, here(P1, P2), T0 + 1, P1, T0, true)
    assert(first)
    local need = ns.Ledger.Award(guild, main, P2, link, "need", 100, T0 + 2, P1, { session = first })
    local banked = ns.Ledger.Award(guild, main, P3, link, "bank", nil, T0 + 3, P1, { session = first })
    local undone = ns.Ledger.Award(guild, main, P1, link, "greed", 10, T0 + 4, P1, { session = first })
    ns.Ledger.Award(guild, main, P1, link, "need", 50, T0 + 5, OFFICER)
    ns.Ledger.Revert(guild, undone, T0 + 6, OFFICER)
    ns.Sessions.End(guild, first, T0 + 8, P1)
    local loot = ns.Sessions.Loot(guild, first)
    check(#loot == 3 and loot[1].id == need and loot[2].id == banked and loot[3].id == undone,
        "a session's items in the order given, disenchant and bank too, not those outside it")
    check(loot[1].amount == 100 and loot[2].amount == nil and loot[3].undone and not loot[1].undone,
        "their GP, none for the bank, an undone one marked")
    local second = ns.Sessions.Start(guild, main, here(P1, P2), T0 + 10, P1, T0, true)
    local sessions = ns.Sessions.OfRoster(guild, main)
    check(#sessions == 2 and sessions[1] == second and sessions[2] == first, "the roster's sessions, the newest first")
    check(#ns.Sessions.Loot(guild, second) == 0, "a session without items")
end

-- Adding members at once -------------------------------------------------------------------------

do
    local guild, main = fresh({ startingEP = 50 })
    ns.Rosters.AddMember(guild, main, P1, T0, OFFICER)
    local before = #ns.Ledger.Entries(guild, main)
    local added = ns.Rosters.AddMembers(guild, main, { P1, P2, P3, P2 }, T0 + 1, OFFICER)
    check(#added == 2 and added[1] == P2 and added[2] == P3, "the players not members yet, once each, in the order given")
    check(#ns.Ledger.Entries(guild, main) == before + 2, "one add entry and one starting EP entry for them all")
    local balances = ns.Standings.Balances(guild, main)
    check(near(balances[P1].ep, 50) and near(balances[P2].ep, 50) and near(balances[P3].ep, 50),
        "each gets the starting EP once")
    check(ns.Rosters.IsMember(guild, main, P2) and ns.Rosters.IsMember(guild, main, P3), "both are members")
    check(#ns.Rosters.AddMembers(guild, main, { P1, P2 }, T0 + 2, OFFICER) == 0
        and #ns.Ledger.Entries(guild, main) == before + 2, "nobody new: nothing written")
    ns.Rosters.RemoveMember(guild, main, P2, T0 + 3, OFFICER)
    ns.Rosters.AddMembers(guild, main, { P2 }, T0 + 4, OFFICER)
    check(near(ns.Standings.Balances(guild, main)[P2].ep, 50), "back again: no second starting EP")
end

-- A temporary price: its awards follow it until it is confirmed -----------------------------------

do
    local guild, main = fresh({ sessionEP = 100 })
    local token = "|cffa335ee|Hitem:12345::::|h[Token]|h|r"
    local other = "|cffa335ee|Hitem:19019::::|h[Thunderfury]|h|r"
    local rules = ns.Rulesets.DEFAULT
    assert(ns.Rulesets.SetPriceSetting(guild, rules, "offSpecPercent", 50, T0, OFFICER))
    local settings = ns.Prices.Settings(ns.Rulesets.All(guild)[rules])
    check(ns.Rulesets.SetItemPrice(guild, rules, 12345, 120, T0 + 1, OFFICER, true), "a temporary price is set")
    local _, set = ns.Prices.ItemPrice(ns.Rulesets.All(guild)[rules], 12345)
    check(set and set.gp == 120 and set.temporary, "kept as temporary")
    local need = ns.Ledger.Award(guild, main, P1, token, "need", 120, T0 + 2, OFFICER, { temporary = true })
    local offGP = ns.Prices.ForOutcome(settings, 120, "offSpec")
    assert(offGP > 0)
    local greed = ns.Ledger.Award(guild, main, P2, token, "offSpec", offGP, T0 + 3, OFFICER, { temporary = true })
    local plain = ns.Ledger.Award(guild, main, P3, other, "need", 300, T0 + 4, OFFICER)
    assert(need and greed and plain)
    check(ns.Ledger.CanAmend(guild.entries[plain]), "an award at a price not temporary can be amended too")
    local awards = ns.Rulesets.TemporaryAwards(guild)
    check(#awards == 2 and awards[1].id == need and awards[2].id == greed and awards[1].amount == 120,
        "the awards at a temporary price, oldest first, not the others")
    check(#ns.Rulesets.TemporaryAwards(guild, rules, 19019) == 0, "none of another item")

    -- Changed, still temporary: the awards follow it, not confirmed yet.
    ns.Rulesets.SetItemPrice(guild, rules, 12345, 200, T0 + 6, OFFICER, true)
    check(ns.Rulesets.FixAwards(guild, rules, 12345, T0 + 6, OFFICER) == 2, "both awards brought to the new price")
    local gp = ns.Standings.Balances(guild, main)
    check(near(gp[P1].gp, 200) and near(gp[P2].gp, ns.Prices.ForOutcome(settings, 200, "offSpec")),
        "the GP follows: need the whole price, off-spec its share")
    check(#ns.Rulesets.TemporaryAwards(guild) == 2, "still temporary")
    check(ns.Rulesets.FixAwards(guild, rules, 12345, T0 + 7, OFFICER) == 0, "nothing to change twice")

    -- Confirmed: the awards get the price, confirmed, and leave the list.
    ns.Rulesets.SetItemPrice(guild, rules, 12345, 250, T0 + 8, OFFICER)
    _, set = ns.Prices.ItemPrice(ns.Rulesets.All(guild)[rules], 12345)
    check(set.gp == 250 and not set.temporary, "the price confirmed")
    check(ns.Rulesets.FixAwards(guild, rules, 12345, T0 + 8, OFFICER) == 2, "both awards confirmed")
    check(#ns.Rulesets.TemporaryAwards(guild) == 0, "no award at a temporary price left")
    check(near(ns.Standings.Balances(guild, main)[P1].gp, 250), "the confirmed price")
    local loot = ns.Ledger.Amends(guild, main)
    check(loot[need].confirmed and loot[need].amount == 250, "the amend says so")

    -- Its confirmation undone: temporary again, at the price before.
    ns.Ledger.Revert(guild, select(2, ns.Ledger.Amends(guild, main))[need], T0 + 9, OFFICER)
    awards = ns.Rulesets.TemporaryAwards(guild)
    check(#awards == 1 and awards[1].id == need and awards[1].amount == 200, "undone: temporary again, at 200")

    -- Set again at the same price, but confirmed: one entry, the flag alone changed.
    check(ns.Rulesets.SetItemPrice(guild, rules, 12345, 120, T0 + 10, OFFICER, true), "temporary again")
    local before = #ns.Ledger.Entries(guild, nil)
    ns.Rulesets.SetItemPrice(guild, rules, 12345, 120, T0 + 11, OFFICER)
    _, set = ns.Prices.ItemPrice(ns.Rulesets.All(guild)[rules], 12345)
    check(not set.temporary and #ns.Ledger.Entries(guild, nil) == before + 1, "confirmed at the same price")
    ns.Rulesets.SetItemPrice(guild, rules, 12345, nil, T0 + 12, OFFICER, true)
    check(ns.Prices.ItemPrice(ns.Rulesets.All(guild)[rules], 12345) == nil, "back to the formula, never temporary")
end

-- Standby EP chosen at the start ------------------------------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100, standbyPercent = 50 })
    ns.Rosters.SetStandby(guild, main, P3, true, T0 + 1, OFFICER, T0)
    check(select(2, ns.Sessions.Start(guild, main, here(P1), T0 + 2, P1, T0, true, nil,
        { sessionEP = 100, startBonusEP = 0, standbyEP = 10000 })) == "amount", "a standby EP over 9999 is refused")
    local typed = ns.Sessions.Start(guild, main, here(P1), T0 + 2, P1, T0, true, nil,
        { sessionEP = 200, startBonusEP = 0 })
    check(typed and guild.sessions[typed].standbyEP == 100, "without one typed, the typed session EP × the Standby %")
    ns.Sessions.End(guild, typed, T0 + 3, P1)
    local chosen = ns.Sessions.Start(guild, main, here(P2), T0 + 4, P2, T0, false, nil,
        { sessionEP = 200, startBonusEP = 0, standbyEP = 30 })
    check(chosen and guild.sessions[chosen].standbyEP == 30, "the leader's standby EP for this raid")
    ns.Sessions.Confirm(guild, chosen, P3, T0 + 5, P3, T0)
    check(ns.Sessions.Players(guild, chosen)[P3].earned == 30, "a standby player gets it")
end

-- Standby in two raids of one roster on the same day: EP once ---------------------------------------

local DAY = 24 * 60 * 60

do
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 20, standbyPercent = 80 })
    ns.Rosters.SetStandby(guild, main, P3, true, T0 + 1, OFFICER, T0)
    local first = ns.Sessions.Start(guild, main, here(P1), T0 + 2, P1, T0, true)
    local second = ns.Sessions.Start(guild, main, here(P2), T0 + 3, P2, T0, true)
    assert(first and second)
    check(ns.Sessions.Players(guild, first)[P3].skip == "unconfirmed"
        and ns.Sessions.Players(guild, second)[P3].skip == "unconfirmed", "unconfirmed in both raids")
    check(ns.Sessions.Confirm(guild, first, P3, T0 + 4, P3, T0), "they confirm in the first")
    check(select(2, ns.Sessions.CanConfirm(guild, second, P3, T0)) == "today"
        and select(2, ns.Sessions.Confirm(guild, second, P3, T0 + 4, P3, T0)) == "today",
        "not in the second: once a day")
    check(select(2, ns.Sessions.Reward(guild, second, P3, T0 + 4, P2, T0)) == "today", "nor by its leader")
    check(near(ns.Standings.Balances(guild, main)[P3].ep, 80), "the standby EP, once")

    -- Joining the second raid's group: once a day still, the first's EP stays.
    ns.Sessions.Update(guild, second, here(P2, P3), T0 + 5, P2, T0)
    check(ns.Sessions.Players(guild, second)[P3].earned == 0 and near(ns.Standings.Balances(guild, main)[P3].ep, 80),
        "joining another raid that day gives nothing more")
    -- Joining the first raid's group: their 80 become the session EP.
    ns.Sessions.Update(guild, first, here(P1, P3), T0 + 6, P1, T0)
    check(ns.Sessions.Players(guild, first)[P3].earned == 100 and near(ns.Standings.Balances(guild, main)[P3].ep, 100),
        "joining the raid they were confirmed in replaces the standby EP")

    -- The next day, a new day: on the list again, they get EP again.
    ns.Rosters.SetStandby(guild, main, P3, true, T0 + DAY, OFFICER, T0 + DAY)
    local third = ns.Sessions.Start(guild, main, here(P4), T0 + DAY + 1, P4, T0 + DAY, true)
    check(third and ns.Sessions.Confirm(guild, third, P3, T0 + DAY + 2, P3, T0 + DAY), "the next day, again")

    -- Two raids unconfirmed, confirmed from the account: the oldest only.
    local guild2, main2 = fresh({ sessionEP = 100, standbyPercent = 50 })
    ns.Rosters.SetStandby(guild2, main2, P3, true, T0 + 1, OFFICER, T0)
    local a = ns.Sessions.Start(guild2, main2, here(P1), T0 + 2, P1, T0, true)
    local b = ns.Sessions.Start(guild2, main2, here(P2), T0 + 3, P2, T0, true)
    assert(a and b)
    local confirmed = 0
    for _, part in ipairs(ns.Sessions.StandbyParts(guild2)) do
        if ns.Sessions.Confirm(guild2, part.session, part.guid, T0 + 4, P3, T0) then
            confirmed = confirmed + 1
            check(part.session == a, "the oldest raid first")
        end
    end
    check(confirmed == 1 and near(ns.Standings.Balances(guild2, main2)[P3].ep, 50), "confirming all gives the EP once")
end

-- Undoing a whole session ------------------------------------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 20 })
    local before = ns.Ledger.AwardEP(guild, main, { P1 }, 30, "correction", T0 + 1, OFFICER)
    local id = ns.Sessions.Start(guild, main, here(P1, P2), T0 + 2, P1, T0, true)
    assert(id and before)
    local award = ns.Ledger.Award(guild, main, P2, "[Sword]", "need", 50, T0 + 3, P1, { session = id })
    local part
    for entryId, entry in pairs(guild.entries) do
        if entry.session == id and entry.players and entry.players[1] == P1 and entry.kind == "ep" then part = entryId end
    end
    local single = ns.Ledger.Revert(guild, part, T0 + 4, OFFICER)
    local start = guild.sessions[id].start
    check(guild.entries[start] and ns.Ledger.IsSessionStart(guild.entries[start]), "a session knows its start entry")
    check(ns.Ledger.LastByAuthor(guild, main, P1) == award, "the leader's last entry to undo is never the start")

    local undo = ns.Ledger.Revert(guild, start, T0 + 5, OFFICER)
    local balances = ns.Standings.Balances(guild, main)
    check(undo and near(balances[P1].ep, 30) and (balances[P2] == nil or (near(balances[P2].ep, 0)
        and near(balances[P2].gp, 0))), "undoing its start takes back the whole session: its EP and its awards")
    local reverted = ns.Ledger.RevertedSet(guild, main)
    check(reverted[award] and not reverted[before] and not reverted[single], "what it named, nothing else, not its undos")
    check(select(2, ns.Ledger.CanRevert(guild, award)) == "reverted", "its entries can't be undone one by one")
    check(ns.Sessions.Open(guild, main)[1] == nil and ns.Sessions.RoleOf(guild, P1, main) == nil
        and ns.Sessions.OpenBy(guild, P1) == nil, "an undone session is over: no role left in it")
    local late = receive(guild, { roster = main, kind = "ep", reason = "session", session = id, players = { P3 },
        amount = 100, unique = "session:" .. id, time = T0 + 6, author = P1, parents = {} })
    check(ns.Ledger.RevertedSet(guild, main)[late] and ns.Standings.Balances(guild, main)[P3] == nil,
        "an entry of it received later doesn't count either")

    check(ns.Ledger.CanRevert(guild, undo), "the session's undo can be undone")
    ns.Ledger.Revert(guild, undo, T0 + 7, OFFICER)
    balances = ns.Standings.Balances(guild, main)
    check(near(balances[P1].ep, 30) and near(balances[P2].ep, 120) and near(balances[P2].gp, 50)
        and near(balances[P3].ep, 100), "redone, the session counts again, but the entry undone on its own")
    check(ns.Sessions.Open(guild, main)[1] == id, "and it is open again")
end

-- Amends -----------------------------------------------------------------------------------------

do
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 20, decayPercent = 50 })
    local id = ns.Sessions.Start(guild, main, { { guid = P1, online = false, inZone = true } }, T0 + 1, OFFICER, T0, true)
    assert(id)
    local part = ns.Sessions.Players(guild, id)[P1].entry
    ns.Ledger.Decay(guild, main, 50, T0 + 2, OFFICER)
    -- Amended after the decay, in the part's place: decayed as if it had been right from the start.
    local first = ns.Ledger.Amend(guild, part, { amount = 100 }, T0 + 3, OFFICER)
    check(first ~= nil and near(ns.Standings.Balances(guild, main)[P1].ep, 50), "an amend takes the entry's place in the replay")
    check(select(2, ns.Ledger.Amend(guild, part, { amount = 100 }, T0 + 4, OFFICER)) == "unchanged", "an amend that changes nothing is refused")
    local second = ns.Ledger.Amend(guild, part, { amount = 100, bonus = 20 }, T0 + 5, OFFICER)
    assert(first and second)
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 60), "the last amend counts")
    check(guild.entries[first].session == id, "an amend names its entry's session")

    -- Only what is in effect can be undone: the last amend, not the one it replaces, nor the entry they amend.
    check(select(2, ns.Ledger.Revert(guild, part, T0 + 6, OFFICER)) == "amended", "an amended entry can't be undone")
    check(select(2, ns.Ledger.Revert(guild, first, T0 + 6, OFFICER)) == "superseded", "a replaced amend can't be undone")
    check(ns.Ledger.LastByAuthor(guild, main, OFFICER) == second, "the author's last entry to undo is the amend that counts")
    local undoSecond = ns.Ledger.Revert(guild, second, T0 + 6, OFFICER)
    assert(undoSecond)
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 50), "undoing the last amend brings the one before back")
    check(guild.entries[undoSecond].session == id, "an undo names its entry's session")

    check(ns.Ledger.CanRevert(guild, first) and ns.Ledger.CanRevert(guild, undoSecond),
        "then the amend in effect can be undone, and the undo given back")
    check(select(2, ns.Ledger.Revert(guild, part, T0 + 6, OFFICER)) == "amended", "the entry still can't")

    -- Amended again: the new amend drops the redo, for good.
    local third = ns.Ledger.Amend(guild, part, { amount = 200 }, T0 + 7, OFFICER)
    assert(third)
    check(select(2, ns.Ledger.Revert(guild, undoSecond, T0 + 8, OFFICER)) == "superseded",
        "an undo can't give back an amend a later one replaces")
    local undoThird = ns.Ledger.Revert(guild, third, T0 + 8, OFFICER)
    assert(undoThird)
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 50), "undoing it brings the first back")
    check(select(2, ns.Ledger.CanRevert(guild, undoSecond)) == "superseded", "only the chain's last undo can be given back")
    local redoThird = ns.Ledger.Revert(guild, undoThird, T0 + 9, OFFICER)
    check(redoThird ~= nil and near(ns.Standings.Balances(guild, main)[P1].ep, 100), "the last undo given back")
    assert(redoThird)
    check(select(2, ns.Ledger.CanRevert(guild, redoThird)) == "superseded" and ns.Ledger.CanRevert(guild, third),
        "a redo is undone through the amend it gave back, not itself")

    -- Undone step by step, then given back step by step, like an editor's undo and redo.
    local undoThirdAgain = ns.Ledger.Revert(guild, third, T0 + 10, OFFICER)
    local undoFirst = ns.Ledger.Revert(guild, first, T0 + 11, OFFICER)
    check(undoThirdAgain ~= nil and undoFirst ~= nil and near(ns.Standings.Balances(guild, main)[P1].ep, 0),
        "the amends undone one by one")
    assert(undoThirdAgain and undoFirst)
    check(select(2, ns.Ledger.CanRevert(guild, undoThirdAgain)) == "superseded", "an older undo can't be given back")
    local undoPart = ns.Ledger.Revert(guild, part, T0 + 12, OFFICER)
    check(undoPart ~= nil and ns.Standings.Balances(guild, main)[P1] == nil, "then the entry")
    assert(undoPart)
    check(select(2, ns.Ledger.Amend(guild, part, { amount = 10 }, T0 + 12, OFFICER)) == "reverted", "an undone entry can't be amended")
    local last = ns.Ledger.LastByAuthor(guild, main, OFFICER)
    check(last ~= nil and guild.entries[last].kind == "decay", "the author's last entry to undo is never an undo")
    check(ns.Ledger.Revert(guild, undoPart, T0 + 13, OFFICER) ~= nil and ns.Ledger.CanRevert(guild, undoFirst)
        and not ns.Ledger.CanRevert(guild, undoThirdAgain), "the entry given back, the next redo is the first amend's")
    check(ns.Ledger.Revert(guild, undoFirst, T0 + 14, OFFICER) ~= nil and near(ns.Standings.Balances(guild, main)[P1].ep, 50),
        "which gives it back")
    local correction = ns.Ledger.Correct(guild, main, { P1, P2 }, "ep", 10, T0 + 8, OFFICER)
    check(select(2, ns.Ledger.Amend(guild, correction, { amount = 20 }, T0 + 9, OFFICER)) == "kind",
        "an entry for several players can't be amended")
    check(select(2, ns.Ledger.Amend(guild, "nope", { amount = 1 }, T0 + 9, OFFICER)) == "missing", "a missing entry can't be amended")
end

-- An award amended: its winner, outcome, GP and use, still in its raid ---------------------------

do
    local guild, main = fresh({ sessionEP = 100 })
    local helm = "|cffa335ee|Hitem:16921::::|h[Halo of Transcendence]|h|r"
    local cloak = "|cffa335ee|Hitem:17102::::|h[Cloak of the Shrouded Mists]|h|r"
    local id = ns.Sessions.Start(guild, main, here(P1, P2, P3), T0 + 1, OFFICER, T0, true)
    assert(id)
    local award = ns.Ledger.Award(guild, main, P1, helm, "need", 100, T0 + 2, OFFICER, { session = id, use = "tank" })
    local later = ns.Ledger.Award(guild, main, P3, cloak, "greed", 10, T0 + 3, OFFICER, { session = id })
    assert(award and later)
    ns.Sessions.End(guild, id, T0 + 4, OFFICER)

    -- After the raid: to another winner, off-spec.
    local edit = ns.Ledger.Amend(guild, award, { player = P2, outcome = "offSpec", amount = 50 }, T0 + 5, OFFICER)
    assert(edit)
    local b = ns.Standings.Balances(guild, main)
    check(near(b[P1].gp, 0) and near(b[P2].gp, 50), "the GP goes to the new winner, at the new price")
    check(guild.entries[edit].session == id and guild.entries[edit].use == nil,
        "the amend keeps the raid, and holds the use given, none here")
    local loot = ns.Sessions.Loot(guild, id)
    check(#loot == 3 and loot[1].id == award and loot[1].changed and loot[1].entry.players[1] == P1
        and loot[1].amount == 100 and not loot[1].undone,
        "the raid lists the award as it was first, changed")
    check(loot[2].id == award and not loot[2].changed and loot[2].entry.players[1] == P2
        and loot[2].entry.outcome == "offSpec" and loot[2].amount == 50 and not loot[2].undone and loot[3].id == later,
        "then as amended, in its place")
    check(#ns.Standings.Loot(guild, P2) == 1 and #ns.Standings.Loot(guild, P1) == 0,
        "the item is on the new winner's card, no longer on the first one's")
    check(ns.Sessions.Players(guild, id)[P2].entry ~= award, "an award is no session part")
    check(select(2, ns.Ledger.Amend(guild, award, { player = P2, outcome = "offSpec", amount = 50 }, T0 + 6, OFFICER))
        == "unchanged", "an amend that changes nothing is refused")
    check(select(2, ns.Ledger.Amend(guild, award, { outcome = "need" }, T0 + 6, OFFICER)) == "amount",
        "need without GP is refused")
    check(select(2, ns.Ledger.Amend(guild, award, { outcome = "nope" }, T0 + 6, OFFICER)) == "outcome",
        "an unknown outcome is refused")

    -- To the bank: no GP, written as 0 for the clients that read the GP alone.
    local bank = ns.Ledger.Amend(guild, award, { outcome = "bank" }, T0 + 7, OFFICER)
    assert(bank)
    check(guild.entries[bank].amount == 0 and guild.entries[bank].players[1] == P2, "the winner kept, 0 GP written")
    loot = ns.Sessions.Loot(guild, id)
    check(near(ns.Standings.Balances(guild, main)[P2].gp, 0) and #loot == 4 and loot[1].changed and loot[2].changed
        and loot[2].entry.outcome == "offSpec" and not loot[3].changed and loot[3].amount == nil,
        "the bank charges nothing; each version before it listed, changed")
    check(ns.Ledger.Amended(guild.entries[award], guild.entries[bank]).kind == "loot", "read as a loot entry")
    local now, step, before = ns.Ledger.AwardNow(guild, award)
    check(now and now.outcome == "bank" and now.players[1] == P2 and step == bank and before
        and before.outcome == "offSpec" and before.amount == 50,
        "as it stands: banked; an undo takes back the bank amend, back to off-spec")
    check(ns.Ledger.LastAward(guild, main) == later, "an amend isn't the last award")
    now, step, before = ns.Ledger.AwardNow(guild, later)
    check(now == guild.entries[later] and step == later and before == nil, "an award never amended: itself")

    -- Undone: the amend before counts again; then the first award once both are undone.
    check(select(2, ns.Ledger.Revert(guild, award, T0 + 8, OFFICER)) == "amended", "the award can't be undone under its amends")
    ns.Ledger.Revert(guild, bank, T0 + 8, OFFICER)
    check(near(ns.Standings.Balances(guild, main)[P2].gp, 50), "undoing the last amend brings the one before back")
    ns.Ledger.Revert(guild, edit, T0 + 9, OFFICER)
    b = ns.Standings.Balances(guild, main)
    loot = ns.Sessions.Loot(guild, id)
    check(near(b[P1].gp, 100) and near(b[P2].gp, 0) and #loot == 2 and loot[1].entry.use == "tank"
        and not loot[1].changed, "and the award as it was, its undone changes no longer listed")
    now, step = ns.Ledger.AwardNow(guild, award)
    check(now == guild.entries[award] and step == award, "its amends undone: the award itself")
    ns.Ledger.Revert(guild, award, T0 + 9, OFFICER)
    check(ns.Ledger.AwardNow(guild, award) == nil, "undone: nothing")

    -- A bank award amended to need charges GP.
    local given = ns.Ledger.Award(guild, main, P3, helm, "bank", nil, T0 + 10, OFFICER, { session = id })
    assert(given)
    ns.Ledger.Amend(guild, given, { outcome = "need", amount = 80 }, T0 + 11, OFFICER)
    check(near(ns.Standings.Balances(guild, main)[P3].gp, 90), "a bank award amended to need charges its GP")
end

-- An award at a temporary price, amended: it keeps following the price -----------------------------

do
    local guild, main = fresh()
    local token = "|cffa335ee|Hitem:12345::::|h[Token]|h|r"
    local rules = ns.Rulesets.DEFAULT
    ns.Rulesets.SetItemPrice(guild, rules, 12345, 120, T0 + 1, OFFICER, true)
    local award = ns.Ledger.Award(guild, main, P1, token, "need", 120, T0 + 2, OFFICER, { temporary = true })
    assert(award)
    ns.Ledger.Amend(guild, award, { player = P2, outcome = "need", amount = 120 }, T0 + 3, OFFICER)
    local awards = ns.Rulesets.TemporaryAwards(guild)
    check(#awards == 1 and awards[1].player == P2, "still at a temporary price, for its new winner")
    ns.Rulesets.SetItemPrice(guild, rules, 12345, 200, T0 + 4, OFFICER)
    check(ns.Rulesets.FixAwards(guild, rules, 12345, T0 + 4, OFFICER) == 1, "confirmed")
    local b = ns.Standings.Balances(guild, main)
    check(near(b[P2].gp, 200) and near(b[P1] and b[P1].gp or 0, 0), "the price confirmed keeps the new winner")
    check(#ns.Rulesets.TemporaryAwards(guild) == 0, "no longer temporary")
    -- Amended again: still confirmed.
    ns.Ledger.Amend(guild, award, { outcome = "offSpec", amount = 100 }, T0 + 5, OFFICER)
    check(#ns.Rulesets.TemporaryAwards(guild) == 0, "an amend keeps the price confirmed")

    -- An amend that only brought the GP to the price (0.6): the award's winner and outcome kept.
    local old = ns.Ledger.Award(guild, main, P3, token, "need", 120, T0 + 6, OFFICER, { temporary = true })
    assert(old)
    local fields = ns.Ledger.AwardValues(guild.entries[old], { amount = 150, confirmed = true })
    check(fields.player == P3 and fields.outcome == "need" and fields.amount == 150 and not fields.temporary,
        "an amend of the GP alone keeps the winner and outcome")
end

-- The chain -------------------------------------------------------------------------------------

do
    local guild = ns.Store.NewGuild()
    local main = ns.Rosters.Create(guild, "Main", T0, OFFICER)
    local creation = ns.Ledger.Order(guild)[1]
    check(creation == ns.Canonical.Id(guild.entries[creation]), "an entry's ID is the hash of its content")
    check(guild.entries[creation].parents == nil, "the first entry has no parents")
    local award = ns.Ledger.AwardEP(guild, main, { P1 }, 10, "correction", T0, OFFICER)
    check(#guild.entries[award].parents == 1 and guild.entries[award].parents[1] == creation, "the next one names it")

    -- The same second, another author: the session still starts after the roster it is on.
    local other = ns.Rosters.Create(guild, "Other", T0 + 9, OFFICER)
    local session = ns.Sessions.Start(guild, other, here(P2), T0 + 9, P1, T0, true)
    check(session ~= nil and guild.sessions[session] ~= nil, "a session started the second its roster was made")
    -- A clock behind: written after what it saw, it is replayed after it.
    ns.Ledger.AwardEP(guild, main, { P1 }, 5, "correction", T0 - 100, OTHER)
    check(near(ns.Standings.Balances(guild, main)[P1].ep, 15), "an entry with an earlier time still comes after its parents")
    local order = ns.Ledger.Order(guild)
    local lastOfMain
    for _, id in ipairs(order) do
        if guild.entries[id].roster == main then lastOfMain = id end
    end
    check(guild.entries[lastOfMain].time == T0 - 100, "it comes last in its roster's chain")

    -- Another client holding the same entries, received in another order: the same order, the same rosters.
    local copy = ns.Store.NewGuild()
    for i = #order, 1, -1 do receive(copy, guild.entries[order[i]]) end
    local same = #ns.Ledger.Order(copy) == #order
    for i, id in ipairs(ns.Ledger.Order(copy)) do same = same and id == order[i] end
    check(same and copy.rosters[other] ~= nil and copy.sessions[session] ~= nil, "the same entries give the same order anywhere")
    check(select(2, ns.Ledger.Receive(copy, guild.entries[award])) == false, "an entry held already is received once")
    check(ns.Ledger.Receive(copy, { kind = "ep" }) == nil, "what isn't an entry is refused")
    check(ns.Ledger.Receive(copy, { kind = "ep", time = T0, author = OTHER }, "0123") == nil,
        "an entry whose content doesn't hash to the ID it came with is refused")

    -- Written apart on both clients: a branch, then the next entry joins it.
    local mine = ns.Ledger.AwardEP(guild, main, { P1 }, 1, "correction", T0 + 20, OFFICER)
    local theirs = ns.Ledger.AwardEP(copy, main, { P1 }, 2, "correction", T0 + 10, OTHER)
    receive(guild, copy.entries[theirs])
    check(#ns.Ledger.Heads(guild, main) == 2, "two heads: a branch")
    order = {}
    for _, id in ipairs(ns.Ledger.Order(guild)) do
        if guild.entries[id].roster == main then order[#order + 1] = id end
    end
    check(order[#order] == mine and order[#order - 1] == theirs, "entries written apart, by time")
    local join = ns.Ledger.AwardEP(guild, main, { P1 }, 3, "correction", T0 + 30, OFFICER)
    check(#guild.entries[join].parents == 2 and #ns.Ledger.Heads(guild, main) == 1, "the next entry joins the branch")
    check(ns.Ledger.Heads(guild, other)[1] ~= nil and #ns.Ledger.Heads(guild) == 2,
        "each roster has its own chain: one head each here")
    for _, parent in ipairs(guild.entries[join].parents) do
        check(guild.entries[parent].roster == main, "an entry's parents are of its own roster's chain")
    end
end

-- Signatures ------------------------------------------------------------------------------------

do
    -- The account's key, as Keys.Ensure makes it at login.
    local seed = ("\7"):rep(32)
    ns.data = { key = { seed = ns.Crypto.ToHex(seed), public = ns.Crypto.ToHex(ns.Crypto.Ed25519.PublicKey(seed)) } }
    local guild, main = fresh()
    local id = ns.Ledger.AwardEP(guild, main, { P1 }, 10, "correction", T0 + 1, OFFICER)
    local entry = guild.entries[id]
    check(entry.pubkey == ns.data.key.public and entry.sig == nil, "an entry carries the account's key, not signed yet")
    check(not ns.Canonical.Verify(entry), "an entry not signed doesn't check")
    ns.Keys.SignEntry(entry)
    check(#entry.sig == 128 and ns.Canonical.Verify(entry), "signed, it checks with its key")
    check(ns.Canonical.Id(entry) == id, "its signature leaves its ID")
    entry.amount = 11
    check(not ns.Canonical.Verify(entry), "a changed entry no longer checks")
    entry.amount = 10
    local pubkey = entry.pubkey
    entry.pubkey = ns.Crypto.ToHex(ns.Crypto.Ed25519.PublicKey(("\8"):rep(32)))
    check(not ns.Canonical.Verify(entry) and ns.Canonical.Id(entry) ~= id, "another key: it doesn't check, and is another entry")
    entry.pubkey = pubkey
    check(ns.Rosters.SetSetting(guild, main, "minEP", 5, T0 + 2, OFFICER) and guild.rosters[main].settings.minEP == 5,
        "a setting's entry keeps its own key beside the account's")

    -- Every entry received counts at once; its signature is checked afterwards.
    local order = ns.Ledger.Order(guild)
    check(not ns.Ledger.Shareable(guild.entries[order[1]]), "an entry not signed yet isn't shared")
    for _, entryId in ipairs(order) do
        ns.Keys.SignEntry(guild.entries[entryId])
        ns.Ledger.MarkChecked(guild, entryId)
    end
    check(ns.Ledger.Shareable(guild.entries[order[1]]) and not ns.Ledger.ToCheck(guild, order[1]),
        "signed here: shared, nothing to check")
    local other = ns.Store.NewGuild()
    for _, entryId in ipairs(order) do ns.Ledger.Receive(other, guild.entries[entryId], entryId) end
    check(other.rosters[main] and other.rosters[main].settings.minEP == 5, "received, the entries count at once")
    check(ns.Ledger.ToCheck(other, order[1]) and ns.Ledger.ToCheck(other, order[#order]), "their signatures still to check")
    -- Checked newest first: the order doesn't matter.
    for i = #order, 1, -1 do check(ns.Ledger.Confirm(other, order[i]) == true, "a good signature: checked " .. i) end
    check(not ns.Ledger.ToCheck(other, order[1]) and ns.Ledger.Confirm(other, order[1]) == nil, "nothing left to check")

    -- A bad signature: removed, refused from then on, the same everywhere.
    local forged = ns.Ledger.AwardEP(guild, main, { P1 }, 500, "correction", T0 + 3, OFFICER)
    local copy = {}
    for k, v in pairs(guild.entries[forged]) do copy[k] = v end
    copy.sig = ("0"):rep(128)
    local last = ns.Ledger.AwardEP(guild, main, { P1 }, 1, "correction", T0 + 4, OFFICER)
    ns.Ledger.Receive(other, copy, forged)
    ns.Ledger.Receive(other, guild.entries[last], last)
    check(near(ns.Standings.Balances(other, main)[P1].ep, ns.Standings.Balances(guild, main)[P1].ep), "it counts until checked")
    check(ns.Ledger.Confirm(other, forged) == false and not other.entries[forged] and other.rejected[forged],
        "a bad signature is rejected")
    ns.Ledger.Settle(other)
    check(near(ns.Standings.Balances(other, main)[P1].ep, ns.Standings.Balances(guild, main)[P1].ep - 500),
        "and no longer counts")
    check(other.entries[last] ~= nil, "the entries naming it stay")
    check(ns.Ledger.Missing(other)[1] == nil, "a rejected entry isn't asked for")
    check(ns.Ledger.Receive(other, guild.entries[forged], forged) and not other.entries[forged], "nor taken again")
    check(ns.Sync.MayHold(ns.Sync.Filter(other), forged), "and the filter keeps it from being sent again")

    -- The account's own entries, still to sign: neither shared nor checked.
    local mine = ns.Ledger.AwardEP(guild, main, { P1 }, 2, "correction", T0 + 5, OFFICER)
    check(not ns.Ledger.Shareable(guild.entries[mine]) and not ns.Ledger.ToCheck(guild, mine)
        and ns.Ledger.Confirm(guild, mine) == nil and guild.entries[mine], "an entry not signed yet is neither sent nor rejected")
    ns.data = nil
end

-- Keys and endorsements --------------------------------------------------------------------------

do
    local Registry = ns.Registry
    local function keyOf(byte)
        local seed = byte:rep(32)
        return { seed = ns.Crypto.ToHex(seed), public = ns.Crypto.ToHex(ns.Crypto.Ed25519.PublicKey(seed)) }
    end
    -- Three accounts: a player's (P1, rank 5), an officer's (rank 1), a witness's (OTHER, rank 5). Ranks 0 to 2 manage
    -- the rosters by default.
    local owner, officer, witness = keyOf("\1"), keyOf("\2"), keyOf("\3")
    local function as(key) ns.data = { key = key } end
    local function signAll(guild)
        for _, id in ipairs(ns.Ledger.Order(guild)) do
            local entry = guild.entries[id]
            if not entry.sig then
                as(entry.pubkey == owner.public and owner or entry.pubkey == officer.public and officer or witness)
                ns.Keys.SignEntry(entry)
            end
        end
    end

    -- The root: the first key entry of an officer, with no endorsement.
    as(witness)
    local guild = fresh()
    check(Registry.Record(guild, OTHER, witness.public) == nil, "no key registered at first")
    local early = Registry.Write(guild, "club:1", nil, 5, T0 + 1, OTHER)
    check(guild.root == nil and Registry.Record(guild, OTHER, witness.public).entries[1] == early,
        "a key entry registers its author's key, but a rank that doesn't manage the rosters can't be the root")
    check(ns.State.IsChange(guild.entries[early]) and select(2, ns.Ledger.CanRevert(guild, early)) == "change",
        "a key entry can't be undone")
    as(officer)
    local rootId = Registry.Write(guild, "club:1", nil, 1, T0 + 2, OFFICER)
    local rootRecord = Registry.Record(guild, OFFICER, officer.public)
    check(guild.root == rootId and rootRecord.root and not rootRecord.full, "an officer's first key entry is the root")
    check(not Registry.Wrote(guild, P1, owner.public), "a player who wrote nothing needs no key entry")
    as(owner)
    ns.Ledger.AwardEP(guild, next(guild.rosters), { P2 }, 5, "correction", T0 + 3, P1)
    check(Registry.Wrote(guild, P1, owner.public) and not Registry.Wrote(guild, OTHER, witness.public),
        "a player who wrote an entry needs one; a key entry alone doesn't count")

    -- Endorsements: the officer's, then the witness's, which covers it.
    as(officer)
    local byOfficer = Registry.Endorse("club:1", P1, owner.public, OFFICER, 1)
    check(Registry.Checks("club:1", P1, owner.public, byOfficer), "an officer's endorsement checks")
    check(not Registry.Checks("club:1", P2, owner.public, byOfficer) and not Registry.Checks("club:2", P1, owner.public,
        byOfficer), "not for another character, nor in another guild")
    as(witness)
    local byWitness = Registry.Endorse("club:1", P1, owner.public, OTHER, 5, byOfficer)
    check(Registry.Checks("club:1", P1, owner.public, byWitness), "a witness's endorsement checks, the officer's inside")
    local claimed = { by = byWitness.by, rank = byWitness.rank, pubkey = byWitness.pubkey, sig = byWitness.sig,
        officer = { by = byOfficer.by, rank = 0, pubkey = byOfficer.pubkey, sig = byOfficer.sig } }
    check(not Registry.Checks("club:1", P1, owner.public, claimed), "another rank for the officer doesn't check")

    -- Full: an officer witnessed by another player, an officer or not, neither of them the owner.
    local function full(author, e) return Registry.IsFull(guild, author, { e }) end
    check(full(P1, byWitness), "an officer's endorsement witnessed by a player who isn't one: fully endorsed")
    check(not full(P1, byOfficer), "an officer's alone isn't")
    check(not full(OTHER, byWitness) and not full(OFFICER, byWitness), "nor endorsed by its owner")
    check(full(P1, { by = OTHER, rank = 1, pubkey = byWitness.pubkey, sig = byWitness.sig, officer = byOfficer }),
        "witnessed by another officer: fully endorsed too")
    -- Three keys: an account's characters share one, so an alt can't witness.
    local function sharing(witnessKey, officerKey)
        return { by = OTHER, rank = 5, pubkey = witnessKey, sig = byWitness.sig,
            officer = { by = OFFICER, rank = 1, pubkey = officerKey, sig = byOfficer.sig } }
    end
    check(Registry.IsFull(guild, P1, { sharing(witness.public, officer.public) }, owner.public), "three keys: full")
    check(not Registry.IsFull(guild, P1, { sharing(officer.public, officer.public) }, owner.public),
        "not witnessed by a character of the officer's account")
    check(not Registry.IsFull(guild, P1, { sharing(owner.public, officer.public) }, owner.public),
        "nor by one of the endorsed character's account")
    check(not Registry.IsFull(guild, P1, { sharing(witness.public, owner.public) }, owner.public),
        "nor endorsed by an officer of their own account")
    check(not full(P1, { by = OFFICER, rank = 5, pubkey = byWitness.pubkey, sig = byWitness.sig, officer = byOfficer }),
        "nor witnessed by the officer themselves")

    as(owner)
    local keyId = Registry.Write(guild, "club:1", { byWitness }, 5, T0 + 4, P1)
    local record = Registry.Record(guild, P1, owner.public)
    check(record.full == keyId and record.entries[1] == keyId and not record.root, "the owner's key entry registers it fully")
    check(Registry.Verify(guild.entries[keyId], "club:1") and not Registry.Verify(guild.entries[keyId], "club:2"),
        "its endorsements check, for its own guild only")

    -- Received elsewhere: the same registry; a forged endorsement rejects the whole key entry.
    local forged = Registry.Write(guild, "club:1", { claimed }, 5, T0 + 5, P1)
    signAll(guild)
    local other = ns.Store.NewGuild()
    for _, id in ipairs(ns.Ledger.Order(guild)) do ns.Ledger.Receive(other, guild.entries[id], id) end
    check(other.root == rootId and Registry.Record(other, P1, owner.public).full == keyId, "the same registry anywhere")
    check(ns.Ledger.Confirm(other, keyId) == true, "a key entry whose endorsements check is confirmed")
    check(ns.Ledger.Confirm(other, forged) == false and other.rejected[forged], "one with a forged endorsement is rejected")
    ns.Ledger.Settle(other)
    check(#Registry.Record(other, P1, owner.public).entries == 1, "and registers nothing")

    -- Officers as the permissions stand at that point of the chain.
    as(officer)
    assert(ns.Permissions.Set(guild, "rosters", 0, T0 + 6, OFFICER, 0))
    as(owner)
    local after = Registry.Write(guild, "club:2", { byWitness }, 5, T0 + 7, P3)
    check(Registry.Record(guild, P3, owner.public).full == nil,
        "once rank 1 no longer manages the rosters, its endorsement doesn't make a key fully endorsed")
    ns.State.Rebuild(guild)
    check(Registry.Record(guild, P1, owner.public).full == keyId and Registry.Record(guild, P3, owner.public).full == nil
        and guild.entries[after], "but a key endorsed before stays so")

    -- What a key needs next.
    as(officer)
    local g = fresh()
    local plan = Registry.Plan(g, OFFICER, officer.public, {}, 1)
    check(plan.write and #plan.write == 0, "an officer who wrote an entry registers at once, with no endorsement at hand")
    Registry.Write(g, "club:1", plan.write, 1, T0 + 10, OFFICER)
    check(g.root and Registry.Plan(g, OFFICER, officer.public, {}, 1).ask == "officer",
        "then asks another officer, for the full key entry")
    plan = Registry.Plan(g, P1, owner.public, {}, 5)
    check(plan.ask == "officer" and not plan.anyone and not plan.write, "a key not used yet: an officer is asked")
    as(owner)
    ns.Ledger.AwardEP(g, next(g.rosters), { P2 }, 5, "correction", T0 + 11, P1)
    plan = Registry.Plan(g, P1, owner.public, {}, 5)
    check(plan.ask == "officer" and plan.anyone, "used: any member will do when no officer can be asked")
    local held = {}
    Registry.Hold(held, byOfficer)
    Registry.Hold(held, byOfficer)
    check(#held == 1, "an endorser's endorsement is held once")
    plan = Registry.Plan(g, P1, owner.public, held, 5)
    check(plan.ask == "witness" and plan.officer == byOfficer, "an officer's held: a witness is asked for it")
    as(witness)
    local plain = Registry.Endorse("club:1", P1, owner.public, OTHER, 5)
    Registry.Hold(held, plain)
    check(Registry.Endorsers(held, P1) == 2, "two endorsers")
    plan = Registry.Plan(g, P1, owner.public, held, 5)
    check(plan.write and #plan.write == 2, "a key used and not registered, two endorsers: a provisional key entry")
    as(owner)
    Registry.Write(g, "club:1", plan.write, 5, T0 + 12, P1)
    check(Registry.Plan(g, P1, owner.public, held, 5).ask == "witness", "after it, still a witness for the officer's")
    Registry.Hold(held, byWitness)
    check(#held == 3 and Registry.Endorsers(held, P1) == 2, "a witness's held beside the same player's plain one")
    plan = Registry.Plan(g, P1, owner.public, held, 5)
    check(plan.write and #plan.write == 1 and plan.write[1] == byWitness, "the witness's: the full key entry")
    Registry.Write(g, "club:1", plan.write, 5, T0 + 13, P1)
    local done = Registry.Record(g, P1, owner.public)
    check(#done.entries == 2 and done.full, "fully endorsed by its second key entry")
    check(next(Registry.Plan(g, P1, owner.public, held, 5)) == nil, "then nothing more")
    Registry.Write(g, "club:1", { plain }, 5, T0 + 14, P4)
    Registry.Write(g, "club:1", { plain }, 5, T0 + 15, P4)
    check(next(Registry.Plan(g, P4, owner.public, held, 5)) == nil, "nor after two key entries, even not full")

    -- An entry's standing, from the ledger alone.
    local roster = next(g.rosters)
    as(owner)
    local mine = ns.Ledger.AwardEP(g, roster, { P2 }, 1, "correction", T0 + 20, P1)
    check(Registry.Status(g, g.entries[mine]) == "confirmed", "signed with its author's registered key: confirmed")
    local fresh2 = ns.Ledger.AwardEP(g, roster, { P2 }, 1, "correction", T0 + 21, P2)
    check(Registry.Status(g, g.entries[fresh2]) == "unconfirmed", "its author with no key registered: not confirmed yet")
    check(Registry.Status(g, g.entries[done.full]) == "confirmed", "a key entry: confirmed")
    as(witness)
    local odd = ns.Ledger.AwardEP(g, roster, { P2 }, 100, "correction", T0 + 22, P1)
    check(Registry.Status(g, g.entries[odd]) == "conflict", "another key than its author's registered one: a conflict")
    check(Registry.Conflicts(g)[P1][witness.public] == 1 and Registry.Conflicts(g)[P2] == nil,
        "conflicts counted by author and key; not confirmed yet isn't one")
    check(Registry.OtherKeys(g, P1, owner.public)[witness.public] == 1 and next(Registry.OtherKeys(g, P2, owner.public)) == nil,
        "the author's own client finds the entries under their name signed with another key")
    as(officer)
    local undo = ns.Ledger.Revert(g, odd, T0 + 23, OFFICER)
    check(undo and Registry.Conflicts(g)[P1] == nil and Registry.Status(g, g.entries[odd]) == "conflict",
        "undone, a conflict is no longer counted, and still shows")
    as(witness)
    local second = ns.Ledger.AwardEP(g, roster, { P2 }, 2, "correction", T0 + 24, P1)
    Registry.Write(g, "club:1", nil, 5, T0 + 25, P1)
    check(Registry.Status(g, g.entries[second]) == "conflict" and Registry.Status(g, g.entries[odd]) == "conflict",
        "a key entry nobody endorsed, while another key of its author's is endorsed: still a conflict")
    check(Registry.Status(g, g.entries[Registry.Record(g, P1, witness.public).entries[1]]) == "confirmed",
        "the key entry itself stays confirmed: the Audit tab flags its key")
    as(witness)
    Registry.Write(g, "club:1", nil, 5, T0 + 26, P2)
    local p2Second = ns.Ledger.AwardEP(g, roster, { P1 }, 2, "correction", T0 + 27, P2)
    check(Registry.Status(g, g.entries[p2Second]) == "confirmed",
        "a key nobody endorsed, its author having no endorsed key: confirmed, as before")
    check(Registry.Vouched(g, P1, owner.public) and Registry.Vouched(g, OFFICER, officer.public)
        and not Registry.Vouched(g, P1, witness.public) and not Registry.Vouched(g, P2, owner.public),
        "the ledger vouches for an endorsed key and the root; not for a key entry nobody endorsed, nor no key entry")
    check(next(Registry.OtherKeys(g, P1, witness.public)) == nil and Registry.OtherKeys(g, P1, owner.public)[witness.public] == 3,
        "the owner's client is told of a key the ledger doesn't vouch for, never of one it does")

    -- The Audit tab's lines.
    as(keyOf("\9"))
    local forgedEP = ns.Ledger.AwardEP(g, roster, { P2 }, 50, "correction", T0 + 30, P1)
    ns.Ledger.Reject(g, fresh2)
    check(type(g.rejected[fresh2]) == "table" and g.rejected[fresh2].author == P2 and g.rejected[fresh2].kind == "ep"
        and g.rejected[fresh2].time == T0 + 21, "a removed entry keeps its author, time and kind for the Audit tab")
    local lines = Registry.Audit(g)
    local function line(kind, test)
        for _, l in ipairs(lines) do
            if l.kind == kind and test(l) then return l end
        end
    end
    local conflict = line("conflict", function(l) return l.id == forgedEP end)
    check(conflict and not conflict.undone and conflict.author == P1, "a conflict is listed by entry")
    local oddLine = line("conflict", function(l) return l.id == odd end)
    check(oddLine and oddLine.undone, "an entry whose key got registered, nobody endorsing it, still is, undone")
    check(line("key", function(l) return l.key == keyOf("\9").public end) == nil, "nor its key, listed by entry instead")
    local rootLine = line("key", function(l) return l.author == OFFICER end)
    check(rootLine and rootLine.record.root and not rootLine.vouched, "the root, not fully endorsed yet, is listed")
    local otherKey = line("key", function(l) return l.author == P1 and l.key == witness.public end)
    check(otherKey and otherKey.vouched and otherKey.count == 0,
        "a key not vouched for while another of its owner's is: flagged, its entries listed as conflicts")
    check(line("key", function(l) return l.author == P1 and l.key == owner.public end) == nil, "a fully endorsed key isn't")
    local removed = line("removed", function(l) return l.id == fresh2 end)
    check(removed and removed.author == P2 and removed.removed.kind == "ep", "a removed entry is listed, with its author")
    check(lines[1].time >= lines[#lines].time and lines[1].id == forgedEP, "newest first")

    -- The other key endorsed (a second computer of the player's): its entries are confirmed, no longer listed.
    as(officer)
    local officerSays = Registry.Endorse("club:1", P1, witness.public, OFFICER, 1)
    as(keyOf("\4"))
    local witnessSays = Registry.Endorse("club:1", P1, witness.public, OTHER, 5, officerSays)
    as(witness)
    Registry.Write(g, "club:1", { witnessSays }, 5, T0 + 40, P1)
    check(Registry.Vouched(g, P1, witness.public) and Registry.Status(g, g.entries[second]) == "confirmed"
        and Registry.Status(g, g.entries[odd]) == "confirmed", "endorsed: everything signed with it is confirmed")
    lines = Registry.Audit(g)
    check(line("conflict", function(l) return l.id == second end) == nil
        and line("key", function(l) return l.author == P1 and l.key == witness.public end) == nil,
        "and neither its entries nor its key are listed any more")
    ns.data = nil
end

-- Witnessed sessions -----------------------------------------------------------------------------

do
    ns.Sessions.Witnessed = realWitnessed
    local Sessions, Registry = ns.Sessions, ns.Registry
    local function keyOf(byte)
        local seed = byte:rep(32)
        return { seed = ns.Crypto.ToHex(seed), public = ns.Crypto.ToHex(ns.Crypto.Ed25519.PublicKey(seed)) }
    end
    -- Three accounts: the leader's (P1), and two others' (P2, P3). P4 plays on P2's account, P5 on the leader's.
    local leaderKey, aKey, bKey = keyOf(""), keyOf(""), keyOf("")
    local function as(key) ns.data = { key = key } end
    local function witness(key, claim, by)
        as(key)
        return Sessions.Witness("club:1", claim, by)
    end
    local guild, main = fresh({ sessionEP = 100, startBonusEP = 0 })
    local function register(key, guid, time)
        as(key)
        Registry.Write(guild, "club:1", nil, 5, time, guid)
    end
    local function sessionEntries()
        local n = 0
        for _, entry in pairs(guild.entries) do
            if entry.kind == "session" then n = n + 1 end
        end
        return n
    end
    register(leaderKey, P1, T0 + 1)
    register(aKey, P2, T0 + 2)
    local claim = { session = ns.Ids.New(P1, T0 + 10), roster = main, change = "start", leader = P1, looter = P2,
        time = T0 + 10 }
    local wA, wB = witness(aKey, claim, P2), witness(bKey, claim, P3)
    local function start(witnesses)
        as(leaderKey)
        return Sessions.Start(guild, main, here(P1, P2, P3), claim.time, P1, T0, true, nil, nil,
            { session = claim.session, looter = claim.looter, witnesses = witnesses })
    end

    check(select(2, start({ wA })) == "witnesses" and sessionEntries() == 0,
        "one witness isn't enough, and the start isn't written")
    check(select(2, start({ wA, wB })) == "witnesses", "nor a witness whose key isn't in the ledger")
    register(bKey, P3, T0 + 3)
    check(select(2, start({ wA, witness(leaderKey, claim, P1) })) == "witnesses", "nor the leader as a witness")
    register(aKey, P4, T0 + 4)
    check(select(2, start({ wA, witness(aKey, claim, P4) })) == "witnesses", "nor two characters of one account")
    register(leaderKey, P5, T0 + 5)
    check(select(2, start({ wA, witness(leaderKey, claim, P5) })) == "witnesses",
        "nor a character of the leader's account")
    check(sessionEntries() == 0, "none of them written")

    local id = start({ wA, wB })
    local session = id and guild.sessions[id]
    check(id == claim.session and session and session.leader == P1 and session.looter == P2,
        "two group members on two other accounts witness the start: its ID, its leader and its master looter")
    check(Sessions.RoleOf(guild, P1, main) == id and Sessions.RoleOf(guild, P2, main) == id
        and Sessions.RoleOf(guild, P3, main) == nil, "the leader and the master looter have a role in it")
    local startEntry
    for _, entry in pairs(guild.entries) do
        if entry.kind == "session" and entry.change == "start" then startEntry = entry end
    end
    check(startEntry and Sessions.Verify(startEntry, "club:1") and not Sessions.Verify(startEntry, "club:2"),
        "its witnesses' signatures check, for its own guild only")
    local forged = {}
    for key, value in pairs(startEntry) do forged[key] = value end
    forged.looter = P3
    check(not Sessions.Verify(forged, "club:1"), "another master looter than the one witnessed doesn't check")

    -- The lead passed to P3: witnessed by the previous leader and another member.
    local lead = { session = id, roster = main, change = "lead", leader = P3, time = T0 + 20 }
    local byLeader, byA = witness(leaderKey, lead, P1), witness(aKey, lead, P2)
    as(bKey)
    check(select(2, Sessions.TakeOver(guild, id, lead.time, P3, { byLeader })) == "witnesses"
        and guild.sessions[id].leader == P1, "a lead change needs two witnesses too")
    check(Sessions.TakeOver(guild, id, lead.time, P3, { byLeader, byA }) and guild.sessions[id].leader == P3,
        "witnessed, the new leader takes the session over")

    -- The master looter changed to P1: witnessed by the leader and another member.
    local looter = { session = id, roster = main, change = "looter", looter = P1, time = T0 + 30 }
    local byNewLeader, byA2, byP4 = witness(bKey, looter, P3), witness(aKey, looter, P2), witness(aKey, looter, P4)
    as(leaderKey)
    check(select(2, Sessions.SetLooter(guild, id, looter.time, P1, { byA2, byP4 })) == "witnesses",
        "a master looter change needs two accounts")
    check(Sessions.SetLooter(guild, id, looter.time, P1, { byNewLeader, byA2 }) and guild.sessions[id].looter == P1,
        "witnessed, the new master looter is the session's")
    check(Sessions.RoleOf(guild, P2, main) == nil, "the previous master looter has no role left")

    ns.State.Rebuild(guild)
    check(guild.sessions[id].leader == P3 and guild.sessions[id].looter == P1, "the same session rebuilt from the ledger")
    ns.data = nil
    ns.Sessions.Witnessed = function() return true end
end

-- The session's bank and disenchanter -----------------------------------------------------------

do
    local Sessions = ns.Sessions
    local guild, main = fresh()
    local id = Sessions.Start(guild, main, here(P1, P2), T0 + 1, OFFICER, 0, true)
    check(Sessions.Recipient(guild, id, "bank") == nil, "a new session has no bank")
    check(Sessions.SetRecipient(guild, id, "bank", P1, T0 + 2, OFFICER)
        and Sessions.Recipient(guild, id, "bank") == P1, "the bank set to P1")
    check(Sessions.Recipient(guild, id, "disenchant") == nil, "the disenchanter stays unset")
    check(select(2, Sessions.SetRecipient(guild, id, "bank", P1, T0 + 3, OFFICER)) == "same", "the same again is refused")
    check(select(2, Sessions.SetRecipient(guild, id, "loot", P1, T0 + 3, OFFICER)) == "role", "an unknown role is refused")
    check(Sessions.SetRecipient(guild, id, "disenchant", P2, T0 + 4, OFFICER)
        and Sessions.SetRecipient(guild, id, "bank", P2, T0 + 5, OFFICER)
        and Sessions.Recipient(guild, id, "bank") == P2 and Sessions.Recipient(guild, id, "disenchant") == P2,
        "one player can be both")
    check(Sessions.SetRecipient(guild, id, "bank", nil, T0 + 6, OFFICER)
        and Sessions.Recipient(guild, id, "bank") == nil, "the bank back to nobody")
    local recorded
    for _, entry in pairs(guild.entries) do
        if entry.change == "recipient" then
            recorded = entry
            check(entry.roster == main and entry.kind == "session", "written in the roster's chain, as a session's")
            check(entry.outcome == nil, "not taken for an award")
        end
    end
    check(recorded ~= nil, "written in the ledger")
    -- One an older version can't make: an unknown role, or a player that isn't a GUID, changes nothing.
    ns.Ledger.Record(guild, { roster = main, kind = "session", change = "recipient", session = id, role = "loot",
        player = P3 }, T0 + 7, OFFICER)
    ns.Ledger.Record(guild, { roster = main, kind = "session", change = "recipient", session = id, role = "bank",
        player = 3 }, T0 + 8, OFFICER)
    check(Sessions.Recipient(guild, id, "bank") == nil and guild.sessions[id].recipients.loot == nil,
        "an unknown role or a bad player changes nothing")
    ns.State.Rebuild(guild)
    check(Sessions.Recipient(guild, id, "bank") == nil and Sessions.Recipient(guild, id, "disenchant") == P2,
        "the same rebuilt from the ledger")
    check(Sessions.End(guild, id, T0 + 9, OFFICER), "ended")
    check(select(2, Sessions.SetRecipient(guild, id, "bank", P1, T0 + 10, OFFICER)) == "ended",
        "an ended session's are kept as they were")
    check(Sessions.Recipient(guild, id, "disenchant") == P2, "the ended session still says who it was")
end

-- An award carrying the session's bank or disenchanter and this raid's choice: one entry ---------

do
    local Sessions, Ledger = ns.Sessions, ns.Ledger
    local guild, main = fresh()
    local id = Sessions.Start(guild, main, here(P1, P2), T0 + 1, OFFICER, 0, true)
    local LINK = "|cff1eff00|Hitem:15436::::::::60:::::::|h[Bracers]|h|r"
    local function entryCount()
        local n = 0
        for _ in pairs(guild.entries) do n = n + 1 end
        return n
    end
    local before = entryCount()
    local award = Ledger.Award(guild, main, P1, LINK, "bank", nil, T0 + 2, OFFICER,
        { session = id, unique = "drop:1", recipient = true, mark = true })
    check(award ~= nil and entryCount() == before + 1, "one entry for the award and what it carries")
    check(Sessions.Recipient(guild, id, "bank") == P1 and Sessions.Mark(guild, id, 15436) == "bank",
        "its player is the bank, and the next ones go to the bank, this raid")
    check(Sessions.Recipient(guild, id, "disenchant") == nil, "the disenchanter stays unset")
    check(not ns.State.IsChange(guild.entries[award]), "still an award, not a change: it can be undone")
    local plain = Ledger.Award(guild, main, P2, "|cff1eff00|Hitem:18814::::::::60:::::::|h[Other]|h|r", "bank", nil,
        T0 + 3, OFFICER, { session = id, unique = "drop:2" })
    check(plain ~= nil and Sessions.Recipient(guild, id, "bank") == P1 and Sessions.Mark(guild, id, 18814) == nil,
        "an award carrying nothing changes nothing")
    ns.State.Rebuild(guild)
    check(Sessions.Recipient(guild, id, "bank") == P1 and Sessions.Mark(guild, id, 15436) == "bank",
        "the same rebuilt from the ledger")
    check(Sessions.SetRecipient(guild, id, "bank", P2, T0 + 4, OFFICER) and Sessions.Recipient(guild, id, "bank") == P2,
        "a later change of the bank wins")
    check(Ledger.Revert(guild, award, T0 + 5, OFFICER) ~= nil, "the award undone")
    check(Sessions.Recipient(guild, id, "bank") == P2 and Sessions.Mark(guild, id, 15436) == "bank",
        "undone: the award only, this raid's choice and the later bank stay")
    local again = Ledger.Award(guild, main, P1, LINK, "disenchant", nil, T0 + 7, OFFICER,
        { session = id, unique = "drop:3", recipient = true })
    check(Sessions.Recipient(guild, id, "disenchant") == P1, "the disenchanter set by an award")
    Ledger.Revert(guild, again, T0 + 8, OFFICER)
    ns.State.Rebuild(guild)
    check(Sessions.Recipient(guild, id, "disenchant") == P1, "undone and rebuilt: the disenchanter stays")
    check(Sessions.SetRecipient(guild, id, "bank", nil, T0 + 6, OFFICER)
        and Sessions.SetMark(guild, id, 15436, LINK, nil, T0 + 9, OFFICER), "the bank and the choice taken off")
    -- Only to the bank or to disenchant, and in an open session.
    Ledger.Award(guild, main, P1, LINK, "given", nil, T0 + 9, OFFICER,
        { session = id, unique = "drop:4", recipient = true, mark = true })
    check(Sessions.Mark(guild, id, 15436) == nil and Sessions.Recipient(guild, id, "bank") == nil,
        "an award to a player chosen carries nothing")
    check(Sessions.End(guild, id, T0 + 10, OFFICER), "ended")
    Ledger.Award(guild, main, P1, LINK, "bank", nil, T0 + 11, OFFICER,
        { session = id, unique = "drop:5", recipient = true, mark = true })
    check(Sessions.Recipient(guild, id, "bank") == nil and Sessions.Mark(guild, id, 15436) == nil,
        "nothing carried once the session is over")
end

-- When an item drops: this raid's choice, or the ruleset's --------------------------------------

do
    local Sessions, Rulesets = ns.Sessions, ns.Rulesets
    local guild, main = fresh()
    local DEFAULT = Rulesets.DEFAULT
    local ITEM, OTHER_ITEM = 19019, 18814
    local function ruleset() return Rulesets.All(guild)[DEFAULT] end
    check(Rulesets.ItemMark(ruleset(), ITEM) == nil, "an item rolls as usual at first")
    check(Rulesets.SetItemMark(guild, DEFAULT, ITEM, "bank", T0, OFFICER)
        and Rulesets.ItemMark(ruleset(), ITEM) == "bank", "saved for good: to the bank")
    check(Rulesets.SetItemMark(guild, DEFAULT, OTHER_ITEM, "roll", T0, OFFICER)
        and Rulesets.ItemMark(ruleset(), OTHER_ITEM) == "roll", "saved for good: rolled as usual, against the rule")
    check(select(2, Rulesets.SetItemMark(guild, DEFAULT, ITEM, "trash", T0, OFFICER)) == "mark",
        "an unknown mark is refused in the ruleset")
    check(select(2, Rulesets.SetItemMark(guild, DEFAULT, 1.5, "bank", T0, OFFICER)) == "item", "a bad item is refused")
    local before = 0
    for _ in pairs(guild.entries) do before = before + 1 end
    Rulesets.SetItemMark(guild, DEFAULT, ITEM, "bank", T0 + 1, OFFICER)
    local after = 0
    for _ in pairs(guild.entries) do after = after + 1 end
    check(after == before, "the same mark again writes nothing")

    local id = Sessions.Start(guild, main, here(P1, P2), T0 + 1, OFFICER, 0, true)
    check(Sessions.Mark(guild, id, ITEM) == nil, "a new raid has no choice of its own")
    check(Sessions.SetMark(guild, id, ITEM, "[Item]", "roll", T0 + 2, OFFICER)
        and Sessions.Mark(guild, id, ITEM) == "roll", "this raid only: rolled as usual")
    check(Sessions.SetMark(guild, id, OTHER_ITEM, nil, "disenchant", T0 + 3, OFFICER)
        and Sessions.Mark(guild, id, OTHER_ITEM) == "disenchant", "another item to disenchant, this raid")
    check(select(2, Sessions.SetMark(guild, id, OTHER_ITEM, nil, "disenchant", T0 + 4, OFFICER)) == "same",
        "the same again is refused")
    check(select(2, Sessions.SetMark(guild, id, OTHER_ITEM, nil, "trash", T0 + 4, OFFICER)) == "mark",
        "an unknown mark is refused")
    local IGNORED_ITEM = 20644
    check(Sessions.SetMark(guild, id, IGNORED_ITEM, nil, "ignore", T0 + 4, OFFICER)
        and Sessions.Mark(guild, id, IGNORED_ITEM) == "ignore", "an item ignored, this raid")
    check(Rulesets.SetItemMark(guild, DEFAULT, IGNORED_ITEM, "ignore", T0 + 4, OFFICER)
        and Rulesets.ItemMark(ruleset(), IGNORED_ITEM) == "ignore", "an item ignored for good")
    check(Sessions.SetMark(guild, id, ITEM, "[Item]", nil, T0 + 5, OFFICER)
        and Sessions.Mark(guild, id, ITEM) == nil, "this raid's choice taken off")
    for _, entry in pairs(guild.entries) do
        if entry.change == "mark" and entry.kind == "session" then
            check(entry.roster == main and entry.outcome == nil and entry.item == nil,
                "written in the roster's chain, neither an award nor an item for History")
        end
    end
    ns.State.Rebuild(guild)
    check(Rulesets.ItemMark(ruleset(), ITEM) == "bank" and Sessions.Mark(guild, id, ITEM) == nil
        and Sessions.Mark(guild, id, OTHER_ITEM) == "disenchant", "the same rebuilt from the ledger")
    check(Rulesets.SetItemMark(guild, DEFAULT, ITEM, nil, T0 + 6, OFFICER)
        and Rulesets.ItemMark(ruleset(), ITEM) == nil, "the saved mark taken off: rolled as usual")

    -- The disenchant rule: armor and weapons up to a quality.
    local Prices = ns.Prices
    local off = Prices.Settings(ruleset())
    check(off.disenchantQuality == 0 and not Prices.Disenchants(off, 2, "minor"), "the rule is off by default")
    check(Rulesets.SetPriceSetting(guild, DEFAULT, "disenchantQuality", 3, T0 + 7, OFFICER),
        "the rule set to rare and below")
    local rare = Prices.Settings(ruleset())
    check(Prices.Disenchants(rare, 2, "minor") and Prices.Disenchants(rare, 3, "twoHand"),
        "an uncommon or rare armor or weapon goes to disenchant")
    check(not Prices.Disenchants(rare, 4, "major"), "an epic doesn't, above the rule")
    check(not Prices.Disenchants(rare, 1, "major") and not Prices.Disenchants(rare, 0, "major"),
        "a common or poor item can't be disenchanted")
    check(not Prices.Disenchants(rare, 3, nil) and not Prices.Disenchants(rare, nil, "minor"),
        "neither an item without a slot nor one not loaded")
    check(select(2, Rulesets.SetPriceSetting(guild, DEFAULT, "disenchantQuality", 5, T0 + 8, OFFICER)) == "value"
        and select(2, Rulesets.SetPriceSetting(guild, DEFAULT, "disenchantQuality", 2.5, T0 + 8, OFFICER)) == "value",
        "the rule takes a quality up to epic only")
    ns.State.Rebuild(guild)
    check(Prices.Settings(ruleset()).disenchantQuality == 3 and Rulesets.ItemMark(ruleset(), OTHER_ITEM) == "roll",
        "the rule and the saved roll rebuilt from the ledger")
end

-- Sync ------------------------------------------------------------------------------------------

do
    local Sync = ns.Sync
    ---Everything one client sends another for its heads and filter, as Live does: received, then settled once.
    local function catchUp(from, to)
        local heads, filter = ns.Ledger.Heads(to), Sync.Unpack(Sync.Pack(Sync.Filter(to)), Sync.Filter(to).hashes)
        local ids = Sync.Lacks(from, heads, filter)
        for _, id in ipairs(ids) do
            local checked = ns.Ledger.Check(from.entries[id], id)
            if checked then ns.Ledger.Insert(to, checked, from.entries[id]) end
        end
        ns.Ledger.Settle(to)
        return #ids
    end
    ---Asks for missing parents until the chain is whole, as Live's GET does.
    local function fill(from, to)
        for _ = 1, 20 do
            local missing = ns.Ledger.Missing(to)
            if not missing[1] then return end
            for _, id in ipairs(missing) do
                if from.entries[id] then ns.Ledger.Insert(to, id, from.entries[id]) end
            end
            ns.Ledger.Settle(to)
        end
    end
    local function same(a, b)
        local oa, ob = ns.Ledger.Order(a), ns.Ledger.Order(b)
        if #oa ~= #ob then return false end
        for i = 1, #oa do
            if oa[i] ~= ob[i] then return false end
        end
        return true
    end

    local guild, main = fresh()
    for i = 1, 30 do ns.Ledger.AwardEP(guild, main, { P1 }, i, "correction", T0 + i, OFFICER) end
    local filter = Sync.Filter(guild)
    local all = true
    for id in pairs(guild.entries) do all = all and Sync.MayHold(filter, id) end
    check(all, "a filter holds every ID it was made of")
    local packed = Sync.Unpack(Sync.Pack(filter), filter.hashes)
    check(packed and #packed.bytes == #filter.bytes and Sync.MayHold(packed, ns.Ledger.Order(guild)[5]), "packed and unpacked")
    check(Sync.Unpack("", 7) == nil and Sync.Unpack("ab", 0) == nil, "what isn't a filter is refused")
    local wrong = 0
    for i = 1, 1000 do
        if Sync.MayHold(filter, ns.Canonical.Id({ n = i })) then wrong = wrong + 1 end
    end
    check(wrong < 50, "few IDs not held pass for held: " .. wrong .. " of 1000")

    -- A player who logged off after 10 entries catches up on the 20 written since.
    local offline = ns.Store.NewGuild()
    for i = 1, 11 do
        local id = ns.Ledger.Order(guild)[i]
        ns.Ledger.Receive(offline, guild.entries[id], id)
    end
    local sent = catchUp(guild, offline)
    fill(guild, offline)
    check(sent <= 20 and sent >= 18 and same(guild, offline), "the entries written while offline, and only those: " .. sent)
    check(catchUp(guild, offline) == 0, "nothing more once caught up")
    check(near(ns.Standings.Balances(offline, main)[P1].ep, ns.Standings.Balances(guild, main)[P1].ep), "the same standings")

    -- Each wrote apart: both catch up, the next entry joins the branch.
    ns.Ledger.AwardEP(guild, main, { P1 }, 100, "correction", T0 + 50, OFFICER)
    ns.Ledger.AwardEP(offline, main, { P2 }, 200, "correction", T0 + 40, OTHER)
    catchUp(guild, offline)
    catchUp(offline, guild)
    fill(guild, offline)
    fill(offline, guild)
    check(same(guild, offline), "both branches, both ways")
    check(#ns.Ledger.Heads(guild) == 2, "two heads until the next entry")

    -- A new player gets the whole ledger; parents a lost message left out are asked for.
    local new = ns.Store.NewGuild()
    catchUp(guild, new)
    fill(guild, new)
    check(same(guild, new) and new.rosters[main] ~= nil, "a new player gets everything, the rosters too")
    local gap = ns.Store.NewGuild()
    local order = ns.Ledger.Order(guild)
    for i, id in ipairs(order) do
        if i ~= 5 and i ~= 6 then ns.Ledger.Insert(gap, id, guild.entries[id]) end
    end
    ns.Ledger.Settle(gap)
    check(#ns.Ledger.Missing(gap) == 1, "a gap's newest missing entry is missing, named by its child")
    fill(guild, gap)
    check(ns.Ledger.Missing(gap)[1] == nil and same(guild, gap), "asked for one after another, the chain is whole")

    -- Holding a live entry without its parents: its heads don't stand for what's below them.
    local partial = ns.Store.NewGuild()
    local last = order[#order]
    ns.Ledger.Receive(partial, guild.entries[last], last)
    check(catchUp(guild, partial) >= #order - 3, "a head received without its parents doesn't hide them")
    fill(guild, partial)
    check(same(guild, partial), "and the chain is whole")

    -- Checked inside a coroutine, as the inbox does: the hash yields along the way, and no entry is lost to it.
    local inboxed = ns.Store.NewGuild()
    local yields, kept = 0, 0
    local worker = coroutine.create(function()
        for _, id in ipairs(order) do
            local checked = ns.Ledger.Check(guild.entries[id], id)
            if checked and ns.Ledger.Insert(inboxed, checked, guild.entries[id]) then kept = kept + 1 end
        end
        local bad = ns.Ledger.Check({ time = T0, author = OFFICER, value = function() end })
        check(bad == nil, "inside a coroutine, what can't be hashed is still refused")
    end)
    repeat
        local ok, err = coroutine.resume(worker)
        check(ok, "the inbox runs: " .. tostring(err))
        if coroutine.status(worker) ~= "dead" then yields = yields + 1 end
    until not ok or coroutine.status(worker) == "dead"
    ns.Ledger.Settle(inboxed)
    check(yields > 0, "the hashes yielded")
    check(kept == #order and same(guild, inboxed), "every entry checked inside a coroutine is kept: " .. kept .. " of " .. #order)

    -- Ends: a player sends the last entries of what they hold whole, and gets what comes after them.
    for _, entry in pairs(guild.entries) do entry.sig = entry.sig or "00" end
    local function byEnds(from, to)
        local ends, sandbox = Sync.Ends(to)
        local lacks, n = Sync.After(from, ends, sandbox, Sync.Landmarks(to, ends)), 0
        for _, id in ipairs(Sync.SendOrder(from)) do
            if lacks[id] then
                n = n + 1
                ns.Ledger.Insert(to, id, from.entries[id] or from.sandboxEntries[id])
            end
        end
        ns.Ledger.Settle(to)
        return n
    end
    local known = ns.Ledger.Order(guild)
    local behind = ns.Store.NewGuild()
    for i = 1, 11 do ns.Ledger.Insert(behind, known[i], guild.entries[known[i]]) end
    ns.Ledger.Settle(behind)
    check(Sync.Unknown(behind, (Sync.Ends(guild))) > 0, "someone further on has ends this player doesn't hold")
    check(Sync.Unknown(guild, (Sync.Ends(behind))) == 0, "and the one further on holds every end of the one behind")
    check(byEnds(guild, behind) == #known - 11 and same(guild, behind), "what comes after the ends, and only that")
    check(byEnds(guild, behind) == 0 and Sync.Unknown(behind, (Sync.Ends(guild))) == 0, "nothing more once caught up")

    local holed = ns.Store.NewGuild()
    for i, id in ipairs(known) do
        if i ~= 5 and i ~= 6 then ns.Ledger.Insert(holed, id, guild.entries[id]) end
    end
    ns.Ledger.Settle(holed)
    byEnds(guild, holed)
    check(ns.Ledger.Missing(holed)[1] == nil and same(guild, holed), "a gap: the ends stop before it, so it comes too")

    -- A batch lost on the way: the player asked says they're done; what's missing is asked again from them, and only
    -- that piece comes.
    local function answerTo(from, to, named)
        local ends, sandbox = Sync.Ends(to)
        local lacks = Sync.After(from, ends, sandbox, Sync.Landmarks(to, ends))
        if named then lacks = Sync.Gap(from, lacks, named) end
        local list = {}
        for _, id in ipairs(Sync.SendOrder(from)) do
            if lacks[id] then list[#list + 1] = id end
        end
        return list
    end
    local function deliver(from, to, list, lost)
        for i, id in ipairs(list) do
            if math.ceil(i / 10) ~= lost then ns.Ledger.Insert(to, id, from.entries[id] or from.sandboxEntries[id]) end
        end
        ns.Ledger.Settle(to)
    end
    -- What the player behind names when asking again: parents missing, and the ends of the one asked not held.
    local function gapOf(from, to)
        local named = {}
        for _, id in ipairs(ns.Ledger.Missing(to)) do named[#named + 1] = id end
        for _, id in ipairs((Sync.Ends(from))) do
            if not to.entries[id] then named[#named + 1] = id end
        end
        return named
    end
    local whole = answerTo(guild, (function()
        local start = ns.Store.NewGuild()
        for i = 1, 11 do ns.Ledger.Insert(start, known[i], guild.entries[known[i]]) end
        ns.Ledger.Settle(start)
        return start
    end)())
    local batches = math.ceil(#whole / 10)
    check(batches >= 3, "a catch-up of several batches: " .. #whole .. " entries")
    for _, lost in ipairs({ 1, 2, batches }) do
        local behindBy = ns.Store.NewGuild()
        for i = 1, 11 do ns.Ledger.Insert(behindBy, known[i], guild.entries[known[i]]) end
        ns.Ledger.Settle(behindBy)
        local first = answerTo(guild, behindBy)
        deliver(guild, behindBy, first, lost)
        local lostCount = math.min(10, #first - (lost - 1) * 10)
        local named = gapOf(guild, behindBy)
        check(not same(guild, behindBy) and named[1] ~= nil, "batch " .. lost .. " lost: something is missing, and named")
        local again = answerTo(guild, behindBy, named)
        check(#again == lostCount, "batch " .. lost .. " lost: asked again, the lost entries only come: " .. #again
            .. " for " .. lostCount)
        deliver(guild, behindBy, again)
        check(same(guild, behindBy) and gapOf(guild, behindBy)[1] == nil, "batch " .. lost .. " lost: the chain is whole")
    end

    local liveOnly = ns.Store.NewGuild()
    ns.Ledger.Insert(liveOnly, known[#known], guild.entries[known[#known]])
    ns.Ledger.Settle(liveOnly)
    check(Sync.Ends(liveOnly)[1] == nil, "an entry received live without its parents is no end")
    byEnds(guild, liveOnly)
    check(same(guild, liveOnly), "and everything before it comes")

    local apart = ns.Store.NewGuild()
    for _, id in ipairs(known) do ns.Ledger.Insert(apart, id, guild.entries[id]) end
    ns.Ledger.Settle(apart)
    local mineId = ns.Ledger.AwardEP(guild, main, { P1 }, 7, "correction", T0 + 70, OFFICER)
    local theirId = ns.Ledger.AwardEP(apart, main, { P2 }, 8, "correction", T0 + 60, OTHER)
    guild.entries[mineId].sig, apart.entries[theirId].sig = "00", "00"
    check(#Sync.Ends(guild) == #Sync.Ends(apart) and Sync.Unknown(guild, (Sync.Ends(apart))) == 1,
        "written apart: each holds an end the other doesn't")
    check(#Sync.Landmarks(apart, (Sync.Ends(apart))) >= 1, "the entries before an end, to place it")
    check(byEnds(guild, apart) == 1 and byEnds(apart, guild) == 1 and same(guild, apart),
        "each gets the other's, placed by the entries before the end it doesn't hold, both ways")
    local ends = Sync.Ends(guild)
    check(#ends == #Sync.Ends(apart) and Sync.Unknown(apart, ends) == 0, "a branch: both ends are sent, and held on both sides")
    check(#ns.Ledger.Heads(guild, ns.Ledger.Scope(guild.entries[mineId])) == 2, "two ends on that chain until the next entry")

    local unsigned = ns.Ledger.AwardEP(guild, main, { P1 }, 9, "correction", T0 + 80, OFFICER)
    local endsNow = Sync.Ends(guild)
    local listed = false
    for _, id in ipairs(endsNow) do listed = listed or id == unsigned end
    check(not listed, "an entry not signed yet is no end: it goes out live once signed")
    guild.entries[unsigned].sig = "00"
end

-- Versions --------------------------------------------------------------------------------------

do
    local V = ns.Versions
    local p = V.Parse("0.1.0-beta.1-26-g8372d25")
    check(p and p.major == 0 and p.minor == 1 and p.patch == 0 and p.pre == "beta.1" and p.commits == 26,
        "a build after a tag: its version, pre-release and commits")
    check(V.Parse("Dev") == nil and V.Parse("1.2") == nil and V.Parse(nil) == nil, "an unpackaged build isn't a version")
    check(V.Parse("v1.2.3").patch == 3 and V.Parse("1.2.3-5-gabcdef").commits == 5 and V.Parse("1.2.3-5-gabcdef").pre == nil,
        "a leading v, a build after a release")
    check(V.IsNewer("1.0.0", "0.9.9") and V.IsNewer("0.10.0", "0.9.0") and V.IsNewer("1.0.1", "1.0.0"), "numbers by value")
    check(V.IsNewer("1.0.0", "1.0.0-beta.2") and V.IsNewer("1.0.0-beta.2", "1.0.0-beta.1")
        and V.IsNewer("1.0.0-beta.10", "1.0.0-beta.9") and V.IsNewer("1.0.0-beta", "1.0.0-alpha.5"),
        "a release after its pre-releases, pre-releases in order")
    check(V.IsNewer("0.1.0-beta.1-26-g8372d25", "0.1.0-beta.1") and V.IsNewer("0.1.0-beta.2", "0.1.0-beta.1-26-gabc"),
        "a build after its tag, before the next one")
    check(V.Compare("1.2.3", "v1.2.3") == 0 and V.Compare("Dev", "1.0.0") == nil and not V.IsNewer("Dev", "0.1.0"),
        "the same version; an unpackaged build compares with none")

    V.Reset()
    check(V.Seen(P1, "0.2.0", 1) and not V.Seen(P1, "0.2.0", 1), "a player's version is news once")
    V.Seen(P2, "0.3.0", 1)
    check(V.Of(P1).version == "0.2.0" and V.Of(P3) == nil, "each player's version")
    check(V.IsOutdated("0.2.0", "0.2.0") and not V.IsOutdated("0.3.0", "0.2.0"), "behind the newest seen")
    check(V.IsOutdated("0.3.0", "0.4.0") and not V.IsOutdated("0.3.0", "Dev"), "behind the player's own, a newer one")
    V.Reset()
end

-- Roster changes in the ledger -------------------------------------------------------------------

do
    local guild = ns.Store.NewGuild()
    local main = ns.Rosters.Create(guild, "Main", T0, OFFICER)
    ns.Rosters.Rename(guild, main, "Main raid", T0 + 1, OFFICER)
    ns.Rosters.SetSetting(guild, main, "baseGP", 50, T0 + 2, OTHER)
    ns.Rosters.SetSetting(guild, main, "baseGP", 50, T0 + 3, OTHER)
    ns.Rosters.AddMember(guild, main, P1, T0 + 4, OFFICER)
    ns.Rosters.RemoveMember(guild, main, P1, T0 + 5, OFFICER)
    ns.Rosters.SetArchived(guild, main, true, T0 + 6, OFFICER)
    ns.Rosters.SetArchived(guild, main, false, T0 + 7, OFFICER)
    local changes = {}
    for _, id in ipairs(ns.Ledger.Entries(guild, main)) do
        local entry = guild.entries[id]
        if entry.kind == "roster" then changes[#changes + 1] = entry end
    end
    check(#changes == 7, "every roster change is recorded, an unchanged setting not")
    check(changes[1].change == "create" and changes[1].new == "Main", "the creation, with its name")
    check(changes[2].change == "rename" and changes[2].old == "Main" and changes[2].new == "Main raid", "a rename, before and after")
    check(changes[3].change == "setting" and changes[3].key == "baseGP" and changes[3].old == 500 and changes[3].new == 50
        and changes[3].author == OTHER, "a setting, before and after, with its author")
    check(changes[4].change == "add" and changes[5].change == "remove" and changes[4].players[1] == P1, "members added and removed")
    check(changes[6].change == "archive" and changes[7].change == "unarchive", "archived and brought back")
    check(ns.Ledger.LastByAuthor(guild, main, OFFICER) == nil, "a roster change isn't undone")
    check(select(2, ns.Ledger.Revert(guild, ns.Ledger.Entries(guild, main)[1], T0 + 8, OFFICER)) == "change",
        "a roster change can't be reverted")
    check(next(ns.Standings.Balances(guild, main)) == nil, "roster changes change no standing")
end

-- The state made from the ledger ------------------------------------------------------------------

do
    -- The rosters, rulesets and permissions as one string, to compare two states.
    local function dump(value)
        if type(value) ~= "table" then return tostring(value) end
        local keys = {}
        for key in pairs(value) do keys[#keys + 1] = key end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        local parts = {}
        for _, key in ipairs(keys) do parts[#parts + 1] = tostring(key) .. "=" .. dump(value[key]) end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    local function state(guild)
        return dump({ guild.rosters, guild.rulesets, guild.permissions, guild.deletedRosters, guild.deletedRulesets })
    end

    local guild, main = fresh()
    local raid10 = ns.Rulesets.Create(guild, "Raid 10", "Default", T0 + 1, OFFICER)
    ns.Rosters.SetRuleset(guild, main, raid10, T0 + 2, OFFICER)
    ns.Rosters.AddMember(guild, main, P1, T0 + 3, OFFICER)
    ns.Rosters.SetSetting(guild, main, "baseGP", 50, T0 + 10, OFFICER)
    ns.Rulesets.SetPriceSetting(guild, raid10, "base", 30, T0 + 4, OFFICER)
    ns.Permissions.Set(guild, "epgp", 4, T0 + 5, OFFICER)
    local built = state(guild)
    ns.State.Rebuild(guild)
    check(state(guild) == built, "rebuilt from the ledger, the same rosters, rulesets and permissions")

    receive(guild, { roster = main, kind = "roster", change = "setting", key = "baseGP", old = 100, new = 70,
        time = T0 + 6, author = OTHER })
    check(guild.rosters[main].settings.baseGP == 50, "an older change received later doesn't win over a newer one")
    receive(guild, { roster = main, kind = "roster", change = "setting", key = "baseGP", old = 50, new = 70,
        time = T0 + 20, author = OTHER })
    check(guild.rosters[main].settings.baseGP == 70, "a newer change received wins")
    receive(guild, { kind = "permission", key = "epgp", old = 2, new = 3, time = T0 + 1, author = OTHER })
    check(ns.Permissions.Rank(guild, "epgp") == 4, "the last permission change by time wins")

    -- What doesn't fit changes nothing.
    local before = state(guild)
    receive(guild, { roster = main, kind = "roster", change = "setting", key = "baseGP", new = 0, time = T0 + 30, author = OTHER })
    receive(guild, { roster = main, kind = "roster", change = "setting", key = "nope", new = 5, time = T0 + 30, author = OTHER })
    receive(guild, { roster = "unknown", kind = "roster", change = "rename", new = "X", time = T0 + 30, author = OTHER })
    receive(guild, { roster = main, kind = "roster", change = "add", players = "P1", time = T0 + 30, author = OTHER })
    receive(guild, { kind = "ruleset", ruleset = raid10, change = "setting", key = "base", new = -1, time = T0 + 30, author = OTHER })
    receive(guild, { kind = "ruleset", ruleset = raid10, change = "price", itemID = "x", new = 5, time = T0 + 30, author = OTHER })
    receive(guild, { kind = "ruleset", ruleset = raid10, change = "rename", time = T0 + 30, author = OTHER })
    receive(guild, { kind = "ruleset", ruleset = ns.Rulesets.DEFAULT, change = "delete", time = T0 + 30, author = OTHER })
    receive(guild, { kind = "permission", key = "loot", new = 1, time = T0 + 30, author = OTHER })
    receive(guild, { kind = "permission", key = "epgp", new = 12, time = T0 + 30, author = OTHER })
    check(state(guild) == before, "a change that doesn't fit changes nothing")

    -- A creation keeps its settings: new defaults don't change a roster made before them.
    local defaultBase = ns.Rosters.DEFAULT_SETTINGS.baseGP
    local other = ns.Rosters.Create(guild, "Other", T0 + 40, OFFICER)
    ns.Rosters.DEFAULT_SETTINGS.baseGP = 999
    ns.State.Rebuild(guild)
    check(guild.rosters[other].settings.baseGP == defaultBase, "a roster keeps the settings it was created with")
    ns.Rosters.DEFAULT_SETTINGS.baseGP = defaultBase

    -- The state never holds the entries' own tables.
    guild.rosters[other].settings.minEP = 77
    local created
    for _, entry in pairs(guild.entries) do
        if entry.roster == other and entry.change == "create" then created = entry end
    end
    check(created.settings.minEP == 0, "changing the state leaves the entries as written")

    -- A deleted roster takes no more change, even one dated later.
    ns.Rosters.SetArchived(guild, other, true, T0 + 41, OFFICER)
    ns.Rosters.Delete(guild, other, T0 + 42, OFFICER)
    receive(guild, { roster = other, kind = "roster", change = "unarchive", time = T0 + 43, author = OTHER })
    receive(guild, { roster = other, kind = "roster", change = "create", new = "Other", settings = {}, time = T0 + 44,
        author = OTHER })
    check(guild.rosters[other] == nil, "a deleted roster stays deleted")

    -- A ruleset's or a permission's change can't be undone.
    local permission
    for id, entry in pairs(guild.entries) do
        if entry.kind == "permission" and entry.author == OFFICER then permission = id end
    end
    check(select(2, ns.Ledger.Revert(guild, permission, T0 + 50, OFFICER)) == "change", "a permission change isn't reverted")
end

-- The roster shown by default ---------------------------------------------------------------------

do
    local guild, main = fresh()
    check(ns.Rosters.Default(guild, P1) == main and not select(2, ns.Rosters.Default(guild, P1)),
        "the first roster when they are a member of none, not theirs")
    local alt = ns.Rosters.Create(guild, "Alts", T0, OFFICER)
    local weekend = ns.Rosters.Create(guild, "Weekend", T0, OFFICER)
    check(ns.Rosters.Default(guild, P1) == alt, "the first by name")
    ns.Rosters.AddMember(guild, weekend, P1, T0, OFFICER)
    ns.Rosters.AddMember(guild, main, P1, T0, OFFICER)
    local id, theirs = ns.Rosters.Default(guild, P1)
    check(id == main and theirs, "the first they are a member of")
    ns.Rosters.SetArchived(guild, main, true, T0 + 1, OFFICER)
    check(ns.Rosters.Default(guild, P1) == weekend, "not an archived one")
    id, theirs = ns.Rosters.Default(guild, P1, alt)
    check(id == alt and theirs, "their favorite first, a member or not")
    check(ns.Rosters.Default(guild, P1, main) == weekend, "not an archived favorite")
    check(ns.Rosters.Default(guild, P1, "gone") == weekend, "not a deleted favorite")
    ns.Rosters.SetArchived(guild, alt, true, T0 + 2, OFFICER)
    ns.Rosters.SetArchived(guild, weekend, true, T0 + 2, OFFICER)
    check(ns.Rosters.Default(guild, P1) == nil, "none when every roster is archived")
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

    -- Their place, and every roster, with entries or not.
    ns.Rosters.AddMember(guild, main, P2, T0 + 2, OFFICER)
    ns.Ledger.AwardEP(guild, main, { P2 }, 50, "correction", T0 + 3, OFFICER)
    ns.Rosters.SetSetting(guild, main, "minEP", 10, T0 + 3, OFFICER)
    local weekend = ns.Rosters.Create(guild, "Weekend", T0 + 4, OFFICER)
    rows = ns.Standings.ForPlayer(guild, P1)
    check(#rows == 3 and rows[3].roster == weekend and not rows[3].entries and not rows[3].member and rows[3].rank == nil
        and rows[3].count == 0, "a roster without entries for them is listed, without a place")
    check(rows[1].rank == nil and rows[1].count == 0 and rows[1].entries, "no place where they are neither a member nor a guest")
    check(rows[2].rank == 2 and rows[2].count == 2 and rows[2].belowMinEP and rows[2].minEP == 10,
        "their place among the roster's members, below the minimum EP")

    -- Their loot, the newest first, undone ones marked.
    local link = "|cffa335ee|Hitem:19019::::|h[Thunderfury]|h|r"
    local first = ns.Ledger.Award(guild, main, P1, link, "need", 100, T0 + 5, OFFICER)
    local second = ns.Ledger.Award(guild, alt, P1, link, "greed", 10, T0 + 6, OFFICER)
    local banked = ns.Ledger.Award(guild, main, P1, link, "bank", nil, T0 + 7, OFFICER)
    ns.Ledger.Award(guild, main, P2, link, "need", 100, T0 + 8, OFFICER)
    ns.Ledger.Revert(guild, second, T0 + 9, OFFICER)
    local loot = ns.Standings.Loot(guild, P1)
    check(#loot == 3 and loot[1].id == banked and loot[2].id == second and loot[3].id == first,
        "a player's items across rosters, the newest first, given ones too")
    check(loot[2].undone and loot[2].roster == alt and not loot[1].undone, "an undone award is marked")
end

-- GP prices ------------------------------------------------------------------------------------------

do
    local guild = ns.Store.NewGuild()
    local ruleset = ns.Rulesets.Get(guild)
    local settings = ns.Prices.Settings(ruleset)
    local EPIC, RARE, COMMON = 4, 3, 1
    -- epgpweb's own examples, with its constant 0.483 and its item level step 26.
    local webGuild = ns.Store.NewGuild()
    ns.Rulesets.SetPriceSetting(webGuild, ns.Rulesets.DEFAULT, "base", 0.483, T0, OFFICER)
    ns.Rulesets.SetPriceSetting(webGuild, ns.Rulesets.DEFAULT, "ilvlStep", 26, T0, OFFICER)
    local web = ns.Prices.Settings(ns.Rulesets.Get(webGuild))
    check(ns.Prices.Price(web, 200, EPIC, "twoHand") == 199, "epgpweb: an epic two-hander of ilvl 200 is 199 GP")
    check(ns.Prices.Price(web, 226, EPIC, "twoHand") == 399, "epgpweb: an epic two-hander of ilvl 226 is 399 GP")
    check(ns.Prices.Price(web, 200, RARE, "twoHand") == 99, "epgpweb: a rare two-hander of ilvl 200 is 99 GP")

    check(ns.Prices.Price(settings, 65, EPIC, "major") == 448, "an epic chest of ilvl 65 is 448 GP")
    check(ns.Prices.Price(settings, 65, EPIC, "minor") == 224, "an epic neck of ilvl 65 is 224 GP")
    check(ns.Prices.Price(settings, 65, EPIC, "medium") == 336, "epic shoulders of ilvl 65 are 336 GP")
    check(ns.Prices.Price(settings, 95, EPIC, "major") == 897, "30 item levels more double the price")
    check(ns.Prices.Price(settings, 65, COMMON, "major") == nil, "a common item has no price")
    check(ns.Prices.Price(settings, 65, EPIC, nil) == nil, "an item without a slot has no price")

    check(ns.Prices.Slot("INVTYPE_RANGEDRIGHT", 2, 19) == "minor", "a wand counts as a minor slot")
    check(ns.Prices.Slot("INVTYPE_RANGEDRIGHT", 2, 3) == "ranged", "a gun is a ranged weapon")
    check(ns.Prices.Slot("INVTYPE_ROBE") == "major", "a robe is a chest")
    check(ns.Prices.Slot("INVTYPE_TABARD") == nil, "a tabard has no slot")

    local mod = ns.Prices.Modifier
    check(mod(settings, "twoHand") == 2 and mod(settings, "twoHand", { offHand = true }) == 2
        and mod(settings, "twoHand", { hunter = true }) == 1, "a two-hander: 2, for a hunter 1, never in the off-hand")
    check(mod(settings, "oneHand") == 1.5 and mod(settings, "oneHand", { tank = true }) == 0.5
        and mod(settings, "oneHand", { offHand = true }) == 0.5 and mod(settings, "oneHand", { hunter = true }) == 0.5,
        "a one-hander: 1.5, for a hunter, a tank or as an off-hand 0.5")
    check(ns.Prices.Slot("INVTYPE_WEAPONMAINHAND") == "mainHand" and ns.Prices.Slot("INVTYPE_WEAPON") == "oneHand",
        "a main-hand weapon isn't a one-hand one")
    check(mod(settings, "mainHand") == 1.5 and mod(settings, "mainHand", { offHand = true }) == 1.5
        and mod(settings, "mainHand", { hunter = true }) == 0.5 and mod(settings, "mainHand", { tank = true }) == 0.5,
        "a main-hand weapon: 1.5, for a hunter or a tank 0.5, never as an off-hand")
    check(mod(settings, "offHandWeapon") == 0.5, "an off-hand weapon: 0.5")
    check(mod(settings, "shield") == 0.5 and mod(settings, "shield", { tank = true }) == 1.5, "a shield: 0.5, for a tank 1.5")
    check(mod(settings, "ranged") == 0.5 and mod(settings, "ranged", { hunter = true }) == 1.5,
        "a ranged weapon: 0.5, for a hunter 1.5")
    check(mod(settings, "major", { tank = true, hunter = true, offHand = true }) == 1, "uses don't change other slots")

    check(ns.Prices.ForOutcome(settings, 200, "need") == 200 and ns.Prices.ForOutcome(settings, 200, "offSpec") == 0
        and ns.Prices.ForOutcome(settings, 200, "greed") == 0, "off-spec and greed are free by default")
    ns.Rulesets.SetPriceSetting(guild, ns.Rulesets.DEFAULT, "offSpecPercent", 50, T0, OFFICER)
    ns.Rulesets.SetPriceSetting(guild, ns.Rulesets.DEFAULT, "mods.minor", 0.55, T0, OFFICER)
    ruleset = ns.Rulesets.Get(guild)
    settings = ns.Prices.Settings(ruleset)
    check(ns.Prices.ForOutcome(settings, 200, "offSpec") == 100 and settings.greedPercent == 0,
        "a set percentage is used, the others keep their default")
    check(settings.mods.minor == 0.55 and settings.mods.major == 1, "a set modifier is used, the others keep theirs")
    check(ruleset.priceSettings["mods.minor"].at == T0 and ruleset.priceSettings["mods.minor"].by == OFFICER,
        "who changed a setting and when")
    check(ns.Prices.ForOutcome(settings, 137, "offSpec") == 69, "with no decimals, an outcome's GP is rounded to the nearest")
    check(ns.Prices.Share(settings, "offSpec") == 0.5 and ns.Prices.Share(settings, "need") == 1
        and ns.Prices.Share(settings, "greed") == 0, "an outcome's share, unrounded")
end

-- GP price settings: decimals, quality offsets, uses ---------------------------------------------------

do
    local guild = ns.Store.NewGuild()
    local EPIC, RARE, LEGENDARY = 4, 3, 5
    local set = function(key, value)
        return ns.Rulesets.SetPriceSetting(guild, ns.Rulesets.DEFAULT, key, value, T0, OFFICER)
    end
    -- The default ruleset as the ledger makes it now.
    local function ruleset() return (ns.Rulesets.Get(guild)) end
    -- Decimals: prices rounded down to them, outcome shares to the nearest. With epgpweb's step and a base whose
    -- prices have decimals.
    check(set("base", 48.3) and set("ilvlStep", 26) and set("decimals", 1), "one decimal")
    local settings = ns.Prices.Settings(ruleset())
    check(ns.Prices.Price(settings, 65, EPIC, "major") == 273.2, "an epic chest of ilvl 65 is 273.2 GP with one decimal")
    check(ns.Prices.Price(settings, 65, EPIC, "minor") == 136.6, "an epic neck of ilvl 65 is 136.6 GP with one decimal (136.61, rounded down)")
    set("offSpecPercent", 50)
    settings = ns.Prices.Settings(ruleset())
    check(ns.Prices.ForOutcome(settings, 136.5, "offSpec") == 68.3, "half of 136.5 is 68.3 with one decimal")
    check(set("decimals", 2) and ns.Prices.Price(ns.Prices.Settings(ruleset()), 65, EPIC, "minor") == 136.61,
        "two decimals")
    check(select(2, set("decimals", 3)) == "value" and select(2, set("decimals", 1.5)) == "value",
        "decimals are 0, 1 or 2")
    set("decimals", nil)
    set("base", nil)
    set("ilvlStep", nil)

    -- GP as shown and as typed.
    local show = ns.Prices.Show
    check(show(273) == "273" and show(270) == "270" and show(68.5) == "68.5" and show(245.73) == "245.73"
        and show(0) == "0" and show(136.99999999) == "137" and show(-0.001) == "0",
        "GP is shown with 2 decimals at most, without trailing zeros")
    check(ns.Prices.Format(ns.Prices.Settings(ruleset()), 245.7) == "246", "a balance shows the ruleset's decimals")
    set("decimals", 1)
    check(ns.Prices.Format(ns.Prices.Settings(ruleset()), 245.73) == "245.7", "one decimal")
    set("decimals", nil)
    local parse = ns.Prices.Parse
    check(parse("273") == 273 and parse(" 68.5 ") == 68.5 and parse("68,5") == 68.5 and parse("0,25") == 0.25
        and parse("0") == 0, "GP is typed with a point or a comma")
    check(parse("") == nil and parse("-5") == nil and parse("1.234") == nil and parse("1e3") == nil
        and parse("abc") == nil and parse("12.") == nil and parse(".5") == nil,
        "anything else isn't GP")

    -- Quality offsets: epgpweb's rarity − 4 by default.
    settings = ns.Prices.Settings(ruleset())
    check(settings.offsets.uncommon == -2 and settings.offsets.rare == -1 and settings.offsets.epic == 0
        and settings.offsets.legendary == 1, "the quality offsets' defaults")
    local rare = ns.Prices.Price(settings, 65, RARE, "major")
    check(set("offsets.rare", -0.5), "a quality's offset is changed")
    settings = ns.Prices.Settings(ruleset())
    check(ns.Prices.Price(settings, 65, RARE, "major") > rare and ns.Prices.Price(settings, 65, EPIC, "major") == 448,
        "the rare's price follows its offset, the epic's doesn't move")
    check(ns.Prices.Price(settings, 65, LEGENDARY, "major") == 897, "a legendary is twice an epic by default")

    -- A use turned off: the slot's price for it, and nobody asked about it; the other uses keep theirs.
    check(set("uses.tank", false), "the tank's prices turned off")
    settings = ns.Prices.Settings(ruleset())
    check(ns.Prices.Modifier(settings, "oneHand", { tank = true }) == 1.5
        and ns.Prices.Modifier(settings, "shield", { tank = true }) == 0.5, "without it, a tank pays the slot's price")
    check(ns.Prices.Modifier(settings, "ranged", { hunter = true }) == 1.5
        and ns.Prices.Modifier(settings, "oneHand", { offHand = true }) == 0.5, "the hunter's and the off-hand's stay")
    check(ns.Prices.Modifier(settings, "oneHand", { tank = true, offHand = true }) == 0.5,
        "a tank's one-hander in the off-hand: the off-hand's")
    local uses = ns.Prices.Uses("oneHand", settings)
    check(#uses == 2 and uses[1] == "offHand" and uses[2] == "hunter" and #ns.Prices.Uses("oneHand") == 3
        and #ns.Prices.Uses("shield", settings) == 0, "without it, no tank use is asked")
    check(ns.Loot.UseOf("shield", "WARRIOR", true, false, "need", settings) == nil
        and ns.Loot.UseOf("oneHand", "WARRIOR", true, true, "need", settings) == "offHand", "without it, no candidate tanks")
    check(set("uses.hunter", false) and set("uses.offHand", false), "every use turned off")
    settings = ns.Prices.Settings(ruleset())
    check(ns.Prices.Modifier(settings, "ranged", { hunter = true }) == 0.5 and #ns.Prices.Uses("oneHand", settings) == 0
        and ns.Loot.UseOf("oneHand", "HUNTER", true, true, "need", settings) == nil, "every slot one price, nobody asked")
    check(set("uses.hunter", true) and set("uses.tank", true) and set("uses.offHand", true)
        and ruleset().priceSettings["uses.tank"].value == nil, "the uses back on, as their default")
    check(set("mods.offHandWeapon", 0.75) and set("mods.offHandOneHand", 0.25), "the off-hand weapon has its own modifier")
    settings = ns.Prices.Settings(ruleset())
    check(ns.Prices.Modifier(settings, "offHandWeapon") == 0.75, "an off-hand weapon doesn't follow a one-hander's in the off-hand")

    -- Each use its own multipliers: the hunter's first, then the tank's, then the off-hand's.
    check(set("mods.hunterOneHand", 0.4) and set("mods.tankOneHand", 0.6), "the hunter's and the tank's one-handers apart")
    settings = ns.Prices.Settings(ruleset())
    local modOf = ns.Prices.Modifier
    check(modOf(settings, "oneHand", { hunter = true }) == 0.4 and modOf(settings, "oneHand", { tank = true }) == 0.6
        and modOf(settings, "oneHand", { offHand = true }) == 0.25 and modOf(settings, "oneHand") == 1.5,
        "a one-hander: the hunter's, the tank's, the off-hand's, or the slot's")
    check(modOf(settings, "mainHand", { hunter = true }) == 0.4 and modOf(settings, "mainHand", { tank = true }) == 0.6
        and modOf(settings, "mainHand", { offHand = true }) == 1.5, "a main-hand: the hunter's or the tank's, never the off-hand's")
    check(modOf(settings, "oneHand", { hunter = true, tank = true, offHand = true }) == 0.4, "the hunter's comes first")
    -- An epic one-hander of item level 65: 448.98 × 0.4, × 0.6, × 0.25, rounded down.
    local groups = ns.Prices.UsePrices(settings, 65, EPIC, "oneHand")
    check(#groups == 3 and groups[1].uses[1] == "hunter" and groups[2].uses[1] == "tank"
        and groups[3].uses[1] == "offHand" and groups[3].gp == 112, "different prices, one group each, hunter first")
    set("mods.tankOneHand", 0.4)
    settings = ns.Prices.Settings(ruleset())
    groups = ns.Prices.UsePrices(settings, 65, EPIC, "oneHand")
    check(#groups == 2 and #groups[1].uses == 2 and groups[1].uses[2] == "tank" and groups[2].uses[1] == "offHand",
        "the same price, one group")
    check(#ns.Prices.UsePrices(settings, 65, EPIC, "major") == 0, "no use changes an armor's price")
    check(select(2, set("uses.tank", 1)) == "value" and select(2, set("uses.healer", true)) == "setting",
        "a use's switch is true or false, for a known use")

    -- Refusals, the default back, and a reset.
    check(select(2, set("unknown", 1)) == "setting" and select(2, set("mods.unknown", 1)) == "setting"
        and select(2, set("mods", 1)) == "setting", "an unknown setting is refused")
    check(select(2, set("base", 0)) == "value" and select(2, set("base", "50")) == "value"
        and select(2, set("offSpecPercent", 101)) == "value" and select(2, set("mods.twoHand", -1)) == "value",
        "a value out of its limits is refused")
    check(set("base", 60) and set("base", 100) and ruleset().priceSettings.base.value == nil,
        "the default value is kept as the default")
    local before = count(guild.entries)
    check(set("base", 100) and count(guild.entries) == before, "a setting unchanged writes nothing")
    set("base", 60)
    ns.Rulesets.ResetPriceSettings(guild, ns.Rulesets.DEFAULT, T0 + 1, OTHER)
    settings = ns.Prices.Settings(ruleset())
    check(settings.base == 100 and settings.uses.tank and settings.offsets.rare == -1 and settings.offSpecPercent == 0,
        "a reset puts every setting back")
    local resets = 0
    for _, entry in pairs(guild.entries) do
        if entry.change == "reset" and entry.author == OTHER and entry.time == T0 + 1 then resets = resets + 1 end
    end
    check(resets == 1, "a reset is one entry")
    before = count(guild.entries)
    ns.Rulesets.ResetPriceSettings(guild, ns.Rulesets.DEFAULT, T0 + 2, OTHER)
    check(count(guild.entries) == before, "a reset of the defaults writes nothing")
end

-- Awards ---------------------------------------------------------------------------------------------

do
    local guild, main = fresh()
    local ITEM = "|cffa335ee|Hitem:1:::::::::::::::|h[Sword]|h|r"
    check(select(2, ns.Ledger.Award(guild, main, P1, "", "need", 100, T0 + 1, OFFICER)) == "item", "an award needs an item")
    check(select(2, ns.Ledger.Award(guild, main, P1, ITEM, "win", 100, T0 + 1, OFFICER)) == "outcome",
        "an award needs a known outcome")
    check(select(2, ns.Ledger.Award(guild, main, P1, ITEM, "need", -5, T0 + 1, OFFICER)) == "amount",
        "an award can't take GP away")
    check(select(2, ns.Ledger.Award(guild, main, P1, ITEM, "need", nil, T0 + 1, OFFICER)) == "amount",
        "need needs an amount")

    local need = ns.Ledger.Award(guild, main, P1, ITEM, "need", 273, T0 + 1, OFFICER, { use = "tank" })
    check(guild.entries[need].kind == "gp" and guild.entries[need].outcome == "need" and guild.entries[need].use == "tank",
        "need is a GP entry with its outcome and use")
    check(near(ns.Standings.Balances(guild, main)[P1].gp, 273), "need charges the GP")

    local free = ns.Ledger.Award(guild, main, P2, ITEM, "offSpec", 0, T0 + 2, OFFICER)
    check(free and near(ns.Standings.Balances(guild, main)[P2].gp, 0), "a free off-spec win is written, at 0 GP")

    local de = ns.Ledger.Award(guild, main, P3, ITEM, "disenchant", nil, T0 + 3, OFFICER)
    check(guild.entries[de].kind == "loot" and guild.entries[de].amount == nil, "disenchant is a loot entry, no GP")
    check(ns.Standings.Balances(guild, main)[P3] == nil, "disenchant changes no standing")
    check(ns.Ledger.LastAward(guild, main) == de, "the last award is the disenchant")

    ns.Ledger.ChargeGP(guild, main, P4, 50, "correction", T0 + 4, OTHER)
    check(ns.Ledger.LastAward(guild, main) == de, "a GP charge that isn't an award isn't the last award")
    check(ns.Ledger.LastAward(guild, main, OTHER) == nil, "no award by that author")

    ns.Ledger.Revert(guild, de, T0 + 5, OFFICER)
    check(ns.Ledger.LastAward(guild, main) == free, "after its undo, the last award is the one before")
    ns.Ledger.Revert(guild, need, T0 + 6, OFFICER)
    check(ns.Standings.Balances(guild, main)[P1] == nil, "undoing a need win takes its GP back")

    local given = ns.Ledger.Award(guild, main, P1, ITEM, "given", 300, T0 + 6, OFFICER)
    check(given and guild.entries[given].kind == "loot" and guild.entries[given].amount == nil
        and guild.entries[given].outcome == "given", "given to a chosen player is a loot entry, no GP even if one is passed")
    check(ns.Standings.Balances(guild, main)[P1] == nil, "an item given changes no standing")
    check(ns.Ledger.LastAward(guild, main) == given, "the last award is the item given")
    local drop, winner = ns.Loot.ParseWinner(ns.Loot.WinnerMessage("d1", { guid = P1, outcome = "given" }):sub(3))
    check(drop == "d1" and winner and winner.outcome == "given" and winner.gp == nil, "the group sees the item given")
    local link = "|cffa335ee|Hitem:12345::::::::60:::::|h[Test]|h|r"
    local handDrop, handOver = ns.Loot.ParseHandOver(ns.Loot.HandOverMessage("d1",
        { holder = P1, winner = P2, link = link }):sub(3))
    check(handDrop == "d1" and handOver and handOver.holder == P1 and handOver.winner == P2 and handOver.link == link,
        "the holder of an item given hears who gets it now")
    local clearDrop, none = ns.Loot.ParseHandOver(ns.Loot.HandOverMessage("d1", nil):sub(3))
    check(clearDrop == "d1" and none == nil, "and that they no longer trade it")
    check(ns.Loot.ParseHandOver("d1;" .. P1 .. ";" .. P2 .. ";not a link") == nil, "a hand-over names an item")

    -- A random roll: a loot entry with no GP; who already got the item, in any roster, by an award not undone.
    local won = ns.Ledger.Award(guild, main, P2, ITEM, "random", 300, T0 + 6, OFFICER, { roll = 87 })
    check(won and guild.entries[won].kind == "loot" and guild.entries[won].amount == nil
        and guild.entries[won].outcome == "random" and guild.entries[won].roll == 87,
        "won on a random roll is a loot entry, no GP even if one is passed")
    local _, randomWinner = ns.Loot.ParseWinner(ns.Loot.WinnerMessage("d2", { guid = P2, outcome = "random" }):sub(3))
    check(randomWinner and randomWinner.outcome == "random" and randomWinner.gp == nil, "the group sees the random win")
    local other = ns.Rosters.Create(guild, "Other", T0 + 6, OFFICER)
    ns.Ledger.Award(guild, other, P4, ITEM, "greed", 0, T0 + 6, OFFICER)
    ns.Ledger.Award(guild, main, P5, ITEM, "bank", nil, T0 + 6, OFFICER)
    ns.Ledger.Award(guild, main, P6, "|cffa335ee|Hitem:2:::::::::::::::|h[Shield]|h|r", "need", 10, T0 + 6, OFFICER)
    local owners = ns.Loot.Owners(guild, "|cff1eff00|Hitem:1::::::::60:::::|h[Sword]|h|r")
    check(owners[P1] == T0 + 6 and owners[P2] == T0 + 6 and owners[P4] == T0 + 6,
        "who already got the item: given, won on a roll, or in another roster, whatever its link's details")
    check(owners[P3] == nil, "a disenchant undone or not: not theirs")
    check(owners[P5] == nil and owners[P6] == nil, "the bank doesn't own it, and another item isn't it")
    ns.Ledger.Revert(guild, won, T0 + 7, OFFICER)
    check(ns.Loot.Owners(guild, ITEM)[P2] == T0 + 2, "a random win undone: only their earlier off-spec win counts")

    ns.Rosters.SetArchived(guild, main, true, T0 + 7, OFFICER)
    check(select(2, ns.Ledger.Award(guild, main, P1, ITEM, "bank", nil, T0 + 7, OFFICER)) == "archived",
        "no award in an archived roster")
end

-- An item awarded again in the loot window: in the raid of its first award ---------------------

do
    local ITEM = "|cffa335ee|Hitem:1:::::::::::::::|h[Sword]|h|r"
    local guild, main = fresh()
    local session = ns.Sessions.Start(guild, main, here(P1, P2), T0 + 1, OFFICER, 0, true)
    local first = ns.Ledger.Award(guild, main, P1, ITEM, "need", 10, T0 + 2, OFFICER,
        { session = session, unique = "drop:1" })
    ns.Ledger.Revert(guild, first, T0 + 3, OFFICER)
    ns.Sessions.End(guild, session, T0 + 4, OFFICER)
    check(ns.Loot.EarlierSession(guild, main, first) == session,
        "awarded again after an undo and after the raid's end: its first award's raid")
    local again = ns.Ledger.Award(guild, main, P2, ITEM, "need", 10, T0 + 5, OFFICER,
        { session = ns.Loot.EarlierSession(guild, main, first), unique = "drop:1" })
    local lines = ns.Sessions.Loot(guild, session)
    check(#lines == 2 and lines[1].id == first and lines[1].undone and lines[2].id == again and not lines[2].undone,
        "listed in that raid, after the undone one")
    check(ns.Loot.EarlierSession(guild, main, nil) == nil, "never awarded: the open session decides")
    local outside = ns.Ledger.Award(guild, main, P1, ITEM, "need", 10, T0 + 6, OFFICER, { unique = "drop:2" })
    check(ns.Loot.EarlierSession(guild, main, outside) == nil, "first awarded outside a raid: the open session decides")
    local other = ns.Rosters.Create(guild, "Other", T0 + 7, OFFICER)
    check(ns.Loot.EarlierSession(guild, other, first) == nil, "on another roster: not that raid")
end

-- Item prices set by hand --------------------------------------------------------------------------

do
    local guild = ns.Store.NewGuild()
    local R = ns.Rulesets
    local function setPrice(itemID, gp, t, author) return R.SetItemPrice(guild, R.DEFAULT, itemID, gp, t, author) end
    check(ns.Prices.ItemPrice(R.Get(guild), 1234) == nil, "no item has a set price at first")
    check(select(2, setPrice(1234, -1, T0, OFFICER)) == "amount", "a price can't be negative")
    check(select(2, setPrice("1234", 10, T0, OFFICER)) == "item", "an item is its ID")
    check(select(2, R.SetItemPrice(guild, "nope", 1234, 10, T0, OFFICER)) == "ruleset", "in a ruleset that exists")
    check(setPrice(1234, 300, T0, OFFICER), "a price is set")
    local gp, set = ns.Prices.ItemPrice(R.Get(guild), 1234)
    check(gp == 300 and set.by == OFFICER and set.at == T0, "the set price, by whom and when")
    check(setPrice(1234, 0, T0 + 1, OFFICER) and ns.Prices.ItemPrice(R.Get(guild), 1234) == 0, "an item can be set free")
    setPrice(1234, nil, T0 + 2, OTHER)
    check(ns.Prices.ItemPrice(R.Get(guild), 1234) == nil and R.Get(guild).itemPrices[1234].by == OTHER,
        "set back to the formula, who did it is kept")
    local before = count(guild.entries)
    check(setPrice(1234, nil, T0 + 3, OTHER) and count(guild.entries) == before, "a price unchanged writes nothing")
end

-- Rulesets -------------------------------------------------------------------------------------------

do
    local guild = ns.Store.NewGuild()
    local R = ns.Rulesets
    local DEFAULT_NAME = "Default"
    local t = T0
    local function tick() t = t + 1 return t end
    local function get(id) return (R.Get(guild, id)) end
    R.SetPriceSetting(guild, R.DEFAULT, "base", 60, tick(), OFFICER)
    R.SetItemPrice(guild, R.DEFAULT, 1234, 300, tick(), OFFICER)
    local default, defaultId = R.Get(guild)
    check(defaultId == R.DEFAULT and default.name == nil, "a guild has a default ruleset, without a name of its own")
    check(ns.Prices.Settings(default).base == 60 and ns.Prices.ItemPrice(default, 1234) == 300,
        "the default ruleset has its prices")
    check(#R.List(guild) == 1, "one ruleset at first")

    local raid10, err = R.Create(guild, "  Raid   10 ", DEFAULT_NAME, tick(), OFFICER)
    check(raid10 and not err and guild.rulesets[raid10].name == "Raid 10", "a ruleset is created, its name cleaned")
    check(ns.Prices.Settings(guild.rulesets[raid10]).base == 100, "a new ruleset starts from the default formula")
    check(select(2, R.Create(guild, "raid 10", DEFAULT_NAME, t, OFFICER)) == "taken"
        and select(2, R.Create(guild, "DEFAULT", DEFAULT_NAME, t, OFFICER)) == "taken"
        and select(2, R.Create(guild, " ", DEFAULT_NAME, t, OFFICER)) == "name"
        and select(2, R.Create(guild, ("x"):rep(41), DEFAULT_NAME, t, OFFICER)) == "name",
        "a name is 1 to 40 characters, not taken, the default one's included")
    local alpha = R.Create(guild, "Alpha", DEFAULT_NAME, tick(), OFFICER)
    local list = R.List(guild)
    check(#list == 3 and list[1] == R.DEFAULT and list[2] == alpha and list[3] == raid10,
        "the default one first, then by name")
    check(R.FindByName(guild, "RAID 10", DEFAULT_NAME) == raid10 and R.FindByName(guild, "default", DEFAULT_NAME) == R.DEFAULT,
        "found by name, any case")

    -- Each ruleset its own prices.
    R.SetPriceSetting(guild, raid10, "base", 30, tick(), OFFICER)
    R.SetItemPrice(guild, raid10, 1234, 100, tick(), OFFICER)
    check(ns.Prices.Settings(get()).base == 60 and ns.Prices.ItemPrice(get(), 1234) == 300
        and ns.Prices.Settings(get(raid10)).base == 30 and ns.Prices.ItemPrice(get(raid10), 1234) == 100,
        "each ruleset has its own formula and prices")

    -- Renamed, the default one too.
    local renamed = tick()
    check(R.Rename(guild, R.DEFAULT, "Raid 25", DEFAULT_NAME, renamed, OTHER) and get().name == "Raid 25"
        and get().by == OTHER and get().at == renamed, "the default ruleset can be renamed, who and when kept")
    check(select(2, R.Rename(guild, alpha, "raid 25", DEFAULT_NAME, tick(), OFFICER)) == "taken"
        and R.Rename(guild, alpha, "ALPHA", DEFAULT_NAME, tick(), OFFICER), "another's name is taken, its own isn't")
    check(R.FindByName(guild, DEFAULT_NAME, DEFAULT_NAME) == nil, "renamed, the default one has its own name only")
    check(R.Rename(guild, R.DEFAULT, "default", DEFAULT_NAME, tick(), OTHER) and get().name == nil
        and R.FindByName(guild, DEFAULT_NAME, DEFAULT_NAME) == R.DEFAULT, "given its default name back, it has none of its own")
    check(R.Rename(guild, alpha, "default", DEFAULT_NAME, tick(), OFFICER) == false, "then that name is taken again")
    R.Rename(guild, R.DEFAULT, "Raid 25", DEFAULT_NAME, tick(), OTHER)

    -- Rosters choose theirs.
    local roster = ns.Rosters.Create(guild, "Main", tick(), OFFICER)
    check(select(2, R.OfRoster(guild, roster)) == R.DEFAULT, "a roster uses the default ruleset without a choice")
    check(ns.Rosters.SetRuleset(guild, roster, raid10, tick(), OFFICER) and select(2, R.OfRoster(guild, roster)) == raid10,
        "a roster chooses its ruleset")
    local logged
    for _, entry in pairs(guild.entries) do
        if entry.change == "ruleset" then logged = entry end
    end
    check(logged and logged.old == R.DEFAULT and logged.new == raid10, "the choice is in the roster's ledger")
    check(select(2, ns.Rosters.SetRuleset(guild, roster, "nope", tick(), OFFICER)) == "ruleset", "an unknown ruleset is refused")
    local used = R.UsedBy(guild, raid10)
    check(#used == 1 and used[1] == roster and #R.UsedBy(guild, R.DEFAULT) == 0, "a ruleset knows its rosters")

    -- Deleted: not the default one, nor one a roster uses, archived or not.
    check(select(2, R.Delete(guild, R.DEFAULT, tick(), OFFICER)) == "default", "the default ruleset stays")
    ns.Rosters.SetArchived(guild, roster, true, tick(), OFFICER)
    check(select(2, R.Delete(guild, raid10, tick(), OFFICER)) == "used", "not while a roster uses it, even archived")
    local deleted = tick()
    check(R.Delete(guild, alpha, deleted, OTHER) and guild.rulesets[alpha] == nil
        and guild.deletedRulesets[alpha].by == OTHER and guild.deletedRulesets[alpha].at == deleted,
        "deleted, its ID kept")
    check(select(2, R.Get(guild, alpha)) == R.DEFAULT, "a deleted ruleset reads as the default one")
    R.SetPriceSetting(guild, alpha, "base", 10, tick(), OFFICER)
    check(guild.rulesets[alpha] == nil, "a deleted ruleset takes no more change")
end

-- Loot ranking ---------------------------------------------------------------------------------------

do
    -- Base GP 100, min EP 50: P1 1.00; P2 and P3 tied at 0.33; P4 0.40 but below min EP; P5 not a member.
    local guild, main = fresh({ baseGP = 100, minEP = 50, startingEP = 0 })
    for _, guid in ipairs({ P1, P2, P3, P4, P6 }) do ns.Rosters.AddMember(guild, main, guid, T0, OFFICER) end
    ns.Ledger.AwardEP(guild, main, { P1 }, 100, "bonus", T0, OFFICER)
    ns.Ledger.AwardEP(guild, main, { P2, P3 }, 50, "bonus", T0, OFFICER)
    ns.Ledger.AwardEP(guild, main, { P4 }, 40, "bonus", T0, OFFICER)
    ns.Ledger.ChargeGP(guild, main, P2, 50, "loot", T0, OFFICER)
    ns.Ledger.ChargeGP(guild, main, P3, 50, "loot", T0, OFFICER)
    ns.Ledger.AwardEP(guild, main, { P5 }, 300, "bonus", T0, OFFICER)

    local ranked = ns.Loot.Rank(guild, main, {
        { guid = P5, response = "greed", roll = 99 },
        { guid = P3, response = "need", roll = 80 },
        { guid = P6, response = "pass", roll = 100 },
        { guid = P4, response = "need", roll = 10 },
        { guid = P2, response = "need", roll = 20 },
        { guid = P1, response = "offSpec", roll = 1 },
        { guid = OTHER, roll = 50 },
    })
    local order = {}
    for i, c in ipairs(ranked) do order[i] = c.guid end
    check(table.concat(order, ",") == table.concat({ P3, P2, P4, P1, P5, P6, OTHER }, ","),
        "ranked by response, min EP, priority, roll; pass and no answer last")
    check(ranked[1].rank == 1 and ranked[5].rank == 5 and ranked[6].rank == nil and ranked[7].rank == nil,
        "pass and no answer aren't ranked")
    check(ranked[1].tie == "won" and ranked[2].tie == "lost", "a tie on priority: the higher roll wins it")
    check(ranked[3].tie == nil and ranked[3].belowMinEP and ranked[3].priority > ranked[1].priority,
        "below min EP: after the others of the same response, even with a better priority")
    check(not ranked[5].member and ranked[5].priority > ranked[4].priority, "a guest's greed comes after off-spec")
    -- A group's window, from what the master looter sends: the same order, ranks and ties.
    local sent = {}
    for i = #ranked, 1, -1 do
        local c = ranked[i]
        sent[#sent + 1] = { guid = c.guid, response = c.response, roll = c.roll, priority = c.priority,
            belowMinEP = c.belowMinEP, guest = not c.member }
    end
    local received = {}
    for _, m in ipairs(ns.Loot.CandidateMessages("d", sent)) do
        for _, c in ipairs(select(4, ns.Loot.ParseCandidates(m:sub(3)))) do received[#received + 1] = c end
    end
    ns.Loot.Order(received)
    local same = #received == #ranked
    for i, c in ipairs(received) do
        if c.guid ~= ranked[i].guid or c.rank ~= ranked[i].rank or c.tie ~= ranked[i].tie then same = false end
    end
    check(same, "a window ranks what the master looter sends as the master looter does")
    check(ns.Loot.CanWin("greed") and not ns.Loot.CanWin("pass") and not ns.Loot.CanWin(nil), "who can win")
    check(ns.Loot.UseOf("oneHand", "HUNTER", true, true) == "hunter", "a hunter's one-hander: hunter, whatever asked")
    check(ns.Loot.UseOf("oneHand", "WARRIOR", true, true) == "tank", "tank before off-hand")
    check(ns.Loot.UseOf("oneHand", "ROGUE", false, true) == "offHand", "a one-hander in the off-hand")
    check(ns.Loot.UseOf("mainHand", "ROGUE", false, true) == nil, "a main-hand weapon is never in the off-hand")
    check(ns.Loot.UseOf("shield", "HUNTER", false, false) == nil, "a hunter's shield: no use")
    check(ns.Loot.UseOf("major", "WARRIOR", true, false) == nil, "armour: no use")
    check(ns.Loot.UseOf("oneHand", "HUNTER", true, true, "greed") == nil
        and ns.Loot.UseOf("oneHand", "WARRIOR", true, true, "greed") == nil, "greed: the normal price, whatever the use")
    check(ns.Loot.UseOf("oneHand", "HUNTER", true, true, "pass") == nil
        and ns.Loot.UseOf("oneHand", "WARRIOR", true, true, "pass") == nil, "pass: no use")
    check(ns.Loot.UseOf("oneHand", "WARRIOR", true, false, nil) == "tank", "no response yet: the use shows")
    check(ns.Loot.UseOf("oneHand", "WARRIOR", true, true, "offSpec") == "tank", "off-spec keeps the use")
    local roll = ns.Loot.Roll({})
    check(roll >= 1 and roll <= 100 and roll % 1 == 0, "a roll is 1 to 100")
    -- Each candidate's roll is drawn among the numbers the item's others don't have: 100 players, 100 numbers.
    local candidates, seen, unique = {}, {}, true
    for _ = 1, 100 do
        local c = { roll = ns.Loot.Roll(candidates) }
        if c.roll < 1 or c.roll > 100 or seen[c.roll] then unique = false end
        seen[c.roll] = true
        candidates[#candidates + 1] = c
    end
    check(unique, "an item's rolls are all different")
    check(ns.Loot.Roll({ { roll = 7 }, {} }) ~= 7, "a roll another candidate has is never drawn again")

    -- A random roll: those who want it by their roll alone, below min EP or a guest alike, no tie.
    local random = ns.Loot.Rank(guild, main, {
        { guid = P1, response = "need", roll = 30 },
        { guid = P2, response = "need", roll = 20 },
        { guid = P3, response = "need", roll = 10 },
        { guid = P4, response = "need", roll = 90 },
        { guid = P5, response = "need", roll = 60 },
        { guid = P6, response = "pass", roll = 100 },
    }, true)
    local byRoll = {}
    for i, c in ipairs(random) do byRoll[i] = c.guid end
    check(table.concat(byRoll, ",") == table.concat({ P4, P5, P1, P2, P3, P6 }, ","),
        "a random roll: by the roll alone, whatever the priority, min EP or roster; pass last")
    check(random[1].rank == 1 and random[5].rank == 5 and random[6].rank == nil and not random[1].belowMinEP,
        "a random roll: ranked, nobody below min EP")
    local tied = false
    for _, c in ipairs(random) do tied = tied or c.tie ~= nil end
    check(not tied, "a random roll has no tie: P2 and P3's equal priority doesn't count")
    -- A group's window: the random flag in what the master looter sends, the same order.
    local sentRandom = {}
    for i = #random, 1, -1 do
        local c = random[i]
        sentRandom[#sentRandom + 1] = { guid = c.guid, response = c.response, roll = c.roll, random = true }
    end
    local seenRandom = {}
    for _, m in ipairs(ns.Loot.CandidateMessages("d", sentRandom)) do
        for _, c in ipairs(select(4, ns.Loot.ParseCandidates(m:sub(3)))) do seenRandom[#seenRandom + 1] = c end
    end
    check(seenRandom[1].random == true and seenRandom[1].priority == nil, "a window hears it's a random roll")
    ns.Loot.Order(seenRandom, true)
    local sameRandom = true
    for i, c in ipairs(seenRandom) do
        if c.guid ~= random[i].guid or c.rank ~= random[i].rank then sameRandom = false end
    end
    check(sameRandom, "a window ranks a random roll as the master looter does")
end

-- Loot messages --------------------------------------------------------------------------------------

do
    local Loot = ns.Loot
    local link = "|cffa335ee|Hitem:19137::::::::60:::::|h[Onslaught; Girdle]|h|r"
    local gps = { [""] = { need = 417, offSpec = 0, greed = 104.4 }, tank = { need = 139, offSpec = 0, greed = 35 } }
    local message = Loot.RollMessage("1a2b-3", 30, gps, "Main; raid", link)
    check(message == "R;1a2b-3;30;d=417/0/104.4,t=139/0/35;Main, raid;" .. link, "roll message: " .. message)
    local roll = Loot.ParseRoll(message:sub(3))
    check(roll ~= nil and roll.id == "1a2b-3" and roll.seconds == 30 and roll.roster == "Main, raid"
        and roll.link == link, "roll parsed, the link whole with its ;")
    check(roll ~= nil and roll.gps[""].need == 417 and roll.gps[""].greed == 104.4 and roll.gps.tank.need == 139
        and roll.gps.hunter == nil, "roll GPs parsed, decimals kept")
    check(roll ~= nil and next(roll.closed) == nil, "a roll with every answer open")
    local noPrice = Loot.ParseRoll(Loot.RollMessage("x", 20, {}, "R", link):sub(3))
    check(noPrice ~= nil and next(noPrice.gps) == nil, "a roll without a price")
    local closedSettings = ns.Prices.Settings({ priceSettings = { offSpecRoll = { value = false } } })
    local closed = Loot.Closed(closedSettings)
    check(closed.offSpec and not closed.greed, "off-spec turned off in the ruleset")
    local closedMessage = Loot.RollMessage("x", 20, gps, "R", link, closed)
    check(closedMessage == "R;x;20;d=417/0/104.4,t=139/0/35,!o;R;" .. link, "roll message, off-spec off: " .. closedMessage)
    local closedRoll = Loot.ParseRoll(closedMessage:sub(3))
    check(closedRoll ~= nil and closedRoll.closed.offSpec and not closedRoll.closed.greed and closedRoll.gps.tank.need == 139,
        "the answers turned off come back, the GPs too")
    local bothOff = Loot.ParseRoll(Loot.RollMessage("x", 20, {}, "R", link, { offSpec = true, greed = true }):sub(3))
    check(bothOff ~= nil and bothOff.closed.offSpec and bothOff.closed.greed and next(bothOff.gps) == nil,
        "both turned off, without a price")
    local randomMessage = Loot.RollMessage("x", 20, {}, "R", link, { offSpec = true, greed = true }, true)
    check(randomMessage == "R;x;20;!ogr;R;" .. link, "a random roll: no GPs, off-spec and greed off: " .. randomMessage)
    local randomRoll = Loot.ParseRoll(randomMessage:sub(3))
    check(randomRoll ~= nil and randomRoll.random and randomRoll.closed.offSpec and randomRoll.closed.greed
        and next(randomRoll.gps) == nil, "a random roll comes back as one, need and pass only")
    check(not bothOff.random, "a roll isn't random unless sent so")
    check(not next(Loot.Closed(ns.Prices.Settings({}))), "by default, every answer is open")
    check(Loot.ParseRoll("x;20;;R;not a link") == nil and Loot.ParseRoll("x;soon;;R;" .. link) == nil,
        "a bad roll is refused")
    local long = Loot.RollMessage("x", 30, gps, ("A very long roster name "):rep(20), link)
    check(#long <= Loot.MAX_MESSAGE and Loot.ParseRoll(long:sub(3)).link == link, "a long roster name is cut")
    local named = "1234-0ABCDEF1-67a1b2c3-00000001#12"
    local withDrop = Loot.RollMessage(named, 30, gps, ("A very long roster name "):rep(20), link)
    local rollWithDrop = Loot.ParseRoll(withDrop:sub(3))
    check(#withDrop <= Loot.MAX_MESSAGE and rollWithDrop ~= nil and rollWithDrop.id == named
        and rollWithDrop.id:match("^(.+)#%d+$") == "1234-0ABCDEF1-67a1b2c3-00000001",
        "an item named by its drop: it fits, and its drop comes back")

    local list = {}
    for i = 1, 40 do
        list[i] = { name = ("Player%02d Surname"):format(i), priority = i / 7, rank = i % 10 ~= 0 and i or nil }
    end
    local messages = Loot.PriorityMessages(list)
    local all, fits, players = {}, true, nil
    for _, m in ipairs(messages) do
        if #m > Loot.MAX_MESSAGE then fits = false end
        local n, part = Loot.ParsePriorities(m:sub(3))
        players = n
        for _, p in ipairs(part) do all[#all + 1] = p end
    end
    check(#messages > 1 and fits, ("40 priorities: %d messages, each short enough"):format(#messages))
    check(players == 40 and #all == 40, "every priority comes back")
    check(all[7].name == "Player07 Surname" and all[7].priority == 1 and all[7].rank == 7 and all[10].rank == nil,
        "a priority: name, value to 2 decimals, rank, none for a guest")

    local ids = {}
    for i = 1, 60 do ids[i] = ("%x-%d"):format(1700000000, i) end
    local received = Loot.ReceivedMessages(ids)
    local back = {}
    for _, m in ipairs(received) do
        check(#m <= Loot.MAX_MESSAGE, "received message short enough")
        for _, id in ipairs(Loot.Split(m:sub(3), ",")) do back[#back + 1] = id end
    end
    check(#back == 60 and back[60] == ids[60], "every item received comes back")

    local id, response, tank, offHand = Loot.ParseAnswer(Loot.AnswerMessage("1a2b-3", "offSpec", true, false):sub(3))
    check(id == "1a2b-3" and response == "offSpec" and tank == true and offHand == false, "answer round trip")
    check(Loot.ParseAnswer("x;maybe;0;0") == nil and Loot.ParseAnswer("x;need;0") == nil, "a bad answer is refused")

    -- The master looter's list, shown to the group.
    local drop = "1234-0ABCDEF1-67a1b2c3-00000001"
    local viewItem = Loot.ParseViewItem(Loot.ViewItemMessage({ drop = drop, roster = "roster-1", state = "o",
        ends = 1790000023, id = "67a1b2c3-4", link = link }):sub(3))
    check(viewItem ~= nil and viewItem.drop == drop and viewItem.roster == "roster-1" and viewItem.state == "o"
        and viewItem.ends == 1790000023 and viewItem.id == "67a1b2c3-4" and viewItem.link == link,
        "listed item round trip, open until its end, with its name in the answers")
    local notSent = Loot.ParseViewItem(Loot.ViewItemMessage({ drop = drop, roster = "", state = "n", id = "",
        link = link }):sub(3))
    check(notSent ~= nil and notSent.roster == "" and notSent.state == "n" and notSent.ends == nil and notSent.id == "",
        "listed item without a roster, not sent")
    check(Loot.ParseViewItem(drop .. ";r;x;;" .. link) == nil and Loot.ParseViewItem(drop .. ";r;n;;no link") == nil,
        "a bad listed item is refused")

    local drops = {}
    for i = 1, 20 do drops[i] = ("1234-0ABCDEF1-67a1b2c3-%08x"):format(i) end
    local listMessages, listed, inTurn = Loot.ListMessages(drops), {}, true
    for i, m in ipairs(listMessages) do
        check(#m <= Loot.MAX_MESSAGE, "list message short enough")
        local part, parts, some = Loot.ParseList(m:sub(3))
        inTurn = inTurn and part == i and parts == #listMessages
        for _, d in ipairs(some or {}) do listed[#listed + 1] = d end
    end
    check(#listMessages > 1 and inTurn, ("20 items listed: %d parts, in turn"):format(#listMessages))
    check(#listed == 20 and listed[1] == drops[1] and listed[20] == drops[20], "every item listed comes back")
    local emptyList = Loot.ListMessages({})
    local emptyPart, emptyParts, noDrops = Loot.ParseList(emptyList[1]:sub(3))
    check(#emptyList == 1 and emptyPart == 1 and emptyParts == 1 and noDrops ~= nil and #noDrops == 0,
        "an empty list: one part, no item")
    check(Loot.ParseList("2/1;" .. drop) == nil and Loot.ParseList("0/1;") == nil and Loot.ParseList("x") == nil,
        "a bad list is refused")

    local candidates = {}
    for i = 1, 40 do
        candidates[i] = { guid = ("Player-1234-%08X"):format(i), response = ({ "need", "offSpec", "greed", "pass" })[i % 4 + 1],
            roll = i * 2, tank = i == 3, offHand = i == 5, addon = i % 2 == 0, byHand = i == 7, priority = i / 7,
            belowMinEP = i == 11, guest = i == 12 }
    end
    candidates[40].response, candidates[40].roll = nil, nil
    local candidateMessages = Loot.CandidateMessages(drop, candidates)
    local back2, fits2, partCount = {}, true, nil
    for i, m in ipairs(candidateMessages) do
        if #m > Loot.MAX_MESSAGE then fits2 = false end
        local d, part, parts, partList = Loot.ParseCandidates(m:sub(3))
        check(d == drop and part == i, "candidates part " .. i)
        partCount = parts
        for _, c in ipairs(partList or {}) do back2[#back2 + 1] = c end
    end
    check(#candidateMessages > 1 and fits2 and partCount == #candidateMessages,
        ("40 candidates: %d messages, each short enough"):format(#candidateMessages))
    check(#back2 == 40 and back2[3].guid == candidates[3].guid and back2[3].tank and not back2[3].offHand
        and back2[5].offHand and back2[7].byHand and back2[2].addon and not back2[1].addon
        and back2[2].response == candidates[2].response and back2[2].roll == 4,
        "every candidate comes back, with its response, roll and flags")
    check(back2[40].response == nil and back2[40].roll == nil, "a candidate without a response or roll")
    check(back2[7].priority == 1 and back2[11].belowMinEP and not back2[10].belowMinEP and back2[12].guest
        and not back2[13].guest, "what the master looter ranks by comes back: priority to 2 decimals, notes")
    local unranked = select(4, Loot.ParseCandidates(Loot.CandidateMessages(drop, { { guid = "Player-1-2", response = "need" } })[1]:sub(3)))
    check(unranked ~= nil and unranked[1].priority == nil, "without a roster: no priority")
    local changedMessages = Loot.CandidateMessages(drop, { candidates[1], candidates[2] }, true)
    local _, c0, cn, changedList = Loot.ParseCandidates(changedMessages[1]:sub(3))
    check(#changedMessages == 1 and c0 == 0 and cn == 0 and changedList ~= nil and #changedList == 2,
        "candidates changed: part 0 of 0, only them")
    check(#Loot.CandidateMessages(drop, {}, true) == 0, "nothing changed: no message")
    local part = Loot.CandidatePart(candidates[8])
    check(Loot.PartWithPriority(part, 2.5) == Loot.CandidatePart({ guid = candidates[8].guid,
        response = candidates[8].response, roll = candidates[8].roll, tank = candidates[8].tank,
        offHand = candidates[8].offHand, addon = candidates[8].addon, byHand = candidates[8].byHand, priority = 2.5,
        belowMinEP = candidates[8].belowMinEP, guest = candidates[8].guest }), "a candidate's part with their new priority")
    local _, _, _, notEligible = Loot.ParseCandidates(Loot.CandidateMessages(drop, { { guid = "Player-1-2",
        response = "pass", notEligible = true } })[1]:sub(3))
    check(notEligible ~= nil and notEligible[1].notEligible and notEligible[1].response == "pass",
        "a candidate not eligible comes back so")
    local names = { ["Guerrier"] = "WARRIOR", ["Paladin"] = "PALADIN", ["Prêtre"] = "PRIEST" }
    local allowed = Loot.AllowedClasses({ "Tête", "Classes : Guerrier, Prêtre", "Niveau 60 requis" }, "Classes : %s",
        ", ", names)
    check(allowed ~= nil and allowed.WARRIOR and allowed.PRIEST and not allowed.PALADIN,
        "an item's classes, from its tooltip line, French")
    check(Loot.AllowedClasses({ "Head", "Plate" }, "Classes: %s", ", ", names) == nil, "no class line: any class")
    check(Loot.AllowedClasses({ "Classes: Mage (100%)" }, "Classes: %s", ", ", names) == nil,
        "a class line with no known class: any class")
    local many = {}
    for i = 1, 30 do many[i] = ("Firstname%02d Surname"):format(i) end
    local ineligible = Loot.IneligibleMessages("drop#3", "loot", many)
    local namesBack, allFit = {}, true
    for _, text in ipairs(ineligible) do
        allFit = allFit and #text <= Loot.MAX_MESSAGE
        local itemId, reason, got = Loot.ParseIneligible(text:sub(3))
        allFit = allFit and itemId == "drop#3" and reason == "loot"
        for _, name in ipairs(got) do namesBack[#namesBack + 1] = name end
    end
    check(#ineligible > 1 and allFit and #namesBack == 30 and namesBack[30] == many[30],
        "those not eligible, in parts within the size, come back with the item and reason")
    local _, classReason = Loot.ParseIneligible(Loot.IneligibleMessages("i", "class", { "A" })[1]:sub(3))
    check(classReason == "class", "not for their class comes back so")
    check(Loot.ParseIneligible("i;z;A") == nil, "an unknown reason isn't read")
    local none = Loot.CandidateMessages(drop, {})
    local _, p1, pn, empty = Loot.ParseCandidates(none[1]:sub(3))
    check(#none == 1 and p1 == 1 and pn == 1 and empty ~= nil and #empty == 0, "no candidate: one empty part")

    local wDrop, winner = Loot.ParseWinner(Loot.WinnerMessage(drop,
        { guid = "Player-1234-0000000A", outcome = "offSpec", use = "tank", gp = 104.5, priority = 1.234 }):sub(3))
    check(wDrop == drop and winner ~= nil and winner.guid == "Player-1234-0000000A" and winner.outcome == "offSpec"
        and winner.use == "tank" and winner.gp == 104.5 and winner.priority == 1.23,
        "winner round trip, with their new priority to 2 decimals")
    local _, bank = Loot.ParseWinner(Loot.WinnerMessage(drop, { guid = "Player-1234-0000000B", outcome = "bank" }):sub(3))
    check(bank ~= nil and bank.outcome == "bank" and bank.use == nil and bank.gp == nil and bank.priority == nil,
        "a bank winner, no GP nor priority")
    local nDrop, nobody = Loot.ParseWinner(Loot.WinnerMessage(drop):sub(3))
    check(nDrop == drop and nobody == nil, "no winner: an award undone")
    check(Loot.ParseWinner(drop .. ";Player-1;maybe;;10;") == nil and Loot.ParseWinner(drop .. ";Player-1;need;wing;10;")
        == nil and Loot.ParseWinner(drop .. ";Player-1;need;;10;high") == nil, "a bad winner is refused")
end

-- Export ---------------------------------------------------------------------------------------------

do
    local Export = ns.Export
    check(Export.Field("a,b", ",") == '"a,b"' and Export.Field("a,b", "\t") == "a,b", "a field is quoted when it holds the separator")
    check(Export.Field('say "hi"', "\t") == '"say ""hi"""' and Export.Field("a\nb", ",") == '"a\nb"',
        "a quote or a line break is quoted, its quotes doubled")
    check(Export.Field(nil, ",") == "" and Export.Field(12, ",") == "12", "nothing is empty, a number its digits")
    check(Export.Plain("|cffa335ee|Hitem:19019::::|h[Thunderfury]|h|r") == "[Thunderfury]"
        and Export.Plain("a || b") == "a | b", "a link keeps its text, colours go")

    local guild, main = fresh({ startingEP = 0, baseGP = 100 })
    ns.Characters.Record(guild, P1, "Ann Smith", "MAGE")
    ns.Characters.Record(guild, P2, "Bob, Jr", "WARRIOR")
    ns.Characters.Record(guild, OFFICER, "Olga", "PRIEST")
    ns.Rosters.AddMember(guild, main, P1, T0 + 1, OFFICER)
    local options = { separator = ",", date = function(t) return os.date("!%Y-%m-%d %H:%M:%S", t) end }
    local ep = ns.Ledger.Correct(guild, main, { P1, P2 }, "ep", 150, T0 + 2, OFFICER, "Raid, late")
    local link = "|cffa335ee|Hitem:19019::::|h[Thunderfury]|h|r"
    ns.Ledger.Award(guild, main, P1, link, "need", 120.5, T0 + 3, OFFICER, { use = "tank" })
    local wrong = ns.Ledger.Correct(guild, main, { P2 }, "gp", 10, T0 + 4, OFFICER, "Oops")
    ns.Ledger.Revert(guild, wrong, T0 + 5, OFFICER)
    ns.Ledger.Decay(guild, main, 10, T0 + 6, OFFICER, nil, "Weekly decay", "ep")

    local text, rows = Export.Standings(guild, { main }, options)
    local lines = {}
    for l in text:gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
    check(rows == 2 and #lines == 3, "a line a player of the ledger, after the header")
    check(lines[1] == "roster,roster_id,rank,name,player_id,class,member,ep,gp,priority", "the standings' header")
    check(lines[2] == ('Main,%s,1,"Bob, Jr",%s,WARRIOR,no,135.00,0.00,1.35'):format(main, P2),
        "by priority, a player who isn't a member too, their name quoted, with their ID: " .. lines[2])
    check(lines[3] == ("Main,%s,2,Ann Smith,%s,MAGE,yes,135.00,120.50,0.61"):format(main, P1), "a member: " .. lines[3])

    options.separator = "\t"
    options.describe = function(_, entry) return entry.kind == "decay" and "|cffffffffEP decay|r" or nil end
    text, rows = Export.Ledger(guild, { main }, options)
    lines = {}
    for l in text:gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
    local function fields(l)
        local list = {}
        for f in (l .. "\t"):gmatch("([^\t]*)\t") do list[#list + 1] = f end
        return list
    end
    local header = fields(lines[1])
    check(#header == #Export.LEDGER_COLUMNS and header[1] == "roster" and header[#header] == "description", "the ledger's header")
    local column = {}
    for i, name in ipairs(header) do column[name] = i end
    local byId = {}
    for i = 2, #lines do
        local f = fields(lines[i])
        check(#f == #header, "every line has every column: " .. lines[i])
        byId[f[column.id]] = f
    end
    check(rows == #lines - 1 and rows == #ns.Ledger.Entries(guild, main), "a line an entry of the roster")
    local first = fields(lines[2])
    check(first[column.kind] == "roster" and first[column.change] == "create" and first[column.time] == os.date("!%Y-%m-%d %H:%M:%S", T0),
        "the oldest first, with its change and time")
    local e = byId[ep]
    check(e and e[column.ep] == "150" and e[column.players] == "Ann Smith; Bob, Jr" and e[column.player_ids] == P1 .. "; " .. P2
        and e[column.note] == "Raid, late" and e[column.author] == "Olga" and e[column.author_id] == OFFICER
        and e[column.roster_id] == main and e[column.undone] == "no", "an EP correction, its players, note and author, with their IDs")
    local award
    for _, f in pairs(byId) do if f[column.item_id] == "19019" then award = f end end
    check(award and award[column.item] == "Thunderfury" and award[column.gp] == "120.5" and award[column.outcome] == "need"
        and award[column.use] == "tank", "an award: its item's ID and name, its GP, outcome and use")
    check(byId[wrong][column.undone] == "yes" and byId[wrong][column.gp] == "10", "an undone entry says so")
    local undo, decay
    for _, f in pairs(byId) do
        if f[column.kind] == "revert" then undo = f end
        if f[column.kind] == "decay" then decay = f end
    end
    check(undo[column.target] == wrong and undo[column.players] == "Bob, Jr" and undo[column.player_ids] == P2,
        "an undo names its entry and its players")
    check(decay[column.percent] == "10" and decay[column.only] == "ep" and decay[column.players] == "" and decay[column.player_ids] == ""
        and decay[column.description] == "EP decay", "a decay, for everyone, its description plain")
    check(select(1, Export.Ledger(guild, { main }, options)) == text, "the same ledger gives the same text")
end

-- Trusting the chain ---------------------------------------------------------------------------------

do
    -- The ledger proves who wrote an entry; it doesn't judge whether their rank allowed it. An entry written by a rank
    -- without the permission (a modified client) counts, under its author's name, and an officer undoes it.
    local guild, main = fresh()
    ns.Rosters.AddMember(guild, main, P2, T0 + 1, OFFICER)
    local wrong = ns.Ledger.Correct(guild, main, { P2 }, "ep", 100, T0 + 2, P1)
    local roster = ns.Rosters.Create(guild, "Mine", T0 + 3, P1)
    check(near(ns.Standings.Balances(guild, main)[P2].ep, 100) and guild.rosters[roster] ~= nil,
        "an entry its author's rank doesn't allow still counts")
    check(guild.entries[wrong].author == P1, "under its author's name")
    ns.Ledger.Revert(guild, wrong, T0 + 4, OFFICER)
    check(ns.Standings.Balances(guild, main)[P2] == nil and ns.Ledger.RevertedSet(guild, main)[wrong],
        "an officer undoes it")
end

-- Dates ----------------------------------------------------------------------------------------------

do
    local Store = ns.Store
    local t = os.time({ year = 2026, month = 12, day = 31, hour = 21, min = 5 })
    local function show(style, withTime, format) return os.date(Store.DatePattern(style, withTime, format), t) end
    check(show("long", true, "dmy") == "31/12/2026 21:05" and show("short", false, "dmy") == "31/12/26"
        and show("noYear", true, "dmy") == "31/12 21:05", "day first")
    check(show("long", false, "mdy") == "12/31/2026" and show("noYear", true, "mdy") == "12/31 21:05", "month first")
    check(show("long", true, "ymd") == "2026-12-31 21:05" and show("short", false, "ymd") == "26-12-31"
        and show("noYear", false, "ymd") == "12-31", "year first")
    ns.settings = { dateFormat = "mdy" }
    check(show("long") == "12/31/2026", "the setting's format without one")
    ns.settings = { dateFormat = "unknown" }
    check(show("long") == "31/12/2026", "day first for an unknown format")
    ns.settings = nil
end

print(("%d checks, %d failed"):format(checks, failures))
if failures > 0 then os.exit(1) end
print("ALL MODEL CHECKS PASSED")
