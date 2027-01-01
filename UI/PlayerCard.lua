local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Lists = ns.Lists
local Current = ns.Current

-- The player card: one player's standing in every active roster, their keys, and the items they got.
---@class Prorata.PlayerCard
local PlayerCard = {}
ns.PlayerCard = PlayerCard

local WIDTH, HEIGHT = 690, 560
local ROW_HEIGHT = 20
local LEFT = 14
-- The standings' list: its header and five rows before it scrolls.
local ROSTERS_HEIGHT = 4 + 18 + 2 + 5 * ROW_HEIGHT + 4
local DATE_WIDTH = 70
local DIMMED = 0.45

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
-- The items that went to no player's use: hidden from their loot unless asked for.
local SET_ASIDE = { disenchant = true, bank = true }

---@type string? the player shown
local shownPlayer
---@type string? the roster chosen in the card, which the footer's buttons work on; not the main window's
local selectedRoster
-- Whether their disenchanted and banked items are listed too.
local showSetAside = false

-- Window -----------------------------------------------------------------------------------------

-- Named: the game closes the frames listed in UISpecialFrames, by name, on Escape.
local card = CreateFrame("Frame", "ProrataPlayerCard", UIParent, "ButtonFrameTemplate")
card:SetSize(WIDTH, HEIGHT)
card:SetPoint("CENTER", 120, 0)
card:SetMovable(true)
card:SetClampedToScreen(true)
card:SetFrameStrata("MEDIUM")
card:SetToplevel(true)
card:HookScript("OnShow", card.Raise)
table.insert(UISpecialFrames, "ProrataPlayerCard")
card:Hide()
card.TitleContainer:EnableMouse(true)
card.TitleContainer:RegisterForDrag("LeftButton")
card.TitleContainer:SetScript("OnDragStart", function() card:StartMoving() end)
card.TitleContainer:SetScript("OnDragStop", function() card:StopMovingOrSizing() end)
card.Inset:Hide()

-- Who they are: class and guild rank; then their keys.
card.Info = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
card.Info:SetPoint("TOPLEFT", Lists.TOP_BAR_LEFT + 6, -34)
card.Info:SetPoint("RIGHT", -LEFT, 0)
card.Info:SetJustifyH("LEFT")

card.Keys = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
card.Keys:SetPoint("TOPLEFT", card.Info, "BOTTOMLEFT", 0, -4)
card.Keys:SetPoint("RIGHT", -LEFT, 0)
card.Keys:SetJustifyH("LEFT")
card.Keys:SetSpacing(2)

-- Standings --------------------------------------------------------------------------------------

local rostersLabel = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
rostersLabel:SetText(L["Standing in each roster"])

-- From right to left.
local ROSTER_COLUMNS = {
    -- Wide enough for "below the minimum EP (1000)".
    { key = "rank", width = 180, label = L["Rank"], gap = 12 },
    { key = "priority", width = 64, label = L["Priority"], justify = "RIGHT" },
    { key = "gp", width = 64, label = L["GP"], justify = "RIGHT" },
    { key = "ep", width = 64, label = L["EP"], justify = "RIGHT" },
    { key = "membership", width = 100, label = L["Membership"], gap = 12 },
}
local rosterColumnsWidth = Lists.LayOut(ROSTER_COLUMNS)
local rosterColumnByKey = {}
for _, column in ipairs(ROSTER_COLUMNS) do rosterColumnByKey[column.key] = column end

---@class Prorata.CardRosterRow: Button
---@field Selected Texture
---@field Name FontString
---@field membership FontString
---@field ep FontString
---@field gp FontString
---@field priority FontString
---@field rank FontString
---@field GetElementData fun(self): Prorata.PlayerStanding

---What a click on a roster does.
---@param row Prorata.CardRosterRow
local function showRosterTooltip(row)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(row.Name:GetText() or "", 1, 1, 1, 1)
    GameTooltip:AddLine(L["Click: the buttons below work on this roster."], GREEN_FONT_COLOR:GetRGB())
    GameTooltip:Show()
end

---@param row Prorata.CardRosterRow
---@param line Prorata.PlayerStanding
local function initRosterRow(row, line)
    if not row.Name then
        row.Selected = Lists.CreateRowHighlight(row)
        Lists.AddHoverHighlight(row)
        row:SetScript("OnClick", function(self)
            selectedRoster = self:GetElementData().roster
            card:Refresh()
        end)
        row:SetScript("OnEnter", showRosterTooltip)
        row:SetScript("OnLeave", GameTooltip_Hide)
        row.Name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.Name:SetPoint("LEFT", 4, 0)
        row.Name:SetPoint("RIGHT", row, "RIGHT", -rosterColumnsWidth - 4, 0)
        row.Name:SetJustifyH("LEFT")
        row.Name:SetWordWrap(false)
        for _, key in ipairs({ "membership", "ep", "gp", "priority", "rank" }) do
            row[key] = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            Lists.Place(row[key], row, rosterColumnByKey[key])
            row[key]:SetWordWrap(false)
        end
    end
    local guild = Current.Guild()
    row.Selected:SetShown(line.roster == selectedRoster)
    row.Name:SetText(guild.rosters[line.roster].name)
    row.membership:SetText(line.member and L["Member"] or line.attending and L["Guest"] or L["Not a member"])
    if line.entries then
        local settings = ns.Prices.Settings((ns.Rulesets.OfRoster(guild, line.roster)))
        row.ep:SetText(("%d"):format(math.floor(line.ep + 0.5)))
        row.gp:SetText(ns.Prices.Format(settings, line.gp))
        row.priority:SetText(("%.2f"):format(line.priority))
    else
        row.ep:SetText("–")
        row.gp:SetText("–")
        row.priority:SetText("–")
    end
    local rank = ""
    if line.belowMinEP and (line.member or line.attending) then
        rank = RED_FONT_COLOR:WrapTextInColorCode(L["Below the minimum EP (%d)"]:format(line.minEP))
    elseif line.rank then
        rank = L["%d of %d"]:format(line.rank, line.count)
    elseif not line.entries then
        rank = L["No entries"]
    end
    row.rank:SetText(rank)
    -- A roster where they have nothing.
    local alpha = (line.entries or line.member) and 1 or DIMMED
    for _, region in ipairs({ row.Name, row.membership, row.ep, row.gp, row.priority, row.rank }) do
        region:SetAlpha(alpha)
    end
end

local rostersInset, _, rostersBox = Lists.CreateList(card, 4, ROSTER_COLUMNS, ROW_HEIGHT, "Button", initRosterRow,
    L["Roster"])
-- Below the portrait, at the window's left.
rostersLabel:SetPoint("TOPLEFT", card.Keys, "BOTTOMLEFT", LEFT - (Lists.TOP_BAR_LEFT + 6), -12)
rostersInset:SetPoint("TOPLEFT", rostersLabel, "BOTTOMLEFT", -6, -6)
rostersInset:SetPoint("RIGHT", -6, 0)
rostersInset:SetHeight(ROSTERS_HEIGHT)

-- Loot -------------------------------------------------------------------------------------------

local lootLabel = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
lootLabel:SetText(L["Loot history (all rosters)"])
lootLabel:SetPoint("TOPLEFT", rostersInset, "BOTTOMLEFT", 6, -12)

-- From right to left.
local LOOT_COLUMNS = {
    { key = "gp", width = 64, label = L["GP"], justify = "RIGHT" },
    { key = "response", width = 130, label = L["Response"], gap = 12 },
    { key = "roster", width = 110, label = L["Roster"], gap = 12 },
}
local lootColumnsWidth = Lists.LayOut(LOOT_COLUMNS)
local lootColumnByKey = {}
for _, column in ipairs(LOOT_COLUMNS) do lootColumnByKey[column.key] = column end
local ITEM_LEFT = 4 + DATE_WIDTH + 6

---@class Prorata.CardLootRow: Frame
---@field Date FontString
---@field Name FontString the item
---@field roster FontString
---@field response FontString
---@field gp FontString
---@field line Prorata.LootLine

---The item's tooltip, and when it was undone.
---@param row Prorata.CardLootRow
local function showLootTooltip(row)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(row.line.entry.item)
    if row.line.undone then GameTooltip:AddLine(L["This award was undone."], GRAY_FONT_COLOR:GetRGB()) end
    GameTooltip:Show()
end

---@param row Prorata.CardLootRow
---@param line Prorata.LootLine
local function initLootRow(row, line)
    if not row.Date then
        row.Date = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.Date:SetPoint("LEFT", 4, 0)
        row.Date:SetWidth(DATE_WIDTH)
        row.Date:SetJustifyH("LEFT")
        row.Name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.Name:SetPoint("LEFT", ITEM_LEFT, 0)
        row.Name:SetPoint("RIGHT", row, "RIGHT", -lootColumnsWidth - 4, 0)
        row.Name:SetJustifyH("LEFT")
        row.Name:SetWordWrap(false)
        for _, key in ipairs({ "roster", "response", "gp" }) do
            row[key] = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            Lists.Place(row[key], row, lootColumnByKey[key])
            row[key]:SetWordWrap(false)
        end
        row:EnableMouse(true)
        row:SetScript("OnEnter", showLootTooltip)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
    row.line = line
    local guild, entry = Current.Guild(), line.entry
    row.Date:SetText(ns.Store.FormatDate(entry.time, "short"))
    row.Name:SetText(entry.item)
    row.roster:SetText(guild.rosters[line.roster].name)
    local response = OUTCOMES[entry.outcome] or entry.outcome or ""
    if entry.use then response = ("%s, %s"):format(response, USES[entry.use] or entry.use) end
    if line.undone then response = L["%s, award undone"]:format(response) end
    row.response:SetText(response)
    row.gp:SetText(entry.kind == "gp" and ns.Prices.Show(entry.amount) or "")
    for _, region in ipairs({ row.Date, row.Name, row.roster, row.response, row.gp }) do
        region:SetAlpha(line.undone and DIMMED or 1)
    end
end

local lootInset, lootHeader, lootBox = Lists.CreateList(card, ITEM_LEFT, LOOT_COLUMNS, ROW_HEIGHT, "Frame", initLootRow,
    L["Item"])
lootInset:SetPoint("TOPLEFT", lootLabel, "BOTTOMLEFT", -6, -6)
lootInset:SetPoint("BOTTOMRIGHT", -6, Lists.FOOTER_SPACE + 8)

local dateLabel = lootHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
dateLabel:SetPoint("LEFT", 4, 0)
dateLabel:SetText(L["Date"])

card.NoLoot = lootInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
card.NoLoot:SetPoint("CENTER", 0, -10)
card.NoLoot:SetText(L["No item yet."])

-- At the title's line, its label ending where the list's last column does; only when there are some.
card.ShowSetAside = ns.Dialogs.CreateCheckbox(card, "", lootLabel, "RIGHT", 0, 0)
card.ShowSetAside.Text:SetFontObject("GameFontHighlightSmall")
card.ShowSetAside:SetScript("OnClick", function(self)
    showSetAside = self:GetChecked()
    card:Refresh()
end)

---Writes the checkbox's label with how many items it hides, and places it from its label's right end.
---@param count number
local function placeShowSetAside(count)
    local checkbox = card.ShowSetAside
    checkbox.Text:SetText(L["Show disenchanted and banked items (%d)"]:format(count))
    -- The label hangs on the box, at the gap the template or the skin gave it.
    local _, _, _, gap = checkbox.Text:GetPoint(1)
    checkbox:ClearAllPoints()
    checkbox:SetPoint("RIGHT", lootHeader, "TOPRIGHT", -(gap + checkbox.Text:GetStringWidth()),
        4 + 6 + lootLabel:GetHeight() / 2)
    Lists.ClickableLabel(checkbox)
end

-- Footer -----------------------------------------------------------------------------------------

local footer = Lists.CreateFooter(card)

---The roster chosen when the card opens: the main window's when they are a member or have entries there, else the
---first where they do, else the main window's, else the first.
---@param rows Prorata.PlayerStanding[]
---@return string?
local function defaultRoster(rows)
    local chosen = Current.Roster()
    local first, listed
    for _, line in ipairs(rows) do
        if line.roster == chosen then listed = chosen end
        if line.entries or line.member then
            if line.roster == chosen then return chosen end
            first = first or line.roster
        end
    end
    return first or listed or (rows[1] and rows[1].roster)
end

-- The footer's buttons work on the roster chosen in the card.
card.HistoryButton = Lists.CreateButton(footer.Content, L["Show in History"])
card.HistoryButton:SetPoint("RIGHT", -6, 0)
card.HistoryButton:SetScript("OnClick", function()
    if shownPlayer and selectedRoster then ns.HistoryTab:ShowPlayer(shownPlayer, selectedRoster) end
end)

-- An officer's correction and award, for this player. No decay here: it is the whole roster's.
card.CorrectionButton = Lists.CreateButton(footer.Content, L["EP/GP correction"])
card.CorrectionButton:SetPoint("LEFT", 6, 0)
card.CorrectionButton:SetScript("OnClick", function()
    if shownPlayer and selectedRoster then ns.CorrectionDialog.Open(selectedRoster, shownPlayer) end
end)

card.AwardButton = Lists.CreateButton(footer.Content, L["Award"])
card.AwardButton:SetPoint("LEFT", card.CorrectionButton, "RIGHT", 4, 0)
card.AwardButton:SetScript("OnClick", function()
    if shownPlayer and selectedRoster then ns.AwardDialog.Open(nil, nil, selectedRoster, shownPlayer) end
end)


-- Refresh ----------------------------------------------------------------------------------------

---The class's name in the game's language.
---@param class string?
---@return string?
local function className(class)
    local names = _G["LOCALIZED_CLASS_NAMES_MALE"]
    return class and names and names[class] or class
end

---Shows the player's card as the ledger has it.
function card:Refresh()
    if not ns.data or not shownPlayer then return end
    local guild, guid = Current.Guild(), shownPlayer
    local class = Lists.ClassOf(guild, guid)
    self:SetTitle(ns.Characters.Name(guild, guid))
    -- The game's class icons, cut from one texture by these coordinates.
    local coords = _G["CLASS_ICON_TCOORDS"]
    if class and coords and coords[class] then
        self:SetPortraitToClassIcon(class)
    else
        self:SetPortraitToAsset("Interface\\Icons\\INV_Misc_QuestionMark")
        self:SetPortraitTexCoord(0, 1, 0, 1)
    end

    local info = { className(class) }
    for _, member in ipairs(Current.GuildMembers()) do
        if member.guid == guid then
            info[#info + 1] = member.rank and L["guild rank %s"]:format(member.rank)
            break
        end
    end
    self.Info:SetText(Lists.ClassColoredName(table.concat(info, " · "), class))

    local keys = {}
    for key, record in pairs(guild.keys and guild.keys[guid] or {}) do
        local state, endorsers = ns.Commands.KeyState(guild, record)
        local text = L["Key %s: %s"]:format(key:sub(1, 8), state)
        if endorsers then text = text .. " " .. L["Endorsed by %s."]:format(endorsers) end
        keys[#keys + 1] = text
    end
    table.sort(keys)
    self.Keys:SetText(keys[1] and table.concat(keys, "\n") or GRAY_FONT_COLOR:WrapTextInColorCode(L["No key registered yet."]))

    -- The roster chosen stays while it is listed.
    local rows = ns.Standings.ForPlayer(guild, guid)
    local listed = false
    for _, line in ipairs(rows) do listed = listed or line.roster == selectedRoster end
    if not listed then selectedRoster = defaultRoster(rows) end
    rostersBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
    local loot, shown, setAside = ns.Standings.Loot(guild, guid), {}, 0
    for _, line in ipairs(loot) do
        if SET_ASIDE[line.entry.outcome] then setAside = setAside + 1 end
        if showSetAside or not SET_ASIDE[line.entry.outcome] then shown[#shown + 1] = line end
    end
    lootBox:SetDataProvider(CreateDataProvider(shown), ScrollBoxConstants.RetainScrollPosition)
    self.NoLoot:SetText(loot[1] and L["Only disenchanted or banked items."] or L["No item yet."])
    self.NoLoot:SetShown(shown[1] == nil)
    self.ShowSetAside:SetShown(setAside > 0)
    self.ShowSetAside:SetChecked(showSetAside)
    if setAside > 0 then placeShowSetAside(setAside) end
    local roster = selectedRoster
    self.HistoryButton:SetEnabled(roster ~= nil)
    -- Only for a guild rank that handles EP and GP; the rosters listed are active ones.
    Lists.SetAllowed(self.CorrectionButton, "epgp", roster ~= nil)
    Lists.SetAllowed(self.AwardButton, "epgp", roster ~= nil)
end

---Opens the card on a player, or brings it to them.
---@param guid string
function PlayerCard.Open(guid)
    -- Each opening starts from the main window's roster, their disenchanted and banked items hidden.
    shownPlayer, selectedRoster, showSetAside = guid, nil, false
    card:Show()
    card:Refresh()
end

ns.OnChange(function()
    if card:IsShown() then card:Refresh() end
end)

ns.Skin.Apply(function(S)
    S.Shell(card)
    S.CloseButton(card.CloseButton)
end)
