local _, ns = ...
---@cast ns Prorata.Namespace

---Raid sessions: each is opened on one roster, and several can be open at once, on the same roster too.
---@class Prorata.Sessions
local Sessions = {}
ns.Sessions = Sessions

---@class Prorata.Session
---@field roster string
---@field started number
---@field startedBy string GUID
---@field ended number?
---@field attendees table<string, true> by GUID: who got the session's EP

---Opens a session: the players present get the session's EP and the start bonus.
---@param guild Prorata.Guild
---@param roster string
---@param players string[] the GUIDs of the players present
---@param now number
---@param author string
---@return string? id
---@return "roster"|"archived"? error
function Sessions.Start(guild, roster, players, now, author)
    local data = guild.rosters[roster]
    if not data then return nil, "roster" end
    if data.archived then return nil, "archived" end
    local id = ns.Ids.New(author, now)
    local attendees = {}
    for _, guid in ipairs(players) do attendees[guid] = true end
    guild.sessions[id] = { roster = roster, started = now, startedBy = author, attendees = attendees }
    if #players > 0 then
        local fields = { session = id }
        if data.settings.sessionEP > 0 then
            ns.Ledger.AwardEP(guild, roster, players, data.settings.sessionEP, "session", now, author, fields)
        end
        if data.settings.startBonusEP > 0 then
            ns.Ledger.AwardEP(guild, roster, players, data.settings.startBonusEP, "bonus", now, author, fields)
        end
    end
    return id
end

---A player joining an open session gets its EP, once; not the start bonus.
---@param guild Prorata.Guild
---@param id string
---@param guid string
---@param now number
---@param author string
---@return boolean ok
---@return "session"|"ended"|"archived"|"attendee"? error
function Sessions.Join(guild, id, guid, now, author)
    local session = guild.sessions[id]
    if not session then return false, "session" end
    if session.ended then return false, "ended" end
    if guild.rosters[session.roster].archived then return false, "archived" end
    if session.attendees[guid] then return false, "attendee" end
    session.attendees[guid] = true
    local amount = guild.rosters[session.roster].settings.sessionEP
    if amount > 0 then
        ns.Ledger.AwardEP(guild, session.roster, { guid }, amount, "session", now, author, { session = id })
    end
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
