local _, ns = ...
---@cast ns Prorata.Namespace

---The rosters: each one has its own members, settings and ledger. Every change is a roster entry in the ledger, which
---Rosters.Apply makes; the rosters are never changed otherwise (State).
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
---@field standbyPercent number the share of the session EP a standby player gets, 0 to 100
---@field standbyConfirm number 1: a standby player gets 0 at a session's start and the EP once they confirm; 0: at once

---@class Prorata.Membership
---@field active boolean false once removed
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
---@field standby table<string, { at: number, by: string }> by GUID: the players put on standby, who get a part in each
---of the roster's sessions without being in its group; only those put on it since the daily reset count

---A new roster's settings.
Rosters.DEFAULT_SETTINGS = {
    startingEP = 0,
    baseGP = 500,
    minEP = 0,
    sessionEP = 1000,
    startBonusEP = 100,
    decayPercent = 15,
    standbyPercent = 100,
    standbyConfirm = 1,
}

---The lowest value of each setting; baseGP is at least 1, so a priority never divides by 0.
local MINIMUM = { startingEP = 0, baseGP = 1, minEP = 0, sessionEP = 0, startBonusEP = 0, decayPercent = 0,
    standbyPercent = 0, standbyConfirm = 0 }
local MAXIMUM = { decayPercent = 100, standbyPercent = 100, standbyConfirm = 1 }
-- Settings that are whole numbers: a switch.
local WHOLE = { standbyConfirm = true }

local MAX_NAME_LENGTH = 40

---Whether a value fits a setting.
---@param key string
---@param value any
---@return boolean
local function validSetting(key, value)
    return Rosters.DEFAULT_SETTINGS[key] ~= nil and type(value) == "number" and value == value
        and value >= MINIMUM[key] and value <= (MAXIMUM[key] or math.huge) and (not WHOLE[key] or value == math.floor(value))
end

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
    ns.Ledger.RecordChange(guild, id, "create", now, author, { new = clean, settings = settings })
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

---Deletes an archived roster: it is gone from every list, its sessions too, and its whole chain from every client's
---ledger (Ledger.Prune); only the deletion stays, in the guild's chain. Its ID is kept in deletedRosters, with when
---and by whom.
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
    ns.Ledger.RecordChange(guild, id, "delete", now, author)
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
    if not validSetting(key, value) then return false, "value" end
    if roster.settings[key] ~= value then
        ns.Ledger.RecordChange(guild, id, "setting", now, author, { key = key, old = roster.settings[key], new = value })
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
    local added, err = Rosters.AddMembers(guild, id, { guid }, now, author)
    if not added[1] then return false, err or "member" end
    return true
end

---Adds players at once, those not members yet, in one entry; the first time, the roster's starting EP goes with it, in
---one entry for those who never got it.
---@param guild Prorata.Guild
---@param id string
---@param guids string[]
---@param now number
---@param author string
---@return string[] added the players added, in the order given
---@return "roster"|"archived"? error
function Rosters.AddMembers(guild, id, guids, now, author)
    local roster = guild.rosters[id]
    if not roster then return {}, "roster" end
    if roster.archived then return {}, "archived" end
    local added, seen = {}, {}
    for _, guid in ipairs(guids) do
        if not seen[guid] and not Rosters.IsMember(guild, id, guid) then added[#added + 1] = guid end
        seen[guid] = true
    end
    if not added[1] then return added end
    ns.Ledger.RecordChange(guild, id, "add", now, author, { players = added })
    if roster.settings.startingEP > 0 then
        local starting = {}
        for _, guid in ipairs(added) do
            if not ns.Ledger.HasStartingEP(guild, id, guid) then starting[#starting + 1] = guid end
        end
        -- Given once per player, even if two officers add them before sharing their entries.
        if starting[1] then
            ns.Ledger.AwardEP(guild, id, starting, roster.settings.startingEP, "starting", now, author,
                { unique = "starting" })
        end
    end
    return added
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
    ns.Ledger.RecordChange(guild, id, "remove", now, author, { players = { guid } })
    return true
end

---The roster's players on standby: put on its list since the day began. The list is for the day: at the daily reset,
---it starts empty, without an entry.
---@param guild Prorata.Guild
---@param id string
---@param dayStart number when the day began: the last daily reset
---@return string[] GUIDs
function Rosters.Standby(guild, id, dayStart)
    local list = {}
    local roster = guild.rosters[id]
    for guid, added in pairs(roster and roster.standby or {}) do
        if added.at >= dayStart then list[#list + 1] = guid end
    end
    table.sort(list)
    return list
end

---@param guild Prorata.Guild
---@param id string
---@param guid string
---@param dayStart number when the day began: the last daily reset
---@return boolean
function Rosters.IsStandby(guild, id, guid, dayStart)
    local roster = guild.rosters[id]
    local added = roster and roster.standby[guid]
    return added ~= nil and added.at >= dayStart
end

---Puts a player on the roster's standby list for the day, or takes them off it: on it, they get a part in each of the
---roster's sessions without being in its group (Sessions).
---@param guild Prorata.Guild
---@param id string
---@param guid string
---@param standby boolean
---@param now number
---@param author string
---@param dayStart number when the day began: the last daily reset
---@return boolean ok
---@return "roster"|"archived"|"unchanged"? error
function Rosters.SetStandby(guild, id, guid, standby, now, author, dayStart)
    local roster = guild.rosters[id]
    if not roster then return false, "roster" end
    if roster.archived then return false, "archived" end
    if Rosters.IsStandby(guild, id, guid, dayStart) == standby then return false, "unchanged" end
    ns.Ledger.RecordChange(guild, id, standby and "standby" or "unstandby", now, author, { players = { guid } })
    return true
end

---Takes every player of the day off the roster's standby list, in one entry.
---@param guild Prorata.Guild
---@param id string
---@param now number
---@param author string
---@param dayStart number when the day began: the last daily reset
---@return boolean ok
---@return "roster"|"archived"|"empty"? error
---@return integer? count the players taken off
function Rosters.ClearStandby(guild, id, now, author, dayStart)
    local roster = guild.rosters[id]
    if not roster then return false, "roster" end
    if roster.archived then return false, "archived" end
    local players = Rosters.Standby(guild, id, dayStart)
    if players[1] == nil then return false, "empty" end
    ns.Ledger.RecordChange(guild, id, "unstandby", now, author, { players = players })
    return true, nil, #players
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

---The roster shown until the player picks one: their favorite, else the first they are a member of, else the first;
---archived ones left out.
---@param guild Prorata.Guild
---@param guid string the player
---@param favorite string? their favorite roster's ID
---@return string? id
---@return boolean theirs the favorite or one they are a member of, not only the first
function Rosters.Default(guild, guid, favorite)
    if favorite and guild.rosters[favorite] and not guild.rosters[favorite].archived then return favorite, true end
    local ids = Rosters.List(guild)
    for _, id in ipairs(ids) do
        if Rosters.IsMember(guild, id, guid) then return id, true end
    end
    return ids[1], false
end

-- Applying the entries ----------------------------------------------------------------------------

---Makes a roster entry's change (State): its creation, its settings and members, its ruleset, archived, deleted.
---What doesn't fit (a roster unknown or deleted, a value out of bounds) changes nothing. Nothing is kept from the entry
---itself: its tables are copied, so that the state can't change it.
---@param guild Prorata.Guild
---@param _ string the entry's ID
---@param entry Prorata.Entry
function Rosters.Apply(guild, _, entry)
    local id, change = entry.roster, entry.change
    if type(id) ~= "string" or guild.deletedRosters[id] then return end
    -- In the guild's chain, replayed before the rosters' (Ledger.Scope): the roster isn't made yet, and never will be.
    if change == "delete" then
        guild.rosters[id] = nil
        guild.deletedRosters[id] = { at = entry.time, by = entry.author }
        for sessionId, session in pairs(guild.sessions) do
            if session.roster == id then guild.sessions[sessionId] = nil end
        end
        return
    end
    if change == "create" then
        if guild.rosters[id] or type(entry.new) ~= "string" then return end
        local settings = {}
        for key, default in pairs(Rosters.DEFAULT_SETTINGS) do
            local value = type(entry.settings) == "table" and entry.settings[key]
            settings[key] = validSetting(key, value) and value or default
        end
        guild.rosters[id] = { name = entry.new, created = entry.time, createdBy = entry.author, settings = settings,
            members = {}, standby = {} }
        return
    end
    local roster = guild.rosters[id]
    if not roster then return end
    if change == "rename" then
        if type(entry.new) == "string" then roster.name = entry.new end
    elseif change == "setting" then
        if validSetting(entry.key, entry.new) then roster.settings[entry.key] = entry.new end
    elseif change == "ruleset" then
        if type(entry.new) == "string" then roster.ruleset = entry.new end
    elseif change == "add" or change == "remove" then
        if type(entry.players) ~= "table" then return end
        for _, guid in ipairs(entry.players) do
            if type(guid) == "string" then
                roster.members[guid] = { active = change == "add", at = entry.time, by = entry.author }
            end
        end
    elseif change == "standby" or change == "unstandby" then
        if type(entry.players) ~= "table" then return end
        for _, guid in ipairs(entry.players) do
            if type(guid) == "string" then
                roster.standby[guid] = change == "standby" and { at = entry.time, by = entry.author } or nil
            end
        end
    elseif change == "archive" then
        roster.archived = true
    elseif change == "unarchive" then
        roster.archived = nil
    end
end
