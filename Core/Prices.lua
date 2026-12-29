local _, ns = ...
---@cast ns Prorata.Namespace

-- Items' GP prices, from epgpweb's formula (http://www.epgpweb.com/help/gearpoints):
-- GP = base × 2^(ilvl / ilvl step + quality offset) × slot modifier, rounded down to the ruleset's decimals; the quality
-- offset is epgpweb's rarity − 4 by default.
-- The settings and the prices set by hand are a ruleset's, shared by the rosters that use it. The formula only: it never
-- calls the game.
---@class Prorata.Prices
local Prices = {}
ns.Prices = Prices

---A ruleset's price settings; a value not set takes its default.
---@class Prorata.PriceSettings
---@field base number the price of an epic of slot modifier 1 at item level 0; by default an epic chest of item level
---70 costs 503
---@field ilvlStep number the item levels that double a price; by default 30, three phases of 10 item levels
---@field decimals integer the decimals prices keep: 0, 1 or 2
---@field offsets table<string, number> the quality offsets, by key of Prices.QUALITY_KEYS
---@field uses table<string, boolean> whether each use ("hunter", "tank", "offHand") changes a weapon's or a shield's
---price
---@field offSpecRoll boolean whether the players can answer off-spec to an item sent
---@field greedRoll boolean whether the players can answer greed to an item sent
---@field offSpecPercent number the share of the price an off-spec win costs
---@field greedPercent number the share of the price a greed win costs
---@field mods table<string, number> the slot modifiers, and those by use in their place
---@field disenchantQuality integer the highest item quality whose armor and weapons go to disenchant as they drop:
---2 uncommon, 3 rare, 4 epic; 0 none

Prices.DEFAULTS = {
    base = 100,
    ilvlStep = 30,
    decimals = 0,
    -- epgpweb's rarity − 4.
    offsets = { uncommon = -2, rare = -1, epic = 0, legendary = 1 },
    -- Each use its own prices, or the slot's.
    uses = { hunter = true, tank = true, offHand = true },
    offSpecRoll = true,
    greedRoll = true,
    offSpecPercent = 0,
    greedPercent = 0,
    disenchantQuality = 0,
    mods = {
        twoHand = 2,
        oneHand = 1.5,
        major = 1,        -- head, chest, legs
        medium = 0.75,    -- shoulder, hands, waist, feet, trinket
        minor = 0.5,      -- wrist, neck, back, finger, held in off-hand, wand, relic
        offHandWeapon = 0.5, -- a weapon for the off-hand only
        shield = 0.5,
        ranged = 0.5,     -- bow, gun, crossbow, thrown
        -- In place of the slot's, by use. Forever has no two-hander in the off-hand, a main-hand weapon never goes there.
        hunterTwoHand = 1,
        hunterOneHand = 0.5, -- a one-hand or main-hand weapon
        hunterRanged = 1.5,
        tankOneHand = 0.5,   -- a one-hand or main-hand weapon
        tankShield = 1.5,
        offHandOneHand = 0.5, -- a one-hand weapon in the off-hand
    },
}

-- The slot of each equip location (C_Item.GetItemInfo's itemEquipLoc); a wand is told apart by its subclass.
local SLOTS = {
    INVTYPE_2HWEAPON = "twoHand",
    INVTYPE_WEAPON = "oneHand",
    INVTYPE_WEAPONMAINHAND = "mainHand",
    INVTYPE_WEAPONOFFHAND = "offHandWeapon",
    INVTYPE_HEAD = "major",
    INVTYPE_CHEST = "major",
    INVTYPE_ROBE = "major",
    INVTYPE_LEGS = "major",
    INVTYPE_SHOULDER = "medium",
    INVTYPE_HAND = "medium",
    INVTYPE_WAIST = "medium",
    INVTYPE_FEET = "medium",
    INVTYPE_TRINKET = "medium",
    INVTYPE_WRIST = "minor",
    INVTYPE_NECK = "minor",
    INVTYPE_CLOAK = "minor",
    INVTYPE_FINGER = "minor",
    INVTYPE_HOLDABLE = "minor",
    INVTYPE_RELIC = "minor",
    INVTYPE_SHIELD = "shield",
    INVTYPE_RANGED = "ranged",
    INVTYPE_RANGEDRIGHT = "ranged",
    INVTYPE_THROWN = "ranged",
}

local WEAPON_CLASS, WAND_SUBCLASS = 2, 19

-- Rarity as epgpweb counts it: the game's item quality, uncommon to legendary.
local LOWEST_QUALITY, HIGHEST_QUALITY = 2, 5

---How a winner uses the item, for the slots with a second modifier.
---@class Prorata.ItemUse
---@field hunter boolean?
---@field tank boolean?
---@field offHand boolean?

-- The quality offsets' keys, by the game's item quality.
Prices.QUALITY_KEYS = { [2] = "uncommon", [3] = "rare", [4] = "epic", [5] = "legendary" }

-- The settings that are a table of values: their keys are "<table>.<key>", "mods.twoHand".
local GROUPS = { offsets = true, mods = true, uses = true }

---A setting's default, by its key ("base", "mods.twoHand"); nil for an unknown key.
---@param key string
---@return any
function Prices.Default(key)
    local group, name = key:match("^(%a+)%.(%a+)$")
    if group then return GROUPS[group] and Prices.DEFAULTS[group][name] end
    if GROUPS[key] then return nil end
    return Prices.DEFAULTS[key]
end

---A setting changed from its default, with who changed it when. Without value, set back to the default.
---@class Prorata.PriceSetting
---@field value any
---@field at number
---@field by string GUID

---The ruleset's price settings, the defaults filling what isn't set.
---@param ruleset Prorata.Ruleset
---@return Prorata.PriceSettings
function Prices.Settings(ruleset)
    local settings = {}
    for key, value in pairs(Prices.DEFAULTS) do
        if GROUPS[key] then
            settings[key] = {}
            for name, default in pairs(value) do settings[key][name] = default end
        else
            settings[key] = value
        end
    end
    for key, set in pairs(ruleset.priceSettings or {}) do
        if type(set) == "table" and set.value ~= nil and Prices.Default(key) ~= nil then
            local group, name = key:match("^(%a+)%.(%a+)$")
            if group then settings[group][name] = set.value else settings[key] = set.value end
        end
    end
    return settings
end

-- What each setting accepts, beyond its type: the limits of the numbers.
local LIMITS = {
    base = { 0.001, 100000 },
    ilvlStep = { 1, 1000 },
    decimals = { 0, 2, whole = true },
    offSpecPercent = { 0, 100 },
    greedPercent = { 0, 100 },
    disenchantQuality = { 0, 4, whole = true },
    offsets = { -10, 10 },
    mods = { 0, 100 },
}

---Whether a price setting can take the value, nil putting it back to its default; the value to keep, nil when it is
---the default. A ruleset's setting changes with Rulesets.SetPriceSetting.
---@param key any "base", "decimals", "mods.twoHand", "offsets.rare", "uses.tank"...
---@param value any
---@return boolean ok
---@return any value the value to keep, or the error: "setting" or "value"
function Prices.CheckSetting(key, value)
    if type(key) ~= "string" then return false, "setting" end
    local default = Prices.Default(key)
    if default == nil then return false, "setting" end
    if value ~= nil then
        if type(value) ~= type(default) then return false, "value" end
        if type(value) == "number" then
            local limits = LIMITS[key] or LIMITS[key:match("^(%a+)%.")]
            if value ~= value or value < limits[1] or value > limits[2]
                or (limits.whole and value ~= math.floor(value)) then
                return false, "value"
            end
        end
        if value == default then value = nil end
    end
    return true, value
end

---Whether the ruleset's rule gives an item to disenchant as it drops: armor or a weapon (an item with a slot) of an
---uncommon quality or better, up to the rule's.
---@param settings Prorata.PriceSettings
---@param quality number? the game's item quality
---@param slot string? Prices.Slot's
---@return boolean
function Prices.Disenchants(settings, quality, slot)
    return slot ~= nil and quality ~= nil and quality >= LOWEST_QUALITY and quality <= settings.disenchantQuality
end

---A value rounded to the ruleset's decimals: to the nearest, or down.
---@param settings Prorata.PriceSettings
---@param value number
---@param down boolean?
---@return number
function Prices.Round(settings, value, down)
    local factor = 10 ^ settings.decimals
    local scaled = value * factor
    -- A product like 136.99999999 is 137.
    scaled = down and math.floor(scaled + 1e-6) or math.floor(scaled + 0.5)
    return scaled / factor
end

---A GP amount as shown: up to 2 decimals, without trailing zeros: 273, 68.5, 245.73.
---@param value number
---@return string
function Prices.Show(value)
    local text = ("%.2f"):format(value):gsub("0+$", ""):gsub("%.$", "")
    if text == "-0" then return "0" end
    return text
end

---A GP balance as shown, rounded to the ruleset's decimals: a decay leaves decimals a ruleset of whole GP doesn't show.
---@param settings Prorata.PriceSettings
---@param value number
---@return string
function Prices.Format(settings, value)
    return Prices.Show(Prices.Round(settings, value))
end

---GP as typed: a number of 0 or more, at most 2 decimals, after a point or a comma (as French writes it).
---@param text string
---@return number?
function Prices.Parse(text)
    text = text:match("^%s*(.-)%s*$")
    local units, decimals = text:match("^(%d+)[.,](%d%d?)$")
    if units then return tonumber(units .. "." .. decimals) end
    return text:match("^%d+$") and tonumber(text) or nil
end

---The item's slot for the formula, or nil for an item without a price (not equipped, shirt, tabard, bag...).
---@param equipLoc string
---@param classID number?
---@param subclassID number?
---@return string?
function Prices.Slot(equipLoc, classID, subclassID)
    if equipLoc == "INVTYPE_RANGEDRIGHT" and classID == WEAPON_CLASS and subclassID == WAND_SUBCLASS then
        return "minor"
    end
    return SLOTS[equipLoc]
end

---The slot modifier for this use: a hunter's first, then a tank's, then the off-hand's.
---@param settings Prorata.PriceSettings
---@param slot string
---@param use Prorata.ItemUse?
---@return number
function Prices.Modifier(settings, slot, use)
    local mods = settings.mods
    -- A use turned off pays the slot's price.
    local on = settings.uses
    use = use or {}
    use = { hunter = on.hunter and use.hunter, tank = on.tank and use.tank, offHand = on.offHand and use.offHand }
    if slot == "twoHand" then
        return use.hunter and mods.hunterTwoHand or mods.twoHand
    elseif slot == "oneHand" or slot == "mainHand" then
        if use.hunter then return mods.hunterOneHand end
        if use.tank then return mods.tankOneHand end
        -- A main-hand weapon never goes in the off-hand.
        if use.offHand and slot == "oneHand" then return mods.offHandOneHand end
        return mods.oneHand
    elseif slot == "offHandWeapon" then
        return mods.offHandWeapon
    elseif slot == "shield" then
        return use.tank and mods.tankShield or mods.shield
    elseif slot == "ranged" then
        return use.hunter and mods.hunterRanged or mods.ranged
    end
    return mods[slot]
end

---The uses that change the slot's modifier: none, or some of "offHand", "hunter", "tank"; with settings, only the uses
---they turn on.
---@param slot string
---@param settings Prorata.PriceSettings?
---@return string[]
function Prices.Uses(slot, settings)
    local uses = {}
    if slot == "twoHand" then uses = { "hunter" } end
    if slot == "oneHand" then uses = { "offHand", "hunter", "tank" } end
    if slot == "mainHand" then uses = { "hunter", "tank" } end
    if slot == "shield" then uses = { "tank" } end
    if slot == "ranged" then uses = { "hunter" } end
    if not settings then return uses end
    local on = {}
    for _, use in ipairs(uses) do
        if settings.uses[use] then on[#on + 1] = use end
    end
    return on
end

---An item's price, or nil without one (quality below uncommon or above legendary, no slot).
---@param settings Prorata.PriceSettings
---@param ilvl number
---@param quality number the game's item quality
---@param slot string? from Prices.Slot
---@param use Prorata.ItemUse?
---@return number? gp rounded down to the settings' decimals
function Prices.Price(settings, ilvl, quality, slot, use)
    if not slot or quality < LOWEST_QUALITY or quality > HIGHEST_QUALITY then return nil end
    local offset = settings.offsets[Prices.QUALITY_KEYS[quality]]
    local gp = settings.base * 2 ^ (ilvl / settings.ilvlStep + offset) * Prices.Modifier(settings, slot, use)
    return Prices.Round(settings, gp, true)
end

-- The order the uses are told in.
local USE_ORDER = { hunter = 1, tank = 2, offHand = 3 }

---The prices for the uses that change the slot's, the uses of the same price together, by use order (hunter, tank,
---off-hand): { { uses = { "hunter", "tank" }, gp = 31 }, { uses = { "offHand" }, gp = 47 } }.
---@param settings Prorata.PriceSettings
---@param ilvl number
---@param quality number
---@param slot string
---@return { uses: string[], gp: number }[]
function Prices.UsePrices(settings, ilvl, quality, slot)
    local uses = Prices.Uses(slot, settings)
    table.sort(uses, function(a, b) return USE_ORDER[a] < USE_ORDER[b] end)
    local groups, byPrice = {}, {}
    for _, use in ipairs(uses) do
        local gp = Prices.Price(settings, ilvl, quality, slot, { [use] = true })
        if gp then
            if not byPrice[gp] then
                byPrice[gp] = { uses = {}, gp = gp }
                groups[#groups + 1] = byPrice[gp]
            end
            table.insert(byPrice[gp].uses, use)
        end
    end
    return groups
end

---A price set by hand for an item, in place of the formula's, whatever its use. Without gp, set back to the formula:
---when and by whom are kept, so that the change can be shared.
---@class Prorata.ItemPrice
---@field gp number?
---@field temporary boolean? set as not sure yet: the awards at it follow it until it is confirmed
---@field at number
---@field by string GUID

---The price set for the item, if any.
---@param ruleset Prorata.Ruleset
---@param itemID number
---@return number? gp
---@return Prorata.ItemPrice? set when and by whom
function Prices.ItemPrice(ruleset, itemID)
    local set = ruleset.itemPrices and ruleset.itemPrices[itemID]
    if set and set.gp then return set.gp, set end
end

---Whether an item can take the price, nil putting it back to the formula. A ruleset's item price changes with
---Rulesets.SetItemPrice.
---@param itemID any
---@param gp any at least 0
---@return boolean ok
---@return "item"|"amount"? error
function Prices.CheckItemPrice(itemID, gp)
    if type(itemID) ~= "number" or itemID ~= math.floor(itemID) or itemID <= 0 then return false, "item" end
    if gp ~= nil and (type(gp) ~= "number" or gp ~= gp or gp < 0 or gp == math.huge) then return false, "amount" end
    return true
end

---The share of a price an outcome costs: all of it for need, the settings' percentage for off-spec and greed, rounded
---to the settings' decimals.
---@param settings Prorata.PriceSettings
---@param price number
---@param outcome "need"|"offSpec"|"greed"
---@return number
function Prices.ForOutcome(settings, price, outcome)
    if outcome == "offSpec" then return Prices.Round(settings, price * settings.offSpecPercent / 100) end
    if outcome == "greed" then return Prices.Round(settings, price * settings.greedPercent / 100) end
    return price
end

---The share of the price an outcome costs, unrounded: 1 for need, 0.5 for an off-spec at 50%.
---@param settings Prorata.PriceSettings
---@param outcome "need"|"offSpec"|"greed"
---@return number
function Prices.Share(settings, outcome)
    if outcome == "offSpec" then return settings.offSpecPercent / 100 end
    if outcome == "greed" then return settings.greedPercent / 100 end
    return 1
end
