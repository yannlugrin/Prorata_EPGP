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
}

---Whether the entry changes the rosters, the rulesets, the permissions, the sessions or the keys registered.
---@param entry Prorata.Entry
---@return boolean
function State.IsChange(entry)
    return APPLY[entry.kind] ~= nil
end

---Rebuilds the guild's rosters, rulesets, permissions, sessions and keys registered from its entries.
---@param guild Prorata.Guild
function State.Rebuild(guild)
    guild.rosters, guild.rulesets, guild.permissions, guild.sessions = {}, {}, {}, {}
    guild.keys, guild.root = {}, nil
    guild.deletedRosters, guild.deletedRulesets = {}, {}
    ns.Ledger.Prune(guild)
    ns.Rulesets.All(guild)
    local entries = guild.entries
    for _, id in ipairs(ns.Ledger.Order(guild)) do
        local entry = entries[id]
        if type(entry.time) == "number" then
            if APPLY[entry.kind] then
                APPLY[entry.kind](guild, id, entry)
            elseif ns.Sessions.Carries(entry) then
                -- An award carrying its session's bank, disenchanter or item choice: still an award, not a change.
                ns.Sessions.ApplyAward(guild, id, entry)
            end
        end
    end
end

---An entry was added to the guild's ledger: a change that comes last in the replay is applied; one that takes its
---place before others rebuilds the whole.
---@param guild Prorata.Guild
---@param id string
---@param entry Prorata.Entry
---@param last boolean whether it comes last: written here, after every entry held
function State.Added(guild, id, entry, last)
    local apply = APPLY[entry.kind] or (ns.Sessions.Carries(entry) and ns.Sessions.ApplyAward) or nil
    if not apply then return end
    if last then
        apply(guild, id, entry)
    else
        State.Rebuild(guild)
    end
end
