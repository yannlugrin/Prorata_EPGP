local _, ns = ...
---@cast ns Prorata.Namespace

-- Items' GP prices, from epgpweb's formula (http://www.epgpweb.com/help/gearpoints):
-- GP = base × 2^(ilvl / ilvl step + rarity − 4) × slot modifier, rounded down.
-- One price list for the whole guild, shared by its rosters. The formula only: it never calls the game.
---@class Prorata.Prices
local Prices = {}
ns.Prices = Prices

---The guild's price settings; a value not set takes its default.
---@class Prorata.PriceSettings
---@field base number the price of an epic of slot modifier 1 at item level 0; epgpweb's 0.483 × 100
---@field ilvlStep number the item levels that double a price
---@field offSpecPercent number the share of the price an off-spec win costs
---@field greedPercent number the share of the price a greed win costs
---@field mods table<string, number> the slot modifiers, by key of Prices.MOD_KEYS

Prices.DEFAULTS = {
    base = 48.3,
    ilvlStep = 26,
    offSpecPercent = 0,
    greedPercent = 0,
    mods = {
        twoHand = 2,
        oneHand = 1.5,
        major = 1,        -- head, chest, legs
        medium = 0.75,    -- shoulder, hands, waist, feet, trinket
        minor = 0.5,      -- wrist, neck, back, finger, held in off-hand, off-hand weapon, wand, relic
        shield = 0.5,
        ranged = 0.5,     -- bow, gun, crossbow, thrown
        -- A second modifier, by use.
        twoHandAlt = 1,   -- a two-hander used by a hunter (Forever has no two-hander in the off-hand)
        oneHandAlt = 0.5, -- a one-hander used by a hunter, a tank, or as an off-hand; a main-hand one by a hunter or a tank
        shieldTank = 1.5, -- a shield used by a tank
        rangedHunter = 1.5, -- a ranged weapon used by a hunter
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
local EPIC = 4

---How a winner uses the item, for the slots with a second modifier.
---@class Prorata.ItemUse
---@field hunter boolean?
---@field tank boolean?
---@field offHand boolean?

---The guild's price settings, the defaults filling what isn't set.
---@param guild Prorata.Guild
---@return Prorata.PriceSettings
function Prices.Settings(guild)
    local set = guild.priceSettings or {}
    local settings = { mods = {} }
    for key, value in pairs(Prices.DEFAULTS) do
        if key ~= "mods" then settings[key] = set[key] or value end
    end
    for key, value in pairs(Prices.DEFAULTS.mods) do
        settings.mods[key] = set.mods and set.mods[key] or value
    end
    return settings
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

---The slot modifier for this use.
---@param settings Prorata.PriceSettings
---@param slot string
---@param use Prorata.ItemUse?
---@return number
function Prices.Modifier(settings, slot, use)
    local mods = settings.mods
    use = use or {}
    if slot == "twoHand" then
        return use.hunter and mods.twoHandAlt or mods.twoHand
    elseif slot == "oneHand" then
        return (use.offHand or use.hunter or use.tank) and mods.oneHandAlt or mods.oneHand
    elseif slot == "mainHand" then
        -- Never in the off-hand.
        return (use.hunter or use.tank) and mods.oneHandAlt or mods.oneHand
    elseif slot == "offHandWeapon" then
        return mods.oneHandAlt
    elseif slot == "shield" then
        return use.tank and mods.shieldTank or mods.shield
    elseif slot == "ranged" then
        return use.hunter and mods.rangedHunter or mods.ranged
    end
    return mods[slot]
end

---The uses that change the slot's modifier: none, or some of "offHand", "hunter", "tank".
---@param slot string
---@return string[]
function Prices.Uses(slot)
    if slot == "twoHand" then return { "hunter" } end
    if slot == "oneHand" then return { "offHand", "hunter", "tank" } end
    if slot == "mainHand" then return { "hunter", "tank" } end
    if slot == "shield" then return { "tank" } end
    if slot == "ranged" then return { "hunter" } end
    return {}
end

---An item's price, or nil without one (quality below uncommon or above legendary, no slot).
---@param settings Prorata.PriceSettings
---@param ilvl number
---@param quality number the game's item quality
---@param slot string? from Prices.Slot
---@param use Prorata.ItemUse?
---@return number? gp whole
function Prices.Price(settings, ilvl, quality, slot, use)
    if not slot or quality < LOWEST_QUALITY or quality > HIGHEST_QUALITY then return nil end
    local gp = settings.base * 2 ^ (ilvl / settings.ilvlStep + quality - EPIC) * Prices.Modifier(settings, slot, use)
    return math.floor(gp + 1e-9)
end

---A price set by hand for an item, in place of the formula's, whatever its use. Without gp, set back to the formula:
---when and by whom are kept, so that the change can be shared.
---@class Prorata.ItemPrice
---@field gp number?
---@field at number
---@field by string GUID

---The price set for the item, if any.
---@param guild Prorata.Guild
---@param itemID number
---@return number? gp
---@return Prorata.ItemPrice? set when and by whom
function Prices.ItemPrice(guild, itemID)
    local set = guild.itemPrices and guild.itemPrices[itemID]
    if set and set.gp then return set.gp, set end
end

---Sets an item's price, or puts it back to the formula without one.
---@param guild Prorata.Guild
---@param itemID number
---@param gp number? at least 0
---@param now number
---@param author string
---@return boolean ok
---@return "item"|"amount"? error
function Prices.SetItemPrice(guild, itemID, gp, now, author)
    if type(itemID) ~= "number" then return false, "item" end
    if gp ~= nil and (type(gp) ~= "number" or gp ~= gp or gp < 0 or gp == math.huge) then return false, "amount" end
    guild.itemPrices = guild.itemPrices or {}
    guild.itemPrices[itemID] = { gp = gp, at = now, by = author }
    return true
end

---The share of a price an outcome costs: all of it for need, the settings' percentage for off-spec and greed.
---@param settings Prorata.PriceSettings
---@param price number
---@param outcome "need"|"offSpec"|"greed"
---@return number
function Prices.ForOutcome(settings, price, outcome)
    if outcome == "offSpec" then return price * settings.offSpecPercent / 100 end
    if outcome == "greed" then return price * settings.greedPercent / 100 end
    return price
end
