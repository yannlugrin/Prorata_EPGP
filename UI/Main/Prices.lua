local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Main = ns.Main
local Lists = ns.Lists
local Current = ns.Current
local Dialogs = ns.Dialogs
local window = Main.Window

-- The Prices tab: the items whose price is set by hand in a ruleset, in place of the formula's, found by name or ID.
-- A rank that changes the GP formula changes a price, or puts the item back to the formula.

local TOP_Y = -38
local LIST_TOP = -62
local ROW_HEIGHT = 22
local ICON_SIZE = 18
local NAME_LEFT = 6 + ICON_SIZE + 6
local RULESET_DROPDOWN_WIDTH = 200
local SEARCH_WIDTH = 200
local EMPTY_TEXT_WIDTH = 400
-- 99999.99
local GP_LETTERS = 8

-- From right to left.
local COLUMNS = {
    { key = "when", width = 90, label = L["Set on"] },
    { key = "by", width = 140, label = L["Set by"], gap = 12 },
    { key = "formula", width = 80, label = L["Formula"], justify = "RIGHT", gap = 12 },
    { key = "gp", width = 70, label = L["GP"], justify = "RIGHT" },
}
local columnsWidth = Lists.LayOut(COLUMNS)
local columnByKey = {}
for _, column in ipairs(COLUMNS) do columnByKey[column.key] = column end

local panel = CreateFrame("Frame", nil, window)
panel:SetAllPoints()
Main.AddTab(L["Prices"], panel)

---@type string? the ruleset shown, by ID; the one of your session's roster or the chosen roster until one is picked
local chosenRuleset
---@type number? the item chosen, by ID
local selected
---@type string the text searched, lower case
local search = ""

---The ruleset shown, by ID: the one picked, while it exists, else the prices' own (Current.Ruleset).
---@param guild Prorata.Guild
---@return string
local function shownRuleset(guild)
    if chosenRuleset and ns.Rulesets.All(guild)[chosenRuleset] then return chosenRuleset end
    return (select(2, Current.Ruleset(guild)))
end

-- Top bar ----------------------------------------------------------------------------------------

local rulesetLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
rulesetLabel:SetPoint("TOPLEFT", Lists.TOP_BAR_LEFT + 6, TOP_Y)
rulesetLabel:SetText(L["Ruleset"])

panel.RulesetDropdown = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
panel.RulesetDropdown:SetWidth(RULESET_DROPDOWN_WIDTH)
panel.RulesetDropdown:SetPoint("LEFT", rulesetLabel, "RIGHT", 8, 0)
panel.RulesetDropdown:SetupMenu(function(_, root)
    if not ns.data then return end
    local guild = Current.Guild()
    for _, id in ipairs(ns.Rulesets.List(guild)) do
        root:CreateRadio(Current.RulesetName(guild, id), function() return shownRuleset(guild) == id end, function()
            chosenRuleset, selected = id, nil
            panel:Refresh()
        end)
    end
end)
ns.Skin.Apply(function(S) S.Dropdown(panel.RulesetDropdown) end)

panel.Search = CreateFrame("EditBox", nil, panel, "SearchBoxTemplate")
panel.Search:SetSize(SEARCH_WIDTH, 20)
panel.Search:SetPoint("TOPRIGHT", -14, TOP_Y + 10)
panel.Search:SetAutoFocus(false)
panel.Search.Instructions:SetText(L["Search: name or ID"])
panel.Search:HookScript("OnTextChanged", function(self)
    search = self:GetText():lower()
    panel:Refresh()
end)
ns.Skin.Apply(function(S) S.EditBox(panel.Search) end)

-- List -------------------------------------------------------------------------------------------

---An item with its price set by hand.
---@class Prorata.PriceLine
---@field id number the item's ID
---@field gp number
---@field at number? when it was set
---@field by string? by whom, by GUID
---@field name string? the item's name, once the game has it
---@field link string?
---@field icon number|string?
---@field formula number? the formula's price, once the game has the item

---@class Prorata.PriceRow: Button
---@field Icon Texture
---@field Name FontString
---@field GP FontString
---@field Formula FontString
---@field By FontString
---@field When FontString
---@field Selected Texture
---@field GetElementData fun(self): Prorata.PriceLine

local listInset, _, listBox

---@param row Prorata.PriceRow
local function createRow(row)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.Selected = Lists.CreateRowHighlight(row)
    row.Icon = row:CreateTexture(nil, "ARTWORK")
    row.Icon:SetSize(ICON_SIZE, ICON_SIZE)
    row.Icon:SetPoint("LEFT", 6, 0)
    row.Name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.Name:SetPoint("LEFT", NAME_LEFT, 0)
    row.Name:SetPoint("RIGHT", row, "RIGHT", -columnsWidth - 6, 0)
    row.Name:SetJustifyH("LEFT")
    row.Name:SetWordWrap(false)
    for _, key in ipairs({ "GP", "Formula", "By", "When" }) do
        local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Lists.Place(text, row, columnByKey[key:lower()])
        text:SetWordWrap(false)
        row[key] = text
    end
    row:SetScript("OnClick", function(self)
        selected = self:GetElementData().id
        panel:Refresh()
    end)
    row:SetScript("OnEnter", function(self)
        local line = self:GetElementData()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if line.link then GameTooltip:SetHyperlink(line.link) else GameTooltip:SetText(L["Item %d"]:format(line.id), 1, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

---@param row Prorata.PriceRow
---@param line Prorata.PriceLine
local function initRow(row, line)
    if not row.Icon then createRow(row) end
    local guild = Current.Guild()
    row.Icon:SetTexture(line.icon or 134400)
    row.Name:SetText(line.link or L["Item %d"]:format(line.id))
    row.GP:SetText(ns.Prices.Show(line.gp))
    row.Formula:SetText(line.formula and ns.Prices.Show(line.formula) or GRAY_FONT_COLOR:WrapTextInColorCode("-"))
    row.By:SetText(line.by and Lists.ClassColoredName(ns.Characters.Name(guild, line.by), Lists.ClassOf(guild, line.by))
        or "")
    row.When:SetText(line.at and ns.Store.FormatDate(line.at, "noYear") or "")
    row.Selected:SetShown(line.id == selected)
end

listInset, _, listBox = Lists.CreateList(panel, NAME_LEFT, COLUMNS, ROW_HEIGHT, "Button", initRow, L["Item"])
listInset:SetPoint("TOPLEFT", 8, LIST_TOP)
listInset:SetPoint("BOTTOMRIGHT", -6, Lists.FOOTER_SPACE + 8)

panel.EmptyList = listInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
panel.EmptyList:SetPoint("CENTER")
panel.EmptyList:SetWidth(EMPTY_TEXT_WIDTH)

-- Footer -----------------------------------------------------------------------------------------

local footer = Lists.CreateFooter(panel)

panel.Counts = footer.Content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
panel.Counts:SetPoint("LEFT", 10, 0)
panel.Counts:SetJustifyH("LEFT")

---The chosen item's line, while it is listed.
---@type Prorata.PriceLine?
local selectedLine

panel.ResetButton = Lists.CreateButton(footer.Content, L["Back to the formula"])
panel.ResetButton:SetPoint("RIGHT", -6, 0)
panel.ResetButton:SetScript("OnClick", function()
    local line = selectedLine
    if not line or not ns.data then return end
    local guild = Current.Guild()
    ns.Rulesets.SetItemPrice(guild, shownRuleset(guild), line.id, nil, Current.Now(), Current.Player())
    selected = nil
    ns.Changed()
end)

---Asks for an item's price, the one given ready to type over, and sets it in the ruleset shown; the item is chosen.
---@param id number the item's ID
---@param link string?
---@param gp number? the price shown at first
local function askPrice(id, link, gp)
    local data = {
        text = L["%s: its GP price, whatever its use."]:format(link or L["Item %d"]:format(id)),
        acceptText = L["Set price"],
        maxLetters = GP_LETTERS,
        callback = function(text)
            local value = ns.Prices.Parse(text)
            if not value then
                ns.Print(L["Type the GP."])
                return
            end
            local guild = Current.Guild()
            ns.Rulesets.SetItemPrice(guild, shownRuleset(guild), id, value, Current.Now(), Current.Player())
            selected = id
            ns.Changed()
        end,
    }
    StaticPopup_ShowCustomGenericInputBox(data)
    local dialog = StaticPopup_FindVisible("GENERIC_INPUT_BOX", data)
    if dialog and gp then
        dialog:GetEditBox():SetText(ns.Prices.Show(gp))
        dialog:GetEditBox():HighlightText()
    end
end

panel.ChangeButton = Lists.CreateButton(footer.Content, L["Change price"])
panel.ChangeButton:SetPoint("RIGHT", panel.ResetButton, "LEFT", -4, 0)
panel.ChangeButton:SetScript("OnClick", function()
    local line = selectedLine
    if line and ns.data then askPrice(line.id, line.link, line.gp) end
end)

---Asks for the price of a new item, its link given: the formula's ready to type over, or the price it has.
---@param link string
local function askNewPrice(link)
    local id = Current.ItemID(link)
    if not id or not ns.data then return end
    local guild = Current.Guild()
    local ruleset = ns.Rulesets.All(guild)[shownRuleset(guild)]
    local gp = ns.Prices.ItemPrice(ruleset, id)
    local item = not gp and Current.Item(link)
    if item then gp = ns.Prices.Price(ns.Prices.Settings(ruleset), item.ilvl, item.quality, item.slot) end
    askPrice(id, link, gp)
end

---The item typed or shift-clicked for a new price: its link, then its price asked once this popup is gone.
---@param text string
local function takeNewItem(text)
    local link = text:match("|c.-|Hitem:.-|h|r")
    local function ask(found)
        C_Timer.After(0, function() askNewPrice(found) end)
    end
    if link then
        ask(link)
    elseif not Dialogs.LoadItemByID(text, ask) then
        ns.Print(L["Shift-click an item, or type its ID and Enter"])
    end
end

-- The item asked for a new price: the game's input popup, its field wide enough for a long item name, as the game's own
-- friend note popup. Shift-clicking an item, its field having the focus, puts its link there.
local NEW_ITEM_POPUP = "PRORATA_NEW_PRICE_ITEM"
StaticPopupDialogs[NEW_ITEM_POPUP] = {
    text = L["New price: shift-click an item, or type its ID."],
    button1 = L["Next"],
    button2 = CANCEL,
    hasEditBox = 1,
    maxLetters = 255,
    editBoxWidth = 350,
    OnAccept = function(dialog)
        takeNewItem(dialog:GetEditBox():GetText())
    end,
    OnHide = function(dialog)
        dialog:GetEditBox():SetText("")
    end,
    EditBoxOnEnterPressed = function(editBox)
        local dialog = editBox:GetParent()
        if dialog:GetButton1():IsEnabled() then
            takeNewItem(editBox:GetText())
            dialog:Hide()
        end
    end,
    EditBoxOnTextChanged = StaticPopup_StandardNonEmptyTextHandler,
    EditBoxOnEscapePressed = StaticPopup_StandardEditBoxOnEscapePressed,
    hideOnEscape = 1,
    timeout = 0,
    whileDead = 1,
}

panel.NewButton = Lists.CreateButton(footer.Content, L["New price"])
panel.NewButton:SetPoint("RIGHT", panel.ChangeButton, "LEFT", -4, 0)
panel.NewButton:SetScript("OnClick", function()
    if ns.data then StaticPopup_Show(NEW_ITEM_POPUP) end
end)

local function insertLink(text)
    if type(text) ~= "string" or not text:find("|Hitem:", 1, true) then return end
    local dialog = StaticPopup_FindVisible(NEW_ITEM_POPUP)
    local input = dialog and dialog:GetEditBox()
    if input and input:HasFocus() then input:SetText(text) end
end
if ChatFrameUtil and ChatFrameUtil.InsertLink then
    hooksecurefunc(ChatFrameUtil, "InsertLink", insertLink)
elseif ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", insertLink)
end

-- Refresh ----------------------------------------------------------------------------------------

---The ruleset's items with a price set by hand, with what the game knows of them, by name.
---@param ruleset Prorata.Ruleset
---@return Prorata.PriceLine[]
local function linesOf(ruleset)
    local lines, settings = {}, ns.Prices.Settings(ruleset)
    for id, set in pairs(ruleset.itemPrices or {}) do
        if set.gp then
            local name, link, _, _, _, _, _, _, _, icon = C_Item.GetItemInfo(id)
            if not name and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
            local line = { id = id, gp = set.gp, at = set.at, by = set.by, name = name, link = link,
                icon = icon or select(5, C_Item.GetItemInfoInstant(id)) }
            local item = link and Current.Item(link)
            if item then line.formula = ns.Prices.Price(settings, item.ilvl, item.quality, item.slot) end
            lines[#lines + 1] = line
        end
    end
    table.sort(lines, function(a, b)
        local na, nb = (a.name or ""):lower(), (b.name or ""):lower()
        if na ~= nb then return na < nb end
        return a.id < b.id
    end)
    return lines
end

---Whether the line matches the text searched: in its name, or its ID.
---@param line Prorata.PriceLine
---@return boolean
local function matches(line)
    if search == "" then return true end
    if line.name and line.name:lower():find(search, 1, true) then return true end
    return tostring(line.id):find(search, 1, true) ~= nil
end

function panel:Refresh()
    if not ns.data or not self:IsShown() then return end
    local guild = Current.Guild()
    local id = shownRuleset(guild)
    self.RulesetDropdown:SetDefaultText(Current.RulesetName(guild, id))
    self.RulesetDropdown:GenerateMenu()
    local all = linesOf(ns.Rulesets.All(guild)[id])
    local lines = {}
    selectedLine = nil
    for _, line in ipairs(all) do
        if matches(line) then
            lines[#lines + 1] = line
            if line.id == selected then selectedLine = line end
        end
    end
    listBox:SetDataProvider(CreateDataProvider(lines), ScrollBoxConstants.RetainScrollPosition)
    self.EmptyList:SetShown(lines[1] == nil)
    self.EmptyList:SetText(all[1] and L["No item matches the search."]
        or L["No item has its price set by hand in this ruleset. Set one with /prorata item, or in the loot window."])
    self.Counts:SetText(L["%d items with their price set by hand"]:format(#all))
    Lists.SetAllowed(self.NewButton, "config")
    Lists.SetAllowed(self.ChangeButton, "config", selectedLine ~= nil)
    Lists.SetAllowed(self.ResetButton, "config", selectedLine ~= nil)
end

panel:SetScript("OnShow", panel.Refresh)
ns.OnChange(function()
    if panel:IsVisible() then panel:Refresh() end
end)

-- The items' names and icons come as the game loads them: one refresh for a burst.
local refreshing = false
panel:RegisterEvent("GET_ITEM_INFO_RECEIVED")
panel:SetScript("OnEvent", function(self)
    if refreshing or not self:IsVisible() then return end
    refreshing = true
    C_Timer.After(0.2, function()
        refreshing = false
        self:Refresh()
    end)
end)
