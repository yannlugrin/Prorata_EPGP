local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Dialogs = ns.Dialogs
local Lists = ns.Lists
local Current = ns.Current

-- Picking guild members by rank, online or not, searched by name, to add at once: to a roster (those not in it yet, in
-- one entry: Rosters.AddMembers, with the starting EP), or on standby (those not on it yet: a roster's standby list
-- for the day, or the raid the player leads), or to choose among a roster's players (a correction's or a decay's).
---@class Prorata.AddMembersDialog
local AddMembersDialog = {}
ns.AddMembersDialog = AddMembersDialog

local WIDTH, HEIGHT = 560, 540
-- The lines' middles, below the dialog's top; the standby's note under them.
local ROSTER_Y, RANKS_Y, SEARCH_Y, NOTE_TOP = -44, -74, -104, -122
local LIST_TOP, STANDBY_LIST_TOP = -124, -156
local LIST_BOTTOM = 52
local ROW_HEIGHT = 20
local CHECK_SIZE = 20
local NAME_LEFT = 4 + CHECK_SIZE + 4 + Lists.CLASS_ICON_SIZE + 6

-- From right to left.
local COLUMNS = {
    { key = "status", width = 70, label = L["Status"] },
    { key = "rank", width = 120, label = L["Guild rank"], gap = 12 },
    { key = "level", width = 40, label = L["Level"], justify = "RIGHT", gap = 12 },
}
local columnsWidth = Lists.LayOut(COLUMNS)
local columnByKey = {}
for _, column in ipairs(COLUMNS) do columnByKey[column.key] = column end

---Where a standby player goes: a roster's standby list, or the session the player leads.
---@class Prorata.StandbyTarget
---@field roster string?
---@field session string?

---@class Prorata.AddMembersState
---@field mode "members"|"standby"|"pick"
---@field choice Prorata.PlayerChoice? the dialog's choice the players picked go to (pick)
---@field roster string? the roster added to (members)
---@field target Prorata.StandbyTarget? where they go on standby
---@field rosterOnly boolean on standby, only the roster's members
---@field hiddenRanks table<integer, true> the rank indexes unticked
---@field online boolean only the members online
---@field search string lower case
---@field selected table<string, true> the members ticked, by GUID
---@field pickable table<string, true>? the players that can be picked, by GUID (pick)

---@type Prorata.AddMembersState
local state = { mode = "members", hiddenRanks = {}, online = false, search = "", selected = {}, rosterOnly = true }
---@type Prorata.GuildMember[] the guild's members not in the roster, by rank then name
local candidates = {}

local dialog = Dialogs.Create("ProrataAddMembersDialog", L["Add from the guild"], WIDTH, HEIGHT)

-- Lines ------------------------------------------------------------------------------------------

dialog.TopLabel = Dialogs.AddLabel(dialog, L["Roster"], ROSTER_Y)
dialog.Roster = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
Dialogs.Place(dialog.Roster, dialog, ROSTER_Y)

---Where the player may put someone on standby: the session they lead, and every active roster's list for an officer.
---@return Prorata.StandbyTarget[]
function AddMembersDialog.StandbyTargets()
    local guild, list = Current.Guild(), {}
    local led = ns.Sessions.OpenBy(guild, Current.Player())
    if led then list[#list + 1] = { session = led } end
    if Current.Can("epgp") then
        for _, roster in ipairs(ns.Rosters.List(guild)) do list[#list + 1] = { roster = roster } end
    end
    return list
end

---The roster a standby target belongs to.
---@param target Prorata.StandbyTarget
---@return string
local function rosterOf(target)
    if target.session then return Current.Guild().sessions[target.session].roster end
    return target.roster --[[@as string]]
end

---@param target Prorata.StandbyTarget
---@return string
local function targetLabel(target)
    local name = Current.Guild().rosters[rosterOf(target)].name
    if target.session then return L["Your raid on %s"]:format(name) end
    return L["Standby list of %s"]:format(name)
end

---@param a Prorata.StandbyTarget?
---@param b Prorata.StandbyTarget?
---@return boolean
local function sameTarget(a, b)
    return a ~= nil and b ~= nil and a.roster == b.roster and a.session == b.session
end

dialog.Target = Dialogs.CreateDropdown(dialog, 260)
Dialogs.Place(dialog.Target, dialog, ROSTER_Y)
dialog.Target:SetupMenu(function(_, root)
    -- SetupMenu builds the menu at once, before ADDON_LOADED; opening it builds it again.
    if not ns.data then return end
    for _, target in ipairs(AddMembersDialog.StandbyTargets()) do
        root:CreateRadio(targetLabel(target), function() return sameTarget(state.target, target) end, function()
            state.target, state.selected = target, {}
            dialog:Refresh()
        end)
    end
end)

dialog.Note = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
dialog.Note:SetPoint("TOPLEFT", dialog, "TOPLEFT", Dialogs.SIDE, NOTE_TOP)
dialog.Note:SetPoint("RIGHT", dialog, "TOPRIGHT", -Dialogs.SIDE, 0)
dialog.Note:SetJustifyH("LEFT")
dialog.Note:SetWordWrap(true)

---The guild's ranks among the candidates, by index: their names.
---@return { index: integer, name: string }[]
local function ranks()
    local seen, list = {}, {}
    for _, member in ipairs(candidates) do
        local index = member.rankIndex or 99
        if not seen[index] then
            seen[index] = true
            list[#list + 1] = { index = index, name = member.rank or "?" }
        end
    end
    table.sort(list, function(a, b) return a.index < b.index end)
    return list
end

Dialogs.AddLabel(dialog, L["Ranks"], RANKS_Y)
dialog.Ranks = Dialogs.CreateDropdown(dialog, 200)
Dialogs.Place(dialog.Ranks, dialog, RANKS_Y)
-- A checkbox by rank: the menu stays open to tick several.
dialog.Ranks:SetupMenu(function(_, root)
    root:CreateButton(L["Show all"], function()
        state.hiddenRanks = {}
        dialog:Refresh()
        return MenuResponse.Refresh
    end)
    root:CreateButton(L["Show none"], function()
        for _, rank in ipairs(ranks()) do state.hiddenRanks[rank.index] = true end
        dialog:Refresh()
        return MenuResponse.Refresh
    end)
    root:CreateDivider()
    for _, rank in ipairs(ranks()) do
        root:CreateCheckbox(rank.name, function() return not state.hiddenRanks[rank.index] end, function()
            state.hiddenRanks[rank.index] = not state.hiddenRanks[rank.index] or nil
            dialog:Refresh()
        end)
    end
end)
-- "All ranks", the one ticked, "3 ranks" or "No rank".
dialog.Ranks:SetSelectionText(function()
    local list, shown, count = ranks(), nil, 0
    for _, rank in ipairs(list) do
        if not state.hiddenRanks[rank.index] then
            count = count + 1
            shown = rank
        end
    end
    if count == #list then return L["All ranks"] end
    if count == 0 then return L["No rank"] end
    if count == 1 and shown then return shown.name end
    return L["%d ranks"]:format(count)
end)

dialog.Online = Dialogs.CreateCheckbox(dialog, L["Online only"], dialog.Ranks, "RIGHT", 12, 0)
dialog.Online:SetScript("OnClick", function(self)
    state.online = self:GetChecked() == true
    dialog:Refresh()
end)

Dialogs.AddLabel(dialog, L["Search"], SEARCH_Y)
dialog.Search = CreateFrame("EditBox", nil, dialog, "SearchBoxTemplate")
dialog.Search:SetSize(200, 20)
Dialogs.PlaceInput(dialog.Search, dialog, SEARCH_Y)
dialog.Search:SetAutoFocus(false)
dialog.Search.Instructions:SetText(L["Name"])
dialog.Search:HookScript("OnTextChanged", function(self)
    state.search = self:GetText():lower()
    dialog:Refresh()
end)
ns.Skin.Apply(function(S) S.EditBox(dialog.Search) end)

dialog.RosterOnly = Dialogs.CreateCheckbox(dialog, L["Roster members only"], dialog.Search, "RIGHT", 12, 0)
dialog.RosterOnly:SetScript("OnClick", function(self)
    state.rosterOnly = self:GetChecked() == true
    dialog:Refresh()
end)

-- List -------------------------------------------------------------------------------------------

---@class Prorata.AddMembersRow: Button
---@field Check CheckButton
---@field ClassIcon Texture
---@field Name FontString
---@field Level FontString
---@field Rank FontString
---@field Status FontString
---@field GetElementData fun(self): Prorata.GuildMember

---Ticks or unticks a member.
---@param guid string
local function toggle(guid)
    state.selected[guid] = not state.selected[guid] or nil
    dialog:Refresh()
end

---@param row Prorata.AddMembersRow
local function createRow(row)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.Check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.Check:SetSize(CHECK_SIZE, CHECK_SIZE)
    row.Check:SetPoint("LEFT", 4, 0)
    row.Check:SetScript("OnClick", function(self) toggle(self:GetParent():GetElementData().guid) end)
    ns.Skin.Apply(function(S)
        S.Checkbox(row.Check)
        row.Check:SetSize(16, 16)
    end)
    Lists.CreateNameRegions(row --[[@as Prorata.NamedRow]], 4 + CHECK_SIZE + 4, columnsWidth)
    for _, key in ipairs({ "Level", "Rank", "Status" }) do
        local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Lists.Place(text, row, columnByKey[key:lower()])
        text:SetWordWrap(false)
        row[key] = text
    end
    row:SetScript("OnClick", function(self) toggle(self:GetElementData().guid) end)
end

---@param row Prorata.AddMembersRow
---@param member Prorata.GuildMember
local function initRow(row, member)
    if not row.Check then createRow(row) end
    row.Check:SetChecked(state.selected[member.guid] == true)
    Lists.SetClassIcon(row.ClassIcon, member.class)
    row.Name:SetText(Lists.ClassColoredName(member.name, member.class))
    row.Level:SetText(member.level and tostring(member.level) or "")
    row.Rank:SetText(member.rank or "")
    row.Status:SetText(member.online and L["Online"] or GRAY_FONT_COLOR:WrapTextInColorCode(L["Offline"]))
end

local listInset, _, listBox = Lists.CreateList(dialog, NAME_LEFT, COLUMNS, ROW_HEIGHT, "Button", initRow)
listInset:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE + 4, LIST_BOTTOM)

dialog.EmptyList = listInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
dialog.EmptyList:SetPoint("CENTER")
dialog.EmptyList:SetWidth(WIDTH - 80)

-- Buttons ----------------------------------------------------------------------------------------

---The members shown: not in the roster, of a rank ticked, online when asked, matching the search.
---@return Prorata.GuildMember[]
local function shown()
    local list = {}
    for _, member in ipairs(candidates) do
        if not state.hiddenRanks[member.rankIndex or 99] and (not state.online or member.online)
            and (state.search == "" or member.name:lower():find(state.search, 1, true)) then
            list[#list + 1] = member
        end
    end
    return list
end

dialog.SelectAll = Dialogs.CreateButton(dialog, L["Tick all shown"])
dialog.SelectAll:SetPoint("BOTTOMLEFT", Dialogs.SIDE, Dialogs.BOTTOM)
dialog.SelectAll:SetScript("OnClick", function()
    for _, member in ipairs(shown()) do state.selected[member.guid] = true end
    dialog:Refresh()
end)

dialog.SelectNone = Dialogs.CreateButton(dialog, L["Untick all"])
dialog.SelectNone:SetPoint("LEFT", dialog.SelectAll, "RIGHT", 4, 0)
dialog.SelectNone:SetScript("OnClick", function()
    state.selected = {}
    dialog:Refresh()
end)

---The members ticked, still candidates, in the list's order.
---@return string[]
local function ticked()
    local list = {}
    for _, member in ipairs(candidates) do
        if state.selected[member.guid] then list[#list + 1] = member.guid end
    end
    return list
end

dialog.AddButton = Dialogs.CreateButton(dialog, L["Add"])
dialog.AddButton:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE, Dialogs.BOTTOM)
---Puts the players on standby where chosen; says in chat who was put there.
---@param guild Prorata.Guild
---@param guids string[]
local function addStandby(guild, guids)
    local target, now, me, dayStart = state.target, Current.Now(), Current.Player(), Current.DayStart()
    if not target then return end
    local done = {}
    for _, guid in ipairs(guids) do
        local ok, err
        if target.session then
            ok, err = ns.Sessions.AddStandby(guild, target.session, guid, now, me, dayStart)
        else
            ok, err = ns.Rosters.SetStandby(guild, target.roster, guid, true, now, me, dayStart)
        end
        if ok then
            done[#done + 1] = guid
        elseif err == "standby" then
            ns.Print(L["This raid started before standby existed."])
            break
        elseif err == "ended" or err == "session" then
            ns.Print(L["The raid is over."])
            break
        elseif err == "archived" then
            ns.Print(L["The roster is archived."])
            break
        end
    end
    local name = guild.rosters[rosterOf(target)].name
    if #done == 1 then
        local player = ns.Characters.Name(guild, done[1])
        ns.Print((target.session and L["%s is on standby in your raid on %s."] or L["%s is on standby in %s."])
            :format(player, name))
    elseif done[1] then
        ns.Print((target.session and L["%d players on standby in your raid on %s."] or L["%d players on standby in %s."])
            :format(#done, name))
    end
end

dialog.AddButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    local guids = ticked()
    if not guids[1] then return end
    -- Their names and classes known, for the lists.
    for _, member in ipairs(candidates) do
        if state.selected[member.guid] then ns.Characters.Record(guild, member.guid, member.name, member.class) end
    end
    if state.mode == "pick" then
        local choice = state.choice --[[@as Prorata.PlayerChoice]]
        for _, guid in ipairs(guids) do choice:Add(guid) end
        dialog:Hide()
        choice.dialog:Refresh()
        return
    elseif state.mode == "standby" then
        addStandby(guild, guids)
    else
        local roster = state.roster and guild.rosters[state.roster]
        if not roster then return end
        local added = ns.Rosters.AddMembers(guild, state.roster, guids, Current.Now(), Current.Player())
        if #added == 1 then
            ns.Print(L["%s added to %s."]:format(ns.Characters.Name(guild, added[1]), roster.name))
        else
            ns.Print(L["%d players added to %s."]:format(#added, roster.name))
        end
    end
    state.selected = {}
    ns.Changed()
    dialog:Refresh()
end)

-- Refresh ----------------------------------------------------------------------------------------

---Whether a guild member can be added: not in the roster yet; on standby, not there yet (nor in the raid), and a
---member of the roster when asked.
---@param guild Prorata.Guild
---@param guid string
---@return boolean
local function addable(guild, guid)
    if state.mode == "members" then return not ns.Rosters.IsMember(guild, state.roster, guid) end
    if state.mode == "pick" then return state.pickable[guid] == true end
    local target = state.target --[[@as Prorata.StandbyTarget]]
    local roster = rosterOf(target)
    if state.rosterOnly and not ns.Rosters.IsMember(guild, roster, guid) then return false end
    if target.session then return ns.Sessions.Players(guild, target.session)[guid] == nil end
    return not ns.Rosters.IsStandby(guild, roster, guid, Current.DayStart())
end

---Reads the guild's members that can be added again, by rank then name.
local function readCandidates()
    candidates = {}
    if not ns.data or (state.mode ~= "standby" and not state.roster) or (state.mode == "standby" and not state.target) then
        return
    end
    local guild = Current.Guild()
    if state.mode == "pick" then
        -- The roster's players not chosen yet.
        local choice = state.choice --[[@as Prorata.PlayerChoice]]
        state.pickable = choice:RosterPlayerSet()
        for _, guid in ipairs(choice.players) do state.pickable[guid] = nil end
    end
    for _, member in ipairs(Current.GuildMembers()) do
        if addable(guild, member.guid) then candidates[#candidates + 1] = member end
    end
    table.sort(candidates, function(a, b)
        local ra, rb = a.rankIndex or 99, b.rankIndex or 99
        if ra ~= rb then return ra < rb end
        return a.name:lower() < b.name:lower()
    end)
end

---On standby, keeps the target chosen while it is still offered, or takes the first; false when none is.
---@return boolean
local function keepTarget()
    local offered = AddMembersDialog.StandbyTargets()
    for _, target in ipairs(offered) do
        if sameTarget(state.target, target) then return true end
    end
    state.target, state.selected = offered[1], {}
    return state.target ~= nil
end

function dialog:Refresh()
    if not ns.data or not self:IsShown() then return end
    local guild = Current.Guild()
    local standby = state.mode == "standby"
    if standby then
        if not keepTarget() then
            self:Hide()
            return
        end
        self.Target:GenerateMenu()
        self.Note:SetText(state.target.session and L["They get EP from this raid only."]
            or L["They get EP from every raid of %s today, until the daily reset or an officer takes them off the list."]
                :format(guild.rosters[state.target.roster].name))
    else
        local roster = state.roster and guild.rosters[state.roster]
        local picking = state.mode == "pick" and state.choice and state.choice.dialog:IsShown()
        if not roster or roster.archived or not (picking or state.mode == "members" and Current.Can("rosters")) then
            self:Hide()
            return
        end
        self.Roster:SetText(roster.name)
    end
    readCandidates()
    self.Ranks:GenerateMenu()
    local list = shown()
    listBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
    self.EmptyList:SetShown(list[1] == nil)
    self.EmptyList:SetText(candidates[1] and L["No guild member matches."]
        or standby and L["Nobody left to put on standby."]
        or state.mode == "pick" and L["No player of this roster in the guild left to choose."]
        or L["Every guild member is in this roster already."])
    local count = #ticked()
    self.AddButton:SetText(count > 1 and L["Add %d players"]:format(count) or count == 1 and L["Add 1 player"] or L["Add"])
    Dialogs.FitButton(self.AddButton)
    self.AddButton:SetEnabled(count > 0)
    self.SelectAll:SetEnabled(list[1] ~= nil)
    self.SelectNone:SetEnabled(count > 0)
end

---Lays the dialog out for its mode: a roster and its members to add, or a standby target, its note and the roster
---members filter.
local function layOut()
    local standby = state.mode == "standby"
    dialog:SetTitle(standby and L["Add standby"] or state.mode == "pick" and L["Choose players"] or L["Add from the guild"])
    dialog.TopLabel:SetText(standby and L["Add to"] or L["Roster"])
    dialog.Roster:SetShown(not standby)
    dialog.Target:SetShown(standby)
    dialog.Note:SetShown(standby)
    dialog.RosterOnly:SetShown(standby)
    listInset:SetPoint("TOPLEFT", Dialogs.SIDE - 4, standby and STANDBY_LIST_TOP or LIST_TOP)
end

---Opens the dialog: nothing ticked, every rank shown.
local function open()
    state.selected, state.hiddenRanks, state.online = {}, {}, false
    dialog.Online:SetChecked(false)
    dialog.Search:SetText("")
    layOut()
    -- The game sends the guild's list again on asking; GUILD_ROSTER_UPDATE refreshes.
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
    dialog:Show()
    dialog:Refresh()
end

---Opens the dialog on a roster, to add guild members to it.
---@param roster string
function AddMembersDialog.Open(roster)
    state.mode, state.roster = "members", roster
    open()
end

---Opens the dialog to choose players for a correction or a decay: the guild's members who are the roster's players
---(its members and everyone in its ledger), not chosen yet; those ticked go to the choice, and the dialog closes.
---@param choice Prorata.PlayerChoice
function AddMembersDialog.OpenPick(choice)
    state.mode, state.roster, state.choice = "pick", choice.roster, choice
    open()
end

---Closes the dialog when it picks for this choice (its dialog closed).
---@param choice Prorata.PlayerChoice
function AddMembersDialog.ClosePick(choice)
    if state.mode == "pick" and state.choice == choice then dialog:Hide() end
end

---Opens the dialog to put guild members on standby: in the raid the player leads, or a roster's list for an officer;
---the roster's members only, at first.
function AddMembersDialog.OpenStandby()
    state.mode, state.rosterOnly = "standby", true
    dialog.RosterOnly:SetChecked(true)
    open()
end

dialog:RegisterEvent("GUILD_ROSTER_UPDATE")
dialog:SetScript("OnEvent", function(self)
    if self:IsShown() then self:Refresh() end
end)
ns.OnChange(function()
    if dialog:IsShown() then dialog:Refresh() end
end)
