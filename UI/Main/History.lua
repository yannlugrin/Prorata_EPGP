local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Main = ns.Main
local Lists = ns.Lists
local Current = ns.Current
local Ledger = ns.Ledger
local window = Main.Window

-- The History tab: the chosen roster's ledger, the newest first, by player, kind and session; the entry chosen can be
-- undone.

local LIST_TOP = -62
local ROW_HEIGHT = 20
local SCROLL_BAR_WIDTH = 16
local TIME_WIDTH = 70
local ENTRY_LEFT = TIME_WIDTH + 10
local EMPTY_TEXT_WIDTH = 400
local FILTER_GAP = 8
local PLAYER_FILTER_WIDTH, KIND_FILTER_WIDTH = 140, 130
local CLEAR_BUTTON_SIZE = 24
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

-- Why a player got no session EP: the Raid tab's tags.
local SKIP_REASONS = {
    offline = L["Offline"],
    zone = L["Other zone"],
    today = L["Rewarded today"],
    withheld = L["Held back"],
    unconfirmed = L["Not confirmed"],
}

local OUTCOMES = {
    need = L["Need"],
    offSpec = L["Off-spec"],
    greed = L["Greed"],
    disenchant = L["Disenchant"],
    bank = L["Bank"],
    given = L["Given"],
    random = L["Random"],
}

local USES = { hunter = L["Hunter"], tank = L["Tank"], offHand = L["Off-hand"] }

local DECAYS = { ep = L["EP decay"], gp = L["GP decay"] }

-- In front of an entry not confirmed (Registry.Status): an icon, the tooltip saying why.
local STATUS_ICONS = {
    unconfirmed = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:12:12|t ",
    conflict = "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:14:14|t ",
}

---Whether an entry is an amend of an entry of that kind: a player's part in a session (ep), an award (gp).
---@param e Prorata.Entry
---@param kind Prorata.EntryKind
---@return boolean
local function amendOf(e, kind)
    local target = e.kind == "amend" and Current.Guild().entries[e.target]
    return target and target.kind == kind or false
end

-- The kinds to show, in the filter's order; each says whether an entry is of it.
local KINDS = {
    { key = "ep", label = L["EP"], test = function(e) return e.kind == "ep" or amendOf(e, "ep") end },
    { key = "gp", label = L["GP"], test = function(e) return e.kind == "gp" or amendOf(e, "gp") end },
    { key = "items", label = L["Items"], test = function(e) return e.item ~= nil end },
    { key = "correction", label = L["Corrections"], test = function(e) return e.reason == "correction" end },
    { key = "decay", label = L["Decay"], test = function(e) return e.kind == "decay" end },
    { key = "revert", label = L["Undo"], test = function(e) return e.kind == "revert" end },
    { key = "session", label = L["Sessions"], test = function(e) return e.kind == "session" end },
    { key = "roster", label = L["Roster changes"], test = function(e) return e.kind == "roster" end },
}

---@class Prorata.HistoryTab: Frame
local panel = CreateFrame("Frame", nil, window)
panel:SetAllPoints()
ns.HistoryTab = panel
Main.AddTab(L["History"], panel)

---@type string? the player shown, all without one
local playerFilter
---@type string? the session shown, by its ID: its start, changes, players' parts, awards, loot, amends and undos
local sessionFilter
---@type table<string, true> the KINDS keys unticked in the filter, all shown when empty; not saved
local hiddenKinds = {}
---@type boolean whether the undone entries, their undos and the amended entries are listed; not saved
local showUndone = true
---@type string? the entry chosen, to undo
local selected
---@type table<string, Prorata.Entry> the shown roster's last amend of each entry, by the amended entry's ID
local amends = {}
---@type table<string, true> the entries tied to the one chosen, by ID: what it amends or undoes, and what amends or undoes it
local related = {}
---@type table<string, true> the lines of the chosen entry's chain that can be undone, by ID
local undoable = {}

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

-- The raid shown, picked in the Raids or Raid tab (Show in History): its label, and a button back to every entry.
-- Too many raids for a dropdown.
panel.SessionClear = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
panel.SessionClear:SetSize(CLEAR_BUTTON_SIZE, CLEAR_BUTTON_SIZE)
panel.SessionClear:SetPoint("LEFT", panel.KindFilter, "RIGHT", FILTER_GAP, 0)
panel.SessionClear:SetScript("OnClick", function()
    sessionFilter = nil
    panel:Refresh()
end)
panel.SessionClear:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(L["All sessions"], 1, 1, 1, 1, true)
    GameTooltip:Show()
end)
panel.SessionClear:SetScript("OnLeave", GameTooltip_Hide)
panel.SessionShown = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
panel.SessionShown:SetPoint("LEFT", panel.SessionClear, "RIGHT", 2, 0)
panel.SessionShown:SetJustifyH("LEFT")
panel.SessionShown:SetWordWrap(false)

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
        text = entry.standby and L["Standby EP"] or EP_REASONS[entry.reason] or L["EP"]
        if entry.skip then
            text = L["%s: %s"]:format(text, SKIP_REASONS[entry.skip] or entry.skip)
        elseif entry.bonus then
            text = L["Session EP and start bonus"]
        end
    elseif entry.kind == "amend" then
        local target = guild.entries[entry.target]
        if not target then return L["Amended: %s"]:format("?") end
        text = L["Amended: %s"]:format(what(guild, Ledger.Amended(target, entry)))
    elseif entry.kind == "gp" or entry.kind == "loot" then
        if entry.outcome then
            text = OUTCOMES[entry.outcome] or entry.outcome
            if entry.use then text = ("%s, %s"):format(text, USES[entry.use] or entry.use) end
            if entry.temporary then text = L["%s, temporary price"]:format(text) end
            if entry.item then text = ("%s %s"):format(entry.item, text) end
        else
            text = entry.reason == "correction" and L["Correction"] or L["GP"]
        end
    elseif entry.kind == "decay" then
        text = DECAYS[entry.only] or L["Decay"]
    elseif entry.kind == "revert" then
        local target = guild.entries[entry.target]
        text = L["Undo: %s"]:format(target and what(guild, target) or "?")
    else
        text = ns.Commands.Describe(guild, entry)
    end
    if entry.note then text = L["%s: %s"]:format(text, entry.note) end
    return text
end

---The players an entry is for: an undo's are its entry's, an amend's too but an award's amend, its winner; a decay
---without players is for everyone.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return string[]? players
local function playersOf(guild, entry)
    if entry.kind == "revert" or entry.kind == "amend" then
        local target = guild.entries[entry.target]
        if target and entry.kind == "amend" and Ledger.IsAward(target) then
            return { Ledger.AwardValues(target, entry).player }
        end
        return target and playersOf(guild, target)
    end
    return entry.players
end

---Whether the entry is for everyone in the roster's ledger: a decay without players, or its undo.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return boolean
local function forEveryone(guild, entry)
    for _ = 1, 50 do
        if entry.kind ~= "revert" then break end
        entry = guild.entries[entry.target] or entry
    end
    return entry.kind == "decay" and not entry.players
end

---An EP entry's EP, as its last amend sets it when `amended`; nil for a player skipped.
---@param id string
---@param entry Prorata.Entry
---@param amended boolean
---@return number?
local function epOf(id, entry, amended)
    local amount, bonus, skip = Ledger.Values(entry, amended and amends[id] or nil)
    if skip then return nil end
    return amount + (bonus or 0)
end

---The Amount column: EP or GP given, a decay's percentage, an amend's EP, which replaces its entry's. An undo has none:
---it applies nothing, its entry just no longer counts (greyed).
---@param line Prorata.HistoryEntry
---@return string
local function amountOf(line)
    local entry = line.entry
    if entry.kind == "ep" then
        local ep = epOf(line.id, entry, false)
        return ep and L["%s EP"]:format(signed(ep)) or ""
    end
    if entry.kind == "amend" then
        local target = Current.Guild().entries[entry.target]
        -- An award's: its GP, none for an outcome without.
        if target and Ledger.IsAward(target) then
            local amount = Ledger.AwardValues(target, entry).amount
            return amount and L["%s GP"]:format(signed(amount)) or ""
        end
        return entry.skip and "" or L["%s EP"]:format(signed(entry.amount + (entry.bonus or 0)))
    end
    if entry.kind == "gp" then return L["%s GP"]:format(signed(entry.amount)) end
    if entry.kind == "decay" then return ("-%s%%"):format(ns.Prices.Show(entry.percent)) end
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
---@field amended Prorata.Entry? its last amend
---@field counted string[]? the players an earlier entry already counted it for

---@class Prorata.HistoryRow: Button
---@field Selected Texture
---@field Related Texture
---@field Undoable Texture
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
    GameTooltip:AddLine(L["%s by %s"]:format(ns.Store.FormatDate(ns.Sessions.When(entry), "long", true), ns.Characters.Name(guild, entry.author)),
        NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b)
    local players = playersOf(guild, entry)
    if players and #players > SHOWN_NAMES then
        local names = {}
        for i, guid in ipairs(players) do names[i] = ns.Characters.Name(guild, guid) end
        table.sort(names, function(a, b) return a:lower() < b:lower() end)
        GameTooltip:AddLine(table.concat(names, ", "), 1, 1, 1, true)
    end
    if entry.note then GameTooltip:AddLine(entry.note, 1, 1, 1, true) end
    -- A session's start, or a change of its leader or master looter: the group members who witnessed it.
    if type(entry.witnesses) == "table" and entry.witnesses[1] then
        local witnesses = {}
        for i, w in ipairs(entry.witnesses) do witnesses[i] = ns.Characters.Name(guild, w.by) end
        GameTooltip:AddLine(L["Witnessed by %s."]:format(table.concat(witnesses, ", ")), NORMAL_FONT_COLOR.r,
            NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true)
    end
    if line.amended and not line.undone then
        GameTooltip:AddLine(L["Amended by %s on %s."]:format(ns.Characters.Name(guild, line.amended.author),
            ns.Store.FormatDate(line.amended.time, "long", true)), GRAY_FONT_COLOR:GetRGB())
    end
    if line.undone then
        GameTooltip:AddLine(L["Undone by %s on %s."]:format(ns.Characters.Name(guild, line.undone.author),
            ns.Store.FormatDate(line.undone.time, "long", true)), GRAY_FONT_COLOR:GetRGB())
    end
    if undoable[line.id] then GameTooltip:AddLine(L["This line of the chain can be undone."], NORMAL_FONT_COLOR:GetRGB()) end
    if line.counted then
        GameTooltip:AddLine(L["Already counted for %s by an earlier entry."]:format(ns.Commands.Names(guild, line.counted)),
            GRAY_FONT_COLOR.r, GRAY_FONT_COLOR.g, GRAY_FONT_COLOR.b, true)
    end
    local status = ns.Registry.Status(guild, entry)
    if status == "unconfirmed" then
        GameTooltip:AddLine(L["Not confirmed yet: its author's key isn't registered in the guild yet."],
            GRAY_FONT_COLOR.r, GRAY_FONT_COLOR.g, GRAY_FONT_COLOR.b, true)
    elseif status == "conflict" then
        GameTooltip:AddLine(L["Conflict: signed with a key not endorsed for %s, while another of their keys is. An officer should check it; it clears once that key is endorsed."]
            :format(ns.Characters.Name(guild, entry.author)), RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b, true)
    end
    GameTooltip:Show()
end

---@param row Prorata.HistoryRow
local function createRow(row)
    row.Selected = Lists.CreateRowHighlight(row)
    -- Fainter: an entry tied to the one chosen.
    row.Related = Lists.CreateRowHighlight(row)
    row.Related:SetAlpha(0.35)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    -- A bar on the left: a line of the chosen entry's chain that can be undone.
    row.Undoable = Lists.CreateRowMark(row)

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
    row.Related:SetShown(line.id ~= selected and related[line.id] == true)
    row.Undoable:SetShown(undoable[line.id] == true)
    row.Time:SetText(ns.Store.FormatDate(ns.Sessions.When(entry), "noYear", true))
    row.Entry:SetText((STATUS_ICONS[ns.Registry.Status(guild, entry)] or "") .. what(guild, entry))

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
    row.Amount:SetText(amountOf(line))
    row.Author:SetText(ns.Characters.Name(guild, entry.author))

    -- What the *Show undone entries* box hides is greyed: an undone entry, its undo, and an amended entry.
    local grey = line.undone ~= nil or line.amended ~= nil or entry.kind == "revert"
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

-- Why *Undo* is disabled on an entry something else replaces.
local REPLACED = {
    amended = L["An amend replaces this entry: undo its last amend first."],
    superseded = L["Only the last step of this chain can be undone, or its last undo."],
}

---Whether the entry can be undone (Ledger.CanRevert): not a change (a roster's, a session's end; a session's start
---undoes the whole session), not undone
---yet, its roster active, and its chain's step that can be undone: the last in effect, or the last undo (a redo).
---@param guild Prorata.Guild
---@param id string?
---@return boolean
---@return string? why the text saying why, when something else replaces the entry
local function canUndo(guild, id)
    local entry = id and guild.entries[id]
    if not entry or not guild.rosters[entry.roster] then return false end
    local ok, err = Ledger.CanRevert(guild, id)
    return ok, err and REPLACED[err]
end

-- Everyone's: the ledger as text to copy.
panel.ExportButton = Lists.CreateButton(footer.Content, L["Export"])
panel.ExportButton:SetPoint("RIGHT", -6, 0)
panel.ExportButton:SetScript("OnClick", function()
    ns.ExportDialog.Open("ledger", Current.Roster())
end)

panel.UndoButton = Lists.CreateButton(footer.Content, L["Undo"])
panel.UndoButton:SetPoint("RIGHT", panel.ExportButton, "LEFT", -4, 0)
-- Disabled, it still says why.
panel.UndoButton:SetMotionScriptsWhileDisabled(true)
panel.UndoButton:HookScript("OnEnter", function(self)
    local why = select(2, canUndo(Current.Guild(), selected))
    if not why then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(why, 1, 1, 1, 1, true)
    GameTooltip:Show()
end)
panel.UndoButton:HookScript("OnLeave", GameTooltip_Hide)
panel.UndoButton:SetScript("OnClick", function()
    local guild, id = Current.Guild(), selected
    if not canUndo(guild, id) then return end
    local entry = guild.entries[id]
    local text = ns.Ledger.IsSessionStart(entry)
        and L["Undo this whole session? Its EP, amends, awards and loot stop counting. %s"]:format(
            ns.Commands.Describe(guild, entry))
        or L["Undo this entry? %s"]:format(ns.Commands.Describe(guild, entry))
    StaticPopup_ShowGenericConfirmation((text:gsub("%%", "%%%%")), function()
        if not Current.CanUndo(guild, guild.entries[id]) or not canUndo(guild, id) then return end
        Ledger.Revert(guild, id, Current.Now(), Current.Player())
        ns.Print(L["Undone: %s"]:format(ns.Commands.Describe(guild, guild.entries[id])))
        ns.Changed()
    end)
end)

---The award an entry chosen is or changes, to edit: an award, or an amend of one; nil once the award is undone.
---@param guild Prorata.Guild
---@param id string?
---@return string? award
local function awardToEdit(guild, id)
    local entry = id and guild.entries[id]
    if entry and entry.kind == "amend" then id, entry = entry.target, guild.entries[entry.target] end
    if not entry or not Ledger.IsAward(entry) or not Ledger.AwardNow(guild, id) then return nil end
    return id
end

-- An award chosen, or a change of it: its winner, outcome, GP and use, in the award dialog.
panel.EditButton = Lists.CreateButton(footer.Content, L["Edit"])
panel.EditButton:SetScript("OnClick", function()
    local id = awardToEdit(Current.Guild(), selected)
    if id then ns.AwardDialog.Edit(id) end
end)

-- A session left open (its leader gone to bed): an officer, or its leader, ends it from its history.
panel.EndButton = Lists.CreateButton(footer.Content, L["End session"])
panel.EndButton:SetScript("OnClick", function()
    if sessionFilter then ns.SessionView.ConfirmEnd(sessionFilter) end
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
        shownRoster, playerFilter, sessionFilter, selected = roster, nil, nil, nil
    end
    if sessionFilter and not guild.sessions[sessionFilter] then sessionFilter = nil end
    self.NoRoster:SetShown(roster == nil)
    for _, region in ipairs({ listInset, footer, self.PlayerFilter, self.KindFilter }) do
        region:SetShown(roster ~= nil)
    end
    self.SessionClear:SetShown(roster ~= nil and sessionFilter ~= nil)
    self.SessionShown:SetShown(roster ~= nil and sessionFilter ~= nil)
    self.SessionShown:SetText(sessionFilter and L["Raid: %s"]:format(Lists.SessionLabel(guild, sessionFilter)) or "")
    -- Up to the panel's right edge, cut beyond.
    local right, left = self:GetRight(), self.SessionClear:GetRight()
    if right and left then self.SessionShown:SetWidth(math.max(0, right - 14 - left - 2)) end
    if not roster then return end

    local ids = Ledger.Entries(guild, roster)
    local skipped = Ledger.Skipped(guild, roster, ids)
    -- Each undone entry's undo: the one that counts, not undone itself.
    local undos, reverted = {}, Ledger.RevertedSet(guild, roster)
    amends = Ledger.Amends(guild, roster, reverted)
    for _, id in ipairs(ids) do
        local entry = guild.entries[id]
        if entry.kind == "revert" and reverted[entry.target] and not reverted[id] then undos[entry.target] = entry end
    end
    -- An undone session's entries: its start's undo undid them.
    for _, id in ipairs(ids) do
        local entry = guild.entries[id]
        local session = type(entry.session) == "string" and guild.sessions[entry.session]
        if reverted[id] and not undos[id] and entry.kind ~= "revert" and session and undos[session.start] then
            undos[id] = undos[session.start]
        end
    end

    -- The entry chosen's family: the entry first written, and every amend and undo that leads back to it.
    local function rootOf(id)
        for _ = 1, 10 do
            local entry = guild.entries[id]
            if not entry or not entry.target or not guild.entries[entry.target] then break end
            id = entry.target
        end
        return id
    end
    related, undoable = {}, {}
    if selected and guild.entries[selected] then
        local root = rootOf(selected)
        local chains = Ledger.Chains(guild, roster, reverted, ids)
        for _, id in ipairs(ids) do
            if rootOf(id) == root then
                related[id] = true
                if Ledger.CanRevert(guild, id, reverted, chains) then undoable[id] = true end
            end
        end
    end

    local lines = {}
    for i = #ids, 1, -1 do
        local id = ids[i]
        local entry = guild.entries[id]
        local undone = undos[id]
        -- Unticked, the entries that no longer count as written go: undone, their undos, and the amended ones.
        local hidden = not showUndone and (undone ~= nil or entry.kind == "revert" or amends[id] ~= nil)
        if not hidden and kindShown(entry) and (not sessionFilter or entry.session == sessionFilter) then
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
                lines[#lines + 1] = { id = id, entry = entry, undone = undone, counted = counted, amended = amends[id] }
            end
        end
    end
    listBox:SetDataProvider(CreateDataProvider(lines), ScrollBoxConstants.RetainScrollPosition)
    self.EmptyList:SetShown(lines[1] == nil)
    self.EmptyList:SetText(#ids == 0 and L["The ledger of this roster is empty."] or L["No entry matches."])
    -- What this account wrote and hasn't signed yet: signed in the background, outside combat.
    local toSign = ns.Signing.Pending(guild)
    local counts = toSign > 0 and L["%d entries, %d to sign"]:format(#lines, toSign) or L["%d entries"]:format(#lines)
    local parts = { counts }
    -- A session shown: its leader and master looter now, its players and the items given in it.
    if sessionFilter then
        local session = guild.sessions[sessionFilter]
        local items = 0
        for _, line in ipairs(lines) do
            if line.entry.item and not line.undone and line.entry.kind ~= "revert" then items = items + 1 end
        end
        local players = 0
        for _ in pairs(ns.Sessions.Players(guild, sessionFilter)) do players = players + 1 end
        local who = L["Led by %s"]:format(ns.Characters.Name(guild, session.leader))
        if session.looter then who = L["%s, master looter %s"]:format(who, ns.Characters.Name(guild, session.looter)) end
        parts[#parts + 1] = who
        parts[#parts + 1] = L["%d players, %d items"]:format(players, items)
    end
    -- Received by sync, waiting for their signature check: checked in the background, outside combat.
    local toCheck = ns.Checking.Pending(guild)
    if toCheck > 0 then parts[#parts + 1] = L["%d to check"]:format(toCheck) end
    -- Catching up with the guild: entries coming in, or parents still missing.
    parts[#parts + 1] = ns.Live.SyncStatus(guild)
    self.Counts:SetText(table.concat(parts, " · "))
    self.ShowUndone:SetChecked(showUndone)
    self.PlayerFilter:GenerateMenu()
    self.KindFilter:GenerateMenu()

    local undoShown = Lists.SetAllowed(self.UndoButton, "epgp", (canUndo(guild, selected)),
        not guild.rosters[roster].archived, selected ~= nil and Current.CanUndo(guild, guild.entries[selected]))
    -- Left of Undo: Edit, for an award chosen or a change of it, by whoever may undo it.
    local editing = awardToEdit(guild, selected)
    local editShown = Lists.SetAllowed(self.EditButton, "epgp", nil, editing ~= nil and not guild.rosters[roster].archived,
        editing ~= nil and Current.CanUndo(guild, guild.entries[editing]))
    self.EditButton:ClearAllPoints()
    self.EditButton:SetPoint("RIGHT", undoShown and self.UndoButton or self.ExportButton, "LEFT", -4, 0)
    -- The session shown, still open: an officer or its leader ends it. Not undone: an undone one is over already.
    self.EndButton:SetShown(ns.SessionView.CanEnd(guild, sessionFilter))
    self.EndButton:ClearAllPoints()
    self.EndButton:SetPoint("RIGHT", editShown and self.EditButton or undoShown and self.UndoButton
        or self.ExportButton, "LEFT", -4, 0)
end

---Opens the History tab on an entry (the Audit tab): its roster chosen, every filter cleared, the entry chosen and
---scrolled to, to undo it from there.
---@param id string
function panel:ShowEntry(id)
    local entry = Current.Guild().entries[id]
    if not entry or not entry.roster then return end
    Current.SetRoster(entry.roster)
    shownRoster, playerFilter, sessionFilter, hiddenKinds, showUndone, selected = entry.roster, nil, nil, {}, true, id
    Main.SelectTab(self)
    self:Refresh()
    listBox:ScrollToElementDataByPredicate(function(line) return line.id == id end, ScrollBoxConstants.AlignCenter)
end

---Opens the History tab on a player's entries in a roster (the player card): that roster chosen, the player filter
---set, the other filters cleared.
---@param guid string
---@param roster string
function panel:ShowPlayer(guid, roster)
    Current.SetRoster(roster)
    shownRoster, playerFilter, sessionFilter, hiddenKinds, showUndone, selected = roster, guid, nil, {}, true, nil
    Main.Window:Show()
    Main.SelectTab(self)
    self:Refresh()
end

---Opens the History tab on a session (the Raids and Raid tabs): its roster chosen, the session filter set, the other filters
---cleared.
---@param id string
function panel:ShowSession(id)
    local session = Current.Guild().sessions[id]
    if not session then return end
    Current.SetRoster(session.roster)
    shownRoster, playerFilter, sessionFilter, hiddenKinds, showUndone, selected = session.roster, nil, id, {}, true, nil
    Main.Window:Show()
    Main.SelectTab(self)
    self:Refresh()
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
