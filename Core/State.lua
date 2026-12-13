local _, ns = ...
---@cast ns Prorata.Namespace

---What the ledger's changes make: the rosters with their settings and members, the rulesets with their prices, the
---permissions, the sessions. Nothing changes them but an entry: each module writes its changes as entries and applies
---them here, and the whole is rebuilt by replaying the entries by time, then ID, the last change winning. Every player
---who holds the same entries gets the same rosters, rulesets, permissions and sessions, whatever order the entries
---arrived in.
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
}

---Whether the entry changes the rosters, the rulesets, the permissions or the sessions.
---@param entry Prorata.Entry
---@return boolean
function State.IsChange(entry)
    return APPLY[entry.kind] ~= nil
end

-- The last change applied to each guild's state, by time and ID; not saved: Rebuild sets it.
---@type table<Prorata.Guild, { time: number, id: string }>
local last = setmetatable({}, { __mode = "k" })

---@return boolean
local function before(timeA, idA, timeB, idB)
    if timeA ~= timeB then return timeA < timeB end
    return idA < idB
end

---Rebuilds the guild's rosters, rulesets, permissions and sessions from its entries.
---@param guild Prorata.Guild
function State.Rebuild(guild)
    guild.rosters, guild.rulesets, guild.permissions, guild.sessions = {}, {}, {}, {}
    guild.deletedRosters, guild.deletedRulesets = {}, {}
    ns.Rulesets.All(guild)
    local entries, ids = guild.entries, {}
    for id, entry in pairs(entries) do
        if APPLY[entry.kind] and type(entry.time) == "number" then ids[#ids + 1] = id end
    end
    table.sort(ids, function(a, b) return before(entries[a].time, a, entries[b].time, b) end)
    for _, id in ipairs(ids) do APPLY[entries[id].kind](guild, id, entries[id]) end
    local newest = ids[#ids]
    last[guild] = newest and { time = entries[newest].time, id = newest } or { time = -math.huge, id = "" }
end

---An entry was added to the guild's ledger: a change after the last one applied is applied; one that takes its place
---before it rebuilds the whole.
---@param guild Prorata.Guild
---@param id string
---@param entry Prorata.Entry
function State.Added(guild, id, entry)
    local apply = APPLY[entry.kind]
    if not apply then return end
    local applied = last[guild]
    if applied and type(entry.time) == "number" and before(applied.time, applied.id, entry.time, id) then
        apply(guild, id, entry)
        last[guild] = { time = entry.time, id = id }
    else
        State.Rebuild(guild)
    end
end
