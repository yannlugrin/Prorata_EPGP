local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Dialogs = ns.Dialogs
local Prices = ns.Prices

-- The GP formula's page in the game's options: the guild's price settings, changed by the ranks allowed to change the
-- GP prices, read-only for the others. Each value is saved when its field is left.

local page = ns.SettingsPanel.FormulaFrame

-- Where things go, below the page's top: the game's own pages' header, then lines of ROW.
local LEFT, TITLE_Y, DIVIDER_Y = 7, -22, -50
local ROW = 24
local SECTION_GAP = 8
local NUMBER_WIDTH, NUMBER_LETTERS = 56, 9
-- Two columns: a label, then its field.
local COLUMNS = { { label = 16, field = 262 }, { label = 340, field = 572 } }

local function y(row) return DIVIDER_Y - 16 - row * ROW end

-- Header ---------------------------------------------------------------------------------------------------------

page.Title = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
page.Title:SetPoint("TOPLEFT", LEFT, TITLE_Y)
page.Title:SetText(L["GP formula"])

page.Divider = page:CreateTexture(nil, "ARTWORK")
page.Divider:SetAtlas("Options_HorizontalDivider", true)
page.Divider:SetPoint("TOP", 0, DIVIDER_Y)

page.DefaultsButton = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
page.DefaultsButton:SetSize(96, 22)
page.DefaultsButton:SetPoint("TOPRIGHT", -36, -16)
page.DefaultsButton:SetText(L["Defaults"])
page.DefaultsButton:SetScript("OnClick", function()
    StaticPopup_ShowGenericConfirmation(L["Put the whole GP formula back to its defaults, for the whole guild?"], function()
        if not ns.Current.Can("config") then return end
        Prices.ResetSettings(ns.Current.Guild(), ns.Current.Now(), ns.Current.Player())
        ns.Changed()
    end)
end)

-- Shown to the ranks that can't change the formula, in place of the Defaults button.
page.ReadOnly = page:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
page.ReadOnly:SetPoint("TOPRIGHT", -36, -22)
page.ReadOnly:SetText(L["Read-only: your guild rank can't change the GP prices."])

-- Fields ---------------------------------------------------------------------------------------------------------

-- Every field of the page, refreshed together.
local fields = {}

---A number as a field shows it: 48.3, 26, -1.
---@param value number
---@return string
local function showNumber(value)
    if value == math.floor(value) then return ("%d"):format(value) end
    return (("%.3f"):format(value):gsub("0+$", ""))
end

---Shows a tooltip on a field: its label and what it does.
local function addTooltip(control, title, text)
    control:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1, 1, true)
        GameTooltip:AddLine(text, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true)
        GameTooltip:Show()
    end)
    control:HookScript("OnLeave", GameTooltip_Hide)
end

---A section's title, at a row.
---@param text string
---@param row number
local function addSection(text, row)
    local header = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
    header:SetPoint("LEFT", page, "TOPLEFT", LEFT, y(row))
    header:SetText(text)
    return header
end

---A label on a line, its field after it.
---@param text string
---@param x number
---@param row number
---@return FontString
local function addLabel(text, x, row)
    local label = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetPoint("LEFT", page, "TOPLEFT", x, y(row))
    label:SetText(text)
    return label
end

-- Between a label and its field, when the field follows it.
local LABEL_GAP = 10

---A field for a number setting: saved when left or on Enter, back to the saved value on Escape or when refused.
---@param key string the setting, "base", "mods.twoHand"
---@param text string its label
---@param tooltip string what it does
---@param labelX number
---@param fieldX number? right after the label without it
---@param row number
---@param suffix string? after the field, "%"
---@return EditBox
local function addNumber(key, text, tooltip, labelX, fieldX, row, suffix)
    local label = addLabel(text, labelX, row)
    local input = Dialogs.CreateInput(page, NUMBER_WIDTH, NUMBER_LETTERS)
    input:SetJustifyH("RIGHT")
    -- The game's field draws its border left of its frame; a skinned one on it.
    local function place(inset)
        input:ClearAllPoints()
        if fieldX then
            input:SetPoint("LEFT", page, "TOPLEFT", fieldX + inset, y(row))
        else
            input:SetPoint("LEFT", label, "RIGHT", LABEL_GAP + inset, 0)
        end
    end
    place(6)
    ns.Skin.Apply(function() place(0) end)
    if suffix then
        local after = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        after:SetPoint("LEFT", input, "RIGHT", 4, 0)
        after:SetText(suffix)
    end
    addTooltip(input, text, tooltip)

    local function show()
        local value = Prices.Settings(ns.Current.Guild())
        for part in key:gmatch("[^.]+") do value = value[part] end
        input:SetText(showNumber(value))
        input:SetCursorPosition(0)
    end
    local function save()
        if not ns.data or not ns.Current.Can("config") then return show() end
        -- A decimal comma too, as French writes it.
        local value = tonumber((input:GetText():gsub(",", "."):match("^%s*(.-)%s*$")))
        local ok = value ~= nil and Prices.SetSetting(ns.Current.Guild(), key, value, ns.Current.Now(),
            ns.Current.Player())
        if not ok then
            ns.Print(L["%s: not a valid value."]:format(text))
            return show()
        end
        ns.Changed()
    end
    local escaped = false
    input:SetScript("OnEscapePressed", function(self)
        escaped = true
        self:ClearFocus()
    end)
    input:SetScript("OnEditFocusLost", function(self)
        self:HighlightText(0, 0)
        if escaped then
            escaped = false
            show()
        else
            save()
        end
    end)
    input:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)

    fields[#fields + 1] = {
        Refresh = function(_, enabled)
            if not input:HasFocus() then show() end
            input:SetEnabled(enabled)
            input:SetTextColor((enabled and HIGHLIGHT_FONT_COLOR or GRAY_FONT_COLOR):GetRGB())
        end,
    }
    return input
end

-- First, an item's price with these settings ----------------------------------------------------------------------

local previewLabel = addLabel(L["Test an item's GP price"], LEFT, 0)
page.LinkInput = CreateFrame("EditBox", nil, page, "InputBoxInstructionsTemplate")
page.LinkInput:SetSize(240, Dialogs.ROW_HEIGHT)
-- The game's field draws its border left of its frame; a skinned one on it.
page.LinkInput:SetPoint("LEFT", previewLabel, "RIGHT", LABEL_GAP + 6, 0)
page.LinkInput:SetAutoFocus(false)
page.LinkInput.Instructions:SetText(L["Shift-click an item, or type its ID and Enter"])
page.LinkInput:SetScript("OnEscapePressed", page.LinkInput.ClearFocus)
ns.Skin.Apply(function(S)
    S.EditBox(page.LinkInput)
    page.LinkInput:ClearAllPoints()
    page.LinkInput:SetPoint("LEFT", previewLabel, "RIGHT", LABEL_GAP, 0)
end)

page.Preview = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
page.Preview:SetPoint("LEFT", page.LinkInput, "RIGHT", 12, 0)
page.Preview:SetPoint("RIGHT", page, "RIGHT", -16, 0)
page.Preview:SetJustifyH("LEFT")

local previewLink

local function refreshPreview()
    if not ns.data or not previewLink then
        page.Preview:SetText("")
        return
    end
    local text = ns.Current.FormulaPriceText(ns.Current.Guild(), previewLink)
    page.Preview:SetText(text or L["No GP price for this item."])
end

-- The item's own tooltip, on the field: below it, to leave its price in sight.
local function showItemTooltip()
    if not previewLink then return end
    GameTooltip:SetOwner(page.LinkInput, "ANCHOR_BOTTOM")
    GameTooltip:SetHyperlink(previewLink)
    GameTooltip:Show()
end
page.LinkInput:HookScript("OnEnter", showItemTooltip)
page.LinkInput:HookScript("OnLeave", GameTooltip_Hide)

---@param link string?
local function setPreview(link)
    previewLink = link
    if link then
        page.LinkInput:SetText(link)
        -- Its level and slot once the game has them.
        Item:CreateFromItemLink(link):ContinueOnItemLoad(refreshPreview)
    end
    refreshPreview()
    -- Another item under the mouse: its tooltip.
    if page.LinkInput:IsMouseOver() then
        if link then showItemTooltip() else GameTooltip_Hide() end
    end
end

page.LinkInput:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
    Dialogs.LoadItemByID(self:GetText(), setPreview)
end)
-- Hooked: the template's own handler hides its instructions.
page.LinkInput:HookScript("OnTextChanged", function(self, userInput)
    if userInput then setPreview(self:GetText():match("|c.-|Hitem:.-|h|r")) end
end)

-- Shift-clicking an item, the field having the focus, puts its link there.
local function insertLink(text)
    if page:IsVisible() and page.LinkInput:HasFocus() and type(text) == "string" and text:find("|Hitem:", 1, true) then
        page.LinkInput:ClearFocus()
        setPreview(text)
    end
end
if ChatFrameUtil and ChatFrameUtil.InsertLink then
    hooksecurefunc(ChatFrameUtil, "InsertLink", insertLink)
elseif ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", insertLink)
end

-- The formula ----------------------------------------------------------------------------------------------------

local formulaY = 1 + SECTION_GAP / ROW
addSection(L["Formula"], formulaY)
page.Formula = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
page.Formula:SetPoint("LEFT", page, "TOPLEFT", COLUMNS[1].label, y(formulaY + 1))
page.Formula:SetText(L["GP = base × 2^(item level ÷ item level step + quality offset) × slot multiplier"])

addNumber("base", L["Base"], L["The price of an epic of multiplier 1 at item level 0."], COLUMNS[1].label, nil,
    formulaY + 2)
addNumber("ilvlStep", L["Item level step"], L["The item levels that double a price."], 150, nil, formulaY + 2)

local decimalsLabel = addLabel(L["GP decimals"], COLUMNS[2].label, formulaY + 2)
page.Decimals = Dialogs.CreateDropdown(page, 70)
page.Decimals:SetPoint("LEFT", decimalsLabel, "RIGHT", LABEL_GAP, 0)
page.Decimals:SetupMenu(function(_, root)
    for decimals = 0, 2 do
        -- 0, 0.0, 0.00: how a price shows with them.
        root:CreateRadio(("%." .. decimals .. "f"):format(0), function()
            return ns.data ~= nil and Prices.Settings(ns.Current.Guild()).decimals == decimals
        end, function()
            if not ns.Current.Can("config") then return end
            Prices.SetSetting(ns.Current.Guild(), "decimals", decimals, ns.Current.Now(), ns.Current.Player())
            ns.Changed()
        end)
    end
end)
addTooltip(page.Decimals, L["GP decimals"],
    L["The decimals GP prices keep: the formula's price is rounded down to them, an off-spec or greed price to the nearest."])
fields[#fields + 1] = {
    Refresh = function(_, enabled)
        page.Decimals:GenerateMenu()
        page.Decimals:SetEnabled(enabled)
    end,
}

-- Quality offsets ------------------------------------------------------------------------------------------------

addSection(L["Quality offsets"], formulaY + 3 + SECTION_GAP / ROW)
do
    local row = formulaY + 4 + SECTION_GAP / ROW
    -- Four on the line, one each 160 px.
    for quality = 2, 5 do
        local name = _G["ITEM_QUALITY" .. quality .. "_DESC"]
        addNumber("offsets." .. Prices.QUALITY_KEYS[quality], name,
            L["Added to the power of 2: each 1 more doubles the price of the items of this quality."],
            COLUMNS[1].label + (quality - 2) * 160, nil, row)
    end
end

-- Slot multipliers -----------------------------------------------------------------------------------------------

local SLOTS = {
    { "mods.major", L["Head, chest, legs"], 1, 1 },
    { "mods.medium", L["Shoulders, hands, waist, feet, trinkets"], 1, 2 },
    { "mods.minor", L["Neck, back, wrists, fingers, other"], 1, 3,
        L["Neck, back, wrists, fingers, items held in the off-hand, wands, relics."] },
    { "mods.twoHand", L["Two-handers"], 2, 1 },
    { "mods.oneHand", L["One-handers, main-hands"], 2, 2 },
    { "mods.offHandWeapon", L["Off-hand weapons"], 2, 3 },
    { "mods.shield", L["Shields"], 2, 4 },
    { "mods.ranged", L["Ranged weapons"], 2, 5 },
}

local slotsY = formulaY + 5 + 2 * SECTION_GAP / ROW
addSection(L["Slot multipliers"], slotsY)
for _, slot in ipairs(SLOTS) do
    local column = COLUMNS[slot[3]]
    addNumber(slot[1], slot[2], slot[5] or L["The price's multiplier for these items."], column.label, column.field,
        slotsY + slot[4])
end

-- Multipliers by use ----------------------------------------------------------------------------------------------

local usesY = slotsY + 6 + SECTION_GAP / ROW
addSection(L["Multipliers by use"], usesY)

-- Three columns, one per use: its switch, then a multiplier per slot it changes, in place of the slot's. A use turned
-- off pays the slot's price, and nobody is asked about it.
local USE_COLUMNS = { 16, 226, 436 }
local USE_FIELD = 140
local ONE_HANDERS = L["One-handers"]
local USES = {
    { "hunter", L["Hunter"], L["A hunter pays these multipliers in place of the slot's, by class."], {
        { "mods.hunterTwoHand", L["Two-handers"], L["A two-hander used by a hunter."] },
        { "mods.hunterOneHand", ONE_HANDERS, L["A one-hand or main-hand weapon used by a hunter."] },
        { "mods.hunterRanged", L["Ranged weapons"], L["A bow, a gun, a crossbow or a thrown weapon used by a hunter."] },
    } },
    { "tank", L["Tank"], L["A tank pays these multipliers in place of the slot's: by group role, or once ticked."], {
        { "mods.tankOneHand", ONE_HANDERS, L["A one-hand or main-hand weapon used by a tank."] },
        { "mods.tankShield", L["Shields"], L["A shield used by a tank."] },
    } },
    { "offHand", L["Off-hand"], L["A one-hander for the off-hand pays this multiplier in place of the slot's, once ticked."], {
        { "mods.offHandOneHand", ONE_HANDERS,
            L["A one-hand weapon used in the off-hand. A main-hand weapon never goes there; an off-hand weapon has its own multiplier, in the slots."] },
    } },
}
for i, use in ipairs(USES) do
    local key, x = "uses." .. use[1], USE_COLUMNS[i]
    local switch = Dialogs.CreateCheckbox(page, use[2], page, "TOPLEFT", x, y(usesY + 1))
    switch:SetScript("OnClick", function(self)
        if not ns.Current.Can("config") then
            self:SetChecked(not self:GetChecked())
            return
        end
        Prices.SetSetting(ns.Current.Guild(), key, self:GetChecked() == true, ns.Current.Now(), ns.Current.Player())
        ns.Changed()
    end)
    addTooltip(switch, use[2], use[3] .. "\n\n"
        .. L["Unticked, the slot's price for everyone, and nobody is asked about this use."])
    local inputs = {}
    for row, field in ipairs(use[4]) do
        inputs[#inputs + 1] = addNumber(field[1], field[2], field[3], x, x + USE_FIELD, usesY + 1 + row)
    end
    fields[#fields + 1] = {
        Refresh = function(_, enabled)
            local on = ns.data ~= nil and Prices.Settings(ns.Current.Guild()).uses[use[1]]
            switch:SetChecked(on)
            switch:SetEnabled(enabled)
            switch.Text:SetFontObject(enabled and "GameFontHighlight" or "GameFontDisable")
            -- Its multipliers, only with it on.
            for _, input in ipairs(inputs) do
                input:SetEnabled(enabled and on)
                input:SetTextColor(((enabled and on) and HIGHLIGHT_FONT_COLOR or GRAY_FONT_COLOR):GetRGB())
            end
        end,
    }
end

-- Off-spec and greed ---------------------------------------------------------------------------------------------

local outcomesY = usesY + 5 + SECTION_GAP / ROW
addSection(L["Off-spec and greed"], outcomesY)
addNumber("offSpecPercent", L["Off-spec costs"], L["The share of the price an off-spec win costs."],
    COLUMNS[1].label, COLUMNS[1].field, outcomesY + 1, "%")
addNumber("greedPercent", L["Greed costs"], L["The share of the price a greed win costs."],
    COLUMNS[2].label, COLUMNS[2].field, outcomesY + 1, "%")

-- Refresh --------------------------------------------------------------------------------------------------------

local function refresh()
    if not ns.data then return end
    local enabled = ns.Current.Can("config")
    page.DefaultsButton:SetShown(enabled)
    page.ReadOnly:SetShown(not enabled)
    for _, field in ipairs(fields) do field:Refresh(enabled) end
    refreshPreview()
end

page:SetScript("OnShow", refresh)
ns.OnChange(function()
    if page:IsVisible() then refresh() end
end)
