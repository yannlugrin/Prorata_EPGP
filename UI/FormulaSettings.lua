local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Dialogs = ns.Dialogs
local Prices = ns.Prices

-- The GP formula's page in the game's options: a ruleset's price settings, changed by the ranks allowed to change the
-- GP prices, read-only for the others; the rulesets made, renamed, deleted. Each value is saved when its field is left.

local page = ns.SettingsPanel.FormulaFrame

-- The header, as the game's own pages have it, with the ruleset's line and the item test under the title; then the
-- body, which scrolls, in lines of ROW, a gap before each section.
local LEFT, TITLE_Y = 7, -22
local RULESET_Y, TEST_Y, DIVIDER_Y = -68, -100, -122
local ROW = 28
local GAP = 20 / ROW
local BODY_WIDTH = 630
local NUMBER_WIDTH, NUMBER_LETTERS = 56, 9
-- Two columns: a label, then its field.
local COLUMNS = { { label = 16, field = 262 }, { label = 340, field = 560 } }

---A line's middle, below the body's top.
---@param row number
---@return number
local function y(row) return -16 - row * ROW end

---@type string? the ID of the ruleset the page shows and changes; the current roster's when first shown
local shownId

---The ruleset the page shows: the default one once the one shown is gone.
---@return Prorata.Ruleset
local function shownRuleset()
    local ruleset, id = ns.Rulesets.Get(ns.Current.Guild(), shownId)
    shownId = id
    return ruleset
end

---Changes a price setting of the ruleset shown, or puts it back to its default without a value.
---@param key string
---@param value any
---@return boolean ok
local function setSetting(key, value)
    shownRuleset()
    return (ns.Rulesets.SetPriceSetting(ns.Current.Guild(), shownId --[[@as string]], key, value, ns.Current.Now(),
        ns.Current.Player()))
end

-- Refreshes the whole page; set at the end.
local refresh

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
    local name = ns.Current.RulesetName(ns.Current.Guild(), shownId)
    StaticPopup_ShowGenericConfirmation((L["Put the GP formula of the ruleset %s back to its defaults?"]:format(name)
        :gsub("%%", "%%%%")), function()
        if not ns.Current.Can("config") then return end
        shownRuleset()
        ns.Rulesets.ResetPriceSettings(ns.Current.Guild(), shownId --[[@as string]], ns.Current.Now(), ns.Current.Player())
        ns.Changed()
    end)
end)

-- Shown to the ranks that can't change the formula, in place of the Defaults button.
page.ReadOnly = page:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
page.ReadOnly:SetPoint("TOPRIGHT", -36, -22)
page.ReadOnly:SetText(L["Read-only: your guild rank can't change the GP prices."])

-- The body: it scrolls, its bar shown only when needed ------------------------------------------------------------

page.ScrollBox = CreateFrame("Frame", nil, page, "WowScrollBox")
page.ScrollBox:SetPoint("TOPLEFT", 0, DIVIDER_Y - 6)
page.ScrollBox:SetPoint("BOTTOMRIGHT", -24, 0)
page.ScrollBar = CreateFrame("EventFrame", nil, page, "MinimalScrollBar")
page.ScrollBar:SetPoint("TOPLEFT", page.ScrollBox, "TOPRIGHT", 6, 0)
page.ScrollBar:SetPoint("BOTTOMLEFT", page.ScrollBox, "BOTTOMRIGHT", 6, 0)
-- What scrolls: its height set once everything is on it.
local body = CreateFrame("Frame", nil, page.ScrollBox)
body.scrollable = true
body:SetWidth(BODY_WIDTH)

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
    local header = body:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
    header:SetPoint("LEFT", body, "TOPLEFT", LEFT, y(row))
    header:SetText(text)
    return header
end

---A label on a line, its field after it.
---@param text string
---@param x number
---@param row number
---@return FontString
local function addLabel(text, x, row)
    local label = body:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetPoint("LEFT", body, "TOPLEFT", x, y(row))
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
    local input = Dialogs.CreateInput(body, NUMBER_WIDTH, NUMBER_LETTERS)
    Dialogs.AlignRight(input)
    -- The game's field draws its border left of its frame; a skinned one on it.
    local function place(inset)
        input:ClearAllPoints()
        if fieldX then
            input:SetPoint("LEFT", body, "TOPLEFT", fieldX + inset, y(row))
        else
            input:SetPoint("LEFT", label, "RIGHT", LABEL_GAP + inset, 0)
        end
    end
    place(6)
    ns.Skin.Apply(function() place(0) end)
    if suffix then
        local after = body:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        after:SetPoint("LEFT", input, "RIGHT", 4, 0)
        after:SetText(suffix)
    end
    addTooltip(input, text, tooltip)

    local function show()
        local value = Prices.Settings(shownRuleset())
        for part in key:gmatch("[^.]+") do value = value[part] end
        input:SetText(showNumber(value))
        input:SetCursorPosition(0)
    end
    local function save()
        if not ns.data or not ns.Current.Can("config") then return show() end
        -- A decimal comma too, as French writes it.
        local value = tonumber((input:GetText():gsub(",", "."):match("^%s*(.-)%s*$")))
        local ok = value ~= nil and setSetting(key, value)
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

-- The rulesets: the one shown, a new one, its name, its deletion -------------------------------------------------

---A label of the header, under the title.
---@param text string
---@param offset number its middle, below the page's top
---@return FontString
local function addHeaderLabel(text, offset)
    local label = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetPoint("LEFT", page, "TOPLEFT", LEFT, offset)
    label:SetText(text)
    return label
end

local rulesetLabel = addHeaderLabel(L["Ruleset"], RULESET_Y)
page.Ruleset = Dialogs.CreateDropdown(page, 180)
page.Ruleset:SetPoint("LEFT", rulesetLabel, "RIGHT", LABEL_GAP, 0)
page.Ruleset:SetupMenu(function(_, root)
    if not ns.data then return end
    local guild = ns.Current.Guild()
    for _, id in ipairs(ns.Rulesets.List(guild)) do
        local name = ns.Current.RulesetName(guild, id)
        -- Renamed, the default one still says it is.
        if id == ns.Rulesets.DEFAULT and name:lower() ~= L["Default"]:lower() then name = L["%s (default)"]:format(name) end
        root:CreateRadio(name, function() return id == shownId end, function()
            shownId = id
            refresh()
        end)
    end
end)

---The rosters that use the ruleset shown, as text.
---@return string
local function usedByText()
    local guild, names = ns.Current.Guild(), {}
    for _, roster in ipairs(ns.Rulesets.UsedBy(guild, shownId)) do names[#names + 1] = guild.rosters[roster].name end
    return #names > 0 and L["Used by: %s."]:format(table.concat(names, ", ")) or L["No roster uses it."]
end

page.Ruleset:HookScript("OnEnter", function(self)
    if not ns.data then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(L["Ruleset"], 1, 1, 1, 1, true)
    GameTooltip:AddLine(L["Its GP formula and its prices set by hand, for the rosters that use it: /prorata roster ruleset <name> chooses a roster's."],
        NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true)
    GameTooltip:AddLine(usedByText(), HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b, true)
    GameTooltip:Show()
end)
page.Ruleset:HookScript("OnLeave", GameTooltip_Hide)

local RULESET_ERRORS = {
    name = L["A ruleset name has 1 to 40 characters."],
    taken = L["Another ruleset already has this name."],
}

---A small button of the game's look, its width from its text.
local function smallButton(text, x)
    local button = ns.Lists.CreateButton(page, text)
    button:SetWidth(button:GetTextWidth() + 24)
    button:SetPoint("LEFT", page.Ruleset, "RIGHT", x, 0)
    return button
end

page.NewRuleset = smallButton(L["New"], 8)
page.NewRuleset:SetScript("OnClick", function()
    Dialogs.AskName(L["The new ruleset's name, with the default formula:"], nil, L["Create"], function(name)
        if not ns.Current.Can("config") then return end
        local id, err = ns.Rulesets.Create(ns.Current.Guild(), name, L["Default"], ns.Current.Now(), ns.Current.Player())
        if not id then
            ns.Print(RULESET_ERRORS[err])
            return
        end
        shownId = id
        ns.Changed()
    end)
end)

page.RenameRuleset = smallButton(L["Rename"], 0)
page.RenameRuleset:SetPoint("LEFT", page.NewRuleset, "RIGHT", 4, 0)
page.RenameRuleset:SetScript("OnClick", function()
    local guild = ns.Current.Guild()
    Dialogs.AskName(L["The ruleset %s's new name:"], ns.Current.RulesetName(guild, shownId), L["Rename"], function(name)
        if not ns.Current.Can("config") then return end
        local ok, err = ns.Rulesets.Rename(guild, shownId, name, L["Default"], ns.Current.Now(), ns.Current.Player())
        if not ok then ns.Print(RULESET_ERRORS[err] or L["No such ruleset."]) end
        ns.Changed()
    end)
end)

page.DeleteRuleset = smallButton(L["Delete"], 0)
page.DeleteRuleset:SetPoint("LEFT", page.RenameRuleset, "RIGHT", 4, 0)
-- Its tooltip says why it can't, greyed.
page.DeleteRuleset:SetMotionScriptsWhileDisabled(true)
page.DeleteRuleset:SetScript("OnClick", function()
    local guild = ns.Current.Guild()
    local id, name = shownId, ns.Current.RulesetName(guild, shownId)
    StaticPopup_ShowGenericConfirmation((L["Delete the ruleset %s, with its formula and its prices set by hand? It can't be undone."]
        :format(name):gsub("%%", "%%%%")), function()
        if not ns.Current.Can("config") or not ns.Rulesets.Delete(guild, id, ns.Current.Now(), ns.Current.Player()) then
            return
        end
        shownId = nil
        ns.Changed()
    end)
end)
page.DeleteRuleset:SetScript("OnEnter", function(self)
    if not ns.data then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(L["Delete"], 1, 1, 1, 1, true)
    local text = L["Deletes this ruleset, with its formula and its prices set by hand."]
    if shownId == ns.Rulesets.DEFAULT then
        text = L["The default ruleset can't be deleted."]
    elseif #ns.Rulesets.UsedBy(ns.Current.Guild(), shownId) > 0 then
        text = L["Give its rosters another ruleset first."] .. " " .. usedByText()
    end
    GameTooltip:AddLine(text, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true)
    GameTooltip:Show()
end)
page.DeleteRuleset:SetScript("OnLeave", GameTooltip_Hide)

fields[#fields + 1] = {
    Refresh = function(_, enabled)
        page.Ruleset:GenerateMenu()
        page.NewRuleset:SetShown(enabled)
        page.RenameRuleset:SetShown(enabled)
        page.DeleteRuleset:SetShown(enabled)
        page.DeleteRuleset:SetEnabled(shownId ~= ns.Rulesets.DEFAULT
            and #ns.Rulesets.UsedBy(ns.Current.Guild(), shownId) == 0)
    end,
}

-- An item's price with the ruleset shown -------------------------------------------------------------------------

local previewLabel = addHeaderLabel(L["Test an item's GP price"], TEST_Y)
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
    local text = ns.Current.FormulaPriceText(shownRuleset(), previewLink)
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

local formulaY = 0
addSection(L["Formula"], formulaY)
page.Formula = body:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
page.Formula:SetPoint("LEFT", body, "TOPLEFT", COLUMNS[1].label, y(formulaY + 1))
page.Formula:SetText(L["GP = base × 2^(item level ÷ item level step + quality offset) × slot multiplier"])

addNumber("base", L["Base"], L["The price of an epic of multiplier 1 at item level 0."], COLUMNS[1].label, nil,
    formulaY + 2)
addNumber("ilvlStep", L["Item level step"], L["The item levels that double a price."], 150, nil, formulaY + 2)

local decimalsLabel = addLabel(L["GP decimals"], COLUMNS[2].label, formulaY + 2)
page.Decimals = Dialogs.CreateDropdown(body, 70)
page.Decimals:SetPoint("LEFT", decimalsLabel, "RIGHT", LABEL_GAP, 0)
page.Decimals:SetupMenu(function(_, root)
    for decimals = 0, 2 do
        -- 0, 0.0, 0.00: how a price shows with them.
        root:CreateRadio(("%." .. decimals .. "f"):format(0), function()
            return ns.data ~= nil and Prices.Settings(shownRuleset()).decimals == decimals
        end, function()
            if not ns.Current.Can("config") then return end
            setSetting("decimals", decimals)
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

local offsetsY = formulaY + 3 + GAP
addSection(L["Quality offsets"], offsetsY)
do
    local row = offsetsY + 1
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

local slotsY = offsetsY + 2 + GAP
addSection(L["Slot multipliers"], slotsY)
for _, slot in ipairs(SLOTS) do
    local column = COLUMNS[slot[3]]
    addNumber(slot[1], slot[2], slot[5] or L["The price's multiplier for these items."], column.label, column.field,
        slotsY + slot[4])
end

-- Multipliers by use ----------------------------------------------------------------------------------------------

local usesY = slotsY + 6 + GAP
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
    local switch = Dialogs.CreateCheckbox(body, use[2], body, "TOPLEFT", x, y(usesY + 1))
    switch:SetScript("OnClick", function(self)
        if not ns.Current.Can("config") then
            self:SetChecked(not self:GetChecked())
            return
        end
        setSetting(key, self:GetChecked() == true)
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
            local on = ns.data ~= nil and Prices.Settings(shownRuleset()).uses[use[1]]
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

local outcomesY = usesY + 5 + GAP
addSection(L["Off-spec and greed"], outcomesY)
-- A column each: its switch, then its share of the price, only with it on.
local OUTCOME_SWITCHES = {
    { "offSpecRoll", "offSpecPercent", L["Off-spec rolls"], L["The players can answer off-spec to an item sent."],
        L["Off-spec costs"], L["The share of the price an off-spec win costs."] },
    { "greedRoll", "greedPercent", L["Greed rolls"], L["The players can answer greed to an item sent."],
        L["Greed costs"], L["The share of the price a greed win costs."] },
}
for i, outcome in ipairs(OUTCOME_SWITCHES) do
    local column = COLUMNS[i]
    local switch = Dialogs.CreateCheckbox(body, outcome[3], body, "TOPLEFT", column.label, y(outcomesY + 1))
    switch:SetScript("OnClick", function(self)
        if not ns.Current.Can("config") then
            self:SetChecked(not self:GetChecked())
            return
        end
        setSetting(outcome[1], self:GetChecked() == true)
        ns.Changed()
    end)
    addTooltip(switch, outcome[3], outcome[4] .. "\n\n"
        .. L["Unticked, its button is gone, and the master looter can't choose it either."])
    local input = addNumber(outcome[2], outcome[5], outcome[6], column.label, column.field, outcomesY + 2, "%")
    fields[#fields + 1] = {
        Refresh = function(_, enabled)
            local on = ns.data ~= nil and Prices.Settings(shownRuleset())[outcome[1]]
            switch:SetChecked(on)
            switch:SetEnabled(enabled)
            switch.Text:SetFontObject(enabled and "GameFontHighlight" or "GameFontDisable")
            input:SetEnabled(enabled and on)
            input:SetTextColor(((enabled and on) and HIGHLIGHT_FONT_COLOR or GRAY_FONT_COLOR):GetRGB())
        end,
    }
end

-- Disenchant ----------------------------------------------------------------------------------------------------

local disenchantY = outcomesY + 2 + GAP
addSection(L["Disenchant"], disenchantY)
local disenchantLabel = addLabel(L["Disenchant automatically"], COLUMNS[1].label, disenchantY + 1)
page.Disenchant = Dialogs.CreateDropdown(body, 200)
page.Disenchant:SetPoint("LEFT", disenchantLabel, "RIGHT", LABEL_GAP, 0)
page.Disenchant:SetupMenu(function(_, root)
    -- Off, then a quality and those below it, by the game's names.
    for _, quality in ipairs({ 0, 2, 3, 4 }) do
        local text = quality == 0 and L["Off"] or L["%s and below"]:format(_G["ITEM_QUALITY" .. quality .. "_DESC"])
        root:CreateRadio(text, function()
            return ns.data ~= nil and Prices.Settings(shownRuleset()).disenchantQuality == quality
        end, function()
            if not ns.Current.Can("config") then return end
            setSetting("disenchantQuality", quality)
            ns.Changed()
        end)
    end
end)
addTooltip(page.Disenchant, L["Disenchant automatically"],
    L["Armor and weapons of this quality or below go to the raid's disenchanter as they drop. An item set otherwise in the loot window keeps its choice."])
fields[#fields + 1] = {
    Refresh = function(_, enabled)
        page.Disenchant:GenerateMenu()
        page.Disenchant:SetEnabled(enabled)
    end,
}

-- The body's height, down to its last line; then it scrolls.
body:SetHeight(-y(disenchantY + 1) + ROW)
local view = CreateScrollBoxLinearView()
-- A line per notch of the wheel.
view:SetPanExtent(ROW)
ScrollUtil.InitScrollBoxWithScrollBar(page.ScrollBox, page.ScrollBar, view)
ScrollUtil.AddManagedScrollBarVisibilityBehavior(page.ScrollBox, page.ScrollBar)
ns.Skin.Apply(function(S) S.ScrollBar(page.ScrollBar) end)

-- Refresh --------------------------------------------------------------------------------------------------------

refresh = function()
    if not ns.data then return end
    -- The one shown, the default one once it is gone.
    shownRuleset()
    local enabled = ns.Current.Can("config")
    page.DefaultsButton:SetShown(enabled)
    page.ReadOnly:SetShown(not enabled)
    for _, field in ipairs(fields) do field:Refresh(enabled) end
    refreshPreview()
end

page:SetScript("OnShow", function()
    if not ns.data then return end
    -- First shown: the ruleset of your session's roster, else of the chosen roster.
    if not shownId then shownId = select(2, ns.Current.Ruleset(ns.Current.Guild())) end
    refresh()
end)
ns.OnChange(function()
    if page:IsVisible() then refresh() end
end)
