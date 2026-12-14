local _, ns = ...
---@cast ns Prorata.Namespace

---What the ledger's changes make: the rosters with their settings and members, the rulesets with their prices, the
---permissions, the sessions, the keys registered. Nothing changes them but an entry: each module writes its changes as entries and applies
---them here, and the whole is rebuilt by replaying the entries in the chain's order (Ledger.Order), the last change
---winning. Every player who holds the same entries gets the same rosters, rulesets, permissions and sessions, whatever
---order the entries arrived in.
---@class Prorata.State
local State = {}
ns.State = State

-- The kinds of entry that change the state, and who applies each.
---@type table<string, fun(guild: Prorata.Guild, id: string, entry: Prorata.Entry)>
local APPLY = {
    roster = function(guild, id, entry) ns.Rosters.Apply(guild, id, entry) end,
    ruleset = function(guild, id, entry) ns.Rulesets.Apply(guild, id, entry) end,
    permission = function(guild, id, entry) ns.Permissions.Apply(guild, id, entry) end,
    session = function(guild, id, entry) ns.Sessions.Apply(guild, id, entry) end,
    key = function(guild, id, entry) ns.Registry.Apply(guild, id, entry) end,
    rank = function(guild, id, entry) ns.Registry.ApplyRank(guild, id, entry) end,
}

---Whether the entry changes the rosters, the rulesets, the permissions, the sessions or the keys registered.
---@param entry Prorata.Entry
---@return boolean
function State.IsChange(entry)
    return APPLY[entry.kind] ~= nil
end

---Whether an entry counts: its author's guild rank, as the ledger records it at this point of the replay, has the
---permission it needs (Permissions.Needed). Only once the ledger has a root: before, nothing is checked.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return boolean
---@return Prorata.Permission? needed the permission it lacks
function State.Allowed(guild, entry)
    if not guild.root then return true end
    local needed = ns.Permissions.Needed(guild, entry)
    if not needed then return true end
    local rank = ns.Registry.Rank(guild, entry.author)
    if rank ~= nil and ns.Permissions.Allows(guild, needed, rank) then return true end
    return false, needed
end

---One replay of the state. With the root found by a first one, the root's rank counts from the start of the chain, and
---the entries their author's rank doesn't allow are set aside (`denied`) instead of applied.
---@param guild Prorata.Guild
---@param root string? the root key entry's ID
local function replay(guild, root)
    guild.rosters, guild.rulesets, guild.permissions, guild.sessions = {}, {}, {}, {}
    guild.keys, guild.root, guild.ranks, guild.denied = {}, root, {}, {}
    guild.deletedRosters, guild.deletedRulesets = {}, {}
    ns.Rulesets.All(guild)
    local entries = guild.entries
    if root then
        local entry = entries[root]
        guild.ranks[entry.author] = { rank = entry.rank, id = root, root = true }
    end
    for _, id in ipairs(ns.Ledger.Order(guild)) do
        local entry = entries[id]
        if type(entry.time) == "number" then
            local allowed, needed = State.Allowed(guild, entry)
            if not allowed then
                guild.denied[id] = needed
            elseif APPLY[entry.kind] then
                APPLY[entry.kind](guild, id, entry)
            end
        end
    end
end

---Rebuilds the guild's rosters, rulesets, permissions, sessions, keys and ranks registered from its entries, and the
---entries that don't count for their author's rank: a first replay finds the root, a second checks every entry with it.
---@param guild Prorata.Guild
function State.Rebuild(guild)
    replay(guild, nil)
    if guild.root then replay(guild, guild.root) end
end

---An entry was added to the guild's ledger: a change that comes last in the replay is applied; one that takes its
---place before others rebuilds the whole.
---@param guild Prorata.Guild
---@param id string
---@param entry Prorata.Entry
---@param last boolean whether it comes last: written here, after every entry held
function State.Added(guild, id, entry, last)
    if not last then
        State.Rebuild(guild)
        return
    end
    local allowed, needed = State.Allowed(guild, entry)
    if not allowed then
        guild.denied = guild.denied or {}
        guild.denied[id] = needed
        return
    end
    local apply = APPLY[entry.kind]
    if not apply then return end
    local hadRoot = guild.root
    apply(guild, id, entry)
    -- The root found: the entries before it are checked with its rank from the start.
    if guild.root and not hadRoot then State.Rebuild(guild) end
end
