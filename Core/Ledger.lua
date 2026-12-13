local _, ns = ...
---@cast ns Prorata.Namespace

---The ledger: every EP award, GP charge, decay and revert, and every change to the rosters, the rulesets and the
---permissions, as entries that are never changed once written. A mistake is fixed by reverting its entry; the standings
---are replayed from the entries (Standings), and the rosters, rulesets and permissions too (State). A change to them
---changes no standing, and can't be reverted: another change undoes it.
---@class Prorata.Ledger
local Ledger = {}
ns.Ledger = Ledger

---@alias Prorata.EntryKind "ep"|"gp"|"decay"|"revert"|"roster"|"loot"|"ruleset"|"permission"
---@alias Prorata.Outcome "need"|"offSpec"|"greed"|"disenchant"|"bank"
---@alias Prorata.Use "hunter"|"tank"|"offHand"
---@alias Prorata.RosterChange "create"|"rename"|"setting"|"ruleset"|"add"|"remove"|"archive"|"unarchive"|"delete"
---@alias Prorata.RulesetChange "create"|"rename"|"delete"|"setting"|"reset"|"price"
---@alias Prorata.EntryReason "session"|"bonus"|"starting"|"loot"|"correction"|"decay"

---@class Prorata.Entry
---@field roster string? the roster's ID: every entry belongs to one roster, but a ruleset's or a permission's change
---@field kind Prorata.EntryKind
---@field time number seconds, from time(): when it was written
---@field author string the GUID of the character that wrote it
---@field reason Prorata.EntryReason? why: "session" (a session's EP), "bonus" (present at a session's start), "starting" (the roster's starting EP), "loot", "correction", "decay"
---@field players string[]? the GUIDs it applies to; a decay without players applies to everyone in the roster's ledger
---@field amount number? EP or GP; negative to take some away
---@field percent number? a decay's percentage
---@field only "ep"|"gp"? a decay of EP only or GP only; of both without it
---@field session string? the session it was written in
---@field item string? the item link, for loot
---@field outcome Prorata.Outcome? an award's outcome: need, off-spec or greed (a GP entry), disenchant or bank (a loot entry)
---@field use Prorata.Use? how the winner uses the item, when it changes its price
---@field roll integer? the tie-break roll, 1 to 100, for loot
---@field target string? a revert: the ID of the entry it reverts
---@field change Prorata.RosterChange|Prorata.RulesetChange? a roster's or a ruleset's change: what changed
---@field ruleset string? a ruleset's change: the ruleset's ID
---@field key string? a setting changed, a permission
---@field old any? a renamed roster's or ruleset's name, a setting's or a permission's value before, for the record
---@field new any? its value after; nil for a price setting back to its default
---@field settings Prorata.RosterSettings? a roster's creation: its settings
---@field itemID number? a ruleset's item price: the item
---@field note string? the author's words
---@field unique string? what it gives once per player: "starting", "session:<session>", "bonus:<session>",
---"drop:<drop>". Another entry with the same key counts only for the players it hasn't counted for yet.

---@param value any
---@return boolean
local function isNumber(value)
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

---Writes an entry.
---@param guild Prorata.Guild
---@param entry table a Prorata.Entry without its time and author
---@param now number
---@param author string
---@return string id
local function add(guild, entry, now, author)
    entry.time = now
    entry.author = author
    local id = ns.Ids.New(author, now)
    guild.entries[id] = entry
    ns.State.Added(guild, id, entry)
    return id
end

---Writes a change to a ruleset or a permission (Rulesets, Permissions).
---@param guild Prorata.Guild
---@param entry table a Prorata.Entry without its time and author
---@param now number
---@param author string
---@return string id
function Ledger.Record(guild, entry, now, author)
    return add(guild, entry, now, author)
end

---@param fields table? more fields to copy into the entry (session, item, roll, note)
---@param entry table
local function copyFields(fields, entry)
    if not fields then return end
    for key, value in pairs(fields) do
        if entry[key] == nil then entry[key] = value end
    end
end

---Gives EP to players, or takes it away with a negative amount.
---@param guild Prorata.Guild
---@param roster string
---@param players string[]
---@param amount number
---@param reason Prorata.EntryReason
---@param now number
---@param author string
---@param fields table?
---@return string? id
---@return "roster"|"archived"|"players"|"amount"? error
function Ledger.AwardEP(guild, roster, players, amount, reason, now, author, fields)
    if not guild.rosters[roster] then return nil, "roster" end
    if guild.rosters[roster].archived then return nil, "archived" end
    if #players == 0 then return nil, "players" end
    if not isNumber(amount) or amount == 0 then return nil, "amount" end
    local entry = { roster = roster, kind = "ep", reason = reason, players = players, amount = amount }
    copyFields(fields, entry)
    return add(guild, entry, now, author)
end

---Charges GP to a player, or takes it away with a negative amount.
---@param guild Prorata.Guild
---@param roster string
---@param player string
---@param amount number
---@param reason Prorata.EntryReason
---@param now number
---@param author string
---@param fields table?
---@return string? id
---@return "roster"|"archived"|"amount"? error
function Ledger.ChargeGP(guild, roster, player, amount, reason, now, author, fields)
    if not guild.rosters[roster] then return nil, "roster" end
    if guild.rosters[roster].archived then return nil, "archived" end
    if not isNumber(amount) or amount == 0 then return nil, "amount" end
    local entry = { roster = roster, kind = "gp", reason = reason, players = { player }, amount = amount }
    copyFields(fields, entry)
    return add(guild, entry, now, author)
end

-- The outcomes of an award; disenchant and bank charge no GP.
local OUTCOMES = { need = true, offSpec = true, greed = true, disenchant = true, bank = true }
local NO_GP = { disenchant = true, bank = true }

---Awards an item. Need, off-spec or greed charges the player the GP given, 0 when free: a GP entry. Disenchant and
---bank charge nothing: a loot entry, for the record, which changes no standing.
---@param guild Prorata.Guild
---@param roster string
---@param player string who got the item
---@param item string the item link
---@param outcome Prorata.Outcome
---@param amount number? the GP charged; none for disenchant and bank
---@param now number
---@param author string
---@param fields table? use, session, roll
---@return string? id
---@return "roster"|"archived"|"item"|"outcome"|"amount"? error
function Ledger.Award(guild, roster, player, item, outcome, amount, now, author, fields)
    if not guild.rosters[roster] then return nil, "roster" end
    if guild.rosters[roster].archived then return nil, "archived" end
    if type(item) ~= "string" or item == "" then return nil, "item" end
    if not OUTCOMES[outcome] then return nil, "outcome" end
    local entry
    if NO_GP[outcome] then
        entry = { roster = roster, kind = "loot", reason = "loot", players = { player }, item = item, outcome = outcome }
    else
        if not isNumber(amount) or amount < 0 then return nil, "amount" end
        entry = { roster = roster, kind = "gp", reason = "loot", players = { player }, amount = amount, item = item,
            outcome = outcome }
    end
    copyFields(fields, entry)
    return add(guild, entry, now, author)
end

---A correction: EP or GP given to the players, or taken away with a negative amount, in one entry with the author's
---note.
---@param guild Prorata.Guild
---@param roster string
---@param players string[]
---@param kind "ep"|"gp"
---@param amount number
---@param now number
---@param author string
---@param note string?
---@return string? id
---@return "roster"|"archived"|"players"|"amount"|"kind"? error
function Ledger.Correct(guild, roster, players, kind, amount, now, author, note)
    if not guild.rosters[roster] then return nil, "roster" end
    if guild.rosters[roster].archived then return nil, "archived" end
    if kind ~= "ep" and kind ~= "gp" then return nil, "kind" end
    if #players == 0 then return nil, "players" end
    if not isNumber(amount) or amount == 0 then return nil, "amount" end
    local entry = { roster = roster, kind = kind, reason = "correction", players = players, amount = amount }
    if note and note ~= "" then entry.note = note end
    return add(guild, entry, now, author)
end

---Reduces EP and GP, or only one of them, by a percentage: everyone in the roster's ledger, or only the players given.
---@param guild Prorata.Guild
---@param roster string
---@param percent number
---@param now number
---@param author string
---@param players string[]?
---@param note string? the author's words, "Weekly decay"
---@param only "ep"|"gp"? EP only or GP only; both without it
---@return string? id
---@return "roster"|"archived"|"percent"|"players"|"only"? error
function Ledger.Decay(guild, roster, percent, now, author, players, note, only)
    if not guild.rosters[roster] then return nil, "roster" end
    if guild.rosters[roster].archived then return nil, "archived" end
    if not isNumber(percent) or percent <= 0 or percent > 100 then return nil, "percent" end
    if players and #players == 0 then return nil, "players" end
    if only ~= nil and only ~= "ep" and only ~= "gp" then return nil, "only" end
    local entry = { roster = roster, kind = "decay", reason = "decay", percent = percent, players = players, only = only }
    if note and note ~= "" then entry.note = note end
    return add(guild, entry, now, author)
end

---Writes a change to the roster: who, when, what (Rosters). Written for an archived roster too, when it is archived,
---brought back or deleted.
---@param guild Prorata.Guild
---@param roster string
---@param change Prorata.RosterChange
---@param now number
---@param author string
---@param fields table? key, old, new, players, settings
---@return string id
function Ledger.RecordChange(guild, roster, change, now, author, fields)
    local entry = { roster = roster, kind = "roster", change = change }
    copyFields(fields, entry)
    return add(guild, entry, now, author)
end

---The IDs of the roster's reverted entries.
---@param guild Prorata.Guild
---@param roster string
---@return table<string, true>
function Ledger.RevertedSet(guild, roster)
    local reverted = {}
    for _, entry in pairs(guild.entries) do
        if entry.kind == "revert" and entry.roster == roster then reverted[entry.target] = true end
    end
    return reverted
end

---What doesn't count in the roster's replay, by entry ID: true for a reverted entry; for an entry with a uniqueness
---key, the set of its players an earlier entry with that key, not reverted, already counted for.
---@param guild Prorata.Guild
---@param roster string
---@param ids string[]? the roster's entries in replay order, when already sorted
---@return table<string, true|table<string, true>>
function Ledger.Skipped(guild, roster, ids)
    local skipped, seen = Ledger.RevertedSet(guild, roster), {}
    for _, id in ipairs(ids or Ledger.Entries(guild, roster)) do
        local entry = guild.entries[id]
        if entry.unique and entry.players and not skipped[id] then
            for _, guid in ipairs(entry.players) do
                local key = entry.unique .. " " .. guid
                if seen[key] then
                    local players = skipped[id] or {}
                    players[guid] = true
                    skipped[id] = players
                else
                    seen[key] = true
                end
            end
        end
    end
    return skipped
end

---Whether the entry counts for the player, given Ledger.Skipped.
---@param skipped table<string, true|table<string, true>>
---@param id string
---@param guid string
---@return boolean
function Ledger.Counts(skipped, id, guid)
    local s = skipped[id]
    return s == nil or (s ~= true and not s[guid])
end

---Reverts an entry: the standings are replayed without it. A revert can't be reverted.
---@param guild Prorata.Guild
---@param id string
---@param now number
---@param author string
---@return string? id the revert's ID
---@return "missing"|"revert"|"change"|"archived"|"reverted"? error
function Ledger.Revert(guild, id, now, author)
    local target = guild.entries[id]
    if not target then return nil, "missing" end
    if target.kind == "revert" then return nil, "revert" end
    if ns.State.IsChange(target) then return nil, "change" end
    if guild.rosters[target.roster] and guild.rosters[target.roster].archived then return nil, "archived" end
    if Ledger.RevertedSet(guild, target.roster)[id] then return nil, "reverted" end
    return add(guild, { roster = target.roster, kind = "revert", target = id }, now, author)
end

---The roster's entry IDs in the order they are replayed: by time, then by ID. An entry written offline and received
---later still takes its place by time.
---@param guild Prorata.Guild
---@param roster string
---@return string[]
function Ledger.Entries(guild, roster)
    local ids = {}
    for id, entry in pairs(guild.entries) do
        if entry.roster == roster then ids[#ids + 1] = id end
    end
    local entries = guild.entries
    table.sort(ids, function(a, b)
        local ta, tb = entries[a].time, entries[b].time
        if ta ~= tb then return ta < tb end
        return a < b
    end)
    return ids
end

---The last entry the author wrote in the roster that can be undone: not reverted, not a revert, not a roster change.
---@param guild Prorata.Guild
---@param roster string
---@param author string
---@return string? id
function Ledger.LastByAuthor(guild, roster, author)
    local reverted = Ledger.RevertedSet(guild, roster)
    local ids = Ledger.Entries(guild, roster)
    for i = #ids, 1, -1 do
        local entry = guild.entries[ids[i]]
        if entry.author == author and entry.kind ~= "revert" and entry.kind ~= "roster" and not reverted[ids[i]] then
            return ids[i]
        end
    end
end

---The roster's last award, not reverted: by the author given, or by anyone.
---@param guild Prorata.Guild
---@param roster string
---@param author string?
---@return string? id
function Ledger.LastAward(guild, roster, author)
    local reverted = Ledger.RevertedSet(guild, roster)
    local ids = Ledger.Entries(guild, roster)
    for i = #ids, 1, -1 do
        local entry = guild.entries[ids[i]]
        if entry.outcome and not reverted[ids[i]] and (not author or entry.author == author) then return ids[i] end
    end
end

---Whether the player got the roster's starting EP, not reverted.
---@param guild Prorata.Guild
---@param roster string
---@param player string
---@return boolean
function Ledger.HasStartingEP(guild, roster, player)
    local reverted = Ledger.RevertedSet(guild, roster)
    for id, entry in pairs(guild.entries) do
        if entry.roster == roster and entry.reason == "starting" and not reverted[id] then
            for _, guid in ipairs(entry.players) do
                if guid == player then return true end
            end
        end
    end
    return false
end

---When the roster's whole decay last ran, not reverted, and who ran it; a decay of chosen players doesn't count.
---@param guild Prorata.Guild
---@param roster string
---@return number? time
---@return string? author GUID
function Ledger.LastDecay(guild, roster)
    local reverted, last = Ledger.RevertedSet(guild, roster), nil
    for id, entry in pairs(guild.entries) do
        if entry.roster == roster and entry.kind == "decay" and not entry.players and not reverted[id]
            and (not last or entry.time > last.time) then
            last = entry
        end
    end
    if last then return last.time, last.author end
end
