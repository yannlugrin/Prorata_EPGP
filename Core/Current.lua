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

---Whether the player is in a battleground or an arena. Its group, made by the game for the match, is not Prorata's:
---there, the player counts as alone, and their raids wait for their return.
---@return boolean
function Current.InBattleground()
    local _, kind = IsInInstance()
    return kind == "pvp" or kind == "arena"
end

---Whether the player is in a group; not in a battleground's.
---@return boolean
function Current.InGroup()
    return IsInGroup() and not Current.InBattleground()
end

---Whether the player is in a raid group; not in a battleground's.
---@return boolean
function Current.InRaid()
    return IsInRaid() and not Current.InBattleground()
end

---Whether this player may start and end sessions: the group's leader, or alone.
---@return boolean
function Current.IsLeader()
    return not Current.InGroup() or UnitIsGroupLeader("player")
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
    if not Current.InGroup() or not (C_PartyInfo and C_PartyInfo.GetLootMethod) or not Enum.LootMethod then return nil end
    local method, partyID, raidID = C_PartyInfo.GetLootMethod()
    if method ~= Enum.LootMethod.Masterlooter then return nil end
    local unit
    if Current.InRaid() then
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
    return Current.InGroup() and C_PartyInfo.GetLootMethod() == Enum.LootMethod.Masterlooter
end

---What keeps the player from starting a session now, the first one to fix: no group, not its leader, not master loot,
---too few group members to witness it; nil when nothing does.
---@return string?
function Current.StartProblem()
    local L = ns.L
    if not Current.InGroup() then return L["Form a group to start a session."] end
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

---The players of the group, the player too; alone or in a battleground, only the player. Each is online or not, and
---in the player's zone or not: in a raid as the raid list says, in a party by the map they are on (unknown counts as
---the same zone).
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
    if Current.InRaid() then
        local zones, onlines, myZone = {}, {}, nil
        for i = 1, GetNumGroupMembers() do
            local _, _, _, _, _, _, zone, online = GetRaidRosterInfo(i)
            zones[i], onlines[i] = zone, online
            if UnitIsUnit("raid" .. i, "player") then myZone = zone end
        end
        for i = 1, GetNumGroupMembers() do
            add("raid" .. i, onlines[i] == true, not zones[i] or not myZone or zones[i] == myZone)
        end
    elseif Current.InGroup() then
        add("player", true, true)
        local myMap = C_Map.GetBestMapForUnit("player")
        for i = 1, GetNumSubgroupMembers() do
            local unit = "party" .. i
            local map = C_Map.GetBestMapForUnit(unit)
            add(unit, UnitIsConnected(unit) == true, not map or not myMap or map == myMap)
        end
    else
        add("player", true, true)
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
    -- Secret while chat is locked down (battlegrounds, encounters): read as a list not loaded yet.
    local ids = C_Club.GetClubMembers(clubId)
    if not ids or issecretvalue(ids) then return list end
    for _, memberId in ipairs(ids) do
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

---The roster an award goes to, and its session: the raid your group plays (Current.GroupRaid), else the chosen roster
---(not archived), outside any session.
---@param guild Prorata.Guild
---@return string? roster
---@return string? session
function Current.AwardRoster(guild)
    local session = Current.GroupRaid(guild)
    if session then return guild.sessions[session].roster, session end
    local roster = Current.Roster()
    if not roster or guild.rosters[roster].archived then return nil end
    return roster, nil
end

---The roster's open session an award goes to: the one you lead or are master looter of (not one you left, or came back
---to too late), else the raid your group plays on it; none outside them, not another group's raid.
---@param guild Prorata.Guild
---@param roster string?
---@return string?
function Current.SessionOf(guild, roster)
    if not roster then return nil end
    local mine = ns.Sessions.RoleOf(guild, Current.Player(), roster)
    if mine and not Current.Refuses(guild, mine) then return mine end
    local raid = Current.GroupRaid(guild)
    if raid and guild.sessions[raid].roster == roster then return raid end
end

-- Who gets the items given to the bank and those to disenchant, chosen outside a session (the loot window, the Raid
-- tab before the start), until logout: the session you lead or are master looter of takes them once open. And what
-- happens to an item when it drops, for this raid only, by item ID. Kept apart by the sandbox they were chosen in ("" out
-- of sandbox mode): a sandbox's go with it, and never into a real raid.
---@type table<string, { recipients: table<Prorata.RecipientRole, string>, marks: table<number, { mark: Prorata.RaidMark, link: string? }> }>
local pendings = {}

---Those chosen ahead in the sandbox played, or out of sandbox mode; those of any other sandbox are dropped.
---@return { recipients: table<Prorata.RecipientRole, string>, marks: table<number, { mark: Prorata.RaidMark, link: string? }> }
local function pending()
    local mode = ns.Sandbox.Mode() or ""
    for key in pairs(pendings) do
        if key ~= "" and key ~= mode then pendings[key] = nil end
    end
    pendings[mode] = pendings[mode] or { recipients = {}, marks = {} }
    return pendings[mode]
end

---Who gets the items given to the bank, or those to disenchant: the session's, else those chosen ahead.
---@param guild Prorata.Guild
---@param session string?
---@param role Prorata.RecipientRole
---@return string? guid
function Current.Recipient(guild, session, role)
    if session then return ns.Sessions.Recipient(guild, session, role) end
    return pending().recipients[role]
end

---Sets who gets them, or nobody: in the session, for everyone; outside one, ahead, until a session of yours opens.
---@param guild Prorata.Guild
---@param session string?
---@param role Prorata.RecipientRole
---@param guid string?
function Current.SetRecipient(guild, session, role, guid)
    if session then
        ns.Sessions.SetRecipient(guild, session, role, guid, Current.Now(), Current.Player())
    else
        pending().recipients[role] = guid
    end
end

---Whether the player may set the session's bank and disenchanter: open, and they lead it, are its master looter, or
---their guild rank handles EP and GP.
---@param guild Prorata.Guild
---@param session string
---@return boolean
function Current.CanSetRecipients(guild, session)
    local s = guild.sessions[session]
    if not s or s.ended or ns.Ledger.RevertedSet(guild, s.roster)[s.start] then return false end
    local me = Current.Player()
    return Current.Can("epgp") or s.leader == me or s.looter == me
end

---Whether the ruleset's disenchant rule gives the item to disenchant as it drops; not while its data isn't loaded.
---@param ruleset Prorata.Ruleset
---@param link string?
---@return boolean
function Current.RuleDisenchants(ruleset, link)
    if not link or issecretvalue(link) then return false end
    local _, _, quality, _, _, _, _, _, equipLoc, _, _, classID, subclassID = C_Item.GetItemInfo(link)
    if not quality then return false end
    return ns.Prices.Disenchants(ns.Prices.Settings(ruleset), quality, ns.Prices.Slot(equipLoc, classID, subclassID))
end

---What happens to an item when it drops without this raid's choice: the ruleset's, saved for the item, else its
---disenchant rule's, else rolled as usual.
---@param ruleset Prorata.Ruleset
---@param itemID number
---@param link string?
---@return Prorata.ItemMark mark
---@return "saved"|"rule"? source
local function standingMark(ruleset, itemID, link)
    local saved = ns.Rulesets.ItemMark(ruleset, itemID)
    if saved then return saved, "saved" end
    if Current.RuleDisenchants(ruleset, link) then return "disenchant", "rule" end
    return "roll", nil
end

---This raid's choice for an item: the session's, or chosen ahead without one; nil for none.
---@param guild Prorata.Guild
---@param session string?
---@param itemID number
---@return Prorata.RaidMark?
local function raidMark(guild, session, itemID)
    if session then return ns.Sessions.Mark(guild, session, itemID) end
    local set = pending().marks[itemID]
    return set and set.mark
end

---What happens to an item when it drops: this raid's choice (the session's, or chosen ahead without one), else the
---one saved in the ruleset, else the ruleset's disenchant rule; nil: rolled as usual. This raid's choice when the same
---as the ruleset's is the ruleset's: once saved for every raid, it is the saved one that decides.
---@param guild Prorata.Guild
---@param session string?
---@param ruleset Prorata.Ruleset
---@param itemID number
---@param link string?
---@return "bank"|"disenchant"|"ignore"|nil mark
---@return "raid"|"saved"|"rule"|nil source what decides: this raid's choice, the ruleset's for the item, or its rule
function Current.ItemMark(guild, session, ruleset, itemID, link)
    local mark, source = raidMark(guild, session, itemID), "raid"
    local standing, standingSource = standingMark(ruleset, itemID, link)
    if not mark or mark == standing then mark, source = standing, standingSource end
    if mark == "roll" then return nil, source end
    return mark --[[@as "bank"|"disenchant"|"ignore"]], source
end

---This raid's choice for an item set to `mark` (nil: rolled as usual): nil when the ruleset's is the same; and whether
---that changes this raid's choice.
---@param guild Prorata.Guild
---@param session string?
---@param ruleset Prorata.Ruleset
---@param itemID number
---@param link string?
---@param mark Prorata.ItemMark?
---@return Prorata.RaidMark? raid
---@return boolean changes
function Current.RaidMarkChange(guild, session, ruleset, itemID, link, mark)
    local raid = mark or "roll"
    if raid == standingMark(ruleset, itemID, link) then raid = nil end
    return raid, raid ~= raidMark(guild, session, itemID)
end

---Sets what happens to an item when it drops, nil to roll it as usual: for this raid only, in the session (ahead
---without one), or saved for good in the ruleset; this raid's choice is left as it is then, the same as the saved one,
---which decides (Current.ItemMark): nothing more to write. Saved, the item's choice is taken off when it is what happens
---without one: the disenchant rule's, else rolled as usual.
---@param guild Prorata.Guild
---@param session string?
---@param rulesetId string
---@param itemID number
---@param link string?
---@param mark Prorata.ItemMark?
---@param raidOnly boolean
function Current.SetItemMark(guild, session, rulesetId, itemID, link, mark, raidOnly)
    local ruleset = ns.Rulesets.All(guild)[rulesetId]
    if not ruleset then return end
    if not raidOnly then
        local without = Current.RuleDisenchants(ruleset, link) and "disenchant" or "roll"
        local saved = mark or "roll"
        if saved == without then saved = nil end
        ns.Rulesets.SetItemMark(guild, rulesetId, itemID, saved, Current.Now(), Current.Player())
        return
    end
    -- The ruleset's already: no choice of the raid's needed.
    local raid, changes = Current.RaidMarkChange(guild, session, ruleset, itemID, link, mark)
    if not changes then return end
    if session then
        ns.Sessions.SetMark(guild, session, itemID, link, raid, Current.Now(), Current.Player())
    else
        pending().marks[itemID] = raid and { mark = raid, link = link } or nil
    end
end

---Those chosen ahead (the bank, the disenchanter, the items' marks) go into the session you lead or are master looter
---of, once open, where it has none yet.
---@param guild Prorata.Guild
function Current.TakeAhead(guild)
    local ahead = pending()
    if not next(ahead.recipients) and not next(ahead.marks) then return end
    local session = ns.Sessions.RoleOf(guild, Current.Player())
    if not session or Current.Refuses(guild, session) then return end
    for role, guid in pairs(ahead.recipients) do
        if not ns.Sessions.Recipient(guild, session, role) then
            ns.Sessions.SetRecipient(guild, session, role, guid, Current.Now(), Current.Player())
        end
    end
    for itemID, set in pairs(ahead.marks) do
        if not ns.Sessions.Mark(guild, session, itemID) then
            ns.Sessions.SetMark(guild, session, itemID, set.link, set.mark, Current.Now(), Current.Player())
        end
    end
    ahead.recipients, ahead.marks = {}, {}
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

-- Raids and their leaders ------------------------------------------------------------------------
--
-- A raid (a session) is run by its leader's Prorata. When its leader is gone, the group's leader takes it over:
-- silently when the lead passed and the raid's leader is still in the group, online; at once when the raid's leader,
-- out of the group, says not to end it; else after asking the group's leader, once the raid's leader has been away
-- (offline, or out of the group without an answer) for ABSENT_WAIT. A raid's leader who comes back after longer than
-- that, nobody having taken it over, ends it. Every popup waits for the end of a fight (RaidPopups).

-- Seconds the raid's leader may be away before the group's leader is asked to take over, and after which the leader,
-- back, no longer goes on with it.
local ABSENT_WAIT = 5 * 60

-- The raids seen open with their leader in this player's group since they were last out of any group, by session: a
-- raid is its group's when its leader is, or was while it was open, among the group's members.
---@type table<string, true>
local seenWith = {}
---@type table<string, number> by session: since when its leader is away from this player's group (Current.Now)
local absent = {}
---@type table<string, string> by session: the group's leader was asked whether to take it over, its leader then that
local asked = {}
---@type table<string, true> by session: to take over, as the group's leader chose, or as its leader left it to them
local taking = {}
---@type table<string, true> by session: this player's raid, to end once sync is quiet: they came back too late
local pendingEnd = {}
---@type table<string, true> by session: ended by this player, who needs no notice of it
local endedHere = {}
---@type table<string, true> by session: this player's raid whose group they left, asked whether it ends
local leftAsked = {}
-- Set at login, not after a reload: the raids this player leads are checked for how long they were away.
local justLoggedIn = false

---This character's raids, saved: when they were last in the group of each raid they lead, when they left the group of
---one, the raids they were told of.
---@return { leading: table<string, number>, left: table<string, number>, noticed: table<string, true> }
local function raidState()
    local char = ns.db.char
    if type(char.raids) ~= "table" then char.raids = {} end
    local state = char.raids
    state.leading = state.leading or {}
    state.left = state.left or {}
    state.noticed = state.noticed or {}
    for id, at in pairs(state.left) do
        if type(at) ~= "number" then state.left[id] = nil end
    end
    return state
end

---Whether this player's Prorata no longer runs their raid, and won't hand it over: they left its group, or came back to
---it too late (it ends).
---@param guild Prorata.Guild
---@param id string
---@return boolean
function Current.Refuses(guild, id)
    local session = guild.sessions[id]
    if not session or session.leader ~= Current.Player() then return false end
    return pendingEnd[id] == true or raidState().left[id] ~= nil
end

---The open raid that someone else leads in this player's group: seen open with its leader among the group's members.
---@param guild Prorata.Guild
---@return string? id
local function groupRaid(guild)
    local me = Current.Player()
    for _, id in ipairs(ns.Sessions.Open(guild)) do
        if guild.sessions[id].leader ~= me and ours(guild, id) and seenWith[id] then return id end
    end
end

---The open raid this player's group plays: the one they lead (not one they left, or came back to too late), else the
---group's, led by someone else. Its awards go into it.
---@param guild Prorata.Guild
---@return string? id
function Current.GroupRaid(guild)
    if not Current.InGroup() then return nil end
    local mine = openBy(guild, Current.Player())
    if mine and not Current.Refuses(guild, mine) then return mine end
    return groupRaid(guild)
end

---The name of a raid's roster.
---@param guild Prorata.Guild
---@param id string
---@return string
local function rosterName(guild, id)
    local roster = guild.rosters[guild.sessions[id].roster]
    return roster and roster.name or "?"
end

---The data holding a session: the real data for a real one, else the sandbox's view.
---@param id string
---@return Prorata.Guild?
local function guildOf(id)
    local real = Current.RealGuild()
    if real.sessions[id] then return real end
    local sandbox = ns.Sandbox.Mode()
    local view = sandbox and ns.Sandbox.View(real, sandbox)
    if view and view.sessions[id] then return view end
end

---Notes that this player ended a raid: they get no notice of its end.
---@param id string
function Current.EndedHere(id)
    endedHere[id] = true
end

---Ends a raid, as this player (the popups): their own, or the one they were asked to take over, still led by the
---player it was about. An answer that came too late (someone took it over meanwhile) changes nothing.
---@param id string
function Current.EndRaid(id)
    local guild = guildOf(id)
    local session = guild and guild.sessions[id]
    if not session or session.ended then return end
    if session.leader ~= Current.Player() and asked[id] ~= session.leader then return end
    if ns.Sessions.End(guild, id, Current.Now(), Current.Player()) then
        endedHere[id] = true
        ns.Changed()
    end
end

---This player, out of their raid's group, leaves the raid to that group's leader: told to the guild, as they no longer
---know who leads the group.
---@param id string
function Current.HandOver(id)
    local guild = guildOf(id)
    local session = guild and guild.sessions[id]
    if not session or session.ended or session.leader ~= Current.Player() then return end
    ns.Live.HandOver(Current.GuildKey(), id)
end

---The group's leader chose to take the raid over.
---@param id string
function Current.ContinueRaid(id)
    taking[id] = true
    Current.CheckSessions()
end

---A raid's leader, out of its group, leaves it to that group's leader (Live "O", on the guild's channel: the game
---guarantees the sender). This player takes it over when they lead the group the raid was seen in with its leader.
---@param sender string the sender's GUID
---@param guildKey any
---@param id any the session's ID
function Current.OnHandOver(sender, guildKey, id)
    if not ns.data or type(guildKey) ~= "string" or guildKey ~= Current.GuildKey() or type(id) ~= "string" then return end
    local guild = guildOf(id)
    local session = guild and guild.sessions[id]
    if not session or session.ended or session.leader ~= sender or not seenWith[id] then return end
    if not Current.InGroup() or not UnitIsGroupLeader("player") then return end
    taking[id] = true
    Current.CheckSessions()
end

---The group's leader takes the raid over, witnessed: by its leader when they're in the group, online (the lead passed
---to this player), else by two other members.
---@param guild Prorata.Guild
---@param id string
---@param leader string? the raid's leader, whose signature it needs
local function takeOver(guild, id, leader)
    local me = Current.Player()
    if openBy(guild, me) or ns.Witnessing.Busy() or not mayTry(id, "lead") then return end
    local session = guild.sessions[id]
    local claim = { session = id, roster = session.roster, change = "lead", leader = me, time = Current.Now(),
        sandbox = guild.sandbox }
    ns.Witnessing.Ask(claim, leader, function(witnesses)
        if not witnesses then return end
        if ns.Sessions.TakeOver(guild, id, claim.time, me, witnesses) then
            taking[id], absent[id], asked[id] = nil, nil, nil
            raidState().leading[id] = Current.Now()
            local text = ns.L["You're now managing the Prorata raid on %s."]:format(rosterName(guild, id))
            ns.Print(text)
            ns.RaidPopups.Info(text)
            ns.Changed()
        end
    end, leader ~= nil)
end

---The group's new master looter becomes the master looter of the raid the group plays, with two witnesses: its
---leader, and another member; else two others. A raid someone else leads, only while its leader is here, online.
---@param guild Prorata.Guild
---@param members Prorata.GroupMember[]
local function takeLoot(guild, members)
    local me = Current.Player()
    if Current.MasterLooter() ~= me or ns.Witnessing.Busy() then return end
    local id = Current.GroupRaid(guild)
    if not id then return end
    local session = guild.sessions[id]
    if session.looter == me then return end
    if session.leader ~= me then
        local here = false
        for _, member in ipairs(members) do
            if member.guid == session.leader and member.online then here = true end
        end
        if not here then return end
    end
    if not mayTry(id, "looter") then return end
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
        if id then raidState().leading[id] = Current.Now() end
        done(id, skipped, members)
    end)
end

---At login: this player's raids they were away from for longer than ABSENT_WAIT, or with no time saved (from an older
---version), end once sync is quiet, unless someone took them over meanwhile; the others go on.
---@param guild Prorata.Guild
local function checkReturn(guild)
    local me, state, now = Current.Player(), raidState(), Current.Now()
    for _, id in ipairs(ns.Sessions.Open(guild)) do
        if guild.sessions[id].leader == me and ours(guild, id) then
            local at = state.leading[id]
            if not at or now - at > ABSENT_WAIT then pendingEnd[id] = true end
        end
    end
end

-- At the last check, while this player's group had two members: the open session it played and that session's leader,
-- for the real data and for a sandbox's view. The game dissolves a group left with one member: when this group goes,
-- the group is gone, and so is its session.
---@type table<Prorata.Guild, { session: string, leader: string }>
local lastPairs = setmetatable({}, { __mode = "k" })

---The open session a group of two plays: the one this player leads, else the group's.
---@param guild Prorata.Guild
---@return { session: string, leader: string }?
local function pairOf(guild)
    local me = Current.Player()
    local id = openBy(guild, me)
    if id then return { session = id, leader = me } end
    id = groupRaid(guild)
    if id then return { session = id, leader = guild.sessions[id].leader } end
end

---This player's group of two is gone: its session is over. Its leader ends it: this player, at once; another, told by
---whisper (Live "D") if online, their client ending it if they still lead it and are out of any group (OnGroupGone).
---@param guild Prorata.Guild
---@param pair { session: string, leader: string }
local function groupGone(guild, pair)
    -- Ended, undone or taken over since.
    if openBy(guild, pair.leader) ~= pair.session then return end
    local me = Current.Player()
    if pair.leader == me then
        if ns.Sessions.End(guild, pair.session, Current.Now(), me) then
            endedHere[pair.session] = true
            ns.Changed()
        end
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
    -- In a battleground too: the raid waits for their return.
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
    if ns.Sessions.End(guild, id, Current.Now(), me) then
        endedHere[id] = true
        ns.Changed()
    end
end

---Whether this player plays a real raid: in a group, leading or master looter of a real open session, or in the group
---of one. Sandbox mode goes off then, so that nothing of the raid goes into the sandbox.
---@param guild Prorata.Guild the real data
---@return boolean
local function inRealRaid(guild)
    if not Current.InGroup() then return false end
    local me = Current.Player()
    if openBy(guild, me) or groupRaid(guild) then return true end
    for _, id in ipairs(ns.Sessions.Open(guild)) do
        if guild.sessions[id].looter == me then return true end
    end
    return false
end

---Tells the group's players a raid started or ended: a popup after any fight, and the chat.
---@param text string
local function notice(text)
    ns.Print(text)
    ns.RaidPopups.Info(text)
end

---This player's raids that came back too late end, once sync is quiet: taking over may have come meanwhile.
---@param guild Prorata.Guild
local function endLate(guild)
    local me = Current.Player()
    for id in pairs(pendingEnd) do
        if guild.sessions[id] and ours(guild, id) then
            if openBy(guild, me) ~= id then
                pendingEnd[id] = nil
            elseif ns.Live.Greeted() and not ns.Live.Syncing() then
                pendingEnd[id] = nil
                if ns.Sessions.End(guild, id, Current.Now(), me) then
                    endedHere[id] = true
                    ns.Changed()
                end
            end
        end
    end
end

---The raid of the group that someone else leads: while its leader is here, online, the group's leader takes it over
---with them (the lead passed); away, at once when they left it to the group, else asked once they have been away for
---ABSENT_WAIT.
---@param guild Prorata.Guild
---@param byGuid table<string, Prorata.GroupMember>
---@return string? id
local function followRaid(guild, byGuid)
    local id = groupRaid(guild)
    if not id then return nil end
    local session, now = guild.sessions[id], Current.Now()
    local leader = byGuid[session.leader]
    local here = leader ~= nil and leader.online
    if here then
        absent[id], asked[id] = nil, nil
        ns.RaidPopups.Hide(id)
    else
        absent[id] = absent[id] or now
    end
    if not UnitIsGroupLeader("player") then return id end
    if taking[id] then
        -- As chosen, or left to this group by its leader: whether they're here or not.
        takeOver(guild, id, nil)
    elseif here then
        takeOver(guild, id, session.leader)
    elseif not asked[id] and now - absent[id] >= ABSENT_WAIT then
        asked[id] = session.leader
        local text = leader and ns.L["%s is offline. Continue the Prorata raid of %s as its leader?"]
            or ns.L["%s left the group. Continue the Prorata raid of %s as its leader?"]
        ns.RaidPopups.Continue(id, text:format(ns.Characters.Name(guild, session.leader),
            ns.Store.FormatDate(session.started, "noYear", true)))
    end
    return id
end

---The group's raids told to this player: the one the group plays, when it starts (or when they join it), and those
---told before that ended. Not their own start, nor an end they made.
---@param guild Prorata.Guild
---@param current string? the raid the group plays
---@param byGuid table<string, Prorata.GroupMember>
local function tellRaids(guild, current, byGuid)
    local me, state = Current.Player(), raidState()
    if current and not state.noticed[current] then
        state.noticed[current] = true
        local session = guild.sessions[current]
        local leader = byGuid[session.leader]
        if session.startedBy ~= me and session.leader ~= me and leader and leader.online then
            notice(ns.L["The Prorata raid on %s has started. Its leader: %s."]:format(rosterName(guild, current),
                ns.Characters.Name(guild, session.leader)))
        end
    end
    local open = {}
    for _, id in ipairs(ns.Sessions.Open(guild)) do open[id] = true end
    for id in pairs(state.noticed) do
        if guild.sessions[id] and ours(guild, id) and not open[id] then
            state.noticed[id] = nil
            ns.RaidPopups.Hide(id)
            if not endedHere[id] then notice(ns.L["The Prorata raid on %s has ended."]:format(rosterName(guild, id))) end
        end
    end
end

---The group's changes in the sessions of the data checked: the real data, or a sandbox's view.
---@param guild Prorata.Guild
local function check(guild)
    local me, state, now = Current.Player(), raidState(), Current.Now()
    endLate(guild)
    local mine = openBy(guild, me)
    -- Raids no longer this player's (ended, or taken over): forgotten, and the question whether it ends taken away.
    for _, list in ipairs({ state.leading, state.left }) do
        for id in pairs(list) do
            if guild.sessions[id] and ours(guild, id) and id ~= mine then
                list[id] = nil
                if list == state.left then
                    leftAsked[id] = nil
                    ns.RaidPopups.Hide(id)
                end
            end
        end
    end
    if not Current.InGroup() then
        local pair = lastPairs[guild]
        lastPairs[guild] = nil
        if pair then groupGone(guild, pair) end
        seenWith, absent, asked, taking = {}, {}, {}, {}
        state.noticed = {}
        mine = openBy(guild, me)
        -- Out of the group of the raid they lead, once the login is over: asked whether it ends (again after a reload).
        if mine and ns.Live.Greeted() and not pendingEnd[mine] then
            state.left[mine] = state.left[mine] or now
            if not leftAsked[mine] then
                leftAsked[mine] = true
                ns.RaidPopups.Left(mine, ns.L["You left the group. End the Prorata raid on %s?"]:format(rosterName(guild, mine)))
            end
        end
        return
    end
    -- Back in a group within ABSENT_WAIT of leaving the raid's, without answering: the raid goes on.
    if mine and state.left[mine] and leftAsked[mine] and now - state.left[mine] <= ABSENT_WAIT then
        state.left[mine], leftAsked[mine] = nil, nil
        ns.RaidPopups.Hide(mine)
    end
    local members, byGuid = Current.GroupMembers(), {}
    for _, member in ipairs(members) do byGuid[member.guid] = member end
    -- The raids open with their leader in the group, online or not: the group's.
    for _, id in ipairs(ns.Sessions.Open(guild)) do
        local leader = guild.sessions[id].leader
        if leader ~= me and ours(guild, id) and byGuid[leader] then seenWith[id] = true end
    end
    lastPairs[guild] = #members == 2 and pairOf(guild) or nil
    local running = mine ~= nil and not pendingEnd[mine] and not state.left[mine]
    if running then state.leading[mine] = now end
    local raid = followRaid(guild, byGuid)
    tellRaids(guild, running and mine or raid, byGuid)
    takeLoot(guild, members)
    if not running or not mine or not Current.IsLeader() then return end
    Current.Record(guild, members)
    local roster = guild.rosters[guild.sessions[mine].roster]
    local rewarded, written = ns.Sessions.Update(guild, mine, members, Current.Now(), me, Current.DayStart())
    for _, guid in ipairs(rewarded) do
        ns.Print(ns.L["%s gets the session EP on %s."]:format(ns.Characters.Name(guild, guid), roster.name))
    end
    if written then ns.Changed() end
end

---Writes the group's changes in the open session this player leads: a player who joins gets an entry, a player now
---online and in the zone gets the session EP. Only the group's leader writes, whatever their guild rank. Their raid's
---leader gone, the group's leader takes it over (followRaid). Out of the group of their raid, its leader is asked
---whether it ends; back too late, it ends. The group's master looter becomes the session's, witnessed. On a group
---change, and every few seconds. The real data always; in sandbox mode, the sandbox's sessions too, unless this player
---plays a real raid, which turns sandbox mode off. Not in a battleground: nothing changes there, the raids wait for the
---player's return.
function Current.CheckSessions()
    if not ns.data or Current.GuildKey() == "none" or Current.InBattleground() then return end
    local real = Current.RealGuild()
    if justLoggedIn then
        justLoggedIn = false
        checkReturn(real)
        local sandbox = ns.Sandbox.Mode()
        if sandbox then checkReturn(ns.Sandbox.View(real, sandbox)) end
    end
    if ns.Sandbox.Mode() and inRealRaid(real) then
        ns.Sandbox.Leave(ns.L["Sandbox mode is off: you are in a raid."])
    end
    check(real)
    local sandbox = ns.Sandbox.Mode()
    if sandbox then check(ns.Sandbox.View(real, sandbox)) end
end

---At login, not after a reload: the raids this player leads are checked once for how long they were away.
function Current.OnLogin()
    justLoggedIn = true
end
