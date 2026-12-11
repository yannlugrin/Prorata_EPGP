local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Prices = ns.Prices

-- The GP price on item tooltips: the price set by hand, else the formula's and the price for the uses that change it;
-- off-spec and greed when they cost something.

---@param tooltip GameTooltip
local function addPrice(tooltip)
    if not ns.data or not tooltip.GetItem then return end
    local _, link = tooltip:GetItem()
    local guild = ns.Current.Guild()
    local price, set = ns.Current.Price(guild, link)
    if not price then return end
    if set then
        -- Whatever the use.
        tooltip:AddLine(L["Prorata: %s GP (set price)"]:format(price), NORMAL_FONT_COLOR:GetRGB())
    else
        tooltip:AddLine(L["Prorata: %s"]:format(ns.Current.FormulaPriceText(guild, link)), NORMAL_FONT_COLOR:GetRGB())
    end
    local settings = Prices.Settings(guild)
    if settings.offSpecPercent > 0 or settings.greedPercent > 0 then
        tooltip:AddLine(L["Off-spec: %s GP, greed: %s GP"]:format(
            math.floor(Prices.ForOutcome(settings, price, "offSpec")),
            math.floor(Prices.ForOutcome(settings, price, "greed"))), HIGHLIGHT_FONT_COLOR:GetRGB())
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, addPrice)
end
