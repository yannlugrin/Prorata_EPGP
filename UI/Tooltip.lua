local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Prices = ns.Prices

-- The GP price on item tooltips: the price set by hand, else the formula's and the price for the uses that change it;
-- off-spec and greed when they cost something. From the ruleset of your open session's roster, else of the chosen
-- roster; named when the guild has several.

---@param tooltip GameTooltip
local function addPrice(tooltip)
    if not ns.data or not tooltip.GetItem then return end
    local _, link = tooltip:GetItem()
    local guild = ns.Current.Guild()
    local ruleset, id = ns.Current.Ruleset(guild)
    local price, set = ns.Current.Price(ruleset, link)
    if not price then return end
    -- Whatever the use, a price set by hand; temporary until confirmed.
    local text = ns.Current.FormulaPriceText(ruleset, link)
    if set then
        local _, record = Prices.ItemPrice(ruleset, ns.Current.ItemID(link) or 0)
        text = (record and record.temporary and L["%s GP (temporary price)"] or L["%s GP (set price)"]):format(price)
    end
    if #ns.Rulesets.List(guild) > 1 then
        tooltip:AddLine(L["Prorata (%s): %s"]:format(ns.Current.RulesetName(guild, id), text), NORMAL_FONT_COLOR:GetRGB())
    else
        tooltip:AddLine(L["Prorata: %s"]:format(text), NORMAL_FONT_COLOR:GetRGB())
    end
    local settings = Prices.Settings(ruleset)
    -- The off-spec and greed prices, of the answers open in the ruleset.
    if settings.offSpecPercent > 0 or settings.greedPercent > 0 then
        local offSpec, greed = Prices.ForOutcome(settings, price, "offSpec"), Prices.ForOutcome(settings, price, "greed")
        local line
        if settings.offSpecRoll and settings.greedRoll then
            line = L["Off-spec: %s GP, greed: %s GP"]:format(offSpec, greed)
        elseif settings.offSpecRoll then
            line = L["Off-spec: %s GP"]:format(offSpec)
        elseif settings.greedRoll then
            line = L["Greed: %s GP"]:format(greed)
        end
        if line then tooltip:AddLine(line, HIGHLIGHT_FONT_COLOR:GetRGB()) end
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, addPrice)
end
