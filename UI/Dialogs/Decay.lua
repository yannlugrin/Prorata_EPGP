local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Lists = ns.Lists
local Dialogs = ns.Dialogs
local Current = ns.Current

-- The decay dialog: the EP and GP of the whole roster, or of chosen players, reduced by a percentage, with a note.
---@class Prorata.DecayDialog
local Decay = {}
ns.DecayDialog = Decay

local WIDTH, HEIGHT = 520, 530
local ROW_HEIGHT = 20
-- The lines' middles, below the dialog's top.
local ROSTER_Y, APPLY_Y, ADD_Y, NAME_Y, PERCENT_Y, NOTE_Y, LAST_Y = -44, -74, -104, -134, -164, -194, -224
local PREVIEW_TOP = -244
local DAY = 24 * 60 * 60

-- From right to left.
local COLUMNS = {
    { key = "gp", width = 120, label = L["GP"], justify = "RIGHT" },
    { key = "ep", width = 120, label = L["EP"], justify = "RIGHT" },
}
local columnsWidth = Lists.LayOut(COLUMNS)
local columnByKey = {}
for _, column in ipairs(COLUMNS) do columnByKey[column.key] = column end

-- What a decay reduces: both by default, or EP only, or GP only; with its chat line.
local DECAY_KINDS = {
    { label = L["% of EP and GP"], done = L["Decay of %s%% for %s on %s."] },
    { only = "ep", label = L["% of EP only"], done = L["EP decay of %s%% for %s on %s."] },
    { only = "gp", label = L["% of GP only"], done = L["GP decay of %s%% for %s on %s."] },
}

---@class Prorata.DecayState
---@field percent number
---@field kind table one of DECAY_KINDS

---@type Prorata.DecayState
local state = { percent = 0, kind = DECAY_KINDS[1] }

local dialog = Dialogs.Create("ProrataDecayDialog", L["Decay"], WIDTH, HEIGHT)

-- Lines ------------------------------------------------------------------------------------------

Dialogs.AddLabel(dialog, L["Roster"], ROSTER_Y)
dialog.RosterName = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
Dialogs.Place(dialog.RosterName, dialog, ROSTER_Y)

-- The whole roster: everyone in its ledger, as a decay without players.
local choice
choice = Dialogs.CreatePlayerChoice(dialog, APPLY_Y, ADD_Y, NAME_Y, function()
    local count = 0
    for _ in pairs(ns.Standings.Balances(Current.Guild(), choice.roster)) do count = count + 1 end
    return L["Whole roster (%d players)"]:format(count)
end)

Dialogs.AddLabel(dialog, L["Decay"], PERCENT_Y)
dialog.Percent = Dialogs.CreateInput(dialog, 40, 3, true)
Dialogs.PlaceInput(dialog.Percent, dialog, PERCENT_Y)
dialog.Percent:SetScript("OnTextChanged", function(self, userInput)
    if not userInput then return end
    state.percent = tonumber(self:GetText()) or 0
    dialog:Refresh()
end)
dialog.Kind = Dialogs.CreateDropdown(dialog, 170)
dialog.Kind:SetPoint("LEFT", dialog.Percent, "RIGHT", 8, 0)
dialog.Kind:SetupMenu(function(_, root)
    for _, kind in ipairs(DECAY_KINDS) do
        root:CreateRadio(kind.label, function() return state.kind == kind end, function()
            state.kind = kind
            dialog:Refresh()
        end)
    end
end)

dialog.Note = Dialogs.CreateNote(dialog, NOTE_Y)

-- The safeguard against decaying twice: when the last one ran.
dialog.LastDecay = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
dialog.LastDecay:SetPoint("LEFT", dialog, "TOPLEFT", Dialogs.SIDE, LAST_Y)
dialog.LastDecay:SetPoint("RIGHT", dialog, "TOPRIGHT", -Dialogs.SIDE, LAST_Y)
dialog.LastDecay:SetJustifyH("LEFT")
dialog.LastDecay:SetWordWrap(false)

-- Preview ----------------------------------------------------------------------------------------

---A player's row in the preview: their balances after the decay.
---@class Prorata.DecayEntry
---@field guid string
---@field name string
---@field class string?
---@field ep number
---@field gp number
---@field epChange number
---@field gpChange number

---The roster's GP balances as the standings show them, at its ruleset's decimals.
---@type fun(n: number): string
local showGP

local function initRow(row, entry)
    ---@cast entry Prorata.DecayEntry
    if not row.Name then
        Lists.CreateNameRegions(row, 4, columnsWidth)
        for _, key in ipairs({ "ep", "gp" }) do
            row[key] = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Lists.Place(row[key], row, columnByKey[key])
        end
        choice:InitRow(row)
    end
    row.entry = entry
    Lists.SetClassIcon(row.ClassIcon, entry.class)
    row.Name:SetText(Lists.ClassColoredName(entry.name, entry.class))
    row.ep:SetText(Dialogs.Changed(entry.ep, entry.epChange))
    row.gp:SetText(Dialogs.Changed(entry.gp, entry.gpChange, showGP))
end

local inset, _, box = Lists.CreateList(dialog, 4 + Lists.CLASS_ICON_SIZE + 6, COLUMNS, ROW_HEIGHT, "Frame", initRow)
inset:SetPoint("TOPLEFT", Dialogs.SIDE - 4, PREVIEW_TOP)
inset:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE + 4, Dialogs.BOTTOM + 34)

dialog.Empty = inset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
dialog.Empty:SetPoint("CENTER")
dialog.Empty:SetWidth(WIDTH - 80)

-- Buttons ----------------------------------------------------------------------------------------

dialog.CancelButton = Dialogs.CreateButton(dialog, CANCEL)
dialog.CancelButton:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE, Dialogs.BOTTOM)
dialog.CancelButton:SetScript("OnClick", function() dialog:Hide() end)

dialog.DecayButton = Dialogs.CreateButton(dialog, L["Decay"])
dialog.DecayButton:SetPoint("RIGHT", dialog.CancelButton, "LEFT", -8, 0)

dialog.Status = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
dialog.Status:SetPoint("LEFT", dialog, "BOTTOMLEFT", Dialogs.SIDE, Dialogs.BOTTOM + 11)
dialog.Status:SetPoint("RIGHT", dialog.DecayButton, "LEFT", -8, 0)
dialog.Status:SetJustifyH("LEFT")
dialog.Status:SetWordWrap(false)

dialog.DecayButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    local players = not choice.wholeRoster and choice.players or nil
    local id = ns.Ledger.Decay(guild, choice.roster, state.percent, Current.Now(), Current.Player(), players,
        Dialogs.NoteText(dialog.Note), state.kind.only)
    if not id then return end
    local who = L["everyone"]
    if players then
        who = #players == 1 and ns.Characters.Name(guild, players[1]) or L["%d players"]:format(#players)
    end
    ns.Print(state.kind.done:format(state.percent, who, guild.rosters[choice.roster].name))
    dialog:Hide()
    ns.Changed()
end)

-- Refresh ----------------------------------------------------------------------------------------

---"today", "yesterday" or "%d days ago".
---@param t number
---@return string
local function daysAgo(t)
    local days = math.floor((Current.DayStart() - t) / DAY) + 1
    if t >= Current.DayStart() then return L["today"] end
    if days <= 1 then return L["yesterday"] end
    return L["%d days ago"]:format(days)
end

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
    self.Kind:GenerateMenu()
    local settings = ns.Prices.Settings((ns.Rulesets.OfRoster(guild, choice.roster)))
    showGP = function(n) return ns.Prices.Format(settings, n) end

    local at, by = ns.Ledger.LastDecay(guild, choice.roster)
    if at then
        self.LastDecay:SetText(L["Last decay: %s by %s, %s."]:format(ns.Store.FormatDate(at, "long", true),
            by and ns.Characters.Name(guild, by) or "?", daysAgo(at)))
    else
        self.LastDecay:SetText(L["No decay yet on this roster."])
    end

    -- Everyone with a balance, by name, or the chosen players, in the order added.
    local factor = 1 - math.min(math.max(state.percent, 0), 100) / 100
    local epFactor = state.kind.only == "gp" and 1 or factor
    local gpFactor = state.kind.only == "ep" and 1 or factor
    local balances = ns.Standings.Balances(guild, choice.roster)
    local players = {}
    if choice.wholeRoster then
        for guid in pairs(balances) do players[#players + 1] = guid end
    else
        players = choice.players
    end
    local entries = {}
    for _, guid in ipairs(players) do
        local b = balances[guid] or { ep = 0, gp = 0 }
        entries[#entries + 1] = {
            guid = guid, name = ns.Characters.Name(guild, guid), class = Lists.ClassOf(guild, guid),
            ep = b.ep * epFactor, gp = b.gp * gpFactor, epChange = b.ep * epFactor - b.ep, gpChange = b.gp * gpFactor - b.gp,
        }
    end
    if choice.wholeRoster then table.sort(entries, function(a, b) return a.name:lower() < b.name:lower() end) end
    box:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)
    self.Empty:SetShown(entries[1] == nil)
    self.Empty:SetText(choice.wholeRoster and L["No one has EP or GP in this roster yet."]
        or L["Add the players to decay: from the group, your target or a name."])

    local valid = state.percent >= 1 and state.percent <= 100 and entries[1] ~= nil
    self.DecayButton:SetText(L["Decay %s%%"]:format(state.percent))
    Dialogs.FitButton(self.DecayButton)
    -- A note is required.
    local hasNote = Dialogs.NoteText(self.Note) ~= ""
    ns.Lists.SetAllowed(self.DecayButton, "epgp", valid and hasNote)
    if entries[1] and not hasNote then
        self.Status:SetText(L["A note is required."])
    else
        self.Status:SetText(choice:Status(#entries))
    end
end

---Opens the dialog on a roster: the whole roster, its decay percentage of EP and GP, "Weekly decay".
---@param roster string
function Decay.Open(roster)
    local guild = Current.Guild()
    choice:Reset(roster, true)
    state.kind = DECAY_KINDS[1]
    state.percent = guild.rosters[roster].settings.decayPercent
    dialog.Percent:SetText(tostring(state.percent))
    dialog.Note:SetText(L["Weekly decay"])
    dialog:Show()
    dialog:Refresh()
end

ns.OnChange(function()
    if dialog:IsShown() then dialog:Refresh() end
end)
