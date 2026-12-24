-- luacheck: ignore 211 212
---@diagnostic disable: undefined-global
-- Offline suite: who runs a raid (a session) once its leader is gone. Players run the real raid code (Core/Current.lua
-- and Core/Witnessing.lua, unchanged) against each other, over a simulated clock and group: the leader passing the lead,
-- leaving the group, going offline and coming back, the group breaking up, a day later. Each player loads their own
-- copy of the add-on's files, as each game client does, again at each login; what a character saves (ns.db.char) stays.
-- They share one ledger, as if sync were instant: sync is Sync-Test's. What isn't the raid's is simulated: signatures
-- (taken as good), the guild list, whispers, and the popups (recorded; a test answers them as the player would).
-- Run from the add-on root: lua Tests/Raid-Test.lua [root]

local root = (arg and arg[1]) or "."
dofile(root .. "/Tests/Support/Bit.lua")

local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then
        failures = failures + 1
        print("FAIL " .. label)
    end
end

-- Clock and timers ------------------------------------------------------------------------------

local now = 0
local timers, timerSeq = {}, 0
local errors = {}
local guild

---The shared ledger as new to every client: each keeps the order of the entries table it last saw (Ledger), here written
---by others too; a new table makes each build it again, as entries coming by sync would.
local function fresh()
    if not guild then return end
    local entries = {}
    for id, entry in pairs(guild.entries) do entries[id] = entry end
    guild.entries = entries
end

local function at(t, fn)
    timerSeq = timerSeq + 1
    timers[#timers + 1] = { t = t, seq = timerSeq, fn = fn }
end

---Runs the timers due until `limit` (seconds), in time order, then sets the clock there.
local function runUntil(limit)
    while true do
        local best, bestIndex
        for i, timer in ipairs(timers) do
            if not best or timer.t < best.t or (timer.t == best.t and timer.seq < best.seq) then best, bestIndex = timer, i end
        end
        if not best or best.t > limit then break end
        table.remove(timers, bestIndex)
        if best.t > now then now = best.t end
        fresh()
        local ok, err = pcall(best.fn)
        if not ok then errors[#errors + 1] = tostring(err) end
    end
    now = limit
end

local function wait(seconds) runUntil(now + seconds) end

-- 17/12/2026 at 19:00 UTC on the realm's clock (a day starts at 0:00 UTC here: no C_DateAndTime).
local BASE = 20804 * 86400 + 19 * 3600
local DAY = 86400

-- World -----------------------------------------------------------------------------------------

local KEY = "club:1"
local players, byName = {}, {}
-- The game's groups: { members = { player... }, leader = player, looter = player? }.

local FILES = {
    "Crypto/Slicing.lua", "Crypto/SHA512.lua", "Crypto/Ed25519.lua", "Core/Canonical.lua", "Core/Keys.lua", "Core/Store.lua",
    "Core/Ids.lua", "Core/Versions.lua", "Core/Sync.lua", "Core/Characters.lua", "Core/Ledger.lua", "Core/State.lua",
    "Core/Sandbox.lua", "Core/Rosters.lua", "Core/Sessions.lua", "Core/Standings.lua", "Core/Prices.lua",
    "Core/Rulesets.lua", "Core/Permissions.lua", "Core/Registry.lua", "Core/Witnessing.lua", "Core/Current.lua",
}

local LOOT_MASTER = 2

---The player a unit token names, for `self`.
local function unitOf(self, unit)
    if unit == "player" then return self end
    local i = type(unit) == "string" and tonumber(unit:match("^raid(%d+)$"))
    return i and self.group and self.group.members[i] or nil
end

local function groupChanged(group)
    for _, member in ipairs(group.members) do
        if member.online and member.client then
            fresh()
            member.client.Current.CheckSessions()
        end
    end
end

local function deliverLater(fn)
    at(now + 0.05, function()
        local ok, err = pcall(fn)
        if not ok then errors[#errors + 1] = tostring(err) end
    end)
end

---A fresh copy of the add-on for a player, as the game loads it at login: its saved character data kept.
local function load(player)
    local ns
    local env = setmetatable({
        GetTime = function() return now end,
        GetServerTime = function() return BASE + math.floor(now) end,
        time = function() return BASE + math.floor(now) end,
        date = os.date,
        C_Timer = {
            After = function(delay, fn)
                local client = ns
                at(now + math.max(delay, 0), function() if player.client == client then fn() end end)
            end,
            NewTicker = function(delay, fn)
                local ticker, client = {}, ns
                function ticker:Cancel() self.cancelled = true end
                local function tick()
                    if ticker.cancelled or player.client ~= client then return end
                    fn(ticker)
                    if not ticker.cancelled then at(now + delay, tick) end
                end
                at(now + delay, tick)
                return ticker
            end,
        },
        IsInGuild = function() return true end,
        IsInGroup = function() return player.group ~= nil end,
        IsInRaid = function() return player.group ~= nil end,
        IsInInstance = function()
            if player.instance then return true, player.instance end
            return false, "none"
        end,
        GetNumGroupMembers = function() return player.group and #player.group.members or 0 end,
        GetRaidRosterInfo = function(i)
            local member = player.group.members[i]
            return member.name, 0, 1, 60, "Warrior", "WARRIOR", "Molten Core", member.online
        end,
        UnitIsUnit = function(a, b) return unitOf(player, a) == unitOf(player, b) end,
        UnitGUID = function(unit) local p = unitOf(player, unit) return p and p.guid end,
        UnitFullName = function(unit)
            local p = unitOf(player, unit)
            if not p then return nil end
            return p.name:match("^(%S+) (%S+)$")
        end,
        UnitClass = function() return "Warrior", "WARRIOR" end,
        UnitGroupRolesAssigned = function() return "NONE" end,
        UnitIsGroupLeader = function(unit)
            local p = unitOf(player, unit)
            return p ~= nil and player.group ~= nil and player.group.leader == p
        end,
        UnitIsConnected = function(unit) local p = unitOf(player, unit) return p and p.online end,
        issecretvalue = function() return false end,
        C_Club = { GetGuildClubId = function() return 1 end },
        C_PartyInfo = {
            GetLootMethod = function()
                local group = player.group
                if not group or not group.looter then return 0 end
                for i, member in ipairs(group.members) do
                    if member == group.looter then return LOOT_MASTER, nil, i end
                end
                return 0
            end,
        },
        Enum = { LootMethod = { Masterlooter = LOOT_MASTER } },
    }, { __index = _G })
    ns = {
        L = setmetatable({}, { __index = function(_, text) return text end }),
        Version = "0.5.0",
        Print = function(text) player.prints[#player.prints + 1] = text end,
        Changed = function() end,
    }
    for _, file in ipairs(FILES) do
        local chunk = assert(loadfile(root .. "/" .. file))
        setfenv(chunk, env)
        chunk("Prorata", ns)
    end
    ns.data = { guilds = { [KEY] = guild }, chosenRosters = {}, favoriteRosters = {} }
    ns.db = { char = player.saved }
    ns.settings = {}
    -- Signatures: taken as good, each character its own key, registered.
    ns.Sessions.Witnessed = function() return true end
    ns.Sessions.Witness = function(_, _, by) return { by = by, pubkey = "key " .. by, sig = "good" } end
    ns.Sessions.ValidWitness = function(w) return type(w) == "table" end
    ns.Sessions.Checks = function() return true end
    ns.Signing = { Run = function(task, done) task() done() end, Add = function() end }
    ns.Keys.Public = function() return "key " .. player.guid end
    ns.Registry.Record = function() return true end
    ns.Registry.SharesKey = function() return false end
    ns.Versions.Of = function() return { protocol = ns.Versions.PROTOCOL } end
    ns.Sandbox.Mode = function() return nil end
    ns.Current.GuildMembers = function()
        local list = {}
        for _, other in ipairs(players) do
            list[#list + 1] = { guid = other.guid, name = other.name, online = other.online, rankIndex = 5 }
        end
        return list
    end
    -- Messages: whispers reach the player named, the guild's channel everyone online.
    ns.Live = {
        Greeted = function() return true end,
        Syncing = function() return false end,
        Whisper = function(kind, target, ...)
            local args, n = { ... }, select("#", ...)
            local to = byName[target]
            deliverLater(function()
                if not to or not to.online or not player.online then return end
                local them = to.client
                if kind == "W" then
                    them.Witnessing.OnAsk(player.guid, "key " .. player.guid, unpack(args, 1, n))
                elseif kind == "V" then
                    them.Witnessing.OnWitness(player.guid, unpack(args, 1, n))
                elseif kind == "D" then
                    them.Current.OnGroupGone(player.guid, unpack(args, 1, n))
                end
            end)
        end,
        HandOver = function(guildKey, session)
            for _, other in ipairs(players) do
                if other ~= player then
                    deliverLater(function()
                        if other.online and player.online then other.client.Current.OnHandOver(player.guid, guildKey, session) end
                    end)
                end
            end
        end,
    }
    -- The popups: recorded, open until answered or taken away.
    ns.RaidPopups = {
        Left = function(id, text) player.popups[#player.popups + 1] = { which = "left", id = id, text = text, open = true } end,
        Continue = function(id, text)
            player.popups[#player.popups + 1] = { which = "continue", id = id, text = text, open = true }
        end,
        Info = function(text) player.popups[#player.popups + 1] = { which = "info", text = text, open = true } end,
        Hide = function(id)
            for _, popup in ipairs(player.popups) do
                if popup.id == id then popup.open = false end
            end
        end,
    }
    player.client = ns
    return ns
end

local function newPlayer(name, n)
    local player = { name = name, guid = ("Player-1-%08X"):format(n), online = false, prints = {}, popups = {}, saved = {} }
    players[#players + 1] = player
    byName[name] = player
    return player
end

---Logs a player in: the add-on loaded again, the login checked, then a check every 10 s (Core.lua).
local function login(player)
    player.online = true
    local ns = load(player)
    -- Their key, as the ledger registers it.
    guild.keys = guild.keys or {}
    guild.keys[player.guid] = guild.keys[player.guid] or { ["key " .. player.guid] = true }
    ns.Current.OnLogin()
    fresh()
    ns.Current.CheckSessions()
    local client = ns
    local function tick()
        if player.client ~= client or not player.online then return end
        client.Current.CheckSessions()
        at(now + 10, tick)
    end
    at(now + 10, tick)
    if player.group then groupChanged(player.group) end
end

---Logs a player out: their popups go; the game gives their lead to the next member online.
local function logout(player)
    player.online = false
    player.client = nil
    for _, popup in ipairs(player.popups) do popup.open = false end
    local group = player.group
    if not group then return end
    if group.leader == player then
        for _, member in ipairs(group.members) do
            if member.online then group.leader = member break end
        end
    end
    groupChanged(group)
end

local function form(leader, ...)
    local group = { members = { leader }, leader = leader, looter = leader }
    leader.group = group
    for _, member in ipairs({ ... }) do
        group.members[#group.members + 1] = member
        member.group = group
    end
    groupChanged(group)
    return group
end

---Leaves the group; the game gives the lead to the next member online, and dissolves a group left with one.
local function leave(player)
    local group = player.group
    if not group then return end
    for i, member in ipairs(group.members) do
        if member == player then table.remove(group.members, i) break end
    end
    player.group = nil
    if group.leader == player then
        group.leader = nil
        for _, member in ipairs(group.members) do
            if member.online then group.leader = member break end
        end
        group.leader = group.leader or group.members[1]
    end
    if group.looter == player then group.looter = group.leader end
    if #group.members < 2 then
        for _, member in ipairs(group.members) do member.group = nil end
        local last = group.members[1]
        group.members = {}
        if last and last.online then last.client.Current.CheckSessions() end
    else
        groupChanged(group)
    end
    if player.online then player.client.Current.CheckSessions() end
end

local function join(player, group)
    group.members[#group.members + 1] = player
    player.group = group
    groupChanged(group)
end

local function passLead(group, to)
    group.leader = to
    group.looter = to
    groupChanged(group)
end

-- Reading the outcome ---------------------------------------------------------------------------

local roster

local function session(id) return guild.sessions[id] or {} end

local function epOf(player)
    fresh()
    local balances = players[1].client and players[1].client.Standings.Balances(guild, roster)
        or player.client.Standings.Balances(guild, roster)
    return balances[player.guid] and balances[player.guid].ep or 0
end

local function open(player, which)
    for _, popup in ipairs(player.popups) do
        if popup.open and popup.which == which then return popup end
    end
end

local function infos(player, pattern)
    local n = 0
    for _, popup in ipairs(player.popups) do
        if popup.which == "info" and popup.text:find(pattern, 1, true) then n = n + 1 end
    end
    return n
end

---Answers a popup as the player would. Left: "end" or "keep"; Continue: "continue" or "end" (closing it ends it too).
local function answer(player, popup, choice)
    if not popup then return end
    popup.open = false
    fresh()
    local Current = player.client.Current
    if popup.which == "left" then
        if choice == "end" then Current.EndRaid(popup.id) else Current.HandOver(popup.id) end
    elseif popup.which == "continue" then
        if choice == "continue" then Current.ContinueRaid(popup.id) else Current.EndRaid(popup.id) end
    end
end

local function anyOpen(player)
    for _, popup in ipairs(player.popups) do
        if popup.open and popup.which ~= "info" then return true end
    end
    return false
end

-- RAID_TEST_LOG=1 prints each player's chat lines and popups after each scenario.
local verbose = os.getenv("RAID_TEST_LOG") ~= nil

local function noErrors(label)
    check(not errors[1], label .. ": no error" .. (errors[1] and (": " .. errors[1]) or ""))
    if not verbose then return end
    print("== " .. label)
    for _, p in ipairs(players) do
        for _, line in ipairs(p.prints) do print("   " .. p.name .. " chat: " .. line) end
        for _, popup in ipairs(p.popups) do
            print("   " .. p.name .. " popup " .. popup.which .. (popup.open and " (open)" or "") .. ": " .. popup.text)
        end
    end
end

-- A new world each scenario: five players of one guild, nobody online, one roster.
local A, B, C, D, E

local function reset()
    timers, errors, now, players, byName = {}, {}, 0, {}, {}
    guild = nil
    A, B, C, D, E = newPlayer("Alda Raid", 1), newPlayer("Bram Stone", 2), newPlayer("Cara Vale", 3),
        newPlayer("Dov Hill", 4), newPlayer("Eli Moss", 5)
    local ns = {}
    for _, file in ipairs(FILES) do
        if file ~= "Core/Witnessing.lua" and file ~= "Core/Current.lua" then assert(loadfile(root .. "/" .. file))("Prorata", ns) end
    end
    guild = ns.Store.NewGuild()
    roster = ns.Rosters.Create(guild, "Main", BASE - DAY, "Player-1-0000FFFF")
end

---A raid started by A, leading a group of A, B, C, D, master loot on A; everyone online. Its ID.
local function raid()
    for _, p in ipairs({ A, B, C, D }) do login(p) end
    form(A, B, C, D)
    local id
    A.client.Current.StartSession(roster, true, nil, nil, function(started) id = started end)
    -- Everyone's next check (every 10 s) sees it.
    wait(15)
    check(id ~= nil and session(id) ~= nil and not session(id).ended, "setup: the raid starts, witnessed")
    return id
end

-- Scenarios -------------------------------------------------------------------------------------

do -- A raid starts: everyone in the group is told, the starter not; everyone gets the EP once.
    reset()
    local id = raid()
    wait(20)
    check(infos(B, "has started") == 1 and infos(C, "has started") == 1 and infos(D, "has started") == 1,
        "start: B, C and D are told the raid started, once")
    check(infos(A, "has started") == 0, "start: A, who started it, isn't told")
    local ep = epOf(B)
    check(ep > 0 and epOf(A) == ep and epOf(D) == ep, "start: everyone gets the raid's EP (" .. ep .. ")")
    noErrors("start")
end

do -- The lead passes, its leader staying in the group: the new leader takes it over silently, A signing.
    reset()
    local id = raid()
    passLead(A.group, B)
    wait(15)
    check(session(id).leader == B.guid, "lead passed: B leads the raid now")
    check(infos(B, "managing the Prorata raid") == 1, "lead passed: B is told they manage it")
    check(not anyOpen(A) and not anyOpen(B) and not anyOpen(C), "lead passed: no question to anyone")
    noErrors("lead passed")
end

do -- Its leader leaves the group and ends it.
    reset()
    local id = raid()
    leave(A)
    wait(5)
    local popup = open(A, "left")
    check(popup ~= nil, "leader leaves: A is asked whether to end it")
    check(not anyOpen(B) and not anyOpen(C) and not anyOpen(D), "leader leaves: nobody else is asked anything")
    answer(A, popup, "end")
    wait(15)
    check(session(id).ended ~= nil, "leader leaves, ends it: the raid is ended")
    check(infos(B, "has ended") == 1 and infos(C, "has ended") == 1, "leader leaves, ends it: B and C are told")
    check(infos(A, "has ended") == 0, "leader leaves, ends it: A, who ended it, isn't told")
    noErrors("leader leaves, ends it")
end

do -- Its leader leaves the group and doesn't end it: the group's leader takes it over, at once, with two witnesses.
    reset()
    local id = raid()
    leave(A)
    wait(5)
    answer(A, open(A, "left"), "keep")
    wait(20)
    check(session(id).leader == B.guid, "leader leaves, keeps it: B, the group's leader now, leads the raid")
    check(infos(B, "managing the Prorata raid") == 1, "leader leaves, keeps it: B is told they manage it")
    check(not anyOpen(B), "leader leaves, keeps it: B is asked nothing")
    -- E joins later: the raid's EP, from B now.
    login(E)
    join(E, B.group)
    wait(20)
    check(epOf(E) > 0, "leader leaves, keeps it: a player who joins later gets the raid's EP")
    noErrors("leader leaves, keeps it")
end

do -- Its leader leaves, doesn't answer, and comes back into the group within 5 minutes: it goes on, silently. B leads
    -- the group now, A in it: B takes it over with A, as when the lead passes.
    reset()
    local id = raid()
    local group = A.group
    leave(A)
    wait(120)
    join(A, group)
    wait(15)
    check(not open(A, "left"), "leader back within 5 min: A's question is taken away")
    wait(600)
    check(session(id).leader == B.guid and not session(id).ended,
        "leader back within 5 min: the raid goes on, B, the group's leader, leading it")
    check(not anyOpen(A) and not anyOpen(B), "leader back within 5 min: nobody is asked anything")
    noErrors("leader back within 5 min")
end

do -- Its leader leaves and doesn't answer: after 5 minutes, the group's leader is asked; continuing takes it over.
    reset()
    local id = raid()
    leave(A)
    wait(200)
    check(not open(B, "continue"), "leader gone, no answer: B isn't asked before 5 minutes")
    wait(130)
    local popup = open(B, "continue")
    check(popup ~= nil and popup.text:find("left the group", 1, true) ~= nil,
        "leader gone, no answer: after 5 minutes B is asked, A having left the group")
    check(not anyOpen(C) and not anyOpen(D), "leader gone, no answer: only the group's leader is asked")
    answer(B, popup, "continue")
    wait(20)
    check(session(id).leader == B.guid, "leader gone, no answer: B continues the raid as its leader")
    -- A's question, still open, no longer matters: A no longer runs it.
    answer(A, open(A, "left"), "end")
    wait(5)
    check(not session(id).ended, "leader gone, no answer: A's late answer doesn't end B's raid")
    noErrors("leader gone, no answer")
end

do -- The group's leader, asked, closes the popup: the raid ends.
    reset()
    local id = raid()
    logout(A)
    wait(340)
    local popup = open(B, "continue")
    check(popup ~= nil and popup.text:find("is offline", 1, true) ~= nil, "leader offline: after 5 minutes B is asked")
    answer(B, popup, "end")
    wait(5)
    check(session(id).ended ~= nil, "leader offline, B closes the popup: the raid is ended")
    noErrors("leader offline, ended")
end

do -- Its leader disconnects and is back within 5 minutes: it goes on, nobody asked. The game gave the lead to B: B
    -- takes it over with A, as when the lead passes.
    reset()
    local id = raid()
    logout(A)
    wait(200)
    login(A)
    wait(600)
    check(session(id).leader == B.guid and not session(id).ended,
        "disconnect: the raid goes on, B, the group's leader now, leading it")
    check(not anyOpen(A) and not anyOpen(B), "disconnect: nobody is asked anything")
    noErrors("disconnect")
end

do -- Its leader is back after more than 5 minutes, nobody having answered: the raid ends, the question goes.
    reset()
    local id = raid()
    logout(A)
    wait(400)
    check(open(B, "continue") ~= nil, "leader back late: B was asked")
    login(A)
    wait(15)
    check(session(id).ended ~= nil, "leader back late: the raid is ended")
    check(not open(B, "continue"), "leader back late: B's question is taken away")
    check(not anyOpen(A), "leader back late: A is asked nothing")
    noErrors("leader back late")
end

do -- The group breaks up slowly: the leader leaving ends it, the others are asked nothing.
    reset()
    local id = raid()
    leave(D)
    wait(30)
    leave(A)
    wait(5)
    answer(A, open(A, "left"), "end")
    wait(10)
    leave(C)
    wait(30)
    check(session(id).ended ~= nil, "break-up: the raid is ended")
    check(not anyOpen(B) and not anyOpen(C) and not anyOpen(D), "break-up: nobody else is asked anything")
    noErrors("break-up")
end

do -- 18/12: everyone goes to bed in the group, the game keeps it. The next day, B logs in first, in that group, then
    -- the others: nobody gets any EP, nothing is taken over silently; B, asked, sees the raid's date and ends it.
    reset()
    local id = raid()
    local ep = epOf(C)
    for _, p in ipairs({ D, C, B, A }) do logout(p) end
    wait(DAY - 3600)
    login(B)
    passLead(B.group, B)
    wait(60)
    login(C)
    login(D)
    login(E)
    join(E, B.group)
    wait(400)
    check(session(id).leader == A.guid, "next day, B first: nobody took the raid over")
    check(epOf(C) == ep and epOf(E) == 0, "next day, B first: nobody got the raid's EP again")
    local popup = open(B, "continue")
    check(popup ~= nil and popup.text:find("17/12", 1, true) ~= nil, "next day, B first: B is asked, with the raid's date")
    check(not anyOpen(C) and not anyOpen(D) and not anyOpen(E), "next day, B first: nobody else is asked")
    answer(B, popup, "end")
    wait(5)
    check(session(id).ended ~= nil, "next day, B first: B ends it")
    noErrors("next day, B first")
end

do -- 18/12: the next day, A logs in first: the raid ends at once, nobody asked, no EP.
    reset()
    local id = raid()
    local ep = epOf(C)
    for _, p in ipairs({ D, C, B, A }) do logout(p) end
    wait(DAY - 3600)
    login(A)
    login(B)
    wait(20)
    check(session(id).ended ~= nil, "next day, A first: the raid is ended")
    check(not anyOpen(A) and not anyOpen(B), "next day, A first: nobody is asked anything")
    check(epOf(B) == ep, "next day, A first: no EP again")
    noErrors("next day, A first")
end

do -- 18/12: the next day, B leads a new group without A, then A logs in and joins it: nothing taken over, no EP;
    -- A's raid ends at A's login.
    reset()
    local id = raid()
    local ep = epOf(C)
    for _, p in ipairs({ A, B, C, D }) do leave(p) end
    for _, p in ipairs({ D, C, B, A }) do logout(p) end
    wait(DAY - 3600)
    login(B)
    login(C)
    login(E)
    form(B, C, E)
    wait(600)
    check(session(id).leader == A.guid and not session(id).ended, "next day, new group: the raid isn't taken over")
    check(not anyOpen(B) and not anyOpen(C) and not anyOpen(E), "next day, new group: nobody is asked anything")
    check(epOf(C) == ep and epOf(E) == 0, "next day, new group: no EP")
    login(A)
    join(A, B.group)
    wait(30)
    check(session(id).ended ~= nil, "next day, new group: A's login ends the raid")
    check(epOf(C) == ep and epOf(E) == 0, "next day, new group: still no EP")
    check(not anyOpen(A) and not anyOpen(B), "next day, new group: nobody is asked anything after A's login")
    noErrors("next day, new group")
end

do -- 18/12 as it happened: the next day, A logs in and joins B's new group, B leading: A's raid ends; no EP.
    reset()
    local id = raid()
    local ep = epOf(C)
    for _, p in ipairs({ A, B, C, D }) do leave(p) end
    for _, p in ipairs({ D, C, B, A }) do logout(p) end
    wait(DAY - 3600)
    login(B)
    login(E)
    form(B, E)
    login(A)
    join(A, B.group)
    login(C)
    join(C, B.group)
    wait(600)
    check(session(id).ended ~= nil, "18/12: the raid is ended")
    check(session(id).leader == A.guid, "18/12: B didn't take it over")
    check(epOf(C) == ep and epOf(E) == 0, "18/12: no EP for anyone")
    noErrors("18/12")
end

do -- While the group's leader hasn't answered, the master looter's awards go into the raid.
    reset()
    local id = raid()
    logout(A)
    wait(60)
    B.group.looter = B
    groupChanged(B.group)
    wait(15)
    local awardRoster, awardSession = B.client.Current.AwardRoster(guild)
    check(awardRoster == roster and awardSession == id, "leader offline: B's awards go into the raid")
    noErrors("awards meanwhile")
end

do -- A raid that another group plays: an award doesn't go into it.
    reset()
    local id = raid()
    login(E)
    local other = { members = { E }, leader = E, looter = E }
    E.group = other
    local awardRoster, awardSession = E.client.Current.AwardRoster(guild)
    check(awardSession == nil, "another group's raid: an award outside it doesn't go into it")
    noErrors("another group's raid")
end

do -- The whole raid logs out at once (a bug), and is back within 5 minutes: it goes on, nobody asked, no EP again.
    reset()
    local id = raid()
    local ep = epOf(C)
    for _, p in ipairs({ D, C, B, A }) do logout(p) end
    wait(90)
    for _, p in ipairs({ A, B, C, D }) do login(p) end
    wait(600)
    check(session(id).leader == A.guid and not session(id).ended, "whole raid relogs: A still runs the raid")
    check(not anyOpen(A) and not anyOpen(B) and not anyOpen(C) and not anyOpen(D), "whole raid relogs: nobody is asked")
    check(epOf(C) == ep, "whole raid relogs: no EP again")
    noErrors("whole raid relogs")
end

do -- Its leader goes into a battleground, still in the raid's group: Prorata sees no group there, the raid waits.
    reset()
    local id = raid()
    local home = A.group
    local X = { name = "Xan Field", guid = "Player-1-0000BB01", online = true }
    local Y = { name = "Yra Field", guid = "Player-1-0000BB02", online = true }
    local battleground = { members = { A, X, Y }, leader = A }
    A.group, A.instance = battleground, "pvp"
    groupChanged(battleground)
    wait(600)
    local members = A.client.Current.GroupMembers()
    check(#members == 1 and members[1].guid == A.guid, "battleground: A's group is A alone")
    local played = A.client.Sessions.Players(guild, id)
    check(not played[X.guid] and not played[Y.guid], "battleground: its players don't get into the raid")
    check(not anyOpen(A), "battleground: A isn't asked whether the raid ends")
    A.group, A.instance = home, nil
    groupChanged(home)
    wait(30)
    check(session(id).leader == A.guid and not session(id).ended, "battleground: back, A still runs the raid")
    check(not anyOpen(A) and not anyOpen(B), "battleground: back, nobody is asked anything")
    noErrors("battleground")
end

-- The popups: never during a fight ------------------------------------------------------------

do
    reset()
    local inCombat, shownList, frame = false, {}, nil
    local dialogs = {}
    local env = setmetatable({
        GetTime = function() return now end,
        C_Timer = { After = function(delay, fn) at(now + math.max(delay, 0), fn) end },
        InCombatLockdown = function() return inCombat end,
        UnitAffectingCombat = function() return inCombat end,
        CreateFrame = function()
            frame = { events = {} }
            function frame:RegisterEvent(event) self.events[event] = true end
            function frame:SetScript(_, fn) self.onEvent = fn end
            return frame
        end,
        StaticPopupDialogs = dialogs,
        StaticPopup_Show = function(which, text, _, data)
            shownList[#shownList + 1] = { which = which, text = text, data = data, open = true, at = now }
            return true
        end,
        StaticPopup_Hide = function(which, data)
            for _, s in ipairs(shownList) do
                if s.open and s.which == which and s.data == data then
                    s.open = false
                    dialogs[which].OnHide({ data = data })
                end
            end
        end,
        OKAY = "Okay",
    }, { __index = _G })
    local ns = { L = setmetatable({}, { __index = function(_, text) return text end }) }
    local chunk = assert(loadfile(root .. "/UI/RaidPopups.lua"))
    setfenv(chunk, env)
    chunk("Prorata", ns)
    local function fight(on)
        inCombat = on
        frame.onEvent(frame, on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
    end
    local function current()
        for _, s in ipairs(shownList) do if s.open then return s end end
    end

    ns.RaidPopups.Info("one")
    check(current() and current().text == "one", "popups: out of a fight, a popup shows at once")
    fight(true)
    check(current() == nil, "popups: a fight starts, the popup shown goes")
    ns.RaidPopups.Info("two")
    wait(30)
    check(current() == nil, "popups: nothing shows during a fight")
    fight(false)
    wait(4)
    check(current() == nil, "popups: nothing shows within 5 seconds after the fight")
    fight(true)
    wait(20)
    fight(false)
    wait(4.5)
    check(current() == nil, "popups: a new fight meanwhile: 5 seconds after that one again")
    wait(1)
    local first = current()
    check(first and first.text == "one", "popups: 5 seconds after the fight, the popup put away comes back first")
    dialogs[first.which].OnHide({ data = first.data })
    first.open = false
    wait(0.1)
    check(current() and current().text == "two", "popups: then the next one, one at a time")
    noErrors("popups")
end

print(("Raid: %d checks, %d failed"):format(checks, failures))
if failures > 0 then os.exit(1) end
