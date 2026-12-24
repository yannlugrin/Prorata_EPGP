local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Main = ns.Main
local Lists = ns.Lists
local Dialogs = ns.Dialogs
local Current = ns.Current
local Rosters = ns.Rosters
local window = Main.Window

-- The Rosters tab: the rosters (new; renamed, archived, deleted by right-click), the chosen one's members (added from the group, the
-- target or a name; removed by right-click) and its settings (saved together). Read-only without the permission to
-- manage the rosters; an archived roster is read-only too.

local TITLE_MIDDLE = -44
local LIST_TOP = -58
-- Under the lists, the middles of: a line, then two lines of buttons, the last one clear of the window's bottom
-- border as the other tabs' footers are.
local LIST_BOTTOM = 98
local LINE_1, LINE_2, LINE_3 = 82, 52, 24
local ROW_HEIGHT = 20
local EMPTY_TEXT_WIDTH = 220
-- The three columns.
local ROSTERS_LEFT, ROSTERS_WIDTH = 8, 176
-- The settings keep their width at the right; the members list takes what the window has left.
local SETTINGS_WIDTH = 192
local SETTINGS_LEFT = Main.WIDTH - 6 - SETTINGS_WIDTH
local MEMBERS_LEFT, MEMBERS_RIGHT = 192, SETTINGS_LEFT - 8
local SETTING_ROW = 28
local SETTING_WIDTH = 56

local ROSTER_ERRORS = {
    name = L["A roster name has 1 to 40 characters."],
    taken = L["Another roster already has this name."],
}

local panel = CreateFrame("Frame", nil, window)
panel:SetAllPoints()
ns.RostersTab = panel
Main.AddTab(L["Rosters"], panel)

---@type boolean whether the archived rosters are listed; not saved
local showArchived = false

---A column's title, above its list.
---@param text string
---@param left number
---@return FontString
local function addTitle(text, left)
    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", panel, "TOPLEFT", left + 4, TITLE_MIDDLE)
    title:SetJustifyH("LEFT")
    title:SetText(text)
    return title
end

---A scrolling list in an inset, without header.
---@param left number
---@param right number from the panel's left
---@param bottom number
---@param init fun(row: Frame, entry: table)
---@return Frame inset
---@return table box the WowScrollBoxList
local function addList(left, right, bottom, init)
    local inset = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
    inset:SetPoint("TOPLEFT", left, LIST_TOP)
    inset:SetPoint("BOTTOMRIGHT", panel, "BOTTOMLEFT", right, bottom)
    local box = CreateFrame("Frame", nil, inset, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", 4, -4)
    box:SetPoint("BOTTOMRIGHT", -20, 4)
    local bar = CreateFrame("EventFrame", nil, inset, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Button", init)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    ScrollUtil.AddManagedScrollBarVisibilityBehavior(box, bar)
    ns.Skin.Apply(function(S)
        S.Inset(inset)
        S.ScrollBar(bar)
    end)
    return inset, box
end

---A button at a line under a column.
---@param text string
---@param left number
---@param line number
---@return Button
local function addButton(text, left, line)
    local button = Lists.CreateButton(panel, text)
    button:SetPoint("LEFT", panel, "BOTTOMLEFT", left, line)
    return button
end

-- Rosters ----------------------------------------------------------------------------------------

-- Right of the window's portrait, which covers the column's top left.
addTitle(L["Rosters"], Lists.TOP_BAR_LEFT)

---A roster of the list.
---@class Prorata.RosterEntry
---@field id string
---@field roster Prorata.Roster
---@field members integer
---@field chosen boolean

---@class Prorata.RosterRow: Button
---@field Selected Texture
---@field Mine Texture the player is a member
---@field Name FontString
---@field Count FontString
---@field GetElementData fun(self): Prorata.RosterEntry

---Opens a roster's menu: rename it, archive it or bring it back, delete it once archived.
---@type fun(row: Frame, id: string)
local openRosterMenu

---@param row Prorata.RosterRow
---@param entry Prorata.RosterEntry
local function initRosterRow(row, entry)
    if not row.Name then
        row.Selected = Lists.CreateRowHighlight(row)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.Mine = Lists.CreateRowMark(row)
        row.Count = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.Count:SetPoint("RIGHT", -4, 0)
        row.Name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.Name:SetPoint("LEFT", 4, 0)
        row.Name:SetPoint("RIGHT", row.Count, "LEFT", -4, 0)
        row.Name:SetJustifyH("LEFT")
        row.Name:SetWordWrap(false)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnClick", function(self, button)
            Current.SetRoster(self:GetElementData().id)
            ns.Changed()
            if button == "RightButton" and Current.Can("rosters") then openRosterMenu(self, self:GetElementData().id) end
        end)
        row:SetScript("OnEnter", function(self)
            if not Current.Can("rosters") then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self:GetElementData().roster.name, 1, 1, 1, 1, true)
            GameTooltip:AddLine(L["Right-click: rename, archive or delete."], NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g,
                NORMAL_FONT_COLOR.b, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
    row.Selected:SetShown(entry.chosen)
    row.Mine:SetShown(Rosters.IsMember(Current.Guild(), entry.id, Current.Player()))
    local archived = entry.roster.archived
    row.Name:SetText(archived and L["%s (archived)"]:format(entry.roster.name) or entry.roster.name)
    row.Name:SetFontObject(archived and "GameFontDisable" or "GameFontHighlight")
    row.Count:SetText(tostring(entry.members))
end

panel.RosterInset, panel.RosterList = addList(ROSTERS_LEFT, ROSTERS_LEFT + ROSTERS_WIDTH, LIST_BOTTOM, initRosterRow)

panel.NoRosters = panel.RosterInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
panel.NoRosters:SetPoint("CENTER")
panel.NoRosters:SetWidth(ROSTERS_WIDTH - 20)
panel.NoRosters:SetText(L["No roster yet"])

panel.ShowArchived = Dialogs.CreateCheckbox(panel, L["Show archived rosters"], panel, "BOTTOMLEFT", ROSTERS_LEFT, LINE_2)
-- Small, to stay in its column.
panel.ShowArchived.Text:SetFontObject("GameFontHighlightSmall")
Lists.ClickableLabel(panel.ShowArchived)
panel.ShowArchived:SetScript("OnClick", function(self)
    showArchived = self:GetChecked()
    panel:Refresh()
end)

---The chosen roster's ID and data, or nil.
---@return string? id
---@return Prorata.Roster?
local function chosen()
    local id = Current.Roster()
    if not id then return nil end
    return id, Current.Guild().rosters[id]
end


---Asks for a name and creates the roster, then chooses it and shows it in the Rosters tab, where its settings are.
function Main.NewRoster()
    Dialogs.AskName(L["The new roster's name:"], nil, L["Create"], function(name)
        if not Current.Can("rosters") then return end
        local id, err = Rosters.Create(Current.Guild(), name, Current.Now(), Current.Player())
        if not id then
            if err then ns.Print(ROSTER_ERRORS[err]) end
            return
        end
        Current.SetRoster(id)
        Main.SelectTab(panel)
        ns.Changed()
    end)
end

panel.NewButton = addButton(L["New"], ROSTERS_LEFT, LINE_3)
panel.NewButton:SetWidth(ROSTERS_WIDTH)
panel.NewButton:SetScript("OnClick", Main.NewRoster)

---Asks for the roster's new name.
---@param id string
local function rename(id)
    local roster = Current.Guild().rosters[id]
    if not roster then return end
    Dialogs.AskName(L["The roster %s's new name:"], roster.name, L["Rename"], function(name)
        if not Current.Can("rosters") then return end
        local ok, err = Rosters.Rename(Current.Guild(), id, name, Current.Now(), Current.Player())
        if not ok and err and ROSTER_ERRORS[err] then ns.Print(ROSTER_ERRORS[err]) end
        ns.Changed()
    end)
end

---Archives the roster, or brings it back.
---@param id string
local function archive(id)
    local roster = Current.Guild().rosters[id]
    if not roster or not Current.Can("rosters") then return end
    if not Rosters.SetArchived(Current.Guild(), id, not roster.archived, Current.Now(), Current.Player()) then
        ns.Print(L["A session is open on %s: end it first with /prorata end."]:format(roster.name))
        return
    end
    ns.Changed()
end

---Deletes an archived roster, once confirmed.
---@param id string
local function delete(id)
    local guild = Current.Guild()
    local roster = guild.rosters[id]
    if not roster or not roster.archived then return end
    local members, entries, sessions = Rosters.Contents(guild, id)
    local text = L["Delete %s? Its %d members, %d ledger entries and %d sessions go with it, and it can't be undone."]
        :format(roster.name, members, entries, sessions)
    StaticPopup_ShowGenericConfirmation((text:gsub("%%", "%%%%")), function()
        if not Current.Can("rosters") or not Rosters.Delete(guild, id, Current.Now(), Current.Player()) then return end
        Current.SetRoster(nil)
        ns.Changed()
    end)
end

openRosterMenu = function(row, id)
    local roster = Current.Guild().rosters[id]
    if not roster then return end
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateTitle(roster.name)
        if not roster.archived then root:CreateButton(L["Rename"], function() rename(id) end) end
        root:CreateButton(roster.archived and L["Bring back"] or L["Archive"], function() archive(id) end)
        -- Only an archived roster: the item says so on the others.
        local button = root:CreateButton(roster.archived and L["Delete"] or L["Delete (archive it first)"],
            function() delete(id) end)
        button:SetEnabled(roster.archived == true)
    end)
end

-- Members ----------------------------------------------------------------------------------------

panel.MembersTitle = addTitle("", MEMBERS_LEFT)
panel.MembersTitle:SetPoint("RIGHT", panel, "TOPLEFT", MEMBERS_RIGHT, TITLE_MIDDLE)
panel.MembersTitle:SetWordWrap(false)

local RANK_WIDTH, JOINED_WIDTH = 86, 52

---A member of the list.
---@class Prorata.MemberEntry
---@field guid string
---@field name string
---@field class string?
---@field rank string?
---@field joined number

---@class Prorata.MemberRow: Button
---@field ClassIcon Texture
---@field Name FontString
---@field Rank FontString
---@field Joined FontString
---@field GetElementData fun(self): Prorata.MemberEntry

---Whether the chosen roster can change now: chosen, not archived, and the rank allowed.
---@return boolean
local function editable()
    local _, roster = chosen()
    return roster ~= nil and not roster.archived and Current.Can("rosters")
end

---The right-click menu of a member: remove them.
---@param row Prorata.MemberRow
---@param button string
local function openMemberMenu(row, button)
    if button ~= "RightButton" or not editable() then return end
    local entry = row:GetElementData()
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateTitle(Lists.ClassColoredName(entry.name, entry.class))
        root:CreateButton(L["Remove from the roster"], function()
            local id = chosen()
            if not id or not editable() then return end
            Rosters.RemoveMember(Current.Guild(), id, entry.guid, Current.Now(), Current.Player())
            ns.Changed()
        end)
    end)
end

---@param row Prorata.MemberRow
---@param entry Prorata.MemberEntry
local function initMemberRow(row, entry)
    if not row.Name then
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.ClassIcon = row:CreateTexture(nil, "ARTWORK")
        row.ClassIcon:SetSize(Lists.CLASS_ICON_SIZE, Lists.CLASS_ICON_SIZE)
        row.ClassIcon:SetPoint("LEFT", 4, 0)
        row.Joined = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.Joined:SetPoint("RIGHT", -4, 0)
        row.Joined:SetWidth(JOINED_WIDTH)
        row.Joined:SetJustifyH("RIGHT")
        row.Rank = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.Rank:SetPoint("RIGHT", row.Joined, "LEFT", -4, 0)
        row.Rank:SetWidth(RANK_WIDTH)
        row.Rank:SetJustifyH("LEFT")
        row.Rank:SetWordWrap(false)
        row.Name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.Name:SetPoint("LEFT", row.ClassIcon, "RIGHT", 6, 0)
        row.Name:SetPoint("RIGHT", row.Rank, "LEFT", -4, 0)
        row.Name:SetJustifyH("LEFT")
        row.Name:SetWordWrap(false)
        row:SetScript("OnClick", openMemberMenu)
        -- A left click opens their card.
        Lists.OpenCardOnClick(row, function(self) return self:GetElementData().guid end, function()
            if editable() then GameTooltip:AddLine(L["Right-click: remove from the roster."], 1, 1, 1) end
        end)
    end
    Lists.SetClassIcon(row.ClassIcon, entry.class)
    row.Name:SetText(Lists.ClassColoredName(entry.name, entry.class))
    row.Rank:SetText(entry.rank or "")
    row.Joined:SetText(ns.Store.FormatDate(entry.joined, "short"))
end

panel.MemberInset, panel.MemberList = addList(MEMBERS_LEFT, MEMBERS_RIGHT, LIST_BOTTOM, initMemberRow)

panel.EmptyMembers = panel.MemberInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
panel.EmptyMembers:SetPoint("CENTER")
panel.EmptyMembers:SetWidth(EMPTY_TEXT_WIDTH)

-- Under the members: what adding gives, then the ways to add.
panel.AddNote = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
panel.AddNote:SetPoint("LEFT", panel, "BOTTOMLEFT", MEMBERS_LEFT + 4, LINE_1)
panel.AddNote:SetPoint("RIGHT", panel, "BOTTOMLEFT", MEMBERS_RIGHT, LINE_1)
panel.AddNote:SetJustifyH("LEFT")
panel.AddNote:SetWordWrap(false)

---Adds players to the chosen roster; says in chat who was added.
---@param guids string[]
local function addMembers(guids)
    local id, roster = chosen()
    if not id or not roster or not editable() then return end
    local guild = Current.Guild()
    local added = Rosters.AddMembers(guild, id, guids, Current.Now(), Current.Player())
    if #added == 1 then
        ns.Print(L["%s added to %s."]:format(ns.Characters.Name(guild, added[1]), roster.name))
    else
        ns.Print(L["%d players added to %s."]:format(#added, roster.name))
    end
    ns.Changed()
end

panel.NameInput = Dialogs.CreateInput(panel, 150, 40)
-- The game's field draws its border left of its frame; a skinned one on it.
panel.NameInput:SetPoint("LEFT", panel, "BOTTOMLEFT", MEMBERS_LEFT + 6, LINE_2)
ns.Skin.Apply(function()
    panel.NameInput:ClearAllPoints()
    panel.NameInput:SetPoint("LEFT", panel, "BOTTOMLEFT", MEMBERS_LEFT, LINE_2)
end)

local function addByName()
    local text = panel.NameInput:GetText():match("^%s*(.-)%s*$")
    -- Without a name, the target.
    local guid = Current.FindPlayer(Current.Guild(), text)
    if not guid then
        ns.Print(L["No player found: give a name, or target the player."])
        return
    end
    panel.NameInput:SetText("")
    addMembers({ guid })
end
---The players who aren't members yet, for the game's name completion: the group's first, then the guild's, then the
---characters seen before (in the colours the game gives them).
---@param text string
---@param max number
---@return Prorata.Completion[]
local function completions(text, max)
    local id = chosen()
    if not id then return {} end
    local guild, lower, results, seen = Current.Guild(), text:lower(), {}, {}
    local function add(guid, name, priority)
        if #results < max and not seen[guid] and not Rosters.IsMember(guild, id, guid)
            and Dialogs.NameMatches(name, lower) then
            results[#results + 1] = { name = name, priority = priority }
        end
        seen[guid] = true
    end
    for _, member in ipairs(Current.GroupMembers()) do
        add(member.guid, member.name, Enum.AutoCompletePriority.InGroup)
    end
    for _, member in ipairs(Current.GuildMembers()) do add(member.guid, member.name, Enum.AutoCompletePriority.Guild) end
    for guid, character in pairs(guild.characters) do add(guid, character.name, Enum.AutoCompletePriority.Other) end
    return results
end

Dialogs.SetNameCompletion(panel.NameInput, completions, function(name)
    panel.NameInput:SetText(name)
    addByName()
    panel.NameInput:ClearFocus()
end, function()
    addByName()
    panel.NameInput:ClearFocus()
end)

panel.AddButton = Lists.CreateButton(panel, L["Add"])
panel.AddButton:SetPoint("RIGHT", panel, "BOTTOMLEFT", MEMBERS_RIGHT, LINE_2)
panel.AddButton:SetScript("OnClick", addByName)

panel.AddTargetButton = addButton(L["Add the target"], MEMBERS_LEFT, LINE_3)
panel.AddTargetButton:SetScript("OnClick", function()
    local guid = Current.FindPlayer(Current.Guild(), "")
    if not guid then
        ns.Print(L["No player found: give a name, or target the player."])
        return
    end
    addMembers({ guid })
end)

panel.AddGroupButton = addButton(L["Add the group"], MEMBERS_LEFT, LINE_3)
panel.AddGroupButton:SetScript("OnClick", function()
    addMembers(Current.Record(Current.Guild(), Current.GroupMembers()))
end)

-- Many at once: the guild's members, ticked by rank or by name.
panel.AddGuildButton = addButton(L["Add from the guild"], MEMBERS_LEFT, LINE_3)
panel.AddGuildButton:SetScript("OnClick", function()
    local id = chosen()
    if id and editable() then ns.AddMembersDialog.Open(id) end
end)

-- The three buttons share the column, its edges theirs, each as wide as its text needs at least; Add over the last,
-- the name field up to it.
do
    local buttons = { panel.AddTargetButton, panel.AddGroupButton, panel.AddGuildButton }
    local third = (MEMBERS_RIGHT - MEMBERS_LEFT - 8) / 3
    for _, button in ipairs(buttons) do button:SetWidth(math.max(third, button:GetTextWidth() + 24)) end
    panel.AddGuildButton:ClearAllPoints()
    panel.AddGuildButton:SetPoint("RIGHT", panel, "BOTTOMLEFT", MEMBERS_RIGHT, LINE_3)
    panel.AddGroupButton:ClearAllPoints()
    panel.AddGroupButton:SetPoint("LEFT", panel, "BOTTOMLEFT",
        (MEMBERS_LEFT + panel.AddTargetButton:GetWidth() + MEMBERS_RIGHT - panel.AddGuildButton:GetWidth()) / 2
        - panel.AddGroupButton:GetWidth() / 2, LINE_3)
    panel.AddButton:SetWidth(panel.AddGuildButton:GetWidth())
    -- The field's border is drawn 5 pixels left of its text.
    panel.NameInput:SetWidth(MEMBERS_RIGHT - MEMBERS_LEFT - panel.AddButton:GetWidth() - 4 - 6)
    ns.Skin.Apply(function()
        panel.NameInput:SetWidth(MEMBERS_RIGHT - MEMBERS_LEFT - panel.AddButton:GetWidth() - 4)
    end)
end

-- Settings ---------------------------------------------------------------------------------------

addTitle(L["Settings"], SETTINGS_LEFT)

panel.SettingsInset = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
panel.SettingsInset:SetPoint("TOPLEFT", SETTINGS_LEFT, LIST_TOP)
panel.SettingsInset:SetPoint("BOTTOMRIGHT", -6, LIST_BOTTOM)
ns.Skin.Apply(function(S) S.Inset(panel.SettingsInset) end)

-- The roster's settings, in their order.
local SETTINGS = {
    { key = "startingEP", label = ns.Commands.SETTING_LABELS.startingEP, tooltip = L["The EP a player gets once, on joining the roster."] },
    { key = "baseGP", label = ns.Commands.SETTING_LABELS.baseGP, tooltip = L["Added to every player's GP for the priority; it never decays. At least 1."] },
    { key = "minEP", label = ns.Commands.SETTING_LABELS.minEP, tooltip = L["Below it, a player is ranked after the others of the same response."] },
    { key = "sessionEP", label = ns.Commands.SETTING_LABELS.sessionEP, tooltip = L["The EP for being in a session: at its start, or on joining it later."] },
    { key = "startBonusEP", label = ns.Commands.SETTING_LABELS.startBonusEP, tooltip = L["More EP for being there at a session's start."] },
    { key = "decayPercent", label = ns.Commands.SETTING_LABELS.decayPercent, tooltip = L["The weekly decay's percentage, 0 to 100."] },
    { key = "standbyPercent", label = ns.Commands.SETTING_LABELS.standbyPercent, tooltip = L["The share of the session EP a standby player gets, 0 to 100. No start bonus."] },
    { key = "standbyConfirm", label = ns.Commands.SETTING_LABELS.standbyConfirm, checkbox = true,
        tooltip = L["Ticked, a standby player gets 0 at a session's start, and the EP once they confirm they are there, from the Standby tab, on any character of their account. Unticked, they get it at once."] },
}

---@type { roster: string?, values: table<string, string>, ruleset: string? } what was changed and not saved yet
local pending = { values = {} }

---Forgets what wasn't saved, for this roster or another one.
---@param roster string?
local function resetPending(roster)
    pending = { roster = roster, values = {} }
end

local settingInputs = {}
for i, setting in ipairs(SETTINGS) do
    local y = -14 - (i - 1) * SETTING_ROW
    local function showTooltip(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(setting.label, 1, 1, 1, 1, true)
        GameTooltip:AddLine(setting.tooltip, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true)
        GameTooltip:Show()
    end
    if setting.checkbox then
        -- A switch: 1 ticked, 0 not.
        local checkbox = Dialogs.CreateCheckbox(panel.SettingsInset, setting.label, panel.SettingsInset, "TOPLEFT", 10, y)
        checkbox:SetScript("OnClick", function(self)
            pending.values[setting.key] = self:GetChecked() and "1" or "0"
            panel:Refresh()
        end)
        checkbox:SetScript("OnEnter", showTooltip)
        checkbox:SetScript("OnLeave", GameTooltip_Hide)
        settingInputs[setting.key] = checkbox
    else
        local label = panel.SettingsInset:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("LEFT", panel.SettingsInset, "TOPLEFT", 10, y)
        label:SetText(setting.label)
        local input = Dialogs.CreateInput(panel.SettingsInset, SETTING_WIDTH, 7)
        Dialogs.AlignRight(input)
        input:SetPoint("RIGHT", panel.SettingsInset, "TOPRIGHT", -10, y)
        input:SetScript("OnTextChanged", function(self, userInput)
            if not userInput then return end
            pending.values[setting.key] = self:GetText()
            panel:Refresh()
        end)
        input:SetScript("OnEnter", showTooltip)
        input:SetScript("OnLeave", GameTooltip_Hide)
        settingInputs[setting.key] = input
    end
end

-- The ruleset, once there is a choice.
local rulesetY = -14 - #SETTINGS * SETTING_ROW
panel.RulesetLabel = panel.SettingsInset:CreateFontString(nil, "OVERLAY", "GameFontNormal")
panel.RulesetLabel:SetPoint("LEFT", panel.SettingsInset, "TOPLEFT", 10, rulesetY)
panel.RulesetLabel:SetText(L["Ruleset"])
panel.Ruleset = Dialogs.CreateDropdown(panel.SettingsInset, 0)
panel.Ruleset:SetPoint("LEFT", panel.SettingsInset, "TOPLEFT", 8, rulesetY - 26)
panel.Ruleset:SetPoint("RIGHT", panel.SettingsInset, "TOPRIGHT", -8, rulesetY - 26)

---The ruleset shown for the chosen roster: the one picked and not saved, else its own.
---@return string?
local function shownRuleset()
    local id = chosen()
    if not id then return nil end
    return pending.ruleset or select(2, ns.Rulesets.OfRoster(Current.Guild(), id))
end

panel.Ruleset:SetupMenu(function(_, root)
    if not ns.data then return end
    local guild = Current.Guild()
    for _, id in ipairs(ns.Rulesets.List(guild)) do
        root:CreateRadio(Current.RulesetName(guild, id), function() return shownRuleset() == id end, function()
            pending.ruleset = id
            panel:Refresh()
        end)
    end
end)

---@return boolean
local function hasPending()
    return next(pending.values) ~= nil or pending.ruleset ~= nil
end

---Saves the settings typed and the ruleset picked.
local function save()
    local id = chosen()
    if not id or not editable() then return end
    local guild, now, me = Current.Guild(), Current.Now(), Current.Player()
    local refused = {}
    for _, setting in ipairs(SETTINGS) do
        local text = pending.values[setting.key]
        if text then
            -- A decimal comma too, as French writes it.
            local value = tonumber((text:gsub(",", "."):match("^%s*(.-)%s*$")))
            if value and Rosters.SetSetting(guild, id, setting.key, value, now, me) then
                pending.values[setting.key] = nil
            else
                refused[#refused + 1] = setting.label
            end
        end
    end
    if pending.ruleset then
        Rosters.SetRuleset(guild, id, pending.ruleset, now, me)
        pending.ruleset = nil
    end
    -- What was refused stays typed, to be fixed.
    for _, label in ipairs(refused) do ns.Print(L["Not a valid value for %s."]:format(label)) end
    ns.Changed()
end

-- Save and Revert on the bottom line, the settings' width between them.
local SETTINGS_HALF = (SETTINGS_WIDTH - 4) / 2
panel.SaveButton = addButton(L["Save"], SETTINGS_LEFT, LINE_3)
panel.SaveButton:SetWidth(SETTINGS_HALF)
panel.SaveButton:SetScript("OnClick", function()
    local id, roster = chosen()
    if not id or not roster then return end
    local guild = Current.Guild()
    local _, old = ns.Rulesets.OfRoster(guild, id)
    if not pending.ruleset or pending.ruleset == old then
        save()
        return
    end
    -- Another ruleset changes the price of every item awarded from now on: said before, to be sure.
    local text = L["Change the ruleset of %s from %s to %s? The items awarded from now on will cost the GP of %s, its formula and its prices set by hand; past awards keep their GP. Be careful with this change."]
        :format(roster.name, Current.RulesetName(guild, old), Current.RulesetName(guild, pending.ruleset),
            Current.RulesetName(guild, pending.ruleset))
    StaticPopup_ShowCustomGenericConfirmation({
        text = (text:gsub("%%", "%%%%")),
        callback = save,
        -- No, or Escape: the roster's own ruleset again; the values typed stay.
        cancelCallback = function()
            pending.ruleset = nil
            panel:Refresh()
        end,
    })
end)

panel.RevertButton = addButton(L["Revert"], SETTINGS_LEFT, LINE_3)
panel.RevertButton:SetWidth(SETTINGS_HALF)
panel.RevertButton:ClearAllPoints()
panel.RevertButton:SetPoint("RIGHT", panel, "BOTTOMLEFT", SETTINGS_LEFT + SETTINGS_WIDTH, LINE_3)
panel.RevertButton:SetScript("OnClick", function()
    resetPending(chosen())
    panel:Refresh()
end)

-- The player's own choice, on the members' title line, at its right: the roster chosen at login.
panel.Favorite = Dialogs.CreateCheckbox(panel, L["My default roster"], panel, "TOPLEFT", MEMBERS_LEFT, TITLE_MIDDLE)

---Puts the checkbox's label against the members list's right edge, the title stopping before the box.
local function placeFavorite()
    local _, _, _, labelX = panel.Favorite.Text:GetPoint(1)
    local width = panel.Favorite:GetWidth() + (labelX or 0) + panel.Favorite.Text:GetStringWidth()
    panel.Favorite:ClearAllPoints()
    panel.Favorite:SetPoint("LEFT", panel, "TOPLEFT", MEMBERS_RIGHT - width, TITLE_MIDDLE)
    panel.MembersTitle:SetPoint("RIGHT", panel, "TOPLEFT",
        panel.Favorite:IsShown() and MEMBERS_RIGHT - width - 12 or MEMBERS_RIGHT, TITLE_MIDDLE)
end
panel.Favorite:SetScript("OnClick", function(self)
    local id = chosen()
    if not id then return end
    Current.SetFavoriteRoster(self:GetChecked() and id or nil)
    panel:Refresh()
end)
panel.Favorite:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(L["My default roster"], 1, 1, 1, 1, true)
    GameTooltip:AddLine(L["Chosen when you log in, instead of the first roster you are a member of. For this character only."],
        NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true)
    GameTooltip:Show()
end)
panel.Favorite:SetScript("OnLeave", GameTooltip_Hide)

-- Refresh ----------------------------------------------------------------------------------------

---A number as a field shows it: 100, 12.5.
---@param value number
---@return string
local function showNumber(value)
    if value == math.floor(value) then return ("%d"):format(value) end
    return (("%.2f"):format(value):gsub("0+$", ""))
end

---@param guild Prorata.Guild
---@param chosenId string?
local function refreshRosters(guild, chosenId)
    local entries = {}
    for _, id in ipairs(Rosters.List(guild, true)) do
        local roster = guild.rosters[id]
        -- The chosen one always, archived or not.
        if showArchived or not roster.archived or id == chosenId then
            entries[#entries + 1] = { id = id, roster = roster, members = #Rosters.Members(guild, id),
                chosen = id == chosenId }
        end
    end
    panel.RosterList:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)
    panel.NoRosters:SetShown(Rosters.List(guild, true)[1] == nil)
    panel.ShowArchived:SetChecked(showArchived)
end

---@param guild Prorata.Guild
---@param id string?
---@param roster Prorata.Roster?
local function refreshMembers(guild, id, roster)
    local entries = {}
    if id and roster then
        local ranks = {}
        for _, member in ipairs(Current.GuildMembers()) do ranks[member.guid] = member.rank end
        for _, guid in ipairs(Rosters.Members(guild, id)) do
            entries[#entries + 1] = { guid = guid, name = ns.Characters.Name(guild, guid), class = Lists.ClassOf(guild, guid),
                rank = ranks[guid], joined = roster.members[guid].at }
        end
        table.sort(entries, function(a, b) return a.name:lower() < b.name:lower() end)
        panel.MembersTitle:SetText(L["Members of %s (%d)"]:format(roster.name, #entries))
    else
        panel.MembersTitle:SetText(L["Members"])
    end
    panel.MemberList:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)
    panel.EmptyMembers:SetShown(entries[1] == nil)
    panel.EmptyMembers:SetText(not id and L["Choose a roster on the left, or create one with New."]
        or L["No member yet."])

    local canEdit = editable()
    panel.AddNote:SetShown(canEdit)
    if roster then
        panel.AddNote:SetText(L["A player added gets the starting EP once: %s."]:format(showNumber(roster.settings.startingEP)))
    end
    for _, control in ipairs({ panel.NameInput, panel.AddButton, panel.AddTargetButton, panel.AddGroupButton,
        panel.AddGuildButton }) do
        Lists.SetAllowed(control, "rosters", nil, canEdit)
    end
    panel.AddGroupButton:SetEnabled(ns.Current.InGroup())
    panel.AddGuildButton:SetEnabled(IsInGuild())
end

---@param guild Prorata.Guild
---@param id string?
---@param roster Prorata.Roster?
local function refreshSettings(guild, id, roster)
    if pending.roster ~= id then resetPending(id) end
    local canEdit = editable()
    panel.SettingsInset:SetShown(roster ~= nil)
    for _, setting in ipairs(SETTINGS) do
        local input = settingInputs[setting.key]
        if setting.checkbox then
            if roster then
                input:SetChecked(tonumber(pending.values[setting.key] or roster.settings[setting.key]) == 1)
            end
        else
            if roster and not input:HasFocus() then
                input:SetText(pending.values[setting.key] or showNumber(roster.settings[setting.key]))
                input:SetCursorPosition(0)
            end
            input:SetTextColor((canEdit and HIGHLIGHT_FONT_COLOR or GRAY_FONT_COLOR):GetRGB())
        end
        input:SetEnabled(canEdit)
    end
    local several = #ns.Rulesets.List(guild) > 1
    panel.RulesetLabel:SetShown(several)
    panel.Ruleset:SetShown(several)
    panel.Ruleset:SetEnabled(canEdit)
    panel.Ruleset:GenerateMenu()
    -- Not on an archived roster: it is never chosen at login.
    panel.Favorite:SetShown(roster ~= nil and not roster.archived)
    panel.Favorite:SetChecked(id ~= nil and Current.FavoriteRoster() == id)
    placeFavorite()
    Lists.SetAllowed(panel.SaveButton, "rosters", hasPending(), roster ~= nil and not roster.archived)
    Lists.SetAllowed(panel.RevertButton, "rosters", hasPending(), roster ~= nil and not roster.archived)
end

---Shows the rosters, and the chosen one's members and settings.
function panel:Refresh()
    if not ns.data then return end
    local guild = Current.Guild()
    local id, roster = chosen()
    refreshRosters(guild, id)
    refreshMembers(guild, id, roster)
    refreshSettings(guild, id, roster)

    Lists.SetAllowed(self.NewButton, "rosters")
end

panel:SetScript("OnShow", function(self)
    -- The game's guild list, offline members included, may not be whole until asked for, as the guild window does;
    -- the server sends it at most every few seconds, and GUILD_ROSTER_UPDATE follows.
    if IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
    self:Refresh()
end)
ns.OnChange(function()
    if panel:IsVisible() then panel:Refresh() end
end)
-- The members' ranks come from the guild list.
panel:RegisterEvent("GUILD_ROSTER_UPDATE")
panel:SetScript("OnEvent", function(self)
    if self:IsVisible() then self:Refresh() end
end)
