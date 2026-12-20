local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L

---The raid's popups (Current): for the leader who left its group, whether it ends; for the group's leader, whether
---they take it over; for everyone, that it started or ended, and for a new leader, that they manage it. Never during a
---fight: shown AFTER_COMBAT seconds after it ends (again after the next one, if one starts meanwhile), one at a time.
---@class Prorata.RaidPopups
local RaidPopups = {}
ns.RaidPopups = RaidPopups

-- Seconds after a fight before a popup shows.
local AFTER_COMBAT = 5

local LEFT, CONTINUE, INFO = "PRORATA_RAID_LEFT", "PRORATA_RAID_CONTINUE", "PRORATA_RAID_INFO"

---A popup waiting or shown.
---@class Prorata.RaidPopup
---@field which string
---@field text string
---@field id string? the session it is about
---@field dropped boolean? taken away: it no longer applies

---@type Prorata.RaidPopup[]
local queue = {}
---@type Prorata.RaidPopup?
local shown
-- GetTime from which a popup may show: AFTER_COMBAT after the last fight.
local calmAt = 0
local retrying = false

---Whether a popup may show now: out of combat, AFTER_COMBAT after the last fight.
---@return boolean
local function calm()
    return not InCombatLockdown() and not UnitAffectingCombat("player") and GetTime() >= calmAt
end

local flush

---Tries again in a moment.
---@param seconds number
local function retry(seconds)
    if retrying then return end
    retrying = true
    C_Timer.After(seconds, function()
        retrying = false
        flush()
    end)
end

---Shows the next popup when none is shown and the moment is calm.
flush = function()
    if shown or not queue[1] then return end
    if InCombatLockdown() or UnitAffectingCombat("player") then return end
    if not calm() then return retry(calmAt - GetTime() + 0.1) end
    local popup = table.remove(queue, 1)
    shown = popup
    if not StaticPopup_Show(popup.which, popup.text, nil, popup) then
        -- No room for it now.
        shown = nil
        table.insert(queue, 1, popup)
        retry(1)
    end
end

---@param popup Prorata.RaidPopup
local function hidden(popup)
    if shown == popup then shown = nil end
    C_Timer.After(0, flush)
end

StaticPopupDialogs[LEFT] = {
    text = "%s",
    button1 = L["End the raid"],
    button2 = L["Don't end it"],
    OnAccept = function(_, popup) ns.Current.EndRaid(popup.id) end,
    OnCancel = function(_, popup, reason)
        if reason == "clicked" and not popup.dropped then ns.Current.HandOver(popup.id) end
    end,
    OnHide = function(dialog) hidden(dialog.data) end,
    timeout = 0,
    whileDead = 1,
    -- An answer is needed.
    hideOnEscape = false,
}

StaticPopupDialogs[CONTINUE] = {
    text = "%s",
    button1 = L["Continue as leader"],
    button2 = L["End the raid"],
    OnAccept = function(_, popup) ns.Current.ContinueRaid(popup.id) end,
    -- End the raid, or closed without choosing: it ends.
    OnCancel = function(_, popup)
        if not popup.dropped then ns.Current.EndRaid(popup.id) end
    end,
    OnHide = function(dialog) hidden(dialog.data) end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
}

StaticPopupDialogs[INFO] = {
    text = "%s",
    button1 = OKAY,
    OnHide = function(dialog) hidden(dialog.data) end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
}

---@param which string
---@param text string
---@param id string?
local function add(which, text, id)
    queue[#queue + 1] = { which = which, text = text, id = id }
    flush()
end

---To the raid's leader who left its group: does the raid end?
---@param id string the session
---@param text string
function RaidPopups.Left(id, text)
    add(LEFT, text, id)
end

---To the group's leader, its raid's leader away: do they take it over?
---@param id string the session
---@param text string
function RaidPopups.Continue(id, text)
    add(CONTINUE, text, id)
end

---A notice: a raid started or ended, or this player manages one now.
---@param text string
function RaidPopups.Info(text)
    add(INFO, text)
end

---Takes away the popups about a raid, waiting or shown: they no longer apply (its leader came back, it ended).
---@param id string the session
function RaidPopups.Hide(id)
    for i = #queue, 1, -1 do
        if queue[i].id == id then table.remove(queue, i) end
    end
    if shown and shown.id == id then
        shown.dropped = true
        StaticPopup_Hide(shown.which, shown)
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        -- A fight starts: the popup shown goes, and comes back after it.
        local popup = shown
        if popup then
            table.insert(queue, 1, { which = popup.which, text = popup.text, id = popup.id })
            popup.dropped = true
            StaticPopup_Hide(popup.which, popup)
        end
        return
    end
    calmAt = GetTime() + AFTER_COMBAT
    retry(AFTER_COMBAT + 0.1)
end)
