local _, ns = ...
---@cast ns Prorata.Namespace

---The canonical bytes of an entry: the same entry gives the same bytes on every client, whatever order its fields were
---set in, so that its ID (their hash) and its signature can be checked anywhere.
---@class Prorata.Canonical
local Canonical = {}
ns.Canonical = Canonical

-- In front of the bytes hashed and signed: a Prorata entry's signature can't pass for anything else's, and a later
-- format gets another version.
Canonical.DOMAIN = "Prorata entry 1\n"

-- The bytes of an entry's ID: the first 16 of their SHA-512.
Canonical.ID_BYTES = 16

-- The fields outside the bytes: the ID is their hash, the signature signs them.
local UNSIGNED = { id = true, sig = true }

local floor, huge, format = math.floor, math.huge, string.format

local encode

---@param value number
---@return string
local function number(value)
    if value ~= value or value == huge or value == -huge then error("canonical: not a finite number", 0) end
    -- -0 and 0 are one number.
    if value == 0 then return "i0;" end
    -- A whole number is written whole; another with 17 digits, enough to give back the same double.
    if value == floor(value) and value > -2 ^ 53 and value < 2 ^ 53 then return format("i%.0f;", value) end
    return format("n%.17g;", value)
end

---@param t table
---@param out string[]
---@param skip table<string, true>?
local function encodeTable(t, out, skip)
    local keys, encodedKeys = {}, {}
    for key in pairs(t) do
        local kind = type(key)
        if kind ~= "string" and kind ~= "number" then error("canonical: a key that is neither a string nor a number", 0) end
        if not (skip and skip[key]) then
            local encodedKey = {}
            encode(key, encodedKey)
            keys[#keys + 1] = key
            encodedKeys[key] = table.concat(encodedKey)
        end
    end
    table.sort(keys, function(a, b) return encodedKeys[a] < encodedKeys[b] end)
    out[#out + 1] = "{"
    for _, key in ipairs(keys) do
        out[#out + 1] = encodedKeys[key]
        encode(t[key], out)
    end
    out[#out + 1] = "}"
end

---Each value is a type letter, then its content: a string's length before its bytes, a table's keys sorted by their
---own bytes. Nothing else than strings, finite numbers, booleans and tables of them.
---@param value any
---@param out string[]
function encode(value, out)
    local kind = type(value)
    if kind == "string" then
        out[#out + 1] = format("s%d:", #value)
        out[#out + 1] = value
    elseif kind == "number" then
        out[#out + 1] = number(value)
    elseif kind == "boolean" then
        out[#out + 1] = value and "t" or "f"
    elseif kind == "table" then
        encodeTable(value, out)
    else
        error("canonical: a value of type " .. kind, 0)
    end
end

---The bytes hashed and signed: the domain, then the entry without its ID and signature.
---@param entry table
---@return string
function Canonical.Bytes(entry)
    local out = { Canonical.DOMAIN }
    encodeTable(entry, out, UNSIGNED)
    return table.concat(out)
end

---The bytes of other signed values (an endorsement, Registry): a domain of their own, then the table.
---@param domain string
---@param t table
---@return string
function Canonical.Encode(domain, t)
    local out = { domain }
    encodeTable(t, out)
    return table.concat(out)
end

---Whether the entry's signature checks with the key it carries: about 250 ms in game, spread over frames inside a
---coroutine (Crypto.Slice). Whether that key is its author's is for the caller to know.
---@param entry table
---@return boolean
function Canonical.Verify(entry)
    local key, sig = entry.pubkey, entry.sig
    if type(key) ~= "string" or #key ~= 64 or not key:match("^%x+$") then return false end
    if type(sig) ~= "string" or #sig ~= 128 or not sig:match("^%x+$") then return false end
    local Crypto = ns.Crypto
    return Crypto.Ed25519.Verify(Canonical.Bytes(entry), Crypto.FromHex(sig), Crypto.FromHex(key)) == true
end

---An entry's ID: the hash of its bytes, in hexadecimal. It doesn't depend on the signature, so the author knows it
---before signing.
---@param entry table
---@return string
function Canonical.Id(entry)
    local Crypto = ns.Crypto
    return Crypto.ToHex(Crypto.SHA512(Canonical.Bytes(entry)):sub(1, Canonical.ID_BYTES))
end
