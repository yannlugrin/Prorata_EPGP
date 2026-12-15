local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Main = ns.Main
local Lists = ns.Lists
local Current = ns.Current
local Sessions = ns.Sessions
local window = Main.Window

local INFO_TOP = -68
-- The middle of the roster label, at the top of the tab.
local ROSTER_LINE_MIDDLE = -44
local LIST_TOP = -100
local ROW_HEIGHT = 22
local CLASS_ICON_SIZE = 16
local EMPTY_TEXT_WIDTH = 400
-- While the tab is shown, the group is read again this often, in seconds: players come online, change zone.
local REFRESH_INTERVAL = 5
-- EllesmereUI's box is the checkbox's whole frame, its label right against it.
local SKINNED_CHECKBOX_LABEL_GAP = 6
local SKINNED_SMALL_CHECKBOX_SIZE = 16

-- Short tags, so that a state stays on one line.
local SKIP_REASONS = {
    offline = L["Offline"],
    zone = L["Other zone"],
    today = L["Rewarded today"],
    withheld = L["Held back"],
    unconfirmed = L["Not confirmed"],
}

---@param n number
---@return string
local function whole(n)
    return ("%d"):format(math.floor(n + 0.5))
end

---@param n number
---@return string
local function gain(n)
    return "+" .. whole(n)
end

---A player's tags: "Guest" for one who isn't a member, then the reasons.
---@param guild Prorata.Guild
---@param roster string
---@param guid string
---@param ... string?
---@return string
local function state(guild, roster, guid, ...)
    local parts = {}
    if not ns.Rosters.IsMember(guild, roster, guid) then parts[1] = L["Guest"] end
    for i = 1, select("#", ...) do
        local part = select(i, ...)
        if part then parts[#parts + 1] = part end
    end
    return table.concat(parts, ", ")
end

local classOf = Lists.ClassOf

local panel = CreateFrame("Frame", nil, window)
panel:SetAllPoints()
Main.AddTab(L["Raid"], panel)

-- Top bar ----------------------------------------------------------------------------------------

---@param guild Prorata.Guild
---@param id string?
---@return boolean
local function usable(guild, id)
    return id ~= nil and guild.rosters[id] ~= nil and not guild.rosters[id].archived
end

---The roster a session started now would be on: the chosen roster, else the first active one.
---@param guild Prorata.Guild
---@return string?
local function nextRoster(guild)
    local chosen = Current.Roster()
    if usable(guild, chosen) then return chosen end
    return ns.Rosters.List(guild)[1]
end

-- The choices and amounts belong to the roster they were made on.
local choicesRoster
local resetChoices

-- The leader picks the session's roster here, before the start: the chosen roster, as in the other tabs. Once started,
-- the session's stays, whichever the other tabs show.
panel.RosterDropdown, panel.RosterLabel = Lists.CreateRosterDropdown(panel,
    function() return nextRoster(Current.Guild()) end,
    function(id)
        Current.SetRoster(id)
        ns.Changed()
    end)

-- In place of the dropdown: the session's roster once started, or the next one for a player who isn't the leader.
panel.RosterText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
panel.RosterText:SetPoint("LEFT", panel.RosterLabel, "RIGHT", 8, 0)

-- After the session's roster: the amounts it gives.
panel.SessionAmounts = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
panel.SessionAmounts:SetPoint("LEFT", panel.RosterText, "RIGHT", 16, 0)

panel.Info = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
-- On the line above the list, at its left edge: where the "once a day" checkbox stands before a session.
panel.Info:SetPoint("TOPLEFT", 16, INFO_TOP)
panel.Info:SetPoint("TOPRIGHT", -16, INFO_TOP)
panel.Info:SetJustifyH("LEFT")
panel.Info:SetWordWrap(false)

-- Lists ------------------------------------------------------------------------------------------

---A list in an inset under the top bar, its header above the rows.
---@param nameLeft number
---@param columns Prorata.Column[]
---@param frameType string the rows' frame type
---@param init fun(row: Frame, entry: table)
---@return Frame inset
---@return Prorata.ListHeader header
---@return table box the WowScrollBoxList
local function createList(nameLeft, columns, frameType, init)
    local inset, header, box = Lists.CreateList(panel, nameLeft, columns, ROW_HEIGHT, frameType, init)
    inset:SetPoint("TOPLEFT", 8, LIST_TOP)
    inset:SetPoint("BOTTOMRIGHT", -6, Lists.FOOTER_SPACE + 8)
    return inset, header, box
end

local createNameRegions = Lists.CreateNameRegions

---An amount of EP in a row's column, which the leader clicks to give or hold back that EP: white when given, grey
---when not, gold under the mouse while it can be clicked.
---@class Prorata.Amount: Button
---@field tooltip string? what a click does

---@param row Frame
---@param column Prorata.Column
---@param onClick fun(row: Prorata.NamedRow)
---@return Prorata.Amount
local function createAmount(row, column, onClick)
    local amount = CreateFrame("Button", nil, row)
    ---@cast amount Prorata.Amount
    amount:SetPoint("TOPLEFT", row, "TOPRIGHT", column.right - column.width, 0)
    amount:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", column.right, 0)
    local text = amount:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("RIGHT")
    amount:SetFontString(text)
    amount:SetHighlightFontObject("GameFontNormal")
    amount:SetScript("OnClick", function(self) onClick(self:GetParent()) end)
    amount:SetScript("OnEnter", function(self)
        if not self:IsEnabled() or not self.tooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.tooltip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    amount:SetScript("OnLeave", GameTooltip_Hide)
    return amount
end

---@param amount Prorata.Amount
---@param value number
---@param given boolean
---@param tooltip string? what a click does; nil when it can't be clicked
local function setAmount(amount, value, given, tooltip)
    local font = given and "GameFontHighlight" or "GameFontDisable"
    amount:SetNormalFontObject(font)
    amount:SetDisabledFontObject(font)
    amount:SetText(gain(value))
    amount.tooltip = tooltip
    amount:SetEnabled(tooltip ~= nil)
end

local ICON_LEFT = 4

-- Start a session: the group, who gets the EP ------------------------------------------------------

---A player of the group in the start list.
---@class Prorata.StartEntry
---@field member Prorata.GroupMember
---@field reason Prorata.SkipReason? why the start skips them on its own
---@field ticked boolean gets the EP
---@field changed boolean the leader changed it

-- From right to left.
local START_COLUMNS = {
    { key = "ep", width = 80, label = L["EP at start"], justify = "RIGHT" },
    { key = "version", width = 130, label = L["Version"] },
    { key = "state", width = 190, label = L["State"] },
}
local startColumnsWidth = Lists.LayOut(START_COLUMNS)

---@type table<string, boolean> by GUID: who the leader gave or held back the EP; until the start or another roster
local choices = {}
---@type boolean
local onceADay = true
---@type { sessionEP: number?, startBonusEP: number?, standbyEP: number? } the amounts the leader typed; the roster's
---settings when nil
local amounts = {}
---@type boolean the player may start a session: the group's leader, whatever their guild rank, with two members to
---witness it
local canStart = false

function resetChoices()
    choices, onceADay, amounts = {}, true, {}
end

local startColumns = {}
for _, column in ipairs(START_COLUMNS) do startColumns[column.key] = column end

---The session EP, start bonus and standby EP the start gives: typed by the leader, else the roster's, within the
---limits; the standby EP follows the session EP by the roster's Standby % until typed.
---@param guild Prorata.Guild
---@param roster string
---@return number sessionEP
---@return number startBonusEP
---@return number standbyEP
local function startAmounts(guild, roster)
    local settings = guild.rosters[roster].settings
    local sessionEP = math.min(amounts.sessionEP or settings.sessionEP, Sessions.MAX_SESSION_EP)
    return sessionEP, math.min(amounts.startBonusEP or settings.startBonusEP, Sessions.MAX_START_BONUS_EP),
        math.min(amounts.standbyEP or Sessions.StandbyEP(sessionEP, settings.standbyPercent), Sessions.MAX_SESSION_EP)
end

---A click on a player's amount: given becomes held back, held back becomes given.
---@param row Prorata.NamedRow
local function toggleStartAmount(row)
    local entry = row.entry
    local ticked = not entry.ticked
    -- Back to what the start does on its own: no choice left.
    if ticked == (entry.reason == nil) then
        choices[entry.member.guid] = nil
    else
        choices[entry.member.guid] = ticked
    end
    panel:Refresh()
end

local function initStartRow(row, entry)
    ---@cast entry Prorata.StartEntry
    if not row.Name then
        createNameRegions(row, ICON_LEFT, startColumnsWidth)
        row.State = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Lists.Place(row.State, row, startColumns.state)
        row.State:SetWordWrap(false)
        -- The add-on's version, as the player's messages give it (Live).
        row.Version = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Lists.Place(row.Version, row, startColumns.version)
        row.Version:SetWordWrap(false)
        row.Amount = createAmount(row, startColumns.ep, toggleStartAmount)
        Lists.AddHoverHighlight(row, { row.Amount })
        row.Me = Lists.CreateRowMark(row)
        Lists.OpenCardOnClick(row, function(self) return self.entry.member.guid end)
    end
    row.entry = entry
    local guild, roster = Current.Guild(), Current.Roster()
    local member = entry.member
    row.Me:SetShown(member.guid == Current.Player())
    Lists.SetClassIcon(row.ClassIcon, member.class)
    row.Name:SetText(Lists.ClassColoredName(member.name, member.class))
    local reason = entry.reason and SKIP_REASONS[entry.reason]
    local changed = entry.changed and (entry.ticked and L["Given"] or L["Held back"]) or nil
    -- Held back twice says it once.
    if changed == reason then changed = nil end
    row.State:SetText(state(guild, roster, member.guid, reason, changed))
    row.Version:SetText(ns.Live.VersionText(member.guid))
    local sessionEP, startBonusEP = startAmounts(guild, roster)
    local tooltip = canStart and (entry.ticked and L["Click: no EP for this player."] or L["Click: give the EP to this player."])
        or nil
    setAmount(row.Amount, sessionEP + startBonusEP, entry.ticked, tooltip)
end

local startInset, _, startBox = createList(ICON_LEFT + CLASS_ICON_SIZE + 6, START_COLUMNS, "Frame", initStartRow)

panel.OnceADay = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
panel.OnceADay:SetSize(24, 24)
panel.OnceADay.Text:SetText(L["Session EP once a day"])
panel.OnceADay.Text:SetFontObject("GameFontHighlightSmall")
Lists.ClickableLabel(panel.OnceADay)
panel.OnceADay:SetScript("OnClick", function(self)
    onceADay = self:GetChecked()
    panel:Refresh()
end)

---A whole number the leader types for this session.
---@class Prorata.AmountInput: EditBox
---@field Label FontString at its left

---@param key "sessionEP"|"startBonusEP"|"standbyEP" its field in `amounts`
---@param label string
---@param maxLetters integer
---@return Prorata.AmountInput
local function createAmountInput(key, label, maxLetters)
    local input = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    ---@cast input Prorata.AmountInput
    input:SetSize(maxLetters * 9 + 12, 20)
    input:SetAutoFocus(false)
    input:SetNumeric(true)
    input:SetMaxLetters(maxLetters)
    input.Label = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    input.Label:SetPoint("RIGHT", input, "LEFT", -8, 0)
    input.Label:SetText(label)
    -- Typed: the amounts change at once; empty counts as 0.
    input:SetScript("OnTextChanged", function(self, userInput)
        if not userInput then return end
        amounts[key] = tonumber(self:GetText()) or 0
        panel:Refresh()
    end)
    input:SetScript("OnEnterPressed", input.ClearFocus)
    input:SetScript("OnEscapePressed", input.ClearFocus)
    input:SetScript("OnEditFocusLost", function() panel:Refresh() end)
    ns.Skin.Apply(function(S) S.EditBox(input) end)
    return input
end

panel.StandbyEPInput = createAmountInput("standbyEP", L["Standby EP"], 4)
-- On the roster's line, at the right: the middle of the roster label.
panel.StandbyEPInput:SetPoint("RIGHT", panel, "TOPRIGHT", -16, ROSTER_LINE_MIDDLE)
panel.StandbyEPInput:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(L["What a standby player gets in this raid: the session EP × the roster's Standby %, unless you type another amount."],
        1, 1, 1, 1, true)
    GameTooltip:Show()
end)
panel.StandbyEPInput:SetScript("OnLeave", GameTooltip_Hide)
panel.StartBonusInput = createAmountInput("startBonusEP", L["Start bonus"], 3)
panel.StartBonusInput:SetPoint("RIGHT", panel.StandbyEPInput.Label, "LEFT", -16, 0)
panel.SessionEPInput = createAmountInput("sessionEP", L["Session EP"], 4)
panel.SessionEPInput:SetPoint("RIGHT", panel.StartBonusInput.Label, "LEFT", -16, 0)

-- Under the fields, its box under the start of the session EP's label.
panel.OnceADay:SetPoint("TOPLEFT", panel.SessionEPInput.Label, "BOTTOMLEFT", -4, -12)

---@param input EditBox
---@param value number
---@param enabled boolean
local function showAmountInput(input, value, enabled)
    -- Not while the leader types in it.
    if not input:HasFocus() then input:SetText(tostring(value)) end
    input:SetEnabled(enabled)
end

-- Open session: its attendees ---------------------------------------------------------------------

---An attendee of the open session.
---@class Prorata.AttendeeEntry
---@field guid string
---@field name string
---@field class string?
---@field joined number when first seen
---@field atStart boolean
---@field rewarded boolean
---@field undone boolean their entry was undone
---@field earned number the EP got from the session
---@field reason Prorata.SkipReason? why they wait for the EP, while in the group
---@field inGroup boolean
---@field standby boolean? on standby, outside the group
---@field today boolean? on standby, already rewarded by another session that day: nothing to give
---@field skip Prorata.SkipReason? why their part is 0

-- From right to left.
local SESSION_COLUMNS = {
    { key = "ep", width = 60, label = L["EP"], justify = "RIGHT" },
    { key = "joined", width = 70, label = L["Joined"] },
    { key = "version", width = 130, label = L["Version"] },
    { key = "state", width = 150, label = L["State"] },
}
local sessionColumnsWidth = Lists.LayOut(SESSION_COLUMNS)
local sessionColumns = {}
for _, column in ipairs(SESSION_COLUMNS) do sessionColumns[column.key] = column end

---@type string? the session shown
local shownSession
---@type boolean the player may give the EP and end the session: the group's leader, who leads it
local canManage = false

---A click on a waiting player's amount gives them the session's EP.
---@param row Prorata.NamedRow
local function giveEP(row)
    local guid = row.entry.guid
    local guild = Current.Guild()
    local session = shownSession and guild.sessions[shownSession]
    if not session then return end
    local ok = Sessions.Reward(guild, shownSession, guid, Current.Now(), Current.Player(), Current.DayStart())
    if ok then
        ns.Print((row.entry.standby and L["%s confirmed as standby on %s."] or L["%s gets the session EP on %s."])
            :format(ns.Characters.Name(guild, guid), guild.rosters[session.roster].name))
    end
    ns.Changed()
end

local function initAttendeeRow(row, entry)
    ---@cast entry Prorata.AttendeeEntry
    if not row.Name then
        createNameRegions(row, ICON_LEFT, sessionColumnsWidth)
        row.State = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Lists.Place(row.State, row, sessionColumns.state)
        row.State:SetWordWrap(false)
        row.Joined = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Lists.Place(row.Joined, row, sessionColumns.joined)
        row.Version = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Lists.Place(row.Version, row, sessionColumns.version)
        row.Version:SetWordWrap(false)
        row.Amount = createAmount(row, sessionColumns.ep, giveEP)
        Lists.AddHoverHighlight(row, { row.Amount })
        row.Me = Lists.CreateRowMark(row)
        Lists.OpenCardOnClick(row, function(self) return self.entry.guid end)
    end
    row.entry = entry
    local guild = Current.Guild()
    local session = guild.sessions[shownSession]
    row.Me:SetShown(entry.guid == Current.Player())
    Lists.SetClassIcon(row.ClassIcon, entry.class)
    row.Name:SetText(Lists.ClassColoredName(entry.name, entry.class))
    local waiting
    if entry.undone then
        waiting = L["Undone"]
    elseif entry.standby and not entry.inGroup then
        -- On call outside the group: confirmed, or why not yet; another raid gave them EP that day.
        waiting = entry.today and SKIP_REASONS.today or entry.skip and SKIP_REASONS[entry.skip] or nil
    elseif not entry.rewarded then
        waiting = entry.inGroup and (entry.reason and SKIP_REASONS[entry.reason] or L["Waiting"]) or L["Absent"]
    end
    row.State:SetText(state(guild, session.roster, entry.guid, entry.standby and L["Standby"] or nil, waiting))
    row.Version:SetText(entry.inGroup and ns.Live.VersionText(entry.guid) or "")
    if entry.atStart then
        row.Joined:SetText(L["At start"])
    else
        row.Joined:SetText(date("%H:%M", entry.joined))
    end
    if entry.rewarded then
        setAmount(row.Amount, entry.earned, true, nil)
    elseif entry.standby then
        -- What a click gives a standby player: the standby EP.
        setAmount(row.Amount, session.standbyEP or 0, false,
            canManage and not entry.today and L["Click: confirm this standby player."] or nil)
    else
        -- What a click gives: the session EP; the start bonus is given at the start only.
        local sessionEP = Sessions.Amounts(guild, shownSession)
        setAmount(row.Amount, sessionEP, false,
            canManage and L["Click: give the EP to this player."] or nil)
    end
end

local sessionInset, _, sessionBox = createList(ICON_LEFT + CLASS_ICON_SIZE + 6, SESSION_COLUMNS, "Frame",
    initAttendeeRow)

-- Footer -----------------------------------------------------------------------------------------

local footer = Lists.CreateFooter(panel)

panel.Summary = footer.Content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
panel.Summary:SetPoint("LEFT", 10, 0)
panel.Summary:SetJustifyH("LEFT")

panel.StartButton = Lists.CreateButton(footer.Content, L["Start session"])
panel.StartButton:SetPoint("RIGHT", -4, 0)

panel.EndButton = Lists.CreateButton(footer.Content, L["End session"])
panel.EndButton:SetPoint("RIGHT", -4, 0)

-- Everyone's: the session's entries in the History tab.
panel.HistoryButton = Lists.CreateButton(footer.Content, L["Show in History"])
panel.HistoryButton:SetScript("OnClick", function()
    if shownSession then ns.HistoryTab:ShowSession(shownSession) end
end)

panel.StartButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    local roster = nextRoster(guild)
    if not roster or not Current.IsLeader() then return end
    local sessionEP, startBonusEP, standbyEP = startAmounts(guild, roster)
    -- Written once two group members witness it.
    Current.StartSession(roster, onceADay, choices,
        { sessionEP = sessionEP, startBonusEP = startBonusEP, standbyEP = standbyEP },
        function(id, skipped, members)
            if not id or type(skipped) ~= "table" then
                if skipped == "witnesses" then
                    ns.Print(L["The session didn't start: two other group members with Prorata, on other accounts, must witness it."])
                end
                ns.Changed()
                return
            end
            local rewarded = 0
            for _, member in ipairs(members or {}) do
                if not skipped[member.guid] then rewarded = rewarded + 1 end
            end
            ns.Print(L["Session started on %s: %d players get %s EP, and %s EP of start bonus."]:format(
                guild.rosters[roster].name, rewarded, whole(sessionEP), whole(startBonusEP)))
            -- The Standings tab shows the raid's roster; the player can still choose another one there.
            Current.SetRoster(roster)
            resetChoices()
            ns.Changed()
        end)
    ns.Changed()
end)

panel.EndButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    local session = shownSession and guild.sessions[shownSession]
    if not session or not Current.IsLeader() then return end
    Sessions.End(guild, shownSession, Current.Now(), Current.Player())
    ns.Print(L["Session on %s ended."]:format(guild.rosters[session.roster].name))
    ns.Changed()
end)

-- Empty state ------------------------------------------------------------------------------------

-- In place of the list and the footer without a roster, or on an archived one.
panel.Empty = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
panel.Empty:SetPoint("TOPLEFT", 8, LIST_TOP + 38)
panel.Empty:SetPoint("BOTTOMRIGHT", footer)
panel.Empty:Hide()

panel.Empty.Text = panel.Empty:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
panel.Empty.Text:SetPoint("CENTER")
panel.Empty.Text:SetWidth(EMPTY_TEXT_WIDTH)

panel.Empty.Heading = panel.Empty:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
panel.Empty.Heading:SetPoint("BOTTOM", panel.Empty.Text, "TOP", 0, 12)

panel.Empty.NewButton = Lists.CreateButton(panel.Empty, L["New roster"])
panel.Empty.NewButton:SetPoint("TOP", panel.Empty.Text, "BOTTOM", 0, -16)
panel.Empty.NewButton:SetScript("OnClick", function() Main.NewRoster() end)

-- Refresh ----------------------------------------------------------------------------------------

---@param guild Prorata.Guild
---@param roster string
local function showStart(guild, roster)
    canStart = Current.IsLeader()
    local members = Current.GroupMembers()
    local skipped = Sessions.Preview(guild, roster, members, Current.DayStart(), onceADay)
    local entries, ticked = {}, 0
    for _, member in ipairs(members) do
        local reason = skipped[member.guid]
        local choice = choices[member.guid]
        local entry = { member = member, reason = reason, changed = choice ~= nil }
        if choice == nil then entry.ticked = reason == nil else entry.ticked = choice end
        if entry.ticked then ticked = ticked + 1 end
        entries[#entries + 1] = entry
    end
    table.sort(entries, function(a, b) return a.member.name < b.member.name end)
    startBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)

    local sessionEP, startBonusEP, standbyEP = startAmounts(guild, roster)
    if canStart then
        showAmountInput(panel.SessionEPInput, sessionEP, true)
        showAmountInput(panel.StartBonusInput, startBonusEP, true)
        showAmountInput(panel.StandbyEPInput, standbyEP, true)
        panel.OnceADay:SetChecked(onceADay)
    else
        -- The leader's settings, as text: what the roster gives unless the leader changes it.
        panel.Info:SetText(L["Session EP %s, start bonus %s, standby EP %s"]:format(whole(sessionEP),
            whole(startBonusEP), whole(standbyEP)))
    end
    local waiting = ns.Witnessing.Claim()
    local witnessing = waiting ~= nil and waiting.change == "start"
    local witnessed = ns.Witnessing.Available()
    if not canStart then
        panel.Summary:SetText(L["Only the group's leader starts a session."])
    elseif witnessing then
        panel.Summary:SetText(L["Waiting for two group members to witness the start."])
    elseif not witnessed then
        panel.Summary:SetText(L["Two other group members with Prorata, on other accounts, must be here to witness the start."])
    else
        panel.Summary:SetText(L["%d of %d players get the EP."]:format(ticked, #members))
    end
    panel.StartButton:SetShown(canStart and (witnessed or witnessing))
    panel.StartButton:SetEnabled(not ns.Witnessing.Busy())
end

---@param guild Prorata.Guild
---@param id string
local function showSession(guild, id)
    shownSession = id
    local session = guild.sessions[id]
    canManage = Current.IsLeader() and session.leader == Current.Player()
    local presences = {}
    for _, member in ipairs(Current.GroupMembers()) do presences[member.guid] = member end
    local dayStart = Current.DayStart()
    local entries, rewarded = {}, 0
    for guid, player in pairs(Sessions.Players(guild, id)) do
        local presence = presences[guid]
        local entry = {
            guid = guid,
            name = ns.Characters.Name(guild, guid),
            class = classOf(guild, guid),
            joined = player.joined,
            atStart = player.atStart,
            rewarded = not player.skip and not player.undone,
            undone = player.undone,
            earned = player.earned,
            inGroup = presence ~= nil,
            reason = Sessions.Waiting(guild, id, player, presence, dayStart),
            standby = player.standby,
            skip = player.skip,
            -- Once a day: another session gave them EP that day, so a click would be refused.
            today = player.standby and player.skip ~= nil and guild.sessions[id].onceADay
                and Sessions.RewardedSince(guild, guild.sessions[id].roster, guid, dayStart, player.entry),
        }
        if entry.rewarded then rewarded = rewarded + 1 end
        entries[#entries + 1] = entry
    end
    table.sort(entries, function(a, b) return a.name < b.name end)
    sessionBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)

    local sessionEP, startBonusEP = Sessions.Amounts(guild, id)
    local amountsText = session.standbyEP
        and L["Session EP %s, start bonus %s, standby EP %s"]:format(whole(sessionEP), whole(startBonusEP),
            whole(session.standbyEP))
        or L["Session EP %s, start bonus %s"]:format(whole(sessionEP), whole(startBonusEP))
    panel.SessionAmounts:SetText(amountsText .. (session.onceADay and "" or (", " .. L["no daily limit"])))
    local info = L["Started by %s at %s"]:format(ns.Characters.Name(guild, session.startedBy), date("%H:%M", session.started))
    if session.leader ~= session.startedBy then
        info = L["%s, led by %s"]:format(info, ns.Characters.Name(guild, session.leader))
    end
    if session.looter then
        info = L["%s, master looter %s"]:format(info, ns.Characters.Name(guild, session.looter))
    end
    panel.Info:SetText(info)
    panel.Summary:SetText(L["%d players, %d got the session EP."]:format(#entries, rewarded))
    panel.EndButton:SetShown(canManage)
    panel.HistoryButton:ClearAllPoints()
    if canManage then
        panel.HistoryButton:SetPoint("RIGHT", panel.EndButton, "LEFT", -4, 0)
    else
        panel.HistoryButton:SetPoint("RIGHT", -4, 0)
    end
    panel.HistoryButton:Show()
end

---Shows the group: with the session its leader started, or ready to start one.
function panel:Refresh()
    if not ns.data then return end
    local guild = Current.Guild()
    local session = Sessions.OpenBy(guild, Current.Player())
    local roster = session and guild.sessions[session].roster or nextRoster(guild)
    -- The group's leader, whatever their guild rank.
    local leader = Current.IsLeader()
    if roster ~= choicesRoster then
        resetChoices()
        choicesRoster = roster
    end

    -- The leader picks the roster before the start; otherwise it is text.
    local picking = roster ~= nil and not session and leader
    self.RosterDropdown:GenerateMenu()
    self.RosterDropdown:SetShown(picking)
    self.RosterLabel:SetShown(roster ~= nil)
    self.RosterText:SetShown(roster ~= nil and not picking)
    self.RosterText:SetText(roster and guild.rosters[roster].name or "")

    self.Empty:SetShown(roster == nil)
    for _, region in ipairs({ footer, footer.Divider }) do region:SetShown(roster ~= nil) end
    local starting = roster ~= nil and not session
    self.Info:SetShown(session ~= nil or (starting and not leader))
    self.SessionAmounts:SetShown(session ~= nil)
    startInset:SetShown(starting)
    for _, region in ipairs({ self.OnceADay, self.SessionEPInput, self.SessionEPInput.Label,
        self.StartBonusInput, self.StartBonusInput.Label, self.StandbyEPInput, self.StandbyEPInput.Label }) do
        region:SetShown(starting and leader)
    end
    sessionInset:SetShown(session ~= nil)
    self.StartButton:Hide()
    self.EndButton:Hide()
    self.HistoryButton:Hide()
    shownSession = nil

    if not roster then
        local canCreate = Lists.SetAllowed(self.Empty.NewButton, "rosters")
        self.Empty.Heading:SetText(L["No roster yet"])
        self.Empty.Text:SetText(canCreate and L["Create one with the button below."]
            or L["An officer creates the rosters in the Rosters tab."])
    elseif session then
        showSession(guild, session)
    else
        showStart(guild, roster)
    end
end

ns.OnChange(function()
    if panel:IsVisible() then panel:Refresh() end
end)

local ticker
panel:SetScript("OnShow", function(self)
    self:Refresh()
    ticker = C_Timer.NewTicker(REFRESH_INTERVAL, function() self:Refresh() end)
end)
panel:SetScript("OnHide", function()
    if ticker then ticker:Cancel() end
    ticker = nil
end)
panel:RegisterEvent("GROUP_ROSTER_UPDATE")
panel:SetScript("OnEvent", function(self)
    if self:IsVisible() then self:Refresh() end
end)

-- Skin -------------------------------------------------------------------------------------------

ns.Skin.Apply(function(S)
    S.Inset(panel.Empty)
    S.Checkbox(panel.OnceADay)
    panel.OnceADay:SetSize(SKINNED_SMALL_CHECKBOX_SIZE, SKINNED_SMALL_CHECKBOX_SIZE)
    panel.OnceADay:ClearAllPoints()
    panel.OnceADay:SetPoint("TOPLEFT", panel.SessionEPInput.Label, "BOTTOMLEFT", 0, -16)
    panel.OnceADay.Text:SetPoint("LEFT", panel.OnceADay, "RIGHT", SKINNED_CHECKBOX_LABEL_GAP, 0)
    Lists.ClickableLabel(panel.OnceADay)
end)
