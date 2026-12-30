local _, ns = ...
---@cast ns Prorata.Namespace

---Raid sessions, made from the ledger: a session's start, its lead taken over, its master looter and its end are
---entries (Apply), and so is each player's part, one entry per player and session: the session EP and the start bonus
---they got, or 0 and why. Several can be open at once, on the same roster too. The group's leader writes them, whatever
---their guild rank: the session EP goes to the players present, online and in the leader's zone; the others get 0,
---amended to the EP when they come online in that zone, or when the leader gives it to them.
---
---Standby: the players on the roster's standby list (Rosters), and those the leader adds, get a part too without being
---in the group: the roster's share of the session EP (standbyPercent, kept in the session as standbyEP), no start
---bonus. With standbyConfirm, it is 0 ("unconfirmed") until they, a character of their account, the leader or an
---officer confirm they are there. A standby player who joins the group gets the whole session EP.
---
---Witnessed: a session's start, a new leader and a new master looter count only with two witnesses' signatures in the
---entry, two other group members on two other accounts, their keys registered in the ledger, who checked in their own
---group list who leads and who is master looter (Witnessing asks and gives them). The proof is in the entry itself.
---@class Prorata.Sessions
local Sessions = {}
ns.Sessions = Sessions

-- In front of the bytes a witness signs: a witness's signature can't pass for an entry's or an endorsement's.
Sessions.DOMAIN = "Prorata session 1\n"

-- Witnesses a start, a lead or a master looter change needs.
Sessions.WITNESSES = 2

---What a session's start or change claims, as its witnesses sign it.
---@class Prorata.SessionClaim
---@field session string the session's ID
---@field roster string
---@field change "start"|"lead"|"looter"
---@field leader string? GUID: the leader, a start's and a lead change's (its author)
---@field looter string? GUID: the master looter, a start's (none outside master loot) and a looter change's (its author)
---@field time number when it was written: the entry's time
---@field sandbox string? a sandbox's session: the sandbox's ID, signed too, so that a witness's signature can't count
---for the real data

---A witness's signature on a claim.
---@class Prorata.SessionWitness
---@field by string the witness's GUID
---@field pubkey string their public key, in hexadecimal
---@field sig string the signature, in hexadecimal

---A session, as its entries make it.
---@class Prorata.Session
---@field roster string
---@field started number when it began: its start's `began` when it has one (Sessions.Began), else its start's time
---@field startedBy string GUID: the leader who started it
---@field leader string GUID: who leads it now, the one who started it or the last to take it over
---@field looter string? GUID: its master looter, as witnessed at the start or since; none outside master loot
---@field ended number?
---@field onceADay boolean the session EP goes to a player only once a day in the roster, unless the leader gives it
---@field sessionEP number
---@field startBonusEP number
---@field start string its start entry's ID: undoing it undoes the whole session (Ledger.RevertedSet)
---@field standbyEP number? the EP a standby player gets; none in a session started before standby existed
---@field standbyConfirm boolean a standby player gets it once they confirm they are there
---@field sandbox string? a sandbox's session (Sandbox): its sandbox's ID
---@field recipients table<Prorata.RecipientRole, Prorata.SessionChoice[]>? who gets the items given to the bank and
---those to disenchant, by GUID: each change in the chain's order, as its leader, master looter or an officer set them
---@field marks table<number, Prorata.SessionChoice[]>? by item ID: what happens to that item when it drops, for this
---raid; each change in the chain's order

---A change of a session's bank, disenchanter or item choice: written as a session's change, or carried by an award to
---the bank or to disenchant (Sessions.ApplyAward), which undoing takes back. The last one standing decides.
---@class Prorata.SessionChoice
---@field value string? the player's GUID, or the mark; nil: nobody, or the ruleset's
---@field award string? the award carrying it

---A player's part in a session, from their entry and its amends.
---@class Prorata.SessionPlayer
---@field entry string their entry's ID
---@field joined number when their first entry was written: the session's start, or when they joined
---@field atStart boolean
---@field amount number the session EP
---@field bonus number the start bonus
---@field skip Prorata.SkipReason? why they got nothing
---@field undone boolean their entry was undone: they stay in the session, without EP
---@field amendUndone boolean an amend of their entry was undone: only the leader gives them the EP again
---@field earned number the EP the standings count for them
---@field standby boolean? their part is a standby player's: they weren't in the group

---What a standby player gets by default: the session EP × the roster's Standby %, rounded.
---@param sessionEP number
---@param percent number
---@return number
function Sessions.StandbyEP(sessionEP, percent)
    return math.floor(sessionEP * percent / 100 + 0.5)
end

---The amounts a session gives, chosen at its start.
---@class Prorata.SessionAmounts
---@field sessionEP number
---@field startBonusEP number
---@field standbyEP number? what a standby player gets; the session EP × the roster's Standby % without it

Sessions.MAX_SESSION_EP = 9999
Sessions.MAX_START_BONUS_EP = 999

---A player of the group, as the game shows them now.
---@class Prorata.Presence
---@field guid string
---@field online boolean
---@field inZone boolean in the leader's zone

---@alias Prorata.SkipReason "offline"|"zone"|"today"|"withheld"|"unconfirmed"

---@param n any
---@return boolean
local function isAmount(n)
    return type(n) == "number" and n == n and n >= 0 and n ~= math.huge
end

---When a session began, as its start says: the start's `began`, for a start written after the raid (its witnesses sign
---the entry's own time, which can't be far from theirs), when it is a time no later than the entry's; else the entry's
---time, the time its leader clicked Start.
---@param entry Prorata.Entry a session's start
---@return number
function Sessions.Began(entry)
    local began = entry.began
    if type(began) == "number" and began == began and began > 0 and began <= entry.time then return began end
    return entry.time
end

---When an entry shows as written: a session's start, when its raid began (Sessions.Began); any other, its time.
---@param entry Prorata.Entry
---@return number
function Sessions.When(entry)
    if entry.kind == "session" and entry.change == "start" then return Sessions.Began(entry) end
    return entry.time
end

---@param value any
---@param length integer
---@return boolean
local function isHex(value, length)
    return type(value) == "string" and #value == length and value:match("^%x+$") ~= nil
end

---What a start, lead or looter entry claims; nil for another entry.
---@param entry Prorata.Entry
---@return Prorata.SessionClaim?
function Sessions.Claim(entry)
    local change = entry.change
    if entry.kind ~= "session" or type(entry.session) ~= "string" then return nil end
    if change == "start" then
        return { session = entry.session, roster = entry.roster, change = change, leader = entry.author,
            looter = entry.looter, time = entry.time, sandbox = entry.sandbox }
    elseif change == "lead" then
        return { session = entry.session, roster = entry.roster, change = change, leader = entry.author, time = entry.time,
            sandbox = entry.sandbox }
    elseif change == "looter" then
        return { session = entry.session, roster = entry.roster, change = change, looter = entry.author, time = entry.time,
            sandbox = entry.sandbox }
    end
end

---The bytes a witness signs: the guild, the claim (its sandbox's ID with it, for a sandbox's), and the witness.
---@param guildKey string
---@param claim Prorata.SessionClaim
---@param by string the witness's GUID
---@return string
function Sessions.Bytes(guildKey, claim, by)
    return ns.Canonical.Encode(Sessions.DOMAIN, { guild = guildKey, session = claim.session, roster = claim.roster,
        change = claim.change, leader = claim.leader, looter = claim.looter, time = claim.time, sandbox = claim.sandbox,
        by = by })
end

---Witnesses a claim with the account's key: about 120 ms in game, spread over frames inside a coroutine.
---@param guildKey string
---@param claim Prorata.SessionClaim
---@param by string this character's GUID
---@return Prorata.SessionWitness
function Sessions.Witness(guildKey, claim, by)
    local Crypto = ns.Crypto
    return { by = by, pubkey = ns.Keys.Public(),
        sig = Crypto.ToHex(ns.Keys.Sign(Sessions.Bytes(guildKey, claim, by))) }
end

---Whether a value has a witness's shape; its signature isn't checked here.
---@param w any
---@return boolean
function Sessions.ValidWitness(w)
    return type(w) == "table" and type(w.by) == "string" and isHex(w.pubkey, 64) and isHex(w.sig, 128)
end

---Whether a witness's signature on a claim checks: about 250 ms.
---@param guildKey string
---@param claim Prorata.SessionClaim
---@param w any
---@return boolean
function Sessions.Checks(guildKey, claim, w)
    if not Sessions.ValidWitness(w) then return false end
    local Crypto = ns.Crypto
    return Crypto.Ed25519.Verify(Sessions.Bytes(guildKey, claim, w.by), Crypto.FromHex(w.sig),
        Crypto.FromHex(w.pubkey)) == true
end

---Whether a start, lead or looter entry's witnesses' signatures check: one that doesn't was forged by its author, and
---the entry is rejected (Ledger.Confirm). Any other entry passes, and one without witnesses (it doesn't count). About
---250 ms a signature, spread over frames inside a coroutine.
---@param entry Prorata.Entry
---@param guildKey string?
---@return boolean
function Sessions.Verify(entry, guildKey)
    local claim = Sessions.Claim(entry)
    if not claim or entry.witnesses == nil then return true end
    if type(entry.witnesses) ~= "table" or not guildKey then return false end
    for _, w in ipairs(entry.witnesses) do
        if not Sessions.Checks(guildKey, claim, w) then return false end
    end
    return true
end

---Whether an entry has its witnesses, as the ledger stands at its point of the chain: two players other than its author,
---on keys that differ from each other's and from the author's (an account's characters share one), each key registered
---in the ledger for its player. Their signatures are checked apart (Sessions.Verify).
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return boolean
function Sessions.Witnessed(guild, entry)
    local list = entry.witnesses
    if type(list) ~= "table" then return false end
    local Registry, found, keys = ns.Registry, {}, {}
    for _, w in ipairs(list) do
        if Sessions.ValidWitness(w) and w.by ~= entry.author and w.pubkey ~= entry.pubkey and not found[w.by]
            and not keys[w.pubkey] and Registry.Record(guild, w.by, w.pubkey)
            and not Registry.SharesKey(guild, entry.author, w.pubkey) then
            local shared = false
            for by in pairs(found) do
                if Registry.SharesKey(guild, by, w.pubkey) then shared = true end
            end
            if not shared then
                found[w.by], keys[w.pubkey] = true, true
            end
        end
    end
    local n = 0
    for _ in pairs(found) do n = n + 1 end
    return n >= Sessions.WITNESSES
end

---Whether the witnesses would count for an entry this player writes: checked before writing it, so that a refused
---start, lead or looter leaves nothing in the ledger.
---@param guild Prorata.Guild
---@param author string
---@param witnesses Prorata.SessionWitness[]?
---@return boolean
local function wouldCount(guild, author, witnesses)
    return Sessions.Witnessed(guild, { kind = "session", time = 0, author = author, pubkey = ns.Keys and ns.Keys.Public(),
        witnesses = witnesses })
end

-- The roles a session gives a player for the loot: who gets the items given to the bank, and those to disenchant.
---@alias Prorata.RecipientRole "bank"|"disenchant"
Sessions.RECIPIENT_ROLES = { bank = true, disenchant = true }

-- What happens to an item when it drops, for one raid: given to the bank or to disenchant, or rolled as usual whatever
-- its ruleset says.
---@alias Prorata.RaidMark "bank"|"disenchant"|"roll"|"ignore"
Sessions.RAID_MARKS = { bank = true, disenchant = true, roll = true, ignore = true }

---Adds a change of the session's bank, disenchanter or item choice, after those before it.
---@param session Prorata.Session
---@param field "recipients"|"marks"
---@param key string|number the role, or the item ID
---@param value string?
---@param award string? the award carrying it
local function choose(session, field, key, value, award)
    session[field] = session[field] or {}
    local list = session[field][key] or {}
    session[field][key] = list
    list[#list + 1] = { value = value, award = award }
end

---The last change standing of a list (Prorata.SessionChoice): one carried by an award undone doesn't count.
---@param guild Prorata.Guild
---@param session Prorata.Session
---@param list Prorata.SessionChoice[]?
---@return string?
local function latest(guild, session, list)
    if not list then return nil end
    local reverted
    for i = #list, 1, -1 do
        local choice = list[i]
        if not choice.award then return choice.value end
        reverted = reverted or ns.Ledger.RevertedSet(guild, session.roster)
        if not reverted[choice.award] then return choice.value end
    end
    return nil
end

---Applies a session's start, lead, master looter, bank and disenchanter, item marks, or end (State). A start, a lead
---or a looter without its witnesses changes nothing.
---@param guild Prorata.Guild
---@param entryId string the entry's ID
---@param entry Prorata.Entry
function Sessions.Apply(guild, entryId, entry)
    local id = entry.session
    if type(id) ~= "string" then return end
    if entry.change == "start" then
        if guild.sessions[id] or not guild.rosters[entry.roster] or not isAmount(entry.sessionEP)
            or not isAmount(entry.startBonusEP) or not Sessions.Witnessed(guild, entry) then
            return
        end
        guild.sessions[id] = {
            roster = entry.roster, started = Sessions.Began(entry), startedBy = entry.author, leader = entry.author,
            looter = type(entry.looter) == "string" and entry.looter or nil,
            onceADay = entry.onceADay == true, sessionEP = entry.sessionEP, startBonusEP = entry.startBonusEP,
            start = entryId, standbyEP = isAmount(entry.standbyEP) and entry.standbyEP or nil,
            standbyConfirm = entry.standbyConfirm == true,
            sandbox = type(entry.sandbox) == "string" and entry.sandbox or nil,
        }
        return
    end
    local session = guild.sessions[id]
    if not session or session.ended or session.roster ~= entry.roster then return end
    if entry.change == "lead" then
        if session.leader ~= entry.author and Sessions.Witnessed(guild, entry) then session.leader = entry.author end
    elseif entry.change == "looter" then
        if session.looter ~= entry.author and Sessions.Witnessed(guild, entry) then session.looter = entry.author end
    elseif entry.change == "recipient" then
        -- Without a player: nobody any more.
        if Sessions.RECIPIENT_ROLES[entry.role] and (entry.player == nil or type(entry.player) == "string") then
            choose(session, "recipients", entry.role, entry.player)
        end
    elseif entry.change == "mark" then
        -- Without a mark: back to the ruleset's.
        local itemID = entry.itemID
        if type(itemID) == "number" and itemID > 0 and itemID == math.floor(itemID)
            and (entry.mark == nil or Sessions.RAID_MARKS[entry.mark]) then
            choose(session, "marks", itemID, entry.mark)
        end
    elseif entry.change == "end" then
        session.ended = entry.time
    end
end

-- Defined with Update, used by Start too.
local standbyParts

---Witnesses copied, for an entry.
---@param witnesses Prorata.SessionWitness[]?
---@return Prorata.SessionWitness[]?
local function copied(witnesses)
    if not witnesses then return nil end
    local list = {}
    for i, w in ipairs(witnesses) do list[i] = { by = w.by, pubkey = w.pubkey, sig = w.sig } end
    return list
end

---Whether the player got a session EP in the roster since that time, not reverted.
---@param guild Prorata.Guild
---@param roster string
---@param guid string
---@param since number
---@param except string? an entry not to count: the part being changed
---@return boolean
function Sessions.RewardedSince(guild, roster, guid, since, except)
    local reverted = ns.Ledger.RevertedSet(guild, roster)
    local amends = ns.Ledger.Amends(guild, roster, reverted)
    for id, entry in pairs(guild.entries) do
        if id ~= except and entry.roster == roster and entry.reason == "session" and entry.time >= since
            and not reverted[id] then
            local amount, bonus = ns.Ledger.Values(entry, amends[id])
            if (amount or 0) + (bonus or 0) > 0 then
                for _, player in ipairs(entry.players) do
                    if player == guid then return true end
                end
            end
        end
    end
    return false
end

---Why a player doesn't get the session EP on their own, or nil when they do.
---@param guild Prorata.Guild
---@param session { roster: string, onceADay: boolean }
---@param presence Prorata.Presence
---@param dayStart number when the day began: the last daily reset
---@return Prorata.SkipReason?
local function skipReason(guild, session, presence, dayStart)
    if not presence.online then return "offline" end
    if not presence.inZone then return "zone" end
    if session.onceADay and Sessions.RewardedSince(guild, session.roster, presence.guid, dayStart) then return "today" end
end

---An item given in a session.
---@class Prorata.SessionItem
---@field id string the award's entry
---@field entry Prorata.Entry
---@field amount number? the GP charged; nil for disenchant and bank
---@field undone boolean

---The items given in the session, awarded (need, off-spec, greed) or given (disenchant, bank, given), in the order given;
---undone ones included, marked.
---@param guild Prorata.Guild
---@param id string
---@return Prorata.SessionItem[]
function Sessions.Loot(guild, id)
    local list, session = {}, guild.sessions[id]
    if not session then return list end
    local reverted = ns.Ledger.RevertedSet(guild, session.roster)
    -- An award at a temporary price: its GP as its last amend sets it.
    local amends = ns.Ledger.Amends(guild, session.roster, reverted)
    for _, entryId in ipairs(ns.Ledger.Entries(guild, session.roster)) do
        local entry = guild.entries[entryId]
        if entry.session == id and entry.item and (entry.kind == "gp" or entry.kind == "loot") then
            list[#list + 1] = {
                id = entryId,
                entry = entry,
                amount = entry.kind == "gp" and (ns.Ledger.Values(entry, amends[entryId])) or nil,
                undone = reverted[entryId] == true,
            }
        end
    end
    table.sort(list, function(a, b)
        if a.entry.time ~= b.entry.time then return a.entry.time < b.entry.time end
        return a.id < b.id
    end)
    return list
end

---The roster's sessions, open, ended or undone, the newest first.
---@param guild Prorata.Guild
---@param roster string
---@return string[]
function Sessions.OfRoster(guild, roster)
    local ids = {}
    for id, session in pairs(guild.sessions) do
        if session.roster == roster then ids[#ids + 1] = id end
    end
    table.sort(ids, function(a, b)
        local sa, sb = guild.sessions[a].started, guild.sessions[b].started
        if sa ~= sb then return sa > sb end
        return a > b
    end)
    return ids
end

---The session EP and start bonus the session gives.
---@param guild Prorata.Guild
---@param id string
---@return number sessionEP
---@return number startBonusEP
function Sessions.Amounts(guild, id)
    local session = guild.sessions[id]
    return session.sessionEP, session.startBonusEP
end

---The session's players: everyone with an entry in it, with or without EP. A player's first entry not undone counts;
---with all of theirs undone, the last one.
---@param guild Prorata.Guild
---@param id string
---@return table<string, Prorata.SessionPlayer> by GUID
function Sessions.Players(guild, id)
    local players, session = {}, guild.sessions[id]
    if not session then return players end
    local roster, entries = session.roster, guild.entries
    local reverted = ns.Ledger.RevertedSet(guild, roster)
    local amends = ns.Ledger.Amends(guild, roster, reverted)
    local skipped = ns.Ledger.Skipped(guild, roster)
    -- In replay order.
    local ids, amendUndone = {}, {}
    for _, entryId in ipairs(ns.Ledger.Entries(guild, roster)) do
        local entry = entries[entryId]
        if entry.session == id and ns.Ledger.CanAmend(entry) then
            ids[#ids + 1] = entryId
        elseif entry.kind == "amend" and reverted[entryId] then
            amendUndone[entry.target] = true
        end
    end
    for _, entryId in ipairs(ids) do
        local entry = entries[entryId]
        local guid = entry.players[1]
        local current = players[guid]
        local undone = reverted[entryId] == true
        if not current or current.undone then
            local amount, bonus, skip, standby = ns.Ledger.Values(entry, amends[entryId])
            local counts = not undone and ns.Ledger.Counts(skipped, entryId, guid)
            players[guid] = {
                entry = entryId,
                joined = current and current.joined or entry.time,
                atStart = current and current.atStart or entry.time == session.started,
                amount = amount or 0,
                bonus = bonus or 0,
                skip = skip,
                undone = undone,
                amendUndone = amendUndone[entryId] == true,
                earned = counts and (amount or 0) + (bonus or 0) or 0,
                standby = standby,
            }
        end
    end
    return players
end

---Who a session started now would skip, and why: what Start does without the leader's choices.
---@param guild Prorata.Guild
---@param roster string
---@param group Prorata.Presence[]
---@param dayStart number
---@param onceADay boolean
---@return table<string, Prorata.SkipReason> by GUID
function Sessions.Preview(guild, roster, group, dayStart, onceADay)
    local session, skipped = { roster = roster, onceADay = onceADay }, {}
    for _, presence in ipairs(group) do skipped[presence.guid] = skipReason(guild, session, presence, dayStart) end
    return skipped
end

---Why a player of the session who hasn't got its EP doesn't get it now: as the group shows them, or nil when not in it.
---@param guild Prorata.Guild
---@param id string
---@param player Prorata.SessionPlayer? their part, from Sessions.Players
---@param presence Prorata.Presence?
---@param dayStart number
---@return Prorata.SkipReason?
function Sessions.Waiting(guild, id, player, presence, dayStart)
    if not presence then return nil end
    -- Held back at the start, or their EP undone: they wait for the leader.
    if player and not player.undone and (player.skip == "withheld" or player.amendUndone) then return "withheld" end
    return skipReason(guild, guild.sessions[id], presence, dayStart)
end

---Opens a session with the group: the players online, in the leader's zone and, with `onceADay`, not rewarded since
---`dayStart`, get the session's EP and the start bonus; the others get 0 with the reason, and are returned with it. The
---leader's `choices` change that for a player: true gives them the EP anyway, false holds it back, even later. The
---session gives the roster's session EP and start bonus, or the `amounts` chosen for it: whole numbers up to
---MAX_SESSION_EP and MAX_START_BONUS_EP, and the standby EP up to MAX_SESSION_EP (the session EP × the roster's
---Standby % when not chosen). `witnessed` holds what the witnesses signed: the session's ID, its master
---looter, their signatures (Witnessing); without it, a new ID and no witnesses, which only a test's ledger takes.
---@param guild Prorata.Guild
---@param roster string
---@param group Prorata.Presence[]
---@param now number
---@param author string the group's leader
---@param dayStart number
---@param onceADay boolean
---@param choices table<string, boolean>? by GUID
---@param amounts Prorata.SessionAmounts?
---@param witnessed { session: string, looter: string?, witnesses: Prorata.SessionWitness[] }?
---@return string? id the session's ID
---@return table<string, Prorata.SkipReason>|"roster"|"archived"|"amount"|"open"|"witnesses" skipped the players skipped by GUID, or the error; "open" when the leader has a session open already, "witnesses" when they don't make it count
function Sessions.Start(guild, roster, group, now, author, dayStart, onceADay, choices, amounts, witnessed)
    local data = guild.rosters[roster]
    if not data then return nil, "roster" end
    if data.archived then return nil, "archived" end
    -- One session for a group: its leader's.
    if Sessions.OpenBy(guild, author) then return nil, "open" end
    local sessionEP = amounts and amounts.sessionEP or data.settings.sessionEP
    local startBonusEP = amounts and amounts.startBonusEP or data.settings.startBonusEP
    local function valid(n, max)
        return type(n) == "number" and n >= 0 and n <= max and n == math.floor(n)
    end
    if amounts and not (valid(sessionEP, Sessions.MAX_SESSION_EP) and valid(startBonusEP, Sessions.MAX_START_BONUS_EP)
        and (amounts.standbyEP == nil or valid(amounts.standbyEP, Sessions.MAX_SESSION_EP))) then
        return nil, "amount"
    end
    local id = witnessed and witnessed.session or ns.Ids.New(author, now)
    if guild.sessions[id] then return nil, "open" end
    if not wouldCount(guild, author, witnessed and witnessed.witnesses) then return nil, "witnesses" end
    local settings = data.settings
    ns.Ledger.Record(guild, { roster = roster, kind = "session", change = "start", session = id, sessionEP = sessionEP,
        startBonusEP = startBonusEP, onceADay = onceADay == true, looter = witnessed and witnessed.looter,
        standbyEP = amounts and amounts.standbyEP or Sessions.StandbyEP(sessionEP, settings.standbyPercent),
        standbyConfirm = settings.standbyConfirm == 1 or nil,
        witnesses = copied(witnessed and witnessed.witnesses) }, now, author)
    local session, skipped = guild.sessions[id], {}
    -- Apply refused it: its witnesses don't count, or its roster is gone (deleted meanwhile, a creation not held).
    if not session then return nil, guild.rosters[roster] and "witnesses" or "roster" end
    for _, presence in ipairs(group) do
        local guid = presence.guid
        local choice = choices and choices[guid]
        local reason = skipReason(guild, session, presence, dayStart)
        if choice == false then
            reason = "withheld"
        elseif choice == true then
            reason = nil
        end
        if reason then
            skipped[guid] = reason
            ns.Ledger.SessionEP(guild, roster, id, guid, 0, nil, reason, now, author)
        else
            ns.Ledger.SessionEP(guild, roster, id, guid, sessionEP, startBonusEP, nil, now, author)
        end
    end
    standbyParts(guild, id, group, now, author, dayStart)
    return id, skipped
end

---A standby player's part: the session's standby EP, or 0 while they haven't confirmed, or when rewarded that day with
---onceADay.
---@param guild Prorata.Guild
---@param id string
---@param guid string
---@param now number
---@param author string
---@param dayStart number
---@return boolean rewarded they got EP
local function standbyPart(guild, id, guid, now, author, dayStart)
    local session = guild.sessions[id]
    local reason
    if session.onceADay and Sessions.RewardedSince(guild, session.roster, guid, dayStart) then
        reason = "today"
    elseif session.standbyConfirm then
        reason = "unconfirmed"
    end
    local amount = reason and 0 or session.standbyEP
    ns.Ledger.SessionEP(guild, session.roster, id, guid, amount, nil, reason, now, author, true)
    return amount > 0
end

---Writes a part for each player on the roster's standby list who has none in the session and isn't in the group.
---@param guild Prorata.Guild
---@param id string
---@param group Prorata.Presence[]
---@param now number
---@param author string
---@param dayStart number
---@return boolean written
function standbyParts(guild, id, group, now, author, dayStart)
    local session = guild.sessions[id]
    if not session.standbyEP then return false end
    local inGroup, players, written = {}, Sessions.Players(guild, id), false
    for _, presence in ipairs(group) do inGroup[presence.guid] = true end
    for _, guid in ipairs(ns.Rosters.Standby(guild, session.roster, dayStart)) do
        if not inGroup[guid] and not players[guid] then
            standbyPart(guild, id, guid, now, author, dayStart)
            written = true
        end
    end
    return written
end

---The group changed: a player who joins gets an entry, with the session EP (not the start bonus) or 0 and why; a
---player skipped who is now online and in the leader's zone, and not rewarded that day with `onceADay`, has their
---entry amended to the session EP. A player held back, or whose amend was undone, waits for the leader. Only the
---leader's client calls it.
---@param guild Prorata.Guild
---@param id string
---@param group Prorata.Presence[]
---@param now number
---@param author string
---@param dayStart number
---@return string[] rewarded the GUIDs who get EP now
---@return boolean written whether it wrote an entry
function Sessions.Update(guild, id, group, now, author, dayStart)
    local session = guild.sessions[id]
    if not session or session.ended or guild.rosters[session.roster].archived then return {}, false end
    local players, rewarded, written = Sessions.Players(guild, id), {}, false
    for _, presence in ipairs(group) do
        local guid = presence.guid
        local player = players[guid]
        local reason = skipReason(guild, session, presence, dayStart)
        if not player then
            written = true
            if reason then
                ns.Ledger.SessionEP(guild, session.roster, id, guid, 0, nil, reason, now, author)
            else
                ns.Ledger.SessionEP(guild, session.roster, id, guid, session.sessionEP, nil, nil, now, author)
                if session.sessionEP > 0 then rewarded[#rewarded + 1] = guid end
            end
        elseif player.standby and not player.undone and presence.online and presence.inZone
            and not (session.onceADay and Sessions.RewardedSince(guild, session.roster, guid, dayStart, player.entry)) then
            -- A standby player who joins the group: the whole session EP, their standby EP in it not counting as
            -- rewarded that day; not when another session rewarded them that day.
            written = true
            ns.Ledger.Amend(guild, player.entry, { amount = session.sessionEP }, now, author)
            if session.sessionEP > 0 then rewarded[#rewarded + 1] = guid end
        elseif player.skip and player.skip ~= "withheld" and not player.undone and not player.amendUndone and not reason then
            written = true
            ns.Ledger.Amend(guild, player.entry, { amount = session.sessionEP }, now, author)
            if session.sessionEP > 0 then rewarded[#rewarded + 1] = guid end
        end
    end
    if standbyParts(guild, id, group, now, author, dayStart) then written = true end
    return rewarded, written
end

---The leader gives the session's EP to a player it skipped: offline, in another zone, already rewarded that day, or
---held back at the start; or whose entry was undone. The session EP alone: the start bonus is given at the start only.
---A standby player's part waiting for their confirmation, or for the leader, isn't given when another session gave
---them EP that day, with `onceADay`: "today".
---@param guild Prorata.Guild
---@param id string
---@param guid string
---@param now number
---@param author string
---@param dayStart number? when the day began; without it, no "today" check
---@return boolean ok
---@return "session"|"ended"|"archived"|"absent"|"rewarded"|"today"? error
function Sessions.Reward(guild, id, guid, now, author, dayStart)
    local session = guild.sessions[id]
    if not session then return false, "session" end
    if session.ended then return false, "ended" end
    if guild.rosters[session.roster].archived then return false, "archived" end
    local player = Sessions.Players(guild, id)[guid]
    if not player then return false, "absent" end
    -- A standby player gets the standby EP, once a day.
    local standby = player.standby and session.standbyEP ~= nil
    if standby and player.skip and dayStart and session.onceADay
        and Sessions.RewardedSince(guild, session.roster, guid, dayStart, player.entry) then
        return false, "today"
    end
    local amount = standby and session.standbyEP or session.sessionEP
    if player.undone then
        ns.Ledger.SessionEP(guild, session.roster, id, guid, amount, nil, nil, now, author, standby)
    elseif player.skip then
        ns.Ledger.Amend(guild, player.entry, { amount = amount, standby = standby }, now, author)
    else
        return false, "rewarded"
    end
    return true
end

---The leader adds a standby player to their session: a part without being in the group, as for the roster's standby
---list.
---@param guild Prorata.Guild
---@param id string
---@param guid string
---@param now number
---@param author string
---@param dayStart number
---@return boolean ok
---@return "session"|"ended"|"archived"|"standby"|"player"? error; "standby" for a session without standby EP
function Sessions.AddStandby(guild, id, guid, now, author, dayStart)
    local session = guild.sessions[id]
    if not session then return false, "session" end
    if session.ended then return false, "ended" end
    if guild.rosters[session.roster].archived then return false, "archived" end
    if not session.standbyEP then return false, "standby" end
    if Sessions.Players(guild, id)[guid] then return false, "player" end
    standbyPart(guild, id, guid, now, author, dayStart)
    return true
end

---Whether a standby player's part can be confirmed: unconfirmed, in an open session, and with `onceADay`, no other
---session gave them EP that day ("today": the first confirmed counts).
---@param guild Prorata.Guild
---@param id string
---@param guid string the standby player
---@param dayStart number when the day began: the last daily reset
---@return boolean ok
---@return "session"|"ended"|"archived"|"absent"|"confirmed"|"today"? error
---@return Prorata.SessionPlayer? player
function Sessions.CanConfirm(guild, id, guid, dayStart)
    local session = guild.sessions[id]
    if not session then return false, "session" end
    if session.ended then return false, "ended" end
    if guild.rosters[session.roster].archived then return false, "archived" end
    local player = Sessions.Players(guild, id)[guid]
    if not player or not player.standby or player.undone then return false, "absent" end
    if player.skip ~= "unconfirmed" then return false, "confirmed" end
    if session.onceADay and Sessions.RewardedSince(guild, session.roster, guid, dayStart, player.entry) then
        return false, "today"
    end
    return true, nil, player
end

---A standby player confirms they are there, or a character of their account, the leader or an officer does it for
---them: their part is amended to the standby EP (Sessions.CanConfirm).
---@param guild Prorata.Guild
---@param id string
---@param guid string the standby player
---@param now number
---@param author string
---@param dayStart number when the day began: the last daily reset
---@return boolean ok
---@return "session"|"ended"|"archived"|"absent"|"confirmed"|"today"? error
function Sessions.Confirm(guild, id, guid, now, author, dayStart)
    local ok, err, player = Sessions.CanConfirm(guild, id, guid, dayStart)
    if not ok or not player then return false, err end
    ns.Ledger.Amend(guild, player.entry, { amount = guild.sessions[id].standbyEP, standby = true }, now, author)
    return true
end

---The standby players' parts in the open sessions, on any roster.
---@param guild Prorata.Guild
---@return { session: string, guid: string, player: Prorata.SessionPlayer }[]
function Sessions.StandbyParts(guild)
    local list = {}
    for _, id in ipairs(Sessions.Open(guild)) do
        for guid, player in pairs(Sessions.Players(guild, id)) do
            if player.standby then list[#list + 1] = { session = id, guid = guid, player = player } end
        end
    end
    return list
end

---The group's new leader takes the session over, with their witnesses (Witnessing): its entries are theirs from then
---on.
---@param guild Prorata.Guild
---@param id string
---@param now number the time the witnesses signed
---@param author string
---@param witnesses Prorata.SessionWitness[]?
---@return boolean ok
---@return "session"|"ended"|"leader"|"open"|"witnesses"? error; "open" when the author leads another session
function Sessions.TakeOver(guild, id, now, author, witnesses)
    local session = guild.sessions[id]
    if not session then return false, "session" end
    if session.ended then return false, "ended" end
    if session.leader == author then return false, "leader" end
    if Sessions.OpenBy(guild, author) then return false, "open" end
    if not wouldCount(guild, author, witnesses) then return false, "witnesses" end
    ns.Ledger.Record(guild, { roster = session.roster, kind = "session", change = "lead", session = id,
        witnesses = copied(witnesses) }, now, author)
    if session.leader ~= author then return false, "witnesses" end
    return true
end

---The group's new master looter becomes the session's, with their witnesses (Witnessing).
---@param guild Prorata.Guild
---@param id string
---@param now number the time the witnesses signed
---@param author string
---@param witnesses Prorata.SessionWitness[]?
---@return boolean ok
---@return "session"|"ended"|"looter"|"witnesses"? error
function Sessions.SetLooter(guild, id, now, author, witnesses)
    local session = guild.sessions[id]
    if not session then return false, "session" end
    if session.ended then return false, "ended" end
    if session.looter == author then return false, "looter" end
    if not wouldCount(guild, author, witnesses) then return false, "witnesses" end
    ns.Ledger.Record(guild, { roster = session.roster, kind = "session", change = "looter", session = id,
        witnesses = copied(witnesses) }, now, author)
    if session.looter ~= author then return false, "witnesses" end
    return true
end

---Sets who gets the items given to the bank, or those to disenchant, in an open session; nobody without a player.
---@param guild Prorata.Guild
---@param id string
---@param role Prorata.RecipientRole
---@param player string? GUID
---@param now number
---@param author string
---@return boolean ok
---@return "session"|"ended"|"role"|"same"? error
function Sessions.SetRecipient(guild, id, role, player, now, author)
    local session = guild.sessions[id]
    if not session then return false, "session" end
    if session.ended then return false, "ended" end
    if not Sessions.RECIPIENT_ROLES[role] then return false, "role" end
    if Sessions.Recipient(guild, id, role) == player then return false, "same" end
    ns.Ledger.Record(guild, { roster = session.roster, kind = "session", change = "recipient", session = id,
        role = role, player = player }, now, author)
    return true
end

---Who gets the items given to the bank, or those to disenchant, in the session: by GUID, nil for nobody.
---@param guild Prorata.Guild
---@param id string
---@param role Prorata.RecipientRole
---@return string?
function Sessions.Recipient(guild, id, role)
    local session = guild.sessions[id]
    return session and latest(guild, session, session.recipients and session.recipients[role]) or nil
end

---Sets what happens to an item when it drops, for the rest of an open session; without a mark, the ruleset's again.
---@param guild Prorata.Guild
---@param id string
---@param itemID number
---@param link string? the item, for History
---@param mark Prorata.RaidMark?
---@param now number
---@param author string
---@return boolean ok
---@return "session"|"ended"|"mark"|"same"? error
function Sessions.SetMark(guild, id, itemID, link, mark, now, author)
    local session = guild.sessions[id]
    if not session then return false, "session" end
    if session.ended then return false, "ended" end
    if mark ~= nil and not Sessions.RAID_MARKS[mark] then return false, "mark" end
    if Sessions.Mark(guild, id, itemID) == mark then return false, "same" end
    ns.Ledger.Record(guild, { roster = session.roster, kind = "session", change = "mark", session = id,
        itemID = itemID, link = link, mark = mark }, now, author)
    return true
end

---What happens to an item when it drops in the session, nil for what its ruleset says.
---@param guild Prorata.Guild
---@param id string
---@param itemID number
---@return Prorata.RaidMark?
function Sessions.Mark(guild, id, itemID)
    local session = guild.sessions[id]
    return session and latest(guild, session, session.marks and session.marks[itemID]) or nil
end

---Whether an entry carries a change of its session's (Sessions.ApplyAward): an award to the bank or to disenchant
---that makes its player the session's, or gives the next ones of its item to them too, this raid.
---@param entry Prorata.Entry
---@return boolean
function Sessions.Carries(entry)
    return entry.kind == "loot" and (entry.recipient == true or entry.mark == true)
end

---Applies what an award to the bank or to disenchant carries for its open session (State): its player as the session's
---bank or disenchanter (`recipient`), and the next ones of its item, this raid, to the same (`mark`). One entry for the
---award and the choices made with it; undoing the award takes them back. An older version sees the award only.
---@param guild Prorata.Guild
---@param entryId string
---@param entry Prorata.Entry
function Sessions.ApplyAward(guild, entryId, entry)
    local session = type(entry.session) == "string" and guild.sessions[entry.session]
    if not session or session.ended or session.roster ~= entry.roster then return end
    local role = entry.outcome
    if not Sessions.RECIPIENT_ROLES[role] or type(entry.players) ~= "table" then return end
    local player = entry.players[1]
    if entry.recipient == true and type(player) == "string" then
        choose(session, "recipients", role, player, entryId)
    end
    local itemID = entry.mark == true and type(entry.item) == "string" and tonumber(entry.item:match("|Hitem:(%d+)"))
    if itemID then choose(session, "marks", itemID, role, entryId) end
end

---The open session in which the player leads or is master looter, on the roster when given.
---@param guild Prorata.Guild
---@param guid string
---@param roster string?
---@return string? id
function Sessions.RoleOf(guild, guid, roster)
    for _, id in ipairs(Sessions.Open(guild, roster)) do
        local session = guild.sessions[id]
        if session.leader == guid or session.looter == guid then return id end
    end
end

---@param guild Prorata.Guild
---@param id string
---@param now number
---@param author string
---@return boolean ok
---@return "session"|"ended"? error
function Sessions.End(guild, id, now, author)
    local session = guild.sessions[id]
    if not session then return false, "session" end
    if session.ended then return false, "ended" end
    ns.Ledger.Record(guild, { roster = session.roster, kind = "session", change = "end", session = id }, now, author)
    return true
end

---The open sessions' IDs, the oldest first; only the roster's when given.
---@param guild Prorata.Guild
---@param roster string?
---@return string[]
function Sessions.Open(guild, roster)
    local ids, reverted = {}, {}
    for id, session in pairs(guild.sessions) do
        if not session.ended and (not roster or session.roster == roster) then
            -- An undone session is over: nobody writes in it, and its leader and master looter have no role left.
            reverted[session.roster] = reverted[session.roster] or ns.Ledger.RevertedSet(guild, session.roster)
            if not reverted[session.roster][session.start] then ids[#ids + 1] = id end
        end
    end
    table.sort(ids, function(a, b)
        local sa, sb = guild.sessions[a].started, guild.sessions[b].started
        if sa ~= sb then return sa < sb end
        return a < b
    end)
    return ids
end

---The open session the player leads, on any roster: a leader has one at most.
---@param guild Prorata.Guild
---@param leader string GUID
---@return string? id
function Sessions.OpenBy(guild, leader)
    for _, id in ipairs(Sessions.Open(guild)) do
        if guild.sessions[id].leader == leader then return id end
    end
end

---The players of the roster's open sessions, undone ones too: there, they count as its members.
---@param guild Prorata.Guild
---@param roster string
---@return table<string, true> by GUID
function Sessions.Attending(guild, roster)
    local open, attending = {}, {}
    for _, id in ipairs(Sessions.Open(guild, roster)) do open[id] = true end
    if next(open) == nil then return attending end
    for _, entry in pairs(guild.entries) do
        if entry.session and open[entry.session] and ns.Ledger.CanAmend(entry) then
            attending[entry.players[1]] = true
        end
    end
    return attending
end
