local _, ns = ...
---@cast ns Prorata.Namespace

---The registration of this character's key in the guild played (Registry), and the endorsements given to others.
---
---Asking: every few seconds, out of combat, once the guild is greeted and sync is quiet (a key entry written before the
---guild's entries arrive could take a root that exists already), Registry.Plan says what the key needs. A key entry is
---written when it can be; else one guild member online with Prorata is asked by whisper: an officer for their
---endorsement, then another player to witness it, one who isn't an officer first, the same one asked again after a
---minute when no other can be (any member for a key needed at once, when no officer can be asked). The endorsements that come back are checked, then held in the saved data until the key
---entry is written.
---
---Giving: a guild member who asks gets this character's endorsement of the key their messages carry (the game
---guarantees who sent them); a witness's only when the officer's rank shows in its own guild list. Signed and checked in
---the background, in turn with the entries (Signing.Run).
---@class Prorata.Endorsing
local Endorsing = {}
ns.Endorsing = Endorsing

-- Seconds between two looks.
local CHECK_EVERY = 20
-- Seconds an ask waits for its answer before another player is asked, and before the same player is asked again.
local ASK_WAIT, ASK_AGAIN = 15, 300
-- Seconds before the same player is asked again to witness, when no other player can be: a player who just joined the
-- guild may not be in their guild list yet, and their ask is then ignored.
local WITNESS_AGAIN = 60
-- Seconds before answering the same player's ask again.
local ANSWER_AGAIN = 10

---@type table<string, number> by GUID: when this session asked them (GetTime)
local asked = {}
-- When the ask sent last stops being waited for (GetTime).
local waitingUntil = 0
---@type table<string, Prorata.Endorsement|true> by asker, key and officer's signature: the endorsement given, or true
---while it is signed
local given = {}
---@type table<string, number> by GUID: when their last ask was answered (GetTime)
local answeredAt = {}
---@type string[] the names of the players endorsed this session, in order
local givenTo = {}

---@param value any
---@return boolean
local function isKey(value)
    return type(value) == "string" and #value == 64 and value:match("^%x+$") ~= nil
end

---The guild list's member with that GUID.
---@param guid string
---@return Prorata.GuildMember?
local function guildMember(guid)
    for _, member in ipairs(ns.Current.GuildMembers()) do
        if member.guid == guid then return member end
    end
end

---The endorsements held for this character's key in the guild, made empty for another key.
---@param guild Prorata.Guild
---@param me string
---@param public string
---@return Prorata.Endorsement[]
local function heldFor(guild, me, public)
    guild.endorsing = guild.endorsing or {}
    local mine = guild.endorsing[me]
    if not mine or mine.key ~= public then
        mine = { key = public, held = {} }
        guild.endorsing[me] = mine
    end
    return mine.held
end

---Asks one member online with Prorata for what the plan needs, unless an ask is still waited for.
---@param guild Prorata.Guild
---@param guildKey string
---@param me string
---@param plan Prorata.KeyPlan
---@param held Prorata.Endorsement[]
local function ask(guild, guildKey, me, plan, held)
    local now = GetTime()
    if now < waitingUntil then return end
    local endorsed = {}
    for _, e in ipairs(held) do endorsed[e.by] = true end
    ---Whether the member was last asked at least that many seconds ago.
    ---@param member Prorata.GuildMember
    ---@param wait number
    ---@return boolean
    local function askable(member, wait)
        return now - (asked[member.guid] or -wait) >= wait
    end
    local officers, others = {}, {}
    for _, member in ipairs(ns.Current.GuildMembers()) do
        local version = ns.Versions.Of(member.guid)
        -- Not a character of this account (the ledger registers its key for them): it shares this key.
        if member.online and member.guid ~= me and member.rankIndex and version
            and version.protocol >= ns.Versions.PROTOCOL and askable(member, WITNESS_AGAIN)
            and not ns.Registry.SharesKey(guild, member.guid, ns.Keys.Public()) then
            if ns.Registry.IsOfficer(guild, member.rankIndex) then
                officers[#officers + 1] = member
            else
                others[#others + 1] = member
            end
        end
    end
    local target
    if plan.ask == "witness" then
        -- Any player but the officer: one who isn't an officer first; one not asked in ASK_AGAIN first, else asked
        -- again after WITNESS_AGAIN.
        for _, wait in ipairs({ ASK_AGAIN, WITNESS_AGAIN }) do
            for _, list in ipairs({ others, officers }) do
                for _, member in ipairs(list) do
                    if member.guid ~= plan.officer.by and askable(member, wait)
                        and not ns.Registry.SharesKey(guild, member.guid, plan.officer.pubkey) then
                        target = target or member
                    end
                end
            end
        end
    else
        -- An officer's endorsement: the same player asked again after ASK_AGAIN only.
        for _, list in ipairs({ officers, others }) do
            for i = #list, 1, -1 do
                if not askable(list[i], ASK_AGAIN) then table.remove(list, i) end
            end
        end
        for _, member in ipairs(officers) do
            if not endorsed[member.guid] then target = target or member end
        end
        if not target and plan.anyone then
            for _, member in ipairs(others) do
                if not endorsed[member.guid] then target = target or member end
            end
        end
    end
    if not target then return end
    asked[target.guid] = now
    waitingUntil = now + ASK_WAIT
    ns.Live.Whisper("K", target.name, guildKey, plan.ask == "witness" and plan.officer or nil)
end

---Writes this character's key entry when it can, else asks for the endorsement it needs next.
function Endorsing.Check()
    local guildKey, public = ns.Current.GuildKey(), ns.Keys.Public()
    if guildKey == "none" or not public or InCombatLockdown() or not ns.Live.Greeted() or ns.Live.Syncing() then return end
    local guild, me = ns.Current.RealGuild(), ns.Current.Player()
    local held = heldFor(guild, me, public)
    local rank = ns.Current.RankIndex()
    local plan = ns.Registry.Plan(guild, me, public, held, rank)
    if plan.write then
        ns.Registry.Write(guild, guildKey, plan.write, rank, ns.Current.Now(), me)
        local record = ns.Registry.Record(guild, me, public)
        if record and (record.full or #record.entries >= ns.Registry.MAX_ENTRIES) then guild.endorsing[me] = nil end
        ns.Changed()
    elseif plan.ask then
        ask(guild, guildKey, me, plan, held)
    end
end

---The endorsements held for this character's key in the guild played, checked, not written yet (/prorata keys).
---@return Prorata.Endorsement[]
function Endorsing.Held()
    local public = ns.Keys.Public()
    local mine = public and ns.Current.GuildKey() ~= "none" and ns.Current.RealGuild().endorsing
    mine = mine and mine[ns.Current.Player()]
    return mine and mine.key == public and mine.held or {}
end

---A guild member asks for this character's endorsement of their key; with an officer's endorsement, as its witness.
---@param guid string the asker, whom the game guarantees
---@param _ string their name as the message gave it: the guild list's is whispered back, as asks go
---@param key string? the public key their message carries
---@param guildKey any
---@param officer any
function Endorsing.OnAsk(guid, _, key, guildKey, officer)
    local me = ns.Current.Player()
    -- Another character of this account shares its key: its endorsement wouldn't count.
    if guildKey ~= ns.Current.GuildKey() or guildKey == "none" or not isKey(key) or guid == me
        or key == ns.Keys.Public() then
        return
    end
    ---@cast key string
    local rank = ns.Current.RankIndex()
    local asker = guildMember(guid)
    if rank == nil or not asker then return end
    local name = asker.name
    local guild = ns.Current.RealGuild()
    if officer ~= nil then
        -- A witness, an officer or not, checks the officer's rank in its own guild list.
        if not ns.Registry.Valid(officer, true) or officer.by == guid
            or officer.by == me or officer.pubkey == ns.Keys.Public() or officer.pubkey == key then
            return
        end
        local member = guildMember(officer.by)
        if not member or member.rankIndex ~= officer.rank or not ns.Registry.IsOfficer(guild, officer.rank) then return end
    end
    local now = GetTime()
    if now - (answeredAt[guid] or -ANSWER_AGAIN) < ANSWER_AGAIN then return end
    answeredAt[guid] = now
    local id = guid .. " " .. key .. " " .. (officer and officer.sig or "")
    local done = given[id]
    if done == true then return end
    if done then
        ns.Live.Whisper("N", name, guildKey, guid, key, done)
        return
    end
    given[id] = true
    local endorsement
    ns.Signing.Run(function()
        endorsement = ns.Registry.Endorse(guildKey, guid, key, me, rank, officer)
    end, function()
        given[id] = endorsement
        givenTo[#givenTo + 1] = name
        ns.Live.Whisper("N", name, guildKey, guid, key, endorsement)
    end)
end

---The players this character endorsed this session, by name (/prorata keys).
---@return string[]
function Endorsing.Given()
    return givenTo
end

---An endorsement of this character's key came back: held once its signature checks, and the key entry written as
---soon as it can be.
---@param guid string the endorser, whom the game guarantees
---@param guildKey any
---@param character any
---@param key any
---@param e any
function Endorsing.OnEndorsement(guid, guildKey, character, key, e)
    local me, public = ns.Current.Player(), ns.Keys.Public()
    if guildKey ~= ns.Current.GuildKey() or guildKey == "none" or character ~= me or key ~= public
        or not ns.Registry.Valid(e) or e.by ~= guid then
        return
    end
    ---@cast guildKey string
    ---@cast e Prorata.Endorsement
    local good = false
    ns.Signing.Run(function()
        good = ns.Registry.Checks(guildKey, me, public, e)
    end, function()
        if not good or ns.Current.GuildKey() ~= guildKey then return end
        ns.Registry.Hold(heldFor(ns.Current.RealGuild(), me, public), e)
        -- The next player can be asked at once.
        waitingUntil = 0
        Endorsing.Check()
    end)
end

---Looks every few seconds from now on.
function Endorsing.Start()
    C_Timer.NewTicker(CHECK_EVERY, Endorsing.Check)
end
