local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Main = ns.Main
local Lists = ns.Lists
local Current = ns.Current
local Sessions = ns.Sessions
local SessionView = ns.SessionView
local window = Main.Window

-- The Raids tab: the chosen roster's raids, grouped by day, the newest day first and each day's raids by their start,
-- each named after the leader who started it. Click one: its players, the EP they got or why not, and its items, as
-- the Raid tab shows them.

local TOP_Y = -38
local INFO_TOP = -68
local LIST_TOP = -62
local DETAIL_TOP = -100
local ROW_HEIGHT = 22
local TIME_WIDTH = 44
local NAME_LEFT = 6 + TIME_WIDTH + 6
local SEARCH_WIDTH = 200
local EMPTY_TEXT_WIDTH = 400

-- From right to left.
local COLUMNS = {
    { key = "state", width = 110, label = L["State"], gap = 12 },
    { key = "items", width = 70, label = L["Items"], justify = "RIGHT" },
    { key = "players", width = 70, label = L["Players"], justify = "RIGHT" },
}
local columnsWidth = Lists.LayOut(COLUMNS)
local columnByKey = {}
for _, column in ipairs(COLUMNS) do columnByKey[column.key] = column end

-- The game's weekday names, Sunday first as date("*t").wday counts.
local WEEKDAYS = { "SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY" }

local panel = CreateFrame("Frame", nil, window)
panel:SetAllPoints()
Main.AddTab(L["Raids"], panel)

---@type string? the raid opened, by session ID
local opened
---@type string the text searched, lower case
local search = ""

---A day's heading: "Monday 14/12/2026".
---@param t number
---@return string
local function dayText(t)
    local name = _G["WEEKDAY_" .. WEEKDAYS[date("*t", t).wday]]
    local day = ns.Store.FormatDate(t, "long")
    return type(name) == "string" and ("%s %s"):format(name, day) or day
end

-- Top bar ----------------------------------------------------------------------------------------

-- The roster the other tabs and the commands use too.
panel.RosterDropdown, panel.RosterLabel = Lists.CreateRosterDropdown(panel, Current.Roster, function(id)
    Current.SetRoster(id)
    ns.Changed()
end)

panel.Search = CreateFrame("EditBox", nil, panel, "SearchBoxTemplate")
panel.Search:SetSize(SEARCH_WIDTH, 20)
panel.Search:SetPoint("TOPRIGHT", -14, TOP_Y + 10)
panel.Search:SetAutoFocus(false)
panel.Search.Instructions:SetText(L["Search: leader or date"])
panel.Search:HookScript("OnTextChanged", function(self)
    search = self:GetText():lower()
    panel:Refresh()
end)
ns.Skin.Apply(function(S) S.EditBox(panel.Search) end)

-- A raid opened: its name, then who started and led it and what it gave.
panel.Title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
panel.Title:SetPoint("TOPLEFT", Lists.TOP_BAR_LEFT + 6, TOP_Y)
panel.Title:SetPoint("RIGHT", -16, 0)
panel.Title:SetJustifyH("LEFT")
panel.Title:SetWordWrap(false)

panel.Amounts = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
panel.Amounts:SetPoint("TOPRIGHT", -16, INFO_TOP)
panel.Amounts:SetJustifyH("RIGHT")

panel.Info = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
panel.Info:SetPoint("TOPLEFT", 16, INFO_TOP)
panel.Info:SetPoint("RIGHT", panel.Amounts, "LEFT", -16, 0)
panel.Info:SetJustifyH("LEFT")
panel.Info:SetWordWrap(false)

-- The list ----------------------------------------------------------------------------------------

---A line of the list: a day's heading, or one of its raids.
---@class Prorata.RaidLine
---@field day string? the heading
---@field id string? the raid, by session ID
---@field players number?
---@field items number? the items given, not undone
---@field state string?

---@class Prorata.RaidRow: Button
---@field Day FontString
---@field Time FontString
---@field Name FontString the leader who started it
---@field players FontString
---@field items FontString
---@field state FontString
---@field GetElementData fun(self): Prorata.RaidLine

---Who started and led the raid, and what it gave.
---@param row Prorata.RaidRow
local function showRaidTooltip(row)
    local line = row:GetElementData()
    if not line.id then return end
    local guild = Current.Guild()
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(SessionView.InfoText(guild, line.id, false), 1, 1, 1, 1, true)
    GameTooltip:AddLine(SessionView.AmountsText(guild, line.id), nil, nil, nil, true)
    GameTooltip:AddLine(L["Click: its players and items."], GREEN_FONT_COLOR:GetRGB())
    GameTooltip:Show()
end

---@param row Prorata.RaidRow
---@param line Prorata.RaidLine
local function initRow(row, line)
    if not row.Name then
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.Day = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        row.Day:SetPoint("LEFT", 6, 0)
        row.Time = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.Time:SetPoint("LEFT", 6, 0)
        row.Time:SetWidth(TIME_WIDTH)
        row.Time:SetJustifyH("LEFT")
        row.Name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.Name:SetPoint("LEFT", NAME_LEFT, 0)
        row.Name:SetPoint("RIGHT", row, "RIGHT", -columnsWidth - 6, 0)
        row.Name:SetJustifyH("LEFT")
        row.Name:SetWordWrap(false)
        for _, key in ipairs({ "players", "items", "state" }) do
            row[key] = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Lists.Place(row[key], row, columnByKey[key])
            row[key]:SetWordWrap(false)
        end
        row:SetScript("OnClick", function(self)
            local id = self:GetElementData().id
            if not id then return end
            opened = id
            GameTooltip_Hide()
            panel:Refresh()
        end)
        row:SetScript("OnEnter", showRaidTooltip)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
    local heading = line.day ~= nil
    row:GetHighlightTexture():SetAlpha(heading and 0 or 1)
    row.Day:SetShown(heading)
    for _, region in ipairs({ row.Time, row.Name, row.players, row.items, row.state }) do
        region:SetShown(not heading)
    end
    if heading then
        row.Day:SetText(line.day)
        return
    end
    local guild = Current.Guild()
    local session = guild.sessions[line.id]
    row.Time:SetText(date("%H:%M", session.started))
    row.Name:SetText(Lists.ClassColoredName(ns.Characters.Name(guild, session.startedBy),
        Lists.ClassOf(guild, session.startedBy)))
    row.players:SetText(("%d"):format(line.players))
    row.items:SetText(("%d"):format(line.items))
    row.state:SetText(line.state)
end

local listInset, _, listBox = Lists.CreateList(panel, NAME_LEFT, COLUMNS, ROW_HEIGHT, "Button", initRow, L["Leader"])
listInset:SetPoint("TOPLEFT", 8, LIST_TOP)
listInset:SetPoint("BOTTOMRIGHT", -6, Lists.FOOTER_SPACE + 8)

panel.NoRaids = listInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
panel.NoRaids:SetPoint("CENTER")
panel.NoRaids:SetWidth(EMPTY_TEXT_WIDTH)

-- A raid opened: the same lists as the Raid tab's, without its buttons.
local sessionView = SessionView.Create(panel, DETAIL_TOP)

-- Footer -----------------------------------------------------------------------------------------

local footer = Lists.CreateFooter(panel)

panel.BackButton = Lists.CreateButton(footer.Content, L["Back"])
panel.BackButton:SetPoint("LEFT", 6, 0)
panel.BackButton:SetScript("OnClick", function()
    opened = nil
    panel:Refresh()
end)

panel.Summary = footer.Content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
panel.Summary:SetJustifyH("LEFT")

panel.HistoryButton = Lists.CreateButton(footer.Content, L["Show in History"])
panel.HistoryButton:SetPoint("RIGHT", -6, 0)
panel.HistoryButton:SetScript("OnClick", function()
    if opened then ns.HistoryTab:ShowSession(opened) end
end)

-- A raid left open (its leader gone to bed): an officer, or its leader, ends it.
panel.EndButton = Lists.CreateButton(footer.Content, L["End session"])
panel.EndButton:SetPoint("RIGHT", panel.HistoryButton, "LEFT", -4, 0)
panel.EndButton:SetScript("OnClick", function()
    if opened then SessionView.ConfirmEnd(opened) end
end)

-- Refresh ----------------------------------------------------------------------------------------

---Each raid's players and items given, from one reading of the roster's ledger.
---@param guild Prorata.Guild
---@param roster string
---@return table<string, number> players by session ID
---@return table<string, number> items by session ID, not undone
local function counts(guild, roster)
    local players, items, seen = {}, {}, {}
    local reverted = ns.Ledger.RevertedSet(guild, roster)
    for _, id in ipairs(ns.Ledger.Entries(guild, roster)) do
        local entry = guild.entries[id]
        local session = entry.session
        if session then
            if ns.Ledger.CanAmend(entry) then
                local key = session .. entry.players[1]
                if not seen[key] then
                    seen[key] = true
                    players[session] = (players[session] or 0) + 1
                end
            elseif entry.item and (entry.kind == "gp" or entry.kind == "loot") and not reverted[id] then
                items[session] = (items[session] or 0) + 1
            end
        end
    end
    return players, items
end

---Whether the raid matches the search: its starter's or leader's name, its day or its date.
---@param guild Prorata.Guild
---@param session Prorata.Session
---@param day string
---@return boolean
local function matches(guild, session, day)
    if search == "" then return true end
    for _, text in ipairs({ ns.Characters.Name(guild, session.startedBy), ns.Characters.Name(guild, session.leader),
        day, ns.Store.FormatDate(session.started, "noYear") }) do
        if text:lower():find(search, 1, true) then return true end
    end
    return false
end

---The roster's raids that match the search, under their day's heading.
---@param guild Prorata.Guild
---@param roster string
---@return Prorata.RaidLine[] lines
---@return number raids
local function linesOf(guild, roster)
    local players, items = counts(guild, roster)
    local days, byDay = {}, {}
    for _, id in ipairs(Sessions.OfRoster(guild, roster)) do
        local session = guild.sessions[id]
        local key = date("%Y-%m-%d", session.started)
        local day = dayText(session.started)
        if matches(guild, session, day) then
            if not byDay[key] then
                byDay[key] = {}
                days[#days + 1] = { key = key, text = day }
            end
            local state = SessionView.Undone(guild, id) and L["Undone"]
                or session.ended and L["Ended"] or L["Open"]
            table.insert(byDay[key], { id = id, players = players[id] or 0, items = items[id] or 0, state = state })
        end
    end
    -- The newest day first, each day's raids by their start.
    table.sort(days, function(a, b) return a.key > b.key end)
    local lines, raids = {}, 0
    for _, day in ipairs(days) do
        lines[#lines + 1] = { day = day.text }
        local list = byDay[day.key]
        table.sort(list, function(a, b)
            local sa, sb = guild.sessions[a.id].started, guild.sessions[b.id].started
            if sa ~= sb then return sa < sb end
            return a.id < b.id
        end)
        for _, line in ipairs(list) do lines[#lines + 1] = line end
        raids = raids + #list
    end
    return lines, raids
end

---@param guild Prorata.Guild
---@param id string
local function showRaid(guild, id)
    local session = guild.sessions[id]
    panel.Title:SetText(("%s, %s"):format(Lists.ClassColoredName(ns.Characters.Name(guild, session.startedBy),
        Lists.ClassOf(guild, session.startedBy)), dayText(session.started)))
    panel.Info:SetText(SessionView.InfoText(guild, id, false))
    panel.Amounts:SetText(SessionView.AmountsText(guild, id))
    local players, rewarded = sessionView:Show(guild, id)
    panel.Summary:SetText(L["%d players, %d got the session EP."]:format(players, rewarded))
end

---Shows the roster's raids, or the raid opened.
function panel:Refresh()
    if not ns.data then return end
    local guild, roster = Current.Guild(), Current.Roster()
    if roster and not guild.rosters[roster] then roster = nil end
    if opened and not guild.sessions[opened] then opened = nil end
    local open = opened ~= nil

    self.RosterDropdown:GenerateMenu()
    for _, region in ipairs({ self.RosterDropdown, self.RosterLabel, self.Search, listInset }) do
        region:SetShown(not open)
    end
    for _, region in ipairs({ self.Title, self.Info, self.Amounts, self.BackButton, self.HistoryButton }) do
        region:SetShown(open)
    end
    sessionView:SetShown(open)
    self.EndButton:SetShown(open and SessionView.CanEnd(guild, opened))
    self.Summary:ClearAllPoints()
    if open then
        self.Summary:SetPoint("LEFT", self.BackButton, "RIGHT", 10, 0)
        showRaid(guild, opened)
        return
    end
    self.Summary:SetPoint("LEFT", 10, 0)
    local lines, raids = {}, 0
    if roster then lines, raids = linesOf(guild, roster) end
    listBox:SetDataProvider(CreateDataProvider(lines), ScrollBoxConstants.RetainScrollPosition)
    self.NoRaids:SetShown(lines[1] == nil)
    self.NoRaids:SetText(not roster and L["No roster chosen"]
        or search ~= "" and L["No raid matches the search."] or L["No raid yet."])
    self.Summary:SetText(L["%d raids"]:format(raids))
end

ns.OnChange(function()
    if panel:IsVisible() then panel:Refresh() end
end)
panel:SetScript("OnShow", function(self) self:Refresh() end)
