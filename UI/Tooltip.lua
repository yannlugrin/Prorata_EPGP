local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Prices = ns.Prices

local issecretvalue = issecretvalue or function() return false end

-- The GP price on item tooltips: the guild's price, the price for the uses that change it, off-spec and greed when
-- they cost something.

-- The price line of the slots whose price changes with the use: the price, then the one for those uses in brackets.
local USE_LINES = {
    twoHand = L["Prorata: %s GP (hunter: %s)"],
    oneHand = L["Prorata: %s GP (hunter, tank or off-hand: %s)"],
    mainHand = L["Prorata: %s GP (hunter or tank: %s)"],
    shield = L["Prorata: %s GP (tank: %s)"],
    ranged = L["Prorata: %s GP (hunter: %s)"],
}

---@param tooltip GameTooltip
local function addPrice(tooltip)
    if not ns.data or not tooltip.GetItem then return end
    local _, link = tooltip:GetItem()
    if not link or issecretvalue(link) then return end
    local _, _, quality, _, _, _, _, _, equipLoc, _, _, classID, subclassID = C_Item.GetItemInfo(link)
    if not quality then return end
    local slot = Prices.Slot(equipLoc, classID, subclassID)
    local ilvl = C_Item.GetDetailedItemLevelInfo(link)
    if not slot or not ilvl then return end
    local settings = Prices.Settings(ns.Current.Guild())
    local price = Prices.Price(settings, ilvl, quality, slot)
    if not price then return end

    local uses = Prices.Uses(slot)
    if uses[1] then
        local use = {}
        for _, key in ipairs(uses) do use[key] = true end
        tooltip:AddLine(USE_LINES[slot]:format(price, Prices.Price(settings, ilvl, quality, slot, use)),
            NORMAL_FONT_COLOR:GetRGB())
    else
        tooltip:AddLine(L["Prorata: %s GP"]:format(price), NORMAL_FONT_COLOR:GetRGB())
    end
    if settings.offSpecPercent > 0 or settings.greedPercent > 0 then
        tooltip:AddLine(L["Off-spec: %s GP, greed: %s GP"]:format(
            math.floor(Prices.ForOutcome(settings, price, "offSpec")),
            math.floor(Prices.ForOutcome(settings, price, "greed"))), HIGHLIGHT_FONT_COLOR:GetRGB())
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, addPrice)
end
