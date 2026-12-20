local _, ns = ...
---@cast ns Prorata.Namespace

---Sync: catching up on the entries written while a player was offline. Each player's ends are the last entries of what
---they hold whole (Sync.Ends): everything before them, they hold. Who holds an entry past someone's ends sends them what
---comes after those ends (Sync.After). Players up to 0.4.0 send their heads and a Bloom filter of the IDs they hold
---instead, and get every entry the filter surely lacks (Sync.Lacks). The messages are Live's; this is what they carry
---and what to send.
---@class Prorata.Sync
local Sync = {}
ns.Sync = Sync

-- Bits per entry, and bit positions per ID: about 1% of the IDs not held pass for held. Those come back as missing
-- parents, asked for by ID.
local BITS_PER_ENTRY = 10
local HASHES = 7
-- The smallest filter, in bytes.
local MIN_BYTES = 8

---@class Prorata.BloomFilter
---@field bytes integer[] the bits, 8 to a byte, from 1
---@field hashes integer

---The bit positions of an ID: double hashing over two 32-bit words of the ID, itself a hash (hexadecimal).
---@param id string
---@param size integer bits
---@param hashes integer
---@return integer[] positions counted from 0
local function positions(id, size, hashes)
    local h1 = tonumber(id:sub(1, 8), 16) or 0
    local h2 = (tonumber(id:sub(9, 16), 16) or 0) * 2 + 1
    local list = {}
    for i = 0, hashes - 1 do list[#list + 1] = (h1 + i * h2) % size end
    return list
end

---A Bloom filter of the IDs of the guild's entries, its sandboxes' (Sandbox), and those it rejected (Ledger.Reject):
---none is to send.
---@param guild Prorata.Guild
---@return Prorata.BloomFilter
function Sync.Filter(guild)
    local rejected, sandboxed, count = guild.rejected or {}, guild.sandboxEntries or {}, 0
    for _ in pairs(guild.entries) do count = count + 1 end
    for _ in pairs(sandboxed) do count = count + 1 end
    for _ in pairs(rejected) do count = count + 1 end
    local size = math.max(MIN_BYTES, math.ceil(count * BITS_PER_ENTRY / 8))
    local bytes = {}
    for i = 1, size do bytes[i] = 0 end
    local function add(id)
        for _, position in ipairs(positions(id, size * 8, HASHES)) do
            local index, mask = math.floor(position / 8) + 1, 2 ^ (position % 8)
            if math.floor(bytes[index] / mask) % 2 == 0 then bytes[index] = bytes[index] + mask end
        end
    end
    for id in pairs(guild.entries) do add(id) end
    for id in pairs(sandboxed) do add(id) end
    -- The rejected ones too: not to send again.
    for id in pairs(rejected) do add(id) end
    return { bytes = bytes, hashes = HASHES }
end

---Whether the filter may hold the ID: false is certain, true may be wrong.
---@param filter Prorata.BloomFilter
---@param id string
---@return boolean
function Sync.MayHold(filter, id)
    local bytes = filter.bytes
    for _, position in ipairs(positions(id, #bytes * 8, filter.hashes)) do
        local index, mask = math.floor(position / 8) + 1, 2 ^ (position % 8)
        if math.floor((bytes[index] or 0) / mask) % 2 == 0 then return false end
    end
    return true
end

---The filter as a string, a byte a character, to send.
---@param filter Prorata.BloomFilter
---@return string
function Sync.Pack(filter)
    local chars = {}
    for i, byte in ipairs(filter.bytes) do chars[i] = string.char(byte) end
    return table.concat(chars)
end

---A filter from what Sync.Pack made; nil for anything else.
---@param text any
---@param hashes any
---@return Prorata.BloomFilter?
function Sync.Unpack(text, hashes)
    if type(text) ~= "string" or #text == 0 or type(hashes) ~= "number" or hashes < 1 or hashes > 32 then return nil end
    local bytes = {}
    for i = 1, #text do bytes[i] = text:byte(i) end
    return { bytes = bytes, hashes = math.floor(hashes) }
end

---Whether a parent counts as held: held, or rejected (Ledger.Reject), which no one holds.
---@param guild Prorata.Guild
---@param id any
---@return boolean
local function known(guild, id)
    return type(id) == "string" and (guild.entries[id] ~= nil or (guild.rejected ~= nil and guild.rejected[id] ~= nil))
end

---The ends of what the guild holds whole: its signed entries whose parents it holds, all whole too (a rejected parent
---counts as held), that no other whole entry names as a parent; the ledger's, then the sandboxes' apart. An entry
---received live before its parents isn't whole, nor is any entry after it: sync brings what comes after the ends, the
---missing parents with it. A branch has an end of its own. The same entries give the same ends on every client.
---@param guild Prorata.Guild
---@return string[] ends the ledger's, sorted
---@return string[] sandbox the sandboxes', sorted
---@return table<string, true> whole the entries held whole, the ledger's and the sandboxes'
function Sync.Ends(guild)
    local entries, whole, named = guild.entries, {}, {}
    -- The replay order puts an entry after its parents.
    for _, id in ipairs(ns.Ledger.Order(guild)) do
        local entry = entries[id]
        local parents = type(entry.parents) == "table" and entry.parents or {}
        local ok = ns.Ledger.Shareable(entry)
        for _, parent in ipairs(parents) do
            if ok and not whole[parent] and not (type(parent) == "string" and guild.rejected and guild.rejected[parent]) then
                ok = false
            end
        end
        if ok then
            whole[id] = true
            for _, parent in ipairs(parents) do named[parent] = true end
        end
    end
    -- The sandboxes': few, by their parents. A sandbox entry's parents are the ledger's and its sandbox's.
    local sandboxed, sandboxWhole, sandboxNamed = guild.sandboxEntries or {}, {}, {}
    local function isWhole(id)
        if sandboxWhole[id] ~= nil then return sandboxWhole[id] end
        sandboxWhole[id] = false
        local entry = sandboxed[id]
        local ok = ns.Ledger.Shareable(entry)
        for _, parent in ipairs(type(entry.parents) == "table" and entry.parents or {}) do
            if not ok then break end
            if sandboxed[parent] then
                ok = isWhole(parent)
            elseif not whole[parent] and not (type(parent) == "string" and guild.rejected and guild.rejected[parent]) then
                ok = false
            end
        end
        sandboxWhole[id] = ok
        return ok
    end
    for id, entry in pairs(sandboxed) do
        if isWhole(id) then
            for _, parent in ipairs(type(entry.parents) == "table" and entry.parents or {}) do sandboxNamed[parent] = true end
        end
    end
    local ends, sandbox = {}, {}
    for id in pairs(whole) do
        if not named[id] then ends[#ends + 1] = id end
    end
    for id, ok in pairs(sandboxWhole) do
        if ok and not sandboxNamed[id] then sandbox[#sandbox + 1] = id end
    end
    table.sort(ends)
    table.sort(sandbox)
    for id, ok in pairs(sandboxWhole) do
        if ok then whole[id] = true end
    end
    return ends, sandbox, whole
end

---How many entries the guild holds, the ledger's and the sandboxes': a player compares theirs with another's to know
---about how many they lack.
---@param guild Prorata.Guild
---@return integer
function Sync.Count(guild)
    local count = #ns.Ledger.Order(guild)
    for _ in pairs(guild.sandboxEntries or {}) do count = count + 1 end
    return count
end

---One player's share of an answer several players send together (players with the same ends, who hold the same entries
---whole): of what the player who asked lacks, the entries held whole in the order sync sends them, cut in `shares`
---pieces in a row; piece `share`. Every player asked makes the same list, so the pieces don't overlap.
---@param guild Prorata.Guild
---@param lacks table<string, true> Sync.After's, or Sync.Gap's
---@param asker string the GUID of the player who asked
---@param share integer from 1
---@param shares integer
---@return table<string, true> ids
---@return integer total the whole list's
function Sync.Share(guild, lacks, asker, share, shares)
    local _, _, whole = Sync.Ends(guild)
    local list = {}
    for _, id in ipairs(Sync.SendOrder(guild, { [asker] = true })) do
        if lacks[id] and whole[id] then list[#list + 1] = id end
    end
    local ids = {}
    for i = math.floor((share - 1) * #list / shares) + 1, math.floor(share * #list / shares) do ids[list[i]] = true end
    return ids, #list
end

---What a player whose ends are given lacks of what the guild holds: every entry that is neither one of their ends nor
---before one. Their ends not held here are skipped. The walk goes back from the guild's heads, the replay order
---reversed, and stops once what's left is all before their ends: after a raid night, it goes through that night's
---entries only, however big the ledger. The sandboxes' entries, few, are gone through whole.
---@param guild Prorata.Guild
---@param ends any their ledger's ends
---@param sandboxEnds any their sandboxes'
---@param landmarks any entries before their ends (Sync.Landmarks): one held places an end not held
---@return table<string, true> ids
function Sync.After(guild, ends, sandboxEnds, landmarks)
    local entries, sandboxed, lacks, theirs = guild.entries, guild.sandboxEntries or {}, {}, {}
    -- Their sandbox entries, from their ends back, and the ledger's entries those name.
    local stack, theirSandbox = {}, {}
    for _, id in ipairs(type(sandboxEnds) == "table" and sandboxEnds or {}) do
        if type(id) == "string" and sandboxed[id] then stack[#stack + 1] = id end
    end
    while stack[1] do
        local id = table.remove(stack)
        if not theirSandbox[id] then
            theirSandbox[id] = true
            for _, parent in ipairs(type(sandboxed[id].parents) == "table" and sandboxed[id].parents or {}) do
                if sandboxed[parent] then
                    stack[#stack + 1] = parent
                elseif type(parent) == "string" and entries[parent] then
                    theirs[parent] = true
                end
            end
        end
    end
    for id in pairs(sandboxed) do
        if not theirSandbox[id] then lacks[id] = true end
    end
    -- The ledger's: "mine" comes after their ends, "theirs" is one of their ends or before one. Every entry is before a
    -- head; going back, an entry's mark is final once its children are gone through.
    local state, pending = {}, 0
    for _, id in ipairs(ns.Ledger.Heads(guild)) do
        state[id] = "mine"
        pending = pending + 1
    end
    local function mark(id)
        if state[id] == "mine" then pending = pending - 1 end
        state[id] = "theirs"
    end
    for id in pairs(theirs) do mark(id) end
    for _, list in ipairs({ ends, landmarks }) do
        for _, id in ipairs(type(list) == "table" and list or {}) do
            if type(id) == "string" and entries[id] then mark(id) end
        end
    end
    local order = ns.Ledger.Order(guild)
    local i = #order
    while pending > 0 and i >= 1 do
        local id = order[i]
        i = i - 1
        local parents = type(entries[id].parents) == "table" and entries[id].parents or {}
        if state[id] == "mine" then
            pending = pending - 1
            lacks[id] = true
            for _, parent in ipairs(parents) do
                if type(parent) == "string" and entries[parent] and state[parent] == nil then
                    state[parent] = "mine"
                    pending = pending + 1
                end
            end
        elseif state[id] == "theirs" then
            for _, parent in ipairs(parents) do
                if type(parent) == "string" and entries[parent] then mark(parent) end
            end
        end
    end
    return lacks
end

---What fills a player's gaps: of what they lack (Sync.After), the entries they name as missing and those before them,
---back to what they hold, and the sandboxes' they lack, few. A batch lost on the way leaves such a gap: asked again,
---the player who answered sends that piece only, not all that came after their ends.
---@param guild Prorata.Guild
---@param lacks table<string, true> Sync.After's
---@param missing string[] what they name and don't hold: missing parents (Ledger.Missing), and the ends of the player
---asked they don't hold (a last batch lost)
---@return table<string, true> ids
function Sync.Gap(guild, lacks, missing)
    local entries, gap, stack = guild.entries, {}, {}
    for id in pairs(lacks) do
        if not entries[id] then gap[id] = true end
    end
    for _, id in ipairs(missing) do
        if lacks[id] then stack[#stack + 1] = id end
    end
    while stack[1] do
        local id = table.remove(stack)
        if not gap[id] then
            gap[id] = true
            local entry = entries[id]
            for _, parent in ipairs(entry and type(entry.parents) == "table" and entry.parents or {}) do
                if lacks[parent] and not gap[parent] then stack[#stack + 1] = parent end
            end
        end
    end
    return gap
end

-- Steps back from an end, at most, for its landmarks.
local LANDMARK_STEPS = 1024

---Entries before the ledger's ends: each end's parents (an end joining branches names each), then 2, 4, 8 and so on
---steps back along the first parent, up to 1024. Who doesn't hold an end, having written apart meanwhile, places it by
---the newest of these they hold, and sends what comes after that, not the whole chain. About 11 an end.
---@param guild Prorata.Guild
---@param ends string[] Sync.Ends'
---@return string[]
function Sync.Landmarks(guild, ends)
    local entries, list, seen = guild.entries, {}, {}
    for _, id in ipairs(ends) do
        local step, mark = 1, 2
        local entry = entries[id]
        for _, parent in ipairs(entry and type(entry.parents) == "table" and entry.parents or {}) do
            if type(parent) == "string" and entries[parent] and not seen[parent] then
                seen[parent] = true
                list[#list + 1] = parent
            end
        end
        local first = entry and type(entry.parents) == "table" and entry.parents[1]
        entry = type(first) == "string" and entries[first] or nil
        while entry and step < LANDMARK_STEPS do
            local parent = type(entry.parents) == "table" and entry.parents[1]
            if type(parent) ~= "string" or not entries[parent] then break end
            entry = entries[parent]
            step = step + 1
            if step == mark then
                if not seen[parent] then
                    seen[parent] = true
                    list[#list + 1] = parent
                end
                mark = mark * 2
            end
        end
    end
    return list
end

---Whether the guild doesn't hold one of these IDs, nor rejected it: someone whose ends these are holds entries it lacks.
---@param guild Prorata.Guild
---@param ids any
---@return integer count of those not held
function Sync.Unknown(guild, ids)
    local count = 0
    for _, id in ipairs(type(ids) == "table" and ids or {}) do
        if type(id) == "string" and not known(guild, id) and not (guild.sandboxEntries and guild.sandboxEntries[id]) then
            count = count + 1
        end
    end
    return count
end

---The guild's entries in the order sync sends them: the guild's chain first, then the chains of the rosters the players
---who asked are members of, then the others'; each chain in replay order; the sandboxes' entries last (Sandbox).
---@param guild Prorata.Guild
---@param askers table<string, true>? by player GUID
---@return string[]
function Sync.SendOrder(guild, askers)
    local order, first, rest = ns.Ledger.Order(guild), {}, {}
    local mine = {}
    for guid in pairs(askers or {}) do
        for id in pairs(guild.rosters) do
            if ns.Rosters.IsMember(guild, id, guid) then mine[id] = true end
        end
    end
    for _, id in ipairs(order) do
        local scope = ns.Ledger.Scope(guild.entries[id])
        if scope == ns.Ledger.GUILD or mine[scope] then first[#first + 1] = id else rest[#rest + 1] = id end
    end
    for _, id in ipairs(rest) do first[#first + 1] = id end
    for _, id in ipairs(ns.Sandbox.Order(guild)) do first[#first + 1] = id end
    return first
end

---What a player whose heads and filter are given lacks of the guild's entries, in replay order: every entry the filter
---surely lacks, but their heads. Not their heads' ancestors: an entry received live may have come without its parents.
---The few entries the filter wrongly holds come back as missing parents, asked for by ID.
---@param guild Prorata.Guild
---@param heads string[]
---@param filter Prorata.BloomFilter
---@return string[]
function Sync.Lacks(guild, heads, filter)
    local theirs, list = {}, {}
    for _, id in ipairs(heads) do theirs[id] = true end
    for _, id in ipairs(Sync.SendOrder(guild)) do
        if not theirs[id] and not Sync.MayHold(filter, id) then list[#list + 1] = id end
    end
    return list
end
