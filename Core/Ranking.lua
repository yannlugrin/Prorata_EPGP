local _, ns = ...
---@cast ns Prorata.Namespace

---Recording guild rank changes in the ledger (Registry): a rank entry with an officer's endorsement of the new rank,
---witnessed by another player, an officer or not, both having checked it in their own guild list.
---
---Recording: every few seconds, out of combat, once the guild is greeted and sync is quiet, an officer's client looks in
---its guild list (offline members included) for a member whose rank differs from the one the ledger records; one with
---none recorded yet is left to their key entry. A change this officer made (promote, demote, a rank set: hooked) is
---recorded as soon as the guild list shows it; another, after a while, to leave it to the officer who made it. The
---officer endorses the new rank, then asks another member online with Prorata to witness it (one who isn't an officer
---first), and writes
---the rank entry. A player whose own rank differs from the ledger's, after a longer while, asks an officer for their
---endorsement, then a witness, and writes their own rank entry. Before writing, the ledger is read again: a rank recorded
---meanwhile isn't written twice.
---
---Giving: an officer endorses a member's rank when that member asks for it and its guild list shows that rank; a
---player witnesses an officer's endorsement when its guild list shows both ranks. Signed and checked
---in the background (Signing.Run).
---@class Prorata.Ranking
local Ranking = {}
ns.Ranking = Ranking

-- Seconds between two looks.
local CHECK_EVERY = 20
-- Seconds a rank another officer may have changed is left to them; a player's own, to the officers.
local OFFICER_WAIT, OWN_WAIT = 60, 120
-- Seconds a change this officer made is recorded at once.
local MADE_RECENTLY = 600
-- Seconds an ask waits for its answer before another player is asked, and before the same player is asked again.
local ASK_WAIT, ASK_AGAIN = 15, 300
-- Seconds before answering the same player's ask again.
local ANSWER_AGAIN = 10

---What is being recorded, by this client: a member's rank as an officer, or this player's own.
---@class Prorata.RankRecording
---@field character string the GUID of the member whose rank it is
---@field rank integer the rank index to record
---@field officer Prorata.Endorsement? the officer's endorsement, once held: this officer's own, or one asked for
---@field signing boolean? this officer's own endorsement is being signed

---@type Prorata.RankRecording?
local recording
---@type table<string, number> by GUID and rank: when this client first saw that member at a rank the ledger doesn't
---record (GetTime)
local seenSince = {}
---@type table<string, number> by GUID or lower-case name: when this player changed their rank (GetTime)
local madeAt = {}
---@type table<string, number> by GUID: when this session asked them (GetTime)
local asked = {}
-- When the ask sent last stops being waited for (GetTime).
local waitingUntil = 0
---@type table<string, Prorata.Endorsement|true> by asker, character, rank and officer's signature: the endorsement
---given, or true while it is signed
local given = {}
---@type table<string, number> by GUID: when their last ask was answered (GetTime)
local answeredAt = {}

---The guild list's member with that GUID.
---@param guid string
---@return Prorata.GuildMember?
local function guildMember(guid)
    for _, member in ipairs(ns.Current.GuildMembers()) do
        if member.guid == guid then return member end
    end
end

---Whether this player made that member's rank change lately (a hook on the game's functions).
---@param member Prorata.GuildMember
---@return boolean
local function madeByMe(member)
    local at = madeAt[member.guid] or madeAt[member.name:lower()]
    return at ~= nil and GetTime() - at < MADE_RECENTLY
end

---Whether two characters share a key registered for both: one account's.
---@param guild Prorata.Guild
---@param a string GUID
---@param b string GUID
---@return boolean
local function sharesAny(guild, a, b)
    for key in pairs(guild.keys and guild.keys[b] or {}) do
        if ns.Registry.SharesKey(guild, a, key) then return true end
    end
    return false
end

---Whispers a rank ask to one member online with Prorata: an officer for their endorsement (`officer` nil), else
---another player to witness `officer`, one who isn't an officer first; none twice within a few minutes, and one ask at
---a time.
---@param guild Prorata.Guild
---@param guildKey string
---@param character string the GUID of the member whose rank it is
---@param rank integer
---@param officer Prorata.Endorsement?
local function ask(guild, guildKey, character, rank, officer)
    local now = GetTime()
    if now < waitingUntil then return end
    local me = ns.Current.Player()
    local officers, others = {}, {}
    for _, member in ipairs(ns.Current.GuildMembers()) do
        local version = ns.Versions.Of(member.guid)
        if member.online and member.guid ~= me and member.guid ~= character and member.rankIndex and version
            and version.protocol >= ns.Versions.PROTOCOL and now - (asked[member.guid] or -ASK_AGAIN) >= ASK_AGAIN
            and not (officer and member.guid == officer.by)
            -- Three keys: not a character of this account, nor of the officer's or the member's.
            and not ns.Registry.SharesKey(guild, member.guid, ns.Keys.Public())
            and not (officer and ns.Registry.SharesKey(guild, member.guid, officer.pubkey))
            and not sharesAny(guild, member.guid, character) then
            local list = ns.Registry.IsOfficer(guild, member.rankIndex) and officers or others
            list[#list + 1] = member
        end
    end
    -- An officer's endorsement from an officer; a witness, one who isn't an officer first.
    local target = officer == nil and officers[1] or officer and (others[1] or officers[1])
    if not target then return end
    asked[target.guid] = now
    waitingUntil = now + ASK_WAIT
    ns.Live.Whisper("R", target.name, guildKey, character, rank, officer)
end

---The member this officer should record a rank for, and that rank: a change it made, at once; another one seen for a
---while. Members with no rank recorded, and this officer, are left out.
---@param guild Prorata.Guild
---@param me string
---@return string? character
---@return integer? rank
local function toRecord(guild, me)
    local now, later = GetTime(), nil
    for _, member in ipairs(ns.Current.GuildMembers()) do
        -- Not a character of this account: it shares this officer's key.
        local recorded = member.rankIndex and member.guid ~= me and ns.Registry.Rank(guild, member.guid)
            and not ns.Registry.SharesKey(guild, member.guid, ns.Keys.Public())
        if recorded and recorded ~= member.rankIndex then
            local seen = member.guid .. " " .. member.rankIndex
            seenSince[seen] = seenSince[seen] or now
            if madeByMe(member) then return member.guid, member.rankIndex end
            if not later and now - seenSince[seen] >= OFFICER_WAIT then later = member end
        end
    end
    if later then return later.guid, later.rankIndex end
end

---Whether a recording still has to be made: the ledger doesn't record that rank yet, and the guild list shows it.
---@param guild Prorata.Guild
---@param r Prorata.RankRecording
---@return boolean
local function stillNeeded(guild, r)
    if ns.Registry.Rank(guild, r.character) == r.rank then return false end
    local member = guildMember(r.character)
    return member ~= nil and member.rankIndex == r.rank
end

---Records what needs it: an officer's endorsement, signed or asked for, then a witness asked for.
function Ranking.Check()
    local guildKey = ns.Current.GuildKey()
    if guildKey == "none" or not ns.Keys.Public() or InCombatLockdown() or not ns.Live.Greeted() or ns.Live.Syncing() then
        return
    end
    local rank = ns.Current.RankIndex()
    if rank == nil then return end
    local guild, me = ns.Current.Guild(), ns.Current.Player()
    local officer = ns.Registry.IsOfficer(guild, rank)
    if recording and not stillNeeded(guild, recording) then recording = nil end
    if not recording then
        local character, newRank = nil, nil
        if officer then character, newRank = toRecord(guild, me) end
        -- This player's own rank, left a while longer to the officers.
        local recorded = ns.Registry.Rank(guild, me)
        if not character and recorded and recorded ~= rank then
            local seen = me .. " " .. rank
            seenSince[seen] = seenSince[seen] or GetTime()
            if GetTime() - seenSince[seen] >= OWN_WAIT then character, newRank = me, rank end
        end
        if not character then return end
        ---@cast newRank integer
        recording = { character = character, rank = newRank }
    end
    local r = recording
    if r.officer then
        ask(guild, guildKey, r.character, r.rank, r.officer)
    elseif officer and r.character ~= me then
        -- This officer endorses the new rank itself.
        if r.signing then return end
        r.signing = true
        local endorsement
        ns.Signing.Run(function()
            endorsement = ns.Registry.Endorse(guildKey, r.character, nil, r.rank, me, rank)
        end, function()
            r.signing = nil
            if recording == r then
                r.officer = endorsement
                waitingUntil = 0
                Ranking.Check()
            end
        end)
    else
        ask(guild, guildKey, r.character, r.rank, nil)
    end
end

---A rank change made by this player: recorded at once, once the guild list shows it.
---@param who string a name or a GUID
local function made(who)
    if type(who) ~= "string" or who == "" then return end
    madeAt[who:match("^Player%-") and who or who:lower()] = GetTime()
    -- The guild list comes back changed a moment later.
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
    C_Timer.After(3, Ranking.Check)
end

---A guild member asks for this character's endorsement of a member's rank: as an officer (`officer` nil), of their own
---rank; as a witness, of an officer's endorsement.
---@param guid string the asker, whom the game guarantees
---@param guildKey any
---@param character any the GUID of the member whose rank it is
---@param rank any
---@param officer any the officer's endorsement to witness
function Ranking.OnAsk(guid, guildKey, character, rank, officer)
    local me = ns.Current.Player()
    if guildKey ~= ns.Current.GuildKey() or guildKey == "none" or type(character) ~= "string" or type(rank) ~= "number"
        or character == me then
        return
    end
    ---@cast guildKey string
    local myRank = ns.Current.RankIndex()
    local asker, member = guildMember(guid), guildMember(character)
    if myRank == nil or not asker or not member or member.rankIndex ~= rank then return end
    local guild = ns.Current.Guild()
    if officer == nil then
        -- An officer endorses only the asker's own rank, and not with the key of the asker's account.
        if guid ~= character or not ns.Registry.IsOfficer(guild, myRank)
            or ns.Registry.SharesKey(guild, character, ns.Keys.Public()) then
            return
        end
    else
        -- A witness, an officer or not, checks the officer's rank in its own guild list, and is asked by the officer or
        -- by the member whose rank it is.
        if not ns.Registry.Valid(officer, true) or officer.by == me or officer.pubkey == ns.Keys.Public()
            or ns.Registry.SharesKey(guild, character, ns.Keys.Public())
            or ns.Registry.SharesKey(guild, character, officer.pubkey)
            or officer.by == character or (guid ~= officer.by and guid ~= character) then
            return
        end
        local endorser = guildMember(officer.by)
        if not endorser or endorser.rankIndex ~= officer.rank or not ns.Registry.IsOfficer(guild, officer.rank) then
            return
        end
    end
    local now = GetTime()
    if now - (answeredAt[guid] or -ANSWER_AGAIN) < ANSWER_AGAIN then return end
    answeredAt[guid] = now
    local id = table.concat({ guid, character, rank, officer and officer.sig or "" }, " ")
    local done = given[id]
    if done == true then return end
    if done then
        ns.Live.Whisper("M", asker.name, guildKey, character, rank, done)
        return
    end
    given[id] = true
    local endorsement
    ns.Signing.Run(function()
        endorsement = ns.Registry.Endorse(guildKey, character, nil, rank, me, myRank, officer)
    end, function()
        given[id] = endorsement
        ns.Live.Whisper("M", asker.name, guildKey, character, rank, endorsement)
    end)
end

---An endorsement of the rank being recorded came back: an officer's is held, a witness's makes the rank entry, once
---its signature checks and the ledger still doesn't record that rank.
---@param guid string the endorser, whom the game guarantees
---@param guildKey any
---@param character any
---@param rank any
---@param e any
function Ranking.OnEndorsement(guid, guildKey, character, rank, e)
    local r = recording
    if not r or guildKey ~= ns.Current.GuildKey() or guildKey == "none" or character ~= r.character or rank ~= r.rank
        or not ns.Registry.Valid(e) or e.by ~= guid then
        return
    end
    ---@cast guildKey string
    ---@cast e Prorata.Endorsement
    -- The officer's asked for, or a witness's of the officer's held.
    if r.officer then
        if not e.officer or e.officer.sig ~= r.officer.sig then return end
    elseif e.officer then
        return
    end
    local good = false
    ns.Signing.Run(function()
        good = ns.Registry.Checks(guildKey, r.character, nil, r.rank, e)
    end, function()
        if not good or recording ~= r or ns.Current.GuildKey() ~= guildKey then return end
        local guild = ns.Current.Guild()
        waitingUntil = 0
        if not r.officer then
            if not ns.Registry.IsOfficer(guild, e.rank) then return end
            r.officer = e
            Ranking.Check()
            return
        end
        recording = nil
        if not stillNeeded(guild, r) or not ns.Registry.IsFull(guild, r.character, { e }) then return end
        ns.Registry.WriteRank(guild, guildKey, r.character, r.rank, { e }, ns.Current.Now(), ns.Current.Player())
        ns.Changed()
    end)
end

---The rank being recorded by this client, for /prorata keys: the member's GUID and the rank; nil when none.
---@return string? character
---@return integer? rank
function Ranking.Recording()
    if recording then return recording.character, recording.rank end
end

---Looks every few seconds from now on, and catches the rank changes this player makes.
function Ranking.Start()
    C_Timer.NewTicker(CHECK_EVERY, Ranking.Check)
    if C_GuildInfo then
        if C_GuildInfo.Promote then hooksecurefunc(C_GuildInfo, "Promote", made) end
        if C_GuildInfo.Demote then hooksecurefunc(C_GuildInfo, "Demote", made) end
        if C_GuildInfo.SetGuildRankOrder then hooksecurefunc(C_GuildInfo, "SetGuildRankOrder", made) end
    end
end
