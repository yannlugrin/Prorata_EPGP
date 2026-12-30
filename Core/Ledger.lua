local _, ns = ...
---@cast ns Prorata.Namespace

---The ledger: every EP award, GP charge, decay, revert and amend, every change to the rosters, the rulesets and the
---permissions, and every session's start, lead and end, as entries that are never changed once written. A mistake is
---fixed by reverting its entry, or by amending a one-player entry; the standings are replayed from the entries
---(Standings), and the rosters, rulesets, permissions and sessions too (State). A change to those changes no standing,
---and can't be reverted: another change undoes it.
---
---The entries make one chain per roster, and one for the guild (Ledger.Scope): the rulesets, the permissions, the keys
---and the rosters' deletions. Each entry names its parents, the newest entries of its chain its author held when
---writing it, and its ID is the hash of its content, parents included (Canonical.Id). Two authors writing apart make a
---branch; the next entry naming both joins them. The replay takes the guild's chain, then each roster's: in a chain,
---an entry after its parents, and entries that don't descend from each other by time, then ID (Ledger.Order). A
---roster's deletion removes its whole chain, on every client (Ledger.Prune).
---@class Prorata.Ledger
local Ledger = {}
ns.Ledger = Ledger

---@alias Prorata.EntryKind "ep"|"gp"|"decay"|"revert"|"amend"|"roster"|"loot"|"ruleset"|"permission"|"session"|"key"|"sandbox"
---@alias Prorata.Outcome "need"|"offSpec"|"greed"|"disenchant"|"bank"|"given"|"random"
---@alias Prorata.Use "hunter"|"tank"|"offHand"
---@alias Prorata.RosterChange "create"|"rename"|"setting"|"ruleset"|"add"|"remove"|"archive"|"unarchive"|"delete"|"standby"|"unstandby"
---@alias Prorata.RulesetChange "create"|"rename"|"delete"|"setting"|"reset"|"price"|"mark"
---@alias Prorata.SessionChange "start"|"lead"|"looter"|"recipient"|"mark"|"end"
---@alias Prorata.EntryReason "session"|"bonus"|"starting"|"loot"|"correction"|"decay"

---@class Prorata.Entry
---@field roster string? the roster's ID: every entry belongs to one roster, but a ruleset's or a permission's change
---@field kind Prorata.EntryKind
---@field time number seconds, from time(): when it was written
---@field author string the GUID of the character that wrote it
---@field parents string[]? the IDs of the newest entries its author held when writing it, sorted; none for the first
---@field pubkey string? the public key of the account that wrote it, in hexadecimal (Keys)
---@field sig string? its signature with that key, in hexadecimal, once signed (Signing); not part of its bytes
---@field reason Prorata.EntryReason? why: "session" (a player's part in a session), "bonus" (present at a session's start, in a separate entry of earlier test builds), "starting" (the roster's starting EP), "loot", "correction", "decay"
---@field players string[]? the GUIDs it applies to; a decay without players applies to everyone in the roster's ledger;
---an award's amend: its winner
---@field amount number? EP or GP; negative to take some away. A player's session entry: the session EP, 0 when skipped
---@field bonus number? a player's session entry: the start bonus, EP too, besides the amount
---@field skip Prorata.SkipReason? a player's session entry of 0: why they got nothing
---@field standby boolean? a player's session entry, or its amend: their part as a standby player, outside the group
---@field temporary boolean? an award at a temporary price, or a ruleset's item price set as temporary
---@field confirmed boolean? an amend of an award at a temporary price: its price confirmed
---@field standbyEP number? a session's start: the EP a standby player gets, the roster's share of the session EP
---@field standbyConfirm boolean? a session's start: a standby player gets 0 until they confirm they are there
---@field percent number? a decay's percentage
---@field only "ep"|"gp"? a decay of EP only or GP only; of both without it
---@field session string? the session it was written in; a session's start, lead, looter or end: the session's ID, chosen
---at its start; an amend or a revert: its target's, so that a session's entries are found without following targets
---@field looter string? a session's start: the GUID of its master looter, none outside master loot
---@field began number? a session's start written after the raid: when it began, earlier than its own time, which its
---witnesses sign; the session shows and sorts by it (Sessions.Began)
---@field witnesses Prorata.SessionWitness[]? a session's start, lead or looter: two other players' signatures on what
---it claims (Sessions)
---@field sessionEP number? a session's start: the session EP it gives
---@field startBonusEP number? a session's start: the start bonus it gives
---@field onceADay boolean? a session's start: whether its EP goes to a player only once a day in the roster
---@field item string? the item link, for loot
---@field outcome Prorata.Outcome? an award's outcome: need, off-spec or greed (a GP entry), disenchant, bank, given or random (a loot entry); an award's amend: its outcome
---@field use Prorata.Use? how the winner uses the item, when it changes its price; an award's amend too
---@field roll integer? the tie-break roll, 1 to 100, for loot
---@field target string? a revert or an amend: the ID of the entry it reverts or amends
---@field change Prorata.RosterChange|Prorata.RulesetChange|Prorata.SessionChange? a roster's, a ruleset's or a session's change: what changed
---@field ruleset string? a ruleset's change: the ruleset's ID
---@field key string? a setting changed, a permission
---@field old any? a renamed roster's or ruleset's name, a setting's or a permission's value before, for the record
---@field new any? its value after; nil for a price setting back to its default
---@field settings Prorata.RosterSettings? a roster's creation: its settings
---@field itemID number? a ruleset's item price or mark, a session's item mark: the item
---@field role Prorata.RecipientRole? a session's bank or disenchanter set: which
---@field player string? a session's bank or disenchanter set: who, by GUID; none for nobody
---@field mark Prorata.RaidMark? a session's item mark: what happens to the item when it drops; none for its ruleset's
---@field link string? a session's item mark: the item's link, for History
---@field note string? the author's words
---@field guild string? a key entry: the guild's key, "club:<ID>", which its endorsements sign
---@field rank integer? a key entry: its author's guild rank index when writing it
---@field endorsements Prorata.Endorsement[]? a key entry: other players' endorsements of its key (Registry)
---@field sandbox string? a sandbox entry: its sandbox's ID; kept apart from the ledger (Sandbox)
---@field unique string? what it gives once per player: "starting", "session:<session>", "bonus:<session>" (earlier
---test builds), "drop:<drop>". Another entry with the same key counts only for the players it hasn't counted for yet.

---The server time, for a sandbox's lifetime; time() outside the game.
---@return number
local function clock()
    return ns.Current and ns.Current.Now and ns.Current.Now() or time()
end

---@param value any
---@return boolean
local function isNumber(value)
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Order ------------------------------------------------------------------------------------------

-- Each guild's replay order and heads, made when first needed and kept up to date by what this client writes; not
-- saved.
---@type table<Prorata.Guild, { entries: table, order: string[], heads: table<string, table<string, true>> }>
local orders = setmetatable({}, { __mode = "k" })

---Whether entry a, with ID a, is replayed before entry b among entries that don't descend from each other: by time,
---then ID.
---@return boolean
local function earlier(entries, a, b)
    local ta, tb = tonumber(entries[a].time) or 0, tonumber(entries[b].time) or 0
    if ta ~= tb then return ta < tb end
    return a < b
end

-- The guild's own chain, beside one per roster (Ledger.Scope).
Ledger.GUILD = ""

---Which chain an entry belongs to: its roster's, by the roster's ID; the guild's ("", Ledger.GUILD) for an entry of no
---roster (a ruleset, a permission, a key) and for a roster's deletion, which outlives the roster's chain.
---@param entry Prorata.Entry
---@return string
function Ledger.Scope(entry)
    if entry.kind == "roster" and entry.change == "delete" then return Ledger.GUILD end
    if type(entry.roster) == "string" and entry.roster ~= Ledger.GUILD then return entry.roster end
    return Ledger.GUILD
end

---One chain's replay order, appended to order, and its heads: Kahn's topological sort, the earliest ready entry first
---(a binary heap). Only parents in the same chain count.
---@param entries table<string, Prorata.Entry> the guild's
---@param ids string[] the chain's
---@param order string[]
---@return table<string, true> heads
local function sortChain(entries, ids, order)
    local member, waiting, children, heads = {}, {}, {}, {}
    for _, id in ipairs(ids) do
        member[id] = true
        heads[id] = true
    end
    for _, id in ipairs(ids) do
        local entry, n = entries[id], 0
        if type(entry.parents) == "table" then
            for _, parent in ipairs(entry.parents) do
                if member[parent] and parent ~= id then
                    n = n + 1
                    local list = children[parent] or {}
                    list[#list + 1] = id
                    children[parent] = list
                    heads[parent] = nil
                end
            end
        end
        waiting[id] = n
    end

    local heap = {}
    local function push(id)
        heap[#heap + 1] = id
        local i = #heap
        while i > 1 do
            local up = math.floor(i / 2)
            if not earlier(entries, heap[i], heap[up]) then break end
            heap[i], heap[up] = heap[up], heap[i]
            i = up
        end
    end
    local function pop()
        local top, n = heap[1], #heap
        heap[1] = heap[n]
        heap[n] = nil
        n = n - 1
        local i = 1
        while true do
            local left, right, least = 2 * i, 2 * i + 1, i
            if left <= n and earlier(entries, heap[left], heap[least]) then least = left end
            if right <= n and earlier(entries, heap[right], heap[least]) then least = right end
            if least == i then break end
            heap[i], heap[least] = heap[least], heap[i]
            i = least
        end
        return top
    end

    for _, id in ipairs(ids) do
        if waiting[id] == 0 then push(id) end
    end
    local placed = {}
    while heap[1] do
        local id = pop()
        order[#order + 1] = id
        placed[id] = true
        for _, child in ipairs(children[id] or {}) do
            waiting[child] = waiting[child] - 1
            if waiting[child] == 0 then push(child) end
        end
    end
    -- A loop can't come from hashes: only from forged IDs. What it holds goes last, by time.
    local rest = {}
    for _, id in ipairs(ids) do
        if not placed[id] then rest[#rest + 1] = id end
    end
    table.sort(rest, function(a, b) return earlier(entries, a, b) end)
    for _, id in ipairs(rest) do order[#order + 1] = id end
    return heads
end

---The guild's replay order and heads: the guild's chain first, then each roster's, by roster ID.
---@param guild Prorata.Guild
---@return { entries: table, order: string[], heads: table<string, table<string, true>> }
local function build(guild)
    local entries = guild.entries
    local chains, scopes = {}, {}
    for id, entry in pairs(entries) do
        local scope = Ledger.Scope(entry)
        if not chains[scope] then
            chains[scope] = {}
            if scope ~= Ledger.GUILD then scopes[#scopes + 1] = scope end
        end
        local ids = chains[scope]
        ids[#ids + 1] = id
    end
    table.sort(scopes)
    table.insert(scopes, 1, Ledger.GUILD)
    local order, heads = {}, {}
    for _, scope in ipairs(scopes) do
        heads[scope] = sortChain(entries, chains[scope] or {}, order)
    end
    local made = { entries = entries, order = order, heads = heads }
    orders[guild] = made
    return made
end

---@param guild Prorata.Guild
---@return { entries: table, order: string[], heads: table<string, table<string, true>> }
local function current(guild)
    local made = orders[guild]
    if made and made.entries == guild.entries then return made end
    return build(guild)
end

---The guild's entry IDs in the order they are replayed: the guild's chain, then each roster's, by roster ID; in a
---chain, an entry after its parents, and entries that don't descend from each other, written apart, by time, then ID.
---Every client holding the same entries gets the same order. Don't change the list.
---@param guild Prorata.Guild
---@return string[]
function Ledger.Order(guild)
    return current(guild).order
end

---A chain's heads, sorted: its entries no other of the chain names as a parent; every chain's without a scope (what
---sync sends). A new entry names its chain's as its parents.
---@param guild Prorata.Guild
---@param scope string? a chain (Ledger.Scope)
---@return string[]
function Ledger.Heads(guild, scope)
    local heads, made = {}, current(guild)
    for chain, set in pairs(made.heads) do
        if scope == nil or chain == scope then
            for id in pairs(set) do heads[#heads + 1] = id end
        end
    end
    table.sort(heads)
    return heads
end

---The rosters deleted, from the guild's chain alone: a deletion is final, so the set doesn't depend on the order.
---@param guild Prorata.Guild
---@return table<string, true>
local function deletedRosters(guild)
    local deleted = {}
    for _, entry in pairs(guild.entries) do
        if entry.kind == "roster" and entry.change == "delete" and type(entry.roster) == "string" then
            deleted[entry.roster] = true
        end
    end
    return deleted
end

---Removes the chains of the rosters deleted: their entries go from the guild's, every client alike, and so do the
---records of their entries rejected for a bad signature; only the deletion stays, in the guild's chain. Called before
---each replay (State.Rebuild).
---@param guild Prorata.Guild
function Ledger.Prune(guild)
    local deleted, removed = deletedRosters(guild), false
    if not next(deleted) then return end
    for id, entry in pairs(guild.entries) do
        if deleted[Ledger.Scope(entry)] then
            guild.entries[id] = nil
            -- A view's checks are the real guild's: kept.
            if guild.checked and not guild.sandbox then guild.checked[id] = nil end
            removed = true
        end
    end
    -- A view's rejected entries are the real guild's: kept.
    for id, record in pairs(not guild.sandbox and guild.rejected or {}) do
        if type(record) == "table" and deleted[record.roster] then guild.rejected[id] = nil end
    end
    if removed then Ledger.Forget(guild) end
end

---Forgets the guild's replay order: call after changing its entries other than through the Ledger.
---@param guild Prorata.Guild
function Ledger.Forget(guild)
    orders[guild] = nil
    -- The real data changed: the sandboxes' views are made again.
    if not guild.sandbox and ns.Sandbox then ns.Sandbox.Changed(guild) end
end

---Writes an entry: its parents are its chain's heads, its ID the hash of its content. It descends from every entry of
---its chain held, so it comes last in its chain's replay: a roster's is applied at once; one of the guild's chain,
---replayed before the rosters', rebuilds the state.
---@param guild Prorata.Guild
---@param entry table a Prorata.Entry without its time, author, parents and public key
---@param now number
---@param author string
---@return string id
local function add(guild, entry, now, author)
    local scope = Ledger.Scope(entry)
    local parents = Ledger.Heads(guild, scope)
    -- In a sandbox's view: a sandbox entry, after the real entries and the sandbox's of its chain.
    if guild.sandbox then entry.sandbox = guild.sandbox end
    entry.time = now
    entry.author = author
    if parents[1] then entry.parents = parents end
    entry.pubkey = ns.Keys and ns.Keys.Public()
    local id = ns.Canonical.Id(entry)
    -- The same content with the same parents is the same entry: already written.
    if guild.entries[id] then return id end
    if guild.sandbox then
        local real = guild.real
        if not ns.Sandbox.Insert(real, id, entry, now, guild) then return id end
        -- The view takes it at once (a start or an end isn't replayed).
        if entry.kind ~= "sandbox" then
            guild.entries[id] = entry
            Ledger.Forget(guild)
            ns.State.Added(guild, id, entry, scope ~= Ledger.GUILD)
        end
        if ns.Signing then ns.Signing.Add(real, id, entry) end
        return id
    end
    guild.entries[id] = entry
    -- The order is made again when next needed: the entry goes at the end of its chain, not of the whole.
    Ledger.Forget(guild)
    ns.State.Added(guild, id, entry, scope ~= Ledger.GUILD)
    -- Signed in the background, outside combat, then sent.
    if ns.Signing then ns.Signing.Add(guild, id, entry) end
    return id
end

-- The guilds whose state waits for Ledger.Settle: an entry was inserted out of the replay's end.
---@type table<Prorata.Guild, true>
local unsettled = setmetatable({}, { __mode = "k" })

---An entry another client wrote, checked: its ID, the hash of its content. Nil for what isn't an entry, or for one whose
---content hashes to another ID than the one it came with. About 1 to 2 ms in game, spread over frames inside a coroutine
---(Crypto.Slice).
---@param entry any
---@param expected string? the ID it came with
---@return string? id
function Ledger.Check(entry, expected)
    if type(entry) ~= "table" or not isNumber(entry.time) or type(entry.author) ~= "string" then return nil end
    local ok, id = ns.Crypto.Protected(ns.Canonical.Id, entry)
    if not ok or (expected ~= nil and id ~= expected) then return nil end
    return id
end

---Inserts a checked entry (Ledger.Check). One of a roster's chain written on top of every entry of that chain held, as
---an entry sent live usually is, goes last and is applied at once; another waits for Ledger.Settle, which replays the
---state once for a whole batch. An entry of a deleted roster's chain isn't taken.
---@param guild Prorata.Guild
---@param id string
---@param entry Prorata.Entry
---@return boolean new false when it was held already, rejected (Ledger.Reject), or of a deleted roster
function Ledger.Insert(guild, id, entry)
    if guild.entries[id] or (guild.rejected and guild.rejected[id]) then return false end
    -- A sandbox's: kept apart, never in the ledger.
    if entry.sandbox ~= nil then return ns.Sandbox.Insert(guild, id, entry, clock()) end
    local scope = Ledger.Scope(entry)
    if guild.deletedRosters and guild.deletedRosters[scope] then return false end
    if not unsettled[guild] and scope ~= Ledger.GUILD then
        local made = current(guild)
        local heads = made.heads[scope] or {}
        local parents = type(entry.parents) == "table" and entry.parents or {}
        local last, count = true, 0
        for _ in pairs(heads) do count = count + 1 end
        if #parents ~= count then last = false end
        for _, parent in ipairs(parents) do
            if not heads[parent] then last = false end
        end
        if last then
            guild.entries[id] = entry
            Ledger.Forget(guild)
            ns.State.Added(guild, id, entry, true)
            return true
        end
    end
    guild.entries[id] = entry
    Ledger.Forget(guild)
    unsettled[guild] = true
    return true
end

---Replays the guild's state when an entry was inserted out of the replay's end since the last time.
---@param guild Prorata.Guild
function Ledger.Settle(guild)
    if not unsettled[guild] then return end
    unsettled[guild] = nil
    ns.State.Rebuild(guild)
end

---Adds an entry another client wrote, as sync brings it: Ledger.Check, Ledger.Insert, Ledger.Settle.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@param expected string? the ID it came with: refused when its content hashes to another
---@return string? id nil for an entry that isn't one, or not the one expected
---@return boolean? new false when it was held already
function Ledger.Receive(guild, entry, expected)
    local id = Ledger.Check(entry, expected)
    if not id then return nil end
    local new = Ledger.Insert(guild, id, entry)
    Ledger.Settle(guild)
    return id, new
end

---Whether an entry can be shared: signed. One not signed yet waits in its author's queue (Signing) and goes out live
---once it is; sync never sends it, and a receiver doesn't take it.
---@param entry Prorata.Entry
---@return boolean
function Ledger.Shareable(entry)
    return type(entry.sig) == "string"
end

---What is kept of an entry removed for a bad signature.
---@class Prorata.Removed
---@field author string
---@field time number
---@field kind Prorata.EntryKind
---@field roster string?

---Removes an entry whose signature doesn't check: a forged or altered entry. Its ID is refused from then on (never
---inserted, never asked for), the same on every client, and the entries naming it stay. Like Ledger.Insert, it leaves
---the state for Ledger.Settle.
---@param guild Prorata.Guild
---@param id string
function Ledger.Reject(guild, id)
    local entry = guild.entries[id]
    guild.entries[id] = nil
    if guild.checked then guild.checked[id] = nil end
    guild.rejected = guild.rejected or {}
    -- What the Audit tab says of it.
    guild.rejected[id] = entry and { author = entry.author, time = entry.time, kind = entry.kind, roster = entry.roster }
        or true
    Ledger.Forget(guild)
    unsettled[guild] = true
end

---Marks an entry's signature as checked: this account's own once signed, another's once Ledger.Confirm checked it.
---@param guild Prorata.Guild
---@param id string
function Ledger.MarkChecked(guild, id)
    guild.checked = guild.checked or {}
    guild.checked[id] = true
end

---Whether the entry is held and signed, its signature not checked yet: what Ledger.Confirm checks. A sandbox's entry
---isn't checked: nothing real depends on it.
---@param guild Prorata.Guild
---@param id string
---@return boolean
function Ledger.ToCheck(guild, id)
    local entry = guild.entries[id]
    return entry ~= nil and entry.sandbox == nil and Ledger.Shareable(entry) and not (guild.checked and guild.checked[id])
end

---Whether an entry's signature checks with its key, and, for a key entry, the endorsements it carries (Registry); for a
---session's start or change, its witnesses' (Sessions).
---@param entry Prorata.Entry
---@param guildKey string?
---@return boolean
local function signedWell(entry, guildKey)
    return ns.Canonical.Verify(entry) and ns.Registry.Verify(entry, guildKey) and ns.Sessions.Verify(entry, guildKey)
end

---Checks the signature of an entry held, after the fact: every entry counts the moment it is received, and is checked
---in the background (Checking). A good signature marks it checked; a bad one rejects it (Ledger.Reject), and so does a
---key entry's endorsement or a session witness's signature that doesn't check. About 250 ms a signature in game, spread over frames inside a coroutine
---(Crypto.Slice).
---@param guild Prorata.Guild
---@param id string
---@return boolean? good true when checked, false when rejected, nil when there is nothing to check
function Ledger.Confirm(guild, id)
    if not Ledger.ToCheck(guild, id) then return nil end
    local entry = guild.entries[id]
    local ok, good = ns.Crypto.Protected(signedWell, entry, ns.Store.KeyOf(guild))
    -- Rejected or removed meanwhile.
    if guild.entries[id] ~= entry then return nil end
    if ok and good then
        Ledger.MarkChecked(guild, id)
        return true
    end
    Ledger.Reject(guild, id)
    return false
end

---The parents the guild's entries name and it doesn't hold, sorted: what sync asks for. A rejected entry isn't missing.
---A sandbox entry's parents count only for the sandbox played: an ended sandbox's last entry may name one nobody holds.
---@param guild Prorata.Guild
---@param sandbox string? the sandbox played (Sandbox.Mode)
---@return string[]
function Ledger.Missing(guild, sandbox)
    local entries, rejected, missing, list = guild.entries, guild.rejected or {}, {}, {}
    local sandboxed = guild.sandboxEntries or {}
    local function check(entry)
        if type(entry.parents) ~= "table" then return end
        for _, parent in ipairs(entry.parents) do
            if type(parent) == "string" and not entries[parent] and not sandboxed[parent] and not rejected[parent]
                and not missing[parent] then
                missing[parent] = true
                list[#list + 1] = parent
            end
        end
    end
    for _, entry in pairs(entries) do check(entry) end
    -- A sandbox entry's parents, real ones and its sandbox's, for the sandbox played only.
    if sandbox then
        for _, entry in pairs(sandboxed) do
            if entry.sandbox == sandbox then check(entry) end
        end
    end
    table.sort(list)
    return list
end

---Writes a change to a ruleset, a permission or a session (Rulesets, Permissions, Sessions).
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

-- The outcomes of an award; disenchant, bank, given (to a player chosen, for no reason) and random (won on a random
-- roll, by the roll alone) charge no GP.
local OUTCOMES = { need = true, offSpec = true, greed = true, disenchant = true, bank = true, given = true,
    random = true }
local NO_GP = { disenchant = true, bank = true, given = true, random = true }

---Awards an item. Need, off-spec or greed charges the player the GP given, 0 when free: a GP entry. Disenchant and
---bank charge nothing: a loot entry, for the record, which changes no standing.
---@param guild Prorata.Guild
---@param roster string
---@param player string who got the item
---@param item string the item link
---@param outcome Prorata.Outcome
---@param amount number? the GP charged; none for disenchant, bank, given and random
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

---A player's part in a session: the session EP and the start bonus they get, or 0 and why they get nothing. One entry
---per player, counted once per player and session even if written twice; it can be amended.
---@param guild Prorata.Guild
---@param roster string
---@param session string
---@param player string
---@param amount number the session EP, 0 when skipped
---@param bonus number? the start bonus, at the start only
---@param skip Prorata.SkipReason? why they get nothing
---@param now number
---@param author string
---@param standby boolean? a standby player's part: they weren't in the group
---@return string? id
---@return "roster"|"archived"|"amount"? error
function Ledger.SessionEP(guild, roster, session, player, amount, bonus, skip, now, author, standby)
    if not guild.rosters[roster] then return nil, "roster" end
    if guild.rosters[roster].archived then return nil, "archived" end
    if bonus == 0 then bonus = nil end
    if not isNumber(amount) or amount < 0 or (bonus ~= nil and (not isNumber(bonus) or bonus < 0)) then
        return nil, "amount"
    end
    return add(guild, { roster = roster, kind = "ep", reason = "session", session = session, players = { player },
        amount = amount, bonus = bonus, skip = skip, standby = standby or nil, unique = "session:" .. session }, now, author)
end

---Whether an entry is a player's part in a session: their session EP and start bonus, or 0 and why.
---@param entry Prorata.Entry
---@return boolean
function Ledger.IsSessionPart(entry)
    return entry.kind == "ep" and entry.reason == "session" and type(entry.players) == "table" and #entry.players == 1
end

---Whether an entry is an item's award to one player: a GP entry (need, off-spec, greed) or a loot entry (disenchant,
---bank, given, random).
---@param entry Prorata.Entry
---@return boolean
function Ledger.IsAward(entry)
    return (entry.kind == "gp" or entry.kind == "loot") and OUTCOMES[entry.outcome] == true
        and type(entry.item) == "string" and type(entry.players) == "table" and #entry.players == 1
        and type(entry.players[1]) == "string"
end

---Whether an entry can be amended: a player's part in a session, or an award (its winner, outcome, GP and use; an
---award at a temporary price, its GP following the item's price until it is confirmed).
---@param entry Prorata.Entry
---@return boolean
function Ledger.CanAmend(entry)
    return Ledger.IsSessionPart(entry) or Ledger.IsAward(entry)
end

---An entry's EP (or an award's GP), start bonus, reason for nothing and standby, as its last amend sets them.
---@param entry Prorata.Entry
---@param amend Prorata.Entry? its last amend, from Ledger.Amends
---@return number? amount
---@return number? bonus
---@return Prorata.SkipReason? skip
---@return boolean? standby the player's part as a standby player
---@return boolean? confirmed an award at a temporary price, its price confirmed
function Ledger.Values(entry, amend)
    local from = amend or entry
    return from.amount, from.bonus, from.skip, from.standby == true or nil, from.confirmed == true or nil
end

---An award as its last amend makes it.
---@class Prorata.AwardValues
---@field player string the winner, by GUID
---@field outcome Prorata.Outcome
---@field amount number? the GP charged; none for disenchant, bank, given and random
---@field use Prorata.Use?
---@field temporary boolean? at a temporary price, not confirmed yet: its GP follows the item's price

---An award's winner, outcome, GP and use, as its last amend sets them (Ledger.IsAward). An amend that only brought
---the GP to the item's price (0.6 and earlier) keeps the award's winner, outcome and use.
---@param entry Prorata.Entry the award
---@param amend Prorata.Entry? its last amend, from Ledger.Amends
---@return Prorata.AwardValues
function Ledger.AwardValues(entry, amend)
    local player, outcome, use, amount = entry.players[1], entry.outcome, entry.use, entry.amount
    if amend then
        if type(amend.players) == "table" and type(amend.players[1]) == "string" and OUTCOMES[amend.outcome] then
            player, outcome, use = amend.players[1], amend.outcome, amend.use
        end
        amount = amend.amount
    end
    if NO_GP[outcome] or not isNumber(amount) then amount = nil end
    local temporary = entry.temporary == true and not (amend and amend.confirmed == true) and amount ~= nil or nil
    return { player = player, outcome = outcome, amount = amount, use = use, temporary = temporary }
end

---An entry as its last amend makes it, to read, never to write: the entry itself without an amend, else a copy with
---the amend's values in place: an award's winner, outcome, GP and use (a GP or a loot entry, as its outcome is), a
---session part's EP, start bonus, reason for nothing and standby.
---@param entry Prorata.Entry
---@param amend Prorata.Entry? its last amend, from Ledger.Amends
---@return Prorata.Entry
function Ledger.Amended(entry, amend)
    if not amend then return entry end
    local copy = {}
    for key, value in pairs(entry) do copy[key] = value end
    if Ledger.IsAward(entry) then
        local award = Ledger.AwardValues(entry, amend)
        copy.players, copy.outcome, copy.use, copy.amount = { award.player }, award.outcome, award.use, award.amount
        copy.temporary = award.temporary
        copy.kind = award.amount and "gp" or "loot"
    else
        copy.amount, copy.bonus, copy.skip, copy.standby = amend.amount, amend.bonus, amend.skip, amend.standby
    end
    return copy
end

---An award as it stands, to read (Ledger.Amended): as its last amend not undone makes it; the step an undo takes
---back, that amend or the award itself; and the award as it was before that amend. Nil once the award is undone.
---@param guild Prorata.Guild
---@param id string the award
---@return Prorata.Entry? now
---@return string? step
---@return Prorata.Entry? before nil when the award has no amend
function Ledger.AwardNow(guild, id)
    local entry = guild.entries[id]
    if not entry then return nil end
    local reverted = Ledger.RevertedSet(guild, entry.roster)
    if reverted[id] then return nil end
    local last, previous
    for _, other in ipairs(Ledger.Entries(guild, entry.roster)) do
        local amend = guild.entries[other]
        if amend.kind == "amend" and amend.target == id and not reverted[other] then previous, last = last, other end
    end
    if not last then return entry, id end
    return Ledger.Amended(entry, guild.entries[last]), last, Ledger.Amended(entry, previous and guild.entries[previous])
end

---The last amend of each of the roster's entries, not reverted, by the amended entry's ID.
---@param guild Prorata.Guild
---@param roster string
---@param reverted table<string, true>? Ledger.RevertedSet, when already made
---@return table<string, Prorata.Entry> amends
---@return table<string, string> ids the amends' IDs, by the amended entry's ID
function Ledger.Amends(guild, roster, reverted)
    reverted = reverted or Ledger.RevertedSet(guild, roster)
    local amends, ids = {}, {}
    -- In replay order: the last one written over the others.
    for _, id in ipairs(Ledger.Entries(guild, roster)) do
        local entry = guild.entries[id]
        if entry.kind == "amend" and not reverted[id] then
            ids[entry.target] = id
            amends[entry.target] = entry
        end
    end
    return amends, ids
end

---The values of an award's amend (Ledger.Amend): the whole award as it is to be, its winner and outcome kept when not
---given; the GP for need, off-spec and greed only.
---@class Prorata.AwardAmend
---@field player string? the winner, by GUID; the award's now when not given
---@field outcome Prorata.Outcome? the award's now when not given, with its use
---@field amount number? the GP: needed for need, off-spec and greed
---@field use Prorata.Use?
---@field confirmed boolean? an award at a temporary price: its price confirmed

---Amends an award: its winner, outcome, GP and use, whether its price is confirmed. Each amend holds the whole award
---(only the last one counts): what isn't given stays as it is now. The amend keeps the award's session, so the raid
---still lists it. An outcome without GP is written with 0 GP: 0.6 and earlier read the GP alone.
---@param guild Prorata.Guild
---@param id string
---@param target Prorata.Entry
---@param values Prorata.AwardAmend
---@param reverted table<string, true>
---@param now number
---@param author string
---@return string? id
---@return "outcome"|"player"|"amount"|"unchanged"? error
local function amendAward(guild, id, target, values, reverted, now, author)
    local was = Ledger.AwardValues(target, Ledger.Amends(guild, target.roster, reverted)[id])
    local outcome, use = values.outcome, values.use
    if outcome == nil then outcome, use = was.outcome, was.use end
    if not OUTCOMES[outcome] then return nil, "outcome" end
    local player = values.player or was.player
    if type(player) ~= "string" or player == "" then return nil, "player" end
    local amount = values.amount
    if NO_GP[outcome] then
        amount, use = nil, nil
    elseif not isNumber(amount) or amount < 0 then
        return nil, "amount"
    end
    -- Not given: confirmed as it is now.
    local confirm = values.confirmed
    if confirm == nil then confirm = was.amount ~= nil and not was.temporary end
    local confirmed = target.temporary == true and amount ~= nil and confirm == true or nil
    local temporary = target.temporary == true and amount ~= nil and not confirmed
    if player == was.player and outcome == was.outcome and amount == was.amount and use == was.use
        and temporary == (was.temporary == true) then
        return nil, "unchanged"
    end
    return add(guild, { roster = target.roster, kind = "amend", target = id, session = target.session,
        players = { player }, outcome = outcome, amount = amount or 0, use = use, confirmed = confirmed }, now, author)
end

---Amends a player's part in a session: its new EP, start bonus and reason for nothing; or an award: its winner,
---outcome, GP and use (Prorata.AwardAmend). The replay uses them in its place, as if they had been right from the
---start; the last amend not reverted counts.
---@param guild Prorata.Guild
---@param id string the entry amended
---@param values { amount: number, bonus: number?, skip: Prorata.SkipReason?, standby: boolean? }|Prorata.AwardAmend
---@param now number
---@param author string
---@return string? id the amend's ID
---@return "missing"|"kind"|"roster"|"archived"|"reverted"|"amount"|"outcome"|"player"|"unchanged"? error
function Ledger.Amend(guild, id, values, now, author)
    local target = guild.entries[id]
    if not target then return nil, "missing" end
    if not Ledger.CanAmend(target) then return nil, "kind" end
    local roster = guild.rosters[target.roster]
    if not roster then return nil, "roster" end
    if roster.archived then return nil, "archived" end
    local reverted = Ledger.RevertedSet(guild, target.roster)
    if reverted[id] then return nil, "reverted" end
    if Ledger.IsAward(target) then return amendAward(guild, id, target, values, reverted, now, author) end
    local amount, bonus, skip, standby = values.amount, values.bonus, values.skip, values.standby or nil
    if bonus == 0 then bonus = nil end
    if not isNumber(amount) or amount < 0 or (bonus ~= nil and (not isNumber(bonus) or bonus < 0)) then
        return nil, "amount"
    end
    local was, wasBonus, wasSkip, wasStandby = Ledger.Values(target, Ledger.Amends(guild, target.roster, reverted)[id])
    if amount == was and bonus == wasBonus and skip == wasSkip and standby == wasStandby then
        return nil, "unchanged"
    end
    return add(guild, { roster = target.roster, kind = "amend", target = id, session = target.session, amount = amount,
        bonus = bonus, skip = skip, standby = standby }, now, author)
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

---The IDs of the roster's reverted entries: an entry is reverted while one of its reverts isn't reverted itself. A
---revert of a revert gives its entry back, a third one takes it away again; whatever order they arrived in.
---@param guild Prorata.Guild
---@param roster string
---@return table<string, true>
function Ledger.RevertedSet(guild, roster)
    local revertsOf = {}
    for id, entry in pairs(guild.entries) do
        if entry.kind == "revert" and entry.roster == roster and type(entry.target) == "string" then
            local list = revertsOf[entry.target] or {}
            list[#list + 1] = id
            revertsOf[entry.target] = list
        end
    end
    local known, reverted = {}, {}
    local function isReverted(id, depth)
        if known[id] ~= nil then return known[id] end
        local result = false
        -- A revert targets an older entry: the chain ends; the depth only guards against a forged loop.
        if depth < 50 then
            for _, revert in ipairs(revertsOf[id] or {}) do
                if not isReverted(revert, depth + 1) then
                    result = true
                    break
                end
            end
        end
        known[id] = result
        return result
    end
    for target in pairs(revertsOf) do
        if isReverted(target, 0) then reverted[target] = true end
    end
    -- A session's start undone undoes the whole session: every entry that names it (its players' EP, their amends, its
    -- awards and loot, its changes), not its undos, which keep undoing what they undid once the session is redone.
    local undoneSessions
    for target in pairs(reverted) do
        local entry = guild.entries[target]
        if entry and Ledger.IsSessionStart(entry) then
            undoneSessions = undoneSessions or {}
            undoneSessions[entry.session] = true
        end
    end
    if undoneSessions then
        for id, entry in pairs(guild.entries) do
            if entry.roster == roster and entry.kind ~= "revert" and undoneSessions[entry.session] then
                reverted[id] = true
            end
        end
    end
    return reverted
end

---Whether an entry is a session's start: undoing it undoes the whole session.
---@param entry Prorata.Entry
---@return boolean
function Ledger.IsSessionStart(entry)
    return entry.kind == "session" and entry.change == "start" and type(entry.session) == "string"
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

---The roster's undo chains. A chain is an entry with the amends and undos that lead back to it: like an editor's
---undo, only its last step in effect can be undone (its top: the entry, or its last amend not undone), and only its
---last undo, while what it undid comes after the top (a redo). A new amend drops that redo.
---@class Prorata.Chains
---@field root table<string, string> the entry every amend and undo leads back to
---@field top table<string, string|false> per chain: its last step in effect; false when the entry is undone
---@field redo table<string, string> per chain: the undo that can be undone, when there is one

---The roster's undo chains (Prorata.Chains).
---@param guild Prorata.Guild
---@param roster string
---@param reverted table<string, true>? Ledger.RevertedSet of the roster, when already made
---@param ids string[]? the roster's entries in replay order, when already sorted
---@return Prorata.Chains
function Ledger.Chains(guild, roster, reverted, ids)
    reverted = reverted or Ledger.RevertedSet(guild, roster)
    local entries, root = guild.entries, {}
    local function rootOf(id, depth)
        local entry = entries[id]
        if root[id] then return root[id] end
        if not entry or (entry.kind ~= "amend" and entry.kind ~= "revert") or type(entry.target) ~= "string"
            or not entries[entry.target] or depth > 50 then
            return id
        end
        root[id] = rootOf(entry.target, depth + 1)
        return root[id]
    end
    -- Each chain's steps (the entry, then its amends) and undos, in replay order.
    local steps, undos, at = {}, {}, {}
    for _, id in ipairs(ids or Ledger.Entries(guild, roster)) do
        local kind = entries[id].kind
        if kind == "amend" or kind == "revert" then
            local r = rootOf(id, 0)
            if r ~= id then
                if kind == "amend" then
                    steps[r] = steps[r] or { r }
                    at[id] = #steps[r]
                    steps[r][#steps[r] + 1] = id
                else
                    undos[r] = undos[r] or {}
                    undos[r][#undos[r] + 1] = id
                end
            end
        end
    end
    local top, redo = {}, {}
    for r, list in pairs(undos) do
        steps[r] = steps[r] or { r }
        at[r] = 0
        local t = false
        if not reverted[r] then
            for i = #steps[r], 1, -1 do
                if not reverted[steps[r][i]] then
                    t = steps[r][i]
                    break
                end
            end
        end
        top[r] = t
        -- The last undo in effect that undid a step, not an undo; a redo only while that step comes after the top.
        for i = #list, 1, -1 do
            local undo = list[i]
            local target = entries[undo].target
            if not reverted[undo] and entries[target].kind ~= "revert" then
                if at[target] and at[target] > (t and at[t] or -1) then redo[r] = undo end
                break
            end
        end
    end
    for r, list in pairs(steps) do
        if top[r] == nil then
            -- No undo: the last amend is the top, unless the entry was undone (it then has an undo).
            top[r] = list[#list]
        end
    end
    return { root = root, top = top, redo = redo }
end

---Whether the entry can be undone: not a change (but a session's start, which undoes the whole session), not undone already, its roster active, and the step of its chain that
---can be undone (Prorata.Chains): an entry no amend in effect replaces, its last amend in effect, or the undo a redo
---can give back.
---@param guild Prorata.Guild
---@param id string
---@param reverted table<string, true>? Ledger.RevertedSet of its roster, when already made
---@param chains Prorata.Chains? Ledger.Chains of its roster, when already made
---@return boolean ok
---@return "missing"|"change"|"archived"|"reverted"|"amended"|"superseded"? error
function Ledger.CanRevert(guild, id, reverted, chains)
    local target = guild.entries[id]
    if not target then return false, "missing" end
    if ns.State.IsChange(target) and not Ledger.IsSessionStart(target) then return false, "change" end
    if guild.rosters[target.roster] and guild.rosters[target.roster].archived then return false, "archived" end
    reverted = reverted or Ledger.RevertedSet(guild, target.roster)
    if reverted[id] then return false, "reverted" end
    chains = chains or Ledger.Chains(guild, target.roster, reverted)
    local root = chains.root[id] or id
    if target.kind == "revert" then
        if chains.redo[root] == id then return true end
        return false, "superseded"
    end
    local top = chains.top[root]
    if top == nil or top == id then return true end
    if id == root and top and guild.entries[top].kind == "amend" then return false, "amended" end
    return false, "superseded"
end

---Reverts an entry: the standings are replayed without it; a session's start, without the whole session. Reverting a
---revert gives its entry back. Only what is in
---effect can be reverted (Ledger.CanRevert): an amended entry's last amend first, then the entry; and an undo only
---as a redo, its chain's last.
---@param guild Prorata.Guild
---@param id string
---@param now number
---@param author string
---@return string? id the revert's ID
---@return "missing"|"change"|"archived"|"reverted"|"amended"|"superseded"? error
function Ledger.Revert(guild, id, now, author)
    local ok, err = Ledger.CanRevert(guild, id)
    if not ok then return nil, err end
    local target = guild.entries[id]
    return add(guild, { roster = target.roster, kind = "revert", target = id, session = target.session }, now, author)
end

---The roster's entry IDs in the order they are replayed (Ledger.Order).
---@param guild Prorata.Guild
---@param roster string
---@return string[]
function Ledger.Entries(guild, roster)
    local ids, entries = {}, guild.entries
    for _, id in ipairs(Ledger.Order(guild)) do
        if entries[id].roster == roster then ids[#ids + 1] = id end
    end
    return ids
end

---The last entry the author wrote in the roster that can be undone (Ledger.CanRevert), not a revert, not a session's
---start.
---@param guild Prorata.Guild
---@param roster string
---@param author string
---@return string? id
function Ledger.LastByAuthor(guild, roster, author)
    local reverted = Ledger.RevertedSet(guild, roster)
    local ids = Ledger.Entries(guild, roster)
    local chains = Ledger.Chains(guild, roster, reverted, ids)
    for i = #ids, 1, -1 do
        local entry = guild.entries[ids[i]]
        if entry.author == author and entry.kind ~= "revert" and entry.kind ~= "session"
            and Ledger.CanRevert(guild, ids[i], reverted, chains) then
            return ids[i]
        end
    end
end

---The roster's last award, not reverted, an amend not being one: by the author given, or by anyone.
---@param guild Prorata.Guild
---@param roster string
---@param author string?
---@return string? id
function Ledger.LastAward(guild, roster, author)
    local reverted = Ledger.RevertedSet(guild, roster)
    local ids = Ledger.Entries(guild, roster)
    for i = #ids, 1, -1 do
        local entry = guild.entries[ids[i]]
        if Ledger.IsAward(entry) and not reverted[ids[i]] and (not author or entry.author == author) then
            return ids[i]
        end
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
    local reverted, ids = Ledger.RevertedSet(guild, roster), Ledger.Entries(guild, roster)
    for i = #ids, 1, -1 do
        local entry = guild.entries[ids[i]]
        if entry.kind == "decay" and not entry.players and not reverted[ids[i]] then return entry.time, entry.author end
    end
end
