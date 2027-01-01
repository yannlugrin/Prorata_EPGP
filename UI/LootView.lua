local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Lists = ns.Lists
local Dialogs = ns.Dialogs
local Current = ns.Current
local Loot = ns.Loot
local Comm = ns.Comm

-- The master looter's loot, as the group's other players see it: the items listed, for the one chosen its candidates
-- ranked with their answers and rolls, and its winner. Read only; it opens by itself when the master looter lists an
-- item, unless the player turned that off (Show the master looter's loot, here and in the Loot settings). The answers
-- show only once closed, so that nobody answers by the others': the master looter then sends the candidates with their
-- rolls and any change made by hand.
---@class Prorata.LootView
local LootView = {}
ns.LootView = LootView

local WIDTH, HEIGHT = 840, 480
local LEFT_WIDTH = 300
local ITEM_ROW_HEIGHT = 36
local ITEM_ICON_SIZE = 28
local ROW_HEIGHT = 20
local SCROLL_BAR_WIDTH = 16
local TOP_Y = -44
local LIST_TOP = -76
local RIGHT_LEFT = Dialogs.SIDE + LEFT_WIDTH + 24
local DIVIDER_X = Dialogs.SIDE + LEFT_WIDTH + 12
local BOTTOM_Y = 44
local RANK_WIDTH = 20

local RESPONSE_TEXTS = { need = L["Need"], offSpec = L["Off-spec"], greed = L["Greed"], pass = L["Pass"] }

---An item of the master looter's list.
---@class Prorata.ViewedItem: Prorata.ViewItem
---@field candidates Prorata.ViewCandidate[]
---@field winner Prorata.ViewWinner?

---@type string? the master looter whose list this is, by GUID
local from
---@type Prorata.ViewedItem[] in the master looter's order
local items = {}
---@type Prorata.ViewedItem?
local selected

local window = Dialogs.Create("ProrataLootView", L["Loot"], WIDTH, HEIGHT)

---@param drop string
---@return Prorata.ViewedItem?
local function itemOf(drop)
    for _, item in ipairs(items) do
        if item.drop == drop then return item end
    end
end

---A player's name and class: the group's member first, else as the guild knows them.
---@param guild Prorata.Guild
---@param guid string
---@return string name
---@return string? class
local function playerOf(guild, guid)
    for _, member in ipairs(Current.GroupMembers()) do
        if member.guid == guid then return member.name, member.class end
    end
    return ns.Characters.Name(guild, guid), Lists.ClassOf(guild, guid)
end

---The roster of an item, when this player's Prorata knows it.
---@param guild Prorata.Guild
---@param item Prorata.ViewedItem?
---@return string?
local function rosterOf(guild, item)
    local id = item and item.roster
    if id and id ~= "" and guild.rosters[id] then return id end
end

---The time left to answer, "0:18".
---@param item Prorata.ViewedItem
---@return string
local function timeLeft(item)
    local left = math.max(0, (item.ends or 0) - GetServerTime())
    return ("%d:%02d"):format(math.floor(math.ceil(left) / 60), math.ceil(left) % 60)
end

---The award, as chat says it: "[item] to Name (need, tank, 273 GP)".
---@param guild Prorata.Guild
---@param item Prorata.ViewedItem
---@return string?
local function awardText(guild, item)
    local winner = item.winner
    if not winner then return nil end
    return Dialogs.AwardText(guild, { item = item.link, players = { winner.guid }, outcome = winner.outcome,
        use = winner.use, amount = winner.gp })
end

-- Top line: the master looter, the roster -------------------------------------------------------

window.From = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
window.From:SetPoint("LEFT", window, "TOPLEFT", Dialogs.SIDE, TOP_Y)
window.Roster = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
window.Roster:SetPoint("RIGHT", window, "TOPRIGHT", -Dialogs.SIDE, TOP_Y)

-- Items ------------------------------------------------------------------------------------------

window.ItemsLabel = Dialogs.AddLabel(window, "", LIST_TOP)

local itemsInset = CreateFrame("Frame", nil, window, "InsetFrameTemplate")
itemsInset:SetPoint("TOPLEFT", Dialogs.SIDE - 4, LIST_TOP - 14)
itemsInset:SetPoint("BOTTOMLEFT", Dialogs.SIDE - 4, BOTTOM_Y + 16)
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

---Where an item is: its winner, its answers open with the time left, closed, or not sent yet.
---@param guild Prorata.Guild
---@param item Prorata.ViewedItem
---@return string
local function itemStatus(guild, item)
    if item.winner then return GREEN_FONT_COLOR:WrapTextInColorCode((playerOf(guild, item.winner.guid))) end
    if item.state == "o" then return NORMAL_FONT_COLOR:WrapTextInColorCode(L["Rolling %s"]:format(timeLeft(item))) end
    if item.state == "c" then return L["Answers closed"] end
    return GRAY_FONT_COLOR:WrapTextInColorCode(L["Not sent"])
end

---@class Prorata.ViewItemRow: Button
---@field item Prorata.ViewedItem
---@field Icon Texture
---@field Link FontString
---@field Detail FontString
---@field Status FontString
---@field Selected Texture

---@param row Prorata.ViewItemRow
---@param item Prorata.ViewedItem
local function initItemRow(row, item)
    if not row.Icon then
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.Selected = Lists.CreateRowHighlight(row)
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
        row.Status = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.Status:SetPoint("BOTTOMRIGHT", -4, (ITEM_ROW_HEIGHT - ITEM_ICON_SIZE) / 2)
        row.Status:SetWordWrap(false)
        row.Detail:SetPoint("BOTTOMLEFT", row.Icon, "BOTTOMRIGHT", 6, 0)
        row.Detail:SetPoint("BOTTOMRIGHT", row.Status, "BOTTOMLEFT", -6, 0)
        row.Detail:SetJustifyH("LEFT")
        row.Detail:SetWordWrap(false)
        row:SetScript("OnClick", function(self)
            selected = self.item
            window:Refresh()
        end)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(self.item.link)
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
    row.Detail:SetText(table.concat(parts, " · "))
    row.Status:SetText(itemStatus(guild, item))
    row:SetAlpha(item.winner and 0.6 or 1)
    row.Selected:SetShown(item == selected)
end

local itemsView = CreateScrollBoxListLinearView()
itemsView:SetElementExtent(ITEM_ROW_HEIGHT)
itemsView:SetElementInitializer("Button", initItemRow)
ScrollUtil.InitScrollBoxListWithScrollBar(itemsBox, itemsBar, itemsView)

window.Divider = window:CreateTexture(nil, "ARTWORK")
window.Divider:SetColorTexture(1, 1, 1, 0.15)
window.Divider:SetWidth(1)
window.Divider:SetPoint("TOP", window, "TOPLEFT", DIVIDER_X, LIST_TOP + 10)
window.Divider:SetPoint("BOTTOM", window, "BOTTOMLEFT", DIVIDER_X, BOTTOM_Y - 16)

-- Candidates -------------------------------------------------------------------------------------

-- From right to left.
local COLUMNS = {
    { key = "note", width = 150, label = L["Note"] },
    { key = "roll", width = 40, label = L["Roll"], justify = "CENTER" },
    { key = "priority", width = 60, label = L["Priority"], justify = "RIGHT" },
    { key = "response", width = 80, label = L["Response"] },
}
local columnsWidth = Lists.LayOut(COLUMNS)
local columnByKey = {}
for _, column in ipairs(COLUMNS) do columnByKey[column.key] = column end

---@class Prorata.ViewCandidateRow: Prorata.NamedRow, Frame
---@field Rank FontString
---@field response FontString
---@field priority FontString
---@field roll FontString
---@field note FontString

---A candidate's response; without one: waiting for it while the answers are open, else no answer. On a random roll,
---need is "Want".
---@param candidate Prorata.ViewCandidate
---@return string
local function responseText(candidate)
    if candidate.random and candidate.response == "need" then return L["Want"] end
    if candidate.response then return RESPONSE_TEXTS[candidate.response] end
    return ""
end

-- On a random roll, the chosen item's candidates who already got it, by GUID: when (Loot.Owners), set by Refresh.
---@type table<string, number>
local owners = {}

---@param row Prorata.ViewCandidateRow
---@param candidate Prorata.ViewCandidate
local function initCandidateRow(row, candidate)
    if not row.Name then
        row.Rank = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.Rank:SetPoint("LEFT", 4, 0)
        row.Rank:SetWidth(RANK_WIDTH - 4)
        row.Rank:SetJustifyH("RIGHT")
        Lists.CreateNameRegions(row, RANK_WIDTH + 4, columnsWidth)
        for _, key in ipairs({ "response", "priority", "roll", "note" }) do
            row[key] = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Lists.Place(row[key], row, columnByKey[key])
            row[key]:SetWordWrap(false)
        end
    end
    local guild = Current.Guild()
    local name, class = playerOf(guild, candidate.guid)
    row.Rank:SetText(candidate.rank and tostring(candidate.rank) or "–")
    Lists.SetClassIcon(row.ClassIcon, class)
    row.Name:SetText(Lists.ClassColoredName(name, class))
    row.response:SetText(responseText(candidate))
    row.priority:SetText(candidate.priority and not candidate.random and ("%.2f"):format(candidate.priority) or "")
    row.roll:SetText(candidate.roll and tostring(candidate.roll) or "")
    local notes = {}
    if candidate.tie == "won" then notes[#notes + 1] = L["Tie, won the roll"] end
    if candidate.tie == "lost" then notes[#notes + 1] = L["Tie, lost the roll"] end
    if candidate.belowMinEP then notes[#notes + 1] = L["Below min EP"] end
    if candidate.guest then notes[#notes + 1] = L["Guest"] end
    if candidate.notEligible then notes[#notes + 1] = L["Not eligible"] end
    if candidate.byHand then notes[#notes + 1] = L["Set by the master looter"] end
    if candidate.random and owners[candidate.guid] then
        notes[#notes + 1] = L["Already has it (%s)"]:format(ns.Store.FormatDate(owners[candidate.guid], "noYear"))
    end
    row.note:SetText(table.concat(notes, ", "))
    row:SetAlpha((candidate.rank and not candidate.belowMinEP) and 1 or 0.6)
end

local candidatesInset, _, candidatesBox = Lists.CreateList(window, RANK_WIDTH + 4 + Lists.CLASS_ICON_SIZE + 6,
    COLUMNS, ROW_HEIGHT, "Frame", initCandidateRow)
candidatesInset:SetPoint("TOPLEFT", itemsInset, "TOPRIGHT", RIGHT_LEFT - (Dialogs.SIDE + LEFT_WIDTH + 4) - 4, 0)
candidatesInset:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -Dialogs.SIDE + 4, BOTTOM_Y + 16)

window.NoCandidates = candidatesInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
window.NoCandidates:SetPoint("CENTER")
window.NoCandidates:SetWidth(WIDTH - RIGHT_LEFT - 80)

window.Answers = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
window.Answers:SetPoint("RIGHT", window, "TOPRIGHT", -Dialogs.SIDE, LIST_TOP)

-- Bottom: opening by itself, the award ----------------------------------------------------------

window.ShowBox = Dialogs.CreateCheckbox(window, L["Show the master looter's loot"], window, "BOTTOMLEFT", Dialogs.SIDE,
    BOTTOM_Y - 8)
window.ShowBox:SetScript("OnClick", function(self) ns.settings.loot.showMasterLooter = self:GetChecked() == true end)
window.ShowBox:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["Show the master looter's loot"], 1, 1, 1)
    GameTooltip:AddLine(L["This window opens by itself when the master looter lists an item. Unticked, it stays closed: open it with Loot window in the minimap button's menu, or /prorata loot."],
        nil, nil, nil, true)
    GameTooltip:Show()
end)
window.ShowBox:SetScript("OnLeave", GameTooltip_Hide)

window.Status = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
window.Status:SetPoint("LEFT", window, "BOTTOMLEFT", RIGHT_LEFT, BOTTOM_Y - 8)
window.Status:SetPoint("RIGHT", window, "BOTTOMRIGHT", -Dialogs.SIDE, BOTTOM_Y - 8)
window.Status:SetJustifyH("LEFT")
window.Status:SetWordWrap(false)

-- Refresh ----------------------------------------------------------------------------------------

---Whether the master looter sent the item as a random roll: their candidates say so.
---@param item Prorata.ViewedItem
---@return boolean
local function isRandom(item)
    return item.candidates[1] ~= nil and item.candidates[1].random == true
end

---The chosen item's candidates ranked from what the master looter sent (response, minimum EP, their priority, roll)
---with the master looter's own rules: the same order, ranks and ties as their window; on a random roll, by the roll.
---@param item Prorata.ViewedItem
---@return Prorata.ViewCandidate[]
local function ranked(item)
    local list = {}
    for i, c in ipairs(item.candidates) do list[i] = c end
    Loot.Order(list, isRandom(item))
    return list
end

function window:Refresh()
    local guild = Current.Guild()
    local item = selected
    self.From:SetText(from and L["Master looter: %s"]:format((playerOf(guild, from))) or "")
    local roster = rosterOf(guild, item or items[1])
    self.Roster:SetText(roster and L["Roster: %s"]:format(guild.rosters[roster].name) or "")
    self.ShowBox:SetChecked(ns.settings.loot.showMasterLooter)

    self.ItemsLabel:SetText(L["Items (%d)"]:format(#items))
    itemsBox:SetDataProvider(CreateDataProvider(items), ScrollBoxConstants.RetainScrollPosition)
    self.NoItems:SetShown(items[1] == nil)
    self.NoItems:SetText(L["No item listed by the master looter."])

    local list = item and ranked(item) or {}
    owners = item and isRandom(item) and Loot.Owners(guild, item.link) or {}
    candidatesBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
    self.NoCandidates:SetShown(list[1] == nil)
    self.NoCandidates:SetText(not item and items[1] and L["Choose an item on the left."]
        or item and item.state == "o" and L["The answers show once they close."] or "")

    local award = item and awardText(guild, item)
    local priority = item and item.winner and item.winner.priority
    if award and priority then
        self.Status:SetText(L["Awarded: %s, new priority %.2f"]:format(award, priority))
    elseif award then
        self.Status:SetText(L["Awarded: %s"]:format(award))
    elseif item and item.state == "n" then
        self.Status:SetText(L["Not sent to the group yet."])
    else
        self.Status:SetText("")
    end
    self:ShowTimes()
end

---The time left to answer: on each item's row, and over the chosen item's candidates.
function window:ShowTimes()
    local guild = Current.Guild()
    itemsBox:ForEachFrame(function(row)
        ---@cast row Prorata.ViewItemRow
        row.Status:SetText(itemStatus(guild, row.item))
    end)
    local item = selected
    if item and item.state == "o" and not item.winner then
        self.Answers:SetText(L["Answers close in %s"]:format(timeLeft(item)))
    elseif item and item.state == "c" and not item.winner then
        self.Answers:SetText(L["Answers closed"])
    else
        self.Answers:SetText("")
    end
end

local ticker
local function tick()
    local open = false
    for _, item in ipairs(items) do open = open or (item.state == "o" and not item.winner) end
    if window:IsShown() then window:ShowTimes() end
    if not open and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

---Refreshes the window when shown, and counts the time while answers are open.
local function changed()
    if window:IsShown() then window:Refresh() end
    if not ticker then ticker = C_Timer.NewTicker(1, tick) end
end

-- Opening ----------------------------------------------------------------------------------------

---Opens the window, or closes it.
function LootView.Toggle()
    if window:IsShown() then
        window:Hide()
        return
    end
    window:Show()
    window:Refresh()
end

---Whether the loot to see is the master looter's: in a group whose master looter is someone else.
---@return boolean
function LootView.Applies()
    local looter = Current.MasterLooter()
    return looter ~= nil and looter ~= Current.Player()
end

---Opens or closes the loot window for where you are: the master looter's in a group whose master looter is someone
---else, else your own. The minimap button's menu and /prorata loot.
function LootView.ToggleLootWindow()
    if LootView.Applies() then
        LootView.Toggle()
    else
        ns.LootWindow.Toggle()
    end
end

-- The master looter's messages ------------------------------------------------------------------

---Forgets the list, for another master looter or none.
---@param guid string?
local function reset(guid)
    from, items, selected = guid, {}, nil
end

---The message's sender when they are the group's master looter, and not this player; the list starts again for a new
---one.
---@param sender Prorata.GroupMember
---@return boolean
local function fromMasterLooter(sender)
    local looter = Current.MasterLooter()
    if not ns.data or looter ~= sender.guid or looter == Current.Player() then return false end
    if from ~= looter then reset(looter) end
    return true
end

---Marks an item of the master looter's list as seen by this character, kept over a reload: whether it is the first
---time. The list said again after a reload or a loading screen doesn't open the window for the items seen before.
---@param looter string GUID
---@param drop string
---@return boolean first
local function firstSeen(looter, drop)
    local char = ns.db.char
    local seen = char.lootSeen
    if type(seen) ~= "table" or seen.looter ~= looter or type(seen.drops) ~= "table" then
        seen = { looter = looter, drops = {} }
        char.lootSeen = seen
    end
    if seen.drops[drop] then return false end
    seen.drops[drop] = true
    return true
end

Comm.On("I", function(body, sender)
    if not fromMasterLooter(sender) then return end
    local view = Loot.ParseViewItem(body)
    if not view then return end
    local item = itemOf(view.drop)
    local new = item == nil and firstSeen(sender.guid, view.drop)
    if not item then
        item = { drop = view.drop, roster = view.roster, state = view.state, id = "", link = view.link, candidates = {} }
        items[#items + 1] = item
    end
    item.roster, item.link = view.roster, view.link
    -- Its state: from the popups' messages once sent; from here when the whole list is said again.
    if view.id ~= "" or item.id == "" then
        if view.id ~= item.id then item.candidates = {} end
        item.state, item.id, item.ends = view.state, view.id, view.ends
    end
    if not selected or (new and selected.winner) then selected = item end
    if new and ns.settings.loot.showMasterLooter and not window:IsShown() then
        window:Show()
    end
    changed()
end)

---Adds an item heard of before the master looter's list says it, and shows the window for it when that's on.
---@param item Prorata.ViewedItem
local function addEarly(item)
    items[#items + 1] = item
    if not selected or selected.winner then selected = item end
    if ns.settings.loot.showMasterLooter and not window:IsShown() then window:Show() end
end

-- An item sent: its answers open, start over when sent again. Its name holds its drop: "<drop>#<count>".
Comm.On("R", function(body, sender)
    if not fromMasterLooter(sender) then return end
    local roll = Loot.ParseRoll(body)
    local drop = roll and roll.id:match("^(.+)#%d+$")
    if not roll or not drop then return end
    local item = itemOf(drop)
    if not item then
        firstSeen(sender.guid, drop)
        item = { drop = drop, roster = "", state = "o", id = "", link = roll.link, candidates = {} }
        addEarly(item)
    end
    if item.id ~= roll.id then item.candidates = {} end
    item.state, item.id, item.ends = "o", roll.id, GetServerTime() + roll.seconds
    item.winner = nil
    changed()
end)

-- Answers closed.
Comm.On("C", function(body, sender)
    if not fromMasterLooter(sender) then return end
    for _, item in ipairs(items) do
        if item.id == body and item.state == "o" then
            item.state = "c"
            changed()
        end
    end
end)

Comm.On("U", function(body, sender)
    if not fromMasterLooter(sender) then return end
    local drop, part, _, list = Loot.ParseCandidates(body)
    local item = drop and itemOf(drop)
    if not item or not list then return end
    if part == 0 then
        -- Those changed: the others kept.
        for _, c in ipairs(list) do
            local found = false
            for i, old in ipairs(item.candidates) do
                if old.guid == c.guid then
                    item.candidates[i], found = c, true
                    break
                end
            end
            if not found then item.candidates[#item.candidates + 1] = c end
        end
    else
        if part == 1 then item.candidates = {} end
        for _, c in ipairs(list) do item.candidates[#item.candidates + 1] = c end
    end
    changed()
end)

Comm.On("W", function(body, sender)
    if not fromMasterLooter(sender) then return end
    local drop, winner = Loot.ParseWinner(body)
    local item = drop and itemOf(drop)
    if not item then return end
    item.winner = winner
    -- Their new priority at once wherever they are a candidate on an item not awarded yet, ranked again with it; an
    -- item awarded keeps its ranking and values as they were at its award.
    if winner and winner.priority then
        for _, other in ipairs(items) do
            if not other.winner then
                for _, c in ipairs(other.candidates) do
                    if c.guid == winner.guid then c.priority = winner.priority end
                end
            end
        end
    end
    changed()
end)

Comm.On("D", function(body, sender)
    if not fromMasterLooter(sender) then return end
    for i, item in ipairs(items) do
        if item.drop == body then
            table.remove(items, i)
            if selected == item then selected = items[1] end
            break
        end
    end
    changed()
end)

-- The master looter's whole list, with each new loot and with the whole list, in parts: once all of them came in turn,
-- the items not in it go, whatever removal was missed. A part missing: nothing goes this time.
---@type { parts: integer, next: integer, drops: table<string, true> }?
local listing
Comm.On("L", function(body, sender)
    if not fromMasterLooter(sender) then return end
    local part, parts, drops = Loot.ParseList(body)
    if not part or not parts or not drops then return end
    if part == 1 then listing = { parts = parts, next = 1, drops = {} } end
    if not listing or listing.parts ~= parts or listing.next ~= part then
        listing = nil
        return
    end
    for _, drop in ipairs(drops) do listing.drops[drop] = true end
    listing.next = part + 1
    if part < parts then return end
    local kept = listing.drops
    listing = nil
    for i = #items, 1, -1 do
        if not kept[items[i].drop] then
            if selected == items[i] then selected = nil end
            table.remove(items, i)
        end
    end
    selected = selected or items[1]
    changed()
end)

-- Asking the master looter for the whole list: once in a group with one that isn't this player, and when they change.
local asked
local function askIfNeeded()
    if not ns.data then return end
    local looter = Current.MasterLooter()
    if looter == asked then return end
    asked = looter
    if from ~= looter then
        reset(nil)
        if window:IsShown() then window:Refresh() end
    end
    if looter and looter ~= Current.Player() then Comm.Send("Q;") end
end

-- Asking the master looter what is open, once the game stops blocking this player's add-on messages (its Chat block;
-- the others, a fight, an encounter, are about what add-ons may know of it): the items sent meanwhile never came. Once
-- at a time.
local askingOpen = false
local function askOpen()
    if not ns.data or askingOpen then return end
    local looter = Current.MasterLooter()
    if not looter or looter == Current.Player() then return end
    -- A master looter running Prorata.
    if from ~= looter and not ns.Versions.Of(looter) then return end
    askingOpen = true
    Comm.Send("O;", false, function() askingOpen = false end)
end

---A value's name in one of the game's Enum tables, for the diagnostics; the value itself when not found.
---@param enum table
---@param value any
---@return string
local function nameOf(enum, value)
    for name, other in pairs(enum) do
        if other == value then return name end
    end
    return tostring(value)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
-- Not on every client: registering an event the game doesn't know is an error.
pcall(events.RegisterEvent, events, "PARTY_LOOT_METHOD_CHANGED")
pcall(events.RegisterEvent, events, "ADDON_RESTRICTION_STATE_CHANGED")
events:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_RESTRICTION_STATE_CHANGED" then
        local restriction, state = ...
        local kinds, states = Enum.AddOnRestrictionType or {}, Enum.AddOnRestrictionState or {}
        -- Each block noted with its kind, to see which come and when.
        ns.Perf.Log(("add-on block %s: %s"):format(nameOf(kinds, restriction), nameOf(states, state)))
        if restriction == kinds.Chat and state == states.Inactive then askOpen() end
        return
    end
    -- After a loading screen, once the group is known.
    if event == "PLAYER_ENTERING_WORLD" then
        asked = nil
        C_Timer.After(3, askIfNeeded)
    else
        askIfNeeded()
    end
end)
