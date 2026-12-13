local _, ns = ...
---@cast ns Prorata.Namespace

---The account's key pair, Ed25519: it signs the entries written from this installation. A reinstall or a second
---computer makes another one, so a character can have several keys.
---@class Prorata.Keys
local Keys = {}
ns.Keys = Keys

-- The game gives add-ons no secure random source, and Forever has no math.randomseed: the seed hashes values that differ
-- on every machine and at every moment.
---@return string
local function entropy()
    local x, y = GetCursorPosition()
    local parts = {
        tostring(debugprofilestop()), tostring(GetTime()), tostring(time()), tostring(GetServerTime()),
        tostring(collectgarbage("count")), tostring({}), tostring(UnitGUID("player")), tostring(x), tostring(y),
    }
    for _ = 1, 16 do parts[#parts + 1] = tostring(fastrandom(0, 2147483647)) end
    return table.concat(parts, "|")
end

---@param key any
---@return boolean
local function valid(key)
    return type(key) == "table" and type(key.seed) == "string" and #key.seed == 64
        and type(key.public) == "string" and #key.public == 64
end

---Makes the account's key pair if there is none yet: once per installation, about 120 ms in game.
function Keys.Ensure()
    if valid(ns.data.key) then return end
    local Crypto = ns.Crypto
    local seed = Crypto.SHA512(entropy()):sub(1, 32)
    ns.data.key = { seed = Crypto.ToHex(seed), public = Crypto.ToHex(Crypto.Ed25519.PublicKey(seed)) }
end

---The account's public key, in hexadecimal; nil before Keys.Ensure.
---@return string?
function Keys.Public()
    local key = ns.data and ns.data.key
    if key and valid(key) then return key.public end
end

---Signs bytes with the account's key: about 120 ms in game, spread over frames inside a coroutine (Crypto.Slice).
---@param bytes string
---@return string signature 64 bytes
function Keys.Sign(bytes)
    local Crypto, key = ns.Crypto, ns.data.key
    assert(key and valid(key), "Keys.Sign before Keys.Ensure")
    return Crypto.Ed25519.Sign(bytes, Crypto.FromHex(key.seed), Crypto.FromHex(key.public))
end

---Signs an entry written with the account's key: its `sig`, the signature of its canonical bytes, in hexadecimal. The
---signature isn't part of the bytes, so the entry's ID stays.
---@param entry Prorata.Entry
function Keys.SignEntry(entry)
    entry.sig = ns.Crypto.ToHex(Keys.Sign(ns.Canonical.Bytes(entry)))
end
