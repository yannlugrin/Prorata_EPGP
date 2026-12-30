local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Lists = ns.Lists
local Dialogs = ns.Dialogs
local Current = ns.Current
local Prices = ns.Prices

-- The award dialog: an item to a player of the group or of a roster, at its price for the outcome; in a raid, or after
-- it to fix a forgotten award. Disenchant and bank go to the winner too, without GP. It also edits an award: its
-- winner, outcome, GP and use, in one amend (Ledger.Amend); its roster and item stay.
---@class Prorata.AwardDialog
local Award = {}
ns.AwardDialog = Award

local WIDTH, HEIGHT = 560, 500
-- 99999.99
local GP_LETTERS = 8
local NAME_LETTERS = 40
local ICON_SIZE = 20
local ROW_HEIGHT = 20
-- The lines' middles, below the dialog's top.
local ROSTER_Y, ITEM_Y, INFO_Y, WINNER_Y, STANDING_Y = -44, -76, -102, -134, -158
local OUTCOMES_TOP = -176
-- Below the outcomes, which are two rows longer when editing an award.
local USE_Y, GP_Y, PREVIEW_Y, LAST_Y = -26, -56, -88, -124
local NO_GP = { disenchant = true, bank = true, given = true, random = true }

-- Given and random: only when editing an award made so, or to make it so.
local OUTCOMES = {
    { key = "need", label = L["Need"] },
    { key = "offSpec", label = L["Off-spec"] },
    { key = "greed", label = L["Greed"] },
    { key = "disenchant", label = L["Disenchant"] },
    { key = "bank", label = L["Bank"] },
    { key = "given", label = L["Given"], edit = true },
    { key = "random", label = L["Random"], edit = true },
}

---@class Prorata.AwardState
---@field roster string?
---@field locked boolean the roster was given (Standings, the player card): shown, not chosen
---@field link string?
---@field outcome Prorata.Outcome
---@field winner string? GUID
---@field tank boolean
---@field offHand boolean
---@field gp number? the GP typed or computed
---@field edited boolean the GP was typed
---@field temporaryPrice boolean an item without a price: the GP typed kept as its price, temporary; ticked again for
---each item
---@field temporaryPriceItem string? the item it was ticked again for
---@field amend string? the award edited, by ID; nil for a new award

---@type Prorata.AwardState
local state = { outcome = "need", tank = false, offHand = false, edited = false, locked = false, temporaryPrice = true }

---A player a winner is chosen among.
---@class Prorata.AwardCandidate
---@field guid string
---@field name string
---@field class string?
---@field member Prorata.GroupMember? in the group

---The players a winner is chosen among: the group's first, then the roster's (its members and its ledger's).
---@param guild Prorata.Guild
---@return Prorata.AwardCandidate[]
local function candidates(guild)
    local list, seen = {}, {}
    for _, member in ipairs(Current.GroupMembers()) do
        seen[member.guid] = true
        list[#list + 1] = { guid = member.guid, name = member.name, class = member.class, member = member }
    end
    if state.roster then
        local others = {}
        for _, standing in ipairs(ns.Standings.List(guild, state.roster, true)) do
            if not seen[standing.guid] then
                others[#others + 1] = { guid = standing.guid, name = standing.name,
                    class = Lists.ClassOf(guild, standing.guid) }
            end
        end
        table.sort(others, function(a, b) return a.name:lower() < b.name:lower() end)
        for _, player in ipairs(others) do list[#list + 1] = player end
    end
    return list
end

local dialog = Dialogs.Create("ProrataAwardDialog", L["Award an item"], WIDTH, HEIGHT)

-- Roster -----------------------------------------------------------------------------------------

Dialogs.AddLabel(dialog, L["Roster"], ROSTER_Y)
dialog.Roster = Dialogs.CreateDropdown(dialog, 200)
Dialogs.Place(dialog.Roster, dialog, ROSTER_Y)
dialog.Roster:SetDefaultText(L["No roster chosen"])
dialog.Roster:SetupMenu(function(_, root)
    if not ns.data then return end
    local guild = Current.Guild()
    for _, id in ipairs(ns.Rosters.List(guild)) do
        root:CreateRadio(Lists.RosterName(guild, id), function() return state.roster == id end, function()
            state.roster, state.edited = id, false
            dialog:Refresh()
        end)
    end
end)
-- A roster given, in place of the dropdown.
dialog.RosterName = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
Dialogs.Place(dialog.RosterName, dialog, ROSTER_Y)
dialog.RosterHint = dialog:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")

-- Item -------------------------------------------------------------------------------------------

---@param link string?
local function setItem(link)
    state.link, state.edited = link, false
    dialog:Refresh()
end

Dialogs.AddLabel(dialog, L["Item"], ITEM_Y)
-- A link shift-clicked or dropped here.
dialog.LinkInput = CreateFrame("EditBox", nil, dialog, "InputBoxInstructionsTemplate")
dialog.LinkInput:SetHeight(Dialogs.ROW_HEIGHT)
Dialogs.PlaceInput(dialog.LinkInput, dialog, ITEM_Y, true)
dialog.LinkInput:SetAutoFocus(false)
dialog.LinkInput.Instructions:SetText(L["Shift-click or drop an item, or type its ID and Enter"])
dialog.LinkInput:SetScript("OnEscapePressed", dialog.LinkInput.ClearFocus)
-- An item ID typed: the item, once loaded.
dialog.LinkInput:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
    Dialogs.LoadItemByID(self:GetText(), function(link)
        self:SetText(link)
        setItem(link)
    end)
end)
-- Hooked: the template's own handler hides its instructions.
dialog.LinkInput:HookScript("OnTextChanged", function(self, userInput)
    if not userInput then return end
    setItem(self:GetText():match("|c.-|Hitem:.-|h|r"))
end)
local function receiveDrag(self)
    local kind, _, link = GetCursorInfo()
    if kind == "item" and link then
        ClearCursor()
        self:SetText(link)
        self:ClearFocus()
        setItem(link)
    end
end
dialog.LinkInput:SetScript("OnReceiveDrag", receiveDrag)
dialog.LinkInput:SetScript("OnMouseUp", function(self)
    if GetCursorInfo() then receiveDrag(self) end
end)
ns.Skin.Apply(function(S) S.EditBox(dialog.LinkInput) end)
-- Editing an award: its item, which stays, in place of the field.
dialog.ItemName = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
Dialogs.Place(dialog.ItemName, dialog, ITEM_Y)

-- Shift-clicking an item, the field having the focus, puts its link there.
local function insertLink(text)
    if dialog:IsShown() and dialog.LinkInput:HasFocus() and type(text) == "string" and text:find("|Hitem:", 1, true) then
        dialog.LinkInput:SetText(text)
        dialog.LinkInput:ClearFocus()
        setItem(text)
    end
end
if ChatFrameUtil and ChatFrameUtil.InsertLink then
    hooksecurefunc(ChatFrameUtil, "InsertLink", insertLink)
elseif ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", insertLink)
end

-- The item: icon, quality, slot, item level.
dialog.Icon = dialog:CreateTexture(nil, "ARTWORK")
dialog.Icon:SetSize(ICON_SIZE, ICON_SIZE)
dialog.Icon:SetPoint("LEFT", dialog, "TOPLEFT", Dialogs.CONTROL_LEFT, INFO_Y)
dialog.ItemDetail = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
dialog.ItemDetail:SetPoint("LEFT", dialog.Icon, "RIGHT", 6, 0)
dialog.ItemDetail:SetPoint("RIGHT", dialog, "TOPRIGHT", -Dialogs.SIDE, INFO_Y)
dialog.ItemDetail:SetJustifyH("LEFT")
dialog.ItemDetail:SetWordWrap(false)

-- Winner -----------------------------------------------------------------------------------------

---@param player Prorata.AwardCandidate?
local function setWinner(player)
    state.winner = player and player.guid
    -- Editing an award: a GP typed stays for another winner.
    if not state.amend then state.edited = false end
    if player and player.member then Current.Record(Current.Guild(), { player.member }) end
    dialog:Refresh()
end

---The player named, among the candidates: the whole name, or the first name when only one has it; any case.
---@param text string
---@return Prorata.AwardCandidate?
local function findCandidate(text)
    local lower, found, count = text:lower(), nil, 0
    for _, player in ipairs(candidates(Current.Guild())) do
        local name = player.name:lower()
        if name == lower then return player end
        if name:match("^(%S+)") == lower then found, count = player, count + 1 end
    end
    if count == 1 then return found end
end

Dialogs.AddLabel(dialog, L["Winner"], WINNER_Y)
local nameInput = Dialogs.CreateInput(dialog, 200, NAME_LETTERS)
dialog.NameInput = nameInput
Dialogs.PlaceInput(nameInput, dialog, WINNER_Y)

dialog.FromGroup = Dialogs.CreateDropdown(dialog, 150)
dialog.FromGroup:SetPoint("LEFT", nameInput, "RIGHT", 10, 0)
dialog.FromGroup:SetDefaultText(L["From the group"])
dialog.FromGroup:SetupMenu(function(_, root)
    if not ns.data then return end
    for _, player in ipairs(candidates(Current.Guild())) do
        if player.member then
            root:CreateButton(Lists.ClassColoredName(player.name, player.class), function()
                nameInput:SetText(player.name)
                setWinner(player)
            end)
        end
    end
end)

-- The winner as typed: found once the name is whole, or the first name of only one player.
local function nameTyped(self)
    local player = findCandidate(self:GetText())
    if (player and player.guid) ~= state.winner then setWinner(player) else dialog:Refresh() end
end

-- The game's name completion (as for whispers): the group's players first, coloured as the game colours them.
Dialogs.SetNameCompletion(nameInput, function(text, max)
    local lower, results = text:lower(), {}
    for _, player in ipairs(candidates(Current.Guild())) do
        if #results < max and Dialogs.NameMatches(player.name, lower) then
            results[#results + 1] = { name = player.name,
                priority = player.member and Enum.AutoCompletePriority.InGroup or Enum.AutoCompletePriority.Other }
        end
    end
    return results
end, function(name)
    nameInput:SetText(name)
    nameInput:ClearFocus()
    nameTyped(nameInput)
end, nil, nameTyped)

-- The winner's standing in the roster.
dialog.Standing = dialog:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
Dialogs.Place(dialog.Standing, dialog, STANDING_Y)

-- Outcomes ---------------------------------------------------------------------------------------

-- From right to left.
local COLUMNS = {
    { key = "gp", width = 150, label = L["GP charged"], justify = "RIGHT" },
    { key = "share", width = 120, label = L["Share of price"], justify = "RIGHT" },
}
local columnsWidth = Lists.LayOut(COLUMNS)

local outcomesInset = CreateFrame("Frame", nil, dialog, "InsetFrameTemplate")
outcomesInset:SetPoint("TOPLEFT", Dialogs.SIDE - 4, OUTCOMES_TOP)
outcomesInset:SetPoint("TOPRIGHT", -Dialogs.SIDE + 4, OUTCOMES_TOP)
ns.Skin.Apply(function(S) S.Inset(outcomesInset) end)

---The outcomes' height for that many rows.
---@param rows integer
---@return number
local function outcomesHeight(rows)
    return 4 + 18 + 2 + rows * ROW_HEIGHT + 4
end
local NEW_ROWS = 0
for _, outcome in ipairs(OUTCOMES) do
    if not outcome.edit then NEW_ROWS = NEW_ROWS + 1 end
end
outcomesInset:SetHeight(outcomesHeight(NEW_ROWS))

-- What is below the outcomes, placed from their bottom, as wide as the dialog.
local lower = CreateFrame("Frame", nil, dialog)
lower:SetPoint("TOPLEFT", outcomesInset, "BOTTOMLEFT", -(Dialogs.SIDE - 4), 0)
lower:SetPoint("TOPRIGHT", outcomesInset, "BOTTOMRIGHT", Dialogs.SIDE - 4, 0)
lower:SetHeight(1)

local outcomesHeader = Lists.CreateHeader(outcomesInset, { key = "outcome", label = L["Outcome"], left = 8 }, COLUMNS,
    columnsWidth)
outcomesHeader:SetPoint("TOPLEFT", 4, -4)
outcomesHeader:SetPoint("TOPRIGHT", -4, -4)

-- A row per outcome; the chosen one is lit.
dialog.OutcomeRows = {}
for i, outcome in ipairs(OUTCOMES) do
    local row = CreateFrame("Button", nil, outcomesInset)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", outcomesHeader, "BOTTOMLEFT", 0, -2 - (i - 1) * ROW_HEIGHT)
    row:SetPoint("TOPRIGHT", outcomesHeader, "BOTTOMRIGHT", 0, -2 - (i - 1) * ROW_HEIGHT)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.Selected = Lists.CreateRowHighlight(row)
    row.Label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.Label:SetPoint("LEFT", 8, 0)
    row.Label:SetText(outcome.label)
    for _, column in ipairs(COLUMNS) do
        row[column.key] = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Lists.Place(row[column.key], row, column)
    end
    row:SetScript("OnClick", function()
        state.outcome, state.edited = outcome.key, false
        dialog:Refresh()
    end)
    dialog.OutcomeRows[outcome.key] = row
end

-- Use and GP -------------------------------------------------------------------------------------

-- Hunter from the winner's class; tank and off-hand ticked by hand.
dialog.UseLabel = Dialogs.AddLabel(lower, L["Use"], USE_Y)
dialog.Hunter = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
Dialogs.Place(dialog.Hunter, lower, USE_Y)
dialog.Hunter:SetText(L["Hunter, by their class"])
dialog.Tank = Dialogs.CreateCheckbox(dialog, L["Tank"], lower, "TOPLEFT", Dialogs.CONTROL_LEFT, USE_Y)
dialog.Tank:SetScript("OnClick", function(self)
    state.tank, state.edited = self:GetChecked(), false
    dialog:Refresh()
end)
dialog.OffHand = Dialogs.CreateCheckbox(dialog, L["Off-hand"], lower, "TOPLEFT", Dialogs.CONTROL_LEFT + 110, USE_Y)
dialog.OffHand:SetScript("OnClick", function(self)
    state.offHand, state.edited = self:GetChecked(), false
    dialog:Refresh()
end)

dialog.GPLabel = Dialogs.AddLabel(lower, L["GP"], GP_Y)
dialog.GP = Dialogs.CreateInput(dialog, 70, GP_LETTERS)
Dialogs.PlaceInput(dialog.GP, lower, GP_Y)
dialog.GP:SetScript("OnTextChanged", function(self, userInput)
    if not userInput then return end
    state.gp, state.edited = ns.Prices.Parse(self:GetText()), true
    dialog:Refresh()
end)
dialog.GPSource = dialog:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
dialog.GPSource:SetPoint("LEFT", dialog.GP, "RIGHT", 10, 0)
-- An item without a price: the GP typed for its award kept as its price, temporary while ticked, confirmed later in
-- the Items tab. Right of the GP it is about.
dialog.KeepPrice = Dialogs.CreateCheckbox(dialog, L["Temporary price"], dialog.GPSource, "RIGHT", 12, 0)
dialog.KeepPrice:SetScript("OnClick", function(self) state.temporaryPrice = self:GetChecked() == true end)
dialog.KeepPrice:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(L["Temporary price"], 1, 1, 1)
    GameTooltip:AddLine(L["The GP typed becomes the item's price. Ticked, it's temporary: confirm it later in the Items tab, and the awards made at it get the confirmed price."],
        nil, nil, nil, true)
    GameTooltip:Show()
end)
dialog.KeepPrice:SetScript("OnLeave", GameTooltip_Hide)
dialog.ResetGP = Lists.CreateButton(dialog, L["Reset"])
dialog.ResetGP:SetPoint("LEFT", dialog.GPSource, "RIGHT", 10, 0)
dialog.ResetGP:SetScript("OnClick", function()
    state.edited = false
    dialog:Refresh()
end)

-- The line the group will read.
dialog.Preview = dialog:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
dialog.Preview:SetPoint("LEFT", lower, "TOPLEFT", Dialogs.SIDE, PREVIEW_Y)
dialog.Preview:SetPoint("RIGHT", lower, "TOPRIGHT", -Dialogs.SIDE, PREVIEW_Y)
dialog.Preview:SetJustifyH("LEFT")
dialog.Preview:SetWordWrap(false)

-- Last award -------------------------------------------------------------------------------------

dialog.LastAward = Dialogs.CreateLastAward(dialog, function() return state.roster end)
dialog.LastAward.UndoButton:SetPoint("RIGHT", lower, "TOPRIGHT", -Dialogs.SIDE, LAST_Y)
dialog.LastAward:SetPoint("LEFT", lower, "TOPLEFT", Dialogs.SIDE, LAST_Y)

-- Editing: the award as it is, in its place.
dialog.Was = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
dialog.Was:SetPoint("LEFT", lower, "TOPLEFT", Dialogs.SIDE, LAST_Y)
dialog.Was:SetPoint("RIGHT", lower, "TOPRIGHT", -Dialogs.SIDE, LAST_Y)
dialog.Was:SetJustifyH("LEFT")
dialog.Was:SetWordWrap(false)

-- Buttons ----------------------------------------------------------------------------------------

dialog.CancelButton = Dialogs.CreateButton(dialog, CANCEL)
dialog.CancelButton:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE, Dialogs.BOTTOM)
dialog.CancelButton:SetScript("OnClick", function() dialog:Hide() end)

dialog.AwardButton = Dialogs.CreateButton(dialog, L["Award"])
dialog.AwardButton:SetPoint("RIGHT", dialog.CancelButton, "LEFT", -8, 0)

dialog.Status = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
dialog.Status:SetPoint("LEFT", dialog, "BOTTOMLEFT", Dialogs.SIDE, Dialogs.BOTTOM + 11)
dialog.Status:SetPoint("RIGHT", dialog.AwardButton, "LEFT", -8, 0)
dialog.Status:SetJustifyH("LEFT")
dialog.Status:SetWordWrap(false)

-- The award --------------------------------------------------------------------------------------

---The ruleset of the roster chosen: its prices and uses.
---@param guild Prorata.Guild
---@return Prorata.Ruleset
local function rulesetOf(guild)
    return (ns.Rulesets.OfRoster(guild, state.roster))
end

---The uses of the item's slot that change its price, as a set.
---@param guild Prorata.Guild
---@param slot string?
---@return table<Prorata.Use, true>
local function slotUses(guild, slot)
    local uses = {}
    if slot then
        for _, use in ipairs(Prices.Uses(slot, Prices.Settings(rulesetOf(guild)))) do uses[use] = true end
    end
    return uses
end

---Whether the winner is a hunter, by their class.
---@param guild Prorata.Guild
---@return boolean
local function winnerIsHunter(guild)
    local character = state.winner and guild.characters[state.winner]
    return character ~= nil and character.class == "HUNTER"
end

---How the winner uses the item, among the uses that change its price: hunter by class, then tank, then off-hand; none
---for greed, always at the normal price, nor without GP.
---@param guild Prorata.Guild
---@param slot string?
---@param outcome Prorata.Outcome? the chosen one by default
---@return Prorata.Use?
local function chosenUse(guild, slot, outcome)
    outcome = outcome or state.outcome
    if NO_GP[outcome] or outcome == "greed" then return nil end
    local uses = slotUses(guild, slot)
    if uses.hunter and winnerIsHunter(guild) then return "hunter" end
    if uses.tank and state.tank then return "tank" end
    if uses.offHand and state.offHand then return "offHand" end
end

---The award edited as it is now (Ledger.AwardNow); nil for a new award, or once it is undone.
---@param guild Prorata.Guild
---@return Prorata.Entry?
local function edited(guild)
    return state.amend and (ns.Ledger.AwardNow(guild, state.amend)) or nil
end

---Whether the award as the dialog has it changes the award edited: its winner, outcome, GP or use.
---@param award Prorata.AwardLine
---@param now Prorata.Entry
---@return boolean
local function changes(award, now)
    return award.players[1] ~= now.players[1] or award.outcome ~= now.outcome or award.amount ~= now.amount
        or award.use ~= now.use
end

---The GP for the outcome and the use, from the item's price; nil without one.
---@param guild Prorata.Guild
---@return number?
local function priceGP(guild)
    local item = Current.Item(state.link)
    local price = Current.Price(rulesetOf(guild), state.link, chosenUse(guild, item and item.slot))
    return price and Prices.ForOutcome(Prices.Settings(rulesetOf(guild)), price, state.outcome) or nil
end

---The award the dialog would write, or nil while something is missing.
---@param guild Prorata.Guild
---@return Prorata.AwardLine?
local function pending(guild)
    if not state.roster or not state.link or not state.winner then return nil end
    if not NO_GP[state.outcome] and not state.gp then return nil end
    local item = Current.Item(state.link)
    local use = chosenUse(guild, item and item.slot)
    local _, set = Current.Price(rulesetOf(guild), state.link, use)
    -- A price set by hand, or typed, is the same whatever the use.
    if set or state.edited then use = nil end
    return { item = state.link, players = { state.winner }, outcome = state.outcome, use = use,
        amount = not NO_GP[state.outcome] and state.gp or nil }
end

---Saves the award edited: one amend with its winner, outcome, GP and use; said in chat and to the group as a change.
---@param guild Prorata.Guild
---@param award Prorata.AwardLine
local function saveEdit(guild, award)
    local id, before = state.amend, edited(guild)
    if not id or not before or not changes(award, before) or not Current.CanUndo(guild, guild.entries[id]) then return end
    if not ns.Ledger.Amend(guild, id, { player = award.players[1], outcome = award.outcome, amount = award.amount,
            use = award.use }, Current.Now(), Current.Player()) then
        return
    end
    local text = Dialogs.ChangedText(guild, before, award)
    ns.Print(text)
    Dialogs.Announce(text)
    dialog:Hide()
    ns.Changed()
end

dialog.AwardButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    local award = pending(guild)
    if not award or not state.roster then return end
    if state.amend then
        saveEdit(guild, award)
        return
    end
    -- Without a price: the price this GP is the share of, to keep, temporary while ticked.
    local settings = Prices.Settings(rulesetOf(guild))
    local share = Prices.Share(settings, award.outcome)
    local keep = dialog.KeepPrice:IsShown() and award.amount and Current.Can("config") and share > 0
        and Prices.Round(settings, award.amount / share) or nil
    local temporary = keep and state.temporaryPrice or nil
    local id = ns.Ledger.Award(guild, state.roster, award.players[1], award.item, award.outcome, award.amount,
        Current.Now(), Current.Player(), { use = award.use, session = Current.SessionOf(guild, state.roster),
            temporary = award.amount and (temporary or (not keep and Current.IsTemporary(rulesetOf(guild), award.item)))
                or nil })
    if not id then return end
    local text = Dialogs.AwardedText(guild, guild.entries[id])
    ns.Print(text)
    Dialogs.Announce(text)
    local itemID = Current.ItemID(award.item)
    if keep and itemID and Current.SetItemPrice(guild, select(2, ns.Rulesets.OfRoster(guild, state.roster)), itemID, keep,
        temporary) then
        ns.Print((temporary and L["%s: temporary price set to %s GP, whatever its use."]
            or L["%s: price set to %s GP, whatever its use."]):format(award.item, Prices.Show(keep)))
    end
    -- Ready for the next item.
    state.link, state.winner, state.edited, state.outcome = nil, nil, false, "need"
    state.tank, state.offHand = false, false
    dialog.LinkInput:SetText("")
    nameInput:SetText("")
    ns.Changed()
end)

-- Refresh ----------------------------------------------------------------------------------------

---Shows the roster, the item, the winner, the outcomes with their GP, the use, the GP and the last award.
function dialog:Refresh()
    local guild = Current.Guild()
    -- The award edited, undone since: nothing left to edit.
    local now = edited(guild)
    if state.amend and not now then
        self:Hide()
        return
    end
    -- Editing: its title and button, and every outcome.
    self:SetTitle(now and L["Edit an award"] or L["Award an item"])
    self.AwardButton:SetText(now and L["Save"] or L["Award"])
    Dialogs.FitButton(self.AwardButton)
    local rows = now and #OUTCOMES or NEW_ROWS
    outcomesInset:SetHeight(outcomesHeight(rows))
    self:SetHeight(HEIGHT + (rows - NEW_ROWS) * ROW_HEIGHT)
    if state.roster and (not guild.rosters[state.roster] or guild.rosters[state.roster].archived) then
        -- A roster given and archived since: nothing left to award in.
        if state.locked then
            self:Hide()
            return
        end
        state.roster = nil
    end
    local roster = state.roster and guild.rosters[state.roster]
    self.Roster:SetShown(not state.locked)
    self.RosterName:SetShown(state.locked)
    self.RosterName:SetText(roster and roster.name or "")
    self.RosterHint:ClearAllPoints()
    self.RosterHint:SetPoint("LEFT", state.locked and self.RosterName or self.Roster, "RIGHT", 10, 0)
    self.Roster:GenerateMenu()
    self.FromGroup:GenerateMenu()
    local session = Current.SessionOf(guild, state.roster)
    self.RosterHint:SetText(not session and ""
        or session == ns.Sessions.RoleOf(guild, Current.Player()) and L["your session's roster"]
        or L["in an open session"])

    -- The item: chosen for a new award, kept for one edited.
    self.LinkInput:SetShown(not now)
    self.ItemName:SetShown(now ~= nil)
    self.ItemName:SetText(state.link or "")
    local item = Current.Item(state.link)
    if state.link then
        local _, _, quality, _, _, _, _, _, equipLoc, texture = C_Item.GetItemInfo(state.link)
        self.Icon:SetTexture(texture or C_Item.GetItemIconByID(Current.ItemID(state.link) or 0))
        local parts = {}
        if quality then parts[#parts + 1] = _G["ITEM_QUALITY" .. quality .. "_DESC"] end
        if equipLoc and equipLoc ~= "" and _G[equipLoc] then parts[#parts + 1] = _G[equipLoc] end
        if item then parts[#parts + 1] = L["item level %d"]:format(item.ilvl) end
        self.ItemDetail:SetText(table.concat(parts, " · "))
    else
        self.Icon:SetTexture(nil)
        self.ItemDetail:SetText("")
    end

    -- The winner's standing in the roster.
    local standing = ""
    if state.winner and roster then
        local b = ns.Standings.Balances(guild, state.roster)[state.winner]
        standing = b and L["EP %s · GP %s · priority %.2f"]:format(("%d"):format(math.floor(b.ep + 0.5)),
            Prices.Format(Prices.Settings(rulesetOf(guild)), b.gp),
            ns.Standings.Priority(b.ep, b.gp, roster.settings.baseGP)) or L["Not in this roster's ledger yet."]
    elseif nameInput:GetText() ~= "" then
        standing = L["No player of the group or of this roster with this name."]
    end
    self.Standing:SetText(standing)

    -- The use, for the items whose price it changes; not for a price set by hand, nor greed, nor without GP.
    local noGP = NO_GP[state.outcome]
    local _, setPrice = Current.Price(rulesetOf(guild), state.link)
    local uses = (item and not setPrice and not noGP and state.outcome ~= "greed") and slotUses(guild, item.slot) or {}
    local hunter = uses.hunter == true and winnerIsHunter(guild)
    self.Hunter:SetShown(hunter)
    self.Tank:SetShown(uses.tank == true and not hunter)
    self.OffHand:SetShown(uses.offHand == true and not hunter)
    self.Tank:SetChecked(state.tank)
    self.OffHand:SetChecked(state.offHand)
    self.UseLabel:SetShown(hunter or uses.tank or uses.offHand or false)

    -- Each outcome's share and GP, for the use; greed at the normal price.
    local settings = Prices.Settings(rulesetOf(guild))
    local use = chosenUse(guild, item and item.slot)
    local price
    price, setPrice = Current.Price(rulesetOf(guild), state.link, use)
    for _, outcome in ipairs(OUTCOMES) do
        local outcomePrice = Current.Price(rulesetOf(guild), state.link, chosenUse(guild, item and item.slot, outcome.key))
        local row = self.OutcomeRows[outcome.key]
        row:SetShown(now ~= nil or not outcome.edit)
        row.Selected:SetShown(state.outcome == outcome.key)
        if NO_GP[outcome.key] then
            row.share:SetText("–")
            row.gp:SetText(L["No GP"])
        else
            local percent = outcome.key == "need" and 100
                or outcome.key == "offSpec" and settings.offSpecPercent or settings.greedPercent
            row.share:SetText(("%s%%"):format(percent))
            row.gp:SetText(outcomePrice and L["%s GP"]:format(Prices.ForOutcome(settings, outcomePrice, outcome.key))
                or "–")
        end
    end

    -- The GP: the price for the outcome and the use, unless typed.
    for _, region in ipairs({ self.GPLabel, self.GP, self.GPSource }) do region:SetShown(not noGP) end
    if not state.edited then
        state.gp = price and Prices.ForOutcome(settings, price, state.outcome) or nil
        self.GP:SetText(state.gp and ns.Prices.Show(state.gp) or "")
    end
    if state.edited then
        self.GPSource:SetText(L["typed"])
    elseif setPrice then
        self.GPSource:SetText(L["set price"])
    elseif price then
        self.GPSource:SetText(L["from the formula"])
    else
        self.GPSource:SetText(state.link and L["no price: type one"] or "")
    end
    self.ResetGP:SetShown(not noGP and state.edited and price ~= nil)
    -- Keeping the GP as the price: for an item without one, ticked again for each item; not for an outcome at 0%.
    if state.link ~= state.temporaryPriceItem then state.temporaryPrice, state.temporaryPriceItem = true, state.link end
    self.KeepPrice:SetChecked(state.temporaryPrice)
    Lists.SetAllowed(self.KeepPrice, "config", not NO_GP[state.outcome] and Prices.Share(settings, state.outcome) > 0,
        not now and not noGP and state.link ~= nil and price == nil and not setPrice)

    -- The line the group will read; editing, once something changes.
    local award = pending(guild)
    local changed = award ~= nil and (not now or changes(award, now))
    local line = award and (now and Dialogs.ChangedText(guild, now, award) or Dialogs.AwardedText(guild, award))
    if changed and ns.Current.InGroup() then
        self.Preview:SetText(L["Group chat: %s"]:format("Prorata: " .. line))
    elseif changed then
        self.Preview:SetText(L["Not in a group: no chat line."])
    else
        self.Preview:SetText("")
    end

    -- The last award, to undo; editing, the award as it is.
    if now then
        self.LastAward:Hide()
        self.LastAward.UndoButton:Hide()
        self.Was:SetText(L["Was: %s"]:format(Dialogs.AwardText(guild, now)))
        self.Was:Show()
    else
        self.Was:Hide()
        Dialogs.ShowLastAward(self.LastAward, guild, state.roster)
    end

    -- Editing: by whoever may undo the award.
    local granted = now and Current.CanUndo(guild, guild.entries[state.amend])
        or not now and Current.SessionRole(guild, state.roster) ~= nil
    ns.Lists.SetAllowed(self.AwardButton, "epgp", changed, nil, granted)
    if now and award and not changed then
        self.Status:SetText(L["Change the winner, the outcome or the GP."])
    elseif not state.roster then
        self.Status:SetText(L["Choose the roster."])
    elseif not state.link then
        self.Status:SetText(L["Shift-click the item into its field."])
    elseif not state.winner then
        self.Status:SetText(L["Choose the winner."])
    elseif not award then
        self.Status:SetText(L["Type the GP."])
    else
        self.Status:SetText("")
    end
end

---Opens the dialog, on an item and an outcome when given; in the roster given (Standings, the player card), which can't
---be changed there, else in your session's or the chosen one, picked in a dropdown; with its winner when given (the
---player card).
---@param link string?
---@param outcome Prorata.Outcome? need by default
---@param roster string?
---@param winner string? the winner's GUID
function Award.Open(link, outcome, roster, winner)
    local guild = Current.Guild()
    state.amend = nil
    state.roster, state.locked = roster or Current.AwardRoster(guild), roster ~= nil
    state.link, state.winner, state.edited, state.outcome = link, winner, false, outcome or "need"
    state.tank, state.offHand = false, false
    dialog.LinkInput:SetText(link or "")
    nameInput:SetText(winner and ns.Characters.Name(guild, winner) or "")
    dialog:Show()
    dialog:Refresh()
end

---Opens the dialog on an award to edit (History, the Raid and Raids tabs): its winner, outcome, GP and use as it is now;
---its roster and item stay. Its GP is the item's price for them, unless the award's differs: then as typed.
---@param id string the award
function Award.Edit(id)
    local guild = Current.Guild()
    local now = ns.Ledger.AwardNow(guild, id)
    if not now then return end
    state.amend, state.roster, state.locked = id, now.roster, true
    state.link, state.winner, state.outcome = now.item, now.players[1], now.outcome
    state.tank, state.offHand = now.use == "tank", now.use == "offHand"
    state.edited = false
    if not NO_GP[now.outcome] and now.amount ~= priceGP(guild) then state.gp, state.edited = now.amount, true end
    dialog.LinkInput:SetText("")
    nameInput:SetText(ns.Characters.Name(guild, now.players[1]))
    dialog:Show()
    dialog:Refresh()
end

ns.OnChange(function()
    if dialog:IsShown() then dialog:Refresh() end
end)

-- The item's data may arrive after its link; the group changes.
dialog:RegisterEvent("GET_ITEM_INFO_RECEIVED")
dialog:RegisterEvent("GROUP_ROSTER_UPDATE")
dialog:SetScript("OnEvent", function(self)
    if self:IsShown() then self:Refresh() end
end)
