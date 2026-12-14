local _, ns = ...
---@cast ns Prorata.Namespace

---Who uses which key, and each member's guild rank: a key entry registers its author's key, the one it is signed with,
---and carries other players' endorsements of it. An endorsement is another player's signature on "this character uses
---this key and has this guild rank" (a rank entry's: "this character has this guild rank"), with their own character
---and guild rank; the endorser checked that rank in their own guild list. A witness's also covers an officer's
---endorsement, whose rank they checked too. A key, or a rank, is fully endorsed by an officer's endorsement and another
---player's witnessing it, an officer or not, neither of them the character endorsed, with the permissions the ledger holds at that
---point of the chain. The first key entry of an officer is the root, which needs none. A member's rank is the one their
---full key entry vouches for, then their rank entries'; the root's, its own. Made from the ledger by the replay (State),
---like the rosters.
---@class Prorata.Registry
local Registry = {}
ns.Registry = Registry

-- In front of the bytes an endorsement signs: an endorsement's signature can't pass for an entry's.
Registry.DOMAIN = "Prorata endorsement 2\n"

-- Key entries a key has at most: one written before an officer and a witness endorsed it, then the full one.
Registry.MAX_ENTRIES = 2

---@class Prorata.Endorsement
---@field by string the endorser's character, its GUID
---@field rank integer the endorser's guild rank index when endorsing (0 = guild master)
---@field pubkey string the endorser's public key, in hexadecimal
---@field sig string the signature, in hexadecimal
---@field officer Prorata.Endorsement? a witness's: the officer's endorsement it witnesses

---A member's guild rank, as the ledger records it.
---@class Prorata.RankRecord
---@field rank integer the rank index (0 = guild master)
---@field id string the entry that recorded it: a full key entry, a rank entry, or the root
---@field root boolean? the root's, which nobody witnessed

---A key registered for a character.
---@class Prorata.KeyRecord
---@field entries string[] its key entries' IDs, in replay order
---@field root boolean? whether its first key entry is the root
---@field full string? the ID of its key entry fully endorsed: by an officer and a witness

---@param value any
---@param length integer
---@return boolean
local function isHex(value, length)
    return type(value) == "string" and #value == length and value:match("^%x+$") ~= nil
end

---@param rank any
---@return boolean
local function isRank(rank)
    return type(rank) == "number" and rank == math.floor(rank) and rank >= 0 and rank <= 9
end

---Whether a rank index manages the rosters, in the guild's permissions as they are: an officer.
---@param guild Prorata.Guild
---@param rank integer
---@return boolean
function Registry.IsOfficer(guild, rank)
    return ns.Permissions.Allows(guild, "rosters", rank)
end

---Whether a value has an endorsement's shape; its signature isn't checked here (Registry.Verify).
---@param e any
---@param nested boolean? an officer's endorsement inside a witness's, which can't hold another
---@return boolean
function Registry.Valid(e, nested)
    if type(e) ~= "table" or type(e.by) ~= "string" or not isRank(e.rank) or not isHex(e.pubkey, 64)
        or not isHex(e.sig, 128) then
        return false
    end
    if e.officer ~= nil and (nested or not Registry.Valid(e.officer, true)) then return false end
    return true
end

---The bytes an endorsement signs: the guild, the character, the key it vouches for (none for a rank entry's) and the
---rank it vouches they have, the endorser and their rank; a witness's, the officer's endorsement it witnesses too.
---@param guildKey string
---@param character string GUID
---@param key string? the public key vouched for, in hexadecimal; nil for a rank entry's
---@param has integer the character's rank index vouched for
---@param by string the endorser's GUID
---@param rank integer the endorser's rank index
---@param officer Prorata.Endorsement? a witness's: the officer's endorsement
---@return string
function Registry.Bytes(guildKey, character, key, has, by, rank, officer)
    local t = { guild = guildKey, character = character, key = key, has = has, by = by, rank = rank }
    if officer then t.officer = { by = officer.by, rank = officer.rank, pubkey = officer.pubkey, sig = officer.sig } end
    return ns.Canonical.Encode(Registry.DOMAIN, t)
end

---Endorses a character's key and rank, or their rank alone, with the account's key: about 120 ms in game, spread over
---frames inside a coroutine.
---@param guildKey string
---@param character string the GUID of the character endorsed
---@param key string? their public key; nil for a rank entry's
---@param has integer their rank index, as the endorser's guild list shows it
---@param by string the endorser's GUID
---@param rank integer the endorser's rank index
---@param officer Prorata.Endorsement? a witness's: the officer's endorsement, its rank checked in the guild list
---@return Prorata.Endorsement
function Registry.Endorse(guildKey, character, key, has, by, rank, officer)
    local Crypto = ns.Crypto
    local e = { by = by, rank = rank, pubkey = ns.Keys.Public() }
    if officer then e.officer = { by = officer.by, rank = officer.rank, pubkey = officer.pubkey, sig = officer.sig } end
    e.sig = Crypto.ToHex(ns.Keys.Sign(Registry.Bytes(guildKey, character, key, has, by, rank, officer)))
    return e
end

---Whether one endorsement's signature checks: about 250 ms in game.
---@param bytes string
---@param e Prorata.Endorsement
---@return boolean
local function signed(bytes, e)
    local Crypto = ns.Crypto
    return Crypto.Ed25519.Verify(bytes, Crypto.FromHex(e.sig), Crypto.FromHex(e.pubkey)) == true
end

---Whether an endorsement of a character's key and rank, or rank alone, checks, and the officer's it witnesses: about
---250 ms each.
---@param guildKey string
---@param character string
---@param key string? nil for a rank entry's
---@param has integer the rank vouched for
---@param e any
---@return boolean
function Registry.Checks(guildKey, character, key, has, e)
    if not Registry.Valid(e) then return false end
    local officer = e.officer
    if officer and not signed(Registry.Bytes(guildKey, character, key, has, officer.by, officer.rank), officer) then
        return false
    end
    return signed(Registry.Bytes(guildKey, character, key, has, e.by, e.rank, officer), e)
end

---Whether a key entry's or a rank entry's endorsements check, for the guild it names, the character endorsed, its key
---and the rank it names: one that doesn't was forged by its author, and the entry is rejected (Ledger.Confirm). Any
---other entry passes. About 250 ms a signature, spread over frames inside a coroutine.
---@param entry Prorata.Entry
---@param guildKey string? the guild's, when known: an entry naming another guild doesn't check
---@return boolean
function Registry.Verify(entry, guildKey)
    if entry.kind ~= "key" and entry.kind ~= "rank" then return true end
    if type(entry.guild) ~= "string" or (guildKey and entry.guild ~= guildKey) then return false end
    local character, key = entry.author, entry.pubkey
    if entry.kind == "rank" then
        if type(entry.character) ~= "string" or not isRank(entry.rank) then return false end
        character, key = entry.character, nil
    end
    local list = entry.endorsements
    if list == nil then return entry.kind == "key" end
    if type(list) ~= "table" or not isRank(entry.rank) then return false end
    for _, e in ipairs(list) do
        if not Registry.Checks(entry.guild, character, key, entry.rank, e) then return false end
    end
    return true
end

---Whether a public key is the character's: the one given (the key a key entry registers), or one registered for them.
---A WoW account's characters share one key: an endorser with it is the character's own player.
---@param guild Prorata.Guild
---@param character string GUID
---@param pubkey string
---@param key string?
---@return boolean
function Registry.SharesKey(guild, character, pubkey, key)
    if pubkey == key then return true end
    local keys = guild.keys and guild.keys[character]
    return keys ~= nil and keys[pubkey] ~= nil
end

---Whether endorsements make a key or a rank fully endorsed, with the guild's permissions as they are: an officer's
---endorsement witnessed by another player, an officer or not; three players, by three keys: the officer's, the
---witness's and the character's all differ (an account's characters share one key, so an alt can't witness).
---@param guild Prorata.Guild
---@param character string the GUID of the character endorsed
---@param endorsements any
---@param key string? the key a key entry registers
---@return boolean
function Registry.IsFull(guild, character, endorsements, key)
    if type(endorsements) ~= "table" then return false end
    for _, e in ipairs(endorsements) do
        local officer = Registry.Valid(e) and e.officer
        if officer and Registry.IsOfficer(guild, officer.rank)
            and officer.by ~= character and e.by ~= character and e.by ~= officer.by and officer.pubkey ~= e.pubkey
            and not Registry.SharesKey(guild, character, officer.pubkey, key)
            and not Registry.SharesKey(guild, character, e.pubkey, key) then
            return true
        end
    end
    return false
end

---Makes a key entry's registration (State): the key is its author's; the first key entry of an officer, by the rank it
---names, is the root.
---@param guild Prorata.Guild
---@param id string
---@param entry Prorata.Entry
function Registry.Apply(guild, id, entry)
    if not isHex(entry.pubkey, 64) or type(entry.author) ~= "string" then return end
    guild.keys = guild.keys or {}
    local keys = guild.keys[entry.author] or {}
    guild.keys[entry.author] = keys
    local record = keys[entry.pubkey] or { entries = {} }
    keys[entry.pubkey] = record
    record.entries[#record.entries + 1] = id
    guild.ranks = guild.ranks or {}
    -- The root as a first replay found it (State.Rebuild), or the first key entry of an officer.
    if guild.root == id or (not guild.root and isRank(entry.rank) and Registry.IsOfficer(guild, entry.rank)) then
        guild.root = id
        record.root = true
        guild.ranks[entry.author] = { rank = entry.rank, id = id, root = true }
    end
    if not record.full and isRank(entry.rank) and Registry.IsFull(guild, entry.author, entry.endorsements, entry.pubkey) then
        record.full = id
        guild.ranks[entry.author] = { rank = entry.rank, id = id }
    end
end

---Makes a rank entry's change (State): the character's rank from that point of the chain on, once fully endorsed.
---@param guild Prorata.Guild
---@param id string
---@param entry Prorata.Entry
function Registry.ApplyRank(guild, id, entry)
    if type(entry.character) ~= "string" or not isRank(entry.rank)
        or not Registry.IsFull(guild, entry.character, entry.endorsements) then
        return
    end
    guild.ranks = guild.ranks or {}
    guild.ranks[entry.character] = { rank = entry.rank, id = id }
end

---A member's guild rank as the ledger records it at this point of the replay; nil when it doesn't.
---@param guild Prorata.Guild
---@param character string
---@return integer? rank
---@return Prorata.RankRecord?
function Registry.Rank(guild, character)
    local record = guild.ranks and guild.ranks[character]
    return record and record.rank, record
end

---The registration of a character's key; nil when no key entry names it.
---@param guild Prorata.Guild
---@param character string
---@param key string
---@return Prorata.KeyRecord?
function Registry.Record(guild, character, key)
    local keys = guild.keys and guild.keys[character]
    return keys and keys[key]
end

---Whether the character wrote an entry with that key, other than a key entry: then the key must be registered.
---@param guild Prorata.Guild
---@param character string
---@param key string
---@return boolean
function Registry.Wrote(guild, character, key)
    for _, entry in pairs(guild.entries) do
        if entry.author == character and entry.pubkey == key and entry.kind ~= "key" then return true end
    end
    return false
end

---Endorsements copied, for an entry: nil without any.
---@param endorsements Prorata.Endorsement[]?
---@return Prorata.Endorsement[]?
local function copied(endorsements)
    if not (endorsements and endorsements[1]) then return nil end
    local list = {}
    for i, e in ipairs(endorsements) do
        local copy = { by = e.by, rank = e.rank, pubkey = e.pubkey, sig = e.sig }
        if e.officer then
            copy.officer = { by = e.officer.by, rank = e.officer.rank, pubkey = e.officer.pubkey, sig = e.officer.sig }
        end
        list[i] = copy
    end
    return list
end

---Writes the account's key entry for a character: its rank, and the endorsements held, copied.
---@param guild Prorata.Guild
---@param guildKey string
---@param endorsements Prorata.Endorsement[]?
---@param rank integer? the character's rank index, which the endorsements vouch for
---@param now number
---@param author string the character's GUID
---@return string id
function Registry.Write(guild, guildKey, endorsements, rank, now, author)
    local entry = { kind = "key", guild = guildKey, rank = rank, endorsements = copied(endorsements) }
    return ns.Ledger.Record(guild, entry, now, author)
end

---Writes a rank entry: a character's new guild rank, with an officer's endorsement and a witness's, copied.
---@param guild Prorata.Guild
---@param guildKey string
---@param character string the GUID of the character whose rank it is
---@param rank integer their rank index
---@param endorsements Prorata.Endorsement[]
---@param now number
---@param author string the GUID of who writes it: the character, or an officer
---@return string id
function Registry.WriteRank(guild, guildKey, character, rank, endorsements, now, author)
    local entry = { kind = "rank", guild = guildKey, character = character, rank = rank,
        endorsements = copied(endorsements) }
    return ns.Ledger.Record(guild, entry, now, author)
end

-- Gathering --------------------------------------------------------------------------------------

---Adds an endorsement to those held for a key, in place of the one of the same endorser and kind (plain or witness).
---@param held Prorata.Endorsement[]
---@param e Prorata.Endorsement
function Registry.Hold(held, e)
    for i, other in ipairs(held) do
        if other.by == e.by and (other.officer == nil) == (e.officer == nil) then
            held[i] = e
            return
        end
    end
    held[#held + 1] = e
end

---The players other than the owner whose endorsement is held, a witnessed officer's included, counted by key: an
---account's characters, sharing one, are one player; the owner's own key, given, doesn't count.
---@param held Prorata.Endorsement[]
---@param owner string
---@param key string? the owner's key
---@return integer
function Registry.Endorsers(held, owner, key)
    local seen, n = {}, 0
    local function add(e)
        local id = e.pubkey or e.by
        if e.by ~= owner and id ~= key and not seen[id] then
            seen[id] = true
            n = n + 1
        end
    end
    for _, e in ipairs(held) do
        add(e)
        if e.officer then add(e.officer) end
    end
    return n
end

---What a character's key needs next, given the endorsements held for it (Endorsing).
---@class Prorata.KeyPlan
---@field write Prorata.Endorsement[]? a key entry to write now, with these endorsements (none for an officer alone)
---@field ask "officer"|"witness"? whom to ask for an endorsement: an officer; or another player, to witness
---`officer`
---@field officer Prorata.Endorsement? the officer's endorsement to have witnessed
---@field anyone boolean? asking for an officer's: any member will do when no officer can be asked, the key being
---needed (a provisional key entry takes two endorsements of anyone)

---What a character's key needs next. Nothing once fully endorsed, or after its two key entries. The full key entry
---once an officer's endorsement is witnessed. A key used to write entries and not registered yet: at once with the
---endorsements at hand for an officer, with any two endorsers for another player. Else, an officer's endorsement, then a
---witness for it.
---@param guild Prorata.Guild
---@param character string the owner's GUID
---@param key string
---@param held Prorata.Endorsement[] the endorsements held for it, checked
---@param rank integer? the owner's rank index
---@return Prorata.KeyPlan
function Registry.Plan(guild, character, key, held, rank)
    local record = Registry.Record(guild, character, key)
    local count = record and #record.entries or 0
    if (record and record.full) or count >= Registry.MAX_ENTRIES then return {} end
    for _, e in ipairs(held) do
        if Registry.IsFull(guild, character, { e }, key) then return { write = { e } } end
    end
    local needed = count == 0 and Registry.Wrote(guild, character, key)
    local officer = rank ~= nil and Registry.IsOfficer(guild, rank)
    if needed and (officer or Registry.Endorsers(held, character, key) >= 2) then return { write = held } end
    for _, e in ipairs(held) do
        if not e.officer and e.by ~= character and Registry.IsOfficer(guild, e.rank)
            and not Registry.SharesKey(guild, character, e.pubkey, key) then
            return { ask = "witness", officer = e }
        end
    end
    return { ask = "officer", anyone = needed and not officer }
end

-- Standing ---------------------------------------------------------------------------------------

---@alias Prorata.EntryStatus "confirmed"|"unconfirmed"|"conflict"

---An entry's standing, from the ledger alone: confirmed when its key is registered for its author; not confirmed yet
---while its author has no key registered; a conflict when it is signed with a key not registered for its author while
---another is. A key entry registers its own key: always confirmed.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return Prorata.EntryStatus
function Registry.Status(guild, entry)
    local keys = guild.keys and guild.keys[entry.author]
    if keys and type(entry.pubkey) == "string" and keys[entry.pubkey] then return "confirmed" end
    if keys and next(keys) then return "conflict" end
    return "unconfirmed"
end

---The guild's entries in conflict and not undone: how many, by author then key.
---@param guild Prorata.Guild
---@return table<string, table<string, integer>>
function Registry.Conflicts(guild)
    local reverted, found = {}, {}
    for id, entry in pairs(guild.entries) do
        if Registry.Status(guild, entry) == "conflict" then
            local roster = entry.roster
            if roster and not reverted[roster] then reverted[roster] = ns.Ledger.RevertedSet(guild, roster) end
            if not (roster and reverted[roster][id]) then
                local byKey = found[entry.author] or {}
                found[entry.author] = byKey
                local key = tostring(entry.pubkey)
                byKey[key] = (byKey[key] or 0) + 1
            end
        end
    end
    return found
end

---Whether the ledger vouches for a character's key: the root, or registered by a key entry other players endorsed.
---@param guild Prorata.Guild
---@param character string
---@param key string
---@return boolean
function Registry.Vouched(guild, character, key)
    local record = Registry.Record(guild, character, key)
    if not record then return false end
    if record.root then return true end
    for _, id in ipairs(record.entries) do
        local entry = guild.entries[id]
        if entry and type(entry.endorsements) == "table" and Registry.Endorsers(entry.endorsements, character) > 0 then
            return true
        end
    end
    return false
end

---The entries under a character's name signed with another key than the one given that the ledger doesn't vouch for
---(Registry.Vouched), key entries included: how many, by key. The character's own client tells them (Alerts): another
---computer of theirs, or someone writing as them.
---@param guild Prorata.Guild
---@param character string
---@param key string
---@return table<string, integer>
function Registry.OtherKeys(guild, character, key)
    local found, vouched = {}, {}
    for _, entry in pairs(guild.entries) do
        local other = entry.pubkey
        if entry.author == character and type(other) == "string" and other ~= key then
            if vouched[other] == nil then vouched[other] = Registry.Vouched(guild, character, other) end
        else
            other = nil
        end
        if other and not vouched[other] then
            found[entry.pubkey] = (found[entry.pubkey] or 0) + 1
        end
    end
    return found
end

-- Audit ------------------------------------------------------------------------------------------

---A line of the Audit tab: what needs an officer's eye.
---@class Prorata.AuditLine
---@field kind "conflict"|"denied"|"key"|"removed" an entry in conflict; an entry its author's rank doesn't allow; a key
---not fully endorsed; an entry removed for a bad signature
---@field time number the entry's; a key's: its newest entry's
---@field author string? the GUID of the entry's author, or of the key's owner; nil for a removal of an earlier build
---@field id string? an entry's ID (conflict, denied, removed)
---@field entry Prorata.Entry? a conflict's or a denied entry
---@field needed Prorata.Permission? a denied entry: the permission its author's rank lacked
---@field undone boolean? a conflict: undone
---@field key string? the key: a conflict's, a key's
---@field count integer? a key: the entries signed with it, key entries aside
---@field record Prorata.KeyRecord? a key: its registration, nil without a key entry
---@field vouched boolean? a key: whether another key of its owner is vouched for (Registry.Vouched): then this one isn't
---theirs as far as the ledger knows
---@field removed Prorata.Removed? a removal: what was kept of the entry

---What needs an officer's eye, newest first: the entries in conflict, undone ones included; the entries that don't
---count, their author's rank not allowing them (State.Allowed); the keys used in the ledger that aren't fully endorsed, their owner's conflicts aside (those are listed by entry); the entries removed for a bad
---signature.
---@param guild Prorata.Guild
---@return Prorata.AuditLine[]
function Registry.Audit(guild)
    local lines, reverted, used = {}, {}, {}
    for id, entry in pairs(guild.entries) do
        local status = Registry.Status(guild, entry)
        if status == "conflict" then
            local roster = entry.roster
            if roster and not reverted[roster] then reverted[roster] = ns.Ledger.RevertedSet(guild, roster) end
            lines[#lines + 1] = { kind = "conflict", time = tonumber(entry.time) or 0, author = entry.author, id = id,
                entry = entry, key = entry.pubkey, undone = roster ~= nil and reverted[roster][id] == true }
        elseif type(entry.pubkey) == "string" and type(entry.author) == "string" then
            local byKey = used[entry.author] or {}
            used[entry.author] = byKey
            local key = byKey[entry.pubkey] or { count = 0, time = 0 }
            byKey[entry.pubkey] = key
            if entry.kind ~= "key" then key.count = key.count + 1 end
            key.time = math.max(key.time, tonumber(entry.time) or 0)
        end
    end
    for author, byKey in pairs(used) do
        local vouched = false
        for key in pairs(byKey) do
            if Registry.Vouched(guild, author, key) then vouched = true end
        end
        for key, seen in pairs(byKey) do
            local record = Registry.Record(guild, author, key)
            if not (record and record.full) then
                lines[#lines + 1] = { kind = "key", time = seen.time, author = author, key = key, count = seen.count,
                    record = record, vouched = vouched and not Registry.Vouched(guild, author, key) }
            end
        end
    end
    for id, needed in pairs(guild.denied or {}) do
        local entry = guild.entries[id]
        if entry then
            lines[#lines + 1] = { kind = "denied", time = tonumber(entry.time) or 0, author = entry.author, id = id,
                entry = entry, needed = needed }
        end
    end
    for id, removed in pairs(guild.rejected or {}) do
        local known = type(removed) == "table" and removed or nil
        lines[#lines + 1] = { kind = "removed", time = known and tonumber(known.time) or 0, id = id,
            author = known and known.author, removed = known }
    end
    table.sort(lines, function(a, b)
        if a.time ~= b.time then return a.time > b.time end
        return (a.id or a.key or "") < (b.id or b.key or "")
    end)
    return lines
end
