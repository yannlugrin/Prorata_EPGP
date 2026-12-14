local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Main = ns.Main
local Lists = ns.Lists
local Current = ns.Current
local window = Main.Window

-- The Audit tab, shown to officers (a rank that manages the rosters): what needs their eye in the guild's ledger
-- (Registry.Audit), newest first. A conflict leads to its entry in History, to undo it there; an entry not allowed, to
-- see it there.

local INTRO_TOP, LIST_TOP = -32, -62
local ROW_HEIGHT = 20
local SCROLL_BAR_WIDTH = 16
local TIME_WIDTH = 70
local WHAT_LEFT = TIME_WIDTH + 10
local EMPTY_TEXT_WIDTH = 400

-- From right to left.
local COLUMNS = {
    { key = "player", width = 140, label = L["Player"], gap = 12 },
    { key = "issue", width = 190, label = L["Issue"] },
}
local columnsWidth = Lists.LayOut(COLUMNS)
local columnByKey = {}
for _, column in ipairs(COLUMNS) do columnByKey[column.key] = column end

-- A removed entry's kind, as History's filter names it.
local KINDS = {
    ep = L["EP"], gp = L["GP"], amend = L["EP"], decay = L["Decay"], revert = L["Undo"], session = L["Sessions"],
    roster = L["Roster changes"],
}

local panel = CreateFrame("Frame", nil, window)
panel:SetAllPoints()
Main.AddTab(L["Audit"], panel)

-- Where the other tabs' top bar starts, clear of the portrait; two lines at most above the list.
panel.Intro = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
panel.Intro:SetPoint("TOPLEFT", Lists.TOP_BAR_LEFT + 6, INTRO_TOP)
panel.Intro:SetPoint("TOPRIGHT", -14, INTRO_TOP)
panel.Intro:SetJustifyH("LEFT")
panel.Intro:SetJustifyV("TOP")
panel.Intro:SetWordWrap(true)
panel.Intro:SetText(L["What needs an officer's eye in the ledger. Click an entry to see it in History: a conflict can be undone there."])

-- List -------------------------------------------------------------------------------------------

local listInset = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
listInset:SetPoint("TOPLEFT", 8, LIST_TOP)
listInset:SetPoint("BOTTOMRIGHT", -6, Lists.FOOTER_SPACE + 8)

local header = Lists.CreateHeader(listInset, { key = "what", label = L["Entry"], left = WHAT_LEFT }, COLUMNS, columnsWidth)
header:SetPoint("TOPLEFT", 4, -4)
header:SetPoint("TOPRIGHT", -4 - SCROLL_BAR_WIDTH, -4)

local timeLabel = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
timeLabel:SetPoint("LEFT", 4, 0)
timeLabel:SetText(L["Time"])

local listBox = CreateFrame("Frame", nil, listInset, "WowScrollBoxList")
listBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
listBox:SetPoint("BOTTOMRIGHT", -4 - SCROLL_BAR_WIDTH, 4)

local listBar = CreateFrame("EventFrame", nil, listInset, "MinimalScrollBar")
listBar:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 6, 0)
listBar:SetPoint("BOTTOMLEFT", listBox, "BOTTOMRIGHT", 6, 0)

panel.EmptyList = listInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
panel.EmptyList:SetPoint("CENTER")
panel.EmptyList:SetWidth(EMPTY_TEXT_WIDTH)
panel.EmptyList:SetText(L["Nothing needs an officer's eye."])

---@class Prorata.AuditRow: Button
---@field Time FontString
---@field What FontString
---@field Issue FontString
---@field Player FontString
---@field GetElementData fun(self): Prorata.AuditLine

---A key's short form: its first 8 characters.
---@param key string?
---@return string
local function short(key)
    return type(key) == "string" and key:sub(1, 8) or "?"
end

---The line's issue, in short.
---@param line Prorata.AuditLine
---@return string
local function issueOf(line)
    if line.kind == "conflict" then return line.undone and L["Conflict, undone"] or L["Conflict"] end
    if line.kind == "removed" then return L["Removed: bad signature"] end
    if line.kind == "denied" then return L["Not allowed"] end
    if line.vouched then return L["Not their known key"] end
    if not line.record then return L["No key entry"] end
    if line.record.root then return L["First key, not endorsed"] end
    return L["Not fully endorsed"]
end

---Whether the line's entry can be seen in History: a conflict or an entry not allowed, in a roster that exists (a
---roster created without the right doesn't).
---@param line Prorata.AuditLine
---@return boolean
local function inHistory(line)
    if line.kind ~= "conflict" and line.kind ~= "denied" then return false end
    local roster = line.entry.roster
    return roster ~= nil and Current.Guild().rosters[roster] ~= nil
end

---What the line is about.
---@param guild Prorata.Guild
---@param line Prorata.AuditLine
---@return string
local function whatOf(guild, line)
    if line.kind == "conflict" or line.kind == "denied" then return ns.Commands.Describe(guild, line.entry) end
    if line.kind == "removed" then
        local kind = line.removed and line.removed.kind
        return kind and (KINDS[kind] or kind) or L["Entry"]
    end
    return L["Key %s: %d entries"]:format(short(line.key), line.count or 0)
end

---The line's details.
---@param row Prorata.AuditRow
local function showTooltip(row)
    local line = row:GetElementData()
    local guild = Current.Guild()
    local name = line.author and ns.Characters.Name(guild, line.author) or "?"
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(whatOf(guild, line), 1, 1, 1, 1, true)
    if line.time > 0 then
        GameTooltip:AddLine(L["%s by %s"]:format(ns.Store.FormatDate(line.time, "long", true), name),
            NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b)
    end
    local function add(text)
        GameTooltip:AddLine(text, 1, 1, 1, true)
    end
    if line.kind == "conflict" then
        add(L["Conflict: signed with a key not registered for %s, while another of their keys is. An officer should check it."]
            :format(name))
        if line.undone then add(L["Undone: it no longer counts."]) end
        if inHistory(line) then add(L["Click to see it in History."]) end
    elseif line.kind == "denied" then
        add(L["Not allowed: when it was written, the ledger didn't record a guild rank for %s with the permission “%s”. It doesn't count."]
            :format(name, ns.Permissions.Name(line.needed)))
        if inHistory(line) then add(L["Click to see it in History."]) end
    elseif line.kind == "removed" then
        add(L["Its signature didn't check: it was forged or altered, and every client removed it."])
    else
        add(L["Key %s, used by %s."]:format(short(line.key), name))
        if line.vouched then add(L["Another key of this player is vouched for, not this one: if they didn't write from another computer, someone wrote as them."]) end
        if not line.record then
            add(L["No key entry yet: its entries are not confirmed yet."])
        else
            local by = select(2, ns.Commands.KeyState(guild, line.record))
            if by then add(L["Endorsed so far by %s."]:format(by)) end
            add(L["Waiting for an officer's endorsement and a witness's."])
        end
    end
    GameTooltip:Show()
end

---@param row Prorata.AuditRow
local function createRow(row)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.Time = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.Time:SetPoint("LEFT", 4, 0)
    row.Time:SetWidth(TIME_WIDTH)
    row.Time:SetJustifyH("LEFT")

    row.What = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.What:SetPoint("LEFT", WHAT_LEFT, 0)
    row.What:SetPoint("RIGHT", row, "RIGHT", -columnsWidth - 6, 0)
    row.What:SetJustifyH("LEFT")
    row.What:SetWordWrap(false)

    for _, key in ipairs({ "Issue", "Player" }) do
        local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Lists.Place(text, row, columnByKey[key:lower()])
        text:SetWordWrap(false)
        row[key] = text
    end

    row:SetScript("OnClick", function(self)
        local line = self:GetElementData()
        if inHistory(line) then ns.HistoryTab:ShowEntry(line.id) end
    end)
    row:SetScript("OnEnter", showTooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

-- In front of the issue: the alert mark for what an officer should act on, the waiting mark for a key on its way.
local ALERT, WAITING = "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:14:14|t ",
    "|TInterface\\RaidFrame\\ReadyCheck-Waiting:12:12|t "

---@param row Prorata.AuditRow
---@param line Prorata.AuditLine
local function initRow(row, line)
    if not row.Time then createRow(row) end
    local guild = Current.Guild()
    row.Time:SetText(line.time > 0 and ns.Store.FormatDate(line.time, "noYear", true) or "")
    row.What:SetText(whatOf(guild, line))
    local alert = (line.kind == "conflict" and not line.undone) or line.kind == "denied" or line.kind == "removed"
        or line.vouched
    row.Issue:SetText((alert and ALERT or line.kind == "key" and WAITING or "") .. issueOf(line))
    row.Player:SetText(line.author and Lists.ClassColoredName(ns.Characters.Name(guild, line.author),
        Lists.ClassOf(guild, line.author)) or "?")
    -- An undone conflict no longer counts: greyed, as History greys the undone.
    for _, region in ipairs({ row.Time, row.What, row.Issue, row.Player }) do
        region:SetAlpha(line.undone and 0.45 or 1)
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

-- Refresh ----------------------------------------------------------------------------------------

---Shows the tab to officers only, in a guild; lists what needs their eye.
function panel:Refresh()
    if not ns.data then return end
    if not self:IsShown() then return end
    local lines = ns.Registry.Audit(Current.Guild())
    listBox:SetDataProvider(CreateDataProvider(lines), ScrollBoxConstants.RetainScrollPosition)
    self.EmptyList:SetShown(lines[1] == nil)
    local conflicts, denied, keys, removed = 0, 0, 0, 0
    for _, line in ipairs(lines) do
        if line.kind == "conflict" and not line.undone then conflicts = conflicts + 1 end
        if line.kind == "denied" then denied = denied + 1 end
        if line.kind == "key" then keys = keys + 1 end
        if line.kind == "removed" then removed = removed + 1 end
    end
    self.Counts:SetText(L["Conflicts: %d · Not allowed: %d · Keys not fully endorsed: %d · Removed: %d"]:format(conflicts,
        denied, keys, removed))
end

---Shows the tab to officers in a guild, hides it from the others.
local function updateShown()
    if not ns.data then return end
    Main.SetTabShown(panel, Current.GuildKey() ~= "none" and Current.CanInGame("rosters"))
end

panel:SetScript("OnShow", panel.Refresh)
ns.OnChange(function()
    updateShown()
    if panel:IsVisible() then panel:Refresh() end
end)
-- Hidden until the rank is known.
Main.SetTabShown(panel, false)
window:HookScript("OnShow", updateShown)

-- Skin -------------------------------------------------------------------------------------------

ns.Skin.Apply(function(S)
    S.Inset(listInset)
    S.ScrollBar(listBar)
end)
