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
---@field attendees table<string, true> by GUID: every player seen in the session's group
---@field atStart table<string, true> by GUID: the players in the group at the start
---@field rewarded table<string, true> by GUID: the players who got the session's EP

---A player of the group, as the game shows them now.
---@class Prorata.Presence
---@field guid string
---@field online boolean
---@field inZone boolean in the leader's zone

---@alias Prorata.SkipReason "offline"|"zone"|"today"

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
---@param session Prorata.Session
---@param presence Prorata.Presence
---@param dayStart number when the day began: the last daily reset
---@return Prorata.SkipReason?
local function skipReason(guild, session, presence, dayStart)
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
    local settings = guild.rosters[session.roster].settings
    local fields = { session = id }
    for _, guid in ipairs(players) do session.rewarded[guid] = true end
    if settings.sessionEP > 0 then
        ns.Ledger.AwardEP(guild, session.roster, players, settings.sessionEP, "session", now, author, fields)
    end
    if bonus and settings.startBonusEP > 0 then
        ns.Ledger.AwardEP(guild, session.roster, players, settings.startBonusEP, "bonus", now, author, fields)
    end
end

---Opens a session with the group: the players online, in the leader's zone and, with `onceADay`, not rewarded since
---`dayStart`, get the session's EP and the start bonus; the others are returned with the reason.
---@param guild Prorata.Guild
---@param roster string
---@param group Prorata.Presence[]
---@param now number
---@param author string
---@param dayStart number
---@param onceADay boolean
---@return string? id
---@return table<string, Prorata.SkipReason>|"roster"|"archived" skipped the players skipped by GUID, or the error
function Sessions.Start(guild, roster, group, now, author, dayStart, onceADay)
    local data = guild.rosters[roster]
    if not data then return nil, "roster" end
    if data.archived then return nil, "archived" end
    local id = ns.Ids.New(author, now)
    local session = {
        roster = roster, started = now, startedBy = author, onceADay = onceADay, attendees = {}, atStart = {}, rewarded = {},
    }
    guild.sessions[id] = session
    local players, skipped = {}, {}
    for _, presence in ipairs(group) do
        session.attendees[presence.guid] = true
        session.atStart[presence.guid] = true
        local reason = skipReason(guild, session, presence, dayStart)
        if reason then skipped[presence.guid] = reason else players[#players + 1] = presence.guid end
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
        session.attendees[presence.guid] = true
        if not session.rewarded[presence.guid] and not skipReason(guild, session, presence, dayStart) then
            players[#players + 1] = presence.guid
        end
    end
    reward(guild, id, players, false, now, author)
    return players
end

---The leader gives the session's EP to a player it skipped: offline, in another zone, or already rewarded that day.
---A player there at the start gets the start bonus too.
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
    reward(guild, id, { guid }, session.atStart[guid] == true, now, author)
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
