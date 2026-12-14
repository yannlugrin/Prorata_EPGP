local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Lists = ns.Lists
local Dialogs = ns.Dialogs
local Current = ns.Current

-- The EP/GP correction dialog: EP or GP given to or taken from chosen players or the whole roster, with a note.
---@class Prorata.CorrectionDialog
local Correction = {}
ns.CorrectionDialog = Correction

local WIDTH, HEIGHT = 520, 500
local ROW_HEIGHT = 20
-- 99999.99
local AMOUNT_LETTERS = 8
-- The lines' middles, below the dialog's top.
local ROSTER_Y, APPLY_Y, ADD_Y, NAME_Y, CHANGE_Y, NOTE_Y = -44, -74, -104, -134, -164, -194
local PREVIEW_TOP = -214

-- From right to left.
local COLUMNS = {
    { key = "priority", width = 110, label = L["Priority"], justify = "RIGHT" },
    { key = "gp", width = 100, label = L["GP"], justify = "RIGHT" },
    { key = "ep", width = 100, label = L["EP"], justify = "RIGHT" },
}
local columnsWidth = Lists.LayOut(COLUMNS)
local columnByKey = {}
for _, column in ipairs(COLUMNS) do columnByKey[column.key] = column end

local CHANGES = {
    { key = "addEP", label = L["Add EP"], kind = "ep", sign = 1 },
    { key = "removeEP", label = L["Remove EP"], kind = "ep", sign = -1 },
    { key = "addGP", label = L["Add GP"], kind = "gp", sign = 1 },
    { key = "removeGP", label = L["Remove GP"], kind = "gp", sign = -1 },
}

---@class Prorata.CorrectionState
---@field change table one of CHANGES
---@field amount number

---@type Prorata.CorrectionState
local state = { change = CHANGES[1], amount = 0 }

local dialog = Dialogs.Create("ProrataCorrectionDialog", L["EP/GP correction"], WIDTH, HEIGHT)

-- Lines ------------------------------------------------------------------------------------------

Dialogs.AddLabel(dialog, L["Roster"], ROSTER_Y)
dialog.RosterName = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
Dialogs.Place(dialog.RosterName, dialog, ROSTER_Y)

-- The whole roster: its members.
local choice
choice = Dialogs.CreatePlayerChoice(dialog, APPLY_Y, ADD_Y, NAME_Y, function()
    return L["Whole roster (%d members)"]:format(#ns.Rosters.Members(Current.Guild(), choice.roster))
end)

---The players the correction goes to.
---@return string[]
local function targets()
    return choice:Targets(function() return ns.Rosters.Members(Current.Guild(), choice.roster) end)
end

Dialogs.AddLabel(dialog, L["Change"], CHANGE_Y)
-- The amount, then what it does, as the decay's percentage.
dialog.Amount = Dialogs.CreateInput(dialog, 70, AMOUNT_LETTERS)
Dialogs.PlaceInput(dialog.Amount, dialog, CHANGE_Y)

dialog.Change = Dialogs.CreateDropdown(dialog, 130)
dialog.Change:SetPoint("LEFT", dialog.Amount, "RIGHT", 8, 0)
dialog.Change:SetupMenu(function(_, root)
    for _, change in ipairs(CHANGES) do
        root:CreateRadio(change.label, function() return state.change == change end, function()
            state.change = change
            dialog:Refresh()
        end)
    end
end)

dialog.Amount:SetScript("OnTextChanged", function(self, userInput)
    if not userInput then return end
    -- Decimals as GP takes them; anything else is no amount.
    state.amount = ns.Prices.Parse(self:GetText()) or 0
    dialog:Refresh()
end)

dialog.Note = Dialogs.CreateNote(dialog, NOTE_Y)

-- Preview ----------------------------------------------------------------------------------------

---A player's row in the preview: their balances after the correction.
---@class Prorata.CorrectionEntry
---@field guid string
---@field name string
---@field class string?
---@field ep number
---@field gp number
---@field priority number
---@field epChange number
---@field gpChange number
---@field priorityChange number

---The roster's GP balances as the standings show them, at its ruleset's decimals.
---@type fun(n: number): string
local showGP

local function initRow(row, entry)
    ---@cast entry Prorata.CorrectionEntry
    if not row.Name then
        Lists.CreateNameRegions(row, 4, columnsWidth)
        for _, key in ipairs({ "ep", "gp", "priority" }) do
            row[key] = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Lists.Place(row[key], row, columnByKey[key])
        end
        choice:InitRow(row)
    end
    row.entry = entry
    Lists.SetClassIcon(row.ClassIcon, entry.class)
    row.Name:SetText(Lists.ClassColoredName(entry.name, entry.class))
    -- The change as typed.
    row.ep:SetText(Dialogs.Changed(entry.ep, entry.epChange, "%d", ns.Prices.Show))
    row.gp:SetText(Dialogs.Changed(entry.gp, entry.gpChange, showGP, ns.Prices.Show))
    row.priority:SetText(Dialogs.Changed(entry.priority, entry.priorityChange, "%.2f"))
end

local inset, _, box = Lists.CreateList(dialog, 4 + Lists.CLASS_ICON_SIZE + 6, COLUMNS, ROW_HEIGHT, "Frame", initRow)
inset:SetPoint("TOPLEFT", Dialogs.SIDE - 4, PREVIEW_TOP)
inset:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE + 4, Dialogs.BOTTOM + 34)

dialog.Empty = inset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
dialog.Empty:SetPoint("CENTER")
dialog.Empty:SetWidth(WIDTH - 80)
dialog.Empty:SetText(L["Add the players to correct: from the group, your target or a name."])

-- Buttons ----------------------------------------------------------------------------------------

dialog.CancelButton = Dialogs.CreateButton(dialog, CANCEL)
dialog.CancelButton:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE, Dialogs.BOTTOM)
dialog.CancelButton:SetScript("OnClick", function() dialog:Hide() end)

dialog.ApplyButton = Dialogs.CreateButton(dialog, L["Apply"])
dialog.ApplyButton:SetPoint("RIGHT", dialog.CancelButton, "LEFT", -8, 0)

dialog.Status = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
dialog.Status:SetPoint("LEFT", dialog, "BOTTOMLEFT", Dialogs.SIDE, Dialogs.BOTTOM + 11)
dialog.Status:SetPoint("RIGHT", dialog.ApplyButton, "LEFT", -8, 0)
dialog.Status:SetJustifyH("LEFT")
dialog.Status:SetWordWrap(false)

dialog.ApplyButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    local players = targets()
    local change = state.change
    local id = ns.Ledger.Correct(guild, choice.roster, players, change.kind, change.sign * state.amount, Current.Now(),
        Current.Player(), Dialogs.NoteText(dialog.Note))
    if not id then return end
    ns.Print(L["%s: %s for %d players on %s."]:format(L["EP/GP correction"], change.label .. " " .. ns.Prices.Show(state.amount),
        #players, guild.rosters[choice.roster].name))
    dialog:Hide()
    ns.Changed()
end)

-- Refresh ----------------------------------------------------------------------------------------

---Shows the lines as the state says, and the preview.
function dialog:Refresh()
    local guild = Current.Guild()
    local roster = guild.rosters[choice.roster]
    if not roster or roster.archived then
        self:Hide()
        return
    end
    self.RosterName:SetText(roster.name)
    choice:Refresh()
    self.Change:GenerateMenu()

    local settings = ns.Prices.Settings((ns.Rulesets.OfRoster(guild, choice.roster)))
    showGP = function(n) return ns.Prices.Format(settings, n) end
    local balances = ns.Standings.Balances(guild, choice.roster)
    local baseGP = roster.settings.baseGP
    local change = state.change
    local delta = change.sign * state.amount
    local entries = {}
    for _, guid in ipairs(targets()) do
        local b = balances[guid] or { ep = 0, gp = 0 }
        local epChange = change.kind == "ep" and delta or 0
        local gpChange = change.kind == "gp" and delta or 0
        local before = ns.Standings.Priority(b.ep, b.gp, baseGP)
        local after = ns.Standings.Priority(b.ep + epChange, b.gp + gpChange, baseGP)
        entries[#entries + 1] = {
            guid = guid, name = ns.Characters.Name(guild, guid), class = Lists.ClassOf(guild, guid),
            ep = b.ep + epChange, gp = b.gp + gpChange, priority = after,
            epChange = epChange, gpChange = gpChange, priorityChange = after - before,
        }
    end
    box:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)
    self.Empty:SetShown(entries[1] == nil)

    -- A note is required.
    local hasNote = Dialogs.NoteText(self.Note) ~= ""
    ns.Lists.SetAllowed(self.ApplyButton, "epgp", entries[1] ~= nil and state.amount > 0 and hasNote)
    if entries[1] and not hasNote then
        self.Status:SetText(L["A note is required."])
    else
        self.Status:SetText(choice:Status(#entries))
    end
end

---Opens the dialog on a roster: the whole roster, or one player chosen (the player card); no amount, no note.
---@param roster string
---@param player string? the GUID of the player chosen
function Correction.Open(roster, player)
    choice:Reset(roster, player == nil)
    if player then choice:Add(player) end
    state.change, state.amount = CHANGES[1], 0
    dialog.Amount:SetText("")
    dialog.Note:SetText("")
    dialog:Show()
    dialog:Refresh()
end

ns.OnChange(function()
    if dialog:IsShown() then dialog:Refresh() end
end)
