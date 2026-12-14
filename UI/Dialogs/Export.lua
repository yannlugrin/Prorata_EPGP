local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Dialogs = ns.Dialogs
local Current = ns.Current

-- The export window: the standings or the ledger of a roster or of all of them, as text selected, to copy.
---@class Prorata.ExportDialog
local ExportDialog = {}
ns.ExportDialog = ExportDialog

local WIDTH, HEIGHT = 640, 480
-- The lines' middles, below the dialog's top.
local WHAT_Y, ROSTERS_Y, FORMAT_Y = -44, -74, -104
local TEXT_TOP = -124
local SCROLL_BAR_WIDTH = 16

-- A tab to paste into a spreadsheet, which splits on tabs; a comma for a CSV file.
local FORMATS = {
    { separator = "\t", label = L["Spreadsheet (tabs)"] },
    { separator = ",", label = L["CSV file (commas)"] },
}

---@class Prorata.ExportState
---@field what "standings"|"ledger"
---@field roster string? the roster exported; all of them without one
---@field format table one of FORMATS

---@type Prorata.ExportState
local state = { what = "standings", format = FORMATS[1] }

local dialog = Dialogs.Create("ProrataExportDialog", L["Export"], WIDTH, HEIGHT)

-- Lines ------------------------------------------------------------------------------------------

Dialogs.AddLabel(dialog, L["Export"], WHAT_Y)
dialog.What = Dialogs.CreateDropdown(dialog, 200)
Dialogs.Place(dialog.What, dialog, WHAT_Y)
dialog.What:SetupMenu(function(_, root)
    for _, choice in ipairs({ { "standings", L["Standings"] }, { "ledger", L["Ledger"] } }) do
        root:CreateRadio(choice[2], function() return state.what == choice[1] end, function()
            state.what = choice[1]
            dialog:Refresh()
        end)
    end
end)

---The rosters listed: the active ones, and the one chosen when it is archived, by name.
---@param guild Prorata.Guild
---@return string[]
local function rosters(guild)
    local list = ns.Rosters.List(guild)
    local chosen = Current.Roster()
    if chosen and guild.rosters[chosen].archived then list[#list + 1] = chosen end
    return list
end

Dialogs.AddLabel(dialog, L["Rosters"], ROSTERS_Y)
dialog.Rosters = Dialogs.CreateDropdown(dialog, 200)
Dialogs.Place(dialog.Rosters, dialog, ROSTERS_Y)
dialog.Rosters:SetupMenu(function(_, root)
    -- SetupMenu builds the menu at once, before ADDON_LOADED; opening it builds it again.
    if not ns.data then return end
    local guild = Current.Guild()
    root:CreateRadio(L["All rosters"], function() return state.roster == nil end, function()
        state.roster = nil
        dialog:Refresh()
    end)
    for _, id in ipairs(rosters(guild)) do
        local roster = guild.rosters[id]
        local text = roster.archived and L["%s (archived)"]:format(roster.name) or roster.name
        root:CreateRadio(text, function() return state.roster == id end, function()
            state.roster = id
            dialog:Refresh()
        end)
    end
end)

Dialogs.AddLabel(dialog, L["Format"], FORMAT_Y)
dialog.Format = Dialogs.CreateDropdown(dialog, 200)
Dialogs.Place(dialog.Format, dialog, FORMAT_Y)
dialog.Format:SetupMenu(function(_, root)
    for _, format in ipairs(FORMATS) do
        root:CreateRadio(format.label, function() return state.format == format end, function()
            state.format = format
            dialog:Refresh()
        end)
    end
end)

-- Text -------------------------------------------------------------------------------------------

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

---@type string the text shown, as the box holds it
local shown = ""

---Selects the whole text, ready for Ctrl+C.
local function selectAll()
    local editBox = scrolling:GetEditBox()
    editBox:SetFocus()
    editBox:HighlightText()
end

-- Read-only: typing puts the text back.
scrolling:RegisterCallback("OnTextChanged", function(_, _, userChanged)
    if userChanged then
        scrolling:SetText(shown)
        selectAll()
    end
end, dialog)

-- Buttons ----------------------------------------------------------------------------------------

dialog.SelectButton = Dialogs.CreateButton(dialog, L["Select all"])
dialog.SelectButton:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE, Dialogs.BOTTOM)
dialog.SelectButton:SetScript("OnClick", selectAll)

dialog.Status = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
dialog.Status:SetPoint("LEFT", dialog, "BOTTOMLEFT", Dialogs.SIDE, Dialogs.BOTTOM + 11)
dialog.Status:SetPoint("RIGHT", dialog.SelectButton, "LEFT", -8, 0)
dialog.Status:SetJustifyH("LEFT")
dialog.Status:SetWordWrap(false)

-- Refresh ----------------------------------------------------------------------------------------

---Makes the text as the lines say, and selects it.
function dialog:Refresh()
    local guild = Current.Guild()
    if state.roster and not guild.rosters[state.roster] then state.roster = nil end
    self.What:GenerateMenu()
    self.Rosters:GenerateMenu()
    self.Format:GenerateMenu()
    local options = {
        separator = state.format.separator,
        date = function(t) return date("%Y-%m-%d %H:%M:%S", t) end,
        describe = ns.Commands.Describe,
    }
    local list = state.roster and { state.roster } or rosters(guild)
    local text, rows
    if state.what == "ledger" then
        text, rows = ns.Export.Ledger(guild, list, options)
    else
        text, rows = ns.Export.Standings(guild, list, options)
    end
    -- The box reads "|" as the start of an escape sequence: "||" shows one.
    shown = text:gsub("|", "||")
    scrolling:SetText(shown)
    selectAll()
    self.Status:SetText(L["%d rows. Press Ctrl+C to copy them."]:format(rows))
end

---Opens the window on the standings or the ledger of the roster chosen, or of all of them without one.
---@param what "standings"|"ledger"
---@param roster string?
function ExportDialog.Open(what, roster)
    state.what, state.roster = what, roster
    dialog:Show()
    dialog:Refresh()
end

ns.Skin.Apply(function(S)
    S.Inset(inset)
    S.ScrollBar(bar)
end)
