local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Lists = ns.Lists
local Dialogs = ns.Dialogs
local Current = ns.Current
local Prices = ns.Prices

-- The award dialog: an item to a player of the group or of a roster, at its price for the outcome; in a raid, or after
-- it to fix a forgotten award. Disenchant and bank go to the winner too, without GP.
---@class Prorata.AwardDialog
local Award = {}
ns.AwardDialog = Award

local WIDTH, HEIGHT = 560, 500
local GP_LETTERS = 5
local NAME_LETTERS = 40
local ICON_SIZE = 20
local ROW_HEIGHT = 20
-- The lines' middles, below the dialog's top.
local ROSTER_Y, ITEM_Y, INFO_Y, WINNER_Y, STANDING_Y = -44, -76, -102, -134, -158
local OUTCOMES_TOP = -176
local USE_Y, GP_Y, PREVIEW_Y, LAST_Y = -330, -360, -392, -428
local NO_GP = { disenchant = true, bank = true }

local OUTCOMES = {
    { key = "need", label = L["Need"] },
    { key = "offSpec", label = L["Off-spec"] },
    { key = "greed", label = L["Greed"] },
    { key = "disenchant", label = L["Disenchant"] },
    { key = "bank", label = L["Bank"] },
}

-- An outcome and a use as the chat lines say them.
local OUTCOME_TEXTS = {
    need = L["need"],
    offSpec = L["off-spec"],
    greed = L["greed"],
    disenchant = L["disenchant"],
    bank = L["bank"],
}
local USE_TEXTS = { hunter = L["hunter"], tank = L["tank"], offHand = L["off-hand"] }

---@class Prorata.AwardState
---@field roster string?
---@field link string?
---@field outcome Prorata.Outcome
---@field winner string? GUID
---@field tank boolean
---@field offHand boolean
---@field gp number? the GP typed or computed
---@field edited boolean the GP was typed

---@type Prorata.AwardState
local state = { outcome = "need", tank = false, offHand = false, edited = false }

---A player a winner is chosen among.
---@class Prorata.AwardCandidate
---@field guid string
---@field name string
---@field class string?
---@field member Prorata.GroupMember? in the group

---The roster's open session: yours, else its latest.
---@param guild Prorata.Guild
---@param roster string?
---@return string?
local function sessionOf(guild, roster)
    if not roster then return nil end
    local mine = ns.Sessions.OpenBy(guild, Current.Player())
    if mine and guild.sessions[mine].roster == roster then return mine end
    local opens = ns.Sessions.Open(guild, roster)
    return opens[#opens]
end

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
    local guild = Current.Guild()
    for _, id in ipairs(ns.Rosters.List(guild)) do
        root:CreateRadio(guild.rosters[id].name, function() return state.roster == id end, function()
            state.roster, state.edited = id, false
            dialog:Refresh()
        end)
    end
end)
dialog.RosterHint = dialog:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
dialog.RosterHint:SetPoint("LEFT", dialog.Roster, "RIGHT", 10, 0)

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
dialog.LinkInput.Instructions:SetText(L["Shift-click or drop an item here"])
dialog.LinkInput:SetScript("OnEscapePressed", dialog.LinkInput.ClearFocus)
dialog.LinkInput:SetScript("OnEnterPressed", dialog.LinkInput.ClearFocus)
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
    state.winner, state.edited = player and player.guid, false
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
if AutoCompleteEditBox_SetAutoCompleteSource and AutoCompleteBox then
    AutoCompleteEditBox_SetAutoCompleteSource(nameInput, function(text, max)
        local lower, results = text:lower(), {}
        for _, player in ipairs(candidates(Current.Guild())) do
            local name = player.name:lower()
            if #results < max and (name:sub(1, #lower) == lower or name:find(" " .. lower, 1, true)) then
                results[#results + 1] = { name = player.name,
                    priority = player.member and Enum.AutoCompletePriority.InGroup or Enum.AutoCompletePriority.Other }
            end
        end
        return results
    end)
    AutoCompleteEditBox_SetCustomAutoCompleteFunction(nameInput, function(self, _, _, name)
        self:SetText(name)
        self:ClearFocus()
        nameTyped(self)
        return true
    end)
    for script, handler in pairs({
        OnTabPressed = AutoCompleteEditBox_OnTabPressed,
        OnArrowPressed = AutoCompleteEditBox_OnArrowPressed,
        OnChar = AutoCompleteEditBox_OnChar,
        OnKeyDown = AutoCompleteEditBox_OnKeyDown,
        OnKeyUp = AutoCompleteEditBox_OnKeyUp,
        OnEditFocusLost = AutoCompleteEditBox_OnEditFocusLost,
    }) do
        nameInput:SetScript(script, handler)
    end
    nameInput:SetScript("OnTextChanged", function(self, userInput)
        AutoCompleteEditBox_OnTextChanged(self, userInput)
        if userInput then nameTyped(self) end
    end)
    nameInput:SetScript("OnEscapePressed", function(self)
        if not AutoCompleteEditBox_OnEscapePressed(self) then self:ClearFocus() end
    end)
    nameInput:SetScript("OnEnterPressed", function(self)
        if not AutoCompleteEditBox_OnEnterPressed(self) then self:ClearFocus() end
    end)
else
    nameInput:SetScript("OnTextChanged", function(self, userInput)
        if userInput then nameTyped(self) end
    end)
end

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
outcomesInset:SetHeight(4 + 18 + 2 + #OUTCOMES * ROW_HEIGHT + 4)
ns.Skin.Apply(function(S) S.Inset(outcomesInset) end)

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
dialog.UseLabel = Dialogs.AddLabel(dialog, L["Use"], USE_Y)
dialog.Hunter = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
Dialogs.Place(dialog.Hunter, dialog, USE_Y)
dialog.Hunter:SetText(L["Hunter, by their class"])
dialog.Tank = Dialogs.CreateCheckbox(dialog, L["Tank"], dialog, "TOPLEFT", Dialogs.CONTROL_LEFT, USE_Y)
dialog.Tank:SetScript("OnClick", function(self)
    state.tank, state.edited = self:GetChecked(), false
    dialog:Refresh()
end)
dialog.OffHand = Dialogs.CreateCheckbox(dialog, L["Off-hand"], dialog, "TOPLEFT", Dialogs.CONTROL_LEFT + 110, USE_Y)
dialog.OffHand:SetScript("OnClick", function(self)
    state.offHand, state.edited = self:GetChecked(), false
    dialog:Refresh()
end)

dialog.GPLabel = Dialogs.AddLabel(dialog, L["GP"], GP_Y)
dialog.GP = Dialogs.CreateInput(dialog, 70, GP_LETTERS, true)
Dialogs.PlaceInput(dialog.GP, dialog, GP_Y)
dialog.GP:SetScript("OnTextChanged", function(self, userInput)
    if not userInput then return end
    state.gp, state.edited = tonumber(self:GetText()), true
    dialog:Refresh()
end)
dialog.GPSource = dialog:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
dialog.GPSource:SetPoint("LEFT", dialog.GP, "RIGHT", 10, 0)
dialog.ResetGP = Lists.CreateButton(dialog, L["Reset"])
dialog.ResetGP:SetPoint("LEFT", dialog.GPSource, "RIGHT", 10, 0)
dialog.ResetGP:SetScript("OnClick", function()
    state.edited = false
    dialog:Refresh()
end)

-- The line the group will read.
dialog.Preview = dialog:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
dialog.Preview:SetPoint("LEFT", dialog, "TOPLEFT", Dialogs.SIDE, PREVIEW_Y)
dialog.Preview:SetPoint("RIGHT", dialog, "TOPRIGHT", -Dialogs.SIDE, PREVIEW_Y)
dialog.Preview:SetJustifyH("LEFT")
dialog.Preview:SetWordWrap(false)

-- Last award -------------------------------------------------------------------------------------

dialog.UndoButton = Dialogs.CreateButton(dialog, L["Undo last award"])
dialog.UndoButton:SetPoint("RIGHT", dialog, "TOPRIGHT", -Dialogs.SIDE, LAST_Y)
dialog.LastAward = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
dialog.LastAward:SetPoint("LEFT", dialog, "TOPLEFT", Dialogs.SIDE, LAST_Y)
dialog.LastAward:SetPoint("RIGHT", dialog.UndoButton, "LEFT", -10, 0)
dialog.LastAward:SetJustifyH("LEFT")
dialog.LastAward:SetWordWrap(false)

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

---The uses of the item's slot that change its price, as a set.
---@param slot string?
---@return table<Prorata.Use, true>
local function slotUses(slot)
    local uses = {}
    if slot then
        for _, use in ipairs(Prices.Uses(slot)) do uses[use] = true end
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

---How the winner uses the item, among the uses that change its price: hunter by class, then tank, then off-hand.
---@param guild Prorata.Guild
---@param slot string?
---@return Prorata.Use?
local function chosenUse(guild, slot)
    if NO_GP[state.outcome] then return nil end
    local uses = slotUses(slot)
    if uses.hunter and winnerIsHunter(guild) then return "hunter" end
    if uses.tank and state.tank then return "tank" end
    if uses.offHand and state.offHand then return "offHand" end
end

---@class Prorata.PendingAward
---@field item string
---@field players string[]
---@field outcome Prorata.Outcome
---@field use Prorata.Use?
---@field amount number?

---The award as chat says it: "[item] to Name (need, tank, 273 GP)".
---@param guild Prorata.Guild
---@param award Prorata.PendingAward|Prorata.Entry
---@return string
local function awardText(guild, award)
    local detail = OUTCOME_TEXTS[award.outcome]
    if award.use then detail = ("%s, %s"):format(detail, USE_TEXTS[award.use]) end
    if award.amount then detail = L["%s, %s GP"]:format(detail, math.floor(award.amount + 0.5)) end
    return L["%s to %s (%s)"]:format(award.item, ns.Characters.Name(guild, award.players[1]), detail)
end

---The award the dialog would write, or nil while something is missing.
---@param guild Prorata.Guild
---@return Prorata.PendingAward?
local function pending(guild)
    if not state.roster or not state.link or not state.winner then return nil end
    if not NO_GP[state.outcome] and not state.gp then return nil end
    local item = Current.Item(state.link)
    local use = chosenUse(guild, item and item.slot)
    local _, set = Current.Price(guild, state.link, use)
    -- A price set by hand, or typed, is the same whatever the use.
    if set or state.edited then use = nil end
    return { item = state.link, players = { state.winner }, outcome = state.outcome, use = use,
        amount = not NO_GP[state.outcome] and state.gp or nil }
end

---Says it in raid or party chat; nothing alone.
---@param text string
local function announce(text)
    if not IsInGroup() then return end
    C_ChatInfo.SendChatMessage("Prorata: " .. text, IsInRaid() and "RAID" or "PARTY")
end

dialog.AwardButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    local award = pending(guild)
    if not award or not state.roster then return end
    local id = ns.Ledger.Award(guild, state.roster, award.players[1], award.item, award.outcome, award.amount,
        Current.Now(), Current.Player(), { use = award.use, session = sessionOf(guild, state.roster) })
    if not id then return end
    local text = awardText(guild, guild.entries[id])
    ns.Print(text)
    announce(text)
    -- Ready for the next item.
    state.link, state.winner, state.edited, state.outcome = nil, nil, false, "need"
    state.tank, state.offHand = false, false
    dialog.LinkInput:SetText("")
    nameInput:SetText("")
    ns.Changed()
end)

dialog.UndoButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    local last = state.roster and ns.Ledger.LastAward(guild, state.roster, Current.Player())
    if not last then return end
    ns.Ledger.Revert(guild, last, Current.Now(), Current.Player())
    local text = L["Award undone: %s"]:format(awardText(guild, guild.entries[last]))
    ns.Print(text)
    announce(text)
    ns.Changed()
end)

-- Refresh ----------------------------------------------------------------------------------------

---Shows the roster, the item, the winner, the outcomes with their GP, the use, the GP and the last award.
function dialog:Refresh()
    local guild = Current.Guild()
    if state.roster and (not guild.rosters[state.roster] or guild.rosters[state.roster].archived) then
        state.roster = nil
    end
    local roster = state.roster and guild.rosters[state.roster]
    self.Roster:GenerateMenu()
    self.FromGroup:GenerateMenu()
    local session = sessionOf(guild, state.roster)
    self.RosterHint:SetText(not session and ""
        or session == ns.Sessions.OpenBy(guild, Current.Player()) and L["your session's roster"]
        or L["in an open session"])

    -- The item.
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
        standing = b and L["EP %d · GP %d · priority %.2f"]:format(b.ep, b.gp,
            ns.Standings.Priority(b.ep, b.gp, roster.settings.baseGP)) or L["Not in this roster's ledger yet."]
    elseif nameInput:GetText() ~= "" then
        standing = L["No player of the group or of this roster with this name."]
    end
    self.Standing:SetText(standing)

    -- The use, for the items whose price it changes; not for a price set by hand, nor without GP.
    local noGP = NO_GP[state.outcome]
    local _, setPrice = Current.Price(guild, state.link)
    local uses = (item and not setPrice and not noGP) and slotUses(item.slot) or {}
    local hunter = uses.hunter == true and winnerIsHunter(guild)
    self.Hunter:SetShown(hunter)
    self.Tank:SetShown(uses.tank == true and not hunter)
    self.OffHand:SetShown(uses.offHand == true and not hunter)
    self.Tank:SetChecked(state.tank)
    self.OffHand:SetChecked(state.offHand)
    self.UseLabel:SetShown(hunter or uses.tank or uses.offHand or false)

    -- Each outcome's share and GP, for the use.
    local settings = Prices.Settings(guild)
    local use = chosenUse(guild, item and item.slot)
    local price
    price, setPrice = Current.Price(guild, state.link, use)
    for _, outcome in ipairs(OUTCOMES) do
        local row = self.OutcomeRows[outcome.key]
        row.Selected:SetShown(state.outcome == outcome.key)
        if NO_GP[outcome.key] then
            row.share:SetText("–")
            row.gp:SetText(L["No GP"])
        else
            local percent = outcome.key == "need" and 100
                or outcome.key == "offSpec" and settings.offSpecPercent or settings.greedPercent
            row.share:SetText(("%s%%"):format(percent))
            row.gp:SetText(price and L["%s GP"]:format(math.floor(Prices.ForOutcome(settings, price, outcome.key) + 0.5))
                or "–")
        end
    end

    -- The GP: the price for the outcome and the use, unless typed.
    for _, region in ipairs({ self.GPLabel, self.GP, self.GPSource }) do region:SetShown(not noGP) end
    if not state.edited then
        state.gp = price and math.floor(Prices.ForOutcome(settings, price, state.outcome) + 0.5) or nil
        self.GP:SetText(state.gp and tostring(state.gp) or "")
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

    -- The line the group will read.
    local award = pending(guild)
    if award and IsInGroup() then
        self.Preview:SetText(L["Group chat: %s"]:format("Prorata: " .. awardText(guild, award)))
    elseif award then
        self.Preview:SetText(L["Not in a group: no chat line."])
    else
        self.Preview:SetText("")
    end

    -- The last award, to undo.
    local last = state.roster and ns.Ledger.LastAward(guild, state.roster, Current.Player())
    if last then
        local entry = guild.entries[last]
        self.LastAward:SetText(L["Your last award, at %s: %s"]:format(date("%H:%M", entry.time), awardText(guild, entry)))
    else
        self.LastAward:SetText(L["No award of yours in this roster yet."])
    end
    self.UndoButton:SetEnabled(last ~= nil)

    self.AwardButton:SetEnabled(award ~= nil)
    if not state.roster then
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

---Opens the dialog, on an item and an outcome when given, in the roster given, else your session's, else the chosen one.
---@param link string?
---@param outcome Prorata.Outcome? need by default
---@param roster string?
function Award.Open(link, outcome, roster)
    state.roster = roster or Current.AwardRoster(Current.Guild())
    state.link, state.winner, state.edited, state.outcome = link, nil, false, outcome or "need"
    state.tank, state.offHand = false, false
    dialog.LinkInput:SetText(link or "")
    nameInput:SetText("")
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
