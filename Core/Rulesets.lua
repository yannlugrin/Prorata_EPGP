local _, ns = ...
---@cast ns Prorata.Namespace

-- The rulesets: each has its own GP formula settings and its own prices set by hand. A guild has a default one, which
-- can't be deleted, and as many named ones as it wants; each roster uses one, the default without a choice.
---@class Prorata.Rulesets
local Rulesets = {}
ns.Rulesets = Rulesets

---@class Prorata.Ruleset
---@field name string? nil for the default one until renamed: each player sees it under their language's name
---@field created number
---@field createdBy string GUID
---@field at number? when it was last renamed
---@field by string? GUID of who renamed it
---@field priceSettings table<string, Prorata.PriceSetting>? the GP price settings changed from Prices.DEFAULTS
---@field itemPrices table<number, Prorata.ItemPrice>? the prices set by hand, by item ID, in place of the formula's

-- The same ID in every player's data, so that sync finds it.
Rulesets.DEFAULT = "default"

local MAX_NAME_LENGTH = 40

---The guild's rulesets, the default one made when missing; the price settings and item prices kept guild-wide before
---rulesets existed go to it.
---@param guild Prorata.Guild
---@return table<string, Prorata.Ruleset>
function Rulesets.All(guild)
    guild.rulesets = guild.rulesets or {}
    if not guild.rulesets[Rulesets.DEFAULT] then
        guild.rulesets[Rulesets.DEFAULT] = {
            created = 0, createdBy = "", priceSettings = guild.priceSettings, itemPrices = guild.itemPrices,
        }
        guild.priceSettings, guild.itemPrices = nil, nil
    end
    return guild.rulesets
end

---A ruleset by its ID; the default one for an unknown or deleted ID, or without one.
---@param guild Prorata.Guild
---@param id string?
---@return Prorata.Ruleset ruleset
---@return string id
function Rulesets.Get(guild, id)
    local all = Rulesets.All(guild)
    if id and all[id] then return all[id], id end
    return all[Rulesets.DEFAULT], Rulesets.DEFAULT
end

---The ruleset a roster uses: its own choice, else the default one.
---@param guild Prorata.Guild
---@param roster string?
---@return Prorata.Ruleset ruleset
---@return string id
function Rulesets.OfRoster(guild, roster)
    local data = roster and guild.rosters[roster]
    return Rulesets.Get(guild, data and data.ruleset)
end

---The rulesets' IDs: the default one first, then by name.
---@param guild Prorata.Guild
---@return string[]
function Rulesets.List(guild)
    local all, list = Rulesets.All(guild), {}
    for id in pairs(all) do
        if id ~= Rulesets.DEFAULT then list[#list + 1] = id end
    end
    table.sort(list, function(a, b) return all[a].name:lower() < all[b].name:lower() end)
    table.insert(list, 1, Rulesets.DEFAULT)
    return list
end

---The rosters that use the ruleset, archived ones too, by name.
---@param guild Prorata.Guild
---@param id string
---@return string[] roster IDs
function Rulesets.UsedBy(guild, id)
    local list = {}
    for rosterId in pairs(guild.rosters) do
        if select(2, Rulesets.OfRoster(guild, rosterId)) == id then list[#list + 1] = rosterId end
    end
    table.sort(list, function(a, b) return guild.rosters[a].name:lower() < guild.rosters[b].name:lower() end)
    return list
end

---A ruleset name without extra spaces, or nil when empty or too long.
---@param name string?
---@return string?
function Rulesets.CleanName(name)
    name = name and name:gsub("%s+", " "):match("^%s*(.-)%s*$")
    if not name or name == "" or #name > MAX_NAME_LENGTH then return nil end
    return name
end

---The ID of the ruleset with that name, any case; the default one by its name in the player's language too while it
---has none of its own.
---@param guild Prorata.Guild
---@param name string
---@param defaultName string the default one's name in the player's language
---@return string?
function Rulesets.FindByName(guild, name, defaultName)
    local lower = name:lower()
    for id, ruleset in pairs(Rulesets.All(guild)) do
        if (ruleset.name or defaultName):lower() == lower then return id end
    end
end

---@param guild Prorata.Guild
---@param name string
---@param defaultName string the default one's name in the player's language
---@param now number
---@param author string
---@return string? id
---@return "name"|"taken"? error
function Rulesets.Create(guild, name, defaultName, now, author)
    local clean = Rulesets.CleanName(name)
    if not clean then return nil, "name" end
    if Rulesets.FindByName(guild, clean, defaultName) then return nil, "taken" end
    local id = ns.Ids.New(author, now)
    Rulesets.All(guild)[id] = { name = clean, created = now, createdBy = author }
    return id
end

---Renames a ruleset; the default one, given its name in the player's language, takes back its name of no language.
---@param guild Prorata.Guild
---@param id string
---@param name string
---@param defaultName string the default one's name in the player's language
---@param now number
---@param author string
---@return boolean ok
---@return "ruleset"|"name"|"taken"? error
function Rulesets.Rename(guild, id, name, defaultName, now, author)
    local ruleset = Rulesets.All(guild)[id]
    if not ruleset then return false, "ruleset" end
    local clean = Rulesets.CleanName(name)
    if not clean then return false, "name" end
    local other = Rulesets.FindByName(guild, clean, defaultName)
    if other and other ~= id then return false, "taken" end
    if id == Rulesets.DEFAULT and clean:lower() == defaultName:lower() then clean = nil end
    ruleset.name, ruleset.at, ruleset.by = clean, now, author
    return true
end

---Deletes a ruleset no roster uses, with its settings and prices; not the default one. Its ID is kept, with when and
---by whom, so that the deletion can be shared.
---@param guild Prorata.Guild
---@param id string
---@param now number
---@param author string
---@return boolean ok
---@return "ruleset"|"default"|"used"? error
function Rulesets.Delete(guild, id, now, author)
    if id == Rulesets.DEFAULT then return false, "default" end
    local all = Rulesets.All(guild)
    if not all[id] then return false, "ruleset" end
    if #Rulesets.UsedBy(guild, id) > 0 then return false, "used" end
    all[id] = nil
    guild.deletedRulesets = guild.deletedRulesets or {}
    guild.deletedRulesets[id] = { at = now, by = author }
    return true
end
