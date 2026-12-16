local _, ns = ...
---@cast ns Prorata.Namespace

---Sync: catching up on the entries written while a player was offline (Kleppmann's hash graph sync with Bloom filters).
---At login, a player sends their heads and a Bloom filter of the IDs they hold; who holds entries the filter surely
---lacks sends them; parents still missing (the filter's mistakes, a gap left by a lost message) are asked for by ID until
---the chain is whole. The messages are Live's; this is what they carry and what to send.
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
