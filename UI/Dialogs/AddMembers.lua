local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Dialogs = ns.Dialogs
local Lists = ns.Lists
local Current = ns.Current

-- Adding guild members to a roster at once: the guild's members not in it yet, by rank, online or not, searched by
-- name; those ticked are added in one entry (Rosters.AddMembers), with the starting EP.
---@class Prorata.AddMembersDialog
local AddMembersDialog = {}
ns.AddMembersDialog = AddMembersDialog

local WIDTH, HEIGHT = 480, 540
-- The lines' middles, below the dialog's top.
local ROSTER_Y, RANKS_Y, SEARCH_Y = -44, -74, -104
local LIST_TOP = -124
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

---@class Prorata.AddMembersState
---@field roster string? the roster added to
---@field hiddenRanks table<integer, true> the rank indexes unticked
---@field online boolean only the members online
---@field search string lower case
---@field selected table<string, true> the members ticked, by GUID

---@type Prorata.AddMembersState
local state = { hiddenRanks = {}, online = false, search = "", selected = {} }
---@type Prorata.GuildMember[] the guild's members not in the roster, by rank then name
local candidates = {}

local dialog = Dialogs.Create("ProrataAddMembersDialog", L["Add from the guild"], WIDTH, HEIGHT)

-- Lines ------------------------------------------------------------------------------------------

Dialogs.AddLabel(dialog, L["Roster"], ROSTER_Y)
dialog.Roster = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
Dialogs.Place(dialog.Roster, dialog, ROSTER_Y)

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
listInset:SetPoint("TOPLEFT", Dialogs.SIDE - 4, LIST_TOP)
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
dialog.AddButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    local roster = state.roster and guild.rosters[state.roster]
    local guids = ticked()
    if not roster or not guids[1] then return end
    -- Their names and classes known, for the lists.
    for _, member in ipairs(candidates) do
        if state.selected[member.guid] then ns.Characters.Record(guild, member.guid, member.name, member.class) end
    end
    local added = ns.Rosters.AddMembers(guild, state.roster, guids, Current.Now(), Current.Player())
    if #added == 1 then
        ns.Print(L["%s added to %s."]:format(ns.Characters.Name(guild, added[1]), roster.name))
    else
        ns.Print(L["%d players added to %s."]:format(#added, roster.name))
    end
    state.selected = {}
    ns.Changed()
    dialog:Refresh()
end)

-- Refresh ----------------------------------------------------------------------------------------

---Reads the guild's members not in the roster again, by rank then name.
local function readCandidates()
    candidates = {}
    if not ns.data or not state.roster then return end
    local guild = Current.Guild()
    for _, member in ipairs(Current.GuildMembers()) do
        if not ns.Rosters.IsMember(guild, state.roster, member.guid) then candidates[#candidates + 1] = member end
    end
    table.sort(candidates, function(a, b)
        local ra, rb = a.rankIndex or 99, b.rankIndex or 99
        if ra ~= rb then return ra < rb end
        return a.name:lower() < b.name:lower()
    end)
end

function dialog:Refresh()
    if not ns.data or not self:IsShown() then return end
    local guild = Current.Guild()
    local roster = state.roster and guild.rosters[state.roster]
    if not roster or roster.archived or not Current.Can("rosters") then
        self:Hide()
        return
    end
    readCandidates()
    self.Roster:SetText(roster.name)
    self.Ranks:GenerateMenu()
    local list = shown()
    listBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
    self.EmptyList:SetShown(list[1] == nil)
    self.EmptyList:SetText(candidates[1] and L["No guild member matches."]
        or L["Every guild member is in this roster already."])
    local count = #ticked()
    self.AddButton:SetText(count > 0 and L["Add %d players"]:format(count) or L["Add"])
    Dialogs.FitButton(self.AddButton)
    self.AddButton:SetEnabled(count > 0)
    self.SelectAll:SetEnabled(list[1] ~= nil)
    self.SelectNone:SetEnabled(count > 0)
end

---Opens the dialog on a roster: nothing ticked, every rank shown.
---@param roster string
function AddMembersDialog.Open(roster)
    state.roster, state.selected, state.hiddenRanks, state.online = roster, {}, {}, false
    dialog.Online:SetChecked(false)
    dialog.Search:SetText("")
    -- The game sends the guild's list again on asking; GUILD_ROSTER_UPDATE refreshes.
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
    dialog:Show()
    dialog:Refresh()
end

dialog:RegisterEvent("GUILD_ROSTER_UPDATE")
dialog:SetScript("OnEvent", function(self)
    if self:IsShown() then self:Refresh() end
end)
ns.OnChange(function()
    if dialog:IsShown() then dialog:Refresh() end
end)
