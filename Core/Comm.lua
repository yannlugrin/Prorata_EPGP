local _, ns = ...
---@cast ns Prorata.Namespace

-- Add-on messages with the group: the master looter's items and the players' answers. Out of a group, each message
-- comes back to the player alone, to try it.
---@class Prorata.Comm
local Comm = {}
ns.Comm = Comm

local PREFIX = "Prorata"

---@type table<string, fun(body: string, sender: Prorata.GroupMember)[]>
local handlers = {}
---A message waiting to go: its text, and what to do once it left (Comm.Send).
---@class Prorata.CommMessage
---@field text string
---@field onSent fun()?

---@type Prorata.CommMessage[] the messages waiting for the game's throttle
local queue = {}
---@type Prorata.CommMessage[] those sent once the queue is empty: the master looter's list, shown to the group
local later = {}
local waiting = false

---Handles the messages of a kind, the letter before the first ";", after the handlers already added. The sender is in
---the group, the player too.
---@param kind string
---@param handler fun(body: string, sender: Prorata.GroupMember)
function Comm.On(kind, handler)
    handlers[kind] = handlers[kind] or {}
    table.insert(handlers[kind], handler)
end

---The group's member with this name, as add-on messages give it: "First Surname" on Forever, "Name-Realm" elsewhere.
---@param name string
---@return Prorata.GroupMember?
local function memberNamed(name)
    local short = Ambiguate and Ambiguate(name, "none") or name
    for _, member in ipairs(ns.Current.GroupMembers()) do
        if member.name == name or member.name == short then return member end
    end
end

---@param text string
---@param sender Prorata.GroupMember
local function receive(text, sender)
    local kind, body = text:match("^(%a);(.*)$")
    for _, handler in ipairs(kind and handlers[kind] or {}) do handler(body, sender) end
end

---@return string?
local function channel()
    if ns.Current.InRaid() then return "RAID" end
    if ns.Current.InGroup() then return "PARTY" end
end

local RESULT = Enum.SendAddonMessageResult
---@type table<integer, string> the game's results by value, by name
local resultNames = {}
for name, value in pairs(RESULT or {}) do resultNames[value] = name end

-- A message kept back without trying it: the game's lockdown on add-on messages is on.
local LOCKDOWN = "lockdown"

---Whether the game's lockdown on add-on messages is on. Then it says a message is sent, yet it never goes: none is
---tried until it ends.
---@return boolean
local function inLockdown()
    return C_ChatInfo.InChatMessagingLockdown ~= nil and C_ChatInfo.InChatMessagingLockdown() == true
end

---Whether a message is kept back for a while only: too many sent, or the lockdown. It waits and goes again.
---@param sent any
---@return boolean
local function heldBack(sent)
    return sent == LOCKDOWN or (RESULT ~= nil and (sent == RESULT.AddonMessageThrottle
        or sent == RESULT.ChannelThrottle or sent == RESULT.AddOnMessageLockdown))
end

---Whether the game took a message: its result is Success, or true on a client that gives a boolean.
---@param sent any
---@return boolean
local function taken(sent)
    if RESULT then return sent == RESULT.Success end
    return sent ~= false
end

---The message's kind and the game's reason, for the diagnostics (the Diagnostic page).
---@param text string
---@param sent any
---@return string
local function describe(text, sent)
    return ("loot message %s refused: %s"):format(text:match("^(%a);") or "?", resultNames[sent] or tostring(sent))
end

-- Held back by the lockdown: noted once until a message goes again.
local lockedDown = false

local function flush()
    -- The others once the queue is empty, still behind any message sent meanwhile.
    if not queue[1] and later[1] then queue[1] = table.remove(later, 1) end
    while queue[1] do
        local chatType = channel()
        if not chatType then
            -- Alone: back to the player, after this frame, as a message would come.
            local message = table.remove(queue, 1)
            local text = message.text
            if message.onSent then message.onSent() end
            C_Timer.After(0, function()
                local me = ns.Current.Player()
                for _, member in ipairs(ns.Current.GroupMembers()) do
                    if member.guid == me then receive(text, member) end
                end
            end)
        else
            local sent = inLockdown() and LOCKDOWN or C_ChatInfo.SendAddonMessage(PREFIX, queue[1].text, chatType)
            if heldBack(sent) then
                if (sent == LOCKDOWN or (RESULT and sent == RESULT.AddOnMessageLockdown)) and not lockedDown then
                    lockedDown = true
                    ns.Perf.Log(("loot messages held back by the lockdown (%s), sent once it ends")
                        :format(sent == LOCKDOWN and "on before sending" or "message refused"))
                end
                -- Again in a second.
                if not waiting then
                    waiting = true
                    C_Timer.After(1, function()
                        waiting = false
                        flush()
                    end)
                end
                return
            end
            if taken(sent) then
                if lockedDown then
                    lockedDown = false
                    ns.Perf.Log("loot messages go again after the lockdown")
                end
            else
                -- Refused for good (not in a group, a message the game doesn't take): lost, noted.
                ns.Perf.Log(describe(queue[1].text, sent))
            end
            local message = table.remove(queue, 1)
            if message.onSent then message.onSent() end
        end
        if not queue[1] and later[1] then queue[1] = table.remove(later, 1) end
    end
end

---Sends a message to the group, in turn with the others; `later`, once the others are sent. `onSent` is called once it
---left: at once, or after the messages before it and any lockdown; refused for good too. Returns the message, to take
---it back with Comm.Cancel while it waits.
---@param text string at most 255 bytes
---@param sendLater boolean?
---@param onSent fun()?
---@return Prorata.CommMessage
function Comm.Send(text, sendLater, onSent)
    local message = { text = text, onSent = onSent }
    if sendLater then later[#later + 1] = message else queue[#queue + 1] = message end
    if not waiting then flush() end
    return message
end

---Takes back a message still waiting to go: it never goes, its `onSent` isn't called. Returns whether it was waiting.
---@param message Prorata.CommMessage
---@return boolean
function Comm.Cancel(message)
    for _, list in ipairs({ queue, later }) do
        for i, other in ipairs(list) do
            if other == message then
                table.remove(list, i)
                return true
            end
        end
    end
    return false
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("CHAT_MSG_ADDON")
frame:SetScript("OnEvent", function(_, _, prefix, text, chatType, sender)
    if prefix ~= PREFIX or (chatType ~= "RAID" and chatType ~= "PARTY") or not ns.data then return end
    local member = memberNamed(sender)
    if member then receive(text, member) end
end)
C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
