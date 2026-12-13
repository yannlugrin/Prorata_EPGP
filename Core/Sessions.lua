local _, ns = ...
---@cast ns Prorata.Namespace

---Raid sessions, made from the ledger: a session's start, its lead taken over and its end are entries (Apply), and so
---is each player's part, one entry per player and session: the session EP and the start bonus they got, or 0 and why.
---Several can be open at once, on the same roster too. The group's leader writes them: the session EP goes to the
---players present, online and in the leader's zone; the others get 0, amended to the EP when they come online in that
---zone, or when the leader gives it to them.
---@class Prorata.Sessions
local Sessions = {}
ns.Sessions = Sessions

---A session, as its entries make it.
---@class Prorata.Session
---@field roster string
---@field started number
---@field startedBy string GUID: the leader who started it
---@field leader string GUID: who leads it now, the one who started it or the last to take it over
---@field ended number?
---@field onceADay boolean the session EP goes to a player only once a day in the roster, unless the leader gives it
---@field sessionEP number
---@field startBonusEP number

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

---The amounts a session gives, chosen at its start.
---@class Prorata.SessionAmounts
---@field sessionEP number
---@field startBonusEP number

Sessions.MAX_SESSION_EP = 9999
Sessions.MAX_START_BONUS_EP = 999

---A player of the group, as the game shows them now.
---@class Prorata.Presence
---@field guid string
---@field online boolean
---@field inZone boolean in the leader's zone

---@alias Prorata.SkipReason "offline"|"zone"|"today"|"withheld"

---@param n any
---@return boolean
local function isAmount(n)
    return type(n) == "number" and n == n and n >= 0 and n ~= math.huge
end

---Applies a session's start, lead or end (State).
---@param guild Prorata.Guild
---@param id string
---@param entry Prorata.Entry
function Sessions.Apply(guild, id, entry)
    if entry.change == "start" then
        if not guild.rosters[entry.roster] or not isAmount(entry.sessionEP) or not isAmount(entry.startBonusEP) then
            return
        end
        guild.sessions[id] = {
            roster = entry.roster, started = entry.time, startedBy = entry.author, leader = entry.author,
            onceADay = entry.onceADay == true, sessionEP = entry.sessionEP, startBonusEP = entry.startBonusEP,
        }
        return
    end
    local session = type(entry.session) == "string" and guild.sessions[entry.session]
    if not session or session.ended or session.roster ~= entry.roster then return end
    if entry.change == "lead" then
        session.leader = entry.author
    elseif entry.change == "end" then
        session.ended = entry.time
    end
end

---Whether the player got a session EP in the roster since that time, not reverted.
---@param guild Prorata.Guild
---@param roster string
---@param guid string
---@param since number
---@return boolean
function Sessions.RewardedSince(guild, roster, guid, since)
    local reverted = ns.Ledger.RevertedSet(guild, roster)
    local amends = ns.Ledger.Amends(guild, roster, reverted)
    for id, entry in pairs(guild.entries) do
        if entry.roster == roster and entry.reason == "session" and entry.time >= since and not reverted[id] then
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
    local ids, amendUndone = {}, {}
    for entryId, entry in pairs(entries) do
        if entry.session == id and ns.Ledger.CanAmend(entry) then
            ids[#ids + 1] = entryId
        elseif entry.kind == "amend" and reverted[entryId] then
            amendUndone[entry.target] = true
        end
    end
    table.sort(ids, function(a, b)
        if entries[a].time ~= entries[b].time then return entries[a].time < entries[b].time end
        return a < b
    end)
    for _, entryId in ipairs(ids) do
        local entry = entries[entryId]
        local guid = entry.players[1]
        local current = players[guid]
        local undone = reverted[entryId] == true
        if not current or current.undone then
            local amount, bonus, skip = ns.Ledger.Values(entry, amends[entryId])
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
---MAX_SESSION_EP and MAX_START_BONUS_EP.
---@param guild Prorata.Guild
---@param roster string
---@param group Prorata.Presence[]
---@param now number
---@param author string the group's leader
---@param dayStart number
---@param onceADay boolean
---@param choices table<string, boolean>? by GUID
---@param amounts Prorata.SessionAmounts?
---@return string? id
---@return table<string, Prorata.SkipReason>|"roster"|"archived"|"amount"|"open" skipped the players skipped by GUID, or the error; "open" when the leader has a session open already
function Sessions.Start(guild, roster, group, now, author, dayStart, onceADay, choices, amounts)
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
    if amounts and not (valid(sessionEP, Sessions.MAX_SESSION_EP) and valid(startBonusEP, Sessions.MAX_START_BONUS_EP)) then
        return nil, "amount"
    end
    local id = ns.Ledger.Record(guild, { roster = roster, kind = "session", change = "start", sessionEP = sessionEP,
        startBonusEP = startBonusEP, onceADay = onceADay == true }, now, author)
    local session, skipped = guild.sessions[id], {}
    -- Replayed before its roster's creation (another author's, the same second), until entries are ordered by parents.
    if not session then return nil, "roster" end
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
    return id, skipped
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
        elseif player.skip and player.skip ~= "withheld" and not player.undone and not player.amendUndone and not reason then
            written = true
            ns.Ledger.Amend(guild, player.entry, { amount = session.sessionEP }, now, author)
            if session.sessionEP > 0 then rewarded[#rewarded + 1] = guid end
        end
    end
    return rewarded, written
end

---The leader gives the session's EP to a player it skipped: offline, in another zone, already rewarded that day, or
---held back at the start; or whose entry was undone. The session EP alone: the start bonus is given at the start only.
---@param guild Prorata.Guild
---@param id string
---@param guid string
---@param now number
---@param author string
---@return boolean ok
---@return "session"|"ended"|"archived"|"absent"|"rewarded"? error
function Sessions.Reward(guild, id, guid, now, author)
    local session = guild.sessions[id]
    if not session then return false, "session" end
    if session.ended then return false, "ended" end
    if guild.rosters[session.roster].archived then return false, "archived" end
    local player = Sessions.Players(guild, id)[guid]
    if not player then return false, "absent" end
    if player.undone then
        ns.Ledger.SessionEP(guild, session.roster, id, guid, session.sessionEP, nil, nil, now, author)
    elseif player.skip then
        ns.Ledger.Amend(guild, player.entry, { amount = session.sessionEP }, now, author)
    else
        return false, "rewarded"
    end
    return true
end

---The group's new leader takes the session over: its entries are theirs from then on.
---@param guild Prorata.Guild
---@param id string
---@param now number
---@param author string
---@return boolean ok
---@return "session"|"ended"|"leader"|"open"? error; "open" when the author leads another session
function Sessions.TakeOver(guild, id, now, author)
    local session = guild.sessions[id]
    if not session then return false, "session" end
    if session.ended then return false, "ended" end
    if session.leader == author then return false, "leader" end
    if Sessions.OpenBy(guild, author) then return false, "open" end
    ns.Ledger.Record(guild, { roster = session.roster, kind = "session", change = "lead", session = id }, now, author)
    return true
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
    local ids = {}
    for id, session in pairs(guild.sessions) do
        if not session.ended and (not roster or session.roster == roster) then ids[#ids + 1] = id end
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
