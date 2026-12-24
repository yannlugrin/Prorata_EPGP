-- luacheck: ignore 211 121
---@diagnostic disable: undefined-global
-- Offline suite: players running the real sync code (Core/Live.lua, unchanged) against each other, over a simulated
-- clock, timers and network that can lose the messages a test chooses. Each player loads its own copy of the add-on's
-- files, as each game client does. What the game provides is simulated: the guild (everyone online in it), the clock,
-- C_Timer, frames' OnUpdate and CHAT_MSG_ADDON, and AceComm's sending: a player's messages go out one after the other, in
-- parts of 250 characters, 10 at once then a part a second, as the game lets an add-on send them; each part reaches the others as
-- CHAT_MSG_ADDON (AceComm's marks: \001 first, \002 middle, \003 last), then the whole message reaches AceComm's
-- callback.
-- Run from the add-on root: lua Tests/Sync-Test.lua [root]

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

-- Libraries -------------------------------------------------------------------------------------

-- LibSerialize and LibDeflate, as the game loads them (Libs/, fetched by the packager). Without them (a checkout that
-- didn't fetch them, CI), a stand-in passes the values as they are, in a text about as long as theirs, so that messages
-- take about as long to send.
local libs = {}
local shim = setmetatable({
    NewLibrary = function(_, name)
        if libs[name] then return nil end
        libs[name] = {}
        return libs[name]
    end,
    GetLibrary = function(_, name) return libs[name] end,
}, { __call = function(_, name) return libs[name] end })

local function exists(path)
    local file = io.open(path, "r")
    if file then file:close() end
    return file ~= nil
end

local function copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[copy(k)] = copy(v) end
    return out
end

---About how many characters the libraries make of a value: its texts, and a few for each value.
local function sizeOf(value)
    if type(value) == "string" then return #value + 2 end
    if type(value) ~= "table" then return 3 end
    local size = 2
    for k, v in pairs(value) do size = size + sizeOf(k) + sizeOf(v) end
    return size
end

local realLibs = exists(root .. "/Libs/LibDeflate/LibDeflate.lua") and exists(root .. "/Libs/LibSerialize/LibSerialize.lua")
if realLibs then
    local saved = LibStub
    LibStub = shim
    dofile(root .. "/Libs/LibDeflate/LibDeflate.lua")
    dofile(root .. "/Libs/LibSerialize/LibSerialize.lua")
    LibStub = saved
else
    local stored, count = {}, 0
    libs.LibSerialize = {
        Serialize = function(_, ...)
            count = count + 1
            stored[count] = copy({ n = select("#", ...), ... })
            return "#" .. count .. ":" .. string.rep("x", math.floor(sizeOf({ ... }) * 0.6))
        end,
        Deserialize = function(_, text)
            local values = stored[tonumber(text:match("^#(%d+)"))]
            if not values then return false end
            values = copy(values)
            return true, unpack(values, 1, values.n)
        end,
    }
    local same = function(_, text) return text end
    libs.LibDeflate = { CompressDeflate = same, DecompressDeflate = same, EncodeForWoWAddonChannel = same,
        DecodeForWoWAddonChannel = same }
end
local LibSerialize, LibDeflate = libs.LibSerialize, libs.LibDeflate

-- Clock and timers ------------------------------------------------------------------------------

local now = 0
local timers, timerSeq = {}, 0
local errors = {}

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
        local ok, err = pcall(best.fn)
        if not ok then errors[#errors + 1] = tostring(err) end
    end
    now = limit
end

-- A deterministic fastrandom: the same run every time.
local seed = 12345
local function fastrandom(low, high)
    seed = (seed * 1103515245 + 12345) % 2147483648
    if not low then return seed / 2147483648 end
    return low + seed % (high - low + 1)
end

-- Frames: OnUpdate runs every 20 ms while shown; the events registered are sent (fire).
local FRAME = 0.02
local function newFrame()
    local frame = { shown = true, scripts = {} }
    local ticking = false
    local function tick()
        ticking = false
        if not frame.shown or not frame.scripts.OnUpdate then return end
        frame.scripts.OnUpdate(frame, FRAME)
        if frame.shown then
            ticking = true
            at(now + FRAME, tick)
        end
    end
    function frame:SetScript(name, fn) self.scripts[name] = fn end
    function frame:Show()
        self.shown = true
        if not ticking then
            ticking = true
            at(now + FRAME, tick)
        end
    end
    function frame:Hide() self.shown = false end
    frame.events = {}
    function frame:RegisterEvent(event) self.events[event] = true end
    function frame:UnregisterEvent(event) self.events[event] = nil end
    function frame:UnregisterAllEvents() self.events = {} end
    return frame
end

-- Network ---------------------------------------------------------------------------------------

local KEY = "club:1"
-- A part's characters; the parts a player sends at once, then the seconds between two (the game's limit: a test can make
-- it lower, other add-ons sending too).
local PART, BURST, PART_GAP = 250, 10, 1
local burst, partGap = BURST, PART_GAP

---When a player's next part can go, at `t` at the soonest: a part is due each partGap seconds, `burst` saved up at most.
local function nextSlot(from, t)
    local most, gap = from.burst or burst, from.partGap or partGap
    local tokens = math.min(most, (from.tokens or most) + (t - (from.tokenAt or t)) / gap)
    if tokens >= 1 then
        from.tokens, from.tokenAt = tokens - 1, t
        return t
    end
    local wait = (1 - tokens) * gap
    from.tokens, from.tokenAt = 0, t + wait
    return t + wait
end
local LATENCY = 0.05

---@class TestMessage
---@field from table the client
---@field to string? a whisper's: the player's name
---@field channel string
---@field kind string
---@field text string

local players = {}
local sent = {}
-- Set by a test: returns true for a message to lose, for one receiver.
local lose

---What a batch message carries: its IDs, and whether it's an answer's last.
---@param text string
---@return string[] ids
---@return boolean last
local function batchOf(text)
    local fields = text:match("^B;%d+;[^;]*;%x*;(.*)$")
    local raw = LibDeflate:DecompressDeflate(LibDeflate:DecodeForWoWAddonChannel(fields))
    local _, _, ids, _, _, last = LibSerialize:Deserialize(raw)
    return ids, last == true
end

local function deliver(from, prefix, text, channel, to, callback, arg)
    -- A player who logged out sends nothing more.
    if not from.online then return end
    local message = { from = from, to = to, channel = channel, kind = text:sub(1, 1), text = text, at = now }
    sent[#sent + 1] = message
    local parts = math.max(1, math.ceil(#text / PART))
    local times, t = {}, math.max(now, from.freeAt or 0)
    for i = 1, parts do
        t = nextSlot(from, t) + 0.02
        times[i] = t
    end
    local function partAt(i) return times[i] end
    from.freeAt = t
    if callback then
        for i = 1, parts do
            at(partAt(i), function() callback(arg, math.min(i * PART, #text), #text, 0) end)
        end
    end
    for _, player in ipairs(players) do
        local reaches = player ~= from and (channel == "GUILD" or (channel == "WHISPER" and player.name == to))
        if reaches and not (lose and lose(message, player)) then
            for i = 1, parts do
                local chunk = text:sub((i - 1) * PART + 1, i * PART)
                if parts > 1 then chunk = (i == 1 and "\001" or i == parts and "\003" or "\002") .. chunk end
                at(partAt(i) + LATENCY, function()
                    if not player.online then return end
                    for _, frame in ipairs(player.frames) do
                        if frame.events.CHAT_MSG_ADDON and frame.scripts.OnEvent then
                            frame.scripts.OnEvent(frame, "CHAT_MSG_ADDON", prefix, chunk, channel, from.name)
                        end
                    end
                end)
            end
            at(partAt(parts) + LATENCY, function()
                if player.online then player.ns.Live:OnCommReceived(prefix, text, channel, from.name) end
            end)
        end
    end
end

-- Players ---------------------------------------------------------------------------------------

local FILES = {
    "Crypto/Slicing.lua", "Crypto/SHA512.lua", "Crypto/Ed25519.lua", "Core/Canonical.lua", "Core/Keys.lua", "Core/Store.lua",
    "Core/Perf.lua", "Core/Ids.lua", "Core/Versions.lua", "Core/Sync.lua", "Core/Characters.lua", "Core/Ledger.lua",
    "Core/State.lua", "Core/Sandbox.lua", "Core/Rosters.lua", "Core/Sessions.lua", "Core/Standings.lua", "Core/Prices.lua",
    "Core/Rulesets.lua", "Core/Permissions.lua", "Core/Registry.lua", "Core/Live.lua",
}

local colour = { WrapTextInColorCode = function(_, text) return text end }

---A player with their own copy of the add-on, offline until they log in.
---@param name string "First Surname"
---@param guid string
---@param guild table their saved guild data
local function newPlayer(name, guid, guild)
    local player = { name = name, guid = guid, online = false, prints = {}, frames = {} }
    local aceComm = {
        Embed = function(_, target)
            target.SendCommMessage = function(_, prefix, text, channel, to, _, callback, arg)
                deliver(player, prefix, text, channel, to, callback, arg)
            end
            target.RegisterComm = function() end
        end,
    }
    local env = setmetatable({
        LibStub = function(lib) return lib == "AceComm-3.0" and aceComm or libs[lib] end,
        GetTime = function() return now end,
        time = function() return 1800000000 + math.floor(now) end,
        C_Timer = {
            After = function(delay, fn) at(now + math.max(delay, 0), fn) end,
            NewTicker = function(delay, fn)
                local ticker = {}
                function ticker:Cancel() self.cancelled = true end
                local function tick()
                    if ticker.cancelled then return end
                    fn(ticker)
                    if not ticker.cancelled then at(now + delay, tick) end
                end
                at(now + delay, tick)
                return ticker
            end,
        },
        CreateFrame = function()
            local frame = newFrame()
            player.frames[#player.frames + 1] = frame
            return frame
        end,
        debugprofilestop = function() return os.clock() * 1000 end,
        fastrandom = fastrandom,
        IsInGuild = function() return true end,
        IsInRaid = function() return false end,
        IsInGroup = function() return false end,
        Ambiguate = function(text) return text end,
        GetGuildInfo = function() return "Test guild" end,
        geterrorhandler = function() return function(err) errors[#errors + 1] = name .. ": " .. tostring(err) end end,
        RED_FONT_COLOR = colour,
        GRAY_FONT_COLOR = colour,
    }, { __index = _G })
    local ns = {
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
    ns.data = { guilds = { [KEY] = guild } }
    ns.settings = { diagnostics = true }
    ns.Current = {
        GuildKey = function() return KEY end,
        RealGuild = function() return ns.data.guilds[KEY] end,
        Player = function() return guid end,
        UnitName = function() return name end,
        GroupMembers = function() return {} end,
        InGroup = function() return false end,
        InRaid = function() return false end,
        GuildMembers = function()
            local list = {}
            for _, other in ipairs(players) do
                list[#list + 1] = { name = other.name, guid = other.guid, online = other.online }
            end
            return list
        end,
        OnGroupGone = function() end,
    }
    -- Signatures are checked afterwards in game (Checking): these entries carry none worth checking.
    ns.Checking = { Add = function() end }
    ns.Main = { SetNotice = function() end }
    player.ns = ns
    players[#players + 1] = player
    return player
end

local function login(player, t)
    at(t, function()
        player.online = true
        player.ns.Perf.Begin()
        player.ns.Live.Start()
    end)
end

local function logOf(player)
    local run = player.ns.data.perf and player.ns.data.perf[1]
    return run and run.log or {}
end

local function logged(player, pattern)
    local n = 0
    for _, line in ipairs(logOf(player)) do
        if line:find(pattern) then n = n + 1 end
    end
    return n
end

-- Ledgers ---------------------------------------------------------------------------------------

local OFFICER, MEMBER = "Player-1-0000000A", "Player-1-00000001"
local T0 = 1800000000
local ENTRIES = 260
-- What the player ahead holds in most cases: the roster and 60 entries after it.
local FULL = 61

-- The ledger written ahead: a roster, then EP for one member. Built once, with a copy of the add-on of its own.
local source = (function()
    local ns = {}
    for _, file in ipairs(FILES) do
        if file ~= "Core/Live.lua" and file ~= "Core/Perf.lua" then assert(loadfile(root .. "/" .. file))("Prorata", ns) end
    end
    local guild = ns.Store.NewGuild()
    local roster = ns.Rosters.Create(guild, "Main", T0, OFFICER)
    for i = 1, ENTRIES do ns.Ledger.AwardEP(guild, roster, { MEMBER }, i, "correction", T0 + i, OFFICER) end
    -- A signature as long as a real one (64 bytes in hex), random enough not to compress: an entry takes about as many
    -- characters as in the game. Nothing checks it here.
    local order = ns.Ledger.Order(guild)
    for _, id in ipairs(order) do
        local hex = {}
        for i = 1, 128 do hex[i] = ("%x"):format(math.floor(fastrandom() * 16)) end
        guild.entries[id].sig = table.concat(hex)
    end
    return { ns = ns, guild = guild, roster = roster, order = ns.Ledger.Order(guild) }
end)()

---A guild data holding the source's first `count` entries, in a player's copy of the add-on.
local function holding(count)
    return function(ns)
        local guild = ns.Store.NewGuild()
        for i = 1, count do
            local id = source.order[i]
            ns.Ledger.Insert(guild, id, copy(source.guild.entries[id]))
        end
        ns.Ledger.Settle(guild)
        return guild
    end
end

---A new world: no players, no timers, nothing sent, the clock at 0.
local function reset()
    players, sent, timers, errors, lose, now, seed, partGap, burst = {}, {}, {}, {}, nil, 0, 12345, PART_GAP, BURST
end

---A player, their guild data as `build` makes it.
local function player(name, guid, build)
    local p = newPlayer(name, guid, {})
    p.ns.data.guilds[KEY] = build(p.ns)
    return p
end

local function same(a, b)
    local oa, ob = a.ns.Ledger.Order(a.ns.data.guilds[KEY]), b.ns.Ledger.Order(b.ns.data.guilds[KEY])
    if #oa ~= #ob then return false end
    for i = 1, #oa do
        if oa[i] ~= ob[i] then return false end
    end
    return true
end

local function balance(p)
    local balances = p.ns.Standings.Balances(p.ns.data.guilds[KEY], source.roster)
    return balances[MEMBER] and balances[MEMBER].ep or 0
end

local function held(p)
    local n = 0
    for _ in pairs(p.ns.data.guilds[KEY].entries) do n = n + 1 end
    return n
end

-- SYNC_TEST_LOG=1 prints each player's sync log (Perf) after each scenario.
local verbose = os.getenv("SYNC_TEST_LOG") ~= nil

---The whole ledger and the same standings: the player behind caught up.
local function caughtUp(ahead, behind, label)
    if verbose then
        print("== " .. label .. ", " .. behind.name)
        for _, line in ipairs(logOf(behind)) do print("   " .. line) end
        print("   -- " .. ahead.name)
        for _, line in ipairs(logOf(ahead)) do print("   " .. line) end
    end
    check(same(ahead, behind), label .. ": the same entries, in the same order (" .. held(behind) .. " of " .. held(ahead) .. ")")
    check(balance(ahead) == balance(behind), label .. ": the same standing (" .. balance(behind) .. " for " .. balance(ahead) .. ")")
    check(not errors[1], label .. ": no error" .. (errors[1] and (": " .. errors[1]) or ""))
end

---The data batches a player sent another, in order: whispered, or on the guild's channel.
local function batchesTo(from, to)
    local list = {}
    for _, message in ipairs(sent) do
        if message.kind == "B" and message.from == from and (message.to == to.name or message.channel == "GUILD") then
            list[#list + 1] = message
        end
    end
    return list
end

---Loses, for `receiver`, the data batches from `sender` numbered in `which` (1 for the first), and the empty batch that
---closes the answer when `marker` is set.
local function losing(sender, receiver, which, marker)
    local numbers, count, lost = {}, 0, {}
    for _, n in ipairs(which) do numbers[n] = true end
    lose = function(message, to)
        if message.kind ~= "B" or message.from ~= sender or to ~= receiver then return false end
        local ids, last = batchOf(message.text)
        if not ids[1] then
            -- The first closing batch only: the one after asking again goes through.
            if not (last and marker) then return false end
            marker = false
            lost[#lost + 1] = "the closing batch"
            return true
        end
        count = count + 1
        if numbers[count] then
            lost[#lost + 1] = ("batch %d (%d entries)"):format(count, #ids)
            return true
        end
        return false
    end
    return lost
end

-- Scenarios -------------------------------------------------------------------------------------

local AHEAD, BEHIND, THIRD = "Anna Alpha", "Bob Beta", "Cara Gamma"
local START = 11

-- Nothing lost: one ask, its answer, nothing asked again.
do
    reset()
    local anna = player(AHEAD, "Player-1-000000AA", holding(FULL))
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    login(anna, 0)
    login(bob, 20)
    runUntil(400)
    caughtUp(anna, bob, "nothing lost")
    check(logged(bob, "^%S+ asked Anna Alpha$") == 1, "nothing lost: Anna is asked once")
    check(logged(bob, "again") == 0, "nothing lost: nothing asked again")
    check(#batchesTo(anna, bob) >= 3, "nothing lost: several batches (" .. #batchesTo(anna, bob) .. ")")
end

-- One whispered batch lost, or several: once Anna is done, Bob asks her again for what's missing.
for _, case in ipairs({
    { which = { 1 }, label = "the first batch lost" },
    { which = { 3 }, label = "a middle batch lost" },
    { which = { 2, 3 }, label = "two batches in a row lost" },
    { which = { 1, 4 }, label = "two batches apart lost" },
    { which = { -1 }, label = "the last data batch lost" },
}) do
    reset()
    local anna = player(AHEAD, "Player-1-000000AA", holding(FULL))
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    local batches = math.ceil((FULL - START) / 10)
    local which = {}
    for i, n in ipairs(case.which) do which[i] = n < 0 and batches + 1 + n or n end
    local lost = losing(anna, bob, which, false)
    login(anna, 0)
    login(bob, 20)
    runUntil(400)
    check(#lost == #which, case.label .. ": lost " .. table.concat(lost, ", "))
    caughtUp(anna, bob, case.label)
    check(logged(bob, "asked Anna Alpha again") >= 1, case.label .. ": Bob asks Anna again")
end

-- The empty batch that closes the answer lost: Bob holds everything, and stops waiting.
do
    reset()
    local anna = player(AHEAD, "Player-1-000000AA", holding(FULL))
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    local lost = losing(anna, bob, {}, true)
    login(anna, 0)
    login(bob, 20)
    runUntil(400)
    check(#lost == 1, "the closing batch lost: lost " .. table.concat(lost, ", "))
    caughtUp(anna, bob, "the closing batch lost")
    check(not bob.ns.Live.Syncing(), "the closing batch lost: Bob's sync ends")
end

-- The last data batch and the closing batch lost: Bob never hears Anna is done.
do
    reset()
    local anna = player(AHEAD, "Player-1-000000AA", holding(FULL))
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    local lost = losing(anna, bob, { math.ceil((FULL - START) / 10) }, true)
    login(anna, 0)
    login(bob, 20)
    runUntil(400)
    check(#lost == 2, "the last batch and the closing batch lost: lost " .. table.concat(lost, ", "))
    caughtUp(anna, bob, "the last batch and the closing batch lost")
end

-- A slow answer, nothing lost: a part every 3 s, nothing saved up (other add-ons sending too), a batch taking longer
-- than the wait for it. Its parts coming in show Anna still answers: she isn't asked again, and nothing comes twice.
do
    reset()
    partGap, burst = 3, 1
    local anna = player(AHEAD, "Player-1-000000AA", holding(FULL))
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    login(anna, 0)
    login(bob, 20)
    runUntil(600)
    caughtUp(anna, bob, "a slow answer")
    check(logged(bob, "again") == 0, "a slow answer: nothing asked again")
    check(logged(bob, "no answer") == 0, "a slow answer: Anna not passed over")
    check(logged(bob, ": [1-9]%d*, 0 new") == 0, "a slow answer: no batch twice")
end

-- Bob's ask lost: Anna never answers.
do
    reset()
    local anna = player(AHEAD, "Player-1-000000AA", holding(FULL))
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    local asks = 0
    lose = function(message)
        if message.kind == "Q" and message.from == bob then
            asks = asks + 1
            return asks == 1
        end
        return false
    end
    login(anna, 0)
    login(bob, 20)
    runUntil(400)
    check(asks >= 1, "Bob's ask lost: it was lost")
    caughtUp(anna, bob, "Bob's ask lost")
end

-- Two players behind ask together: Anna answers once on the guild's channel; a batch lost for Bob only.
do
    reset()
    local anna = player(AHEAD, "Player-1-000000AA", holding(FULL))
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    local cara = player(THIRD, "Player-1-000000CC", holding(START))
    local lost = losing(anna, bob, { 2 }, false)
    login(anna, 0)
    login(bob, 20)
    login(cara, 20)
    runUntil(400)
    local onGuild = 0
    for _, message in ipairs(sent) do
        if message.kind == "B" and message.from == anna and message.channel == "GUILD" then onGuild = onGuild + 1 end
    end
    check(onGuild > 0, "two asking together: Anna answers on the guild's channel (" .. onGuild .. " batches)")
    check(#lost == 1, "two asking together: lost for Bob " .. table.concat(lost, ", "))
    caughtUp(anna, bob, "two asking together, Bob")
    caughtUp(anna, cara, "two asking together, Cara")
end

-- Several players ahead -------------------------------------------------------------------------

local NAMES = { "Anna Alpha", "Dan Delta", "Eve Echo", "Fred Foxtrot", "Gus Golf", "Hal Hotel", "Ida India",
    "Jo Juliett", "Kim Kilo", "Lou Lima", "Max Mike", "Ned November" }

---Players ahead, each holding the source's first `count` entries.
local function aheadOf(n, count, from)
    local list = {}
    for i = 1, n do
        local index = (from or 0) + i
        list[i] = player(NAMES[index], ("Player-1-0000%04X"):format(0x0A00 + index), holding(count))
    end
    return list
end

---The players who sent a player data batches.
local function sendersTo(to, among)
    local list = {}
    for _, p in ipairs(among) do
        for _, message in ipairs(batchesTo(p, to)) do
            local ids = batchOf(message.text)
            if ids[1] then
                list[#list + 1] = p
                break
            end
        end
    end
    return list
end

---How many entries players sent a player in data batches, whispered or on the guild's channel: what they lacked,
---exactly, when nothing came twice.
local function entriesTo(to, among)
    local n = 0
    for _, p in ipairs(among) do
        for _, message in ipairs(batchesTo(p, to)) do n = n + #batchOf(message.text) end
    end
    return n
end

-- Five players ahead, 50 entries lacking: three of them asked together, each sending a share; nothing twice.
do
    reset()
    local ahead = aheadOf(5, FULL)
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    for _, p in ipairs(ahead) do login(p, 0) end
    login(bob, 20)
    runUntil(400)
    caughtUp(ahead[1], bob, "a shared answer")
    check(logged(bob, " asked .*, share %d of 3$") == 3, "a shared answer: three players asked, a share each ("
        .. logged(bob, " asked ") .. " asks)")
    check(#sendersTo(bob, ahead) == 3, "a shared answer: three players sent entries (" .. #sendersTo(bob, ahead) .. ")")
    check(logged(bob, ": [1-9]%d*, 0 new") == 0, "a shared answer: no batch twice")
    check(entriesTo(bob, ahead) == FULL - START, "a shared answer: each entry sent once (" .. entriesTo(bob, ahead) .. ")")
    check(logged(bob, "again") == 0, "a shared answer: nothing asked again")
end

-- A player sending a share logs out after their first batch: what they didn't send comes from the others.
do
    reset()
    local ahead = aheadOf(5, FULL)
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    local leaving, batches
    lose = function(message, to)
        if message.kind ~= "B" or to ~= bob or not batchOf(message.text)[1] then return false end
        leaving = leaving or message.from
        if message.from ~= leaving then return false end
        batches = (batches or 0) + 1
        if batches < 2 then return false end
        leaving.online = false
        return true
    end
    for _, p in ipairs(ahead) do login(p, 0) end
    login(bob, 20)
    runUntil(400)
    check(leaving and not leaving.online, "a sender leaving: one logged out")
    check(leaving and logged(bob, "no answer from " .. leaving.name .. " %(stopped%)") == 1,
        "a sender leaving: passed over once stopped")
    caughtUp(ahead[1], bob, "a sender leaving")
end

-- A share's first batch lost: asked again for the piece missing.
do
    reset()
    local ahead = aheadOf(5, FULL)
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    local lostOne = false
    lose = function(message, to)
        if lostOne or message.kind ~= "B" or to ~= bob or not batchOf(message.text)[1] then return false end
        lostOne = true
        return true
    end
    for _, p in ipairs(ahead) do login(p, 0) end
    login(bob, 20)
    runUntil(400)
    check(lostOne, "a share's batch lost: it was lost")
    check(logged(bob, "again") >= 1, "a share's batch lost: asked again")
    caughtUp(ahead[1], bob, "a share's batch lost")
end

-- Two players behind log in together, five ahead: each gets everything, nothing twice.
do
    reset()
    local ahead = aheadOf(5, FULL)
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    local cara = player(THIRD, "Player-1-000000CC", holding(START))
    for _, p in ipairs(ahead) do login(p, 0) end
    login(bob, 20)
    login(cara, 20)
    runUntil(400)
    caughtUp(ahead[1], bob, "two behind, five ahead, Bob")
    caughtUp(ahead[1], cara, "two behind, five ahead, Cara")
    check(logged(bob, ": [1-9]%d*, 0 new") == 0, "two behind, five ahead: no batch twice for Bob")
    check(logged(cara, ": [1-9]%d*, 0 new") == 0, "two behind, five ahead: no batch twice for Cara")
    check(entriesTo(bob, ahead) == FULL - START, "two behind, five ahead: each entry sent once to Bob ("
        .. entriesTo(bob, ahead) .. ")")
    check(entriesTo(cara, ahead) == FULL - START, "two behind, five ahead: each entry sent once to Cara ("
        .. entriesTo(cara, ahead) .. ")")
end

-- Two groups ahead holding different entries (2 with 61, 3 with 40, kept apart: nothing from the first reaches the
-- second): the players asked together are always of one group.
do
    reset()
    local further = aheadOf(2, FULL)
    local nearer = aheadOf(3, 40, 2)
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    local isFurther, isNearer = {}, {}
    for _, p in ipairs(further) do isFurther[p] = true end
    for _, p in ipairs(nearer) do isNearer[p] = true end
    lose = function(message, to) return isFurther[message.from] and isNearer[to] or false end
    for _, p in ipairs(further) do login(p, 0) end
    for _, p in ipairs(nearer) do login(p, 0) end
    login(bob, 20)
    runUntil(400)
    caughtUp(further[1], bob, "two groups ahead")
    local groupOf = {}
    for _, p in ipairs(further) do groupOf[p.name] = "further" end
    for _, p in ipairs(nearer) do groupOf[p.name] = "nearer" end
    local rounds, mixed = {}, 0
    for _, message in ipairs(sent) do
        if message.kind == "Q" and message.from == bob then
            local key = ("%.3f"):format(message.at)
            rounds[key] = rounds[key] or groupOf[message.to]
            if rounds[key] ~= groupOf[message.to] then mixed = mixed + 1 end
        end
    end
    check(mixed == 0, "two groups ahead: never asked together from both groups")
    check(logged(bob, ": [1-9]%d*, 0 new") == 0, "two groups ahead: no batch twice")
    local all = {}
    for _, p in ipairs(further) do all[#all + 1] = p end
    for _, p in ipairs(nearer) do all[#all + 1] = p end
    check(entriesTo(bob, all) == FULL - START, "two groups ahead: each entry sent once (" .. entriesTo(bob, all) .. ")")
end

-- Twelve players ahead, 250 entries lacking: ten asked together at most.
do
    reset()
    local ahead = aheadOf(12, #source.order)
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    for _, p in ipairs(ahead) do login(p, 0) end
    login(bob, 20)
    runUntil(600)
    caughtUp(ahead[1], bob, "twelve ahead")
    check(logged(bob, " asked .*, share %d+ of 10$") == 10, "twelve ahead: ten players asked, a share each ("
        .. logged(bob, " asked ") .. " asks)")
    check(logged(bob, ": [1-9]%d*, 0 new") == 0, "twelve ahead: no batch twice")
    check(entriesTo(bob, ahead) == #source.order - START, "twelve ahead: each entry sent once (" .. entriesTo(bob, ahead)
        .. ")")
end

-- The same, Bob's allowance spent (nothing saved up, a part every 2 s: other add-ons sending too): his ten asks go one
-- after the other, the last ones long after the first. Each wait starts when the ask went out: nobody is passed over,
-- nothing comes twice.
do
    reset()
    local ahead = aheadOf(12, #source.order)
    local bob = player(BEHIND, "Player-1-000000BB", holding(START))
    bob.burst, bob.partGap = 1, 2
    for _, p in ipairs(ahead) do login(p, 0) end
    login(bob, 20)
    runUntil(600)
    caughtUp(ahead[1], bob, "twelve ahead, slow asks")
    check(logged(bob, "no answer") == 0, "twelve ahead, slow asks: nobody passed over")
    check(logged(bob, ": [1-9]%d*, 0 new") == 0, "twelve ahead, slow asks: no batch twice")
    check(entriesTo(bob, ahead) == #source.order - START, "twelve ahead, slow asks: each entry sent once ("
        .. entriesTo(bob, ahead) .. ")")
end

print(("Sync: %d checks, %d failed%s"):format(checks, failures, realLibs and "" or " (stand-in codec: Libs/ not fetched)"))
if failures > 0 then os.exit(1) end
