local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Dialogs = ns.Dialogs
local Current = ns.Current

-- Checking prices: items shift-clicked, dropped or typed by ID, listed as in the loot window with their type, their price
-- in the chosen roster's ruleset and where it comes from (set by hand, temporary, the formula, or none), and its choice
-- when it drops, saved or by the disenchant rule. It changes nothing; the list stays until logout.
---@class Prorata.PriceCheckDialog
local PriceCheck = {}
ns.PriceCheckDialog = PriceCheck

local WIDTH, HEIGHT = 480, 520
local ROSTER_Y, RULESET_Y = -44, -74
local LIST_TOP = -92
local INPUT_Y = 14 + 11
local ROW_HEIGHT = 36
local ICON_SIZE = 28
local SCROLL_BAR_WIDTH = 16
local USES = { hunter = L["Hunter"], tank = L["Tank"], offHand = L["Off-hand"] }
-- A temporary price, as the Items tab shows it.
local TEMPORARY_COLOR = CreateColor(1, 0.5, 0.25)

---@type string[] the items checked, the newest first, by link
local items = {}
---@type string? the chosen roster's ruleset, by ID
local rulesetId

local dialog = Dialogs.Create("ProrataPriceCheckDialog", L["Check prices"], WIDTH, HEIGHT)

-- The roster the tabs use too.
Dialogs.AddLabel(dialog, L["Roster"], ROSTER_Y)
dialog.Roster = Dialogs.CreateDropdown(dialog, 220)
Dialogs.Place(dialog.Roster, dialog, ROSTER_Y)
dialog.Roster:SetDefaultText(L["No roster chosen"])
dialog.Roster:SetupMenu(function(_, root)
    -- SetupMenu builds the menu at once, before ADDON_LOADED; opening it builds it again.
    if not ns.data then return end
    local guild = Current.Guild()
    for _, id in ipairs(ns.Rosters.List(guild)) do
        root:CreateRadio(ns.Lists.RosterName(guild, id), function() return Current.Roster() == id end, function()
            Current.SetRoster(id)
            ns.Changed()
        end)
    end
end)

Dialogs.AddLabel(dialog, L["Ruleset"], RULESET_Y)
dialog.Ruleset = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
Dialogs.Place(dialog.Ruleset, dialog, RULESET_Y)

-- List -------------------------------------------------------------------------------------------

local inset = CreateFrame("Frame", nil, dialog, "InsetFrameTemplate")
inset:SetPoint("TOPLEFT", Dialogs.SIDE - 4, LIST_TOP)
inset:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE + 4, INPUT_Y + 18)
local box = CreateFrame("Frame", nil, inset, "WowScrollBoxList")
box:SetPoint("TOPLEFT", 4, -4)
box:SetPoint("BOTTOMRIGHT", -4 - SCROLL_BAR_WIDTH, 4)
local bar = CreateFrame("EventFrame", nil, inset, "MinimalScrollBar")
bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0)
bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
ns.Skin.Apply(function(S)
    S.Inset(inset)
    S.ScrollBar(bar)
end)

dialog.Empty = inset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
dialog.Empty:SetPoint("CENTER")
dialog.Empty:SetWidth(WIDTH - 80)
dialog.Empty:SetText(L["Shift-click an item, drop it below, or type its ID, to see its price."])

---@param link string
local function remove(link)
    for i, held in ipairs(items) do
        if held == link then
            table.remove(items, i)
            break
        end
    end
    dialog:Refresh()
end

---An item's price and where it comes from: the price, coloured, and the note under it.
---@param ruleset Prorata.Ruleset
---@param link string
---@return string price
---@return string note
local function priceOf(ruleset, link)
    local id = Current.ItemID(link) or 0
    local gp, set = ns.Prices.ItemPrice(ruleset, id)
    local settings = ns.Prices.Settings(ruleset)
    if gp then
        local shown = L["%s GP"]:format(ns.Prices.Format(settings, gp))
        if set and set.temporary then
            return TEMPORARY_COLOR:WrapTextInColorCode(shown), TEMPORARY_COLOR:WrapTextInColorCode(L["Temporary price"])
        end
        return GREEN_FONT_COLOR:WrapTextInColorCode(shown), GREEN_FONT_COLOR:WrapTextInColorCode(L["Set by hand"])
    end
    if not C_Item.GetItemInfo(link) then return "", GRAY_FONT_COLOR:WrapTextInColorCode(L["Loading"]) end
    local item = Current.Item(link)
    local price = item and ns.Prices.Price(settings, item.ilvl, item.quality, item.slot)
    if not item or not price then
        return RED_FONT_COLOR:WrapTextInColorCode(L["No price"]),
            RED_FONT_COLOR:WrapTextInColorCode(L["The formula can't price it"])
    end
    -- The other uses' prices, beside the formula.
    local others = {}
    for _, use in ipairs(ns.Prices.Uses(item.slot, settings)) do
        local other = ns.Prices.Price(settings, item.ilvl, item.quality, item.slot, { [use] = true })
        if other then others[#others + 1] = ("%s %s"):format(USES[use] or use, ns.Prices.Format(settings, other)) end
    end
    local note = L["Formula"]
    if others[1] then note = ("%s (%s)"):format(note, table.concat(others, ", ")) end
    return L["%s GP"]:format(ns.Prices.Format(settings, price)), note
end

-- An item's choice when it drops, saved in the ruleset.
local MARK_NOTES = {
    bank = L["To the bank when it drops"],
    disenchant = L["Disenchant when it drops"],
    ignore = L["Ignored when it drops"],
    roll = L["Rolled as usual when it drops"],
}

---An item's choice when it drops, as a note: the one saved in the ruleset, else the disenchant rule's; nil for none.
---@param ruleset Prorata.Ruleset
---@param link string
---@return string?
local function markOf(ruleset, link)
    local id = Current.ItemID(link)
    local mark = id and ns.Rulesets.ItemMark(ruleset, id)
    if mark then return MARK_NOTES[mark] end
    if Current.RuleDisenchants(ruleset, link) then return L["Disenchant by the rule"] end
    return nil
end

---@class Prorata.PriceCheckRow: Button
---@field link string
---@field Icon Texture
---@field Link FontString
---@field Price FontString
---@field Type FontString
---@field Note FontString

---@param row Prorata.PriceCheckRow
---@param link string
local function initRow(row, link)
    if not row.Icon then
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.Icon = row:CreateTexture(nil, "ARTWORK")
        row.Icon:SetSize(ICON_SIZE, ICON_SIZE)
        row.Icon:SetPoint("LEFT", 4, 0)
        row.Price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.Price:SetPoint("TOPRIGHT", -4, -(ROW_HEIGHT - ICON_SIZE) / 2)
        row.Link = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.Link:SetPoint("TOPLEFT", row.Icon, "TOPRIGHT", 6, 0)
        row.Link:SetPoint("RIGHT", row.Price, "LEFT", -6, 0)
        row.Link:SetJustifyH("LEFT")
        row.Link:SetWordWrap(false)
        -- Under the price, where it comes from; under the link, the item's type.
        row.Note = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.Note:SetPoint("BOTTOMRIGHT", -4, (ROW_HEIGHT - ICON_SIZE) / 2)
        row.Note:SetWordWrap(false)
        row.Type = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.Type:SetTextColor(0.8, 0.8, 0.8)
        row.Type:SetPoint("BOTTOMLEFT", row.Icon, "BOTTOMRIGHT", 6, 0)
        row.Type:SetPoint("RIGHT", row.Note, "LEFT", -6, 0)
        row.Type:SetJustifyH("LEFT")
        row.Type:SetWordWrap(false)
        row:SetScript("OnClick", function(self, button)
            if button == "LeftButton" then
                HandleModifiedItemClick(self.link)
                return
            end
            MenuUtil.CreateContextMenu(self, function(_, root)
                root:CreateButton(L["Remove from the list"], function() remove(self.link) end)
            end)
        end)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(self.link)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Right-click: remove from the list."], 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
    row.link = link
    local _, _, _, _, _, itemType, subType, _, equipLoc, texture = C_Item.GetItemInfo(link)
    row.Icon:SetTexture(texture or C_Item.GetItemIconByID(Current.ItemID(link) or 0))
    -- Its slot and kind ("Head · Plate", "One-Hand · Swords"), else its type ("Miscellaneous").
    local parts = {}
    if equipLoc and equipLoc ~= "" and _G[equipLoc] then parts[#parts + 1] = _G[equipLoc] end
    if subType and subType ~= "" then parts[#parts + 1] = subType end
    if not parts[1] and itemType then parts[1] = itemType end
    row.Type:SetText(table.concat(parts, " · "))
    row.Link:SetText(link)
    local ruleset = ns.Rulesets.All(Current.Guild())[rulesetId]
    local price, note, mark = "", "", nil
    if ruleset then
        price, note = priceOf(ruleset, link)
        mark = markOf(ruleset, link)
    end
    -- With a choice when it drops: the price and its source on the first line, the choice under them.
    if mark then
        row.Price:SetText(note ~= "" and ("%s · %s"):format(price, note) or price)
        row.Note:SetText(mark)
    else
        row.Price:SetText(price)
        row.Note:SetText(note)
    end
end

local view = CreateScrollBoxListLinearView()
view:SetElementExtent(ROW_HEIGHT)
view:SetElementInitializer("Button", initRow)
ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)

-- Adding -----------------------------------------------------------------------------------------

dialog.LinkInput = CreateFrame("EditBox", nil, dialog, "InputBoxInstructionsTemplate")
dialog.LinkInput:SetHeight(Dialogs.ROW_HEIGHT)
dialog.LinkInput:SetPoint("LEFT", dialog, "BOTTOMLEFT", Dialogs.SIDE + 6, INPUT_Y)
dialog.LinkInput:SetAutoFocus(false)
dialog.LinkInput.Instructions:SetText(L["Shift-click an item, or type its ID and Enter"])
dialog.LinkInput:SetScript("OnEscapePressed", dialog.LinkInput.ClearFocus)

dialog.ClearButton = Dialogs.CreateButton(dialog, L["Clear"])
dialog.ClearButton:SetPoint("RIGHT", dialog, "BOTTOMRIGHT", -Dialogs.SIDE, INPUT_Y)
dialog.ClearButton:SetScript("OnClick", function()
    items = {}
    dialog:Refresh()
end)
dialog.LinkInput:SetPoint("RIGHT", dialog.ClearButton, "LEFT", -12, 0)

---Puts an item at the top of the list, once; the field keeps the focus, for the next one.
---@param link string?
local function add(link)
    if not link then return end
    dialog.LinkInput:SetText("")
    local id = Current.ItemID(link)
    for i, held in ipairs(items) do
        if Current.ItemID(held) == id then
            table.remove(items, i)
            break
        end
    end
    table.insert(items, 1, link)
    dialog:Refresh()
    box:ScrollToBegin()
end

-- An item ID typed: the item, once loaded; Enter on an empty field leaves it.
dialog.LinkInput:SetScript("OnEnterPressed", function(self)
    if not Dialogs.LoadItemByID(self:GetText(), add) then self:ClearFocus() end
end)
dialog.LinkInput:HookScript("OnTextChanged", function(self, userInput)
    if userInput then add(self:GetText():match("|c.-|Hitem:.-|h|r")) end
end)
local function receiveDrag()
    local kind, _, link = GetCursorInfo()
    if kind == "item" and link then
        ClearCursor()
        add(link)
    end
end
dialog.LinkInput:SetScript("OnReceiveDrag", receiveDrag)
dialog.LinkInput:SetScript("OnMouseUp", function()
    if GetCursorInfo() then receiveDrag() end
end)
ns.Skin.Apply(function(S)
    S.EditBox(dialog.LinkInput)
    dialog.LinkInput:SetPoint("LEFT", dialog, "BOTTOMLEFT", Dialogs.SIDE, INPUT_Y)
end)

-- Shift-clicking an item, the field having the focus, adds it.
local function insertLink(text)
    if dialog:IsShown() and dialog.LinkInput:HasFocus() and type(text) == "string" and text:find("|Hitem:", 1, true) then
        add(text)
    end
end
if ChatFrameUtil and ChatFrameUtil.InsertLink then
    hooksecurefunc(ChatFrameUtil, "InsertLink", insertLink)
elseif ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", insertLink)
end

-- Refresh ----------------------------------------------------------------------------------------

function dialog:Refresh()
    if not ns.data or not self:IsShown() then return end
    local guild = Current.Guild()
    rulesetId = select(2, ns.Rulesets.OfRoster(guild, Current.Roster()))
    self.Roster:GenerateMenu()
    self.Ruleset:SetText(Current.RulesetName(guild, rulesetId))
    box:SetDataProvider(CreateDataProvider(items), ScrollBoxConstants.RetainScrollPosition)
    self.Empty:SetShown(items[1] == nil)
    self.ClearButton:SetEnabled(items[1] ~= nil)
end

---Opens the window on the chosen roster's ruleset, the field ready for an item.
function PriceCheck.Open()
    dialog:Show()
    dialog:Refresh()
    dialog.LinkInput:SetFocus()
end

dialog:RegisterEvent("GET_ITEM_INFO_RECEIVED")
dialog:SetScript("OnEvent", function(self)
    if self:IsShown() then self:Refresh() end
end)
ns.OnChange(function()
    if dialog:IsShown() then dialog:Refresh() end
end)
