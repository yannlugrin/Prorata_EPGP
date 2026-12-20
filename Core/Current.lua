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

---Whether the player's guild rank has the permission. Outside a guild, everything is allowed; in a guild whose rank
---the game doesn't give yet, nothing.
---@param key Prorata.Permission
---@return boolean
function Current.Can(key)
    if Current.GuildKey() == "none" then return true end
    local rank = Current.RankIndex()
    return rank ~= nil and ns.Permissions.Allows(Current.Guild(), key, rank)
end

-- What a rank without the permission is told.
local DENIED = {
    permissions = ns.L["Your guild rank can't change the permissions."],
    config = ns.L["Your guild rank can't change the guild's GP prices."],
    rosters = ns.L["Your guild rank can't manage the rosters."],
    epgp = ns.L["Your guild rank can't handle EP and GP."],
}

---Why the player can't, for a permission their guild rank doesn't have.
---@param key Prorata.Permission
---@return string
function Current.Denied(key)
    return DENIED[key]
end

---The group's master looter, by GUID; nil outside master loot or a group.
---@return string?
function Current.MasterLooter()
    if not IsInGroup() or not (C_PartyInfo and C_PartyInfo.GetLootMethod) or not Enum.LootMethod then return nil end
    local method, partyID, raidID = C_PartyInfo.GetLootMethod()
    if method ~= Enum.LootMethod.Masterlooter then return nil end
    local unit
    if IsInRaid() then
        unit = raidID and ("raid" .. raidID)
    elseif partyID == 0 then
        unit = "player"
    elseif partyID then
        unit = "party" .. partyID
    end
    local guid = unit and UnitGUID(unit)
    if guid and not issecretvalue(guid) then return guid end
end

---Whether the group's loot method is master loot; true when the game doesn't tell it.
---@return boolean
function Current.IsMasterLoot()
    if not (C_PartyInfo and C_PartyInfo.GetLootMethod and Enum.LootMethod and Enum.LootMethod.Masterlooter) then
        return true
    end
    return IsInGroup() and C_PartyInfo.GetLootMethod() == Enum.LootMethod.Masterlooter
end

---What keeps the player from starting a session now, the first one to fix: no group, not its leader, not master loot,
---too few group members to witness it; nil when nothing does.
---@return string?
function Current.StartProblem()
    local L = ns.L
    if not IsInGroup() then return L["Form a group to start a session."] end
    if not Current.IsLeader() then return L["Only the group's leader starts a session."] end
    if not Current.IsMasterLoot() then return L["Set the loot method to Master Looter to start a session."] end
    if not ns.Witnessing.Available() then
        return L["Two other group members with Prorata, on other accounts, must be here to witness the start."]
    end
end

---The open session of the roster that the player leads or is master looter of: there, they award loot and undo their
---own entries whatever their guild rank.
---@param guild Prorata.Guild
---@param roster string?
---@return string? id
function Current.SessionRole(guild, roster)
    if not roster then return nil end
    return ns.Sessions.RoleOf(guild, Current.Player(), roster)
end

---Whether the player may award loot on the roster: their guild rank handles EP and GP, or they lead or are master
---looter of an open session of it.
---@param guild Prorata.Guild
---@param roster string?
---@return boolean
function Current.CanAward(guild, roster)
    return Current.Can("epgp") or Current.SessionRole(guild, roster) ~= nil
end

---Whether the player may undo an entry: their guild rank handles EP and GP, or it is theirs, in an open session they
---lead or are master looter of, or an award of theirs while they are the group's master looter; a whole session (its
---start), only that rank.
---@param guild Prorata.Guild
---@param entry Prorata.Entry?
---@return boolean
function Current.CanUndo(guild, entry)
    if Current.Can("epgp") then return true end
    -- A whole session: only a guild rank that handles EP and GP.
    if entry and ns.Ledger.IsSessionStart(entry) then return false end
    if not entry or entry.author ~= Current.Player() then return false end
    -- The group's master looter awards loot with or without a session: their own awards.
    if entry.reason == "loot" and Current.MasterLooter() == Current.Player() then return true end
    if type(entry.session) ~= "string" then return false end
    local session, me = guild.sessions[entry.session], Current.Player()
    return session ~= nil and not session.ended and (session.leader == me or session.looter == me)
end

---Whether a character is this account's: the player, or a character whose key registered in the ledger is this
---account's (an account's characters share one key).
---@param guild Prorata.Guild
---@param guid string
---@return boolean
function Current.IsMine(guild, guid)
    if guid == Current.Player() then return true end
    local public = ns.Keys.Public()
    return public ~= nil and ns.Registry.SharesKey(guild, guid, public)
end

---The standby parts waiting for this account to confirm, in the open sessions: the player's, or another of its
---characters'; not those of a day already rewarded (Sessions.CanConfirm).
---@param guild Prorata.Guild
---@return { session: string, guid: string, player: Prorata.SessionPlayer }[]
function Current.MyStandby(guild)
    local list = {}
    for _, part in ipairs(ns.Sessions.StandbyParts(guild)) do
        if Current.IsMine(guild, part.guid)
            and ns.Sessions.CanConfirm(guild, part.session, part.guid, Current.DayStart()) then
            list[#list + 1] = part
        end
    end
    return list
end

---Confirms this account's standby parts in the open sessions, the oldest first: with once a day, one per roster.
---@return { session: string, guid: string }[] confirmed
function Current.ConfirmStandby()
    local guild, confirmed = Current.Guild(), {}
    for _, part in ipairs(Current.MyStandby(guild)) do
        if ns.Sessions.Confirm(guild, part.session, part.guid, Current.Now(), Current.Player(), Current.DayStart()) then
            confirmed[#confirmed + 1] = part
        end
    end
    return confirmed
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
function Current.RealGuild()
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

---The guild played as this player sees it: in sandbox mode, the sandbox's view (Sandbox.View), real data and sandbox
---entries together, where what they write goes into the sandbox; else the real one (Current.RealGuild).
---@return Prorata.Guild
function Current.Guild()
    local guild = Current.RealGuild()
    local id = ns.Sandbox.Mode()
    if id then return ns.Sandbox.View(guild, id) end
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
---@field level number? their character's level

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
                rank = info.guildRank, rankIndex = info.guildRankOrder and info.guildRankOrder - 1, level = info.level,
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

---Whether an award of the item is at a temporary price: its price set by hand is temporary, or it has none, the formula
---unable to price it (no item level, a token). Not while its data isn't loaded.
---@param ruleset Prorata.Ruleset
---@param link string?
---@return boolean
function Current.IsTemporary(ruleset, link)
    local _, set = ns.Prices.ItemPrice(ruleset, Current.ItemID(link) or 0)
    if set then return set.temporary == true end
    if not link or issecretvalue(link) or not C_Item.GetItemInfo(link) then return false end
    return Current.Item(link) == nil
end

---Sets an item's price in a ruleset, as Rulesets.SetItemPrice does, then brings its awards at a temporary price to it
---when you handle EP and GP: amended, and confirmed once the price is no longer temporary.
---@param guild Prorata.Guild
---@param rulesetId string
---@param itemID number
---@param gp number?
---@param temporary boolean?
---@return boolean ok
---@return integer fixed the awards amended
function Current.SetItemPrice(guild, rulesetId, itemID, gp, temporary)
    if not ns.Rulesets.SetItemPrice(guild, rulesetId, itemID, gp, Current.Now(), Current.Player(), temporary) then
        return false, 0
    end
    if gp == nil or not Current.Can("epgp") then return true, 0 end
    return true, ns.Rulesets.FixAwards(guild, rulesetId, itemID, Current.Now(), Current.Player())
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

---The roster's open session: the one you lead or are master looter of, else its latest.
---@param guild Prorata.Guild
---@param roster string?
---@return string?
function Current.SessionOf(guild, roster)
    if not roster then return nil end
    local mine = ns.Sessions.RoleOf(guild, Current.Player(), roster)
    if mine then return mine end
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

-- Seconds before asking again to witness a take-over or a master looter change that found too few witnesses.
local RETRY = 60
---@type table<string, number> by session and change: when its witnesses were last asked for (GetTime)
local triedAt = {}

---Whether a change of that session wasn't asked for lately; then marks it asked.
---@param id string
---@param change string
---@return boolean
local function mayTry(id, change)
    local key, now = id .. " " .. change, GetTime()
    if now - (triedAt[key] or -RETRY) < RETRY then return false end
    triedAt[key] = now
    return true
end

---Whether a session belongs to the data being checked: a sandbox's in its view, a real one in the real data. A view
---shows the real sessions too, which only the real data's checks write in.
---@param guild Prorata.Guild
---@param id string
---@return boolean
local function ours(guild, id)
    return guild.sessions[id].sandbox == guild.sandbox
end

---The open session of the data checked that the player leads.
---@param guild Prorata.Guild
---@param guid string
---@return string?
local function openBy(guild, guid)
    for _, id in ipairs(ns.Sessions.Open(guild)) do
        if guild.sessions[id].leader == guid and ours(guild, id) then return id end
    end
end

---The open session this group plays and the player doesn't lead: its leader is in the group, or has left it and at
---least half of the group, the player and another included, are its players.
---@param guild Prorata.Guild
---@param members Prorata.GroupMember[]
---@return string? id
---@return string? leader its leader when in the group
local function groupSession(guild, members)
    local me, inGroup = Current.Player(), {}
    for _, member in ipairs(members) do inGroup[member.guid] = true end
    for _, id in ipairs(ns.Sessions.Open(guild)) do
        local session = guild.sessions[id]
        if session.leader ~= me and ours(guild, id) then
            if inGroup[session.leader] then return id, session.leader end
            local players, n = ns.Sessions.Players(guild, id), 0
            for guid in pairs(inGroup) do
                if players[guid] then n = n + 1 end
            end
            if players[me] and n >= 2 and n * 2 >= #members then return id, nil end
        end
    end
end

---The group's leader takes over the open session the group plays, with two witnesses: its earlier leader when still in
---the group, and another member; else two others.
---@param guild Prorata.Guild
---@param members Prorata.GroupMember[]
local function takeOver(guild, members)
    local me = Current.Player()
    if not IsInGroup() or openBy(guild, me) or ns.Witnessing.Busy() then return end
    local id, leader = groupSession(guild, members)
    if not id or not mayTry(id, "lead") then return end
    local session = guild.sessions[id]
    local claim = { session = id, roster = session.roster, change = "lead", leader = me, time = Current.Now(),
        sandbox = guild.sandbox }
    ns.Witnessing.Ask(claim, leader, function(witnesses)
        if not witnesses then return end
        if ns.Sessions.TakeOver(guild, id, claim.time, me, witnesses) then
            ns.Print(ns.L["You lead the session on %s now."]:format(guild.rosters[session.roster].name))
            ns.Changed()
        end
    end)
end

---The group's new master looter becomes the master looter of the session the group plays, with two witnesses: its
---leader, and another member; else two others.
---@param guild Prorata.Guild
---@param members Prorata.GroupMember[]
local function takeLoot(guild, members)
    local me = Current.Player()
    if Current.MasterLooter() ~= me or ns.Witnessing.Busy() then return end
    local id = openBy(guild, me) or groupSession(guild, members)
    if not id then return end
    local session = guild.sessions[id]
    if session.looter == me or not mayTry(id, "looter") then return end
    local claim = { session = id, roster = session.roster, change = "looter", looter = me, time = Current.Now(),
        sandbox = guild.sandbox }
    ns.Witnessing.Ask(claim, session.leader ~= me and session.leader or nil, function(witnesses)
        if not witnesses then return end
        if ns.Sessions.SetLooter(guild, id, claim.time, me, witnesses) then
            ns.Print(ns.L["You are the master looter of the session on %s now."]:format(guild.rosters[session.roster].name))
            ns.Changed()
        end
    end)
end

---Starts a session on the roster with the group, once two group members witness it (Witnessing): `done` gets the
---session's ID and the players skipped (Sessions.Start), or nil and the error ("witnesses" when too few signed). False
---when it can't ask: another claim is being witnessed.
---@param roster string
---@param onceADay boolean
---@param choices table<string, boolean>?
---@param amounts Prorata.SessionAmounts?
---@param done fun(id: string?, skipped: table|string, members: Prorata.GroupMember[]?)
---@return boolean asked
function Current.StartSession(roster, onceADay, choices, amounts, done)
    local me, now = Current.Player(), Current.Now()
    local claim = { session = ns.Ids.New(me, now), roster = roster, change = "start", leader = me,
        looter = Current.MasterLooter(), time = now, sandbox = ns.Sandbox.Mode() }
    return ns.Witnessing.Ask(claim, nil, function(witnesses)
        if not witnesses then
            done(nil, "witnesses")
            return
        end
        local guild, members = Current.Guild(), Current.GroupMembers()
        Current.Record(guild, members)
        local id, skipped = ns.Sessions.Start(guild, roster, members, claim.time, me, Current.DayStart(), onceADay,
            choices, amounts, { session = claim.session, looter = claim.looter, witnesses = witnesses })
        done(id, skipped, members)
    end)
end

-- Seconds the session's leader stays out of any group before their session ends: not to close it soon, only so that
-- raids nobody ended don't stay open. Counted from when they were first seen out of a group, across logins.
local ALONE_GRACE = 30 * 60

---Out of any group, there's no session: the session this player leads ends once they have been out of any group for
---ALONE_GRACE seconds (since `alone[player]`, saved: a logout doesn't restart it), sync quiet, and nobody took it over
---meanwhile (the group they left goes on with another leader). Nothing is written in it while they are out of any group.
---@param guild Prorata.Guild
local function endAlone(guild)
    local me = Current.Player()
    local id = openBy(guild, me)
    guild.alone = guild.alone or {}
    local since = guild.alone[me]
    -- Counted for the session this player leads now only.
    if not id then
        guild.alone[me] = nil
        return
    end
    local now = Current.Now()
    if not since or since.session ~= id then
        since = { session = id, at = now }
        guild.alone[me] = since
    end
    if now - since.at < ALONE_GRACE or not ns.Live.Greeted() or ns.Live.Syncing() then return end
    guild.alone[me] = nil
    if ns.Sessions.End(guild, id, now, me) then ns.Changed() end
end

-- At the last check, while this player's group had two members: the open session it played and that session's leader,
-- for the real data and for a sandbox's view. The game dissolves a group left with one member: when this group goes,
-- the group is gone, and so is its session.
---@type table<Prorata.Guild, { session: string, leader: string }>
local lastPairs = setmetatable({}, { __mode = "k" })

---The open session a group of two plays: the one this player leads, else the group's (groupSession).
---@param guild Prorata.Guild
---@param members Prorata.Presence[]
---@return { session: string, leader: string }?
local function pairOf(guild, members)
    local me = Current.Player()
    local id = openBy(guild, me)
    if id then return { session = id, leader = me } end
    id = groupSession(guild, members)
    if id then return { session = id, leader = guild.sessions[id].leader } end
end

---This player's group of two is gone: its session is over. Its leader ends it: this player, at once; another, told by
---whisper (Live "D") if online, their client ending it if they still lead it and are out of any group (OnGroupGone).
---Otherwise its leader's 30 minutes out of a group end it (endAlone), or an officer.
---@param guild Prorata.Guild
---@param pair { session: string, leader: string }
local function groupGone(guild, pair)
    -- Ended, undone or taken over since.
    if openBy(guild, pair.leader) ~= pair.session then return end
    local me = Current.Player()
    if pair.leader == me then
        if guild.alone then guild.alone[me] = nil end
        if ns.Sessions.End(guild, pair.session, Current.Now(), me) then ns.Changed() end
        return
    end
    for _, member in ipairs(Current.GuildMembers()) do
        if member.guid == pair.leader then
            if member.online then ns.Live.Whisper("D", member.name, Current.GuildKey(), pair.session) end
            return
        end
    end
end

---A player says their group of two, playing this player's session, is gone (Live "D", whispered: the game guarantees
---the sender). The session ends if this player still leads it and is out of any group, and the sender played in it, not
---as a standby player: the group playing it is gone, and nobody took it over.
---@param sender string the sender's GUID
---@param guildKey any
---@param id any the session's ID
function Current.OnGroupGone(sender, guildKey, id)
    if not ns.data or type(guildKey) ~= "string" or guildKey ~= Current.GuildKey() or type(id) ~= "string" then return end
    if IsInGroup() then return end
    local guild, me = Current.RealGuild(), Current.Player()
    -- A sandbox's session: in that sandbox's view.
    if not guild.sessions[id] then
        local sandbox = ns.Sandbox.Mode()
        if not sandbox then return end
        guild = ns.Sandbox.View(guild, sandbox)
    end
    if openBy(guild, me) ~= id then return end
    local player = ns.Sessions.Players(guild, id)[sender]
    if not player or player.standby then return end
    if guild.alone then guild.alone[me] = nil end
    if ns.Sessions.End(guild, id, Current.Now(), me) then ns.Changed() end
end

---Whether this player plays a real raid: in a group, leading or master looter of a real open session, or in the group
---of one. Sandbox mode goes off then, so that nothing of the raid goes into the sandbox.
---@param guild Prorata.Guild the real data
---@return boolean
local function inRealRaid(guild)
    if not IsInGroup() then return false end
    local me = Current.Player()
    if openBy(guild, me) or groupSession(guild, Current.GroupMembers()) then return true end
    for _, id in ipairs(ns.Sessions.Open(guild)) do
        if guild.sessions[id].looter == me then return true end
    end
    return false
end

---The group's changes in the sessions of the data checked: the real data, or a sandbox's view.
---@param guild Prorata.Guild
local function check(guild)
    local me = Current.Player()
    if not IsInGroup() then
        local pair = lastPairs[guild]
        lastPairs[guild] = nil
        if pair then groupGone(guild, pair) end
        endAlone(guild)
        return
    end
    if guild.alone then guild.alone[me] = nil end
    local members = Current.GroupMembers()
    lastPairs[guild] = #members == 2 and pairOf(guild, members) or nil
    takeLoot(guild, members)
    if not Current.IsLeader() then return end
    takeOver(guild, members)
    local id = openBy(guild, me)
    if not id then return end
    Current.Record(guild, members)
    local roster = guild.rosters[guild.sessions[id].roster]
    local rewarded, written = ns.Sessions.Update(guild, id, members, Current.Now(), me, Current.DayStart())
    for _, guid in ipairs(rewarded) do
        ns.Print(ns.L["%s gets the session EP on %s."]:format(ns.Characters.Name(guild, guid), roster.name))
    end
    if written then ns.Changed() end
end

---Writes the group's changes in the open session this player leads: a player who joins gets an entry, a player now
---online and in the zone gets the session EP. Only the group's leader writes, whatever their guild rank; the lead passed
---to them, they take the session over, witnessed. The group's master looter becomes the session's, witnessed. Out of
---any group, their session ends (endAlone), at once when their group of two is gone (groupGone). On a group change, and
---every few seconds. The real data always; in sandbox mode, the sandbox's sessions too, unless this player plays a
---real raid, which turns sandbox mode off.
function Current.CheckSessions()
    if not ns.data or Current.GuildKey() == "none" then return end
    local real = Current.RealGuild()
    if ns.Sandbox.Mode() and inRealRaid(real) then
        ns.Sandbox.Leave(ns.L["Sandbox mode is off: you are in a raid."])
    end
    check(real)
    local sandbox = ns.Sandbox.Mode()
    if sandbox then check(ns.Sandbox.View(real, sandbox)) end
end
