local _, ns = ...
---@cast ns Prorata.Namespace

---The rosters: each one has its own members, settings and ledger.
---@class Prorata.Rosters
local Rosters = {}
ns.Rosters = Rosters

---@class Prorata.RosterSettings
---@field startingEP number EP a player gets once, on joining the roster
---@field baseGP number added to every player's GP to compute the priority; never decays
---@field minEP number below it, a player is ranked after the others of the same response
---@field sessionEP number EP for being in a session: at its start, or on joining it later
---@field startBonusEP number more EP for being there at a session's start
---@field decayPercent number the weekly decay's percentage

---@class Prorata.Membership
---@field active boolean false once removed: kept so that a removal can be shared
---@field at number when it last changed
---@field by string GUID of who changed it

---@class Prorata.Roster
---@field name string
---@field created number
---@field createdBy string GUID
---@field archived boolean?
---@field settings Prorata.RosterSettings
---@field ruleset string? the ID of the ruleset it uses; the default one without
---@field members table<string, Prorata.Membership> by GUID

---A new roster's settings.
Rosters.DEFAULT_SETTINGS = {
    startingEP = 0,
    baseGP = 100,
    minEP = 0,
    sessionEP = 100,
    startBonusEP = 0,
    decayPercent = 10,
}

---The lowest value of each setting; baseGP is at least 1, so a priority never divides by 0.
local MINIMUM = { startingEP = 0, baseGP = 1, minEP = 0, sessionEP = 0, startBonusEP = 0, decayPercent = 0 }
local MAXIMUM = { decayPercent = 100 }

local MAX_NAME_LENGTH = 40

---A roster name without extra spaces, or nil when empty or too long.
---@param name string?
---@return string?
function Rosters.CleanName(name)
    name = name and name:gsub("%s+", " "):match("^%s*(.-)%s*$")
    if not name or name == "" or #name > MAX_NAME_LENGTH then return nil end
    return name
end

---The ID of the roster with that name, any case, archived ones too.
---@param guild Prorata.Guild
---@param name string
---@return string?
function Rosters.FindByName(guild, name)
    local lower = name:lower()
    for id, roster in pairs(guild.rosters) do
        if roster.name:lower() == lower then return id end
    end
end

---@param guild Prorata.Guild
---@param name string
---@param now number
---@param author string
---@return string? id
---@return "name"|"taken"? error
function Rosters.Create(guild, name, now, author)
    local clean = Rosters.CleanName(name)
    if not clean then return nil, "name" end
    if Rosters.FindByName(guild, clean) then return nil, "taken" end
    local settings = {}
    for key, value in pairs(Rosters.DEFAULT_SETTINGS) do settings[key] = value end
    local id = ns.Ids.New(author, now)
    guild.rosters[id] = { name = clean, created = now, createdBy = author, settings = settings, members = {} }
    ns.Ledger.RecordChange(guild, id, "create", now, author, { new = clean })
    return id
end

---@param guild Prorata.Guild
---@param id string
---@param name string
---@param now number
---@param author string
---@return boolean ok
---@return "roster"|"archived"|"name"|"taken"? error
function Rosters.Rename(guild, id, name, now, author)
    local roster = guild.rosters[id]
    if not roster then return false, "roster" end
    if roster.archived then return false, "archived" end
    local clean = Rosters.CleanName(name)
    if not clean then return false, "name" end
    local other = Rosters.FindByName(guild, clean)
    if other and other ~= id then return false, "taken" end
    if clean ~= roster.name then
        ns.Ledger.RecordChange(guild, id, "rename", now, author, { old = roster.name, new = clean })
        roster.name = clean
    end
    return true
end

---Archives a roster, which freezes it: nothing changes in it until it is brought back, or deleted. Not while one of
---its sessions is open.
---@param guild Prorata.Guild
---@param id string
---@param archived boolean
---@param now number
---@param author string
---@return boolean ok
---@return "roster"|"session"? error
function Rosters.SetArchived(guild, id, archived, now, author)
    local roster = guild.rosters[id]
    if not roster then return false, "roster" end
    if archived and #ns.Sessions.Open(guild, id) > 0 then return false, "session" end
    if (roster.archived == true) ~= archived then
        ns.Ledger.RecordChange(guild, id, archived and "archive" or "unarchive", now, author)
        roster.archived = archived or nil
    end
    return true
end

---What deleting the roster would remove: its active members, ledger entries and sessions.
---@param guild Prorata.Guild
---@param id string
---@return integer members
---@return integer entries
---@return integer sessions
function Rosters.Contents(guild, id)
    local members, entries, sessions = 0, 0, 0
    for _, membership in pairs(guild.rosters[id].members) do
        if membership.active then members = members + 1 end
    end
    for _, entry in pairs(guild.entries) do
        if entry.roster == id then entries = entries + 1 end
    end
    for _, session in pairs(guild.sessions) do
        if session.roster == id then sessions = sessions + 1 end
    end
    return members, entries, sessions
end

---Deletes an archived roster with its ledger entries and sessions. Its ID is kept, with when and by whom, so that the
---deletion can be shared.
---@param guild Prorata.Guild
---@param id string
---@param now number
---@param author string
---@return boolean ok
---@return "roster"|"active"? error
function Rosters.Delete(guild, id, now, author)
    local roster = guild.rosters[id]
    if not roster then return false, "roster" end
    if not roster.archived then return false, "active" end
    for entryId, entry in pairs(guild.entries) do
        if entry.roster == id then guild.entries[entryId] = nil end
    end
    for sessionId, session in pairs(guild.sessions) do
        if session.roster == id then guild.sessions[sessionId] = nil end
    end
    guild.rosters[id] = nil
    -- Guild tables saved before deletions existed have no such field.
    guild.deletedRosters = guild.deletedRosters or {}
    guild.deletedRosters[id] = { at = now, by = author }
    return true
end

---@param guild Prorata.Guild
---@param id string
---@param key string a field of Prorata.RosterSettings
---@param value number
---@param now number
---@param author string
---@return boolean ok
---@return "roster"|"archived"|"setting"|"value"? error
function Rosters.SetSetting(guild, id, key, value, now, author)
    local roster = guild.rosters[id]
    if not roster then return false, "roster" end
    if roster.archived then return false, "archived" end
    if Rosters.DEFAULT_SETTINGS[key] == nil then return false, "setting" end
    if type(value) ~= "number" or value ~= value or value < MINIMUM[key] or value > (MAXIMUM[key] or math.huge) then
        return false, "value"
    end
    if roster.settings[key] ~= value then
        ns.Ledger.RecordChange(guild, id, "setting", now, author, { key = key, old = roster.settings[key], new = value })
        roster.settings[key] = value
    end
    return true
end

---Chooses the ruleset the roster uses.
---@param guild Prorata.Guild
---@param id string
---@param ruleset string a ruleset's ID
---@param now number
---@param author string
---@return boolean ok
---@return "roster"|"archived"|"ruleset"? error
function Rosters.SetRuleset(guild, id, ruleset, now, author)
    local roster = guild.rosters[id]
    if not roster then return false, "roster" end
    if roster.archived then return false, "archived" end
    if not ns.Rulesets.All(guild)[ruleset] then return false, "ruleset" end
    local _, old = ns.Rulesets.OfRoster(guild, id)
    if old ~= ruleset then
        ns.Ledger.RecordChange(guild, id, "ruleset", now, author, { old = old, new = ruleset })
        roster.ruleset = ruleset
    end
    return true
end

---The roster's active members.
---@param guild Prorata.Guild
---@param id string
---@return string[] GUIDs
function Rosters.Members(guild, id)
    local list = {}
    for guid, membership in pairs(guild.rosters[id].members) do
        if membership.active then list[#list + 1] = guid end
    end
    table.sort(list)
    return list
end

---@param guild Prorata.Guild
---@param id string
---@param guid string
---@return boolean
function Rosters.IsMember(guild, id, guid)
    local roster = guild.rosters[id]
    local membership = roster and roster.members[guid]
    return membership ~= nil and membership.active
end

---Adds a player; the first time, the roster's starting EP goes with it.
---@param guild Prorata.Guild
---@param id string
---@param guid string
---@param now number
---@param author string
---@return boolean ok
---@return "roster"|"archived"|"member"? error
function Rosters.AddMember(guild, id, guid, now, author)
    local roster = guild.rosters[id]
    if not roster then return false, "roster" end
    if roster.archived then return false, "archived" end
    if Rosters.IsMember(guild, id, guid) then return false, "member" end
    roster.members[guid] = { active = true, at = now, by = author }
    ns.Ledger.RecordChange(guild, id, "add", now, author, { players = { guid } })
    if roster.settings.startingEP > 0 and not ns.Ledger.HasStartingEP(guild, id, guid) then
        -- Given once per player, even if two officers add them before sharing their entries.
        ns.Ledger.AwardEP(guild, id, { guid }, roster.settings.startingEP, "starting", now, author, { unique = "starting" })
    end
    return true
end

---Removes a player from the members; the ledger keeps their entries.
---@param guild Prorata.Guild
---@param id string
---@param guid string
---@param now number
---@param author string
---@return boolean ok
---@return "roster"|"archived"|"member"? error
function Rosters.RemoveMember(guild, id, guid, now, author)
    if not guild.rosters[id] then return false, "roster" end
    if guild.rosters[id].archived then return false, "archived" end
    if not Rosters.IsMember(guild, id, guid) then return false, "member" end
    guild.rosters[id].members[guid] = { active = false, at = now, by = author }
    ns.Ledger.RecordChange(guild, id, "remove", now, author, { players = { guid } })
    return true
end

---The roster IDs, by name; archived ones only when asked.
---@param guild Prorata.Guild
---@param includeArchived boolean?
---@return string[]
function Rosters.List(guild, includeArchived)
    local ids = {}
    for id, roster in pairs(guild.rosters) do
        if includeArchived or not roster.archived then ids[#ids + 1] = id end
    end
    table.sort(ids, function(a, b) return guild.rosters[a].name:lower() < guild.rosters[b].name:lower() end)
    return ids
end
