local _, ns = ...
---@cast ns Prorata.Namespace

-- Add-on messages with the group: the master looter's items and the players' answers. Out of a group, each message
-- comes back to the player alone, to try it.
---@class Prorata.Comm
local Comm = {}
ns.Comm = Comm

local PREFIX = "Prorata"

---@type table<string, fun(body: string, sender: Prorata.GroupMember)>
local handlers = {}
---@type string[] the messages waiting for the game's throttle
local queue = {}
local waiting = false

---Handles the messages of a kind, the letter before the first ";". The sender is in the group, the player too.
---@param kind string
---@param handler fun(body: string, sender: Prorata.GroupMember)
function Comm.On(kind, handler)
    handlers[kind] = handler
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
    local handler = kind and handlers[kind]
    if handler then handler(body, sender) end
end

---@return string?
local function channel()
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
end

local function flush()
    local result = Enum.SendAddonMessageResult
    while queue[1] do
        local chatType = channel()
        if not chatType then
            -- Alone: back to the player, after this frame, as a message would come.
            local text = table.remove(queue, 1)
            C_Timer.After(0, function()
                local me = ns.Current.Player()
                for _, member in ipairs(ns.Current.GroupMembers()) do
                    if member.guid == me then receive(text, member) end
                end
            end)
        else
            local sent = C_ChatInfo.SendAddonMessage(PREFIX, queue[1], chatType)
            if result and (sent == result.AddonMessageThrottle or sent == result.ChannelThrottle) then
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
            table.remove(queue, 1)
        end
    end
end

---Sends a message to the group, in turn with the others.
---@param text string at most 255 bytes
function Comm.Send(text)
    queue[#queue + 1] = text
    if not waiting then flush() end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("CHAT_MSG_ADDON")
frame:SetScript("OnEvent", function(_, _, prefix, text, chatType, sender)
    if prefix ~= PREFIX or (chatType ~= "RAID" and chatType ~= "PARTY") or not ns.data then return end
    local member = memberNamed(sender)
    if member then receive(text, member) end
end)
C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
