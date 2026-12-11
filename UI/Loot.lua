local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Lists = ns.Lists
local Dialogs = ns.Dialogs
local Current = ns.Current
local Prices = ns.Prices
local Loot = ns.Loot

-- The loot window: the items to award, from the game's loot window or shift-clicked, and for the one chosen, its
-- candidates ranked by response, priority and roll. The master looter awards it to the first, or to the disenchanter,
-- the bank or another player of the group.
---@class Prorata.LootWindow
local LootWindow = {}
ns.LootWindow = LootWindow

local WIDTH, HEIGHT = 960, 540
local LEFT_WIDTH = 330
local ITEM_ROW_HEIGHT = 36
local ITEM_ICON_SIZE = 28
local ROW_HEIGHT = 20
local SCROLL_BAR_WIDTH = 16
local GP_LETTERS = 5
local TOP_Y = -44
local LIST_TOP = -76
-- The right side: the chosen item's candidates, the award.
local RIGHT_LEFT = Dialogs.SIDE + LEFT_WIDTH + 24
-- The line between the two sides, halfway between the item list's right edge and the candidates' left edge.
local DIVIDER_X = Dialogs.SIDE + LEFT_WIDTH + 12
local AWARD_Y = 54

local RESPONSE_TEXTS = { need = L["Need"], offSpec = L["Off-spec"], greed = L["Greed"], pass = L["Pass"] }
local RESPONSES = { "need", "offSpec", "greed", "pass" }
local WINNING = { "need", "offSpec", "greed" }
local USE_LABELS = { hunter = L["Hunter"], tank = L["Tank"], offHand = L["Off-hand"] }
local USE_TEXTS = { hunter = L["hunter"], tank = L["tank"], offHand = L["off-hand"] }

---An item to award.
---@class Prorata.LootItem
---@field link string
---@field key string where it came from, so that looting the same body again doesn't add it twice
---@field candidates Prorata.Candidate[]
---@field entry string? its award in the ledger

---@type Prorata.LootItem[]
local items = {}
---@type Prorata.LootItem?
local selected
---@type string? the candidate chosen, by GUID; the first one by default
local chosen
---@type string? the roster the items go to
local roster
---@type { gp: number?, edited: boolean } the GP for the chosen candidate, typed or not
local award = { edited = false }
---@type { disenchant: string?, bank: string? } who gets disenchant and bank outside a session, until logout
local recipientsOutside = {}

---Who gets disenchant and bank: kept with the roster's session, else until logout.
---@param guild Prorata.Guild
---@return { disenchant: string?, bank: string? }
local function recipients(guild)
    local session = Current.SessionOf(guild, roster)
    if not session then return recipientsOutside end
    local data = guild.sessions[session]
    data.recipients = data.recipients or {}
    return data.recipients
end

---The item's award, when written and not undone.
---@param guild Prorata.Guild
---@param item Prorata.LootItem
---@return Prorata.Entry?
local function awardOf(guild, item)
    local entry = item.entry and guild.entries[item.entry]
    if not entry then return nil end
    if ns.Ledger.RevertedSet(guild, entry.roster)[item.entry] then
        item.entry = nil
        return nil
    end
    return entry
end

---The group's member, by GUID.
---@param guid string
---@return Prorata.GroupMember?
local function groupMember(guid)
    for _, member in ipairs(Current.GroupMembers()) do
        if member.guid == guid then return member end
    end
end

local window = Dialogs.Create("ProrataLootWindow", L["Loot"], WIDTH, HEIGHT)

-- Roster -----------------------------------------------------------------------------------------

Dialogs.AddLabel(window, L["Roster"], TOP_Y)
window.Roster = Dialogs.CreateDropdown(window, 200)
Dialogs.Place(window.Roster, window, TOP_Y)
window.Roster:SetDefaultText(L["No roster chosen"])
window.Roster:SetupMenu(function(_, root)
    local guild = Current.Guild()
    for _, id in ipairs(ns.Rosters.List(guild)) do
        root:CreateRadio(guild.rosters[id].name, function() return roster == id end, function()
            roster, award.edited = id, false
            window:Refresh()
        end)
    end
end)
-- While your session is open: its roster, which can't be changed.
window.Session = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
window.Session:SetPoint("LEFT", window.Roster, "RIGHT", 10, 0)
window.Threshold = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
window.Threshold:SetPoint("RIGHT", window, "TOPRIGHT", -Dialogs.SIDE, TOP_Y)
window.Threshold:SetJustifyH("RIGHT")

-- Items ------------------------------------------------------------------------------------------

---Chooses an item, and its first candidate.
---@param item Prorata.LootItem?
local function selectItem(item)
    selected, chosen, award.edited = item, nil, false
    window:Refresh()
end

---Adds an item, unless already there; chooses it when none is.
---@param link string
---@param key string
---@return boolean added
local function addItem(link, key)
    for _, item in ipairs(items) do
        if item.key == key then return false end
    end
    local item = { link = link, key = key, candidates = {} }
    items[#items + 1] = item
    if not selected or awardOf(Current.Guild(), selected) then selected, chosen, award.edited = item, nil, false end
    return true
end

---@param item Prorata.LootItem
local function removeItem(item)
    for i, other in ipairs(items) do
        if other == item then
            table.remove(items, i)
            break
        end
    end
    if selected == item then selected, chosen = items[1], nil end
    window:Refresh()
end

window.ItemsLabel = Dialogs.AddLabel(window, "", LIST_TOP)

local itemsInset = CreateFrame("Frame", nil, window, "InsetFrameTemplate")
itemsInset:SetPoint("TOPLEFT", Dialogs.SIDE - 4, LIST_TOP - 14)
itemsInset:SetPoint("BOTTOMLEFT", Dialogs.SIDE - 4, AWARD_Y + 16)
itemsInset:SetWidth(LEFT_WIDTH + 8)

local itemsBox = CreateFrame("Frame", nil, itemsInset, "WowScrollBoxList")
itemsBox:SetPoint("TOPLEFT", 4, -4)
itemsBox:SetPoint("BOTTOMRIGHT", -4 - SCROLL_BAR_WIDTH, 4)
local itemsBar = CreateFrame("EventFrame", nil, itemsInset, "MinimalScrollBar")
itemsBar:SetPoint("TOPLEFT", itemsBox, "TOPRIGHT", 6, 0)
itemsBar:SetPoint("BOTTOMLEFT", itemsBox, "BOTTOMRIGHT", 6, 0)
ns.Skin.Apply(function(S)
    S.Inset(itemsInset)
    S.ScrollBar(itemsBar)
end)

window.NoItems = itemsInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
window.NoItems:SetPoint("CENTER")
window.NoItems:SetWidth(LEFT_WIDTH - 40)
window.NoItems:SetText(L["No item yet: loot one, or shift-click one into the field below."])

---@class Prorata.LootItemRow: Button
---@field item Prorata.LootItem
---@field Icon Texture
---@field Link FontString
---@field Detail FontString
---@field Status FontString
---@field Selected Texture

---@param row Prorata.LootItemRow
---@param item Prorata.LootItem
local function initItemRow(row, item)
    if not row.Icon then
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.Selected = Lists.CreateRowHighlight(row)
        -- Softer than in the lists: the rows are tall, and their second line small.
        row.Selected:SetAlpha(0.6)
        row.Icon = row:CreateTexture(nil, "ARTWORK")
        row.Icon:SetSize(ITEM_ICON_SIZE, ITEM_ICON_SIZE)
        row.Icon:SetPoint("LEFT", 4, 0)
        row.Link = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.Link:SetPoint("TOPLEFT", row.Icon, "TOPRIGHT", 6, 0)
        row.Link:SetPoint("RIGHT", -4, 0)
        row.Link:SetJustifyH("LEFT")
        row.Link:SetWordWrap(false)
        row.Detail = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.Detail:SetTextColor(0.8, 0.8, 0.8)
        -- The second line and the status, on the icon's bottom edge.
        row.Status = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.Status:SetPoint("BOTTOMRIGHT", -4, (ITEM_ROW_HEIGHT - ITEM_ICON_SIZE) / 2)
        row.Status:SetWordWrap(false)
        row.Detail:SetPoint("BOTTOMLEFT", row.Icon, "BOTTOMRIGHT", 6, 0)
        row.Detail:SetPoint("BOTTOMRIGHT", row.Status, "BOTTOMLEFT", -6, 0)
        row.Detail:SetJustifyH("LEFT")
        row.Detail:SetWordWrap(false)
        row:SetScript("OnClick", function(self, button)
            if button == "RightButton" then
                MenuUtil.CreateContextMenu(self, function(_, root)
                    root:CreateButton(L["Remove from the list"], function() removeItem(self.item) end)
                end)
            else
                selectItem(self.item)
            end
        end)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(self.item.link)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Click: choose. Right-click: remove from the list."], 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
    row.item = item
    local guild = Current.Guild()
    local _, _, quality, _, _, _, _, _, equipLoc, texture = C_Item.GetItemInfo(item.link)
    row.Icon:SetTexture(texture or C_Item.GetItemIconByID(Current.ItemID(item.link) or 0))
    row.Link:SetText(item.link)
    local parts = {}
    if quality then parts[#parts + 1] = _G["ITEM_QUALITY" .. quality .. "_DESC"] end
    if equipLoc and equipLoc ~= "" and _G[equipLoc] then parts[#parts + 1] = _G[equipLoc] end
    local price = Current.Price(guild, item.link)
    if price then parts[#parts + 1] = L["%s GP"]:format(price) end
    row.Detail:SetText(table.concat(parts, " · "))
    local entry = awardOf(guild, item)
    if entry then
        row.Status:SetText(GREEN_FONT_COLOR:WrapTextInColorCode(ns.Characters.Name(guild, entry.players[1])))
    else
        row.Status:SetText("")
    end
    row:SetAlpha(entry and 0.6 or 1)
    row.Selected:SetShown(item == selected)
end

local itemsView = CreateScrollBoxListLinearView()
itemsView:SetElementExtent(ITEM_ROW_HEIGHT)
itemsView:SetElementInitializer("Button", initItemRow)
ScrollUtil.InitScrollBoxListWithScrollBar(itemsBox, itemsBar, itemsView)

-- A link shift-clicked or dropped here goes in the list.
window.LinkInput = CreateFrame("EditBox", nil, window, "InputBoxInstructionsTemplate")
window.LinkInput:SetSize(LEFT_WIDTH - 6, Dialogs.ROW_HEIGHT)
window.LinkInput:SetPoint("LEFT", window, "BOTTOMLEFT", Dialogs.SIDE + 6, AWARD_Y)
window.LinkInput:SetAutoFocus(false)
window.LinkInput.Instructions:SetText(L["Shift-click an item, or type its ID and Enter"])
window.LinkInput:SetScript("OnEscapePressed", window.LinkInput.ClearFocus)

---Adds an item given by hand; the field keeps the focus, for the next one.
---@param link string?
local function addByHand(link)
    if not link then return end
    window.LinkInput:SetText("")
    addItem(link, "hand:" .. GetTime() .. ":" .. link)
    window:Refresh()
end

-- An item ID typed: the item, once loaded, and the field ready for the next one; Enter on an empty field leaves it.
window.LinkInput:SetScript("OnEnterPressed", function(self)
    if not Dialogs.LoadItemByID(self:GetText(), addByHand) then self:ClearFocus() end
end)

window.LinkInput:HookScript("OnTextChanged", function(self, userInput)
    if userInput then addByHand(self:GetText():match("|c.-|Hitem:.-|h|r")) end
end)
local function receiveDrag()
    local kind, _, link = GetCursorInfo()
    if kind == "item" and link then
        ClearCursor()
        addByHand(link)
    end
end
window.LinkInput:SetScript("OnReceiveDrag", receiveDrag)
window.LinkInput:SetScript("OnMouseUp", function()
    if GetCursorInfo() then receiveDrag() end
end)
ns.Skin.Apply(function(S)
    S.EditBox(window.LinkInput)
    window.LinkInput:SetPoint("LEFT", window, "BOTTOMLEFT", Dialogs.SIDE, AWARD_Y)
end)

-- Shift-clicking an item, the field having the focus, adds it.
local function insertLink(text)
    if window:IsShown() and window.LinkInput:HasFocus() and type(text) == "string" and text:find("|Hitem:", 1, true) then
        addByHand(text)
    end
end
if ChatFrameUtil and ChatFrameUtil.InsertLink then
    hooksecurefunc(ChatFrameUtil, "InsertLink", insertLink)
elseif ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", insertLink)
end

-- The line between the item list and the chosen item.
window.Divider = window:CreateTexture(nil, "ARTWORK")
window.Divider:SetColorTexture(1, 1, 1, 0.15)
window.Divider:SetWidth(1)
window.Divider:SetPoint("TOP", window, "TOPLEFT", DIVIDER_X, LIST_TOP + 10)
window.Divider:SetPoint("BOTTOM", window, "BOTTOMLEFT", DIVIDER_X, AWARD_Y - 16)

-- Candidates -------------------------------------------------------------------------------------

-- From right to left.
local COLUMNS = {
    { key = "note", width = 170, label = L["Note"] },
    { key = "roll", width = 50, label = L["Roll"], justify = "CENTER" },
    { key = "priority", width = 70, label = L["Priority"], justify = "RIGHT" },
    { key = "use", width = 80, label = L["Use"] },
    { key = "response", width = 90, label = L["Response"] },
}
local columnsWidth = Lists.LayOut(COLUMNS)
local columnByKey = {}
for _, column in ipairs(COLUMNS) do columnByKey[column.key] = column end
local RANK_WIDTH = 20

---@param item Prorata.LootItem
---@param guid string
---@return Prorata.Candidate?
local function candidateOf(item, guid)
    for _, candidate in ipairs(item.candidates) do
        if candidate.guid == guid then return candidate end
    end
end

---Adds a player to the chosen item's candidates, as a tank when that's their group role, or changes their response.
---@param guid string
---@param response Prorata.Response?
local function setResponse(guid, response)
    if not selected then return end
    local candidate = candidateOf(selected, guid)
    if candidate then
        candidate.response = response
    else
        local member = groupMember(guid)
        selected.candidates[#selected.candidates + 1] = { guid = guid, response = response, roll = Loot.Roll(),
            tank = member ~= nil and member.tank, offHand = false }
    end
    award.edited = false
    window:Refresh()
end

---Changes how a candidate asks for the item: as a tank, in the off-hand.
---@param guid string
---@param key "tank"|"offHand"
---@param value boolean
local function setAsked(guid, key, value)
    local candidate = selected and candidateOf(selected, guid)
    if not candidate then return end
    candidate[key] = value
    award.edited = false
    window:Refresh()
end

---The use that changes the item's price for a player: hunter by class, else tank, else off-hand, as asked; nil for an
---item with a price set by hand.
---@param guild Prorata.Guild
---@param link string
---@param guid string
---@param tank boolean?
---@param offHand boolean?
---@return Prorata.Use?
local function useOf(guild, link, guid, tank, offHand)
    local item = Current.Item(link)
    local _, set = Current.Price(guild, link)
    if not item or set then return nil end
    local character = guild.characters[guid]
    return Loot.UseOf(item.slot, character and character.class, tank, offHand)
end

---The uses of the item's slot asked by hand (tank, off-hand), for a player who isn't a hunter on it; none for an item
---with a price set by hand.
---@param guild Prorata.Guild
---@param link string
---@param guid string
---@return { tank: boolean?, offHand: boolean? }
local function askable(guild, link, guid)
    local item = Current.Item(link)
    local _, set = Current.Price(guild, link)
    if not item or set or useOf(guild, link, guid) == "hunter" then return {} end
    local uses = {}
    for _, use in ipairs(Prices.Uses(item.slot)) do uses[use] = true end
    return { tank = uses.tank, offHand = uses.offHand }
end

---@param guid string
local function removeCandidate(guid)
    if not selected then return end
    for i, candidate in ipairs(selected.candidates) do
        if candidate.guid == guid then
            table.remove(selected.candidates, i)
            break
        end
    end
    if chosen == guid then chosen = nil end
    window:Refresh()
end

---Chooses the candidate the award goes to; the GP follows.
---@param guid string?
local function choose(guid)
    chosen, award.edited = guid, false
    window:Refresh()
end

---@class Prorata.CandidateRow: Prorata.NamedRow, Button
---@field entry Prorata.RankedCandidate
---@field Rank FontString
---@field Selected Texture
---@field response FontString
---@field use FontString
---@field priority FontString
---@field roll FontString
---@field note FontString

---@param row Prorata.CandidateRow
---@param entry Prorata.RankedCandidate
local function initCandidateRow(row, entry)
    local guild = Current.Guild()
    if not row.Name then
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.Selected = Lists.CreateRowHighlight(row)
        row.Rank = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.Rank:SetPoint("LEFT", 4, 0)
        row.Rank:SetWidth(RANK_WIDTH - 4)
        row.Rank:SetJustifyH("RIGHT")
        Lists.CreateNameRegions(row, RANK_WIDTH + 4, columnsWidth)
        for _, key in ipairs({ "response", "use", "priority", "roll", "note" }) do
            row[key] = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Lists.Place(row[key], row, columnByKey[key])
            row[key]:SetWordWrap(false)
        end
        row:SetScript("OnClick", function(self, button)
            local guid = self.entry.guid
            if button == "RightButton" then
                MenuUtil.CreateContextMenu(self, function(_, root)
                    for _, response in ipairs(RESPONSES) do
                        root:CreateRadio(RESPONSE_TEXTS[response], function()
                            local candidate = selected and candidateOf(selected, guid)
                            return candidate ~= nil and candidate.response == response
                        end, function() setResponse(guid, response) end)
                    end
                    -- How they ask for it, when it changes its price.
                    local asks = selected and askable(Current.Guild(), selected.link, guid) or {}
                    if asks.tank or asks.offHand then root:CreateDivider() end
                    for _, key in ipairs({ "tank", "offHand" }) do
                        if asks[key] then
                            root:CreateCheckbox(key == "tank" and L["As a tank"] or L["In the off-hand"], function()
                                local candidate = selected and candidateOf(selected, guid)
                                return candidate ~= nil and candidate[key] == true
                            end, function()
                                local candidate = selected and candidateOf(selected, guid)
                                if candidate then setAsked(guid, key, not candidate[key]) end
                            end)
                        end
                    end
                    root:CreateDivider()
                    root:CreateButton(L["Remove from the candidates"], function() removeCandidate(guid) end)
                end)
            elseif Loot.CanWin(self.entry.response) then
                choose(guid)
            end
        end)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Click: award to this player. Right-click: their response, and how they use it."],
                1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
    row.entry = entry
    local class = Lists.ClassOf(guild, entry.guid)
    row.Rank:SetText(entry.rank and tostring(entry.rank) or "–")
    Lists.SetClassIcon(row.ClassIcon, class)
    row.Name:SetText(Lists.ClassColoredName(ns.Characters.Name(guild, entry.guid), class))
    row.response:SetText(entry.response and RESPONSE_TEXTS[entry.response] or L["No answer"])
    local use = selected and useOf(guild, selected.link, entry.guid, entry.tank, entry.offHand)
    row.use:SetText(use and USE_LABELS[use] or "")
    row.priority:SetText(("%.2f"):format(entry.priority))
    row.roll:SetText(tostring(entry.roll))
    local notes = {}
    if entry.tie == "won" then notes[#notes + 1] = L["Tie, won the roll"] end
    if entry.tie == "lost" then notes[#notes + 1] = L["Tie, lost the roll"] end
    if entry.belowMinEP then notes[#notes + 1] = L["Below min EP"] end
    if not entry.member then notes[#notes + 1] = L["Guest"] end
    row.note:SetText(table.concat(notes, ", "))
    row:SetAlpha((entry.rank and not entry.belowMinEP) and 1 or 0.6)
    row.Selected:SetShown(entry.guid == chosen)
end

local candidatesInset, _, candidatesBox = Lists.CreateList(window, RANK_WIDTH + 4 + Lists.CLASS_ICON_SIZE + 6,
    COLUMNS, ROW_HEIGHT, "Button", initCandidateRow)
-- Level with the item list.
candidatesInset:SetPoint("TOPLEFT", itemsInset, "TOPRIGHT", RIGHT_LEFT - (Dialogs.SIDE + LEFT_WIDTH + 4) - 4, 0)
candidatesInset:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -Dialogs.SIDE + 4, AWARD_Y + 16)

window.NoCandidates = candidatesInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
window.NoCandidates:SetPoint("CENTER")
window.NoCandidates:SetWidth(WIDTH - RIGHT_LEFT - 80)

-- Add a player -----------------------------------------------------------------------------------

window.AddPlayer = Dialogs.CreateDropdown(window, 200)
-- Above the candidates, on the item list's label line.
window.AddPlayer:SetPoint("LEFT", window, "TOPLEFT", RIGHT_LEFT, LIST_TOP)
window.AddPlayer:SetDefaultText(L["Add a player of the group"])
-- The group's players not yet candidates, each with the responses.
window.AddPlayer:SetupMenu(function(_, root)
    if not selected then return end
    local any = false
    for _, member in ipairs(Current.GroupMembers()) do
        if not candidateOf(selected, member.guid) then
            any = true
            local player = root:CreateButton(Lists.ClassColoredName(member.name, member.class))
            for _, response in ipairs(RESPONSES) do
                player:CreateButton(RESPONSE_TEXTS[response], function()
                    Current.Record(Current.Guild(), { member })
                    setResponse(member.guid, response)
                end)
            end
        end
    end
    if not any then root:CreateTitle(L["Everyone in the group is a candidate."]) end
end)

-- The award --------------------------------------------------------------------------------------

window.GPLabel = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
window.GPLabel:SetPoint("LEFT", window, "BOTTOMLEFT", RIGHT_LEFT, AWARD_Y)
window.GPLabel:SetText(L["GP"])
window.GP = Dialogs.CreateInput(window, 60, GP_LETTERS, true)
local function placeGP(inset)
    window.GP:ClearAllPoints()
    window.GP:SetPoint("LEFT", window.GPLabel, "RIGHT", 10 + inset, 0)
end
placeGP(6)
ns.Skin.Apply(function() placeGP(0) end)
window.GP:SetScript("OnTextChanged", function(self, userInput)
    if not userInput then return end
    award.gp, award.edited = tonumber(self:GetText()), true
    window:Refresh()
end)

window.AwardButton = Dialogs.CreateButton(window, L["Award"])
window.AwardButton:SetPoint("LEFT", window.GP, "RIGHT", 10, 0)

window.Others = Dialogs.CreateDropdown(window, 170)
window.Others:SetPoint("LEFT", window.AwardButton, "RIGHT", 8, 0)
window.Others:SetDefaultText(L["Other award"])

-- Your last award in the roster, from this window or elsewhere: its undo; the item comes back without a winner.
window.LastAward = Dialogs.CreateLastAward(window)
window.LastAward.UndoButton:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE, Dialogs.BOTTOM)
window.LastAward:SetPoint("LEFT", window, "BOTTOMLEFT", RIGHT_LEFT, Dialogs.BOTTOM + 11)
window.LastAward.UndoButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    local undone = Dialogs.UndoLastAward(guild, roster)
    if not undone then return end
    for _, item in ipairs(items) do
        if item.entry == undone then
            selected, chosen, award.edited = item, nil, false
            break
        end
    end
    ns.Changed()
end)

-- Below the item list, on two lines.
window.Status = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
window.Status:SetPoint("LEFT", window, "BOTTOMLEFT", Dialogs.SIDE, Dialogs.BOTTOM + 11)
window.Status:SetPoint("RIGHT", window, "BOTTOMLEFT", DIVIDER_X - 8, Dialogs.BOTTOM + 11)
window.Status:SetHeight(28)
window.Status:SetJustifyH("LEFT")
window.Status:SetMaxLines(2)

---The GP for an outcome and a use, rounded; nil without a price.
---@param guild Prorata.Guild
---@param link string
---@param outcome Prorata.Outcome
---@param use Prorata.Use?
---@return number? gp
---@return boolean? set a price set by hand, the same whatever the use
local function gpFor(guild, link, outcome, use)
    local price, set = Current.Price(guild, link, use)
    if not price then return nil end
    return math.floor(Prices.ForOutcome(Prices.Settings(guild), price, outcome) + 0.5), set
end

---Awards the chosen item, says it, and goes on to the next item without a winner.
---@param guid string
---@param outcome Prorata.Outcome
---@param amount number? nil for disenchant and bank
---@param use Prorata.Use?
local function awardItem(guid, outcome, amount, use)
    local guild = Current.Guild()
    local item = selected
    if not item or not roster then return end
    local candidate = candidateOf(item, guid)
    local id = ns.Ledger.Award(guild, roster, guid, item.link, outcome, amount, Current.Now(), Current.Player(),
        { use = use, session = Current.SessionOf(guild, roster), roll = candidate and candidate.roll })
    if not id then return end
    item.entry = id
    local text = Dialogs.AwardText(guild, guild.entries[id])
    ns.Print(text)
    Dialogs.Announce(text)
    selected, chosen, award.edited = nil, nil, false
    for _, other in ipairs(items) do
        if not awardOf(guild, other) then
            selected = other
            break
        end
    end
    ns.Changed()
end

window.AwardButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    local candidate = selected and chosen and candidateOf(selected, chosen)
    if not candidate or not Loot.CanWin(candidate.response) or not award.gp then return end
    ---@cast selected Prorata.LootItem
    local use = useOf(guild, selected.link, candidate.guid, candidate.tank, candidate.offHand)
    -- A GP typed is the same whatever the use.
    if award.edited then use = nil end
    awardItem(candidate.guid, candidate.response --[[@as Prorata.Outcome]], award.gp, use)
end)

-- Disenchant and bank to their players, chosen the first time; or the item to another player of the group.
window.Others:SetupMenu(function(_, root)
    local guild = Current.Guild()
    if not selected or awardOf(guild, selected) or not roster then return end
    local members = Current.GroupMembers()
    for _, outcome in ipairs({ "disenchant", "bank" }) do
        local label = outcome == "disenchant" and L["Disenchant"] or L["Bank"]
        local recipient = recipients(guild)[outcome]
        local function giveTo(member)
            Current.Record(guild, { member })
            recipients(guild)[outcome] = member.guid
            awardItem(member.guid, outcome --[[@as Prorata.Outcome]])
        end
        if recipient then
            root:CreateButton(L["%s: %s, no GP"]:format(label, ns.Characters.Name(guild, recipient)), function()
                awardItem(recipient, outcome --[[@as Prorata.Outcome]])
            end)
        end
        local other = root:CreateButton(recipient and L["%s: another player"]:format(label) or label)
        for _, member in ipairs(members) do
            other:CreateButton(Lists.ClassColoredName(member.name, member.class), function() giveTo(member) end)
        end
    end
    root:CreateDivider()
    local another = root:CreateButton(L["Another player of the group"])
    for _, member in ipairs(members) do
        local player = another:CreateButton(Lists.ClassColoredName(member.name, member.class))
        -- Each outcome as they'd ask for it by default (hunter by class, tank by their role), then as a tank or in the
        -- off-hand when that changes the price.
        local asks = askable(guild, selected.link, member.guid)
        local ways = { { tank = member.tank } }
        if asks.tank and not member.tank then ways[#ways + 1] = { tank = true } end
        if asks.offHand then ways[#ways + 1] = { offHand = true } end
        for _, outcome in ipairs(WINNING) do
            local defaultGP
            for i, way in ipairs(ways) do
                local use = useOf(guild, selected.link, member.guid, way.tank, way.offHand)
                local gp = gpFor(guild, selected.link, outcome, use)
                if i == 1 then defaultGP = gp end
                -- Another way only when its GP differs: not for an outcome at 0%.
                if gp and (i == 1 or gp ~= defaultGP) then
                    local text = use and ("%s, %s"):format(RESPONSE_TEXTS[outcome], USE_TEXTS[use])
                        or RESPONSE_TEXTS[outcome]
                    player:CreateButton(L["%s, %s GP"]:format(text, gp), function()
                        Current.Record(guild, { member })
                        awardItem(member.guid, outcome --[[@as Prorata.Outcome]], gp, use)
                    end)
                end
            end
        end
    end
end)

-- Refresh ----------------------------------------------------------------------------------------

---Shows the items, the chosen one's candidates ranked, the GP for the chosen candidate.
function window:Refresh()
    local guild = Current.Guild()
    if roster and (not guild.rosters[roster] or guild.rosters[roster].archived) then roster = nil end
    -- Your open session decides the roster.
    local session = ns.Sessions.OpenBy(guild, Current.Player())
    local sessionRoster = session and guild.sessions[session].roster
    if sessionRoster and roster ~= sessionRoster then roster, award.edited = sessionRoster, false end
    self.Roster:SetEnabled(not sessionRoster)
    self.Session:SetText(sessionRoster and L["Your session is open on %s."]:format(guild.rosters[sessionRoster].name)
        or "")
    self.Roster:GenerateMenu()
    self.Others:GenerateMenu()
    self.AddPlayer:GenerateMenu()
    local threshold = ns.settings.loot.threshold
    self.Threshold:SetText(L["Takes the %s items and better from the game's loot window."]:format(
        _G["ITEM_QUALITY" .. threshold .. "_DESC"] or ""))

    -- The items.
    self.ItemsLabel:SetText(L["Items (%d)"]:format(#items))
    itemsBox:SetDataProvider(CreateDataProvider(items), ScrollBoxConstants.RetainScrollPosition)
    self.NoItems:SetShown(items[1] == nil)

    -- The chosen item and its candidates.
    local item = selected
    local entry = item and awardOf(guild, item)
    local ranked = (item and roster) and Loot.Rank(guild, roster, item.candidates) or {}
    -- The first who can win, by default.
    if chosen and not (item and candidateOf(item, chosen) and Loot.CanWin(candidateOf(item, chosen).response)) then
        chosen = nil
    end
    if not chosen and ranked[1] and ranked[1].rank then chosen = ranked[1].guid end
    candidatesBox:SetDataProvider(CreateDataProvider(ranked), ScrollBoxConstants.RetainScrollPosition)
    self.NoCandidates:SetShown(ranked[1] == nil)
    self.NoCandidates:SetText(not item and L["Choose an item on the left."]
        or not roster and L["Choose the roster."]
        or L["No candidate yet: add the players of the group above, with their response."])
    self.AddPlayer:SetEnabled(item ~= nil and roster ~= nil and not entry)

    -- The GP for the chosen candidate: their response, as they use it.
    local candidate = item and chosen and candidateOf(item, chosen)
    if not award.edited then
        award.gp = nil
        if candidate and item then
            local use = useOf(guild, item.link, candidate.guid, candidate.tank, candidate.offHand)
            award.gp = gpFor(guild, item.link, candidate.response --[[@as Prorata.Outcome]], use)
        end
        self.GP:SetText(award.gp and tostring(award.gp) or "")
    end
    local canAward = candidate ~= nil and not entry and roster ~= nil and award.gp ~= nil
    self.AwardButton:SetText(candidate and L["Award to %s"]:format(ns.Characters.Name(guild, candidate.guid))
        or L["Award"])
    Dialogs.FitButton(self.AwardButton)
    self.AwardButton:SetEnabled(canAward)
    self.GP:SetEnabled(candidate ~= nil and not entry)
    self.Others:SetEnabled(item ~= nil and roster ~= nil and not entry)
    Dialogs.ShowLastAward(self.LastAward, guild, roster)

    if not roster then
        self.Status:SetText(L["Choose the roster."])
    elseif not item then
        self.Status:SetText(items[1] and L["Choose an item on the left."] or "")
    elseif entry then
        self.Status:SetText(L["Awarded: %s"]:format(Dialogs.AwardText(guild, entry)))
    elseif candidate and not award.gp then
        self.Status:SetText(L["No price for this item: type the GP."])
    else
        self.Status:SetText("")
    end
end

-- Opening ----------------------------------------------------------------------------------------

---Opens the window, or closes it.
function LootWindow.Toggle()
    if window:IsShown() then
        window:Hide()
        return
    end
    roster = roster or Current.AwardRoster(Current.Guild())
    window:Show()
    window:Refresh()
end

---Whether this player is the group's master looter.
---@return boolean
local function isMasterLooter()
    if not (C_PartyInfo and C_PartyInfo.GetLootMethod) then return false end
    local method, partyID, raidID = C_PartyInfo.GetLootMethod()
    if method ~= Enum.LootMethod.Masterlooter then return false end
    if IsInRaid() then return raidID ~= nil and UnitIsUnit("raid" .. raidID, "player") end
    return partyID == 0
end

---Takes the game's loot window's items, of the quality set and better.
---@return boolean added
local function takeLoot()
    local threshold, added = ns.settings.loot.threshold, false
    for slot = 1, GetNumLootItems() do
        local _, _, _, _, quality = GetLootSlotInfo(slot)
        local link = GetLootSlotLink(slot)
        if link and quality and quality >= threshold then
            local source = GetLootSourceInfo and GetLootSourceInfo(slot) or ""
            if addItem(link, ("%s:%d:%s"):format(source, slot, link)) then added = true end
        end
    end
    return added
end

ns.OnChange(function()
    if window:IsShown() then window:Refresh() end
end)

-- Looting as master looter opens it; with it open, any looting adds to it.
window:RegisterEvent("LOOT_OPENED")
window:RegisterEvent("GET_ITEM_INFO_RECEIVED")
window:RegisterEvent("GROUP_ROSTER_UPDATE")
window:SetScript("OnEvent", function(self, event)
    if event == "LOOT_OPENED" then
        if not ns.data or not (self:IsShown() or isMasterLooter()) then return end
        if takeLoot() then
            if self:IsShown() then self:Refresh() else LootWindow.Toggle() end
        end
    elseif self:IsShown() then
        self:Refresh()
    end
end)
