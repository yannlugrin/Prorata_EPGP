local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Dialogs = ns.Dialogs
local Current = ns.Current

-- The import window: a standings export pasted back, its rosters made and their players' EP and GP set.
---@class Prorata.ImportDialog
local ImportDialog = {}
ns.ImportDialog = ImportDialog

local WIDTH, HEIGHT = 640, 480
local INTRO_Y = -44
local TEXT_TOP = -74
local SCROLL_BAR_WIDTH = 16

local dialog = Dialogs.Create("ProrataImportDialog", L["Import"], WIDTH, HEIGHT)

dialog.Intro = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
dialog.Intro:SetPoint("LEFT", dialog, "TOPLEFT", Dialogs.SIDE, INTRO_Y)
dialog.Intro:SetPoint("RIGHT", dialog, "TOPRIGHT", -Dialogs.SIDE, INTRO_Y)
dialog.Intro:SetJustifyH("LEFT")
dialog.Intro:SetText(L["Paste a standings export (Ctrl+V): its rosters are made, their members added, and each player gets the EP and GP exported."])

local inset = CreateFrame("Frame", nil, dialog, "InsetFrameTemplate")
inset:SetPoint("TOPLEFT", Dialogs.SIDE - 4, TEXT_TOP)
inset:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE + 4, Dialogs.BOTTOM + 34)

local scrolling = CreateFrame("Frame", nil, inset, "ScrollingEditBoxTemplate")
scrolling:SetPoint("TOPLEFT", 8, -6)
scrolling:SetPoint("BOTTOMRIGHT", -8 - SCROLL_BAR_WIDTH, 6)
scrolling:SetFontObject("GameFontHighlightSmall")
dialog.Text = scrolling

local bar = CreateFrame("EventFrame", nil, inset, "MinimalScrollBar")
bar:SetPoint("TOPLEFT", scrolling, "TOPRIGHT", 6, 0)
bar:SetPoint("BOTTOMLEFT", scrolling, "BOTTOMRIGHT", 6, 0)
ScrollUtil.RegisterScrollBoxWithScrollBar(scrolling:GetScrollBox(), bar)

---@type Prorata.ImportRow[]?
local rows

dialog.ImportButton = Dialogs.CreateButton(dialog, L["Import"])
dialog.ImportButton:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE, Dialogs.BOTTOM)

dialog.Status = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
dialog.Status:SetPoint("LEFT", dialog, "BOTTOMLEFT", Dialogs.SIDE, Dialogs.BOTTOM + 11)
dialog.Status:SetPoint("RIGHT", dialog.ImportButton, "LEFT", -8, 0)
dialog.Status:SetJustifyH("LEFT")
dialog.Status:SetWordWrap(false)

---Reads the text pasted and says what it would import.
function dialog:Refresh()
    local err
    rows, err = ns.Import.Parse(scrolling:GetEditBox():GetText())
    if rows then
        local parts = {}
        for _, roster in ipairs(ns.Import.Rosters(rows)) do
            parts[#parts + 1] = L["%s: %d players"]:format(roster.name, roster.players)
        end
        self.Status:SetText(table.concat(parts, ", "))
    elseif err == "header" then
        self.Status:SetText(L["This isn't a standings export: export the standings, then paste them here."])
    else
        self.Status:SetText("")
    end
    self.ImportButton:SetEnabled(rows ~= nil and Current.Can("rosters") and Current.Can("epgp"))
end

scrolling:RegisterCallback("OnTextChanged", function() dialog:Refresh() end, dialog)

dialog.ImportButton:SetScript("OnClick", function()
    if not rows or not (Current.Can("rosters") and Current.Can("epgp")) then return end
    local done, skipped = ns.Import.Apply(Current.Guild(), rows, Current.Now(), Current.Player())
    ns.Print(L["Imported: %d players."]:format(done))
    for _, name in ipairs(skipped) do
        ns.Print(L["%s is archived: nothing was imported into it."]:format(name))
    end
    rows = nil
    scrolling:SetText("")
    dialog:Hide()
    ns.Changed()
end)

---Opens the window, empty.
function ImportDialog.Open()
    scrolling:SetText("")
    dialog:Show()
    dialog:Refresh()
    scrolling:GetEditBox():SetFocus()
end

ns.Skin.Apply(function(S)
    S.Inset(inset)
    S.ScrollBar(bar)
end)
