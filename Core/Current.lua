local _, ns = ...
---@cast ns Prorata.Namespace

---What the game says now: the guild played, the roster chosen, the group, the player. The model's functions take these
---as arguments; this file reads them from the game.
---@class Prorata.Current
local Current = {}
ns.Current = Current

local issecretvalue = issecretvalue or function() return false end

---@class Prorata.GroupMember: Prorata.Presence
---@field name string "First Surname"
---@field class string?
---@field unit string its unit token, for this group only
---@field tank boolean its group role is tank

---Seconds, from the realm's clock, so that every player's entries share one clock.
---@return number
function Current.Now()
    return GetServerTime()
end

---When the day began for the "once a day" rule: the last daily reset.
---@return number
function Current.DayStart()
    local now = Current.Now()
    if C_DateAndTime and C_DateAndTime.GetSecondsUntilDailyReset then
        return now + C_DateAndTime.GetSecondsUntilDailyReset() - 24 * 60 * 60
    end
    return now - now % (24 * 60 * 60)
end

---Whether this player may start and end sessions: the group's leader, or alone.
---@return boolean
function Current.IsLeader()
    return not IsInGroup() or UnitIsGroupLeader("player")
end

---The player's guild rank index, 0 for the guild master; nil outside a guild or before the game knows it.
---@return integer?
function Current.RankIndex()
    if not IsInGuild() then return nil end
    local _, _, rankIndex = GetGuildInfo("player")
    return rankIndex
end

---A guild rank's name, by its rank index, as the game gives it; "rank N" (counted from 1) when it doesn't.
---@param index integer
---@return string
function Current.RankName(index)
    local name = GuildControlGetRankName and GuildControlGetRankName(index + 1)
    if type(name) == "string" and name ~= "" then return name end
    return ns.L["rank %d"]:format(index + 1)
end

---Whether the player's guild rank, as the game gives it, has the permission. Outside a guild, everything is allowed; in
---a guild whose rank the game doesn't give yet, nothing.
---@param key Prorata.Permission
---@return boolean
function Current.CanInGame(key)
    if Current.GuildKey() == "none" then return true end
    local rank = Current.RankIndex()
    return rank ~= nil and ns.Permissions.Allows(Current.Guild(), key, rank)
end

---Whether the ledger, as it stands, lets the player write an entry needing the permission: their guild rank recorded in
---it has the permission (State.Allowed judges every entry so). Nothing is checked before the ledger has a root.
---@param key Prorata.Permission
---@return boolean
local function canInLedger(key)
    local guild = Current.Guild()
    if not guild.root then return true end
    local rank = ns.Registry.Rank(guild, Current.Player())
    return rank ~= nil and ns.Permissions.Allows(guild, key, rank)
end

---Whether the player may do what needs the permission: their guild rank allows it in the game and in the ledger, so
---that what they write counts. `draft`, what the action writes (kind, roster, session), when it may be a raid's: an
---entry of an open session needs the game's rank only, the ledger never checking a raid's entries (Permissions.Needed).
---@param key Prorata.Permission
---@param draft table? { kind: string, roster: string?, session: string? }
---@return boolean
function Current.Can(key, draft)
    if not Current.CanInGame(key) then return false end
    if draft and ns.Permissions.Needed(Current.Guild(), draft) == nil then return true end
    return canInLedger(key)
end

-- What a rank without the permission is told.
local DENIED = {
    permissions = ns.L["Your guild rank can't change the permissions."],
    config = ns.L["Your guild rank can't change the guild's GP prices."],
    rosters = ns.L["Your guild rank can't manage the rosters."],
    epgp = ns.L["Your guild rank can't handle EP and GP."],
}

---Why the player can't, for a permission they don't have (Current.Can): their rank in the game lacks it, or the ledger
---doesn't record their rank yet, or not their new one.
---@param key Prorata.Permission
---@return string
function Current.Denied(key)
    if not Current.CanInGame(key) then return DENIED[key] end
    if ns.Registry.Rank(Current.Guild(), Current.Player()) == nil then
        return ns.L["Your guild rank isn't recorded in the ledger yet. It's done automatically, with nothing for you to do, once an officer and another player with Prorata are online."]
    end
    return ns.L["Your new guild rank isn't recorded in the ledger yet. It's done automatically, with nothing for you to do, once an officer and another player with Prorata are online."]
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

-- The guilds whose characters have the player's name and class, this session.
local playerRecorded = {}

---The data of the guild played, created when missing. The player's own name is recorded in it, so that their entries
---show it even before they are in a group, a target or a roster.
---@return Prorata.Guild
function Current.Guild()
    local key = Current.GuildKey()
    local guild = ns.data.guilds[key]
    if not guild then
        guild = ns.Store.NewGuild()
        ns.data.guilds[key] = guild
    end
    if not playerRecorded[key] then
        local name = Current.UnitName("player")
        if name then
            local _, class = UnitClass("player")
            ns.Characters.Record(guild, Current.Player(), name, class)
            playerRecorded[key] = true
        end
    end
    return guild
end

---The roster chosen in the guild played, the same in every tab and for the commands: the one picked, while it exists;
---else their favorite, or the first they are a member of, kept as picked; else the first, until they are a member of
---one (after a first sync, for instance).
---@return string? id
function Current.Roster()
    local key, guild = Current.GuildKey(), Current.Guild()
    local id = ns.data.chosenRosters[key]
    if id and guild.rosters[id] then return id end
    local default, theirs = ns.Rosters.Default(guild, Current.Player(), Current.FavoriteRoster())
    if theirs then ns.data.chosenRosters[key] = default end
    return default
end

---@param id string?
function Current.SetRoster(id)
    ns.data.chosenRosters[Current.GuildKey()] = id
end

---The player's favorite roster, chosen at login (this character's), if it still exists.
---@return string? id
function Current.FavoriteRoster()
    local id = ns.data.favoriteRosters[Current.Player()]
    if id and Current.Guild().rosters[id] then return id end
end

---@param id string?
function Current.SetFavoriteRoster(id)
    ns.data.favoriteRosters[Current.Player()] = id
end

---At login, not after a reload: the rosters picked are forgotten, each guild's default comes back.
function Current.ForgetRosters()
    ns.data.chosenRosters = {}
end

---The players of the group, the player too; alone, only the player. Each is online or not, and in the player's zone
---or not: in a raid as the raid list says, in a party by the map they are on (unknown counts as the same zone).
---@return Prorata.GroupMember[]
function Current.GroupMembers()
    local members = {}
    local function add(unit, online, inZone)
        local guid, name = UnitGUID(unit), Current.UnitName(unit)
        if guid and name and not issecretvalue(guid) then
            local _, class = UnitClass(unit)
            local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
            members[#members + 1] = { guid = guid, name = name, class = class, online = online, inZone = inZone,
                unit = unit, tank = role == "TANK" and not issecretvalue(role) }
        end
    end
    if IsInRaid() then
        local zones, onlines, myZone = {}, {}, nil
        for i = 1, GetNumGroupMembers() do
            local _, _, _, _, _, _, zone, online = GetRaidRosterInfo(i)
            zones[i], onlines[i] = zone, online
            if UnitIsUnit("raid" .. i, "player") then myZone = zone end
        end
        for i = 1, GetNumGroupMembers() do
            add("raid" .. i, onlines[i] == true, not zones[i] or not myZone or zones[i] == myZone)
        end
    else
        add("player", true, true)
        local myMap = C_Map.GetBestMapForUnit("player")
        for i = 1, GetNumSubgroupMembers() do
            local unit = "party" .. i
            local map = C_Map.GetBestMapForUnit(unit)
            add(unit, UnitIsConnected(unit) == true, not map or not myMap or map == myMap)
        end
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
    -- A guild member never met.
    for _, member in ipairs(Current.GuildMembers()) do
        if matches(member.name) then
            ns.Characters.Record(guild, member.guid, member.name, member.class)
            return member.guid
        end
    end
end

---A guild member, as the guild's list gives them.
---@class Prorata.GuildMember
---@field guid string
---@field name string
---@field class string? the class file name
---@field rank string? the guild rank's name
---@field rankIndex integer? the guild rank's index, 0 for the guild master
---@field online boolean whether they are online (away and busy included)

---The guild's members, from the game's guild list; none outside a guild, or while the game hasn't loaded it.
---@return Prorata.GuildMember[]
function Current.GuildMembers()
    local list = {}
    local clubId = IsInGuild() and C_Club and C_Club.GetGuildClubId and C_Club.GetGuildClubId()
    if not clubId or not C_Club.GetClubMembers then return list end
    for _, memberId in ipairs(C_Club.GetClubMembers(clubId) or {}) do
        local info = C_Club.GetMemberInfo(clubId, memberId)
        if info and info.guid and info.name and not issecretvalue(info.guid) then
            local classInfo = info.classID and C_CreatureInfo and C_CreatureInfo.GetClassInfo(info.classID)
            -- The game's rank order counts from 1 for the guild master; a rank index, from 0.
            local presence, states = info.presence, Enum.ClubMemberPresence
            list[#list + 1] = { guid = info.guid, name = info.name, class = classInfo and classInfo.classFile,
                rank = info.guildRank, rankIndex = info.guildRankOrder and info.guildRankOrder - 1,
                online = presence == states.Online or presence == states.Away or presence == states.Busy }
        end
    end
    return list
end

---An item's level, quality and slot for its price, or nil while its data isn't loaded or for an item without a slot.
---@param link string?
---@return { ilvl: number, quality: number, slot: string }?
function Current.Item(link)
    if not link or issecretvalue(link) then return nil end
    local _, _, quality, _, _, _, _, _, equipLoc, _, _, classID, subclassID = C_Item.GetItemInfo(link)
    if not quality then return nil end
    local slot = ns.Prices.Slot(equipLoc, classID, subclassID)
    local ilvl = C_Item.GetDetailedItemLevelInfo(link)
    if not slot or not ilvl then return nil end
    return { ilvl = ilvl, quality = quality, slot = slot }
end

---The item's ID, from its link.
---@param link string?
---@return number?
function Current.ItemID(link)
    if not link or issecretvalue(link) then return nil end
    return (C_Item.GetItemInfoInstant(link))
end

---The ruleset the prices come from outside an award: your open session's roster's, else the chosen roster's, else the
---default one.
---@param guild Prorata.Guild
---@return Prorata.Ruleset ruleset
---@return string id
function Current.Ruleset(guild)
    local session = ns.Sessions.OpenBy(guild, Current.Player())
    return ns.Rulesets.OfRoster(guild, session and guild.sessions[session].roster or Current.Roster())
end

---A ruleset's name: the default one's in the player's language while it has none of its own.
---@param guild Prorata.Guild
---@param id string
---@return string
function Current.RulesetName(guild, id)
    local ruleset = ns.Rulesets.All(guild)[id]
    if not ruleset then return ns.L["a deleted ruleset"] end
    return ruleset.name or ns.L["Default"]
end

---An item's price: the one set by hand, else the formula's for this use; nil without either, or while its data isn't
---loaded.
---@param ruleset Prorata.Ruleset
---@param link string?
---@param use Prorata.Use?
---@return number? gp
---@return boolean? set the price set by hand
function Current.Price(ruleset, link, use)
    local set = ns.Prices.ItemPrice(ruleset, Current.ItemID(link) or 0)
    if set then return set, true end
    local item = Current.Item(link)
    if not item then return nil end
    return ns.Prices.Price(ns.Prices.Settings(ruleset), item.ilvl, item.quality, item.slot, use and { [use] = true }),
        false
end

-- The uses as the price's brackets name them.
local USE_NAMES = { hunter = ns.L["hunter"], tank = ns.L["tank"], offHand = ns.L["off-hand"] }

---The roster an award goes to, and its session: your open session's, else the chosen roster (not archived) and its
---latest open session.
---@param guild Prorata.Guild
---@return string? roster
---@return string? session
function Current.AwardRoster(guild)
    local session = ns.Sessions.OpenBy(guild, Current.Player())
    if session then return guild.sessions[session].roster, session end
    local roster = Current.Roster()
    if not roster or guild.rosters[roster].archived then return nil end
    local opens = ns.Sessions.Open(guild, roster)
    return roster, opens[#opens]
end

---The roster's open session: yours, else its latest.
---@param guild Prorata.Guild
---@param roster string?
---@return string?
function Current.SessionOf(guild, roster)
    if not roster then return nil end
    local mine = ns.Sessions.OpenBy(guild, Current.Player())
    if mine and guild.sessions[mine].roster == roster then return mine end
    local opens = ns.Sessions.Open(guild, roster)
    return opens[#opens]
end

---The formula's price as text, with the uses' prices in brackets: "94 GP (hunter or tank: 31, off-hand: 47)"; nil
---without one.
---@param ruleset Prorata.Ruleset
---@param link string?
---@return string?
function Current.FormulaPriceText(ruleset, link)
    local item = Current.Item(link)
    if not item then return nil end
    local settings = ns.Prices.Settings(ruleset)
    local price = ns.Prices.Price(settings, item.ilvl, item.quality, item.slot)
    if not price then return nil end
    local groups = ns.Prices.UsePrices(settings, item.ilvl, item.quality, item.slot)
    if not groups[1] then return ns.L["%s GP"]:format(price) end
    local parts = {}
    for _, group in ipairs(groups) do
        local names = {}
        for i, use in ipairs(group.uses) do names[i] = USE_NAMES[use] end
        local who = names[1]
        if #names == 2 then
            who = ns.L["%s or %s"]:format(names[1], names[2])
        elseif #names == 3 then
            who = ns.L["%s, %s or %s"]:format(names[1], names[2], names[3])
        end
        parts[#parts + 1] = ns.L["%s: %s"]:format(who, group.gp)
    end
    return ns.L["%s GP (%s)"]:format(price, table.concat(parts, ", "))
end

---How the player would use an item of this slot, when it changes its price: as a hunter by their class, as a tank by
---their group role. Off-hand is never guessed; greed is always at the normal price.
---@param guild Prorata.Guild
---@param ruleset Prorata.Ruleset the uses it turns on
---@param guid string
---@param slot string
---@param outcome Prorata.Outcome?
---@return Prorata.Use?
function Current.Use(guild, ruleset, guid, slot, outcome)
    if outcome == "greed" then return nil end
    local uses = {}
    for _, use in ipairs(ns.Prices.Uses(slot, ns.Prices.Settings(ruleset))) do uses[use] = true end
    local character = guild.characters[guid]
    if uses.hunter and character and character.class == "HUNTER" then return "hunter" end
    if uses.tank then
        for _, member in ipairs(Current.GroupMembers()) do
            if member.guid == guid and member.tank then return "tank" end
        end
    end
end

---The group's leader takes over the open session its earlier leader, still in the group, led: the lead passed to them.
---@param guild Prorata.Guild
---@param members Prorata.GroupMember[]
---@return boolean taken
local function takeOver(guild, members)
    local me = Current.Player()
    if not IsInGroup() or ns.Sessions.OpenBy(guild, me) then return false end
    local inGroup = {}
    for _, member in ipairs(members) do inGroup[member.guid] = true end
    for _, id in ipairs(ns.Sessions.Open(guild)) do
        local session = guild.sessions[id]
        if session.leader ~= me and inGroup[session.leader] and ns.Sessions.TakeOver(guild, id, Current.Now(), me) then
            ns.Print(ns.L["You lead the session on %s now."]:format(guild.rosters[session.roster].name))
            return true
        end
    end
    return false
end

---Writes the group's changes in the open session this player leads: a player who joins gets an entry, a player now
---online and in the zone gets the session EP. Only the group's leader writes; the lead passed to them, they take the
---session over. On a group change, and every few seconds.
function Current.CheckSessions()
    if not ns.data then return end
    -- Without the permission, the session gives no more EP; the leader can still end it.
    if not Current.IsLeader() or not Current.Can("epgp", { kind = "session" }) then return end
    local guild, me = Current.Guild(), Current.Player()
    local members = Current.GroupMembers()
    local changed = takeOver(guild, members)
    local id = ns.Sessions.OpenBy(guild, me)
    if id then
        Current.Record(guild, members)
        local roster = guild.rosters[guild.sessions[id].roster]
        local rewarded, written = ns.Sessions.Update(guild, id, members, Current.Now(), me, Current.DayStart())
        for _, guid in ipairs(rewarded) do
            ns.Print(ns.L["%s gets the session EP on %s."]:format(ns.Characters.Name(guild, guid), roster.name))
        end
        changed = changed or written
    end
    if changed then ns.Changed() end
end
