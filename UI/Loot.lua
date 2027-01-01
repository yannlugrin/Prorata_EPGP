local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Lists = ns.Lists
local Dialogs = ns.Dialogs
local Current = ns.Current
local Versions = ns.Versions
local Prices = ns.Prices
local Loot = ns.Loot
local Comm = ns.Comm
local issecretvalue = issecretvalue or function() return false end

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
-- 99999.99
local GP_LETTERS = 8
local TOP_Y = -44
local LIST_TOP = -76
-- The right side: the chosen item's candidates, the award.
local RIGHT_LEFT = Dialogs.SIDE + LEFT_WIDTH + 24
-- The line between the two sides, halfway between the item list's right edge and the candidates' left edge.
local DIVIDER_X = Dialogs.SIDE + LEFT_WIDTH + 12
-- The left side's last lines: the field for an item, then the status.
local AWARD_Y = 54
-- The right side's last lines: the award, level with the item field, then what happens to the item when it drops,
-- level with the status.
local RIGHT_AWARD_Y = AWARD_Y
local WHEN_Y = Dialogs.BOTTOM + 11
local RESPONSE_TEXTS = { need = L["Need"], offSpec = L["Off-spec"], greed = L["Greed"], pass = L["Pass"] }
local RESPONSES = { "need", "offSpec", "greed", "pass" }
local USE_LABELS = { hunter = L["Hunter"], tank = L["Tank"], offHand = L["Off-hand"] }

---An item to award.
---@class Prorata.LootItem
---@field link string
---@field key string where it came from, so that looting the same body again doesn't add it twice
---@field drop string its own ID, so that its award counts once even if written twice
---@field sandbox string? the sandbox it was listed in: it leaves the list with that sandbox
---@field candidates Prorata.Candidate[]
---@field entry string? its award in the ledger
---@field firstAward string? its first award, kept once undone: an award again goes to that award's raid
---@field id string? its name in the messages, once sent to the group
---@field ends number? GetTime() when its answers close; none while waiting to send
---@field open boolean? its answers are open, from sending it: waiting to send first
---@field waiting boolean? sent, its message still waiting to leave (Comm): its time not counting yet
---@field sentAt number? GetTime() when its message left
---@field closed table<Prorata.Response, true>? the answers its ruleset turned off when it was sent
---@field source string? the body it was looted from, by GUID; nil for an item added by hand
---@field slot integer? its slot in that body's loot
---@field toGive boolean? awarded, to give to its winner by master loot
---@field giving integer? the loot slot given, until the game clears it
---@field given boolean? given by master loot
---@field toSelf boolean? given to you by master loot, its winner unable to receive it: to trade to them
---@field awardPriority number? its winner's priority right after the award, as the group's windows are told
---@field frozen Prorata.RankedCandidate[]? its candidates ranked as they were at its award: an awarded item keeps them
---@field left boolean? gone from its body's loot without Prorata giving it: to someone, or into your bags
---@field bagBase integer? how many of it your bags held when it was looted, to see it come into them
---@field traded boolean? traded to its winner
---@field holder string? by GUID: who got it, given or traded, before its award was undone; they trade it to the next
---winner
---@field added number? server time when it was added: kept across logins for KEEP_SECONDS
---@field random boolean? a random roll: the players want it or pass, ranked by their roll alone, awarded with no GP

---A candidate, as the window knows them.
---@class Prorata.LootCandidate: Prorata.Candidate
---@field addon boolean? the add-on answered for them: received, or their answer
---@field byHand boolean? their response set by the master looter
---@field answered { response: Prorata.Response, tank: boolean?, offHand: boolean? }? their own answer, by the add-on
---@field notEligible boolean? can't get the item (not there when it dropped, not for their class): a pass, their answer
---ignored until the master looter sets their response

---@type Prorata.LootItem[]
local items = {}
---@type integer? the answer time typed for this loot, until the window closes
local answerSeconds
local sentCount = 0
---@type Prorata.LootItem?
local selected
---@type string? the candidate chosen, by GUID; the first one by default
local chosen
---@type string? the roster the items go to
local roster
-- Tells the group, soon and once, what changed in the list (set under "Showing the list to the group").
local schedulePublish = function() end
-- The whole list's items to tell the group next time, with a new loot (looted or added by hand) and with the whole
-- list: the windows take off those not in it, whatever removal they missed.
local tellList = false

---The ruleset of the loot window's roster: its prices and uses.
---@param guild Prorata.Guild
---@return Prorata.Ruleset
local function rulesetOf(guild)
    return (ns.Rulesets.OfRoster(guild, roster))
end
---@type { gp: number?, edited: boolean } the GP for the chosen candidate, typed or not
local award = { edited = false }
---Who gets the items given to the bank, or those to disenchant: the roster's session's, shared with everyone, else
---those chosen ahead (Current.Recipient).
---@param guild Prorata.Guild
---@param role Prorata.RecipientRole
---@return string? guid
local function recipientOf(guild, role)
    return Current.Recipient(guild, Current.SessionOf(guild, roster), role)
end

---An item's candidates ranked: as they were at its award once awarded, else now.
---@param guild Prorata.Guild
---@param item Prorata.LootItem
---@return Prorata.RankedCandidate[]
local function rankingOf(guild, item)
    if item.frozen and item.entry then return item.frozen end
    return roster and Loot.Rank(guild, roster, item.candidates, item.random) or {}
end

---The answers an item leaves out: on a random roll, off-spec and greed; else those its ruleset turned off, as they
---were when it was sent.
---@param guild Prorata.Guild
---@param item Prorata.LootItem
---@return table<Prorata.Response, true>
local function closedOf(guild, item)
    if item.random then return { offSpec = true, greed = true } end
    return item.closed or Loot.Closed(Prices.Settings(rulesetOf(guild)))
end

---A response as the window says it: need is "Want" on a random roll.
---@param item Prorata.LootItem?
---@param response Prorata.Response
---@return string
local function responseLabel(item, response)
    if item and item.random and response == "need" then return L["Want"] end
    return RESPONSE_TEXTS[response]
end

---The item's award, when written and not undone: as its last change makes it (Ledger.AwardNow), to read.
---@param guild Prorata.Guild
---@param item Prorata.LootItem
---@return Prorata.Entry?
local function awardOf(guild, item)
    if not item.entry then return nil end
    local entry = ns.Ledger.AwardNow(guild, item.entry)
    if not entry then item.entry = nil end
    return entry
end

---What happens to an item when it drops (Current.ItemMark), in the window's roster.
---@param guild Prorata.Guild
---@param item Prorata.LootItem
---@return "bank"|"disenchant"|"ignore"|nil mark
---@return "raid"|"saved"|"rule"|nil source
local function markOf(guild, item)
    local id = Current.ItemID(item.link)
    if not id or not roster then return nil, nil end
    return Current.ItemMark(guild, Current.SessionOf(guild, roster), rulesetOf(guild), id, item.link)
end

---Whether an item is ignored: left on its body, never sent nor awarded; not once awarded.
---@param guild Prorata.Guild
---@param item Prorata.LootItem
---@return boolean
local function isIgnored(guild, item)
    return not awardOf(guild, item) and markOf(guild, item) == "ignore"
end

---The group's member, by GUID.
---@param guid string
---@return Prorata.GroupMember?
local function groupMember(guid)
    for _, member in ipairs(Current.GroupMembers()) do
        if member.guid == guid then return member end
    end
end

---Whether this player is the group's master looter.
---@return boolean
local function isMasterLooter()
    local looter = Current.MasterLooter()
    return looter ~= nil and looter == Current.Player()
end

---The lowest quality the window takes from the game's loot: as master looter, the group's loot threshold, the items
---master loot holds; else the setting's.
---@return integer
local function lootThreshold()
    if isMasterLooter() and GetLootThreshold then return GetLootThreshold() end
    return ns.settings.loot.threshold
end

local window = Dialogs.Create("ProrataLootWindow", L["Loot"], WIDTH, HEIGHT)

-- Sandbox alert ----------------------------------------------------------------------------------

-- The main window's alert line, on the first line while a sandbox is played: what is done here is for testing. The
-- rest moves down while it shows, placed from `top`.
local NOTICE_SHIFT = 28
local notice = window:CreateFontString(nil, "ARTWORK", "GameFontNormal")
notice:SetPoint("LEFT", window, "TOPLEFT", Dialogs.SIDE, TOP_Y)
notice:SetPoint("RIGHT", window, "TOPRIGHT", -Dialogs.SIDE, TOP_Y)
notice:SetJustifyH("LEFT")
notice:SetWordWrap(false)
notice:SetText("|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:16:16|t "
    .. L["Sandbox: what you do here is for testing, and goes away 3 days after its last entry."])
notice:Hide()
local top = CreateFrame("Frame", nil, window)
top:SetPoint("TOPLEFT")
top:SetPoint("TOPRIGHT")
top:SetHeight(1)

---Shows the alert line while a sandbox is played, or hides it.
local function showNotice()
    local sandbox = ns.data ~= nil and ns.Sandbox.Mode() ~= nil
    if notice:IsShown() == sandbox then return end
    notice:SetShown(sandbox)
    top:ClearAllPoints()
    top:SetPoint("TOPLEFT", 0, sandbox and -NOTICE_SHIFT or 0)
    top:SetPoint("TOPRIGHT", 0, sandbox and -NOTICE_SHIFT or 0)
end
window:HookScript("OnShow", showNotice)

-- Roster -----------------------------------------------------------------------------------------

Dialogs.AddLabel(top, L["Roster"], TOP_Y)
-- Its right edge on the Clear menu's, at the item list's.
window.Roster = Dialogs.CreateDropdown(window, Dialogs.SIDE + LEFT_WIDTH - Dialogs.CONTROL_LEFT)
Dialogs.Place(window.Roster, top, TOP_Y)
window.Roster:SetDefaultText(L["No roster chosen"])
window.Roster:SetupMenu(function(_, root)
    if not ns.data then return end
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

-- The answer time, for this loot: the setting's again once the window closes. Then sending every item.
window.RollAll = Dialogs.CreateButton(window, L["Roll all"])
window.RollAll:SetPoint("RIGHT", top, "TOPRIGHT", -Dialogs.SIDE, TOP_Y)
window.AnswerUnit = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
window.AnswerUnit:SetPoint("RIGHT", window.RollAll, "LEFT", -12, 0)
window.AnswerUnit:SetText(L["s, this loot only"])
window.AnswerTime = Dialogs.CreateInput(window, 36, 3, true)
window.AnswerTime:SetPoint("RIGHT", window.AnswerUnit, "LEFT", -6, 0)
Dialogs.AlignRight(window.AnswerTime)
window.AnswerTime:SetScript("OnTextChanged", function(self, userInput)
    if not userInput then return end
    local seconds = tonumber(self:GetText())
    answerSeconds = (seconds and seconds >= 5) and math.floor(seconds) or nil
end)
window.AnswerLabel = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
window.AnswerLabel:SetPoint("RIGHT", window.AnswerTime, "LEFT", -10, 0)
window.AnswerLabel:SetText(L["Answer time"])
window:HookScript("OnHide", function()
    answerSeconds = nil
    window.AnswerTime:SetText(tostring(ns.settings.loot.answerTime))
end)

-- Items ------------------------------------------------------------------------------------------

---Chooses an item, and its first candidate.
---@param item Prorata.LootItem?
local function selectItem(item)
    selected, chosen, award.edited = item, nil, false
    window:Refresh()
end

---How many of the item your bags hold.
---@param link string
---@return integer
local function bagCount(link)
    return C_Item and C_Item.GetItemCount and C_Item.GetItemCount(link) or 0
end

---Whether the item left its loot into your bags, and is still there.
---@param item Prorata.LootItem
---@return boolean
local function inBags(item)
    return item.left == true and item.bagBase ~= nil and bagCount(item.link) > item.bagBase
end

---Whether you have the item to trade to its winner: in your bags, awarded to someone else, not traded yet. Looted, it
---left the loot into your bags; added by hand, your bags hold one.
---@param item Prorata.LootItem
---@param entry Prorata.Entry? its award
---@return boolean
local function toTrade(item, entry)
    if entry == nil or item.traded or entry.players[1] == Current.Player() then return false end
    -- Given already, then awarded again: with whoever got it.
    if item.holder then return item.holder == Current.Player() and bagCount(item.link) > 0 end
    if item.source then return inBags(item) end
    return bagCount(item.link) > 0
end

---Whether the awarded item still has to reach its winner through you: by master loot, or by trade.
---@param item Prorata.LootItem
---@param entry Prorata.Entry? its award
---@return boolean
local function handing(item, entry)
    return item.toGive == true or toTrade(item, entry)
end

---Adds an item, unless already there; chooses it when none is.
---@param link string
---@param key string
---@param source string? the body it was looted from
---@param slot integer? its slot in that body's loot
---@return Prorata.LootItem? added
local function addItem(link, key, source, slot)
    for _, item in ipairs(items) do
        if item.key == key then return nil end
    end
    local item = { link = link, key = key, candidates = {}, source = source, slot = slot,
        drop = ns.Ids.New(Current.Player(), Current.Now()), bagBase = source and bagCount(link) or nil,
        added = Current.Now(), sandbox = ns.Sandbox.Mode() }
    items[#items + 1] = item
    if not selected or awardOf(Current.Guild(), selected) then selected, chosen, award.edited = item, nil, false end
    return item
end

---The time left to answer for an item, "0:18".
---@param item Prorata.LootItem
---@return string
local function timeLeft(item)
    local left = math.max(0, (item.ends or 0) - GetTime())
    return ("%d:%02d"):format(math.floor(math.ceil(left) / 60), math.ceil(left) % 60)
end

-- The message of each item waiting to send, to take it back (Comm.Cancel); not in the item, which the saved data keeps.
---@type table<Prorata.LootItem, Prorata.CommMessage>
local sending = setmetatable({}, { __mode = "k" })

---What an item sent told the group, to say it again to those who missed it while its answers are open.
---@class Prorata.LootSent
---@field ineligible string[] the "can't get it" messages
---@field gps table the GPs its popups show
---@field rosterName string

-- What each item sent told the group (Prorata.LootSent); not in the item either.
---@type table<Prorata.LootItem, Prorata.LootSent>
local told = setmetatable({}, { __mode = "k" })

---The state the group is told an item is in: not sent (waiting to send too), answers open, or closed.
---@param item Prorata.LootItem
---@return "n"|"o"|"c"
local function stateOf(item)
    if item.waiting then return "n" end
    return item.open and "o" or item.id and "c" or "n"
end

---Closes an item's answers: the players without a response pass, with their roll. An item waiting to send isn't sent:
---its message is taken back, and it is as before sending it.
---@param item Prorata.LootItem
local function closeAnswers(item)
    if not item.open then return end
    if item.waiting then
        if sending[item] then Comm.Cancel(sending[item]) end
        sending[item] = nil
        item.waiting, item.open, item.id, item.ends = nil, nil, nil, nil
        schedulePublish()
        return
    end
    item.open = false
    for _, candidate in ipairs(item.candidates) do
        if candidate.response == nil then
            candidate.response = "pass"
            candidate.roll = candidate.roll or Loot.Roll(item.candidates)
        end
    end
    Comm.Send("C;" .. item.id)
    schedulePublish()
end

---Who an item's answers wait for, by GUID: its candidates in the group and online whose add-on was heard, for this
---item ("received", an answer) or before (the guild sync's messages, with their version). Not those without it, nor
---those disconnected: they can't answer.
---@param item Prorata.LootItem
---@return table<string, true>
local function waitedFor(item)
    local online = {}
    for _, member in ipairs(Current.GroupMembers()) do online[member.guid] = member.online end
    local waited = {}
    for _, candidate in ipairs(item.candidates) do
        ---@cast candidate Prorata.LootCandidate
        if online[candidate.guid] and (candidate.addon or Versions.Of(candidate.guid)) then
            waited[candidate.guid] = true
        end
    end
    return waited
end

---Closes an item's answers once everyone they wait for has answered (waitedFor); with no one to wait for, at the end
---of their time.
---@param item Prorata.LootItem
local function closeIfAllAnswered(item)
    if not item.open or item.waiting then return end
    local waited = waitedFor(item)
    if not next(waited) then return end
    for _, candidate in ipairs(item.candidates) do
        if waited[candidate.guid] and candidate.response == nil then return end
    end
    closeAnswers(item)
    if window:IsShown() then window:Refresh() end
end

---An item sent is gone (awarded, or taken off the list): its answers close, and with them its popups, if still open.
---@param item Prorata.LootItem
local function withdraw(item)
    if not item.id then return end
    closeAnswers(item)
end

---Whether you can undo the item's award: awarded, and an award you may undo (Current.CanUndo) that can be undone now
---(not amended since).
---@param item Prorata.LootItem
---@return boolean
local function canUndo(item)
    local guild = Current.Guild()
    return awardOf(guild, item) ~= nil and Dialogs.CanUndoAward(guild, item.entry --[[@as string]])
end

-- Defined with the award, which it takes back: undoes an item's award, asked first.
---@type fun(item: Prorata.LootItem)
local undoAward

---@param item Prorata.LootItem
local function removeItem(item)
    withdraw(item)
    for i, other in ipairs(items) do
        if other == item then
            table.remove(items, i)
            break
        end
    end
    if selected == item then selected, chosen = items[1], nil end
    window:Refresh()
end

---Chooses the first item left without a winner, if none is chosen.
---@param guild Prorata.Guild
local function chooseFirst(guild)
    if not selected then
        for _, item in ipairs(items) do
            if not awardOf(guild, item) and not isIgnored(guild, item) then
                selected = item
                break
            end
        end
        selected = selected or items[1]
        award.edited = false
    end
end

---Takes off the awarded items (not those you still have to hand over) and the ignored ones, or every item: those sent
---have their answers and popups closed. The first item left without a winner is chosen.
---@param all boolean
local function dropItems(all)
    local guild = Current.Guild()
    for i = #items, 1, -1 do
        local item = items[i]
        local entry = awardOf(guild, item)
        if all or (entry and not handing(item, entry)) or isIgnored(guild, item) then
            withdraw(item)
            table.remove(items, i)
            if selected == item then selected, chosen = nil, nil end
        end
    end
    chooseFirst(guild)
end

---Takes off the items listed in a sandbox that isn't the one played (or in any, out of sandbox mode): what is done in
---a sandbox stays there. Whoever holds one, to trade it on to its sandbox winner, is told it no longer is. Not before
---the guild is known, its sandbox mode with it.
---@return boolean dropped
local function dropOtherSandboxes()
    if Current.GuildKey() == "none" then return false end
    local mode = ns.Sandbox.Mode()
    local dropped = false
    for i = #items, 1, -1 do
        local item = items[i]
        if item.sandbox and item.sandbox ~= mode then
            withdraw(item)
            if item.holder and item.holder ~= Current.Player() then
                Comm.Send(Loot.HandOverMessage(item.drop, nil))
            end
            table.remove(items, i)
            if selected == item then selected, chosen = nil, nil end
            dropped = true
        end
    end
    if dropped then chooseFirst(Current.Guild()) end
    return dropped
end

---Removes the awarded items, or every item, and shows the list.
---@param all boolean
local function clearItems(all)
    dropItems(all)
    window:Refresh()
end

window.ItemsLabel = Dialogs.AddLabel(top, "", LIST_TOP)

-- Trading with a winner puts their items from your bags in the trade window. Under the item list.
window.FillTrades = Dialogs.CreateCheckbox(window, L["Fill trades"], window, "BOTTOMLEFT", Dialogs.SIDE, AWARD_Y + 30)
window.FillTrades:SetScript("OnClick", function(self) ns.settings.loot.fillTrades = self:GetChecked() == true end)
window.FillTrades:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["When you trade with a winner, the items they won that are in your bags go in the trade window."],
        1, 1, 1, 1, true)
    GameTooltip:Show()
end)
window.FillTrades:SetScript("OnLeave", GameTooltip_Hide)

-- Clearing the list: the awarded items, or all, asked first when some have no winner yet.
window.Clear = Dialogs.CreateDropdown(window, 90)
window.Clear:SetPoint("RIGHT", top, "TOPLEFT", Dialogs.SIDE + LEFT_WIDTH, LIST_TOP)
window.Clear:SetDefaultText(L["Clear"])
window.Clear:SetupMenu(function(_, root)
    if not ns.data then return end
    local guild = Current.Guild()
    local awarded, ignored = 0, 0
    for _, item in ipairs(items) do
        local entry = awardOf(guild, item)
        if entry and not handing(item, entry) then
            awarded = awarded + 1
        elseif isIgnored(guild, item) then
            ignored = ignored + 1
        end
    end
    local open = #items - awarded - ignored
    local done = awarded + ignored
    local button = root:CreateButton((ignored > 0 and L["Remove the awarded and ignored items (%d)"]
        or L["Remove the awarded items (%d)"]):format(done), function() clearItems(false) end)
    button:SetEnabled(done > 0)
    root:CreateButton(L["Remove every item (%d)"]:format(#items), function()
        if open == 0 then
            clearItems(true)
            return
        end
        StaticPopup_ShowGenericConfirmation(L["Remove every item from the loot window? %d have no winner yet."]:format(open),
            function() clearItems(true) end)
    end)
end)

local itemsInset = CreateFrame("Frame", nil, window, "InsetFrameTemplate")
itemsInset:SetPoint("TOPLEFT", top, "TOPLEFT", Dialogs.SIDE - 4, LIST_TOP - 14)
-- Above Fill trades.
itemsInset:SetPoint("BOTTOMLEFT", Dialogs.SIDE - 4, AWARD_Y + 46)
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

---@class Prorata.LootItemRow: Button
---@field item Prorata.LootItem
---@field Icon Texture
---@field Link FontString
---@field Detail FontString
---@field Status FontString
---@field Selected Texture

---Where an item is: its winner, its answers open with the time left, out of the loot, closed, or not sent.
---@param guild Prorata.Guild
---@param item Prorata.LootItem
---@return string
local function itemStatus(guild, item)
    local entry = awardOf(guild, item)
    if entry and item.toGive then
        return NORMAL_FONT_COLOR:WrapTextInColorCode(L["%s, to give"]:format(ns.Characters.Name(guild, entry.players[1])))
    end
    if entry and toTrade(item, entry) then
        return NORMAL_FONT_COLOR:WrapTextInColorCode(L["%s, to trade"]:format(ns.Characters.Name(guild, entry.players[1])))
    end
    if entry then return GREEN_FONT_COLOR:WrapTextInColorCode(ns.Characters.Name(guild, entry.players[1])) end
    if item.waiting then return NORMAL_FONT_COLOR:WrapTextInColorCode(L["Waiting to send"]) end
    if item.open then return NORMAL_FONT_COLOR:WrapTextInColorCode(L["Rolling %s"]:format(timeLeft(item))) end
    if item.left then
        return inBags(item) and NORMAL_FONT_COLOR:WrapTextInColorCode(L["In your bags"])
            or GRAY_FONT_COLOR:WrapTextInColorCode(L["Left the loot"])
    end
    if isIgnored(guild, item) then return GRAY_FONT_COLOR:WrapTextInColorCode(L["Ignored"]) end
    if item.id then return L["Answers closed"] end
    return GRAY_FONT_COLOR:WrapTextInColorCode(L["Not sent"])
end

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
                local clicked = self.item
                MenuUtil.CreateContextMenu(self, function(_, root)
                    if canUndo(clicked) then
                        -- A changed award: its last change first.
                        local changed = select(3, ns.Ledger.AwardNow(Current.Guild(), clicked.entry)) ~= nil
                        root:CreateButton(changed and L["Undo the change of the award"] or L["Undo the award"],
                            function() undoAward(clicked) end)
                    end
                    root:CreateButton(L["Remove from the list"], function() removeItem(clicked) end)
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
    local price = Current.Price(rulesetOf(guild), item.link)
    if item.random then
        parts[#parts + 1] = L["Random"]
    elseif price then
        parts[#parts + 1] = L["%s GP"]:format(price)
    end
    row.Detail:SetText(table.concat(parts, " · "))
    local entry = awardOf(guild, item)
    row.Status:SetText(itemStatus(guild, item))
    row:SetAlpha((entry or isIgnored(guild, item)) and 0.6 or 1)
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
    tellList = true
    schedulePublish()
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
window.Divider:SetPoint("TOP", top, "TOPLEFT", DIVIDER_X, LIST_TOP + 10)
window.Divider:SetPoint("BOTTOM", window, "BOTTOMLEFT", DIVIDER_X, Dialogs.BOTTOM)

-- Candidates -------------------------------------------------------------------------------------

-- From right to left.
local COLUMNS = {
    { key = "note", width = 170, label = L["Note"] },
    { key = "roll", width = 40, label = L["Roll"], justify = "CENTER" },
    { key = "priority", width = 60, label = L["Priority"], justify = "RIGHT" },
    { key = "use", width = 64, label = L["Use"] },
    { key = "response", width = 80, label = L["Response"] },
}
local columnsWidth = Lists.LayOut(COLUMNS)
local columnByKey = {}
for _, column in ipairs(COLUMNS) do columnByKey[column.key] = column end
local RANK_WIDTH = 20

---@param item Prorata.LootItem
---@param guid string
---@return Prorata.LootCandidate?
local function candidateOf(item, guid)
    for _, candidate in ipairs(item.candidates) do
        if candidate.guid == guid then return candidate --[[@as Prorata.LootCandidate]] end
    end
end

---An item's candidate, added when new: as a tank when that's their group role; their roll comes with their response.
---@param item Prorata.LootItem
---@param guid string
---@return Prorata.LootCandidate
local function addCandidate(item, guid)
    local candidate = candidateOf(item, guid)
    if candidate then return candidate end
    local member = groupMember(guid)
    candidate = { guid = guid, tank = member ~= nil and member.tank, offHand = false }
    item.candidates[#item.candidates + 1] = candidate
    return candidate
end

---The group's players as an item's candidates: those who join added without a response, those who leave without one
---taken off. An awarded item stays as it was.
---@param guild Prorata.Guild
---@param item Prorata.LootItem
local function fillCandidates(guild, item)
    if awardOf(guild, item) then return end
    local inGroup = {}
    for _, member in ipairs(Current.GroupMembers()) do
        inGroup[member.guid] = true
        if not candidateOf(item, member.guid) then
            Current.Record(guild, { member })
            addCandidate(item, member.guid)
        end
    end
    for i = #item.candidates, 1, -1 do
        local candidate = item.candidates[i]
        if not inGroup[candidate.guid] and candidate.response == nil then table.remove(item.candidates, i) end
    end
end

---Changes a candidate's response, by hand.
---@param guid string
---@param response Prorata.Response?
local function setResponse(guid, response)
    if not selected then return end
    local candidate = addCandidate(selected, guid)
    candidate.response, candidate.byHand, candidate.notEligible = response, true, nil
    candidate.roll = candidate.roll or Loot.Roll(selected.candidates)
    award.edited = false
    window:Refresh()
    closeIfAllAnswered(selected)
end

---Changes how a candidate asks for the item: as a tank, in the off-hand.
---@param guid string
---@param key "tank"|"offHand"
---@param value boolean
local function setAsked(guid, key, value)
    local candidate = selected and candidateOf(selected, guid)
    if not candidate then return end
    candidate[key] = value
    if candidate.answered then candidate.byHand = true end
    award.edited = false
    window:Refresh()
end

---Whether the master looter changed a candidate's answer: their response, or how they asked for it.
---@param candidate Prorata.LootCandidate
---@return boolean
local function changedByHand(candidate)
    local answered = candidate.answered
    return answered ~= nil and (candidate.response ~= answered.response or candidate.tank ~= answered.tank
        or candidate.offHand ~= answered.offHand)
end

---Puts back a candidate's own answer, as the add-on gave it.
---@param guid string
local function resetAnswer(guid)
    local candidate = selected and candidateOf(selected, guid)
    local answered = candidate and candidate.answered
    if not candidate or not answered then return end
    candidate.response, candidate.tank, candidate.offHand = answered.response, answered.tank, answered.offHand
    candidate.byHand = false
    award.edited = false
    window:Refresh()
end

---The use that changes the item's price for a player: hunter by class, else tank, else off-hand, as asked; nil for an
---item with a price set by hand, and for greed.
---@param guild Prorata.Guild
---@param link string
---@param guid string
---@param tank boolean?
---@param offHand boolean?
---@param outcome Prorata.Outcome|Prorata.Response|nil
---@return Prorata.Use?
local function useOf(guild, link, guid, tank, offHand, outcome)
    local item = Current.Item(link)
    local _, set = Current.Price(rulesetOf(guild), link)
    if not item or set then return nil end
    local character = guild.characters[guid]
    return Loot.UseOf(item.slot, character and character.class, tank, offHand, outcome, Prices.Settings(rulesetOf(guild)))
end

---The uses of the item's slot asked by hand (tank, off-hand), for a player who isn't a hunter on it; none for an item
---with a price set by hand.
---@param guild Prorata.Guild
---@param link string
---@param guid string
---@return { tank: boolean?, offHand: boolean? }
local function askable(guild, link, guid)
    local item = Current.Item(link)
    local _, set = Current.Price(rulesetOf(guild), link)
    if not item or set or useOf(guild, link, guid) == "hunter" then return {} end
    local uses = {}
    for _, use in ipairs(Prices.Uses(item.slot, Prices.Settings(rulesetOf(guild)))) do uses[use] = true end
    return { tank = uses.tank, offHand = uses.offHand }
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

-- While the chosen item's answers are open, who they wait for (waitedFor), by GUID: set by Refresh.
---@type table<string, true>
local waited = {}

---A candidate's response; without one: nothing before the item is sent, then waiting for it, or no add-on to answer
---with (nor online), or no answer (joined the group once the answers closed).
---@param entry Prorata.RankedCandidate
---@return string
local function responseText(entry)
    local item = selected
    if entry.response then return responseLabel(item, entry.response) end
    if item and item.waiting then return "" end
    if item and item.open then
        if waited[entry.guid] then return L["Waiting"] end
        return L["No add-on"]
    end
    return item and item.id and L["No answer"] or ""
end

-- On a random roll, the chosen item's candidates who already got it, by GUID: when (Loot.Owners), set by Refresh.
---@type table<string, number>
local owners = {}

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
                    -- Without the answers turned off in the ruleset, or on a random roll.
                    local closed = selected and closedOf(Current.Guild(), selected)
                        or Loot.Closed(Prices.Settings(rulesetOf(Current.Guild())))
                    for _, response in ipairs(RESPONSES) do
                        if not closed[response] then
                            root:CreateRadio(responseLabel(selected, response), function()
                                local candidate = selected and candidateOf(selected, guid)
                                return candidate ~= nil and candidate.response == response
                            end, function() setResponse(guid, response) end)
                        end
                    end
                    -- Their own answer back, once changed.
                    local answering = selected and candidateOf(selected, guid)
                    if answering and changedByHand(answering) then
                        root:CreateDivider()
                        root:CreateButton(L["Back to their answer: %s"]:format(
                            responseLabel(selected, answering.answered.response)), function() resetAnswer(guid) end)
                    end
                    -- How they ask for it, when it changes its price: not at greed (always the normal price) or pass.
                    local asks = selected and not selected.random and askable(Current.Guild(), selected.link, guid) or {}
                    if answering and (answering.response == "greed" or answering.response == "pass") then asks = {} end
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
    row.response:SetText(responseText(entry))
    local random = selected ~= nil and selected.random == true
    local use = selected and not random and useOf(guild, selected.link, entry.guid, entry.tank, entry.offHand,
        entry.response)
    row.use:SetText(use and USE_LABELS[use] or "")
    -- On a random roll, the roll alone counts.
    row.priority:SetText(random and "" or ("%.2f"):format(entry.priority))
    row.roll:SetText(entry.roll and tostring(entry.roll) or "")
    local notes = {}
    if entry.tie == "won" then notes[#notes + 1] = L["Tie, won the roll"] end
    if entry.tie == "lost" then notes[#notes + 1] = L["Tie, lost the roll"] end
    if entry.belowMinEP then notes[#notes + 1] = L["Below min EP"] end
    if not entry.member then notes[#notes + 1] = L["Guest"] end
    local candidate = selected and candidateOf(selected, entry.guid)
    if candidate and candidate.notEligible then notes[#notes + 1] = L["Not eligible"] end
    if candidate and candidate.answered then
        if changedByHand(candidate) then notes[#notes + 1] = L["Changed by you"] end
    elseif candidate and candidate.byHand then
        notes[#notes + 1] = L["Set by you"]
    end
    if random and owners[entry.guid] then
        notes[#notes + 1] = L["Already has it (%s)"]:format(ns.Store.FormatDate(owners[entry.guid], "noYear"))
    end
    row.note:SetText(table.concat(notes, ", "))
    row:SetAlpha((entry.rank and not entry.belowMinEP) and 1 or 0.6)
    row.Selected:SetShown(entry.guid == chosen)
end

local candidatesInset, _, candidatesBox = Lists.CreateList(window, RANK_WIDTH + 4 + Lists.CLASS_ICON_SIZE + 6,
    COLUMNS, ROW_HEIGHT, "Button", initCandidateRow)
-- Level with the item list.
candidatesInset:SetPoint("TOPLEFT", itemsInset, "TOPRIGHT", RIGHT_LEFT - (Dialogs.SIDE + LEFT_WIDTH + 4) - 4, 0)
candidatesInset:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -Dialogs.SIDE + 4, RIGHT_AWARD_Y + 16)

window.NoCandidates = candidatesInset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
window.NoCandidates:SetPoint("CENTER")
window.NoCandidates:SetWidth(WIDTH - RIGHT_LEFT - 80)

-- The chosen item's answers: sending it, the time left, closing them now. Left of the button, sending it as a random
-- roll, ticked before sending.
window.SendButton = Dialogs.CreateButton(window, L["Send to the group"])
window.SendButton:SetPoint("RIGHT", top, "TOPRIGHT", -Dialogs.SIDE, LIST_TOP)
window.RandomSpot = CreateFrame("Frame", nil, window)
window.RandomSpot:SetSize(1, 1)
window.Random = Dialogs.CreateCheckbox(window, L["Random"], window.RandomSpot, "LEFT", 0, 0)
window.Random:SetScript("OnClick", function(self)
    if selected and not selected.open then
        selected.random = self:GetChecked() == true or nil
        chosen, award.edited = nil, false
    end
    window:Refresh()
end)
window.Random:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["Random"], 1, 1, 1)
    GameTooltip:AddLine(L["Ranked by their roll alone, with no priority and no GP: the players answer Want or Pass. The note says who already got the item. Tick it before sending."],
        nil, nil, nil, true)
    GameTooltip:Show()
end)
window.Random:SetScript("OnLeave", GameTooltip_Hide)
---Puts the box and its label just left of the send button, whatever the label's length.
local function placeRandom()
    window.RandomSpot:ClearAllPoints()
    window.RandomSpot:SetPoint("RIGHT", window.SendButton, "LEFT",
        -(12 + window.Random:GetWidth() + 4 + window.Random.Text:GetStringWidth()), 0)
end
placeRandom()
ns.Skin.Apply(placeRandom)
window.Answers = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
window.Answers:SetPoint("RIGHT", window.Random, "LEFT", -10, 0)

-- The award --------------------------------------------------------------------------------------

window.GPLabel = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
window.GPLabel:SetPoint("LEFT", window, "BOTTOMLEFT", RIGHT_LEFT, RIGHT_AWARD_Y)
window.GPLabel:SetText(L["GP"])
window.GP = Dialogs.CreateInput(window, 60, GP_LETTERS)
local function placeGP(inset)
    window.GP:ClearAllPoints()
    window.GP:SetPoint("LEFT", window.GPLabel, "RIGHT", 10 + inset, 0)
end
placeGP(6)
ns.Skin.Apply(function() placeGP(0) end)
window.GP:SetScript("OnTextChanged", function(self, userInput)
    if not userInput then return end
    award.gp, award.edited = ns.Prices.Parse(self:GetText()), true
    window:Refresh()
end)

-- An item without a price: the GP typed for its award kept as its price, as /prorata item does; temporary while
-- ticked (ticked again for each item), confirmed later in the Items tab. Right of the GP it is about.
local temporaryPrice, temporaryPriceItem = true, nil
window.KeepPrice = Dialogs.CreateCheckbox(window, L["Temporary price"], window.GP, "RIGHT", 12, 0)
window.KeepPrice:SetScript("OnClick", function(self) temporaryPrice = self:GetChecked() == true end)
window.KeepPrice:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(L["Temporary price"], 1, 1, 1)
    GameTooltip:AddLine(L["The GP typed becomes the item's price. Ticked, it's temporary: confirm it later in the Items tab, and the awards made at it get the confirmed price."],
        nil, nil, nil, true)
    GameTooltip:Show()
end)
window.KeepPrice:SetScript("OnLeave", GameTooltip_Hide)

window.AwardButton = Dialogs.CreateButton(window, L["Award"])
window.AwardButton:SetPoint("LEFT", window.GP, "RIGHT", 10, 0)

window.Others = Dialogs.CreateDropdown(window, 170)
window.Others:SetPoint("LEFT", window.AwardButton, "RIGHT", 8, 0)
window.Others:SetDefaultText(L["Other award"])

-- An item's award undone, from its right-click menu, asked first: the item comes back without a winner, chosen. A
-- changed award: its last change undone, the award as it was before back.
undoAward = function(item)
    local guild = Current.Guild()
    if not awardOf(guild, item) or not canUndo(item) then return end
    local id = item.entry --[[@as string]]
    local question = Dialogs.UndoQuestion(guild, id)
    if not question then return end
    -- The question is shown as a format: its % doubled.
    StaticPopup_ShowGenericConfirmation((question:gsub("%%", "%%%%")), function()
        -- The same award, still there.
        if item.entry ~= id or not canUndo(item) then return end
        guild = Current.Guild()
        local winner = awardOf(guild, item).players[1]
        local undone = Dialogs.UndoAward(guild, id)
        if not undone then
            ns.Changed()
            return
        end
        -- Given already: whoever got it keeps it until the item is awarded again, then trades it.
        if item.given or item.traded then item.holder, item.traded = winner, nil end
        if item.holder and item.holder ~= Current.Player() then
            Comm.Send(Loot.HandOverMessage(item.drop, nil))
        end
        item.toGive, item.giving, item.given, item.toSelf, item.awardPriority = false, nil, false, nil, nil
        item.frozen = nil
        selected, chosen, award.edited = item, nil, false
        ns.Changed()
    end)
end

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
    local price, set = Current.Price(rulesetOf(guild), link, use)
    if not price then return nil end
    return Prices.ForOutcome(Prices.Settings(rulesetOf(guild)), price, outcome), set
end

-- Sending ----------------------------------------------------------------------------------------

---An item's GPs for each answer, by use: none, then those of its slot; only none for a price set by hand.
---@param guild Prorata.Guild
---@param link string
---@return Prorata.LootGPs
local function gpsOf(guild, link)
    local gps = {}
    local uses = { "" }
    local item = Current.Item(link)
    local _, set = Current.Price(rulesetOf(guild), link)
    if item and not set then
        for _, use in ipairs(Prices.Uses(item.slot, Prices.Settings(rulesetOf(guild)))) do uses[#uses + 1] = use end
    end
    for _, use in ipairs(uses) do
        local asked = use ~= "" and use or nil
        local need = gpFor(guild, link, "need", asked)
        if need then
            gps[use] = { need = need, offSpec = gpFor(guild, link, "offSpec", asked) or 0,
                greed = gpFor(guild, link, "greed", asked) or 0 }
        end
    end
    return gps
end

---The group's priorities in the roster, ranked as candidates who'd all need it; no rank for a guest.
---@param guild Prorata.Guild
---@return Prorata.LootPriority[]
local function groupPriorities(guild)
    local members, names = {}, {}
    for _, member in ipairs(Current.GroupMembers()) do
        members[#members + 1] = { guid = member.guid, response = "need", roll = 0 }
        names[member.guid] = member.name
    end
    local list = {}
    for _, c in ipairs(Loot.Rank(guild, roster, members)) do
        list[#list + 1] = { name = names[c.guid], priority = c.priority, rank = c.member and c.rank or nil }
    end
    return list
end

---The answer time for this loot: typed, else the setting's.
---@return integer
local function answerTime()
    return answerSeconds or ns.settings.loot.answerTime
end

local ticker

---Each second while answers are open: the time left, and the answers closing when it's up.
local function tick()
    local open = false
    for _, item in ipairs(items) do
        -- Waiting to send: its time counts once its message left.
        if item.open and not item.waiting and GetTime() >= item.ends then
            closeAnswers(item)
            if window:IsShown() then window:Refresh() end
        end
        open = open or item.open == true
    end
    if window:IsShown() then window:ShowTimes() end
    if not open and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

-- Defined with the giving, which knows the loot's slots: those who can't get an item set to pass, by reason.
---@type fun(guild: Prorata.Guild, item: Prorata.LootItem): table<Prorata.LootIneligible, string[]>
local markIneligible

---Sends items to the group, the group's priorities first; each one's answers open for the answer time, counted from
---when its message leaves: it waits to send until then (behind the others, or while the game blocks add-on messages).
---An item sent again starts without candidates; those who can't get it pass, and their popup says so.
---@param list Prorata.LootItem[]
local function send(list)
    local guild = Current.Guild()
    if not roster or not list[1] then return end
    for _, message in ipairs(Loot.PriorityMessages(groupPriorities(guild))) do Comm.Send(message) end
    local seconds = answerTime()
    for _, item in ipairs(list) do
        if item.id then
            item.candidates = {}
            fillCandidates(guild, item)
            if item == selected then chosen, award.edited = nil, false end
        end
        sentCount = sentCount + 1
        -- Its drop in its name: the group's windows find it in their list.
        item.id = ("%s#%d"):format(item.drop, sentCount)
        item.sentAt, item.ends, item.open = nil, nil, true
        item.waiting = true
        item.closed = item.random and { offSpec = true, greed = true } or Loot.Closed(Prices.Settings(rulesetOf(guild)))
        -- Those who can't get it first: their popup opens without the answers, even when the item waits behind them.
        local ineligible = {}
        for reason, names in pairs(markIneligible(guild, item)) do
            if names[1] then
                for _, message in ipairs(Loot.IneligibleMessages(item.id, reason, names)) do
                    ineligible[#ineligible + 1] = message
                    Comm.Send(message)
                end
            end
        end
        -- A random roll without GPs: an older version shows need and pass. Its time counts from when it leaves, as
        -- the popups count theirs from when it comes: at once, or later when it waits.
        local id = item.id
        local gps, rosterName = item.random and {} or gpsOf(guild, item.link), guild.rosters[roster].name
        told[item] = { ineligible = ineligible, gps = gps, rosterName = rosterName }
        local message = Comm.Send(Loot.RollMessage(item.id, seconds, gps, rosterName, item.link, item.closed,
            item.random), false, function()
            if item.id ~= id or not item.waiting then return end
            sending[item] = nil
            item.waiting, item.sentAt, item.ends = nil, GetTime(), GetTime() + seconds
            if window:IsShown() then window:Refresh() end
            schedulePublish()
        end)
        -- Gone at once, as it goes without waiting: nothing to take back.
        if item.waiting then sending[item] = message end
    end
    if not ticker then ticker = C_Timer.NewTicker(1, tick) end
    window:Refresh()
end

---The items that can be sent: without a winner, not sent yet, not ignored.
---@return Prorata.LootItem[]
local function unsent()
    local guild, list = Current.Guild(), {}
    for _, item in ipairs(items) do
        if not item.id and not awardOf(guild, item) and not isIgnored(guild, item) then list[#list + 1] = item end
    end
    return list
end

window.RollAll:SetScript("OnClick", function() send(unsent()) end)

-- Not sent: sends it. Open: closes its answers. Closed: sends it again, its answers cleared.
window.SendButton:SetScript("OnClick", function()
    local item = selected
    if not item then return end
    if item.open then
        closeAnswers(item)
        window:Refresh()
    else
        send({ item })
    end
end)

-- The players' messages: an item received, an answer.
Comm.On("K", function(body, sender)
    for _, id in ipairs(Loot.Split(body, ",")) do
        for _, item in ipairs(items) do
            if item.id == id and item.open then
                Current.Record(Current.Guild(), { sender })
                addCandidate(item, sender.guid).addon = true
            end
        end
    end
    if window:IsShown() then window:Refresh() end
    schedulePublish()
end)

Comm.On("A", function(body, sender)
    local id, response, tank, offHand = Loot.ParseAnswer(body)
    if not id then return end
    for _, item in ipairs(items) do
        if item.id == id and item.open then
            Current.Record(Current.Guild(), { sender })
            local candidate = addCandidate(item, sender.guid)
            -- Not eligible: their answer doesn't count.
            if candidate.notEligible then
                candidate.addon = true
                closeIfAllAnswered(item)
                return
            end
            candidate.addon, candidate.byHand = true, false
            -- An answer the ruleset turned off, from an older version: a pass.
            if item.closed and item.closed[response] then response, tank, offHand = "pass", false, false end
            -- Need as a tank by their group role; off-spec as a tank as they say; the off-hand as they say. On a random
            -- roll, no use.
            if response == "need" then tank = sender.tank end
            if item.random then tank, offHand = false, false end
            candidate.response, candidate.tank, candidate.offHand = response, tank, offHand
            candidate.answered = { response = response, tank = tank, offHand = offHand }
            candidate.roll = candidate.roll or Loot.Roll(item.candidates)
            if item == selected then award.edited = false end
            if window:IsShown() then window:Refresh() end
            schedulePublish()
            closeIfAllAnswered(item)
            return
        end
    end
end)

-- Showing the list to the group -----------------------------------------------------------------

-- What the group was last told of each item, by drop: only what changed is told again.
---@type table<string, { item: string?, candidates: table<string, string>?, winner: string? }>
local published = {}
local publishing = false

---Tells the group what changed in the list, as its master looter: the items listed, their candidates and winner, the
---items taken off. The players' Prorata shows it to them. Sent after the other messages, the popups' first. An item's
---answers opening and closing, the group reads from the popups' own messages (R, C); its candidates, with their rolls,
---come once they close: those who answered, or can win (set by hand). The whole list, said again for a player who
---asks, gives each item's state.
local function publishNow()
    if not ns.data or not isMasterLooter() or not ns.Current.InGroup() then return end
    local guild = Current.Guild()
    if tellList then
        tellList = false
        local drops = {}
        for _, item in ipairs(items) do drops[#drops + 1] = item.drop end
        for _, message in ipairs(Loot.ListMessages(drops)) do Comm.Send(message, true) end
    end
    local present = {}
    -- The items, before what is said of them.
    for _, item in ipairs(items) do
        local drop = item.drop
        present[drop] = true
        local said = published[drop] or {}
        published[drop] = said
        local itemKey = ("%s;%s"):format(roster or "", item.link)
        if said.item ~= itemKey then
            said.item = itemKey
            local state = stateOf(item)
            -- The end as server time: right however long the message waits.
            local ends = state == "o" and GetServerTime() + math.max(0, math.ceil((item.ends or 0) - GetTime())) or nil
            Comm.Send(Loot.ViewItemMessage({ drop = drop, roster = roster or "", state = state, ends = ends,
                id = state ~= "n" and item.id or "", link = item.link }), true)
        end
    end
    -- The winners, with their priority right after the award, kept: a later award doesn't change what this one says.
    -- The windows set that priority wherever the winner is a candidate: not told again with the candidates.
    for _, item in ipairs(items) do
        local said = published[item.drop]
        local entry = awardOf(guild, item)
        if entry and item.awardPriority == nil and roster then
            local balance = ns.Standings.Balances(guild, roster)[entry.players[1]] or { ep = 0, gp = 0 }
            item.awardPriority = ns.Standings.Priority(balance.ep, balance.gp, guild.rosters[roster].settings.baseGP)
        elseif not entry then
            item.awardPriority = nil
        end
        local message = Loot.WinnerMessage(item.drop, entry and { guid = entry.players[1], outcome = entry.outcome,
            use = entry.use, gp = entry.amount, priority = item.awardPriority } or nil)
        if (said.winner or ("W;" .. item.drop)) ~= message then
            said.winner = message
            Comm.Send(message, true)
            if entry and item.awardPriority then
                for _, other in ipairs(items) do
                    local otherSaid = published[other.drop]
                    local part = otherSaid.candidates and otherSaid.candidates[entry.players[1]]
                    if part and not awardOf(guild, other) then
                        otherSaid.candidates[entry.players[1]] = Loot.PartWithPriority(part, item.awardPriority)
                    end
                end
            end
        end
    end
    -- The candidates, once an item's answers close.
    for _, item in ipairs(items) do
        local said = published[item.drop]
        local state = stateOf(item)
        if state == "o" then
            -- Sent again: its candidates start over.
            said.candidates = nil
        elseif state == "c" and not (said.candidates and awardOf(guild, item)) then
            -- Awarded once told: its candidates stay as they were at its award.
            -- With what this window ranks them by, which the windows rank alike: a priority changed is told again,
            -- but a winner's, which their winner message gave. All of them the first time or when one is gone, else
            -- those changed.
            local byGuid = {}
            for _, c in ipairs(item.candidates) do
                ---@cast c Prorata.LootCandidate
                if c.answered or c.byHand or c.notEligible or Loot.CanWin(c.response) then byGuid[c.guid] = c end
            end
            -- Without a roster: no priority to rank by.
            local ranking = roster and rankingOf(guild, item) or item.candidates
            local list, parts, changed, gone = {}, {}, {}, false
            for _, r in ipairs(ranking) do
                ---@cast r Prorata.RankedCandidate
                local c = byGuid[r.guid]
                if c then
                    local view = { guid = c.guid, response = c.response, roll = c.roll, tank = c.tank,
                        offHand = c.offHand, addon = c.addon, byHand = c.byHand and (not c.answered or changedByHand(c)),
                        priority = roster and not item.random and r.priority or nil,
                        belowMinEP = roster and r.belowMinEP or nil, guest = roster and not r.member or nil,
                        notEligible = c.notEligible, random = item.random }
                    list[#list + 1] = view
                    parts[c.guid] = Loot.CandidatePart(view)
                    if said.candidates and said.candidates[c.guid] ~= parts[c.guid] then
                        changed[#changed + 1] = view
                    end
                end
            end
            for guid in pairs(said.candidates or {}) do
                if not parts[guid] then gone = true end
            end
            local messages = (not said.candidates or gone) and Loot.CandidateMessages(item.drop, list)
                or Loot.CandidateMessages(item.drop, changed, true)
            for _, message in ipairs(messages) do Comm.Send(message, true) end
            said.candidates = parts
        end
    end
    for drop in pairs(published) do
        if not present[drop] then
            published[drop] = nil
            Comm.Send("D;" .. drop, true)
        end
    end
end

schedulePublish = function()
    if publishing then return end
    publishing = true
    C_Timer.After(1, function()
        publishing = false
        publishNow()
    end)
end

-- A player who joined, or came back, asks for the whole list: said again for everyone, at most every 15 seconds (a
-- group zoning in after a wipe asks all at once); those asking meanwhile get the next one.
local FULL_EVERY = 15
local lastFull, fullWaiting = -FULL_EVERY, false
local function publishAll()
    lastFull, fullWaiting = GetTime(), false
    published, tellList = {}, true
    schedulePublish()
end
Comm.On("Q", function()
    if not isMasterLooter() or fullWaiting then return end
    local wait = lastFull + FULL_EVERY - GetTime()
    if wait <= 0 then
        publishAll()
    else
        fullWaiting = true
        C_Timer.After(wait, publishAll)
    end
end)

-- A player whose add-on messages were blocked asks what is open, once the block ends: the items whose answers are
-- open are said again, with the time left, the group's priorities and who can't get them first; nothing when none is.
-- Those asking while it waits to go get it too.
local tellingOpen = false
Comm.On("O", function()
    if not isMasterLooter() or tellingOpen or not roster then return end
    local guild = Current.Guild()
    local open = {}
    for _, item in ipairs(items) do
        if item.open and not item.waiting and told[item] and item.ends - GetTime() >= 1 then open[#open + 1] = item end
    end
    if not open[1] then return end
    ns.Perf.Log(("asked what is open: %d items said again"):format(#open))
    tellingOpen = true
    for _, message in ipairs(Loot.PriorityMessages(groupPriorities(guild))) do Comm.Send(message) end
    for i, item in ipairs(open) do
        local sent = told[item]
        for _, message in ipairs(sent.ineligible) do Comm.Send(message) end
        local onSent = i == #open and function() tellingOpen = false end or nil
        Comm.Send(Loot.RollMessage(item.id, math.floor(item.ends - GetTime()), sent.gps, sent.rosterName, item.link,
            item.closed, item.random), false, onSent)
    end
end)

-- Giving -----------------------------------------------------------------------------------------

-- The game's loot window is open.
local lootOpen = false

---@type table<string, true> the bodies in the loot open now, by GUID
local lootSources = {}

---The item's slot in the loot open now: its own slot if it still holds it, else the first slot of the same body
---holding the same item; nil when its body's loot isn't open.
---@param item Prorata.LootItem
---@return integer?
local function lootSlotOf(item)
    if not lootOpen or not item.source then return nil end
    local function holds(slot)
        local source = GetLootSourceInfo and GetLootSourceInfo(slot) or ""
        return GetLootSlotLink(slot) == item.link and source == item.source
    end
    if item.slot and item.slot <= GetNumLootItems() and holds(item.slot) then return item.slot end
    for slot = 1, GetNumLootItems() do
        if holds(slot) then return slot end
    end
end

---The player's index among those who can receive the slot by master loot; nil when they can't (too far, not
---eligible). The game gives "Name", or "First Surname" on Forever.
---@param slot integer
---@param guid string
---@return integer?
local function masterLootIndexOf(slot, guid)
    local member = groupMember(guid)
    if not member then return nil end
    local short = member.unit and UnitName(member.unit)
    for index = 1, 40 do
        local name = GetMasterLootCandidate(slot, index)
        if name then
            local plain = Ambiguate and Ambiguate(name, "none") or name
            if name == member.name or plain == member.name or (short and (name == short or plain == short)) then
                return index
            end
        end
    end
end

-- The game's class names, as its tooltips write them, to their file names.
---@type table<string, string>?
local classNames

---@return table<string, string>
local function classNamesMap()
    if classNames then return classNames end
    classNames = {}
    for _, names in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
        for file, name in pairs(names) do classNames[name] = file end
    end
    if C_CreatureInfo and C_CreatureInfo.GetClassInfo then
        for classID = 1, 20 do
            local info = C_CreatureInfo.GetClassInfo(classID)
            if info then classNames[info.className] = info.classFile end
        end
    end
    return classNames
end

---The classes an item is for, from its tooltip; nil for any class, or when the game doesn't say.
---@param link string
---@return table<string, true>?
local function allowedClasses(link)
    if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink and ITEM_CLASSES_ALLOWED) then return nil end
    local data = C_TooltipInfo.GetHyperlink(link)
    local lines = {}
    for _, line in ipairs(data and data.lines or {}) do
        if line.leftText then lines[#lines + 1] = line.leftText end
    end
    return Loot.AllowedClasses(lines, ITEM_CLASSES_ALLOWED, LIST_DELIMITER or ", ", classNamesMap())
end

local BIND_ON_PICKUP = Enum and Enum.ItemBind and Enum.ItemBind.OnAcquire or 1

-- Those who can't get an item: a soulbound item the game won't give them by master loot (it binds to whoever loots
-- it, who can trade it only to those who could have looted it), checked while its body's loot is open; an item for
-- other classes than theirs. They pass, and their answers don't count.
markIneligible = function(guild, item)
    local out = { loot = {}, class = {} }
    local bindType = select(14, C_Item.GetItemInfo(item.link))
    local slot = bindType == BIND_ON_PICKUP and lootSlotOf(item) or nil
    local classes = allowedClasses(item.link)
    for _, candidate in ipairs(item.candidates) do
        ---@cast candidate Prorata.LootCandidate
        local member = groupMember(candidate.guid)
        local reason
        if member and slot and not masterLootIndexOf(slot, candidate.guid) then
            reason = "loot"
        elseif classes then
            local class = Lists.ClassOf(guild, candidate.guid) or (member and member.class)
            if class and not classes[class] then reason = "class" end
        end
        if reason then
            candidate.response, candidate.notEligible, candidate.byHand = "pass", true, false
            candidate.roll = candidate.roll or Loot.Roll(item.candidates)
            if member then out[reason][#out[reason] + 1] = member.name end
        end
    end
    return out
end

---Gives an awarded item to its winner by master loot, when its body's loot is open; else it waits for it.
---@param item Prorata.LootItem
local function give(item)
    local guild = Current.Guild()
    local entry = awardOf(guild, item)
    if not entry or not item.toGive or item.giving or not isMasterLooter() then return end
    local slot = lootSlotOf(item)
    if not slot then return end
    local winner = entry.players[1]
    local index = masterLootIndexOf(slot, winner)
    local toSelf = false
    -- The winner can't receive it (out of range, out of the instance): to your bags, to trade to them.
    if not index then
        index = masterLootIndexOf(slot, Current.Player())
        if not index then
            ns.Print(L["%s can't receive %s by master loot now (too far away?): open the loot again to give it."]
                :format(ns.Characters.Name(guild, winner), item.link))
            return
        end
        toSelf = true
        ns.Print(L["%s can't receive %s by master loot (too far away, or out of the instance): it goes to your bags."]
            :format(ns.Characters.Name(guild, winner), item.link))
    end
    item.giving, item.toSelf = slot, toSelf or nil
    GiveMasterLoot(slot, index)
end

---Tells the group, after the award, how an awarded item that left its loot reaches its winner: by trade with you, from
---your bags, or with whoever has it. Nothing when you won it yourself and have it.
---@param item Prorata.LootItem
local function sayHandOver(item)
    local guild = Current.Guild()
    local entry = awardOf(guild, item)
    if not entry then return end
    local winner = ns.Characters.Name(guild, entry.players[1])
    local text
    if toTrade(item, entry) then
        text = L["%s: %s, trade with %s to get it."]:format(item.link, winner, ns.Characters.Name(guild, Current.Player()))
    elseif item.holder then
        if item.holder ~= Current.Player() then
            text = L["%s: %s, trade it to %s."]:format(item.link, ns.Characters.Name(guild, item.holder), winner)
        end
    elseif not inBags(item) then
        text = L["%s: whoever has it, trade it to %s."]:format(item.link, winner)
    end
    if not text then return end
    ns.Print(text)
    Dialogs.Announce(text)
end

---An item gone from its body's loot without Prorata giving it: given in the game's own menu, looted into your bags,
---or given by the game. Awarded and waiting to be given, its winner now gets it by trade.
---@param item Prorata.LootItem
local function leaveLoot(item)
    if item.left or item.given then return end
    item.left = true
    if item.toGive then
        item.toGive = false
        -- The bags change after the loot: said once they have.
        C_Timer.After(1, function()
            sayHandOver(item)
            if window:IsShown() then window:Refresh() end
        end)
    end
end

---Awards the chosen item, or another one, says it, and goes on to the next item without a winner.
---@param guid string
---@param outcome Prorata.Outcome
---@param amount number? nil for disenchant and bank
---@param use Prorata.Use?
---@param temporary boolean? at a temporary price: its GP follows the item's price until it is confirmed
---@param target Prorata.LootItem? the item, the chosen one by default
---@param carries { mark: true?, recipient: true? }? to the bank or to disenchant, in a session: the award also makes
---its player the session's (`recipient`), or gives the next ones of the item, this raid, to the same (`mark`); one entry
---for all; undoing the award leaves them as they are (Sessions.ApplyAward)
local function awardItem(guid, outcome, amount, use, temporary, target, carries)
    local guild = Current.Guild()
    local item = target or selected
    if not item or not roster then return end
    local candidate = candidateOf(item, guid)
    -- Awarded again after an undo: in the raid it dropped in, even ended.
    local open = Current.SessionOf(guild, roster)
    local session = Loot.EarlierSession(guild, roster, item.firstAward) or open
    if carries and session ~= open then
        -- The choices are this raid's: on their own entries, as an award for another raid can't carry them.
        local itemID = Current.ItemID(item.link)
        local role = outcome --[[@as Prorata.RecipientRole]]
        if carries.recipient then Current.SetRecipient(guild, open, role, guid) end
        if carries.mark and itemID then
            Current.SetItemMark(guild, open, select(2, ns.Rulesets.OfRoster(guild, roster)), itemID, item.link, role,
                true)
        end
        carries = nil
    end
    -- Its ranking as it is before the award: kept, so that the award doesn't change it.
    item.frozen = Loot.Rank(guild, roster, item.candidates, item.random)
    local id = ns.Ledger.Award(guild, roster, guid, item.link, outcome, amount, Current.Now(), Current.Player(),
        { use = use, session = session, roll = candidate and candidate.roll,
            unique = "drop:" .. item.drop, temporary = amount and temporary or nil,
            mark = carries and carries.mark or nil, recipient = carries and carries.recipient or nil })
    if not id then
        item.frozen = nil
        return
    end
    item.entry = id
    item.firstAward = item.firstAward or id
    withdraw(item)
    if item.holder then
        -- Given already: back to whoever has it, or traded by them to the winner.
        if guid == item.holder then
            item.given, item.holder = true, nil
        elseif item.holder ~= Current.Player() then
            Comm.Send(Loot.HandOverMessage(item.drop, { holder = item.holder, winner = guid, link = item.link }))
        end
    elseif item.source and isMasterLooter() and not item.left then
        -- Looted as master looter: given to the winner now, or once its body's loot is open.
        item.toGive = true
        give(item)
    end
    local text = Dialogs.AwardedText(guild, guild.entries[id])
    ns.Print(text)
    Dialogs.Announce(text)
    -- Out of the loot already: by trade.
    if item.left or item.holder then sayHandOver(item) end
    -- Another item given (automatically): the one chosen stays, unless awarded.
    if item == selected or not selected or awardOf(guild, selected) then
        selected, chosen, award.edited = nil, nil, false
        for _, other in ipairs(items) do
            if not awardOf(guild, other) and not isIgnored(guild, other) then
                selected = other
                break
            end
        end
    end
    ns.Changed()
end

window.AwardButton:SetScript("OnClick", function()
    local guild = Current.Guild()
    local candidate = selected and chosen and candidateOf(selected, chosen)
    if not candidate or not Loot.CanWin(candidate.response) then return end
    ---@cast selected Prorata.LootItem
    -- A random roll: no GP.
    if selected.random then
        awardItem(candidate.guid, "random")
        return
    end
    if not award.gp then return end
    local use = useOf(guild, selected.link, candidate.guid, candidate.tank, candidate.offHand, candidate.response)
    -- A GP typed is the same whatever the use.
    if award.edited then use = nil end
    local item, gp, outcome = selected, award.gp, candidate.response --[[@as Prorata.Outcome]]
    -- Without a price: the price this GP is the share of, to keep.
    local settings = Prices.Settings(rulesetOf(guild))
    local share = Prices.Share(settings, outcome)
    local keep = window.KeepPrice:IsShown() and Current.Can("config") and share > 0
        and Prices.Round(settings, gp / share) or nil
    local temporary = keep and temporaryPrice or nil
    -- At a temporary price: the one kept as temporary, the one set as temporary already, or none at all.
    awardItem(candidate.guid, outcome, gp, use,
        temporary or (not keep and Current.IsTemporary(rulesetOf(guild), item.link)))
    local id = Current.ItemID(item.link)
    if keep and id and awardOf(guild, item)
        and Current.SetItemPrice(guild, select(2, ns.Rulesets.OfRoster(guild, roster)), id, keep, temporary) then
        ns.Print((temporary and L["%s: temporary price set to %s GP, whatever its use."]
            or L["%s: price set to %s GP, whatever its use."]):format(item.link, Prices.Show(keep)))
        ns.Changed()
    end
end)

-- Disenchant and bank to their players, chosen the first time; or the item to another player of the group.
window.Others:SetupMenu(function(_, root)
    if not ns.data then return end
    local guild = Current.Guild()
    if not selected or awardOf(guild, selected) or not roster then return end
    local members = Current.GroupMembers()
    for _, outcome in ipairs({ "disenchant", "bank" }) do
        local label = outcome == "disenchant" and L["Disenchant"] or L["Bank"]
        local recipient = recipientOf(guild, outcome --[[@as Prorata.RecipientRole]])
        -- The player from now on: in a session, carried by the award, one entry for both.
        local function giveTo(member)
            Current.Record(guild, { member })
            local session = Current.SessionOf(guild, roster)
            if session then
                awardItem(member.guid, outcome --[[@as Prorata.Outcome]], nil, nil, nil, nil,
                    { recipient = member.guid ~= recipient or nil })
                return
            end
            Current.SetRecipient(guild, nil, outcome --[[@as Prorata.RecipientRole]], member.guid)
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
    -- Given to a player chosen, for no reason: no GP, as disenchant and bank.
    local another = root:CreateButton(L["Another player of the group"])
    for _, member in ipairs(members) do
        another:CreateButton(Lists.ClassColoredName(member.name, member.class), function()
            Current.Record(guild, { member })
            awardItem(member.guid, "given")
        end)
    end
end)

-- When it drops ----------------------------------------------------------------------------------

-- What happens to the chosen item each time it drops: rolled as usual, given at once to the bank or to disenchant, or
-- ignored. Each choice in the menu is for this raid only; unticking the box saves it for every raid in the ruleset,
-- asked first, by those who may change the prices. The box shows what decides: unticked, and greyed, for the choice
-- saved; it can't be ticked again, a saved choice changed only for this raid in the menu, or in the Items tab.
local ROLE_LABELS = { bank = L["Bank"], disenchant = L["Disenchant"] }

---Gives an item just looted to the bank or to disenchant, as it is set to when it drops; once only, when it is
---added: an award undone isn't made again.
---@param guild Prorata.Guild
---@param item Prorata.LootItem
---@return boolean awarded
local function autoAward(guild, item)
    if not roster or not isMasterLooter() or awardOf(guild, item) then return false end
    local mark = markOf(guild, item)
    local recipient = mark and mark ~= "ignore" and recipientOf(guild, mark)
    if not recipient then return false end
    awardItem(recipient, mark --[[@as Prorata.Outcome]], nil, nil, nil, item)
    return awardOf(guild, item) ~= nil
end

---Sets what happens to the chosen item when it drops, to its bank or disenchant player (chosen now when a member is
---given), then gives it to them now when it has no winner yet; ignored, its answers close if sent. Given now in a
---session, the award carries this raid's choice and the player chosen: one entry.
---@param mark "bank"|"disenchant"|"ignore"|nil nil: rolled as usual
---@param member Prorata.GroupMember? who gets the bank's items, or those to disenchant, from now on
local function setWhen(mark, member)
    local guild, item = Current.Guild(), selected
    local id = item and Current.ItemID(item.link)
    if not item or not id or not roster then return end
    local session = Current.SessionOf(guild, roster)
    local ruleset, rulesetId = ns.Rulesets.OfRoster(guild, roster)
    if mark and member then Current.Record(guild, { member }) end
    local current = mark and mark ~= "ignore" and recipientOf(guild, mark)
    local recipient = mark and mark ~= "ignore" and (member and member.guid or current)
    if session and recipient and not awardOf(guild, item) then
        ---@cast mark "bank"|"disenchant"
        local raid, changes = Current.RaidMarkChange(guild, session, ruleset, id, item.link, mark)
        -- Back to the ruleset's: this raid's other choice taken off, which no award can carry.
        if changes and raid == nil then Current.SetItemMark(guild, session, rulesetId, id, item.link, mark, true) end
        awardItem(recipient, mark --[[@as Prorata.Outcome]], nil, nil, nil, nil,
            { mark = changes and raid ~= nil or nil, recipient = recipient ~= current or nil })
        return
    end
    if mark and member then Current.SetRecipient(guild, session, mark, member.guid) end
    Current.SetItemMark(guild, session, rulesetId, id, item.link, mark, true)
    if mark == "ignore" then
        withdraw(item)
        ns.Changed()
        return
    end
    local to = mark and recipientOf(guild, mark)
    if to and not awardOf(guild, item) then
        awardItem(to, mark --[[@as Prorata.Outcome]])
    else
        ns.Changed()
    end
end

window.WhenLabel = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
window.WhenLabel:SetPoint("LEFT", window, "BOTTOMLEFT", RIGHT_LEFT, WHEN_Y)
window.WhenLabel:SetText(L["When it drops"])
window.When = Dialogs.CreateDropdown(window, 220)
window.When:SetPoint("LEFT", window.WhenLabel, "RIGHT", 10, 0)
window.When:SetSelectionText(function()
    if not ns.data then return L["Roll as usual"] end
    local guild = Current.Guild()
    local mark, source
    if selected then mark, source = markOf(guild, selected) end
    if not mark then return L["Roll as usual"] end
    if mark == "ignore" then return L["Ignore"] end
    local recipient = recipientOf(guild, mark)
    local text = recipient and L["%s: %s"]:format(ROLE_LABELS[mark], ns.Characters.Name(guild, recipient))
        or ROLE_LABELS[mark]
    return source == "rule" and L["%s (rule)"]:format(text) or text
end)
window.When:SetupMenu(function(_, root)
    if not ns.data then return end
    local guild = Current.Guild()
    if not selected or not roster then return end
    local current = markOf(guild, selected)
    root:CreateRadio(L["Roll as usual"], function() return current == nil end, function() setWhen(nil) end)
    for _, mark in ipairs({ "bank", "disenchant" }) do
        ---@cast mark Prorata.ItemMark
        local recipient = recipientOf(guild, mark)
        local function isCurrent() return current == mark end
        if recipient then
            root:CreateRadio(L["%s: %s"]:format(ROLE_LABELS[mark], ns.Characters.Name(guild, recipient)), isCurrent,
                function() setWhen(mark) end)
        else
            -- Nobody yet: chosen first, for the raid.
            local who = root:CreateRadio(ROLE_LABELS[mark], isCurrent, function() end)
            who:CreateTitle(mark == "bank" and L["Who gets the bank's items?"] or L["Who disenchants?"])
            for _, member in ipairs(Current.GroupMembers()) do
                who:CreateButton(Lists.ClassColoredName(member.name, member.class), function() setWhen(mark, member) end)
            end
        end
    end
    root:CreateRadio(L["Ignore"], function() return current == "ignore" end, function() setWhen("ignore") end)
end)
window.RaidOnly = Dialogs.CreateCheckbox(window, L["This raid only"], window.When, "RIGHT", 12, 0)
-- Asking before saving for good, by the choice and with the ruleset named once the guild has several.
local SAVE_QUESTIONS = {
    ignore = { L["From now on, ignore %s in every raid?"], L["From now on, ignore %s in every raid of the ruleset %s?"] },
    bank = { L["From now on, give %s to the bank in every raid?"],
        L["From now on, give %s to the bank in every raid of the ruleset %s?"] },
    disenchant = { L["From now on, give %s to disenchant in every raid?"],
        L["From now on, give %s to disenchant in every raid of the ruleset %s?"] },
    roll = { L["From now on, roll %s as usual in every raid?"],
        L["From now on, roll %s as usual in every raid of the ruleset %s?"] },
}

---Saves this raid's choice for the chosen item in the ruleset, for every raid, once confirmed.
local function saveWhen()
    local guild, item = Current.Guild(), selected
    local id = item and Current.ItemID(item.link)
    if not item or not id or not roster or not Current.Can("config") then return end
    local mark, source = markOf(guild, item)
    if source ~= "raid" then return end
    local _, rulesetId = ns.Rulesets.OfRoster(guild, roster)
    local questions = SAVE_QUESTIONS[mark or "roll"]
    local text = #ns.Rulesets.List(guild) > 1
        and questions[2]:format(item.link, Current.RulesetName(guild, rulesetId)) or questions[1]:format(item.link)
    StaticPopup_ShowGenericConfirmation((text:gsub("%%", "%%%%")), function()
        if not ns.data or not Current.Can("config") or selected ~= item or not roster then return end
        local now, nowSource = markOf(guild, item)
        if nowSource ~= "raid" or now ~= mark then return end
        Current.SetItemMark(guild, Current.SessionOf(guild, roster), rulesetId, id, item.link, mark, false)
        ns.Changed()
    end)
end

window.RaidOnly:SetScript("OnClick", function()
    -- The box shows what decides until the question is answered.
    window:Refresh()
    saveWhen()
end)

-- Refresh ----------------------------------------------------------------------------------------

---Shows the items, the chosen one's candidates ranked, the GP for the chosen candidate.
function window:Refresh()
    dropOtherSandboxes()
    local guild = Current.Guild()
    if roster and (not guild.rosters[roster] or guild.rosters[roster].archived) then roster = nil end
    -- Your open session, as its leader or master looter, decides the roster; else the one your group plays, its leader
    -- gone until someone takes it over.
    local session = ns.Sessions.RoleOf(guild, Current.Player())
    if session and Current.Refuses(guild, session) then session = nil end
    if session then Current.TakeAhead(guild) end
    local mine = session ~= nil
    session = session or Current.GroupRaid(guild)
    local sessionRoster = session and guild.sessions[session].roster
    if sessionRoster and roster ~= sessionRoster then roster, award.edited = sessionRoster, false end
    self.Roster:SetEnabled(not sessionRoster)
    self.Session:SetText(sessionRoster and (mine and L["Your session is open on %s."]
        or L["Your group's session is open on %s."]):format(guild.rosters[sessionRoster].name) or "")
    self.Roster:GenerateMenu()
    self.Others:GenerateMenu()
    -- Sending and awarding: for a guild rank that handles EP and GP, the session's leader and master looter, or the
    -- group's master looter, with or without a session; the others see the items and candidates.
    local role = Current.SessionRole(guild, roster) ~= nil or isMasterLooter()
    local canHandle = Lists.SetAllowed(self.RollAll, "epgp", roster ~= nil and unsent()[1] ~= nil, nil, role)
    for _, region in ipairs({ self.AnswerLabel, self.AnswerTime, self.AnswerUnit, self.GPLabel, self.GP }) do
        region:SetShown(canHandle)
    end
    self.Clear:SetEnabled(items[1] ~= nil)

    -- The items.
    self.ItemsLabel:SetText(L["Items (%d)"]:format(#items))
    self.FillTrades:SetChecked(ns.settings.loot.fillTrades)
    itemsBox:SetDataProvider(CreateDataProvider(items), ScrollBoxConstants.RetainScrollPosition)
    self.NoItems:SetShown(items[1] == nil)
    self.NoItems:SetText(L["No item yet: loot one (%s and better), or shift-click one into the field below."]:format(
        _G["ITEM_QUALITY" .. lootThreshold() .. "_DESC"] or ""))

    -- The chosen item and its candidates: the group's players.
    for _, other in ipairs(items) do fillCandidates(guild, other) end
    local item = selected
    local entry = item and awardOf(guild, item)
    -- Ignored: neither sent nor awarded, until set otherwise.
    local ignored = item ~= nil and isIgnored(guild, item)
    local ranked = item and rankingOf(guild, item) or {}
    -- The first who can win, by default.
    if chosen and not (item and candidateOf(item, chosen) and Loot.CanWin(candidateOf(item, chosen).response)) then
        chosen = nil
    end
    if not chosen and ranked[1] and ranked[1].rank then chosen = ranked[1].guid end
    owners = item and item.random and Loot.Owners(guild, item.link) or {}
    waited = item and item.open and not item.waiting and waitedFor(item) or {}
    candidatesBox:SetDataProvider(CreateDataProvider(ranked), ScrollBoxConstants.RetainScrollPosition)
    self.NoCandidates:SetShown(ranked[1] == nil)
    self.NoCandidates:SetText(not item and L["Choose an item on the left."] or not roster and L["Choose the roster."] or "")
    self.SendButton:SetText(item and item.open and L["Close answers now"]
        or item and item.id and L["Send again"] or L["Send to the group"])
    Dialogs.FitButton(self.SendButton)
    Lists.SetAllowed(self.SendButton, "epgp", item ~= nil and roster ~= nil and not entry and not ignored
        and not item.waiting, nil, role)
    -- A random roll: chosen before sending, or before sending again.
    self.Random:SetChecked(item ~= nil and item.random == true)
    Lists.SetAllowed(self.Random, "epgp", item ~= nil and not item.open and not entry and not ignored, nil, role)
    self:ShowTimes()

    -- The GP for the chosen candidate: their response, as they use it.
    local candidate = item and chosen and candidateOf(item, chosen)
    if not award.edited then
        award.gp = nil
        if candidate and item and not item.random then
            local use = useOf(guild, item.link, candidate.guid, candidate.tank, candidate.offHand, candidate.response)
            award.gp = gpFor(guild, item.link, candidate.response --[[@as Prorata.Outcome]], use)
        end
        self.GP:SetText(award.gp and ns.Prices.Show(award.gp) or "")
    end
    local canAward = candidate ~= nil and not entry and not ignored and roster ~= nil
        and (award.gp ~= nil or item.random == true)
    self.AwardButton:SetText(candidate and L["Award to %s"]:format(ns.Characters.Name(guild, candidate.guid))
        or L["Award"])
    Dialogs.FitButton(self.AwardButton)
    Lists.SetAllowed(self.AwardButton, "epgp", canAward, nil, role)
    self.GP:SetEnabled(candidate ~= nil and not entry and not ignored and not item.random)
    -- Keeping the GP as the price: for an item without one, ticked again for each item; not for an outcome at 0%.
    if item ~= temporaryPriceItem then temporaryPrice, temporaryPriceItem = true, item end
    local noPrice = item ~= nil and not entry and not ignored and roster ~= nil and not item.random
        and Current.Price(rulesetOf(guild), item.link) == nil
    self.KeepPrice:SetChecked(temporaryPrice)
    local outcome = candidate and Loot.CanWin(candidate.response) and candidate.response --[[@as Prorata.Outcome]]
    local keepShown = Lists.SetAllowed(self.KeepPrice, "config",
        outcome and Prices.Share(Prices.Settings(rulesetOf(guild)), outcome) > 0 or false, noPrice and canHandle)
    -- The award after the GP, or after the box when it shows.
    self.AwardButton:ClearAllPoints()
    if keepShown then
        self.AwardButton:SetPoint("LEFT", self.KeepPrice.Text, "RIGHT", 12, 0)
    else
        self.AwardButton:SetPoint("LEFT", self.GP, "RIGHT", 10, 0)
    end
    Lists.SetAllowed(self.Others, "epgp", item ~= nil and roster ~= nil and not entry and not ignored, nil, role)
    -- When it drops: the box unticked for the choice saved; it can be unticked only for this raid's choice, by those who
    -- may change the prices.
    local source
    if item then source = select(2, markOf(guild, item)) end
    local canSave = Current.Can("config") and source == "raid"
    local whenShown = Lists.SetAllowed(self.When, "epgp", item ~= nil and roster ~= nil and Current.ItemID(item.link) ~= nil,
        nil, role)
    self.WhenLabel:SetShown(whenShown)
    self.RaidOnly:SetShown(whenShown)
    self.RaidOnly:SetChecked(source ~= "saved")
    self.RaidOnly:SetEnabled(canSave and self.When:IsEnabled())
    self.RaidOnly.Text:SetFontObject(canSave and "GameFontHighlight" or "GameFontDisable")
    self.When:GenerateMenu()

    if not roster then
        self.Status:SetText(L["Choose the roster."])
    elseif not item then
        self.Status:SetText(items[1] and L["Choose an item on the left."] or "")
    elseif entry and item.toGive then
        self.Status:SetText(L["Awarded: %s"]:format(Dialogs.AwardText(guild, entry)) .. "\n"
            .. L["To give by master loot: open its loot."])
    elseif toTrade(item, entry) then
        self.Status:SetText(L["Awarded: %s"]:format(Dialogs.AwardText(guild, entry)) .. "\n"
            .. L["In your bags: trade it to its winner."])
    elseif entry then
        self.Status:SetText(L["Awarded: %s"]:format(Dialogs.AwardText(guild, entry)))
    elseif ignored then
        self.Status:SetText(L["Ignored: it stays in the loot."])
    elseif item.random then
        self.Status:SetText(L["Random roll, no GP"])
    elseif candidate and not award.gp then
        self.Status:SetText(L["No price for this item: type the GP."])
    else
        self.Status:SetText("")
    end
    schedulePublish()
end

---The time left to answer: on each item's row, and over the chosen item's candidates.
function window:ShowTimes()
    local guild = Current.Guild()
    itemsBox:ForEachFrame(function(row)
        ---@cast row Prorata.LootItemRow
        row.Status:SetText(itemStatus(guild, row.item))
    end)
    local item = selected
    if item and item.waiting then
        self.Answers:SetText(L["Waiting to send"])
    elseif item and item.open then
        self.Answers:SetText(L["Answers close in %s"]:format(timeLeft(item)))
    elseif item and item.id and not awardOf(guild, item) then
        self.Answers:SetText(L["Answers closed"])
    else
        self.Answers:SetText("")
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
    window.AnswerTime:SetText(tostring(answerTime()))
    window:Show()
    window:Refresh()
end

---Reads the game's loot window: the items already listed are found again in it (their slot may have moved), or have
---left it; with `add`, the new items of the threshold's quality and better are added, those set to go to the bank or
---to disenchant given to them at once.
---@param add boolean
---@return boolean added items added that wait for a decision
local function takeLoot(add)
    local threshold, found = lootThreshold(), {}
    lootSources = {}
    for slot = 1, GetNumLootItems() do
        local _, _, _, _, quality = GetLootSlotInfo(slot)
        local link = GetLootSlotLink(slot)
        local source = GetLootSourceInfo and GetLootSourceInfo(slot) or ""
        lootSources[source] = true
        if link and quality and quality >= threshold then
            found[#found + 1] = { link = link, key = ("%s:%d:%s"):format(source, slot, link), source = source, slot = slot }
        end
    end
    -- The listed items of these bodies that were still in their loot.
    local waiting = {}
    for _, item in ipairs(items) do
        if item.source and lootSources[item.source] and not item.left and not item.given then
            waiting[#waiting + 1] = item
        end
    end
    local new = {}
    for _, loot in ipairs(found) do
        local match
        for i, item in ipairs(waiting) do
            if item.source == loot.source and item.link == loot.link then
                match = table.remove(waiting, i)
                break
            end
        end
        if match then match.slot = loot.slot else new[#new + 1] = loot end
    end
    -- Not found again: gone while the loot was closed.
    for _, item in ipairs(waiting) do leaveLoot(item) end
    if not add or not new[1] then return false end
    -- A new body's loot: the awarded items before it go, and the group's windows are told the list that stays.
    dropItems(false)
    tellList = true
    schedulePublish()
    local guild, undecided = Current.Guild(), false
    -- The roster they go to, as Refresh finds it, the window maybe not opened yet: your session's, else your group's
    -- raid's; its choices made ahead taken into it.
    local session = ns.Sessions.RoleOf(guild, Current.Player())
    if session and Current.Refuses(guild, session) then session = nil end
    if session then Current.TakeAhead(guild) end
    session = session or Current.GroupRaid(guild)
    roster = session and guild.sessions[session].roster or roster or Current.AwardRoster(guild)
    for _, loot in ipairs(new) do
        local item = addItem(loot.link, loot.key, loot.source, loot.slot)
        if item and not autoAward(guild, item) and not isIgnored(guild, item) then undecided = true end
    end
    return undecided
end

ns.OnChange(function()
    dropOtherSandboxes()
    showNotice()
    if window:IsShown() then window:Refresh() end
    -- An award written or undone, with the window closed too.
    schedulePublish()
end)

-- Trades -----------------------------------------------------------------------------------------

-- The trade window's slots that are traded: the last one isn't.
local TRADE_SLOTS = (MAX_TRADE_ITEMS or 7) - 1

---The item's ID, from its link.
---@param link string
---@return integer?
local function itemIdOf(link)
    return tonumber(link:match("|Hitem:(%d+)"))
end

---The trade partner, by GUID: from the game, else by name in the group.
---@return string?
local function tradePartner()
    local guid = UnitGUID("NPC")
    if guid and not issecretvalue(guid) then return guid end
    local name = Current.UnitName("NPC")
    for _, member in ipairs(name and Current.GroupMembers() or {}) do
        if member.name == name then return member.guid end
    end
end

-- Seconds a hand-over is kept: the time the game lets raid loot be traded.
local HAND_OVER_SECONDS = 2 * 60 * 60

---The items given to you, then awarded to another player by the master looter: by drop, traded to their new winner
---when they trade with you. Kept for this character across a /reload.
---@return table<string, { winner: string, link: string, time: number }>
local function handOvers()
    local char = ns.db.char
    if type(char.handOvers) ~= "table" then char.handOvers = {} end
    local now = Current.Now()
    for drop, handOver in pairs(char.handOvers) do
        if type(handOver) ~= "table" or type(handOver.time) ~= "number" or now - handOver.time >= HAND_OVER_SECONDS then
            char.handOvers[drop] = nil
        end
    end
    return char.handOvers
end

-- An item given to you, awarded to someone else: to trade to them; or no longer.
Comm.On("H", function(body)
    local drop, handOver = Loot.ParseHandOver(body)
    if not drop or not ns.db then return end
    local list = handOvers()
    if handOver and handOver.holder == Current.Player() then
        list[drop] = { winner = handOver.winner, link = handOver.link, time = Current.Now() }
    else
        list[drop] = nil
    end
end)

---The awarded items to trade to this player, oldest first.
---@param guild Prorata.Guild
---@param partner string by GUID
---@return Prorata.LootItem[]
local function toTradeTo(guild, partner)
    local list = {}
    for _, item in ipairs(items) do
        local entry = awardOf(guild, item)
        if entry and entry.players[1] == partner and toTrade(item, entry) then list[#list + 1] = item end
    end
    return list
end

---A bag slot holding the item, not locked and not taken yet: the same link first, else the same item.
---@param item Prorata.LootItem
---@param taken table<string, true> by "bag:slot"
---@return integer? bag
---@return integer? slot
local function bagSlotOf(item, taken)
    local id, sameItem = itemIdOf(item.link), nil
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local key = bag .. ":" .. slot
            if info and not info.isLocked and not taken[key] then
                if info.hyperlink == item.link then return bag, slot end
                if not sameItem and id and info.itemID == id then sameItem = { bag, slot } end
            end
        end
    end
    if sameItem then return sameItem[1], sameItem[2] end
end

---With Fill trades on, puts the items the trade partner won and you hold in the trade window's free slots.
local function fillTrade()
    if not ns.data or not ns.settings.loot.fillTrades or CursorHasItem() then return end
    -- Closed meanwhile.
    if TradeFrame and not TradeFrame:IsShown() then return end
    if not (C_Container and C_Container.PickupContainerItem and ClickTradeButton) then return end
    local partner = tradePartner()
    if not partner then return end
    local taken, tradeSlot = {}, 0
    local list = toTradeTo(Current.Guild(), partner)
    -- Then those given to you that the master looter awarded to them.
    for _, handOver in pairs(handOvers()) do
        if handOver.winner == partner then list[#list + 1] = { link = handOver.link } end
    end
    for _, item in ipairs(list) do
        repeat tradeSlot = tradeSlot + 1 until tradeSlot > TRADE_SLOTS or not GetTradePlayerItemLink(tradeSlot)
        if tradeSlot > TRADE_SLOTS then return end
        local bag, slot = bagSlotOf(item, taken)
        if bag then
            taken[bag .. ":" .. slot] = true
            C_Container.PickupContainerItem(bag, slot)
            ClickTradeButton(tradeSlot)
            if CursorHasItem() then ClearCursor() end
        else
            -- Not found: the slot stays free.
            tradeSlot = tradeSlot - 1
        end
    end
end

-- The trade on: its partner, and the items you put in it as last seen. Kept past its close, as "Trade complete." may
-- come after.
---@type { partner: string?, links: string[] }?
local trade

---Notes what you put in the trade window.
local function noteTrade()
    if not trade then return end
    trade.links = {}
    for slot = 1, TRADE_SLOTS do
        local link = GetTradePlayerItemLink(slot)
        if link then trade.links[#trade.links + 1] = link end
    end
end

---The trade went through: each awarded item it gave to its winner is traded. Another copy of the item looted after it
---counted it in the bags then: its count goes down by one.
local function tradeDone()
    local done = trade
    trade = nil
    if not done or not done.partner or not ns.data then return end
    local guild, changed = Current.Guild(), false
    for _, link in ipairs(done.links) do
        local list, match = toTradeTo(guild, done.partner), nil
        for _, item in ipairs(list) do
            if item.link == link then
                match = item
                break
            end
        end
        if not match then
            for _, item in ipairs(list) do
                if itemIdOf(item.link) == itemIdOf(link) then
                    match = item
                    break
                end
            end
        end
        if match then
            match.traded, changed = true, true
            local after = false
            for _, other in ipairs(items) do
                if other == match then
                    after = true
                elseif after and not other.traded and other.bagBase and other.bagBase > 0
                    and itemIdOf(other.link) == itemIdOf(match.link) then
                    other.bagBase = other.bagBase - 1
                end
            end
        end
    end
    -- Given to you, awarded to them: handed over.
    local list = handOvers()
    for _, link in ipairs(done.links) do
        for drop, handOver in pairs(list) do
            if handOver.winner == done.partner and itemIdOf(handOver.link) == itemIdOf(link) then
                list[drop] = nil
                break
            end
        end
    end
    if changed and window:IsShown() then window:Refresh() end
end

-- Kept ------------------------------------------------------------------------------------------

-- Seconds a listed item is kept across a /reload or a logout: the time the game lets raid loot be traded.
local KEEP_SECONDS = 2 * 60 * 60

---Brings back the list as it was at the last /reload or logout, saved for this character: its items added less than
---KEEP_SECONDS ago and not handed yet (traded, or given by master loot). Their answers are closed. The list itself is
---saved from now on.
local function restoreItems()
    local char = ns.db.char
    local saved, now = char.lootItems, Current.Now()
    if type(saved) == "table" then
        for _, item in ipairs(saved) do
            if type(item) == "table" and type(item.link) == "string" and type(item.candidates) == "table"
                and type(item.added) == "number" and now - item.added < KEEP_SECONDS
                and not item.traded and not item.given then
                -- Waiting to send at the reload: its message went with it, never sent.
                if item.waiting then item.id = nil end
                item.open, item.ends, item.waiting, item.giving, item.toSelf = nil, nil, nil, nil, nil
                items[#items + 1] = item
            end
        end
    end
    char.lootItems = items
end

-- Looting as master looter opens it; with it open, any looting adds to it.
window:RegisterEvent("PLAYER_LOGIN")
window:RegisterEvent("LOOT_OPENED")
window:RegisterEvent("LOOT_CLOSED")
window:RegisterEvent("LOOT_SLOT_CLEARED")
window:RegisterEvent("BAG_UPDATE_DELAYED")
window:RegisterEvent("GET_ITEM_INFO_RECEIVED")
window:RegisterEvent("GROUP_ROSTER_UPDATE")
-- A trade: filled with the partner's items, and followed to see them traded.
window:RegisterEvent("TRADE_SHOW")
window:RegisterEvent("TRADE_PLAYER_ITEM_CHANGED")
window:RegisterEvent("TRADE_ACCEPT_UPDATE")
window:RegisterEvent("UI_INFO_MESSAGE")
window:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        if ns.db then restoreItems() end
    elseif event == "TRADE_SHOW" then
        trade = { partner = tradePartner(), links = {} }
        if items[1] or (ns.db and next(handOvers())) then C_Timer.After(0.2, fillTrade) end
    elseif event == "TRADE_PLAYER_ITEM_CHANGED" or event == "TRADE_ACCEPT_UPDATE" then
        noteTrade()
    elseif event == "UI_INFO_MESSAGE" then
        local _, message = ...
        if message == ERR_TRADE_COMPLETE then
            tradeDone()
        elseif message == ERR_TRADE_CANCELLED then
            trade = nil
        end
    elseif event == "LOOT_OPENED" then
        lootOpen = true
        if not ns.data then return end
        if takeLoot(self:IsShown() or isMasterLooter()) then
            if self:IsShown() then self:Refresh() else LootWindow.Toggle() end
        elseif self:IsShown() then
            self:Refresh()
        end
        -- The items awarded from this loot, waiting to be given.
        for _, item in ipairs(items) do give(item) end
    elseif event == "LOOT_CLOSED" then
        lootOpen = false
        lootSources = {}
        -- A give the game didn't do: to try again.
        for _, item in ipairs(items) do item.giving, item.toSelf = nil, nil end
        if self:IsShown() then self:Refresh() end
    elseif event == "LOOT_SLOT_CLEARED" then
        local slot = ...
        for _, item in ipairs(items) do
            if item.giving == slot and item.toSelf then
                -- In your bags: its winner gets it by trade.
                item.giving, item.toSelf = nil, nil
                leaveLoot(item)
            elseif item.giving == slot then
                item.giving, item.toGive, item.given = nil, false, true
            elseif item.slot == slot and item.source and lootSources[item.source] then
                leaveLoot(item)
            end
        end
        if self:IsShown() then self:Refresh() end
    elseif event == "BAG_UPDATE_DELAYED" then
        -- An item that left the loot, or added by hand, may have come into the bags, or gone out by trade.
        if not self:IsShown() then return end
        for _, item in ipairs(items) do
            if item.left or not item.source then
                self:Refresh()
                return
            end
        end
    elseif event == "GROUP_ROSTER_UPDATE" then
        -- A player who left or disconnected isn't waited for anymore: the answers may close.
        for _, item in ipairs(items) do closeIfAllAnswered(item) end
        if self:IsShown() then self:Refresh() end
    elseif self:IsShown() then
        self:Refresh()
    end
end)
