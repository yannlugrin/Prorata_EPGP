local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Main = ns.Main
local Lists = ns.Lists
local Current = ns.Current
local Ledger = ns.Ledger
local window = Main.Window

-- The History tab: the chosen roster's ledger, the newest first, by player and kind; the entry chosen can be undone.

local LIST_TOP = -62
local ROW_HEIGHT = 20
local SCROLL_BAR_WIDTH = 16
local TIME_WIDTH = 70
local ENTRY_LEFT = TIME_WIDTH + 10
local EMPTY_TEXT_WIDTH = 400
local FILTER_GAP = 8
local PLAYER_FILTER_WIDTH, KIND_FILTER_WIDTH = 140, 130
-- Up to this many names in the Players column; all of them in the tooltip.
local SHOWN_NAMES = 2

-- From right to left.
local COLUMNS = {
    { key = "author", width = 130, label = L["Author"], gap = 12 },
    { key = "amount", width = 74, label = L["Amount"], justify = "RIGHT" },
    { key = "players", width = 200, label = L["Players"] },
}
local columnsWidth = Lists.LayOut(COLUMNS)
local columnByKey = {}
for _, column in ipairs(COLUMNS) do columnByKey[column.key] = column end

-- An EP entry by its reason.
local EP_REASONS = {
    session = L["Session EP"],
    bonus = L["Start bonus"],
    starting = L["Starting EP"],
    correction = L["Correction"],
}

local OUTCOMES = {
    need = L["Need"],
    offSpec = L["Off-spec"],
    greed = L["Greed"],
    disenchant = L["Disenchant"],
    bank = L["Bank"],
}

local USES = { hunter = L["Hunter"], tank = L["Tank"], offHand = L["Off-hand"] }

local DECAYS = { ep = L["EP decay"], gp = L["GP decay"] }

-- The kinds to show, in the filter's order; each says whether an entry is of it.
local KINDS = {
    { key = "ep", label = L["EP"], test = function(e) return e.kind == "ep" end },
    { key = "gp", label = L["GP"], test = function(e) return e.kind == "gp" end },
    { key = "items", label = L["Items"], test = function(e) return e.item ~= nil end },
    { key = "correction", label = L["Corrections"], test = function(e) return e.reason == "correction" end },
    { key = "decay", label = L["Decay"], test = function(e) return e.kind == "decay" end },
    { key = "revert", label = L["Undo"], test = function(e) return e.kind == "revert" end },
    { key = "roster", label = L["Roster changes"], test = function(e) return e.kind == "roster" end },
}

local panel = CreateFrame("Frame", nil, window)
panel:SetAllPoints()
ns.HistoryTab = panel
Main.AddTab(L["History"], panel)

---@type string? the player shown, all without one
local playerFilter
---@type table<string, true> the KINDS keys unticked in the filter, all shown when empty; not saved
local hiddenKinds = {}
---@type boolean whether the undone entries and their undos are listed; not saved
local showUndone = true
---@type string? the entry chosen, to undo
local selected

-- Top bar ----------------------------------------------------------------------------------------

-- The roster the commands use too.
panel.RosterDropdown = Lists.CreateRosterDropdown(panel, Current.Roster, function(id)
    Current.SetRoster(id)
    ns.Changed()
end)

panel.PlayerFilter = ns.Dialogs.CreateDropdown(panel, PLAYER_FILTER_WIDTH)
panel.PlayerFilter:SetPoint("LEFT", panel.RosterDropdown, "RIGHT", FILTER_GAP, 0)
panel.PlayerFilter:SetupMenu(function(_, root)
    if not ns.data then return end
    local guild, roster = Current.Guild(), Current.Roster()
    root:CreateRadio(L["All players"], function() return playerFilter == nil end, function()
        playerFilter = nil
        panel:Refresh()
    end)
    if not roster then return end
    -- Everyone in the roster's ledger, by name.
    local seen, players = {}, {}
    for _, id in ipairs(Ledger.Entries(guild, roster)) do
        for _, guid in ipairs(guild.entries[id].players or {}) do
            if not seen[guid] then
                seen[guid] = true
                players[#players + 1] = { guid = guid, name = ns.Characters.Name(guild, guid) }
            end
        end
    end
    table.sort(players, function(a, b) return a.name:lower() < b.name:lower() end)
    for _, player in ipairs(players) do
        local text = Lists.ClassColoredName(player.name, Lists.ClassOf(guild, player.guid))
        root:CreateRadio(text, function() return playerFilter == player.guid end, function()
            playerFilter = player.guid
            panel:Refresh()
        end)
    end
    -- Long lists scroll.
    root:SetScrollMode(400)
end)

panel.KindFilter = ns.Dialogs.CreateDropdown(panel, KIND_FILTER_WIDTH)
panel.KindFilter:SetPoint("LEFT", panel.PlayerFilter, "RIGHT", FILTER_GAP, 0)
-- A checkbox by kind: the menu stays open to tick several.
panel.KindFilter:SetupMenu(function(_, root)
    root:CreateButton(L["Show all"], function()
        hiddenKinds = {}
        panel:Refresh()
        return MenuResponse.Refresh
    end)
    root:CreateButton(L["Show none"], function()
        for _, kind in ipairs(KINDS) do hiddenKinds[kind.key] = true end
        panel:Refresh()
        return MenuResponse.Refresh
    end)
    root:CreateDivider()
    for _, kind in ipairs(KINDS) do
        root:CreateCheckbox(kind.label, function() return not hiddenKinds[kind.key] end, function()
            hiddenKinds[kind.key] = not hiddenKinds[kind.key] or nil
            panel:Refresh()
        end)
    end
end)
-- "All kinds", the one ticked, "3 kinds" or "No kind".
panel.KindFilter:SetSelectionText(function()
    local shown
    local count = 0
    for _, kind in ipairs(KINDS) do
        if not hiddenKinds[kind.key] then
            count = count + 1
            shown = kind
        end
    end
    if count == #KINDS then return L["All kinds"] end
    if count == 0 then return L["No kind"] end
    if count == 1 then return shown.label end
    return L["%d kinds"]:format(count)
end)

---Whether an entry is of a kind ticked; one of several kinds (an item's GP) is shown when one of them is.
---@param entry table
---@return boolean
local function kindShown(entry)
    if next(hiddenKinds) == nil then return true end
    for _, kind in ipairs(KINDS) do
        if not hiddenKinds[kind.key] and kind.test(entry) then return true end
    end
    return false
end

-- What an entry says ------------------------------------------------------------------------------

---An amount with its sign: "+50", "−10.5".
---@param amount number
---@return string
local function signed(amount)
    return (amount < 0 and "-" or "+") .. ns.Prices.Show(math.abs(amount))
end

---The Entry column: what it is, its item, its note.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return string
local function what(guild, entry)
    local text
    if entry.kind == "ep" then
        text = EP_REASONS[entry.reason] or L["EP"]
    elseif entry.kind == "gp" or entry.kind == "loot" then
        if entry.outcome then
            text = OUTCOMES[entry.outcome] or entry.outcome
            if entry.use then text = ("%s, %s"):format(text, USES[entry.use] or entry.use) end
            if entry.item then text = ("%s %s"):format(entry.item, text) end
        else
            text = entry.reason == "correction" and L["Correction"] or L["GP"]
        end
    elseif entry.kind == "decay" then
        text = DECAYS[entry.only] or L["Decay"]
    elseif entry.kind == "revert" then
        local target = guild.entries[entry.target]
        text = L["%s: %s"]:format(L["Undo"], target and what(guild, target) or "?")
    else
        text = ns.Commands.Describe(guild, entry)
    end
    if entry.note then text = L["%s: %s"]:format(text, entry.note) end
    return text
end

---The players an entry is for: an undo's are its entry's; a decay without players is for everyone.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return string[]? players
local function playersOf(guild, entry)
    if entry.kind == "revert" then
        local target = guild.entries[entry.target]
        return target and playersOf(guild, target)
    end
    return entry.players
end

---Whether the entry is for everyone in the roster's ledger: a decay without players, or its undo.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return boolean
local function forEveryone(guild, entry)
    if entry.kind == "revert" then entry = guild.entries[entry.target] or entry end
    return entry.kind == "decay" and not entry.players
end

---The Amount column: EP or GP given (an undo's, taken back), a decay's percentage.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return string
local function amountOf(guild, entry)
    if entry.kind == "ep" then return L["%s EP"]:format(signed(entry.amount)) end
    if entry.kind == "gp" then return L["%s GP"]:format(signed(entry.amount)) end
    if entry.kind == "decay" then return ("-%s%%"):format(ns.Prices.Show(entry.percent)) end
    if entry.kind == "revert" then
        local target = guild.entries[entry.target]
        if target and (target.kind == "ep" or target.kind == "gp") then
            local format = target.kind == "ep" and L["%s EP"] or L["%s GP"]
            return format:format(signed(-target.amount))
        end
        if target and target.kind == "decay" then return ("+%s%%"):format(ns.Prices.Show(target.percent)) end
    end
    return ""
end

-- List -------------------------------------------------------------------------------------------

local listInset = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
listInset:SetPoint("TOPLEFT", 8, LIST_TOP)
listInset:SetPoint("BOTTOMRIGHT", -6, Lists.FOOTER_SPACE + 8)
panel.ListInset = listInset

panel.ListHeader = Lists.CreateHeader(listInset, { key = "entry", label = L["Entry"], left = ENTRY_LEFT }, COLUMNS,
    columnsWidth)
panel.ListHeader:SetPoint("TOPLEFT", 4, -4)
panel.ListHeader:SetPoint("TOPRIGHT", -4 - SCROLL_BAR_WIDTH, -4)

local timeLabel = panel.ListHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
timeLabel:SetPoint("LEFT", 4, 0)
timeLabel:SetText(L["Time"])

local listBox = CreateFrame("Frame", nil, listInset, "WowScrollBoxList")
listBox:SetPoint("TOPLEFT", panel.ListHeader, "BOTTOMLEFT", 0, -2)
listBox:SetPoint("BOTTOMRIGHT", -4 - SCROLL_BAR_WIDTH, 4)

local listBar = CreateFrame("EventFrame", nil, listInset, "MinimalScrollBar")
listBar:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 6, 0)
listBar:SetPoint("BOTTOMLEFT", listBox, "BOTTOMRIGHT", 6, 0)

panel.EmptyList = listInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
panel.EmptyList:SetPoint("CENTER")
panel.EmptyList:SetWidth(EMPTY_TEXT_WIDTH)

---A line of the list.
---@class Prorata.HistoryEntry
---@field id string
---@field entry Prorata.Entry
---@field undone Prorata.Entry? the undo that reverted it
---@field counted string[]? the players an earlier entry already counted it for

---@class Prorata.HistoryRow: Button
---@field Selected Texture
---@field Time FontString
---@field Entry FontString
---@field Players FontString
---@field Amount FontString
---@field Author FontString
---@field GetElementData fun(self): Prorata.HistoryEntry

---The entry's details: when, who, what, for whom, its state.
---@param row Prorata.HistoryRow
local function showTooltip(row)
    local line = row:GetElementData()
    local guild, entry = Current.Guild(), line.entry
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.Commands.Describe(guild, entry), 1, 1, 1, 1, true)
    GameTooltip:AddLine(L["%s by %s"]:format(ns.Store.FormatDate(entry.time, "long", true), ns.Characters.Name(guild, entry.author)),
        NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b)
    local players = playersOf(guild, entry)
    if players and #players > SHOWN_NAMES then
        local names = {}
        for i, guid in ipairs(players) do names[i] = ns.Characters.Name(guild, guid) end
        table.sort(names, function(a, b) return a:lower() < b:lower() end)
        GameTooltip:AddLine(table.concat(names, ", "), 1, 1, 1, true)
    end
    if entry.note then GameTooltip:AddLine(entry.note, 1, 1, 1, true) end
    if line.undone then
        GameTooltip:AddLine(L["Undone by %s on %s."]:format(ns.Characters.Name(guild, line.undone.author),
            ns.Store.FormatDate(line.undone.time, "long", true)), GRAY_FONT_COLOR:GetRGB())
    end
    if line.counted then
        GameTooltip:AddLine(L["Already counted for %s by an earlier entry."]:format(ns.Commands.Names(guild, line.counted)),
            GRAY_FONT_COLOR.r, GRAY_FONT_COLOR.g, GRAY_FONT_COLOR.b, true)
    end
    GameTooltip:Show()
end

---@param row Prorata.HistoryRow
local function createRow(row)
    row.Selected = Lists.CreateRowHighlight(row)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    row.Time = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.Time:SetPoint("LEFT", 4, 0)
    row.Time:SetWidth(TIME_WIDTH)
    row.Time:SetJustifyH("LEFT")

    row.Entry = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.Entry:SetPoint("LEFT", ENTRY_LEFT, 0)
    row.Entry:SetPoint("RIGHT", row, "RIGHT", -columnsWidth - 6, 0)
    row.Entry:SetJustifyH("LEFT")
    row.Entry:SetWordWrap(false)

    for _, key in ipairs({ "Players", "Amount", "Author" }) do
        local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Lists.Place(text, row, columnByKey[key:lower()])
        text:SetWordWrap(false)
        row[key] = text
    end

    row:SetScript("OnClick", function(self)
        local id = self:GetElementData().id
        selected = selected ~= id and id or nil
        panel:Refresh()
    end)
    row:SetScript("OnEnter", showTooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

---@param row Prorata.HistoryRow
---@param line Prorata.HistoryEntry
local function initRow(row, line)
    if not row.Time then createRow(row) end
    local guild, entry = Current.Guild(), line.entry
    row.Selected:SetShown(line.id == selected)
    row.Time:SetText(ns.Store.FormatDate(entry.time, "noYear", true))
    row.Entry:SetText(what(guild, entry))

    local players = playersOf(guild, entry)
    local text = ""
    if players then
        local names = {}
        for i = 1, math.min(#players, SHOWN_NAMES) do
            names[i] = Lists.ClassColoredName(ns.Characters.Name(guild, players[i]), Lists.ClassOf(guild, players[i]))
        end
        text = table.concat(names, ", ")
        if #players > SHOWN_NAMES then text = L["%s and %d more"]:format(text, #players - SHOWN_NAMES) end
    elseif forEveryone(guild, entry) then
        text = L["Everyone"]
    end
    row.Players:SetText(text)
    row.Amount:SetText(amountOf(guild, entry))
    row.Author:SetText(ns.Characters.Name(guild, entry.author))

    -- An undone entry, and one that counted for no one, are greyed.
    local grey = line.undone ~= nil
    for _, region in ipairs({ row.Time, row.Entry, row.Players, row.Amount, row.Author }) do
        region:SetAlpha(grey and 0.45 or 1)
    end
end

local listView = CreateScrollBoxListLinearView()
listView:SetElementExtent(ROW_HEIGHT)
listView:SetElementInitializer("Button", initRow)
ScrollUtil.InitScrollBoxListWithScrollBar(listBox, listBar, listView)

-- Footer -----------------------------------------------------------------------------------------

local footer = Lists.CreateFooter(panel)

panel.Counts = footer.Content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
panel.Counts:SetPoint("LEFT", 10, 0)
panel.Counts:SetJustifyH("LEFT")

panel.ShowUndone = ns.Dialogs.CreateCheckbox(footer.Content, L["Show undone entries"], panel.Counts, "RIGHT", 16, 0)
panel.ShowUndone.Text:SetFontObject("GameFontHighlightSmall")
Lists.ClickableLabel(panel.ShowUndone)
panel.ShowUndone:SetScript("OnClick", function(self)
    showUndone = self:GetChecked()
    panel:Refresh()
end)

---Whether the entry can be undone: written by Prorata, not an undo, not a roster change, not undone yet, its roster
---active.
---@param guild Prorata.Guild
---@param id string?
---@return boolean
local function canUndo(guild, id)
    local entry = id and guild.entries[id]
    if not entry or entry.kind == "revert" or entry.kind == "roster" then return false end
    local roster = guild.rosters[entry.roster]
    return roster ~= nil and not roster.archived and not Ledger.RevertedSet(guild, entry.roster)[id]
end

panel.UndoButton = Lists.CreateButton(footer.Content, L["Undo"])
panel.UndoButton:SetPoint("RIGHT", -6, 0)
panel.UndoButton:SetScript("OnClick", function()
    local guild, id = Current.Guild(), selected
    if not canUndo(guild, id) then return end
    local text = L["Undo this entry? %s"]:format(ns.Commands.Describe(guild, guild.entries[id]))
    StaticPopup_ShowGenericConfirmation((text:gsub("%%", "%%%%")), function()
        if not Current.Can("epgp") or not canUndo(guild, id) then return end
        Ledger.Revert(guild, id, Current.Now(), Current.Player())
        ns.Print(L["Undone: %s"]:format(ns.Commands.Describe(guild, guild.entries[id])))
        ns.Changed()
    end)
end)

-- No roster --------------------------------------------------------------------------------------

-- In place of the list and the footer while the guild has no roster, or none is chosen.
panel.NoRoster = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
panel.NoRoster:SetPoint("TOPLEFT", listInset)
panel.NoRoster:SetPoint("BOTTOMRIGHT", footer)
panel.NoRoster:Hide()

panel.NoRoster.Text = panel.NoRoster:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
panel.NoRoster.Text:SetPoint("CENTER")
panel.NoRoster.Text:SetWidth(EMPTY_TEXT_WIDTH)
panel.NoRoster.Text:SetText(L["Choose a roster above to see its history."])

-- Refresh ----------------------------------------------------------------------------------------

---@type string? the roster shown last; another one clears the player and the entry chosen
local shownRoster

---Shows the chosen roster's ledger, filtered.
function panel:Refresh()
    if not ns.data then return end
    local guild, roster = Current.Guild(), Current.Roster()
    self.RosterDropdown:GenerateMenu()
    if roster ~= shownRoster then
        shownRoster, playerFilter, selected = roster, nil, nil
    end
    self.NoRoster:SetShown(roster == nil)
    for _, region in ipairs({ listInset, footer, self.PlayerFilter, self.KindFilter }) do
        region:SetShown(roster ~= nil)
    end
    if not roster then return end

    local ids = Ledger.Entries(guild, roster)
    local skipped = Ledger.Skipped(guild, roster, ids)
    -- Each undone entry's undo.
    local undos = {}
    for _, id in ipairs(ids) do
        local entry = guild.entries[id]
        if entry.kind == "revert" then undos[entry.target] = entry end
    end

    local lines = {}
    for i = #ids, 1, -1 do
        local id = ids[i]
        local entry = guild.entries[id]
        local undone = undos[id]
        local hidden = not showUndone and (undone ~= nil or entry.kind == "revert")
        if not hidden and kindShown(entry) then
            local players = playersOf(guild, entry)
            local forPlayer = not playerFilter or forEveryone(guild, entry)
            if not forPlayer and players then
                for _, guid in ipairs(players) do
                    if guid == playerFilter then forPlayer = true break end
                end
            end
            if forPlayer then
                local counted
                local skip = skipped[id]
                if type(skip) == "table" then
                    counted = {}
                    for guid in pairs(skip) do counted[#counted + 1] = guid end
                end
                lines[#lines + 1] = { id = id, entry = entry, undone = undone, counted = counted }
            end
        end
    end
    listBox:SetDataProvider(CreateDataProvider(lines), ScrollBoxConstants.RetainScrollPosition)
    self.EmptyList:SetShown(lines[1] == nil)
    self.EmptyList:SetText(#ids == 0 and L["The ledger of this roster is empty."] or L["No entry matches."])
    self.Counts:SetText(L["%d entries"]:format(#lines))
    self.ShowUndone:SetChecked(showUndone)
    self.PlayerFilter:GenerateMenu()
    self.KindFilter:GenerateMenu()

    Lists.SetAllowed(self.UndoButton, "epgp", canUndo(guild, selected), not guild.rosters[roster].archived)
end

panel:SetScript("OnShow", panel.Refresh)
ns.OnChange(function()
    if panel:IsVisible() then panel:Refresh() end
end)

-- Skin -------------------------------------------------------------------------------------------

ns.Skin.Apply(function(S)
    S.Inset(listInset)
    S.Inset(panel.NoRoster)
    S.ScrollBar(listBar)
end)
