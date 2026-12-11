local _, ns = ...
---@cast ns Prorata.Namespace

---What the game says now: the guild played, the roster chosen, the group, the player. The model's functions take these
---as arguments; this file reads them from the game.
---@class Prorata.Current
local Current = {}
ns.Current = Current

local issecretvalue = issecretvalue or function() return false end

---@class Prorata.GroupMember
---@field guid string
---@field name string "First Surname"
---@field class string?

---Seconds, from the realm's clock, so that every player's entries share one clock.
---@return number
function Current.Now()
    return GetServerTime()
end

---@return string
function Current.Player()
    return UnitGUID("player")
end

---A player's whole name, "First Surname". On Forever, UnitFullName returns the surname where retail returns the realm.
---@param unit string
---@return string?
function Current.UnitName(unit)
    local name, surname = UnitFullName(unit)
    if not name or issecretvalue(name) then return nil end
    return (surname and surname ~= "") and (name .. " " .. surname) or name
end

---The key of the guild played in ProrataDB.global.guilds; "none" outside a guild.
---@return string
function Current.GuildKey()
    local clubId = IsInGuild() and C_Club and C_Club.GetGuildClubId and C_Club.GetGuildClubId()
    return clubId and ("club:" .. clubId) or "none"
end

---The data of the guild played, created when missing.
---@return Prorata.Guild
function Current.Guild()
    local key = Current.GuildKey()
    local guild = ns.data.guilds[key]
    if not guild then
        guild = ns.Store.NewGuild()
        ns.data.guilds[key] = guild
    end
    return guild
end

---The roster chosen in the guild played, if it still exists.
---@return string? id
function Current.Roster()
    local id = ns.data.chosenRosters[Current.GuildKey()]
    if id and Current.Guild().rosters[id] then return id end
end

---@param id string?
function Current.SetRoster(id)
    ns.data.chosenRosters[Current.GuildKey()] = id
end

---The players of the group, the player too; alone, only the player.
---@return Prorata.GroupMember[]
function Current.GroupMembers()
    local members = {}
    local function add(unit)
        local guid, name = UnitGUID(unit), Current.UnitName(unit)
        if guid and name and not issecretvalue(guid) then
            local _, class = UnitClass(unit)
            members[#members + 1] = { guid = guid, name = name, class = class }
        end
    end
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do add("raid" .. i) end
    else
        add("player")
        for i = 1, GetNumSubgroupMembers() do add("party" .. i) end
    end
    return members
end

---Records the members' names and classes in the guild's characters.
---@param guild Prorata.Guild
---@param members Prorata.GroupMember[]
---@return string[] guids
function Current.Record(guild, members)
    local guids = {}
    for _, member in ipairs(members) do
        ns.Characters.Record(guild, member.guid, member.name, member.class)
        guids[#guids + 1] = member.guid
    end
    return guids
end

---A player by name, whole or first name, any case: in the group first, then among the guild's known characters.
---Without a name, the target.
---@param guild Prorata.Guild
---@param text string?
---@return string? guid
function Current.FindPlayer(guild, text)
    if not text or text == "" then
        if not UnitIsPlayer("target") then return nil end
        local guid, name = UnitGUID("target"), Current.UnitName("target")
        if not guid or not name or issecretvalue(guid) then return nil end
        local _, class = UnitClass("target")
        ns.Characters.Record(guild, guid, name, class)
        return guid
    end
    local lower = text:lower()
    local function matches(name)
        name = name:lower()
        return name == lower or name:match("^(%S+)") == lower
    end
    for _, member in ipairs(Current.GroupMembers()) do
        if matches(member.name) then
            ns.Characters.Record(guild, member.guid, member.name, member.class)
            return member.guid
        end
    end
    for guid, character in pairs(guild.characters) do
        if matches(character.name) then return guid end
    end
end

---The group changed: a player who joined the raid gets the EP of the open sessions this player started.
function Current.OnGroupChanged()
    if not ns.data then return end
    local guild, me = Current.Guild(), Current.Player()
    local open = ns.Sessions.Open(guild)
    if #open == 0 then return end
    local members = Current.GroupMembers()
    Current.Record(guild, members)
    for _, id in ipairs(open) do
        local session = guild.sessions[id]
        if session.startedBy == me then
            for _, member in ipairs(members) do
                if ns.Sessions.Join(guild, id, member.guid, Current.Now(), me) then
                    ns.Print(ns.L["%s joined the session on %s."]:format(member.name, guild.rosters[session.roster].name))
                end
            end
        end
    end
end
