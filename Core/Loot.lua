local _, ns = ...
---@cast ns Prorata.Namespace

---The candidates for an item, ranked: by response (need, then off-spec, then greed), the players at or above the
---roster's minimum EP before those below it, then by priority, then by their 1 to 100 roll. On a random roll, those who
---want it by their roll alone. Those who passed or haven't answered come last, unranked.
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
---@param random boolean? a random roll: by the roll alone
---@return Prorata.RankedCandidate[]
function Loot.Rank(guild, roster, candidates, random)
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
            belowMinEP = not random and b.ep < settings.minEP,
        }
    end
    Loot.Order(list, random)
    return list
end

---Sorts candidates and gives them their rank and ties, from their response, minimum EP, priority (as shown, to two
---decimals) and roll alone: the master looter's window, and the group's windows from what it sends them, rank alike. On
---a random roll, by the roll alone: no minimum EP, no priority, so no tie (no two rolls are the same).
---@param list { guid: string, response: Prorata.Response?, belowMinEP: boolean?, priority: number?, roll: integer?, rank: integer?, tie: "won"|"lost"|nil }[]
---@param random boolean?
function Loot.Order(list, random)
    local function group(c)
        return ORDER[c.response] or 4
    end
    local function priority(c)
        return random and 0 or shown(c.priority or 0)
    end
    local function below(c)
        return not random and c.belowMinEP == true
    end
    table.sort(list, function(a, b)
        if group(a) ~= group(b) then return group(a) < group(b) end
        if below(a) ~= below(b) then return below(b) end
        if priority(a) ~= priority(b) then return priority(a) > priority(b) end
        if (a.roll or 0) ~= (b.roll or 0) then return (a.roll or 0) > (b.roll or 0) end
        return a.guid < b.guid
    end)

    -- Ranks, and the ties: the same response, the same side of the minimum EP, the same priority as shown.
    local rank = 0
    for i, c in ipairs(list) do
        c.rank, c.tie = nil, nil
        if Loot.CanWin(c.response) then
            rank = rank + 1
            c.rank = rank
            local function same(other)
                return not random and other ~= nil and other.response == c.response
                    and (other.belowMinEP == true) == (c.belowMinEP == true) and priority(other) == priority(c)
            end
            if same(list[i - 1]) then
                c.tie = "lost"
            elseif same(list[i + 1]) then
                c.tie = "won"
            end
        end
    end
end

-- The responses and outcomes without a use: at the item's normal price whatever the use, or not wanting it.
local NO_USE = { greed = true, disenchant = true, bank = true, given = true, random = true, pass = true }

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

---A roll for a new candidate, 1 to 100, none of the item's other candidates has: drawn among the numbers left, so
---two players never tie on their roll.
---@param candidates { roll: integer? }[] the item's candidates
---@return integer
function Loot.Roll(candidates)
    local taken, free = {}, {}
    for _, candidate in ipairs(candidates) do
        if candidate.roll then taken[candidate.roll] = true end
    end
    for n = 1, 100 do
        if not taken[n] then free[#free + 1] = n end
    end
    if free[1] == nil then return math.random(1, 100) end
    return free[math.random(1, #free)]
end

-- The outcomes by which a player got an item for themselves: not disenchant or bank.
local OWNED = { need = true, offSpec = true, greed = true, given = true, random = true }

---Who already got this item in the guild, in any roster, by an award not undone: by GUID, when the last time.
---@param guild Prorata.Guild
---@param link string
---@return table<string, number>
function Loot.Owners(guild, link)
    local owners = {}
    local id = link:match("|Hitem:(%d+)")
    if not id then return owners end
    local reverted = {}
    for entryId, entry in pairs(guild.entries) do
        local player = entry.players and entry.players[1]
        if entry.reason == "loot" and OWNED[entry.outcome] and player and type(entry.item) == "string"
            and entry.item:match("|Hitem:(%d+)") == id then
            local roster = entry.roster or ""
            reverted[roster] = reverted[roster] or ns.Ledger.RevertedSet(guild, roster)
            if not reverted[roster][entryId] and (owners[player] or 0) < (entry.time or 0) then
                owners[player] = entry.time or 0
            end
        end
    end
    return owners
end

---The raid an item awarded again goes to: its first award's, in the same roster, even once that raid has ended or that
---award is undone, so that it stays listed in the raid it dropped in. Nil when it had no award yet, or one outside a
---raid: then the roster's open session (Current.SessionOf).
---@param guild Prorata.Guild
---@param roster string
---@param first string? the item's first award
---@return string?
function Loot.EarlierSession(guild, roster, first)
    local entry = first and guild.entries[first]
    if not entry or entry.roster ~= roster or type(entry.session) ~= "string" then return nil end
    return entry.session
end

-- Messages ---------------------------------------------------------------------------------------
-- Between the master looter and the group, each "<kind>;<fields>", at most 255 bytes:
--   R;<id>;<seconds>;<GPs>;<roster>;<item link>  an item sent: answer within the seconds; among the GPs, "!og"
--                                                  says which answers the ruleset turned off, o off-spec, g greed;
--                                                  r a random roll (need is "I want it", off-spec and greed off, no
--                                                  GPs: an older version shows need and pass)
--   P;<players>;<name>=<priority x 100>=<rank>,…  the group's priorities in the roster, in parts
--   K;<id>,<id>,…                                  the items received, not answered yet
--   A;<id>;<response>;<tank 0|1>;<off-hand 0|1>     an answer, or a changed one
--   C;<id>                                         answers closed
--   E;<id>;<reason>;<name>,<name>,…                 those who can't get the item, in parts: their popup says so;
--                                                  reason l not there when it dropped, c not for their class
--   X;<id>                                         the item is gone: no longer sent (closing its answers closes its
--                                                  popups), still heard from older versions
-- The master looter's list, shown to the group (an item's <drop> names it from the moment it's listed):
--   I;<drop>;<roster>;<state>;<id>;<item link>     an item listed: n not sent, o<server time> answers open until
--                                                  then, c closed; <id> its name in R and A once sent. Its answers
--                                                  opening and closing come from R and C (an item's name in them is
--                                                  "<drop>#<count>"); the state here counts with the whole list
--   U;<drop>;<part>/<parts>;<guid>=<r>=<roll>=<flags>=<priority x 100>,…  its candidates, in parts, with what the
--                                                  master looter ranks them by (the windows rank them alike, Loot.Order):
--                                                  r n/o/g/p or none; flags t tank, o off-hand, a the add-on received it,
--                                                  h set by the master looter, m below the minimum EP, g a guest,
--                                                  x not eligible (pass, their answer ignored), r on a random roll
--                                                  (ranked by the roll alone, no priority);
--                                                  priority empty without a roster. Part 0/0: only those changed, the
--                                                  others kept
--   W;<drop>[;<guid>;<outcome>;<use>;<GP>;<priority x 100>]  its winner, or none (an award undone), with their
--                                                  priority right after the award; use, GP, priority may be empty
--   D;<drop>                                       taken off the list
--   L;<part>/<parts>;<drop>,<drop>,…               the whole list's items, in parts, with each new loot and with the
--                                                  whole list: the windows take off those not in it
--   H;<drop>[;<holder>;<winner>;<item link>]        an item given already, awarded again to another player: its
--                                                  holder's window puts it in the trade with the winner; or no longer
--   Q;                                             a player asks the master looter for the whole list
--   O;                                             a player whose add-on messages were blocked asks what is open: the
--                                                  master looter says P, E and R again for the items still open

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

-- The answers a ruleset can turn off, and their code in an R message.
local CLOSED_CODES = { offSpec = "o", greed = "g" }
local CODE_CLOSED = { o = "offSpec", g = "greed" }

---The answers the ruleset's settings turn off: off-spec, greed.
---@param settings Prorata.PriceSettings
---@return table<Prorata.Response, true>
function Loot.Closed(settings)
    return { offSpec = not settings.offSpecRoll or nil, greed = not settings.greedRoll or nil }
end

---An item sent to the group.
---@param id string
---@param seconds integer
---@param gps Prorata.LootGPs
---@param rosterName string
---@param link string
---@param closed table<Prorata.Response, true>? the answers turned off, from Loot.Closed
---@param random boolean? a random roll: gps empty and off-spec and greed closed, for an older version
---@return string
function Loot.RollMessage(id, seconds, gps, rosterName, link, closed, random)
    local parts = {}
    for _, code in ipairs(USE_ORDER) do
        local gp = gps[USE_CODES[code]]
        if gp then
            local show = ns.Prices.Show
            parts[#parts + 1] = ("%s=%s/%s/%s"):format(code, show(gp.need), show(gp.offSpec), show(gp.greed))
        end
    end
    -- After the GPs, where an older version skips it.
    local off = ""
    for _, response in ipairs({ "offSpec", "greed" }) do
        if closed and closed[response] then off = off .. CLOSED_CODES[response] end
    end
    if random then off = off .. "r" end
    if off ~= "" then parts[#parts + 1] = "!" .. off end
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
---@field closed table<Prorata.Response, true> the answers turned off
---@field random boolean? a random roll: "I want it" or pass, ranked by the roll alone

---The fields of an R message, after "R;"; nil when it isn't one.
---@param body string
---@return Prorata.LootRoll?
function Loot.ParseRoll(body)
    local f = split(body, ";", 5)
    local seconds = tonumber(f[2])
    if #f < 5 or f[1] == "" or not seconds or not f[5]:find("|Hitem:", 1, true) then return nil end
    local gps, closed, random = {}, {}, nil
    for _, part in ipairs(f[3] == "" and {} or split(f[3], ",")) do
        local code, need, offSpec, greed = part:match("^(%a)=([%d.]+)/([%d.]+)/([%d.]+)$")
        if code and USE_CODES[code] then
            gps[USE_CODES[code]] = { need = tonumber(need), offSpec = tonumber(offSpec), greed = tonumber(greed) }
        end
        local off = part:match("^!(%a+)$")
        for c in (off or ""):gmatch(".") do
            if CODE_CLOSED[c] then closed[CODE_CLOSED[c]] = true end
            if c == "r" then random = true end
        end
    end
    return { id = f[1], seconds = seconds, gps = gps, roster = f[4], link = f[5], closed = closed, random = random }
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

-- Why a player can't get an item: not there when it dropped, not for their class.
---@alias Prorata.LootIneligible "loot"|"class"
local INELIGIBLE_CODES = { loot = "l", class = "c" }
local INELIGIBLE_REASONS = { l = "loot", c = "class" }

---Those who can't get an item sent, by name, in as many E messages as they need.
---@param id string
---@param reason Prorata.LootIneligible
---@param names string[]
---@return string[]
function Loot.IneligibleMessages(id, reason, names)
    local messages, current = {}, nil
    local head = ("E;%s;%s;"):format(id, INELIGIBLE_CODES[reason])
    for _, name in ipairs(names) do
        if current and #current + 1 + #name > Loot.MAX_MESSAGE then
            messages[#messages + 1] = current
            current = nil
        end
        current = current and (current .. "," .. name) or (head .. name)
    end
    if current then messages[#messages + 1] = current end
    return messages
end

---The fields of an E message, after "E;"; nil when it isn't one.
---@param body string
---@return string? id
---@return Prorata.LootIneligible? reason
---@return string[] names
function Loot.ParseIneligible(body)
    local f = split(body, ";", 3)
    local reason = INELIGIBLE_REASONS[f[2] or ""]
    if #f < 3 or f[1] == "" or not reason then return nil, nil, {} end
    local names = {}
    for _, name in ipairs(split(f[3], ",")) do
        if name ~= "" then names[#names + 1] = name end
    end
    return f[1], reason, names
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

-- Who can get an item ---------------------------------------------------------------------------------------------

---The classes an item is for, from its tooltip's lines: the line the game writes from `format` ("Classes: %s"), its
---class names joined by `delimiter` and found in `names` (a class's name, as the game writes it, to its file name);
---nil for an item any class can get.
---@param lines string[]
---@param format string
---@param delimiter string
---@param names table<string, string>
---@return table<string, true>?
function Loot.AllowedClasses(lines, format, delimiter, names)
    local before, after = format:match("^(.-)%%s(.*)$")
    if not before then return nil end
    local function escape(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
    local pattern = "^" .. escape(before) .. "(.+)" .. escape(after) .. "$"
    for _, line in ipairs(lines) do
        local list = line:match(pattern)
        if list then
            local classes, start = {}, 1
            while start <= #list + 1 do
                local at = list:find(delimiter, start, true) or (#list + 1)
                local file = names[list:sub(start, at - 1)]
                if file then classes[file] = true end
                start = at + #delimiter
            end
            return next(classes) and classes or nil
        end
    end
    return nil
end

-- The master looter's list ----------------------------------------------------------------------------------------

local RESPONSE_CODES = { need = "n", offSpec = "o", greed = "g", pass = "p" }
local CODE_RESPONSES = { n = "need", o = "offSpec", g = "greed", p = "pass" }

---An item listed by the master looter, as the group sees it.
---@class Prorata.ViewItem
---@field drop string
---@field roster string the roster's ID; "" when none is chosen
---@field state "n"|"o"|"c" not sent, answers open, answers closed
---@field ends integer? the server time its answers close, while open
---@field id string its name in the R and A messages once sent; "" before
---@field link string

---An item listed.
---@param item Prorata.ViewItem
---@return string
function Loot.ViewItemMessage(item)
    return ("I;%s;%s;%s;%s;%s"):format(item.drop, item.roster, item.state == "o" and ("o" .. (item.ends or 0))
        or item.state, item.id, item.link)
end

---The fields of an I message, after "I;"; nil when it isn't one.
---@param body string
---@return Prorata.ViewItem?
function Loot.ParseViewItem(body)
    local f = split(body, ";", 5)
    if #f < 5 or f[1] == "" or not f[5]:find("|Hitem:", 1, true) then return nil end
    local state, ends = f[3]:match("^([noc])(%d*)$")
    if not state then return nil end
    return { drop = f[1], roster = f[2], state = state, ends = tonumber(ends), id = f[4], link = f[5] }
end

---A candidate, as the group sees it: with what the master looter ranks them by.
---@class Prorata.ViewCandidate
---@field guid string
---@field response Prorata.Response?
---@field roll integer?
---@field tank boolean?
---@field offHand boolean?
---@field addon boolean? the add-on received the item for them
---@field byHand boolean? their response set or changed by the master looter
---@field priority number? the master looter's, to two decimals; none without a roster
---@field rank integer? given by Loot.Order; none for a pass
---@field tie "won"|"lost"|nil given by Loot.Order
---@field belowMinEP boolean?
---@field guest boolean? not a member of the roster
---@field notEligible boolean? can't get the item: a pass, their answer ignored
---@field random boolean? on a random roll: ranked by the roll alone

---A candidate as a U message writes them.
---@param c Prorata.ViewCandidate
---@return string
function Loot.CandidatePart(c)
    local flags = (c.tank and "t" or "") .. (c.offHand and "o" or "") .. (c.addon and "a" or "")
        .. (c.byHand and "h" or "") .. (c.belowMinEP and "m" or "") .. (c.guest and "g" or "")
        .. (c.notEligible and "x" or "") .. (c.random and "r" or "")
    return ("%s=%s=%s=%s=%s"):format((c.guid:gsub("^Player%-", "")), RESPONSE_CODES[c.response] or "",
        c.roll and tostring(c.roll) or "", flags, c.priority and tostring(shown(c.priority)) or "")
end

---A candidate's part as a U message writes it, with another priority: as a window has it once a winner message gave
---them their new one.
---@param part string
---@param priority number
---@return string
function Loot.PartWithPriority(part, priority)
    local fields = split(part, "=")
    if #fields ~= 5 then return part end
    fields[5] = tostring(shown(priority))
    return table.concat(fields, "=")
end

---An item's candidates, in as many U messages as they need: all of them (one, empty, without any), or with `changed`
---only some, the others kept.
---@param drop string
---@param list Prorata.ViewCandidate[]
---@param changed boolean?
---@return string[]
function Loot.CandidateMessages(drop, list, changed)
    local parts, current = {}, nil
    local room = Loot.MAX_MESSAGE - #("U;%s;99/99;"):format(drop)
    for _, c in ipairs(list) do
        local part = Loot.CandidatePart(c)
        if current and #current + 1 + #part > room then
            parts[#parts + 1] = current
            current = nil
        end
        current = current and (current .. "," .. part) or part
    end
    if current or not changed then parts[#parts + 1] = current or "" end
    local messages = {}
    for i, part in ipairs(parts) do
        messages[i] = changed and ("U;%s;0/0;%s"):format(drop, part) or ("U;%s;%d/%d;%s"):format(drop, i, #parts, part)
    end
    return messages
end

---The items of the master looter's list, by drop, in as many L messages as they need; one, empty, for an empty list.
---@param drops string[]
---@return string[]
function Loot.ListMessages(drops)
    local parts, current = {}, nil
    local room = Loot.MAX_MESSAGE - #"L;99/99;"
    for _, drop in ipairs(drops) do
        if current and #current + 1 + #drop > room then
            parts[#parts + 1] = current
            current = nil
        end
        current = current and (current .. "," .. drop) or drop
    end
    parts[#parts + 1] = current or ""
    local messages = {}
    for i, part in ipairs(parts) do messages[i] = ("L;%d/%d;%s"):format(i, #parts, part) end
    return messages
end

---The fields of an L message, after "L;"; nil when it isn't one.
---@param body string
---@return integer? part
---@return integer? parts
---@return string[]? drops
function Loot.ParseList(body)
    local part, parts, list = body:match("^(%d+)/(%d+);(.*)$")
    part, parts = tonumber(part), tonumber(parts)
    if not part or part < 1 or part > parts then return nil end
    return part, parts, list == "" and {} or split(list, ",")
end

---The fields of a U message, after "U;"; nil when it isn't one. Part 0 of 0: candidates changed, the others kept.
---@param body string
---@return string? drop
---@return integer? part
---@return integer? parts
---@return Prorata.ViewCandidate[]? list
function Loot.ParseCandidates(body)
    local f = split(body, ";", 3)
    local part, parts = (f[2] or ""):match("^(%d+)/(%d+)$")
    if #f < 3 or f[1] == "" or not part then return nil end
    local list = {}
    for _, entry in ipairs(f[3] == "" and {} or split(f[3], ",")) do
        local guid, response, roll, flags, priority = entry:match("^([^=]+)=(%a?)=(%d*)=(%a*)=(%d*)$")
        if guid then
            local function has(flag) return flags:find(flag, 1, true) ~= nil end
            list[#list + 1] = { guid = "Player-" .. guid, response = CODE_RESPONSES[response], roll = tonumber(roll),
                tank = has("t"), offHand = has("o"), addon = has("a"), byHand = has("h"), belowMinEP = has("m"),
                guest = has("g"), notEligible = has("x"), random = has("r") or nil,
                priority = tonumber(priority) and tonumber(priority) / 100 }
        end
    end
    return f[1], tonumber(part), tonumber(parts), list
end

local OUTCOMES = { need = true, offSpec = true, greed = true, disenchant = true, bank = true, given = true,
    random = true }
local USES = { hunter = true, tank = true, offHand = true }

---An item's winner, as the group sees it.
---@class Prorata.ViewWinner
---@field guid string
---@field outcome Prorata.Outcome
---@field use Prorata.Use?
---@field gp number? none for disenchant, bank, given and random
---@field priority number? the winner's priority right after the award; none without a roster

---An item's winner, or none.
---@param drop string
---@param winner Prorata.ViewWinner?
---@return string
function Loot.WinnerMessage(drop, winner)
    if not winner then return "W;" .. drop end
    return ("W;%s;%s;%s;%s;%s;%s"):format(drop, winner.guid, winner.outcome, winner.use or "",
        winner.gp and ns.Prices.Show(winner.gp) or "", winner.priority and tostring(shown(winner.priority)) or "")
end

---The fields of a W message, after "W;": the drop, then the winner or none; nil when it isn't one.
---@param body string
---@return string? drop
---@return Prorata.ViewWinner? winner
function Loot.ParseWinner(body)
    local f = split(body, ";")
    if f[1] == "" then return nil end
    if #f == 1 then return f[1], nil end
    if #f ~= 6 or f[2] == "" or not OUTCOMES[f[3]] or (f[4] ~= "" and not USES[f[4]])
        or (f[5] ~= "" and not tonumber(f[5])) or (f[6] ~= "" and not tonumber(f[6])) then
        return nil
    end
    return f[1], { guid = f[2], outcome = f[3] --[[@as Prorata.Outcome]],
        use = f[4] ~= "" and f[4] --[[@as Prorata.Use]] or nil, gp = tonumber(f[5]),
        priority = tonumber(f[6]) and tonumber(f[6]) / 100 }
end

---An item given already and awarded again to someone else: who has it and who gets it now.
---@class Prorata.HandOver
---@field holder string by GUID
---@field winner string by GUID
---@field link string

---Who trades a given item to its new winner, or no one any more.
---@param drop string
---@param handOver Prorata.HandOver?
---@return string
function Loot.HandOverMessage(drop, handOver)
    if not handOver then return "H;" .. drop end
    return ("H;%s;%s;%s;%s"):format(drop, handOver.holder, handOver.winner, handOver.link)
end

---The fields of an H message, after "H;": the drop, then the hand-over or none; nil when it isn't one.
---@param body string
---@return string? drop
---@return Prorata.HandOver? handOver
function Loot.ParseHandOver(body)
    local f = split(body, ";", 4)
    if f[1] == "" then return nil end
    if #f == 1 then return f[1], nil end
    if #f ~= 4 or f[2] == "" or f[3] == "" or not f[4]:find("|Hitem:", 1, true) then return nil end
    return f[1], { holder = f[2], winner = f[3], link = f[4] }
end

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
