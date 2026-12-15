local _, ns = ...
---@cast ns Prorata.Namespace

---The add-on versions the other players run, as their messages give them this session, and how two versions compare.
---@class Prorata.Versions
local Versions = {}
ns.Versions = Versions

-- The messages' format. A player whose messages carry a higher one runs a version this one can't read. 2: every message
-- carries its sender's public key. 3: key asks and endorsements, whispered. 4: endorsements vouching for the endorsed
-- character's guild rank. 5: rank asks and endorsements, whispered. 6: an officer can witness; three keys. 7: no rank
-- asks; endorsements vouch for the key alone. 8: sessions witnessed (witness asks and signatures, whispered).
--- 9: a session's start undone undoes the whole session.
Versions.PROTOCOL = 10

---@class Prorata.Version
---@field major integer
---@field minor integer
---@field patch integer
---@field pre string? the pre-release, "beta.1"
---@field commits integer the commits after that tag: the packager's builds between two releases

---A version as the packager writes it: "1.2.3", "v1.2.3", "1.2.3-beta.1", or a build after a tag,
---"1.2.3-beta.1-26-g8372d25". Nil for an unpackaged build ("Dev") or anything else.
---@param text any
---@return Prorata.Version?
function Versions.Parse(text)
    if type(text) ~= "string" then return nil end
    local major, minor, patch, rest = text:match("^v?(%d+)%.(%d+)%.(%d+)(.*)$")
    if not major then return nil end
    local commits = 0
    local pre, count = rest:match("^(.-)%-(%d+)%-g%x+$")
    if count then
        rest, commits = pre, tonumber(count)
    end
    if rest ~= "" and not rest:match("^%-[%w%.%-]+$") then return nil end
    return { major = tonumber(major), minor = tonumber(minor), patch = tonumber(patch),
        pre = rest ~= "" and rest:sub(2) or nil, commits = commits }
end

---Semantic versioning's order of two pre-releases: identifier by identifier, numbers by value and before words; a
---shorter one first when the other goes on.
---@param a string
---@param b string
---@return integer -1, 0 or 1
local function comparePre(a, b)
    local partsA, partsB = {}, {}
    for part in a:gmatch("[^%.]+") do partsA[#partsA + 1] = part end
    for part in b:gmatch("[^%.]+") do partsB[#partsB + 1] = part end
    for i = 1, math.max(#partsA, #partsB) do
        local x, y = partsA[i], partsB[i]
        if x == nil then return -1 end
        if y == nil then return 1 end
        local nx, ny = tonumber(x), tonumber(y)
        if nx and ny then
            if nx ~= ny then return nx < ny and -1 or 1 end
        elseif nx then
            return -1
        elseif ny then
            return 1
        elseif x ~= y then
            return x < y and -1 or 1
        end
    end
    return 0
end

---How version a compares to version b: -1 older, 0 the same, 1 newer; nil when either isn't a version (an unpackaged
---build).
---@param a string?
---@param b string?
---@return integer?
function Versions.Compare(a, b)
    local va, vb = Versions.Parse(a), Versions.Parse(b)
    if not va or not vb then return nil end
    for _, key in ipairs({ "major", "minor", "patch" }) do
        if va[key] ~= vb[key] then return va[key] < vb[key] and -1 or 1 end
    end
    -- A release comes after its pre-releases.
    if va.pre ~= vb.pre then
        if not va.pre then return 1 end
        if not vb.pre then return -1 end
        local order = comparePre(va.pre, vb.pre)
        if order ~= 0 then return order end
    end
    if va.commits ~= vb.commits then return va.commits < vb.commits and -1 or 1 end
    return 0
end

---Whether version a is newer than version b; false when either isn't a version.
---@param a string?
---@param b string?
---@return boolean
function Versions.IsNewer(a, b)
    return Versions.Compare(a, b) == 1
end

---@class Prorata.PeerVersion
---@field version string
---@field protocol integer

-- By GUID, this session.
---@type table<string, Prorata.PeerVersion>
local seen = {}
---@type string? the newest version seen, the player's own included
local newest

---Notes the version a player's message gave. Returns whether it is news: another version than known for them.
---@param guid string
---@param version string
---@param protocol integer
---@return boolean
function Versions.Seen(guid, version, protocol)
    local known = seen[guid]
    if known and known.version == version and known.protocol == protocol then return false end
    seen[guid] = { version = version, protocol = protocol }
    if not newest or Versions.IsNewer(version, newest) then
        if Versions.Parse(version) then newest = version end
    end
    return true
end

---The version a player runs, as their last message gave it; nil before one.
---@param guid string
---@return Prorata.PeerVersion?
function Versions.Of(guid)
    return seen[guid]
end

---Whether a version is behind the newest one seen, the player's own included.
---@param version string
---@param own string the player's own version
---@return boolean
function Versions.IsOutdated(version, own)
    local latest = newest
    if Versions.IsNewer(own, latest) or not latest then latest = own end
    return Versions.IsNewer(latest, version)
end

---Forgets every version seen: for the tests.
function Versions.Reset()
    seen, newest = {}, nil
end
