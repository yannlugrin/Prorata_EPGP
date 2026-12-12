local _, ns = ...
---@cast ns Prorata.Namespace

---Raid sessions: each is opened on one roster by the group's leader, and several can be open at once, on the same
---roster too. The session EP goes to the players present, online and in the leader's zone; the others get it when they
---come online in that zone, or when the leader gives it to them.
---@class Prorata.Sessions
local Sessions = {}
ns.Sessions = Sessions

---@class Prorata.Session
---@field roster string
---@field started number
---@field startedBy string GUID
---@field ended number?
---@field onceADay boolean the session EP goes to a player only once a day in the roster, unless the leader gives it
---@field attendees table<string, number|true> by GUID: every player seen in the session's group, with when first seen (true in sessions of earlier test builds)
---@field atStart table<string, true> by GUID: the players in the group at the start
---@field rewarded table<string, true> by GUID: the players who got the session's EP
---@field withheld table<string, true>? by GUID: the players the leader held back at the start, never rewarded on their own
---@field sessionEP number? this session's EP; the roster's setting in sessions of earlier test builds
---@field startBonusEP number? this session's start bonus; the roster's setting in sessions of earlier test builds
---@field recipients { disenchant: string?, bank: string? }? the GUIDs of the players who get the items disenchanted and banked, chosen in the loot window

---The amounts a session gives, chosen at its start.
---@class Prorata.SessionAmounts
---@field sessionEP number
---@field startBonusEP number

Sessions.MAX_SESSION_EP = 9999
Sessions.MAX_START_BONUS_EP = 999

---A player of the group, as the game shows them now.
---@class Prorata.Presence
---@field guid string
---@field online boolean
---@field inZone boolean in the leader's zone

---@alias Prorata.SkipReason "offline"|"zone"|"today"|"withheld"

---Whether the player got a session EP in the roster since that time, not reverted.
---@param guild Prorata.Guild
---@param roster string
---@param guid string
---@param since number
---@return boolean
function Sessions.RewardedSince(guild, roster, guid, since)
    local reverted = ns.Ledger.RevertedSet(guild, roster)
    for id, entry in pairs(guild.entries) do
        if entry.roster == roster and entry.reason == "session" and entry.time >= since and not reverted[id] then
            for _, player in ipairs(entry.players) do
                if player == guid then return true end
            end
        end
    end
    return false
end

---Why a player doesn't get the session EP on their own, or nil when they do.
---@param guild Prorata.Guild
---@param session { roster: string, onceADay: boolean, withheld: table<string, true>? }
---@param presence Prorata.Presence
---@param dayStart number when the day began: the last daily reset
---@return Prorata.SkipReason?
local function skipReason(guild, session, presence, dayStart)
    if session.withheld and session.withheld[presence.guid] then return "withheld" end
    if not presence.online then return "offline" end
    if not presence.inZone then return "zone" end
    if session.onceADay and Sessions.RewardedSince(guild, session.roster, presence.guid, dayStart) then return "today" end
end

---Fills in the fields a session saved by an earlier test build lacks: everyone seen counts as rewarded.
---@param session Prorata.Session
local function complete(session)
    local function copy(t)
        local c = {}
        for k, v in pairs(t) do c[k] = v end
        return c
    end
    session.rewarded = session.rewarded or copy(session.attendees)
    session.atStart = session.atStart or copy(session.attendees)
    if session.onceADay == nil then session.onceADay = true end
end

---The session EP and start bonus the session gives.
---@param guild Prorata.Guild
---@param id string
---@return number sessionEP
---@return number startBonusEP
function Sessions.Amounts(guild, id)
    local session = guild.sessions[id]
    local settings = guild.rosters[session.roster].settings
    return session.sessionEP or settings.sessionEP, session.startBonusEP or settings.startBonusEP
end

---Gives the session's EP to the players, and the start bonus too when `bonus`.
---@param guild Prorata.Guild
---@param id string
---@param players string[]
---@param bonus boolean
---@param now number
---@param author string
local function reward(guild, id, players, bonus, now, author)
    if #players == 0 then return end
    local session = guild.sessions[id]
    local sessionEP, startBonusEP = Sessions.Amounts(guild, id)
    for _, guid in ipairs(players) do session.rewarded[guid] = true end
    -- Given once per player and session, even if written twice.
    if sessionEP > 0 then
        ns.Ledger.AwardEP(guild, session.roster, players, sessionEP, "session", now, author,
            { session = id, unique = "session:" .. id })
    end
    if bonus and startBonusEP > 0 then
        ns.Ledger.AwardEP(guild, session.roster, players, startBonusEP, "bonus", now, author,
            { session = id, unique = "bonus:" .. id })
    end
end

---Who a session started now would skip, and why: what Start does without the leader's choices.
---@param guild Prorata.Guild
---@param roster string
---@param group Prorata.Presence[]
---@param dayStart number
---@param onceADay boolean
---@return table<string, Prorata.SkipReason> by GUID
function Sessions.Preview(guild, roster, group, dayStart, onceADay)
    local session, skipped = { roster = roster, onceADay = onceADay }, {}
    for _, presence in ipairs(group) do skipped[presence.guid] = skipReason(guild, session, presence, dayStart) end
    return skipped
end

---Why an attendee who hasn't got the session's EP doesn't get it now: as the group shows them, or nil when not in it.
---@param guild Prorata.Guild
---@param id string
---@param presence Prorata.Presence?
---@param dayStart number
---@return Prorata.SkipReason?
function Sessions.Waiting(guild, id, presence, dayStart)
    if not presence then return nil end
    return skipReason(guild, guild.sessions[id], presence, dayStart)
end

---Opens a session with the group: the players online, in the leader's zone and, with `onceADay`, not rewarded since
---`dayStart`, get the session's EP and the start bonus; the others are returned with the reason. The leader's
---`choices` change that for a player: true gives them the EP anyway, false holds it back, even later. The session
---gives the roster's session EP and start bonus, or the `amounts` chosen for it: whole numbers up to
---MAX_SESSION_EP and MAX_START_BONUS_EP.
---@param guild Prorata.Guild
---@param roster string
---@param group Prorata.Presence[]
---@param now number
---@param author string
---@param dayStart number
---@param onceADay boolean
---@param choices table<string, boolean>? by GUID
---@param amounts Prorata.SessionAmounts?
---@return string? id
---@return table<string, Prorata.SkipReason>|"roster"|"archived"|"amount"|"open" skipped the players skipped by GUID, or the error; "open" when the leader has a session open already
function Sessions.Start(guild, roster, group, now, author, dayStart, onceADay, choices, amounts)
    local data = guild.rosters[roster]
    if not data then return nil, "roster" end
    if data.archived then return nil, "archived" end
    -- One session for a group: its leader's.
    if Sessions.OpenBy(guild, author) then return nil, "open" end
    local sessionEP = amounts and amounts.sessionEP or data.settings.sessionEP
    local startBonusEP = amounts and amounts.startBonusEP or data.settings.startBonusEP
    local function valid(n, max)
        return type(n) == "number" and n >= 0 and n <= max and n == math.floor(n)
    end
    if amounts and not (valid(sessionEP, Sessions.MAX_SESSION_EP) and valid(startBonusEP, Sessions.MAX_START_BONUS_EP)) then
        return nil, "amount"
    end
    local id = ns.Ids.New(author, now)
    local session = {
        roster = roster, started = now, startedBy = author, onceADay = onceADay,
        attendees = {}, atStart = {}, rewarded = {}, withheld = {}, sessionEP = sessionEP, startBonusEP = startBonusEP,
    }
    guild.sessions[id] = session
    local players, skipped = {}, {}
    for _, presence in ipairs(group) do
        local guid = presence.guid
        session.attendees[guid] = now
        session.atStart[guid] = true
        local choice = choices and choices[guid]
        local reason = skipReason(guild, session, presence, dayStart)
        if choice == false then
            session.withheld[guid] = true
            reason = "withheld"
        elseif choice == true then
            reason = nil
        end
        if reason then skipped[guid] = reason else players[#players + 1] = guid end
    end
    reward(guild, id, players, true, now, author)
    return id, skipped
end

---The group changed: a player not rewarded yet gets the session's EP once online and in the leader's zone, unless
---already rewarded that day with `onceADay`. Only the leader's client calls it.
---@param guild Prorata.Guild
---@param id string
---@param group Prorata.Presence[]
---@param now number
---@param author string
---@param dayStart number
---@return string[] rewarded the GUIDs rewarded now
function Sessions.Update(guild, id, group, now, author, dayStart)
    local session = guild.sessions[id]
    if not session or session.ended or guild.rosters[session.roster].archived then return {} end
    complete(session)
    local players = {}
    for _, presence in ipairs(group) do
        session.attendees[presence.guid] = session.attendees[presence.guid] or now
        if not session.rewarded[presence.guid] and not skipReason(guild, session, presence, dayStart) then
            players[#players + 1] = presence.guid
        end
    end
    reward(guild, id, players, false, now, author)
    return players
end

---The leader gives the session's EP to a player it skipped: offline, in another zone, already rewarded that day, or
---held back at the start. The session EP alone: the start bonus is given at the start only.
---@param guild Prorata.Guild
---@param id string
---@param guid string
---@param now number
---@param author string
---@return boolean ok
---@return "session"|"ended"|"archived"|"absent"|"rewarded"? error
function Sessions.Reward(guild, id, guid, now, author)
    local session = guild.sessions[id]
    if not session then return false, "session" end
    if session.ended then return false, "ended" end
    if guild.rosters[session.roster].archived then return false, "archived" end
    complete(session)
    if not session.attendees[guid] then return false, "absent" end
    if session.rewarded[guid] then return false, "rewarded" end
    if session.withheld then session.withheld[guid] = nil end
    reward(guild, id, { guid }, false, now, author)
    return true
end

---@param guild Prorata.Guild
---@param id string
---@param now number
---@return boolean ok
---@return "session"|"ended"? error
function Sessions.End(guild, id, now)
    local session = guild.sessions[id]
    if not session then return false, "session" end
    if session.ended then return false, "ended" end
    session.ended = now
    return true
end

---The EP each player got from the session, as the standings count it.
---@param guild Prorata.Guild
---@param id string
---@return table<string, number> by GUID
function Sessions.Earned(guild, id)
    local session = guild.sessions[id]
    local skipped = ns.Ledger.Skipped(guild, session.roster)
    local earned = {}
    for entryId, entry in pairs(guild.entries) do
        if entry.session == id and entry.kind == "ep" then
            for _, guid in ipairs(entry.players) do
                if ns.Ledger.Counts(skipped, entryId, guid) then earned[guid] = (earned[guid] or 0) + entry.amount end
            end
        end
    end
    return earned
end

---The open sessions' IDs, the oldest first; only the roster's when given.
---@param guild Prorata.Guild
---@param roster string?
---@return string[]
function Sessions.Open(guild, roster)
    local ids = {}
    for id, session in pairs(guild.sessions) do
        if not session.ended and (not roster or session.roster == roster) then ids[#ids + 1] = id end
    end
    table.sort(ids, function(a, b)
        local sa, sb = guild.sessions[a].started, guild.sessions[b].started
        if sa ~= sb then return sa < sb end
        return a < b
    end)
    return ids
end

---The open session the leader started, on any roster: a leader has one at most.
---@param guild Prorata.Guild
---@param author string GUID
---@return string? id
function Sessions.OpenBy(guild, author)
    for _, id in ipairs(Sessions.Open(guild)) do
        if guild.sessions[id].startedBy == author then return id end
    end
end

---Whether the player is in an open session of the roster: there, they count as one of its members.
---@param guild Prorata.Guild
---@param roster string
---@param guid string
---@return boolean
function Sessions.IsAttending(guild, roster, guid)
    for _, id in ipairs(Sessions.Open(guild, roster)) do
        if guild.sessions[id].attendees[guid] then return true end
    end
    return false
end
