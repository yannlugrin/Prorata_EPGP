local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Main = ns.Main
local Lists = ns.Lists
local Current = ns.Current
local Dialogs = ns.Dialogs
local window = Main.Window

-- The Prices tab: the items whose price is set by hand in a ruleset, in place of the formula's, found by name or ID,
-- the temporary ones marked, shown to every player, with Check other items' prices for any other. A rank that changes
-- the GP formula changes a price, confirms a temporary one, or puts the
-- item back to the formula; the awards at a temporary price follow it.

local TOP_Y = -38
local LIST_TOP = -62
local ROW_HEIGHT = 22
local ICON_SIZE = 18
local NAME_LEFT = 6 + ICON_SIZE + 6
local SEARCH_WIDTH = 200
local EMPTY_TEXT_WIDTH = 400
-- 99999.99
local GP_LETTERS = 8
-- A temporary price, and its awards.
local TEMPORARY_COLOR = CreateColor(1, 0.5, 0.25)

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

---@class Prorata.PricesTab: Frame
local panel = CreateFrame("Frame", nil, window)
panel:SetAllPoints()
Main.AddTab(L["Prices"], panel)
ns.PricesTab = panel

---@type string? the ruleset shown by the Audit tab, by ID, while no active roster uses it, until the roster changes
local chosenRuleset
---@type string? the roster chosen when the Audit tab showed that ruleset
local chosenFor
---@type number? the item chosen, by ID
local selected
---@type string the text searched, lower case
local search = ""

---The ruleset shown, by ID: the chosen roster's, as the other tabs show the chosen roster; the Audit tab's while no
---active roster uses it.
---@param guild Prorata.Guild
---@return string
local function shownRuleset(guild)
    if chosenRuleset and chosenFor == Current.Roster() and ns.Rulesets.All(guild)[chosenRuleset] then
        return chosenRuleset
    end
    chosenRuleset = nil
    return (select(2, ns.Rulesets.OfRoster(guild, Current.Roster())))
end

-- Top bar ----------------------------------------------------------------------------------------

-- The roster the other tabs use too, and its ruleset.
panel.RosterDropdown = Lists.CreateRosterDropdown(panel, Current.Roster, function(id)
    Current.SetRoster(id)
    selected = nil
    ns.Changed()
end)

panel.RulesetText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
panel.RulesetText:SetPoint("LEFT", panel.RosterDropdown, "RIGHT", 16, 0)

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
---@field temporary boolean? a temporary price, to confirm
---@field awards integer its awards at a temporary price, not confirmed yet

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
---Opens an item's menu: change its price, confirm a temporary one, or put it back to the formula.
---@type fun(row: Frame, line: Prorata.PriceLine)
local openMenu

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
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        local line = self:GetElementData()
        if button == "LeftButton" and line.link and HandleModifiedItemClick(line.link) then return end
        selected = line.id
        panel:Refresh()
        if button == "RightButton" and Current.Can("config") then openMenu(self, line) end
    end)
    row:SetScript("OnEnter", function(self)
        local line = self:GetElementData()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if line.link then GameTooltip:SetHyperlink(line.link) else GameTooltip:SetText(L["Item %d"]:format(line.id), 1, 1, 1, 1, true) end
        if line.temporary or line.awards > 0 then
            GameTooltip:AddLine(" ")
            if line.temporary then GameTooltip:AddLine(L["Temporary price: confirm it once you are sure."], 1, 0.5, 0.25, true) end
            if line.awards > 0 then
                GameTooltip:AddLine(L["%d awards at a temporary price follow it."]:format(line.awards), 1, 0.5, 0.25, true)
            end
        end
        if Current.Can("config") then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Right-click: change the price, confirm it, or put the item back to the formula."], 1, 1, 1,
                true)
        end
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
    local name = line.link or L["Item %d"]:format(line.id)
    if line.temporary then name = ("%s  %s"):format(name, TEMPORARY_COLOR:WrapTextInColorCode(L["temporary"])) end
    row.Name:SetText(name)
    row.GP:SetText(line.temporary and TEMPORARY_COLOR:WrapTextInColorCode(ns.Prices.Show(line.gp))
        or ns.Prices.Show(line.gp))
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

---Puts an item back to the formula: its price set by hand removed.
---@param line Prorata.PriceLine
local function resetPrice(line)
    if not ns.data then return end
    local guild = Current.Guild()
    Current.SetItemPrice(guild, shownRuleset(guild), line.id, nil)
    selected = nil
    ns.Changed()
end

-- Setting a price that brings awards at a temporary price to it: those changes, to confirm.
local FIX_POPUP = "PRORATA_FIX_TEMPORARY_AWARDS"
StaticPopupDialogs[FIX_POPUP] = {
    text = "%s",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, apply) apply() end,
    hideOnEscape = 1,
    timeout = 0,
    whileDead = 1,
}

---Sets an item's price in the ruleset shown, temporary or not; its awards at a temporary price, when you can amend
---them, are listed with their new GP first, to confirm.
---@param id number
---@param link string?
---@param value number
---@param temporary boolean?
local function setPrice(id, link, value, temporary)
    local guild = Current.Guild()
    local rulesetId = shownRuleset(guild)
    local ruleset = ns.Rulesets.All(guild)[rulesetId]
    local function apply()
        local _, fixed = Current.SetItemPrice(guild, rulesetId, id, value, temporary)
        local item = link or L["Item %d"]:format(id)
        ns.Print((temporary and L["%s: temporary price set to %s GP, whatever its use."]
            or L["%s: price set to %s GP, whatever its use."]):format(item, ns.Prices.Show(value)))
        if fixed > 0 then ns.Print(L["Awards at a temporary price brought to it: %d."]:format(fixed)) end
        selected = id
        ns.Changed()
    end
    local awards = Current.Can("epgp") and ns.Rulesets.TemporaryAwards(guild, rulesetId, id) or {}
    if not awards[1] then return apply() end
    local settings = ns.Prices.Settings(ruleset)
    local lines = { (temporary and L["%s: temporary price of %s GP. Its awards at a temporary price get:"]
        or L["%s: price of %s GP, confirmed. Its awards at a temporary price get:"]):format(link or L["Item %d"]:format(id),
        ns.Prices.Show(value)) }
    for _, award in ipairs(awards) do
        lines[#lines + 1] = L["%s, %s: %s → %s GP"]:format(ns.Characters.Name(guild, award.player),
            Dialogs.OUTCOME_TEXTS[award.outcome] or award.outcome, ns.Prices.Show(award.amount),
            ns.Prices.Show(ns.Prices.ForOutcome(settings, value, award.outcome)))
    end
    StaticPopup_Show(FIX_POPUP, table.concat(lines, "\n"), nil, apply)
end

---Asks for an item's price, the one given ready to type over, and sets it in the ruleset shown, temporary or not; the
---item is chosen.
---@param id number the item's ID
---@param link string?
---@param gp number? the price shown at first
---@param temporary boolean? kept temporary
---@param confirming boolean? a temporary price confirmed
local function askPrice(id, link, gp, temporary, confirming)
    local item = link or L["Item %d"]:format(id)
    local data = {
        text = (confirming and L["%s: its confirmed GP price, whatever its use."]
            or temporary and L["%s: its temporary GP price, whatever its use."]
            or L["%s: its GP price, whatever its use."]):format(item),
        acceptText = confirming and L["Confirm price"] or L["Set price"],
        maxLetters = GP_LETTERS,
        callback = function(text)
            local value = ns.Prices.Parse(text)
            if not value then
                ns.Print(L["Type the GP."])
                return
            end
            -- Once this popup is gone.
            C_Timer.After(0, function() setPrice(id, link, value, temporary) end)
        end,
    }
    StaticPopup_ShowCustomGenericInputBox(data)
    local dialog = StaticPopup_FindVisible("GENERIC_INPUT_BOX", data)
    if dialog and gp then
        dialog:GetEditBox():SetText(ns.Prices.Show(gp))
        dialog:GetEditBox():HighlightText()
    end
end

openMenu = function(row, line)
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateTitle(line.link or L["Item %d"]:format(line.id))
        root:CreateButton(L["Change price"], function() askPrice(line.id, line.link, line.gp, line.temporary) end)
        if line.temporary then
            root:CreateButton(L["Confirm price"], function() askPrice(line.id, line.link, line.gp, false, true) end)
        end
        root:CreateButton(L["Back to the formula"], function() resetPrice(line) end)
    end)
end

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
panel.NewButton:SetPoint("RIGHT", -6, 0)
panel.NewButton:SetScript("OnClick", function()
    if ns.data then StaticPopup_Show(NEW_ITEM_POPUP) end
end)

-- Any item's price in the chosen roster's ruleset, without changing it.
panel.CheckButton = Lists.CreateButton(footer.Content, L["Check other items' prices"])
panel.CheckButton:SetPoint("RIGHT", panel.NewButton, "LEFT", -4, 0)
panel.CheckButton:SetScript("OnClick", function() ns.PriceCheckDialog.Open() end)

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

---The ruleset's items with a price set by hand, with what the game knows of them and their awards at a temporary
---price, by name.
---@param guild Prorata.Guild
---@param rulesetId string
---@return Prorata.PriceLine[]
local function linesOf(guild, rulesetId)
    local ruleset = ns.Rulesets.All(guild)[rulesetId]
    local lines, settings = {}, ns.Prices.Settings(ruleset)
    local awards = {}
    for _, award in ipairs(ns.Rulesets.TemporaryAwards(guild, rulesetId)) do
        awards[award.itemID] = (awards[award.itemID] or 0) + 1
    end
    for id, set in pairs(ruleset.itemPrices or {}) do
        if set.gp then
            local name, link, _, _, _, _, _, _, _, icon = C_Item.GetItemInfo(id)
            if not name and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
            local line = { id = id, gp = set.gp, at = set.at, by = set.by, name = name, link = link,
                icon = icon or select(5, C_Item.GetItemInfoInstant(id)), temporary = set.temporary,
                awards = awards[id] or 0 }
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
    self.RosterDropdown:GenerateMenu()
    self.RulesetText:SetText(L["Ruleset: %s"]:format(Current.RulesetName(guild, id)))
    local all = linesOf(guild, id)
    local lines = {}
    for _, line in ipairs(all) do
        if matches(line) then lines[#lines + 1] = line end
    end
    listBox:SetDataProvider(CreateDataProvider(lines), ScrollBoxConstants.RetainScrollPosition)
    self.EmptyList:SetShown(lines[1] == nil)
    self.EmptyList:SetText(all[1] and L["No item matches the search."]
        or Current.Can("config")
        and L["No item has its price set by hand in this ruleset. Set one with /prorata item, or in the loot window."]
        or L["No item has its price set by hand in this ruleset: the formula prices them. Check an item's price with the button below."])
    local temporary = 0
    for _, line in ipairs(all) do
        if line.temporary then temporary = temporary + 1 end
    end
    self.Counts:SetText(temporary > 0
        and L["%d items with their price set by hand, %d temporary"]:format(#all, temporary)
        or L["%d items with their price set by hand"]:format(#all))
    Lists.SetAllowed(self.NewButton, "config")
end

---Opens the Prices tab on an item of a ruleset (the Audit tab): that ruleset shown, the search cleared, the item chosen.
---@param rulesetId string
---@param itemID number
function panel:ShowItem(rulesetId, itemID)
    selected = itemID
    -- The chosen roster if it uses that ruleset, else an active roster that does, else the ruleset alone.
    local guild = Current.Guild()
    chosenRuleset = nil
    if select(2, ns.Rulesets.OfRoster(guild, Current.Roster())) ~= rulesetId then
        for _, roster in ipairs(ns.Rosters.List(guild)) do
            if select(2, ns.Rulesets.OfRoster(guild, roster)) == rulesetId then
                Current.SetRoster(roster)
                break
            end
        end
        if select(2, ns.Rulesets.OfRoster(guild, Current.Roster())) ~= rulesetId then
            chosenRuleset, chosenFor = rulesetId, Current.Roster()
        end
    end
    self.Search:SetText("")
    Main.SelectTab(self)
    self:Refresh()
    listBox:ScrollToElementDataByPredicate(function(line) return line.id == itemID end, ScrollBoxConstants.AlignCenter)
end

---Shows the tab to the ranks that set the prices, in a guild, hides it from the others: it lists only the items priced
---by hand, which would mislead the members.
local function updateShown()
    if not ns.data then return end
    Main.SetTabShown(panel, Current.GuildKey() ~= "none")
end

panel:SetScript("OnShow", panel.Refresh)
ns.OnChange(function()
    updateShown()
    if panel:IsVisible() then panel:Refresh() end
end)
-- Hidden until the guild is known.
Main.SetTabShown(panel, false)
window:HookScript("OnShow", updateShown)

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
