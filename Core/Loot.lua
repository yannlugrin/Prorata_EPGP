local _, ns = ...
---@cast ns Prorata.Namespace

---The candidates for an item, ranked: by response (need, then off-spec, then greed), the players at or above the
---roster's minimum EP before those below it, then by priority, then by their 1 to 100 roll. Those who passed or haven't
---answered come last, unranked.
---@class Prorata.Loot
local Loot = {}
ns.Loot = Loot

---@alias Prorata.Response "need"|"offSpec"|"greed"|"pass"

-- The responses that can win, in their order.
local ORDER = { need = 1, offSpec = 2, greed = 3 }

---A player's answer for an item.
---@class Prorata.Candidate
---@field guid string
---@field response Prorata.Response? nil while they haven't answered
---@field roll integer? 1 to 100, for ties: rolled with their response
---@field tank boolean? asks for it as a tank: from their group role, or set by hand
---@field offHand boolean? asks for it in the off-hand: set by hand

---@class Prorata.RankedCandidate: Prorata.Candidate
---@field rank integer? 1 for the first; nil for a pass or no answer
---@field ep number
---@field gp number
---@field priority number
---@field member boolean a member of the roster
---@field belowMinEP boolean
---@field tie "won"|"lost"|nil tied on priority with another of the same response: won or lost the roll

---Whether a response can win the item.
---@param response Prorata.Response?
---@return boolean
function Loot.CanWin(response)
    return ORDER[response] ~= nil
end

---Priorities equal to two decimals, as shown, are a tie.
---@param priority number
---@return integer
local function shown(priority)
    return math.floor(priority * 100 + 0.5)
end

---The candidates ranked in the roster.
---@param guild Prorata.Guild
---@param roster string
---@param candidates Prorata.Candidate[]
---@return Prorata.RankedCandidate[]
function Loot.Rank(guild, roster, candidates)
    local settings = guild.rosters[roster].settings
    local balances = ns.Standings.Balances(guild, roster)
    local list = {}
    for _, candidate in ipairs(candidates) do
        local b = balances[candidate.guid] or { ep = 0, gp = 0 }
        list[#list + 1] = {
            guid = candidate.guid,
            response = candidate.response,
            roll = candidate.roll,
            tank = candidate.tank,
            offHand = candidate.offHand,
            ep = b.ep,
            gp = b.gp,
            priority = ns.Standings.Priority(b.ep, b.gp, settings.baseGP),
            member = ns.Rosters.IsMember(guild, roster, candidate.guid),
            belowMinEP = b.ep < settings.minEP,
        }
    end
    local function group(c)
        return ORDER[c.response] or 4
    end
    table.sort(list, function(a, b)
        if group(a) ~= group(b) then return group(a) < group(b) end
        if a.belowMinEP ~= b.belowMinEP then return b.belowMinEP end
        if shown(a.priority) ~= shown(b.priority) then return a.priority > b.priority end
        if (a.roll or 0) ~= (b.roll or 0) then return (a.roll or 0) > (b.roll or 0) end
        return a.guid < b.guid
    end)

    -- Ranks, and the ties: the same response, the same side of the minimum EP, the same priority as shown.
    local rank = 0
    for i, c in ipairs(list) do
        if Loot.CanWin(c.response) then
            rank = rank + 1
            c.rank = rank
            local function same(other)
                return other ~= nil and other.response == c.response and other.belowMinEP == c.belowMinEP
                    and shown(other.priority) == shown(c.priority)
            end
            if same(list[i - 1]) then
                c.tie = "lost"
            elseif same(list[i + 1]) then
                c.tie = "won"
            end
        end
    end
    return list
end

-- The responses and outcomes without a use: at the item's normal price whatever the use, or not wanting it.
local NO_USE = { greed = true, disenchant = true, bank = true, pass = true }

---The use that changes the price of an item of this slot: hunter by the class, else tank, else off-hand, as asked;
---none for greed, which is always at the normal price, or a pass.
---@param slot string
---@param class string? the class file name
---@param tank boolean?
---@param offHand boolean?
---@param outcome Prorata.Outcome|Prorata.Response|nil
---@param settings Prorata.PriceSettings? the guild's: only the uses it turns on
---@return Prorata.Use?
function Loot.UseOf(slot, class, tank, offHand, outcome, settings)
    if NO_USE[outcome] then return nil end
    local uses = {}
    for _, use in ipairs(ns.Prices.Uses(slot, settings)) do uses[use] = true end
    if uses.hunter and class == "HUNTER" then return "hunter" end
    if uses.tank and tank then return "tank" end
    if uses.offHand and offHand then return "offHand" end
end

---A roll for a new candidate.
---@return integer
function Loot.Roll()
    return math.random(1, 100)
end

-- Messages ---------------------------------------------------------------------------------------
-- Between the master looter and the group, each "<kind>;<fields>", at most 255 bytes:
--   R;<id>;<seconds>;<GPs>;<roster>;<item link>  an item sent: answer within the seconds
--   P;<players>;<name>=<priority x 100>=<rank>,…  the group's priorities in the roster, in parts
--   K;<id>,<id>,…                                  the items received, not answered yet
--   A;<id>;<response>;<tank 0|1>;<off-hand 0|1>     an answer, or a changed one
--   C;<id>                                         answers closed
--   X;<id>                                         the item is gone: awarded or taken off the list

Loot.MAX_MESSAGE = 255

-- The uses in the GPs field: d for none.
local USE_CODES = { d = "", h = "hunter", t = "tank", o = "offHand" }
local USE_ORDER = { "d", "h", "t", "o" }
Loot.OUTCOMES = { "need", "offSpec", "greed" }

---The GPs of each answer by use: [""] without one, then hunter, tank, offHand.
---@alias Prorata.LootGPs table<string, { need: number, offSpec: number, greed: number }>

---@param s string
---@param sep string one character
---@param max integer? the fields at most: the last one keeps the rest, separators too
---@return string[]
local function split(s, sep, max)
    local fields, start = {}, 1
    while true do
        if max and #fields == max - 1 then
            fields[#fields + 1] = s:sub(start)
            return fields
        end
        local at = s:find(sep, start, true)
        if not at then
            fields[#fields + 1] = s:sub(start)
            return fields
        end
        fields[#fields + 1] = s:sub(start, at - 1)
        start = at + 1
    end
end
Loot.Split = split

---@param n number
---@return string
local function number(n)
    return tostring(math.floor(n + 0.5))
end

---An item sent to the group.
---@param id string
---@param seconds integer
---@param gps Prorata.LootGPs
---@param rosterName string
---@param link string
---@return string
function Loot.RollMessage(id, seconds, gps, rosterName, link)
    local parts = {}
    for _, code in ipairs(USE_ORDER) do
        local gp = gps[USE_CODES[code]]
        if gp then
            local show = ns.Prices.Show
            parts[#parts + 1] = ("%s=%s/%s/%s"):format(code, show(gp.need), show(gp.offSpec), show(gp.greed))
        end
    end
    -- The roster's name, without the separator, short enough for the link.
    local room = Loot.MAX_MESSAGE - #("R;%s;%d;%s;;%s"):format(id, seconds, table.concat(parts, ","), link)
    local name = rosterName:gsub(";", ","):sub(1, math.max(room, 0))
    return ("R;%s;%d;%s;%s;%s"):format(id, seconds, table.concat(parts, ","), name, link)
end

---@class Prorata.LootRoll
---@field id string
---@field seconds integer
---@field gps Prorata.LootGPs
---@field roster string the roster's name
---@field link string

---The fields of an R message, after "R;"; nil when it isn't one.
---@param body string
---@return Prorata.LootRoll?
function Loot.ParseRoll(body)
    local f = split(body, ";", 5)
    local seconds = tonumber(f[2])
    if #f < 5 or f[1] == "" or not seconds or not f[5]:find("|Hitem:", 1, true) then return nil end
    local gps = {}
    for _, part in ipairs(f[3] == "" and {} or split(f[3], ",")) do
        local code, need, offSpec, greed = part:match("^(%a)=([%d.]+)/([%d.]+)/([%d.]+)$")
        if code and USE_CODES[code] then
            gps[USE_CODES[code]] = { need = tonumber(need), offSpec = tonumber(offSpec), greed = tonumber(greed) }
        end
    end
    return { id = f[1], seconds = seconds, gps = gps, roster = f[4], link = f[5] }
end

---A player's priority in the roster, and their rank in the group by it; rank nil for a guest.
---@class Prorata.LootPriority
---@field name string
---@field priority number
---@field rank integer?

---The group's priorities, in as many P messages as they need.
---@param list Prorata.LootPriority[]
---@return string[]
function Loot.PriorityMessages(list)
    local messages, current = {}, nil
    local head = ("P;%d;"):format(#list)
    for _, p in ipairs(list) do
        local part = ("%s=%s=%d"):format(p.name, number(p.priority * 100), p.rank or 0)
        if current and #current + 1 + #part > Loot.MAX_MESSAGE then
            messages[#messages + 1] = current
            current = nil
        end
        current = current and (current .. "," .. part) or (head .. part)
    end
    if current then messages[#messages + 1] = current end
    return messages
end

---The fields of a P message, after "P;": the group's size and the priorities in this part.
---@param body string
---@return integer? players
---@return Prorata.LootPriority[]
function Loot.ParsePriorities(body)
    local f = split(body, ";", 2)
    local list = {}
    for _, part in ipairs(f[2] and split(f[2], ",") or {}) do
        local name, priority, rank = part:match("^(.-)=(%d+)=(%d+)$")
        if name and name ~= "" then
            rank = tonumber(rank)
            list[#list + 1] = { name = name, priority = tonumber(priority) / 100, rank = rank ~= 0 and rank or nil }
        end
    end
    return tonumber(f[1]), list
end

---The items received, in as many K messages as they need.
---@param ids string[]
---@return string[]
function Loot.ReceivedMessages(ids)
    local messages, current = {}, nil
    for _, id in ipairs(ids) do
        if current and #current + 1 + #id > Loot.MAX_MESSAGE then
            messages[#messages + 1] = current
            current = nil
        end
        current = current and (current .. "," .. id) or ("K;" .. id)
    end
    if current then messages[#messages + 1] = current end
    return messages
end

local RESPONSES = { need = true, offSpec = true, greed = true, pass = true }

---An answer.
---@param id string
---@param response Prorata.Response
---@param tank boolean?
---@param offHand boolean?
---@return string
function Loot.AnswerMessage(id, response, tank, offHand)
    return ("A;%s;%s;%d;%d"):format(id, response, tank and 1 or 0, offHand and 1 or 0)
end

---The fields of an A message, after "A;"; nil when it isn't one.
---@param body string
---@return string? id
---@return Prorata.Response? response
---@return boolean? tank
---@return boolean? offHand
function Loot.ParseAnswer(body)
    local f = split(body, ";")
    if #f ~= 4 or f[1] == "" or not RESPONSES[f[2]] then return nil end
    return f[1], f[2] --[[@as Prorata.Response]], f[3] == "1", f[4] == "1"
end
