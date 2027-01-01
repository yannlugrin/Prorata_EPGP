local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Dialogs = ns.Dialogs
local Current = ns.Current
local Loot = ns.Loot
local Comm = ns.Comm

-- The items the master looter sends, one popup each, stacked: the player answers need, off-spec, greed or pass, seeing
-- their priority, before the time is up; answering closes it. Off-spec as a tank and the off-hand (need or off-spec) are
-- asked here when they change the price; need as a tank comes from the group role, a hunter's from the class, and
-- greed is always at the normal price. On a random roll, only "Want" or pass, with no GP and no priority.
---@class Prorata.LootPopups
local Popups = {}
ns.LootPopups = Popups

local WIDTH = 440
local HEIGHT, HEIGHT_WITH_USES = 140, 166
local BUTTON_WIDTH, BUTTON_HEIGHT, BUTTON_GAP = 99, 22, 4
local OFF_HAND_X = 180
local ICON_SIZE = 32
local BAR_HEIGHT = 6
local GAP = 4

local RESPONSES = { "need", "offSpec", "greed", "pass" }
local RESPONSE_TEXTS = { need = L["Need"], offSpec = L["Off-spec"], greed = L["Greed"], pass = L["Pass"] }

---A response as the popup says it: need is "Want" on a random roll.
---@param roll Prorata.LootRoll?
---@param response Prorata.Response
---@return string
local function responseText(roll, response)
    if roll and roll.random and response == "need" then return L["Want"] end
    return RESPONSE_TEXTS[response]
end

---@class Prorata.LootPopup: Frame
---@field roll Prorata.LootRoll
---@field from string the master looter's GUID
---@field ends number GetTime() when the answers close
---@field tank boolean off-spec as a tank
---@field offHand boolean
---@field ineligible Prorata.LootIneligible? the player can't get it: no answer, only closing
---@field Ineligible FontString
---@field Close Button
---@field Icon Button
---@field IconTexture Texture
---@field Link FontString
---@field Detail FontString
---@field Priority FontString
---@field Buttons table<Prorata.Response, Button>
---@field Tank CheckButton
---@field OffHand CheckButton
---@field OffHandSpot Frame
---@field Status FontString
---@field Time FontString
---@field Bar StatusBar
---@field SetTitle fun(self, title: string)
---@field TitleContainer Frame
---@field CloseButton Button

---@type table<string, { players: integer?, byName: table<string, Prorata.LootPriority> }> by master looter GUID
local priorities = {}
---@type Prorata.LootPopup[] shown, the first at the top
local shown = {}
---@type Prorata.LootPopup[]
local unused = {}
---@type table<string, table<string, Prorata.LootIneligible>> by master looter GUID, then item: the player can't get it
local ineligible = {}
---@type table<string, table<string, true>> by master looter GUID, then item: its popup closed (answered, closed, or its
---answers over), not to open again when the master looter says it again
local done = {}

local INELIGIBLE_TEXTS = {
    loot = L["You can't get this item: you weren't there when it dropped."],
    class = L["You can't get this item: it isn't for your class."],
}

-- Where the stack hangs; dragging a popup's title moves it.
local holder = CreateFrame("Frame", nil, UIParent)
holder:SetSize(WIDTH, 1)
holder:SetPoint("TOP", 0, -120)
holder:SetMovable(true)
holder:SetClampedToScreen(true)

local function layOut()
    for i, popup in ipairs(shown) do
        popup:ClearAllPoints()
        if i == 1 then
            popup:SetPoint("TOP", holder, "TOP")
        else
            popup:SetPoint("TOP", shown[i - 1], "BOTTOM", 0, -GAP)
        end
        popup:SetTitle(L["Loot %d of %d"]:format(i, #shown))
    end
end

---@param popup Prorata.LootPopup
local function release(popup)
    done[popup.from] = done[popup.from] or {}
    done[popup.from][popup.roll.id] = true
    for i, other in ipairs(shown) do
        if other == popup then
            table.remove(shown, i)
            break
        end
    end
    popup:Hide()
    unused[#unused + 1] = popup
    layOut()
end

---The popup of an item sent by a master looter.
---@param from string
---@param id string
---@return Prorata.LootPopup?
local function find(from, id)
    for _, popup in ipairs(shown) do
        if popup.from == from and popup.roll.id == id then return popup end
    end
end

---Sends the player's answer, says it in their own chat as a reminder, and closes the popup.
---@param popup Prorata.LootPopup
---@param response Prorata.Response
local function answer(popup, response)
    Comm.Send(Loot.AnswerMessage(popup.roll.id, response, popup.tank, popup.offHand))
    local text = responseText(popup.roll, response)
    -- Off-spec as a tank; the off-hand, for need or off-spec.
    if response == "offSpec" and popup.tank and popup.Tank:IsShown() then text = ("%s, %s"):format(text, L["tank"]) end
    if (response == "need" or response == "offSpec") and popup.offHand and popup.OffHand:IsShown() then
        text = ("%s, %s"):format(text, L["off-hand"])
    end
    ns.Print(L["Your answer for %s: %s."]:format(popup.roll.link, text))
    release(popup)
end

---Shows the answers, or why the player can't get the item with only closing.
---@param popup Prorata.LootPopup
local function showAnswers(popup)
    local reason = popup.ineligible
    -- The answers the ruleset leaves open, side by side from the left.
    local closed = popup.roll and popup.roll.closed or {}
    local x = 0
    for _, response in ipairs(RESPONSES) do
        local button = popup.Buttons[response]
        button:SetShown(not reason and not closed[response])
        if not closed[response] then
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", popup.Icon, "BOTTOMLEFT", x, -10)
            x = x + BUTTON_WIDTH + BUTTON_GAP
        end
    end
    popup.Close:SetShown(reason ~= nil)
    popup.Ineligible:SetShown(reason ~= nil)
    popup.Ineligible:SetText(reason and INELIGIBLE_TEXTS[reason] or "")
    if reason then
        popup.Tank:Hide()
        popup.OffHand:Hide()
    end
    popup.Status:SetText(reason and L["It closes by itself when the answers close."]
        or L["Answer before the time is up; no answer is a pass."])
    popup:SetHeight((popup.Tank:IsShown() or popup.OffHand:IsShown()) and HEIGHT_WITH_USES or HEIGHT)
end

---The time left, on the bar and in words; at the end, the popup closes: no answer is a pass.
---@param popup Prorata.LootPopup
local function tick(popup)
    local left = math.max(0, popup.ends - GetTime())
    popup.Bar:SetValue(left)
    popup.Time:SetText(("%d:%02d"):format(math.floor(math.ceil(left) / 60), math.ceil(left) % 60))
    if left <= 0 then release(popup) end
end

---The priority line: the player's in the roster, and their place in the group.
---@param popup Prorata.LootPopup
local function showPriority(popup)
    if popup.roll and popup.roll.random then
        popup.Priority:SetText(L["Random roll, no GP"])
        return
    end
    local known = priorities[popup.from]
    local mine = known and known.byName[Current.UnitName("player") or ""]
    if not mine then
        popup.Priority:SetText("")
    elseif mine.rank then
        popup.Priority:SetText(L["Your priority %.2f (#%d of %d)"]:format(mine.priority, mine.rank, known.players or 0))
    else
        popup.Priority:SetText(L["Your priority %.2f (guest)"]:format(mine.priority))
    end
end

---@return Prorata.LootPopup
local function createPopup()
    local popup = CreateFrame("Frame", nil, holder, "DefaultPanelFlatTemplate") --[[@as Prorata.LootPopup]]
    popup:SetWidth(WIDTH)
    popup:SetFrameStrata("DIALOG")
    popup:EnableMouse(true)
    popup.TitleContainer:EnableMouse(true)
    popup.TitleContainer:RegisterForDrag("LeftButton")
    popup.TitleContainer:SetScript("OnDragStart", function() holder:StartMoving() end)
    popup.TitleContainer:SetScript("OnDragStop", function() holder:StopMovingOrSizing() end)
    -- Closing it passes.
    popup.CloseButton = CreateFrame("Button", nil, popup, "UIPanelCloseButtonDefaultAnchors")
    popup.CloseButton:SetScript("OnClick", function()
        if popup.ineligible then release(popup) else answer(popup, "pass") end
    end)

    popup.Icon = CreateFrame("Button", nil, popup)
    popup.Icon:SetSize(ICON_SIZE, ICON_SIZE)
    popup.Icon:SetPoint("TOPLEFT", Dialogs.SIDE, -32)
    popup.IconTexture = popup.Icon:CreateTexture(nil, "ARTWORK")
    popup.IconTexture:SetAllPoints()
    popup.Icon:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(popup.roll.link)
        GameTooltip:Show()
    end)
    popup.Icon:SetScript("OnLeave", GameTooltip_Hide)

    popup.Priority = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    popup.Priority:SetPoint("TOPRIGHT", -Dialogs.SIDE, -34)
    popup.Link = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    popup.Link:SetPoint("TOPLEFT", popup.Icon, "TOPRIGHT", 8, -1)
    popup.Link:SetPoint("RIGHT", popup.Priority, "LEFT", -8, 0)
    popup.Link:SetJustifyH("LEFT")
    popup.Link:SetWordWrap(false)
    popup.Detail = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    popup.Detail:SetTextColor(0.8, 0.8, 0.8)
    popup.Detail:SetPoint("BOTTOMLEFT", popup.Icon, "BOTTOMRIGHT", 8, 1)
    popup.Detail:SetPoint("RIGHT", -Dialogs.SIDE, 0)
    popup.Detail:SetJustifyH("LEFT")
    popup.Detail:SetWordWrap(false)

    popup.Buttons = {}
    for i, response in ipairs(RESPONSES) do
        local button = ns.Lists.CreateButton(popup, RESPONSE_TEXTS[response])
        button:SetSize(BUTTON_WIDTH, BUTTON_HEIGHT)
        button:SetPoint("TOPLEFT", popup.Icon, "BOTTOMLEFT", (i - 1) * (BUTTON_WIDTH + BUTTON_GAP), -10)
        button:SetScript("OnClick", function() answer(popup, response) end)
        popup.Buttons[response] = button
    end

    -- Not eligible: why, in the buttons' place, and only closing.
    popup.Close = ns.Lists.CreateButton(popup, CLOSE)
    popup.Close:SetSize(BUTTON_WIDTH, BUTTON_HEIGHT)
    popup.Close:SetPoint("TOPLEFT", popup.Icon, "BOTTOMLEFT", (#RESPONSES - 1) * (BUTTON_WIDTH + BUTTON_GAP), -10)
    popup.Close:SetScript("OnClick", function() release(popup) end)
    popup.Ineligible = popup:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    popup.Ineligible:SetPoint("LEFT", popup.Buttons.need, "LEFT")
    popup.Ineligible:SetPoint("RIGHT", popup.Close, "LEFT", -8, 0)
    popup.Ineligible:SetJustifyH("LEFT")

    -- How the player asks for it, when that changes its price; ticked before answering.
    local first = popup.Buttons.need
    popup.Tank = Dialogs.CreateCheckbox(popup, L["Off-spec as a tank"], first, "BOTTOMLEFT", 0, -14)
    -- Where the off-hand box goes: beside the tank's, or in its place.
    popup.OffHandSpot = CreateFrame("Frame", nil, popup)
    popup.OffHandSpot:SetSize(1, 1)
    popup.OffHandSpot:SetPoint("LEFT", first, "BOTTOMLEFT", OFF_HAND_X, -14)
    popup.OffHand = Dialogs.CreateCheckbox(popup, L["In the off-hand"], popup.OffHandSpot, "LEFT", 0, 0)
    for key, checkbox in pairs({ tank = popup.Tank, offHand = popup.OffHand }) do
        checkbox:SetScript("OnClick", function(self) popup[key] = self:GetChecked() == true end)
    end

    popup.Bar = CreateFrame("StatusBar", nil, popup)
    popup.Bar:SetPoint("BOTTOMLEFT", Dialogs.SIDE, Dialogs.BOTTOM)
    popup.Bar:SetPoint("BOTTOMRIGHT", -Dialogs.SIDE, Dialogs.BOTTOM)
    popup.Bar:SetHeight(BAR_HEIGHT)
    popup.Bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    popup.Bar:SetStatusBarColor(1, 0.82, 0)
    local barBack = popup.Bar:CreateTexture(nil, "BACKGROUND")
    barBack:SetAllPoints()
    barBack:SetColorTexture(0, 0, 0, 0.5)
    popup.Time = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    popup.Time:SetPoint("BOTTOMRIGHT", popup.Bar, "TOPRIGHT", 0, 5)
    popup.Status = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    popup.Status:SetPoint("BOTTOMLEFT", popup.Bar, "TOPLEFT", 0, 5)
    popup.Status:SetPoint("RIGHT", popup.Time, "LEFT", -8, 0)
    popup.Status:SetJustifyH("LEFT")
    popup.Status:SetWordWrap(false)

    local elapsed = 0
    popup:SetScript("OnUpdate", function(self, delta)
        elapsed = elapsed + delta
        if elapsed < 0.1 then return end
        elapsed = 0
        tick(self)
    end)

    ns.Skin.Apply(function(S)
        S.Shell(popup)
        S.CloseButton(popup.CloseButton)
    end)
    return popup
end

---Shows an item sent, answered "received" at once with the others of the moment. Not one already shown, nor closed:
---the master looter says it again for those who missed it. Returns whether it shows now.
---@param roll Prorata.LootRoll
---@param from Prorata.GroupMember
---@return boolean
local function show(roll, from)
    if find(from.guid, roll.id) or (done[from.guid] and done[from.guid][roll.id]) then return false end
    local popup = table.remove(unused) or createPopup()
    popup.roll, popup.from = roll, from.guid
    popup.ends = GetTime() + roll.seconds
    popup.tank, popup.offHand = false, false
    popup.Tank:SetChecked(false)
    popup.OffHand:SetChecked(false)

    local _, _, quality, _, _, _, _, _, equipLoc, texture = C_Item.GetItemInfo(roll.link)
    popup.IconTexture:SetTexture(texture or C_Item.GetItemIconByID(Current.ItemID(roll.link) or 0))
    popup.Link:SetText(roll.link)
    local parts = {}
    if quality then parts[#parts + 1] = _G["ITEM_QUALITY" .. quality .. "_DESC"] end
    if equipLoc and equipLoc ~= "" and _G[equipLoc] then parts[#parts + 1] = _G[equipLoc] end
    local ilvl = C_Item.GetDetailedItemLevelInfo(roll.link)
    if ilvl then parts[#parts + 1] = L["item level %d"]:format(ilvl) end
    if roll.roster ~= "" then parts[#parts + 1] = roll.roster end
    popup.Detail:SetText(table.concat(parts, " · "))
    showPriority(popup)

    -- The uses asked here, when the master looter sent their GPs; a hunter's comes from the class.
    local _, class = UnitClass("player")
    local hunter = roll.gps.hunter ~= nil and class == "HUNTER"
    -- Off-spec as a tank, only with off-spec open.
    popup.Tank:SetShown(roll.gps.tank ~= nil and not hunter and not (roll.closed and roll.closed.offSpec))
    popup.OffHand:SetShown(roll.gps.offHand ~= nil and not hunter)
    -- Off-hand alone takes the tank's place.
    popup.OffHandSpot:SetPoint("LEFT", popup.Buttons.need, "BOTTOMLEFT", popup.Tank:IsShown() and OFF_HAND_X or 0, -14)
    popup.ineligible = ineligible[from.guid] and ineligible[from.guid][roll.id]
    popup.Buttons.need:SetText(responseText(roll, "need"))
    showAnswers(popup)
    popup.Bar:SetMinMaxValues(0, math.max(roll.seconds, 1))

    shown[#shown + 1] = popup
    popup:Show()
    layOut()
    tick(popup)
    return true
end

-- The items received in the last moment, said at once in as few messages as they need.
---@type string[]
local received = {}
local function sayReceived()
    for _, message in ipairs(Loot.ReceivedMessages(received)) do Comm.Send(message) end
    received = {}
end

Comm.On("R", function(body, sender)
    local roll = Loot.ParseRoll(body)
    if not roll or not show(roll, sender) then return end
    if not received[1] then C_Timer.After(0.5, sayReceived) end
    received[#received + 1] = roll.id
end)

-- Those who can't get an item: the player's popup says so, now or when it comes.
Comm.On("E", function(body, sender)
    local id, reason, names = Loot.ParseIneligible(body)
    local me = Current.UnitName("player")
    if not id or not me then return end
    for _, name in ipairs(names) do
        if name == me then
            ineligible[sender.guid] = ineligible[sender.guid] or {}
            ineligible[sender.guid][id] = reason
            local popup = find(sender.guid, id)
            if popup then
                popup.ineligible = reason
                showAnswers(popup)
            end
            return
        end
    end
end)

Comm.On("P", function(body, sender)
    local players, list = Loot.ParsePriorities(body)
    local known = priorities[sender.guid]
    -- A list of another size starts again; the same size updates the names it has.
    if not known or known.players ~= players then
        known = { players = players, byName = {} }
        priorities[sender.guid] = known
    end
    for _, p in ipairs(list) do known.byName[p.name] = p end
    for _, popup in ipairs(shown) do
        if popup.from == sender.guid then showPriority(popup) end
    end
end)

-- Answers closed, or the item gone: its popup closes.
Comm.On("C", function(body, sender)
    if ineligible[sender.guid] then ineligible[sender.guid][body] = nil end
    local popup = find(sender.guid, body)
    if popup then release(popup) end
end)

Comm.On("X", function(body, sender)
    local popup = find(sender.guid, body)
    if popup then release(popup) end
end)
