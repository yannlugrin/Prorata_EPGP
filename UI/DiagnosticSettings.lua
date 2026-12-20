local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Dialogs = ns.Dialogs

-- The Diagnostic page in the game's options: sync diagnostics turned on or off (Perf), and what was recorded, read-only,
-- to select and copy.

local page = ns.SettingsPanel.DiagnosticFrame

local LEFT, TITLE_Y, DIVIDER_Y = 7, -22, -50
local SCROLL_BAR_WIDTH = 16

page.Title = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
page.Title:SetPoint("TOPLEFT", LEFT, TITLE_Y)
page.Title:SetText(L["Diagnostic"])

page.Divider = page:CreateTexture(nil, "ARTWORK")
page.Divider:SetAtlas("Options_HorizontalDivider", true)
page.Divider:SetPoint("TOP", 0, DIVIDER_Y)

-- The switch, and what it does.

page.Record = Dialogs.CreateCheckbox(page, L["Record sync diagnostics"], page, "TOPLEFT", 16, -76)
page.Record:SetScript("OnClick", function(self)
    ns.Perf.SetEnabled(self:GetChecked())
    page:Refresh()
end)

page.Help = page:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
page.Help:SetPoint("TOPLEFT", 16, -96)
page.Help:SetPoint("RIGHT", -36, 0)
page.Help:SetJustifyH("LEFT")
page.Help:SetText(L["Records what Prorata's sync costs and exchanges, from now on and at each login, to look into a problem; the last three logins are kept. Unticked, nothing is recorded."])

-- Buttons: the text box's, under it.

page.ClearButton = Dialogs.CreateButton(page, L["Clear"])
page.ClearButton:SetPoint("BOTTOMRIGHT", -36, 16)

page.SelectButton = Dialogs.CreateButton(page, L["Select all"])
page.SelectButton:SetPoint("RIGHT", page.ClearButton, "LEFT", -8, 0)

page.RefreshButton = Dialogs.CreateButton(page, L["Refresh"])
page.RefreshButton:SetPoint("RIGHT", page.SelectButton, "LEFT", -8, 0)

-- The text: what was recorded.

local inset = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
inset:SetPoint("TOPLEFT", 12, -134)
inset:SetPoint("BOTTOMRIGHT", -32, 48)

local scrolling = CreateFrame("Frame", nil, inset, "ScrollingEditBoxTemplate")
scrolling:SetPoint("TOPLEFT", 8, -6)
scrolling:SetPoint("BOTTOMRIGHT", -8 - SCROLL_BAR_WIDTH, 6)
scrolling:SetFontObject("GameFontHighlightSmall")
page.Text = scrolling

local bar = CreateFrame("EventFrame", nil, inset, "MinimalScrollBar")
bar:SetPoint("TOPLEFT", scrolling, "TOPRIGHT", 6, 0)
bar:SetPoint("BOTTOMLEFT", scrolling, "BOTTOMRIGHT", 6, 0)
ScrollUtil.RegisterScrollBoxWithScrollBar(scrolling:GetScrollBox(), bar)

---@type string the text shown, as the box holds it
local shown = ""

-- Read-only: typing puts the text back.
scrolling:RegisterCallback("OnTextChanged", function(_, _, userChanged)
    if userChanged then scrolling:SetText(shown) end
end, page)

page.SelectButton:SetScript("OnClick", function()
    local editBox = scrolling:GetEditBox()
    editBox:SetFocus()
    editBox:HighlightText()
end)

page.RefreshButton:SetScript("OnClick", function() page:Refresh() end)

page.ClearButton:SetScript("OnClick", function()
    ns.Perf.Clear()
    page:Refresh()
end)

---Shows the switch's state and what was recorded.
function page:Refresh()
    self.Record:SetChecked(ns.Perf.Enabled())
    shown = ns.Perf.Report()
    scrolling:SetText(shown)
end

page:SetScript("OnShow", function(self) self:Refresh() end)
