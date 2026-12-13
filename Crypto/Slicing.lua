-- Slicing for the crypto code: inside a coroutine, long hashes and signature operations yield along the way, so a
-- caller can spread one over several frames; outside one, they never yield. Each slice point marks about 0.3 to 0.6 ms
-- of work in game: a SHA-512 block, a bit of scalar multiplication, 16 steps of a field inversion or square root.

local _, ns = ...
---@cast ns Prorata.Namespace

---@class Prorata.Crypto
---@field SHA512 fun(message: string): string set by SHA512.lua
---@field ToHex fun(binary: string): string set by SHA512.lua
---@field FromHex fun(hex: string): string set by SHA512.lua
---@field Ed25519 Prorata.Ed25519 set by Ed25519.lua
local Crypto = {}
ns.Crypto = Crypto

-- Slice points between two yields: about 1.5 to 2.4 ms of work in a frame.
local POINTS_PER_SLICE = 4

-- The coroutine that last passed a slice point, and the points it passed since its last yield: each coroutine starts
-- counting from zero, whatever another one left.
---@type thread?
local counting
local points = 0

-- Crypto.Protected's coroutines: the caller's coroutine they count for, or false when the caller isn't in one.
---@type table<thread, thread|false>
local owners = setmetatable({}, { __mode = "k" })

---A slice point: inside a coroutine, yields once POINTS_PER_SLICE points passed since its last yield.
function Crypto.Slice()
    local thread = coroutine.running()
    if not thread then return end
    local owner = owners[thread]
    if owner == false then return end
    owner = owner or thread
    if owner ~= counting then counting, points = owner, 0 end
    points = points + 1
    if points < POINTS_PER_SLICE then return end
    points = 0
    coroutine.yield()
end

---pcall for sliced work: Lua 5.1 can't yield across pcall, so a slice point inside one would fail as an error. The
---function runs in a coroutine of its own that counts its slice points for the caller's coroutine and passes its yields
---on to it; it doesn't yield for a caller outside a coroutine.
---@param f function
---@return boolean ok
---@return any ... f's results, or the error
function Crypto.Protected(f, ...)
    local function pack(...) return { n = select("#", ...), ... } end
    local caller = coroutine.running()
    ---@type thread|false
    local owner = false
    if caller then
        owner = owners[caller]
        if owner == nil then owner = caller end
    end
    local thread = coroutine.create(f)
    owners[thread] = owner
    local results = pack(coroutine.resume(thread, ...))
    while results[1] and coroutine.status(thread) ~= "dead" do
        coroutine.yield()
        results = pack(coroutine.resume(thread))
    end
    return unpack(results, 1, results.n)
end
