local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Main = ns.Main
local Lists = ns.Lists
local Current = ns.Current
local window = Main.Window

local LIST_TOP = -62
local ROW_HEIGHT = 20
local SCROLL_BAR_WIDTH = 16
local RANK_WIDTH = 24
local CLASS_ICON_SIZE = 16
local CLASS_ICON_LEFT = RANK_WIDTH + 8
local NAME_LEFT = CLASS_ICON_LEFT + CLASS_ICON_SIZE + 6
local EMPTY_TEXT_WIDTH = 400
-- EllesmereUI's box is the checkbox's whole frame, its label right against it.
local SKINNED_CHECKBOX_LABEL_GAP = 6
local SKINNED_SMALL_CHECKBOX_SIZE = 16

-- From right to left.
local COLUMNS = {
    { key = "priority", width = 70, label = L["Priority"], justify = "RIGHT", sortable = true },
    { key = "gp", width = 70, label = L["GP"], justify = "RIGHT", sortable = true },
    { key = "ep", width = 70, label = L["EP"], justify = "RIGHT", sortable = true },
}
local columnsWidth = Lists.LayOut(COLUMNS)
local columnByKey = {}
for _, column in ipairs(COLUMNS) do columnByKey[column.key] = column end

---A row of the standings.
---@class Prorata.StandingsEntry
---@field rank integer by priority, whatever the list is sorted by
---@field standing Prorata.Standing
---@field class string?
---@field me boolean the player's own character

---A row of the list; createRow adds its regions the first time the row is used.
---@class Prorata.StandingsRow: Button
---@field Me Texture the bar on the player's own row
---@field Rank FontString
---@field ClassIcon Texture
---@field Name FontString
---@field Marks FontString
---@field EP FontString
---@field GP FontString
---@field Priority FontString
---@field GetElementData fun(self): Prorata.StandingsEntry

---@param n number
---@return string
local function whole(n)
    return ("%d"):format(math.floor(n + 0.5))
end

---@param n number
---@return string
local function twoDecimals(n)
    return ("%.2f"):format(n)
end

---The small grey words after a name: why a player who isn't a member is listed, and below the minimum EP.
---@param standing Prorata.Standing
---@return string
local function marks(standing)
    local list = {}
    if not standing.member then list[#list + 1] = standing.attending and L["guest"] or L["not a member"] end
    if standing.belowMinEP then list[#list + 1] = L["below the minimum EP"] end
    return table.concat(list, ", ")
end

local panel = CreateFrame("Frame", nil, window)
panel:SetAllPoints()
ns.StandingsTab = panel
Main.AddTab(L["Standings"], panel)

---@type boolean whether the players in the ledger who aren't members are listed; not saved
local everyone = false
---@type string the column sorted by
local sortKey = "priority"
---@type boolean
local ascending = false

-- Top bar ----------------------------------------------------------------------------------------

-- The roster the commands use too.
panel.RosterDropdown = Lists.CreateRosterDropdown(panel, Current.Roster, function(id)
    Current.SetRoster(id)
    ns.Changed()
end)

-- Right of the roster: its players who aren't members, too.
local EVERYONE_GAP = 16
panel.EveryoneCheckbox = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
panel.EveryoneCheckbox:SetSize(24, 24)
-- The unskinned box has a margin inside its frame.
panel.EveryoneCheckbox:SetPoint("LEFT", panel.RosterDropdown, "RIGHT", EVERYONE_GAP - 4, 0)
panel.EveryoneCheckbox.Text:SetText(L["Show players who aren't members"])
panel.EveryoneCheckbox.Text:SetFontObject("GameFontHighlightSmall")
Lists.ClickableLabel(panel.EveryoneCheckbox)
panel.EveryoneCheckbox:SetScript("OnClick", function(self)
    everyone = self:GetChecked()
    panel:Refresh()
end)

-- List -------------------------------------------------------------------------------------------

local listInset = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
listInset:SetPoint("TOPLEFT", 8, LIST_TOP)
listInset:SetPoint("BOTTOMRIGHT", -6, Lists.FOOTER_SPACE + 8)
panel.ListInset = listInset

panel.ListHeader = Lists.CreateHeader(listInset,
    { key = "name", label = L["Name"], left = NAME_LEFT, sortable = true }, COLUMNS, columnsWidth)
panel.ListHeader:SetPoint("TOPLEFT", 4, -4)
panel.ListHeader:SetPoint("TOPRIGHT", -4 - SCROLL_BAR_WIDTH, -4)

-- The rank is by priority: it stays the same whatever the list is sorted by.
local rankLabel = panel.ListHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
rankLabel:SetPoint("LEFT", 0, 0)
rankLabel:SetWidth(RANK_WIDTH)
rankLabel:SetJustifyH("RIGHT")
rankLabel:SetText("#")

local listBox = CreateFrame("Frame", nil, listInset, "WowScrollBoxList")
listBox:SetPoint("TOPLEFT", panel.ListHeader, "BOTTOMLEFT", 0, -2)
listBox:SetPoint("BOTTOMRIGHT", -4 - SCROLL_BAR_WIDTH, 4)

local listBar = CreateFrame("EventFrame", nil, listInset, "MinimalScrollBar")
listBar:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 6, 0)
listBar:SetPoint("BOTTOMLEFT", listBox, "BOTTOMRIGHT", 6, 0)

-- In the list while it is empty.
panel.EmptyList = listInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
panel.EmptyList:SetPoint("CENTER")
panel.EmptyList:SetWidth(EMPTY_TEXT_WIDTH)

---@param row Prorata.StandingsRow
local function showTooltip(row)
    local entry = row:GetElementData()
    local s = entry.standing
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(Lists.ClassColoredName(s.name, entry.class), 1, 1, 1, 1)
    local details = marks(s)
    if details ~= "" then GameTooltip:AddLine(details, GRAY_FONT_COLOR:GetRGB()) end
    GameTooltip:AddDoubleLine(L["EP"], twoDecimals(s.ep), nil, nil, nil, 1, 1, 1)
    GameTooltip:AddDoubleLine(L["GP"], twoDecimals(s.gp), nil, nil, nil, 1, 1, 1)
    GameTooltip:AddDoubleLine(L["Priority"], ("%.2f"):format(s.priority), nil, nil, nil, 1, 1, 1)
    -- The keys registered for the player, and who endorsed them.
    local guild = Current.Guild()
    local keys = guild.keys and guild.keys[s.guid]
    if keys and next(keys) then
        for key, record in pairs(keys) do
            local state, endorsers = ns.Commands.KeyState(guild, record)
            GameTooltip:AddLine(L["Key %s: %s"]:format(key:sub(1, 8), state), NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g,
                NORMAL_FONT_COLOR.b, true)
            if endorsers then GameTooltip:AddLine(L["Endorsed by %s."]:format(endorsers), 1, 1, 1, true) end
        end
    else
        GameTooltip:AddLine(L["No key registered yet."], GRAY_FONT_COLOR.r, GRAY_FONT_COLOR.g, GRAY_FONT_COLOR.b, true)
    end
    GameTooltip:AddLine(L["Click: open the player's card."], GREEN_FONT_COLOR:GetRGB())
    GameTooltip:Show()
end

---@param row Prorata.StandingsRow
local function createRow(row)
    Lists.AddHoverHighlight(row)
    row.Me = Lists.CreateRowMark(row)

    row.Rank = row:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    row.Rank:SetPoint("LEFT", 0, 0)
    row.Rank:SetWidth(RANK_WIDTH)
    row.Rank:SetJustifyH("RIGHT")

    row.ClassIcon = row:CreateTexture(nil, "ARTWORK")
    row.ClassIcon:SetSize(CLASS_ICON_SIZE, CLASS_ICON_SIZE)
    row.ClassIcon:SetPoint("LEFT", CLASS_ICON_LEFT, 0)

    row.Name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.Name:SetPoint("LEFT", NAME_LEFT, 0)
    row.Name:SetWordWrap(false)

    row.Marks = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.Marks:SetPoint("LEFT", row.Name, "RIGHT", 6, 0)
    row.Marks:SetPoint("RIGHT", row, "RIGHT", -columnsWidth - 4, 0)
    row.Marks:SetJustifyH("LEFT")
    row.Marks:SetWordWrap(false)

    row.EP = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    Lists.Place(row.EP, row, columnByKey.ep)
    row.GP = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    Lists.Place(row.GP, row, columnByKey.gp)
    row.Priority = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    Lists.Place(row.Priority, row, columnByKey.priority)

    row:SetScript("OnEnter", showTooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self) ns.PlayerCard.Open(self:GetElementData().standing.guid) end)
end

---@type Prorata.PriceSettings the roster's ruleset's, for its GP's decimals
local gpSettings

---@param row Prorata.StandingsRow
---@param entry Prorata.StandingsEntry
local function initRow(row, entry)
    if not row.Name then createRow(row) end
    local s = entry.standing
    row.Me:SetShown(entry.me)
    row.Rank:SetText(tostring(entry.rank))
    Lists.SetClassIcon(row.ClassIcon, entry.class)
    row.Name:SetText(Lists.ClassColoredName(s.name, entry.class))
    -- The name keeps its width; the marks after it take what is left before the columns.
    local nameSpace = listBox:GetWidth() - NAME_LEFT - columnsWidth - 4
    row.Name:SetWidth(math.min(row.Name:GetUnboundedStringWidth(), nameSpace))
    row.Marks:SetText(marks(s))
    row.EP:SetText(whole(s.ep))
    row.GP:SetText(ns.Prices.Format(gpSettings, s.gp))
    row.Priority:SetText(twoDecimals(s.priority))
end

local listView = CreateScrollBoxListLinearView()
listView:SetElementExtent(ROW_HEIGHT)
listView:SetElementInitializer("Button", initRow)
ScrollUtil.InitScrollBoxListWithScrollBar(listBox, listBar, listView)

-- Footer -----------------------------------------------------------------------------------------

local footer = Lists.CreateFooter(panel)

-- Everyone's: the standings as text to copy.
panel.ExportButton = Lists.CreateButton(footer.Content, L["Export"])
panel.ExportButton:SetPoint("RIGHT", -6, 0)
panel.ExportButton:SetScript("OnClick", function()
    ns.ExportDialog.Open("standings", Current.Roster())
end)

-- The officers' changes to the chosen roster, not on an archived one.
panel.DecayButton = Lists.CreateButton(footer.Content, L["Decay"])
panel.DecayButton:SetPoint("RIGHT", panel.ExportButton, "LEFT", -4, 0)
panel.DecayButton:SetScript("OnClick", function()
    ns.DecayDialog.Open(Current.Roster())
end)

panel.CorrectionButton = Lists.CreateButton(footer.Content, L["EP/GP correction"])
panel.CorrectionButton:SetPoint("RIGHT", panel.DecayButton, "LEFT", -4, 0)
panel.CorrectionButton:SetScript("OnClick", function()
    ns.CorrectionDialog.Open(Current.Roster())
end)

panel.AwardButton = Lists.CreateButton(footer.Content, L["Award"])
panel.AwardButton:SetPoint("RIGHT", panel.CorrectionButton, "LEFT", -4, 0)
panel.AwardButton:SetScript("OnClick", function()
    ns.AwardDialog.Open(nil, nil, Current.Roster())
end)

panel.Counts = footer.Content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
panel.Counts:SetPoint("LEFT", 10, 0)
panel.Counts:SetJustifyH("LEFT")

-- No roster --------------------------------------------------------------------------------------

-- In place of the list and the footer while the guild has no roster, or none is chosen.
panel.NoRoster = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
panel.NoRoster:SetPoint("TOPLEFT", listInset)
panel.NoRoster:SetPoint("BOTTOMRIGHT", footer)
panel.NoRoster:Hide()

panel.NoRoster.Text = panel.NoRoster:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
panel.NoRoster.Text:SetPoint("CENTER")
panel.NoRoster.Text:SetWidth(EMPTY_TEXT_WIDTH)

panel.NoRoster.Heading = panel.NoRoster:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
panel.NoRoster.Heading:SetPoint("BOTTOM", panel.NoRoster.Text, "TOP", 0, 12)

panel.NoRoster.NewButton = Lists.CreateButton(panel.NoRoster, L["New roster"])
panel.NoRoster.NewButton:SetPoint("TOP", panel.NoRoster.Text, "BOTTOM", 0, -16)
panel.NoRoster.NewButton:SetScript("OnClick", function() Main.NewRoster() end)

-- Rosters exported elsewhere, brought in with their players' EP and GP.
panel.NoRoster.ImportButton = Lists.CreateButton(panel.NoRoster, L["Import"])
panel.NoRoster.ImportButton:SetPoint("LEFT", panel.NoRoster.NewButton, "RIGHT", 4, 0)
panel.NoRoster.ImportButton:SetScript("OnClick", function() ns.ImportDialog.Open() end)

-- Sorting ----------------------------------------------------------------------------------------

-- Names from A to Z first, numbers from the highest.
panel.ListHeader:SetOnSort(function(key)
    if key == sortKey then
        ascending = not ascending
    else
        sortKey, ascending = key, key == "name"
    end
    panel:Refresh()
end)

---Sorts the entries by the chosen column, then by rank.
---@param entries Prorata.StandingsEntry[]
local function sort(entries)
    table.sort(entries, function(a, b)
        local x, y = a.standing[sortKey], b.standing[sortKey]
        if sortKey == "name" then x, y = x:lower(), y:lower() end
        if x ~= y then
            if ascending then return x < y end
            return x > y
        end
        return a.rank < b.rank
    end)
end

-- Refresh ----------------------------------------------------------------------------------------

---Shows the chosen roster's standings.
function panel:Refresh()
    if not ns.data then return end
    local guild, roster = Current.Guild(), Current.Roster()
    self.RosterDropdown:GenerateMenu()

    local hasRosters = ns.Rosters.List(guild)[1] ~= nil
    self.NoRoster:SetShown(roster == nil)
    for _, region in ipairs({ listInset, footer, footer.Divider, self.EveryoneCheckbox }) do
        region:SetShown(roster ~= nil)
    end
    if not roster then
        local canCreate = Lists.SetAllowed(self.NoRoster.NewButton, "rosters", nil, not hasRosters)
        local canImport = Lists.SetAllowed(self.NoRoster.ImportButton, "epgp", nil, canCreate)
        -- The two buttons centered together under the text, or the one alone.
        self.NoRoster.NewButton:SetPoint("TOP", self.NoRoster.Text, "BOTTOM",
            canImport and -(self.NoRoster.ImportButton:GetWidth() + 4) / 2 or 0, -16)
        if hasRosters then
            self.NoRoster.Heading:SetText(L["No roster chosen"])
            self.NoRoster.Text:SetText(L["Choose a roster above to see its standings."])
        else
            self.NoRoster.Heading:SetText(L["No roster yet"])
            self.NoRoster.Text:SetText(canImport and L["Create one, or import a standings export, with the buttons below."]
                or canCreate and L["Create one with the button below."]
                or L["An officer creates the rosters in the Rosters tab."])
        end
        return
    end

    local me = Current.Player()
    local entries, members, guests = {}, 0, 0
    for rank, standing in ipairs(ns.Standings.List(guild, roster, everyone)) do
        local character = guild.characters[standing.guid]
        entries[rank] = { rank = rank, standing = standing, class = character and character.class, me = standing.guid == me }
        if standing.member then
            members = members + 1
        elseif standing.attending then
            guests = guests + 1
        end
    end
    sort(entries)
    gpSettings = ns.Prices.Settings((ns.Rulesets.OfRoster(guild, roster)))
    self.ListHeader:SetSort(sortKey, ascending)
    listBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)

    self.EmptyList:SetShown(entries[1] == nil)
    self.EmptyList:SetText(L["No one in this roster yet."])
    self.EveryoneCheckbox:SetChecked(everyone)
    local counts = L["%d members"]:format(members)
    if guests > 0 then counts = L["%s, %d guests"]:format(counts, guests) end
    self.Counts:SetText(counts)

    local editable = not guild.rosters[roster].archived
    for _, button in ipairs({ self.AwardButton, self.CorrectionButton, self.DecayButton }) do
        Lists.SetAllowed(button, "epgp", nil, editable)
    end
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
    -- Small, as the unskinned one shows its box, at the same place.
    local checkbox = panel.EveryoneCheckbox
    S.Checkbox(checkbox)
    checkbox:SetSize(SKINNED_SMALL_CHECKBOX_SIZE, SKINNED_SMALL_CHECKBOX_SIZE)
    checkbox:ClearAllPoints()
    checkbox:SetPoint("LEFT", panel.RosterDropdown, "RIGHT", EVERYONE_GAP, 0)
    checkbox.Text:SetPoint("LEFT", checkbox, "RIGHT", SKINNED_CHECKBOX_LABEL_GAP, 0)
    Lists.ClickableLabel(checkbox)
end)
