local _, ns = ...
---@cast ns Prorata.Namespace

---Who may do what in the guild: each permission goes to a guild rank and every rank above it (a lower rank index). The
---guild master (rank 0) always may, so a wrong setting can always be fixed. Outside a guild, everything is allowed. Every
---change is a permission entry in the ledger, which Permissions.Apply makes (State).
---@class Prorata.Permissions
local Permissions = {}
ns.Permissions = Permissions

---@alias Prorata.Permission "permissions"|"config"|"rosters"|"epgp"

---The permissions, in the order shown: change the permissions; change the guild's config (GP formula, item prices);
---manage the rosters (create, rename, archive, delete, settings, members); handle EP and GP (give, charge, award, decay,
---undo, sessions).
---@type Prorata.Permission[]
Permissions.KEYS = { "permissions", "config", "rosters", "epgp" }

---A permission's name, as the settings show it.
---@param key Prorata.Permission
---@return string
function Permissions.Name(key)
    local L = ns.L
    local names = {
        permissions = L["Change the permissions"],
        config = L["Change the GP prices"],
        rosters = L["Manage the rosters"],
        epgp = L["Handle EP and GP"],
    }
    return names[key] or key
end

---The lowest rank allowed by default: ranks 0 to 2.
Permissions.DEFAULT_RANK = 2

-- The highest rank index the game has: ten ranks, 0 to 9.
local MAX_RANK = 9

local KNOWN = {}
for _, key in ipairs(Permissions.KEYS) do KNOWN[key] = true end

---Whether a value is a rank index the game has.
---@param rank any
---@return boolean
local function validRank(rank)
    return type(rank) == "number" and rank == math.floor(rank) and rank >= 0 and rank <= MAX_RANK
end

---A permission's lowest rank allowed, and who set it when.
---@class Prorata.PermissionSetting
---@field rank integer the lowest rank allowed, by rank index (0 = guild master)
---@field at number
---@field by string the GUID of who set it

---The lowest rank allowed: the rank index given and every rank above it.
---@param guild Prorata.Guild
---@param key Prorata.Permission
---@return integer
function Permissions.Rank(guild, key)
    local set = guild.permissions and guild.permissions[key]
    return set and set.rank or Permissions.DEFAULT_RANK
end

---Whether a player of that rank index has the permission; the guild master always has.
---@param guild Prorata.Guild
---@param key Prorata.Permission
---@param rankIndex integer
---@return boolean
function Permissions.Allows(guild, key, rankIndex)
    return rankIndex == 0 or rankIndex <= Permissions.Rank(guild, key)
end

---The highest rank the author can give the permission to change the permissions: not above their own, so that they
---can't take it from their own rank. Any rank for the guild master, or when the author's rank isn't known.
---@param key Prorata.Permission
---@param authorRank integer?
---@return integer
function Permissions.HighestRank(key, authorRank)
    if key ~= "permissions" or not authorRank then return 0 end
    return authorRank
end

---Sets a permission's lowest rank allowed. The permission to change the permissions can't go above the author's own
---rank: no one takes it from their own rank (the guild master always keeps it).
---@param guild Prorata.Guild
---@param key Prorata.Permission
---@param rank integer a rank index, 0 to 9
---@param now number
---@param author string
---@param authorRank integer? the author's rank index; nil when not known
---@return boolean ok
---@return "permission"|"rank"|"own"? error
function Permissions.Set(guild, key, rank, now, author, authorRank)
    if not KNOWN[key] then return false, "permission" end
    if not validRank(rank) then return false, "rank" end
    if rank < Permissions.HighestRank(key, authorRank) then return false, "own" end
    local old = Permissions.Rank(guild, key)
    if rank ~= old then
        ns.Ledger.Record(guild, { kind = "permission", key = key, old = old, new = rank }, now, author)
    end
    return true
end

---The permission an entry needs to count (State: rights checked on receipt), or nil. Nothing related to a raid needs
---one, since a group leader or master looter can be anyone: a session's start, end and lead changes, and the entries
---written in a session of the same roster (session EP, awards, loot, their amends and undos). Key and rank entries count
---by their endorsements. The rest: a permission change needs "permissions"; a ruleset's (formula, prices), "config"; a
---roster's, and the starting EP of a member added, "rosters"; any other EP or GP (corrections, decays, awards outside a
---session, their amends and undos), "epgp".
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return Prorata.Permission?
function Permissions.Needed(guild, entry)
    local kind = entry.kind
    if kind == "key" or kind == "rank" or kind == "session" then return nil end
    if kind == "permission" then return "permissions" end
    if kind == "ruleset" then return "config" end
    if kind == "roster" then return "rosters" end
    local session = type(entry.session) == "string" and guild.sessions and guild.sessions[entry.session]
    if session and session.roster == entry.roster then return nil end
    if kind == "ep" and entry.reason == "starting" then return "rosters" end
    return "epgp"
end

---Makes a permission entry's change (State); an unknown permission or rank changes nothing.
---@param guild Prorata.Guild
---@param _ string the entry's ID
---@param entry Prorata.Entry
function Permissions.Apply(guild, _, entry)
    if not KNOWN[entry.key] or not validRank(entry.new) then return end
    guild.permissions = guild.permissions or {}
    guild.permissions[entry.key] = { rank = entry.new, at = entry.time, by = entry.author }
end
