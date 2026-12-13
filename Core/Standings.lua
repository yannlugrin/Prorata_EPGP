local _, ns = ...
---@cast ns Prorata.Namespace

---The standings, replayed from a roster's ledger: each player's EP, GP and priority.
---@class Prorata.Standings
local Standings = {}
ns.Standings = Standings

---@class Prorata.Balance
---@field ep number
---@field gp number the GP charged, without the base GP

---@class Prorata.Standing
---@field guid string
---@field name string
---@field ep number
---@field gp number the GP charged, without the base GP
---@field priority number EP / (base GP + GP)
---@field member boolean a member of the roster
---@field attending boolean in one of the roster's open sessions
---@field belowMinEP boolean

---Each player's EP and GP in the roster, replaying its ledger in order: the reverted entries skipped, an amended entry
---counted with its last amend's values in its place, and an entry with a uniqueness key counted once per player.
---@param guild Prorata.Guild
---@param roster string
---@return table<string, Prorata.Balance> by GUID
function Standings.Balances(guild, roster)
    local balances = {}
    local function balance(guid)
        local b = balances[guid]
        if not b then
            b = { ep = 0, gp = 0 }
            balances[guid] = b
        end
        return b
    end
    local ids = ns.Ledger.Entries(guild, roster)
    local skipped, counts = ns.Ledger.Skipped(guild, roster, ids), ns.Ledger.Counts
    local amends = ns.Ledger.Amends(guild, roster)
    for _, id in ipairs(ids) do
        local entry = guild.entries[id]
        if skipped[id] ~= true then
            if entry.kind == "ep" then
                local amount, bonus = ns.Ledger.Values(entry, amends[id])
                for _, guid in ipairs(entry.players) do
                    if counts(skipped, id, guid) then
                        local b = balance(guid)
                        b.ep = b.ep + amount + (bonus or 0)
                    end
                end
            elseif entry.kind == "gp" then
                for _, guid in ipairs(entry.players) do
                    if counts(skipped, id, guid) then
                        local b = balance(guid)
                        b.gp = b.gp + entry.amount
                    end
                end
            elseif entry.kind == "decay" then
                local factor = 1 - entry.percent / 100
                local epFactor = entry.only == "gp" and 1 or factor
                local gpFactor = entry.only == "ep" and 1 or factor
                if entry.players then
                    for _, guid in ipairs(entry.players) do
                        local b = balances[guid]
                        if b then b.ep, b.gp = b.ep * epFactor, b.gp * gpFactor end
                    end
                else
                    for _, b in pairs(balances) do b.ep, b.gp = b.ep * epFactor, b.gp * gpFactor end
                end
            end
        end
    end
    return balances
end

---EP / (base GP + GP). GP taken below 0 by a correction counts as 0.
---@param ep number
---@param gp number
---@param baseGP number at least 1
---@return number
function Standings.Priority(ep, gp, baseGP)
    return ep / (baseGP + math.max(gp, 0))
end

---The roster's standings, the highest priority first, then by name. By default only its members and the players in
---one of its open sessions; everyone in its ledger with `everyone`.
---@param guild Prorata.Guild
---@param roster string
---@param everyone boolean?
---@return Prorata.Standing[]
function Standings.List(guild, roster, everyone)
    local data = guild.rosters[roster]
    local balances = Standings.Balances(guild, roster)
    for guid, membership in pairs(data.members) do
        if membership.active and not balances[guid] then balances[guid] = { ep = 0, gp = 0 } end
    end
    local list, attendees = {}, ns.Sessions.Attending(guild, roster)
    for guid in pairs(attendees) do
        if not balances[guid] then balances[guid] = { ep = 0, gp = 0 } end
    end
    for guid, b in pairs(balances) do
        local member = ns.Rosters.IsMember(guild, roster, guid)
        local attending = attendees[guid] == true
        if everyone or member or attending then
            list[#list + 1] = {
                guid = guid,
                name = ns.Characters.Name(guild, guid),
                ep = b.ep,
                gp = b.gp,
                priority = Standings.Priority(b.ep, b.gp, data.settings.baseGP),
                member = member,
                attending = attending,
                belowMinEP = b.ep < data.settings.minEP,
            }
        end
    end
    table.sort(list, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        return a.name < b.name
    end)
    return list
end

---The player's EP, GP and priority in every active roster where they are a member or have entries.
---@param guild Prorata.Guild
---@param guid string
---@return { roster: string, ep: number, gp: number, priority: number, member: boolean }[] by roster name
function Standings.ForPlayer(guild, guid)
    local list = {}
    for _, roster in ipairs(ns.Rosters.List(guild)) do
        local b = Standings.Balances(guild, roster)[guid]
        local member = ns.Rosters.IsMember(guild, roster, guid)
        if b or member then
            b = b or { ep = 0, gp = 0 }
            list[#list + 1] = {
                roster = roster, ep = b.ep, gp = b.gp, member = member,
                priority = Standings.Priority(b.ep, b.gp, guild.rosters[roster].settings.baseGP),
            }
        end
    end
    return list
end
