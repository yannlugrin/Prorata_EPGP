local _, ns = ...
---@cast ns Prorata.Namespace

-- The rulesets: each has its own GP formula settings and its own prices set by hand. A guild has a default one, which
-- can't be deleted, and as many named ones as it wants; each roster uses one, the default without a choice. Every change
-- is a ruleset entry in the ledger, which Rulesets.Apply makes; the rulesets are never changed otherwise (State).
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
---@field itemItems table<number, Prorata.ItemPrice>? the prices set by hand, by item ID, in place of the formula's
---@field itemMarks table<number, { mark: Prorata.ItemMark, at: number, by: string }>? by item ID: what happens to the
---item when it drops, saved for good

-- What happens to an item when it drops, saved in the ruleset: given to the bank, or to disenchant, or rolled as usual
-- even when the disenchant rule takes it, or ignored: left in the loot, neither sent nor awarded.
---@alias Prorata.ItemMark "bank"|"disenchant"|"roll"|"ignore"
Rulesets.ITEM_MARKS = { bank = true, disenchant = true, roll = true, ignore = true }

-- The same ID in every player's data, so that sync finds it.
Rulesets.DEFAULT = "default"

local MAX_NAME_LENGTH = 40

---The guild's rulesets, the default one made when missing.
---@param guild Prorata.Guild
---@return table<string, Prorata.Ruleset>
function Rulesets.All(guild)
    guild.rulesets = guild.rulesets or {}
    if not guild.rulesets[Rulesets.DEFAULT] then guild.rulesets[Rulesets.DEFAULT] = { created = 0, createdBy = "" } end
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
    ns.Ledger.Record(guild, { kind = "ruleset", ruleset = id, change = "create", new = clean }, now, author)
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
    if clean ~= ruleset.name then
        ns.Ledger.Record(guild, { kind = "ruleset", ruleset = id, change = "rename", old = ruleset.name, new = clean }, now,
            author)
    end
    return true
end

---Deletes a ruleset no roster uses, with its settings and prices; not the default one. Its ID is kept in
---deletedRulesets, with when and by whom.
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
    ns.Ledger.Record(guild, { kind = "ruleset", ruleset = id, change = "delete" }, now, author)
    return true
end

---Changes one of the ruleset's price settings, or puts it back to its default without a value.
---@param guild Prorata.Guild
---@param id string
---@param key string "base", "decimals", "mods.twoHand", "offsets.rare", "uses.tank"...
---@param value any
---@param now number
---@param author string
---@return boolean ok
---@return "ruleset"|"setting"|"value"? error
function Rulesets.SetPriceSetting(guild, id, key, value, now, author)
    local ruleset = Rulesets.All(guild)[id]
    if not ruleset then return false, "ruleset" end
    local ok, checked = ns.Prices.CheckSetting(key, value)
    if not ok then return false, checked end
    local set = ruleset.priceSettings and ruleset.priceSettings[key]
    if (set and set.value) ~= checked then
        ns.Ledger.Record(guild, { kind = "ruleset", ruleset = id, change = "setting", key = key, new = checked }, now,
            author)
    end
    return true
end

---Puts every price setting of the ruleset back to its default.
---@param guild Prorata.Guild
---@param id string
---@param now number
---@param author string
---@return boolean ok
---@return "ruleset"? error
function Rulesets.ResetPriceSettings(guild, id, now, author)
    local ruleset = Rulesets.All(guild)[id]
    if not ruleset then return false, "ruleset" end
    for _, set in pairs(ruleset.priceSettings or {}) do
        if set.value ~= nil then
            ns.Ledger.Record(guild, { kind = "ruleset", ruleset = id, change = "reset" }, now, author)
            break
        end
    end
    return true
end

---Sets an item's price in the ruleset, temporary or not, or puts it back to the formula without one. A temporary
---price is used like any other until it is confirmed: set again, not temporary.
---@param guild Prorata.Guild
---@param id string
---@param itemID number
---@param gp number? at least 0
---@param now number
---@param author string
---@param temporary boolean? a price not sure yet, for an item the formula can't price
---@return boolean ok
---@return "ruleset"|"item"|"amount"? error
function Rulesets.SetItemPrice(guild, id, itemID, gp, now, author, temporary)
    local ruleset = Rulesets.All(guild)[id]
    if not ruleset then return false, "ruleset" end
    local ok, err = ns.Prices.CheckItemPrice(itemID, gp)
    if not ok then return false, err end
    temporary = gp ~= nil and temporary or nil
    local price, set = ns.Prices.ItemPrice(ruleset, itemID)
    if price ~= gp or (set and set.temporary) ~= temporary then
        ns.Ledger.Record(guild, { kind = "ruleset", ruleset = id, change = "price", itemID = itemID, new = gp,
            temporary = temporary }, now, author)
    end
    return true
end

---Saves for good what happens to an item when it drops, or nothing: as the disenchant rule says, else rolled as usual.
---@param guild Prorata.Guild
---@param id string
---@param itemID number
---@param mark Prorata.ItemMark?
---@param now number
---@param author string
---@return boolean ok
---@return "ruleset"|"item"|"mark"? error
function Rulesets.SetItemMark(guild, id, itemID, mark, now, author)
    local ruleset = Rulesets.All(guild)[id]
    if not ruleset then return false, "ruleset" end
    if type(itemID) ~= "number" or itemID <= 0 or itemID ~= math.floor(itemID) then return false, "item" end
    if mark ~= nil and not Rulesets.ITEM_MARKS[mark] then return false, "mark" end
    if Rulesets.ItemMark(ruleset, itemID) ~= mark then
        ns.Ledger.Record(guild, { kind = "ruleset", ruleset = id, change = "mark", itemID = itemID, new = mark }, now,
            author)
    end
    return true
end

---What happens to an item when it drops, saved in the ruleset; nil: nothing saved.
---@param ruleset Prorata.Ruleset
---@param itemID number
---@return Prorata.ItemMark?
function Rulesets.ItemMark(ruleset, itemID)
    local set = ruleset.itemMarks and ruleset.itemMarks[itemID]
    return set and set.mark or nil
end

---The item's ID in an award's item link.
---@param link any
---@return number?
local function itemOf(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

---An award at a temporary price, its price not confirmed yet.
---@class Prorata.TemporaryAward
---@field id string the award's entry
---@field roster string
---@field ruleset string the roster's ruleset
---@field itemID number
---@field item string its link
---@field player string GUID
---@field outcome "need"|"offSpec"|"greed"
---@field amount number its GP now
---@field time number when it was awarded

---The awards at a temporary price not confirmed yet, in the rosters not archived, oldest first; only those of a
---ruleset, of an item, when given.
---@param guild Prorata.Guild
---@param rulesetId string?
---@param itemID number?
---@return Prorata.TemporaryAward[]
function Rulesets.TemporaryAwards(guild, rulesetId, itemID)
    local list = {}
    for roster, data in pairs(guild.rosters) do
        local _, ruleset = Rulesets.OfRoster(guild, roster)
        if not data.archived and (not rulesetId or ruleset == rulesetId) then
            local reverted = ns.Ledger.RevertedSet(guild, roster)
            local amends = ns.Ledger.Amends(guild, roster, reverted)
            for _, id in ipairs(ns.Ledger.Entries(guild, roster)) do
                local entry = guild.entries[id]
                local item = itemOf(entry.item)
                if ns.Ledger.IsAward(entry) and entry.temporary == true and item and not reverted[id]
                    and (not itemID or item == itemID) then
                    -- As its last amend makes it: an award amended to bank or disenchant follows no price.
                    local award = ns.Ledger.AwardValues(entry, amends[id])
                    if award.temporary then
                        list[#list + 1] = { id = id, roster = roster, ruleset = ruleset, itemID = item, item = entry.item,
                            player = award.player, outcome = award.outcome, amount = award.amount, time = entry.time }
                    end
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.time ~= b.time then return a.time < b.time end
        return a.id < b.id
    end)
    return list
end

---The GP an award at a temporary price gets from the item's price in its ruleset: its outcome's share; nil without a
---price.
---@param guild Prorata.Guild
---@param award Prorata.TemporaryAward
---@return number? gp
---@return boolean? confirmed the price is no longer temporary
function Rulesets.FixedGP(guild, award)
    local ruleset = Rulesets.All(guild)[award.ruleset]
    if not ruleset then return nil end
    local price, set = ns.Prices.ItemPrice(ruleset, award.itemID)
    if not price or not set then return nil end
    return ns.Prices.ForOutcome(ns.Prices.Settings(ruleset), price, award.outcome), not set.temporary
end

---Brings the awards at a temporary price of an item, in a ruleset, to its price now: amended to their outcome's share,
---and confirmed once the price is no longer temporary.
---@param guild Prorata.Guild
---@param rulesetId string
---@param itemID number
---@param now number
---@param author string
---@return integer fixed the awards amended
function Rulesets.FixAwards(guild, rulesetId, itemID, now, author)
    local fixed = 0
    for _, award in ipairs(Rulesets.TemporaryAwards(guild, rulesetId, itemID)) do
        local gp, confirmed = Rulesets.FixedGP(guild, award)
        if gp and ns.Ledger.Amend(guild, award.id, { amount = gp, confirmed = confirmed }, now, author) then
            fixed = fixed + 1
        end
    end
    return fixed
end

-- Applying the entries ----------------------------------------------------------------------------

---Makes a ruleset entry's change (State): its creation, name, price settings and item prices, its deletion. What
---doesn't fit (a ruleset unknown or deleted, a setting out of bounds) changes nothing.
---@param guild Prorata.Guild
---@param _ string the entry's ID
---@param entry Prorata.Entry
function Rulesets.Apply(guild, _, entry)
    local id, change, all = entry.ruleset, entry.change, Rulesets.All(guild)
    if type(id) ~= "string" or guild.deletedRulesets[id] then return end
    if change == "create" then
        if all[id] or type(entry.new) ~= "string" then return end
        all[id] = { name = entry.new, created = entry.time, createdBy = entry.author }
        return
    end
    local ruleset = all[id]
    if not ruleset then return end
    if change == "rename" then
        -- Only the default one goes without a name.
        if type(entry.new) == "string" or (entry.new == nil and id == Rulesets.DEFAULT) then
            ruleset.name, ruleset.at, ruleset.by = entry.new, entry.time, entry.author
        end
    elseif change == "setting" then
        local ok, value = ns.Prices.CheckSetting(entry.key, entry.new)
        if ok then
            ruleset.priceSettings = ruleset.priceSettings or {}
            ruleset.priceSettings[entry.key] = { value = value, at = entry.time, by = entry.author }
        end
    elseif change == "reset" then
        ruleset.priceSettings = nil
    elseif change == "price" then
        if ns.Prices.CheckItemPrice(entry.itemID, entry.new) then
            ruleset.itemPrices = ruleset.itemPrices or {}
            ruleset.itemPrices[entry.itemID] = { gp = entry.new, at = entry.time, by = entry.author,
                temporary = entry.new ~= nil and entry.temporary == true or nil }
        end
    elseif change == "mark" then
        local itemID = entry.itemID
        if type(itemID) == "number" and itemID > 0 and itemID == math.floor(itemID)
            and (entry.new == nil or Rulesets.ITEM_MARKS[entry.new]) then
            ruleset.itemMarks = ruleset.itemMarks or {}
            ruleset.itemMarks[itemID] = entry.new and { mark = entry.new, at = entry.time, by = entry.author } or nil
        end
    elseif change == "delete" then
        if id == Rulesets.DEFAULT then return end
        all[id] = nil
        guild.deletedRulesets[id] = { at = entry.time, by = entry.author }
    end
end
