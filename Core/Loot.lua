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
---@field roll integer 1 to 100, for ties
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
        if a.roll ~= b.roll then return a.roll > b.roll end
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

---The use that changes the price of an item of this slot: hunter by the class, else tank, else off-hand, as asked.
---@param slot string
---@param class string? the class file name
---@param tank boolean?
---@param offHand boolean?
---@return Prorata.Use?
function Loot.UseOf(slot, class, tank, offHand)
    local uses = {}
    for _, use in ipairs(ns.Prices.Uses(slot)) do uses[use] = true end
    if uses.hunter and class == "HUNTER" then return "hunter" end
    if uses.tank and tank then return "tank" end
    if uses.offHand and offHand then return "offHand" end
end

---A roll for a new candidate.
---@return integer
function Loot.Roll()
    return math.random(1, 100)
end
