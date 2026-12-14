local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Main = ns.Main
local Lists = ns.Lists
local Dialogs = ns.Dialogs
local Current = ns.Current
local Sessions = ns.Sessions
local Rosters = ns.Rosters
local window = Main.Window

-- The Standby tab: the players on call, outside the group, in every active roster and open session. A roster's
-- standby list gives its players a part in each of its sessions; a leader adds a standby player to their own session
-- only. A standby player confirms they are there here, from any character of their account; an officer or the
-- session's leader confirms them by clicking their EP.

local INTRO_TOP, LIST_TOP = -32, -62
local ROW_HEIGHT = 22
local ICON_LEFT = 4
local EMPTY_TEXT_WIDTH = 400

-- From right to left.
local COLUMNS = {
    { key = "ep", width = 70, label = L["EP"], justify = "RIGHT" },
    { key = "state", width = 130, label = L["State"], gap = 12 },
    { key = "raid", width = 150, label = L["Raid"] },
    { key = "roster", width = 130, label = L["Roster"] },
}
local columnsWidth = Lists.LayOut(COLUMNS)
local columnByKey = {}
for _, column in ipairs(COLUMNS) do columnByKey[column.key] = column end

local panel = CreateFrame("Frame", nil, window)
panel:SetAllPoints()
Main.AddTab(L["Standby"], panel)

panel.Intro = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
panel.Intro:SetPoint("TOPLEFT", Lists.TOP_BAR_LEFT + 6, INTRO_TOP)
panel.Intro:SetPoint("TOPRIGHT", -14, INTRO_TOP)
panel.Intro:SetJustifyH("LEFT")
panel.Intro:SetJustifyV("TOP")
panel.Intro:SetWordWrap(true)
panel.Intro:SetText(L["Players on call outside the group: they get EP from the raids of their roster, for the day; the lists start empty at the daily reset. When asked, they confirm they are there, from any of their characters."])

-- List -------------------------------------------------------------------------------------------

---A standby player in a roster, in one of its open sessions or none.
---@class Prorata.StandbyLine
---@field key string the roster, the session and the player: what stays selected
---@field guid string
---@field roster string
---@field session string? the open session; none when the roster has none open
---@field player Prorata.SessionPlayer? their part in it; none until the leader's client writes it
---@field pool boolean on the roster's standby list

---@type string? the selected line's key
local selected

---Whether the line's part waits for a confirmation another session's EP that day rules out (once a day).
---@param guild Prorata.Guild
---@param line Prorata.StandbyLine
---@return boolean
local function rewardedToday(guild, line)
    return line.player ~= nil and select(2, Sessions.CanConfirm(guild, line.session, line.guid, Current.DayStart()))
        == "today"
end

---Whether the player may confirm the line's part: theirs (any character of their account), an officer, or the
---session's leader; once a day.
---@param guild Prorata.Guild
---@param line Prorata.StandbyLine
---@return boolean
local function canConfirm(guild, line)
    if not line.player or not Sessions.CanConfirm(guild, line.session, line.guid, Current.DayStart()) then
        return false
    end
    return Current.Can("epgp") or guild.sessions[line.session].leader == Current.Player()
        or Current.IsMine(guild, line.guid)
end

---The line's state, in short.
---@param guild Prorata.Guild
---@param line Prorata.StandbyLine
---@return string
local function stateOf(guild, line)
    local player = line.player
    if not line.session then return L["No raid open"] end
    if not player then return L["Not added yet"] end
    if player.undone then return L["Undone"] end
    if not player.standby then return L["In the group"] end
    if player.skip == "unconfirmed" then
        return rewardedToday(guild, line) and L["Rewarded today"] or L["Not confirmed"]
    end
    if player.skip == "today" then return L["Rewarded today"] end
    if player.skip then return L["Held back"] end
    return L["Confirmed"]
end

---A click on an unconfirmed part confirms it.
---@param row Prorata.StandbyRow
local function confirm(row)
    local line, guild = row.line, Current.Guild()
    if not canConfirm(guild, line) then return end
    if Sessions.Confirm(guild, line.session, line.guid, Current.Now(), Current.Player(), Current.DayStart()) then
        ns.Print(L["%s confirmed as standby on %s."]:format(ns.Characters.Name(guild, line.guid),
            guild.rosters[line.roster].name))
    end
    ns.Changed()
end

---@class Prorata.StandbyRow: Button, Prorata.NamedRow
---@field line Prorata.StandbyLine
---@field Roster FontString
---@field Raid FontString
---@field State FontString
---@field Amount Button|{ tooltip: string? }
---@field Selected Texture
---@field Me Texture

---@param row Prorata.StandbyRow
local function createRow(row)
    Lists.CreateNameRegions(row, ICON_LEFT, columnsWidth)
    row.Selected = Lists.CreateRowHighlight(row)
    row.Me = Lists.CreateRowMark(row)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    for _, key in ipairs({ "Roster", "Raid", "State" }) do
        local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Lists.Place(text, row, columnByKey[key:lower()])
        text:SetWordWrap(false)
        row[key] = text
    end

    -- The EP: gold under the mouse while a click confirms it.
    local column = columnByKey.ep
    local amount = CreateFrame("Button", nil, row)
    amount:SetPoint("TOPLEFT", row, "TOPRIGHT", column.right - column.width, 0)
    amount:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", column.right, 0)
    local text = amount:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("RIGHT")
    amount:SetFontString(text)
    amount:SetHighlightFontObject("GameFontNormal")
    amount:SetScript("OnClick", function(self) confirm(self:GetParent()) end)
    amount:SetScript("OnEnter", function(self)
        if not self:IsEnabled() or not self.tooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.tooltip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    amount:SetScript("OnLeave", GameTooltip_Hide)
    row.Amount = amount
    Lists.AddHoverHighlight(row, { amount })

    -- A click selects the line, for Remove.
    row:SetScript("OnClick", function(self)
        selected = selected ~= self.line.key and self.line.key or nil
        panel:Refresh()
    end)
    row:SetScript("OnEnter", function(self)
        local line, guild = self.line, Current.Guild()
        ---@cast line Prorata.StandbyLine
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.Name:GetText() or "", 1, 1, 1, 1)
        local function add(message) GameTooltip:AddLine(message, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true) end
        if line.pool then
            add(L["On the standby list of %s."]:format(guild.rosters[line.roster].name))
        else
            add(L["Added to this raid by its leader."])
        end
        if rewardedToday(guild, line) then
            add(L["Already got EP from another raid today."])
        elseif line.player and line.player.skip == "unconfirmed" and not line.player.undone then
            add(L["Gets the EP once they confirm they are there."])
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

---@param row Prorata.StandbyRow
---@param line Prorata.StandbyLine
local function initRow(row, line)
    if not row.Name then createRow(row) end
    row.line = line
    local guild = Current.Guild()
    local class = Lists.ClassOf(guild, line.guid)
    Lists.SetClassIcon(row.ClassIcon, class)
    row.Name:SetText(Lists.ClassColoredName(ns.Characters.Name(guild, line.guid), class))
    row.Selected:SetShown(line.key == selected)
    row.Me:SetShown(Current.IsMine(guild, line.guid))
    row.Roster:SetText(guild.rosters[line.roster].name)
    local session = line.session and guild.sessions[line.session]
    row.Raid:SetText(session and L["Led by %s"]:format(ns.Characters.Name(guild, session.leader)) or "")
    row.State:SetText(stateOf(guild, line))

    local player, amount = line.player, row.Amount
    local given = player ~= nil and not player.undone and not player.skip
    local value = (session and session.standbyEP) or 0
    if given and player then value = player.earned end
    local font = given and "GameFontHighlight" or "GameFontDisable"
    amount:SetNormalFontObject(font)
    amount:SetDisabledFontObject(font)
    amount:SetText(session and (value > 0 and "+" .. value or tostring(value)) or "")
    local clickable = canConfirm(guild, line)
    amount.tooltip = clickable and (Current.IsMine(guild, line.guid) and L["Click: confirm you are there."]
        or L["Click: confirm this standby player."]) or nil
    amount:SetEnabled(clickable)
end

local listInset, _, listBox = Lists.CreateList(panel, ICON_LEFT + Lists.CLASS_ICON_SIZE + 6, COLUMNS, ROW_HEIGHT,
    "Button", initRow)
listInset:SetPoint("TOPLEFT", 8, LIST_TOP)
listInset:SetPoint("BOTTOMRIGHT", -6, Lists.FOOTER_SPACE + 8)

panel.EmptyList = listInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
panel.EmptyList:SetPoint("CENTER")
panel.EmptyList:SetWidth(EMPTY_TEXT_WIDTH)
panel.EmptyList:SetText(L["No player on standby."])

---The lines: in each active roster, each open session's standby parts and the standby list's players without one
---yet; the standby list alone when no session is open.
---@param guild Prorata.Guild
---@return Prorata.StandbyLine[]
local function linesOf(guild)
    local lines, dayStart = {}, Current.DayStart()
    local function add(roster, session, guid, player)
        lines[#lines + 1] = {
            key = roster .. ":" .. (session or "") .. ":" .. guid, guid = guid, roster = roster, session = session,
            player = player, pool = Rosters.IsStandby(guild, roster, guid, dayStart),
        }
    end
    for _, roster in ipairs(Rosters.List(guild)) do
        local pool = Rosters.Standby(guild, roster, dayStart)
        local open = Sessions.Open(guild, roster)
        for _, session in ipairs(open) do
            local players = Sessions.Players(guild, session)
            for guid, player in pairs(players) do
                if player.standby or Rosters.IsStandby(guild, roster, guid, dayStart) then
                    add(roster, session, guid, player)
                end
            end
            for _, guid in ipairs(pool) do
                if not players[guid] then add(roster, session, guid, nil) end
            end
        end
        if open[1] == nil then
            for _, guid in ipairs(pool) do add(roster, nil, guid, nil) end
        end
    end
    local names = {}
    for _, line in ipairs(lines) do names[line] = ns.Characters.Name(guild, line.guid):lower() end
    table.sort(lines, function(a, b)
        if a.roster ~= b.roster then
            return guild.rosters[a.roster].name:lower() < guild.rosters[b.roster].name:lower()
        end
        if names[a] ~= names[b] then return names[a] < names[b] end
        return a.key < b.key
    end)
    return lines
end

-- Add dialog -------------------------------------------------------------------------------------

local DIALOG_WIDTH, DIALOG_HEIGHT = 440, 200
local NAME_Y, TO_Y, NOTE_Y = -44, -74, -104

local dialog = Dialogs.Create("ProrataStandbyDialog", L["Add standby"], DIALOG_WIDTH, DIALOG_HEIGHT)

---Where the player goes: a roster's standby list, or the session the player leads.
---@class Prorata.StandbyTarget
---@field roster string?
---@field session string?

---@type Prorata.StandbyTarget?
local target

---Where the player may add a standby: every active roster's list for an officer, the session they lead.
---@return Prorata.StandbyTarget[]
local function targets()
    local guild, list = Current.Guild(), {}
    local led = Sessions.OpenBy(guild, Current.Player())
    if led then list[#list + 1] = { session = led } end
    if Current.Can("epgp") then
        for _, roster in ipairs(Rosters.List(guild)) do list[#list + 1] = { roster = roster } end
    end
    return list
end

---@param candidate Prorata.StandbyTarget
---@return string
local function targetLabel(candidate)
    local guild = Current.Guild()
    if candidate.session then
        return L["Your raid on %s"]:format(guild.rosters[guild.sessions[candidate.session].roster].name)
    end
    return L["Standby list of %s"]:format(guild.rosters[candidate.roster].name)
end

Dialogs.AddLabel(dialog, L["Name"], NAME_Y)
dialog.NameInput = Dialogs.CreateInput(dialog, 180, 40)
Dialogs.PlaceInput(dialog.NameInput, dialog, NAME_Y)

Dialogs.AddLabel(dialog, L["Add to"], TO_Y)
dialog.Target = Dialogs.CreateDropdown(dialog, 260)
Dialogs.Place(dialog.Target, dialog, TO_Y)
dialog.Target:SetupMenu(function(_, root)
    -- SetupMenu builds the menu at once, before ADDON_LOADED; opening it builds it again.
    if not ns.data then return end
    for _, candidate in ipairs(targets()) do
        root:CreateRadio(targetLabel(candidate), function()
            return target ~= nil and target.roster == candidate.roster and target.session == candidate.session
        end, function()
            target = candidate
            dialog:Refresh()
        end)
    end
end)

dialog.Note = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
dialog.Note:SetPoint("TOPLEFT", dialog, "TOPLEFT", Dialogs.SIDE, NOTE_Y + 8)
dialog.Note:SetPoint("RIGHT", dialog, "TOPRIGHT", -Dialogs.SIDE, NOTE_Y)
dialog.Note:SetJustifyH("LEFT")
dialog.Note:SetJustifyV("TOP")
dialog.Note:SetWordWrap(true)

dialog.CancelButton = Dialogs.CreateButton(dialog, CANCEL)
dialog.CancelButton:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE, Dialogs.BOTTOM)
dialog.CancelButton:SetScript("OnClick", function() dialog:Hide() end)

dialog.AddButton = Dialogs.CreateButton(dialog, L["Add"])
dialog.AddButton:SetPoint("RIGHT", dialog.CancelButton, "LEFT", -8, 0)

dialog.Status = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
dialog.Status:SetPoint("LEFT", dialog, "BOTTOMLEFT", Dialogs.SIDE, Dialogs.BOTTOM + 11)
dialog.Status:SetPoint("RIGHT", dialog.AddButton, "LEFT", -8, 0)
dialog.Status:SetJustifyH("LEFT")

---@param text string
local function fail(text)
    dialog.Status:SetText(RED_FONT_COLOR:WrapTextInColorCode(text))
end

---Adds the player named, or the target without a name, where chosen; says in chat who was added.
local function addStandby()
    if not target then return end
    local guild, now, me = Current.Guild(), Current.Now(), Current.Player()
    local guid = Current.FindPlayer(guild, dialog.NameInput:GetText():match("^%s*(.-)%s*$"))
    if not guid then
        fail(L["No player found: give a name, or target the player."])
        return
    end
    local name = ns.Characters.Name(guild, guid)
    if target.session then
        local roster = guild.rosters[guild.sessions[target.session].roster].name
        local ok, err = Sessions.AddStandby(guild, target.session, guid, now, me, Current.DayStart())
        if not ok then
            fail(err == "player" and L["%s is already in this raid."]:format(name)
                or err == "standby" and L["This raid started before standby existed."]
                or L["The raid is over."])
            return
        end
        ns.Print(L["%s is on standby in your raid on %s."]:format(name, roster))
    else
        local roster = guild.rosters[target.roster].name
        local ok, err = Rosters.SetStandby(guild, target.roster, guid, true, now, me, Current.DayStart())
        if not ok then
            fail(err == "unchanged" and L["%s is already on standby in %s."]:format(name, roster)
                or L["The roster is archived."])
            return
        end
        ns.Print(L["%s is on standby in %s."]:format(name, roster))
    end
    dialog.NameInput:SetText("")
    dialog.Status:SetText("")
    ns.Changed()
end
dialog.AddButton:SetScript("OnClick", addStandby)

---The game's name completion: the group's first, then the guild's, then the characters seen before.
---@param text string
---@param max number
---@return Prorata.Completion[]
local function completions(text, max)
    local guild, lower, results, seen = Current.Guild(), text:lower(), {}, {}
    local function add(guid, name, priority)
        if #results < max and not seen[guid] and Dialogs.NameMatches(name, lower) then
            results[#results + 1] = { name = name, priority = priority }
        end
        seen[guid] = true
    end
    for _, member in ipairs(Current.GroupMembers()) do add(member.guid, member.name, Enum.AutoCompletePriority.InGroup) end
    for _, member in ipairs(Current.GuildMembers()) do add(member.guid, member.name, Enum.AutoCompletePriority.Guild) end
    for guid, character in pairs(guild.characters) do add(guid, character.name, Enum.AutoCompletePriority.Other) end
    return results
end

Dialogs.SetNameCompletion(dialog.NameInput, completions, function(name)
    dialog.NameInput:SetText(name)
    dialog.NameInput:ClearFocus()
end, function()
    dialog.NameInput:ClearFocus()
    addStandby()
end)

function dialog:Refresh()
    if not ns.data then return end
    -- The choice made stays while it is still offered.
    local offered, still = targets(), false
    for _, candidate in ipairs(offered) do
        if target and candidate.roster == target.roster and candidate.session == target.session then still = true end
    end
    if not still then target = offered[1] end
    if not target then
        self:Hide()
        return
    end
    self.Target:GenerateMenu()
    local guild = Current.Guild()
    if target.session then
        self.Note:SetText(L["They get EP from this raid only."])
    else
        self.Note:SetText(L["They get EP from every raid of %s today, until the daily reset or an officer takes them off the list."]
            :format(guild.rosters[target.roster].name))
    end
    self.AddButton:SetEnabled(true)
end

dialog:SetScript("OnShow", function(self)
    self.Status:SetText("")
    self.NameInput:SetText("")
    self:Refresh()
end)

-- Footer -----------------------------------------------------------------------------------------

local footer = Lists.CreateFooter(panel)

panel.RemoveButton = Lists.CreateButton(footer.Content, L["Remove"])
panel.RemoveButton:SetPoint("RIGHT", -6, 0)
panel.RemoveButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    for _, line in ipairs(linesOf(guild)) do
        if line.key == selected and line.pool then
            if Rosters.SetStandby(guild, line.roster, line.guid, false, Current.Now(), Current.Player(),
                Current.DayStart()) then
                ns.Print(L["%s is no longer on standby in %s."]:format(ns.Characters.Name(guild, line.guid),
                    guild.rosters[line.roster].name))
            end
            selected = nil
            break
        end
    end
    ns.Changed()
end)
panel.RemoveButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["Takes the selected player off their roster's standby list: no EP from its next raids. What they got stays."], 1, 1, 1, 1, true)
    GameTooltip:Show()
end)
panel.RemoveButton:SetScript("OnLeave", GameTooltip_Hide)

-- Clears a roster's list, chosen in a menu of those with players, after a confirmation.
panel.ClearButton = Lists.CreateButton(footer.Content, L["Clear list"])
panel.ClearButton:SetPoint("RIGHT", panel.RemoveButton, "LEFT", -4, 0)
panel.ClearButton:SetScript("OnClick", function(self)
    local guild, dayStart = Current.Guild(), Current.DayStart()
    MenuUtil.CreateContextMenu(self, function(_, root)
        for _, roster in ipairs(Rosters.List(guild)) do
            local count = #Rosters.Standby(guild, roster, dayStart)
            if count > 0 then
                local name = guild.rosters[roster].name
                root:CreateButton(L["%s (%d players)"]:format(name, count), function()
                    local text = L["Take everyone off the standby list of %s? %d players; what they got stays."]
                        :format(name, count)
                    StaticPopup_ShowGenericConfirmation((text:gsub("%%", "%%%%")), function()
                        if Rosters.ClearStandby(Current.Guild(), roster, Current.Now(), Current.Player(),
                            Current.DayStart()) then
                            ns.Print(L["Standby list of %s cleared: %d players taken off."]:format(name, count))
                        end
                        ns.Changed()
                    end)
                end)
            end
        end
    end)
end)

panel.AddButton = Lists.CreateButton(footer.Content, L["Add standby"])
panel.AddButton:SetPoint("RIGHT", panel.ClearButton, "LEFT", -4, 0)
panel.AddButton:SetScript("OnClick", function()
    if dialog:IsShown() then dialog:Refresh() else dialog:Show() end
end)

panel.ConfirmButton = Lists.CreateButton(footer.Content, L["Confirm my presence"])
panel.ConfirmButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    for _, part in ipairs(Current.ConfirmStandby()) do
        ns.Print(L["%s confirmed as standby on %s."]:format(ns.Characters.Name(guild, part.guid),
            guild.rosters[guild.sessions[part.session].roster].name))
    end
    ns.Changed()
end)

panel.Summary = footer.Content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
panel.Summary:SetPoint("LEFT", 10, 0)
panel.Summary:SetPoint("RIGHT", panel.ConfirmButton, "LEFT", -8, 0)
panel.Summary:SetJustifyH("LEFT")
panel.Summary:SetWordWrap(false)

-- Refresh ----------------------------------------------------------------------------------------

function panel:Refresh()
    if not ns.data then return end
    if not self:IsShown() then return end
    local guild = Current.Guild()
    local lines = linesOf(guild)
    local selectedLine
    for _, line in ipairs(lines) do
        if line.key == selected then selectedLine = line end
    end
    if not selectedLine then selected = nil end
    listBox:SetDataProvider(CreateDataProvider(lines), ScrollBoxConstants.RetainScrollPosition)
    self.EmptyList:SetShown(lines[1] == nil)

    local canAdd = targets()[1] ~= nil
    local officer = Current.Can("epgp")
    local listed = false
    for _, line in ipairs(lines) do
        if line.pool then listed = true end
    end
    self.RemoveButton:SetShown(officer)
    self.RemoveButton:SetEnabled(selectedLine ~= nil and selectedLine.pool)
    self.ClearButton:SetShown(officer)
    self.ClearButton:SetEnabled(listed)
    self.AddButton:SetShown(canAdd)
    self.AddButton:ClearAllPoints()
    if officer then
        self.AddButton:SetPoint("RIGHT", self.ClearButton, "LEFT", -4, 0)
    else
        self.AddButton:SetPoint("RIGHT", -6, 0)
    end
    local anchor = canAdd and self.AddButton or officer and self.ClearButton or nil
    self.ConfirmButton:ClearAllPoints()
    if anchor then
        self.ConfirmButton:SetPoint("RIGHT", anchor, "LEFT", -4, 0)
    else
        self.ConfirmButton:SetPoint("RIGHT", -6, 0)
    end

    local mine = Current.MyStandby(guild)
    self.ConfirmButton:SetShown(mine[1] ~= nil)
    if mine[1] then
        local rosters, seen = {}, {}
        for _, part in ipairs(mine) do
            local name = guild.rosters[guild.sessions[part.session].roster].name
            if not seen[name] then
                seen[name] = true
                rosters[#rosters + 1] = name
            end
        end
        self.Summary:SetText(L["You are on standby in %s: confirm you are there."]:format(table.concat(rosters, ", ")))
    else
        local players = {}
        for _, line in ipairs(lines) do players[line.guid] = true end
        local count = 0
        for _ in pairs(players) do count = count + 1 end
        self.Summary:SetText(L["%d players on standby"]:format(count))
    end
    if dialog:IsShown() then dialog:Refresh() end
end

---Shows the tab in a guild.
local function updateShown()
    if not ns.data then return end
    Main.SetTabShown(panel, Current.GuildKey() ~= "none")
end

panel:SetScript("OnShow", panel.Refresh)
ns.OnChange(function()
    updateShown()
    if panel:IsVisible() then panel:Refresh() end
end)
Main.SetTabShown(panel, false)
window:HookScript("OnShow", updateShown)
