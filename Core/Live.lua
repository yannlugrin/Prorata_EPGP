local _, ns = ...
---@cast ns Prorata.Namespace

---Live sending and sync: each entry this account signs goes out at once, to the guild, and to the group as well for a
---raid's entries (a session's, an award, a loot entry), so that every member online keeps the ledger up to date. At
---login, a player's heads and filter bring what was written while they were offline (Sync), and missing parents are
---asked for by ID. Every message carries the sender's add-on version; a hello asks the others for theirs, at login and
---when the group changes.
---@class Prorata.Live
---@field SendCommMessage fun(self, prefix: string, text: string, channel: string, target: string?, prio: string?) AceComm's
---@field RegisterComm fun(self, prefix: string, method: string|function?) AceComm's
local Live = {}
ns.Live = Live

local L = ns.L
local LibSerialize, LibDeflate = LibStub("LibSerialize"), LibStub("LibDeflate")
LibStub("AceComm-3.0"):Embed(Live)

-- Apart from the loot's messages (Comm): AceComm cuts long messages in parts on its own prefix.
local PREFIX = "ProrataL"

-- Message text: "<type>;<protocol>;<version>;<fields>". A payload is values serialized, compressed and encoded for the
-- channel (packPayload).
--   H;1;0.2.0;1            a hello; the last field asks for the others' hellos (1) or not (0)
--   E;1;0.2.0;<payload>    an entry sent live by its author: the guild's key, its ID, the entry, the characters it names
--   S;1;0.2.0;<payload>    heads: the guild's key, the sender's heads, a Bloom filter of the IDs held and its hashes
--   B;1;0.2.0;<payload>    a batch answering heads or a GET: the guild's key, IDs, entries, the characters they name
--   G;1;0.2.0;<payload>    a GET: the guild's key, the IDs asked for

-- Seconds a hello waits before answering one that asks: the answers of a whole guild spread out, and one answer serves
-- several players arriving together.
local ANSWER_DELAY_MIN, ANSWER_DELAY_MAX = 1, 4
-- Seconds after asking a player's version before taking them as without Prorata.
local ANSWER_WAIT = 10
-- Seconds after login before the first hello: the guild list and the group are known by then.
local LOGIN_DELAY = 5

---@type table<string, true> by channel: an answer is waiting to go
local answering = {}
---@type table<string, number> by GUID: when this session first asked their version (GetTime)
local askedAt = {}
local warnedVersion, warnedProtocol = false, false

---The group's channel; nil out of a group.
---@return "RAID"|"PARTY"?
local function groupChannel()
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
end

---@param kind string
---@param fields string
---@param channel string
---@param priority "NORMAL"|"BULK"? ChatThrottleLib's: live entries and hellos before sync
local function send(kind, fields, channel, priority)
    Live:SendCommMessage(PREFIX, ("%s;%d;%s;%s"):format(kind, ns.Versions.PROTOCOL, ns.Version, fields), channel, nil,
        priority or "NORMAL")
end

---Says the add-on's version on a channel; `ask` asks the others for theirs.
---@param channel string
---@param ask boolean
local function hello(channel, ask)
    send("H", ask and "1" or "0", channel)
end

-- Senders ---------------------------------------------------------------------------------------

---The GUID of a message's sender: from the group, else from the guild list; nil for someone in neither. The game
---guarantees who sent a message, so this tells who wrote it.
---@param sender string "First Surname" on Forever
---@return string? guid
---@return string? class
local function senderOf(sender)
    local short = Ambiguate(sender, "none")
    for _, member in ipairs(ns.Current.GroupMembers()) do
        if member.name == sender or member.name == short then return member.guid, member.class end
    end
    local first = sender:match("^(%S+)")
    for _, member in ipairs(ns.Current.GuildMembers()) do
        local name = member.name
        if name == sender or name == short or Ambiguate(name, "none") == short or (not name:find(" ") and name == first) then
            return member.guid, member.class
        end
    end
end

-- Versions --------------------------------------------------------------------------------------

---Notes a sender's version, warns once when this one is behind, and refreshes the windows.
---@param guid string
---@param version string
---@param protocol integer
local function noteVersion(guid, version, protocol)
    if not ns.Versions.Seen(guid, version, protocol) then return end
    if protocol > ns.Versions.PROTOCOL and not warnedProtocol then
        warnedProtocol = true
        ns.Print(L["Another player runs a newer Prorata whose messages this one can't read: update it."])
    elseif ns.Versions.IsNewer(version, ns.Version) and not warnedVersion then
        warnedVersion = true
        ns.Print(L["Prorata %s is out, you have %s: update it to stay in step with your guild."]:format(version, ns.Version))
    end
    ns.Changed()
end

---What the Raid tab shows of a player's version: the version, "outdated" behind the newest one seen; "Not installed"
---once asked without an answer; empty while waiting for one.
---@param guid string
---@return string
function Live.VersionText(guid)
    if guid == ns.Current.Player() then return ns.Version end
    local known = ns.Versions.Of(guid)
    if known then
        if known.protocol < ns.Versions.PROTOCOL or ns.Versions.IsOutdated(known.version, ns.Version) then
            return RED_FONT_COLOR:WrapTextInColorCode(L["%s (outdated)"]:format(known.version))
        end
        return known.version
    end
    local asked = askedAt[guid]
    if asked and GetTime() - asked >= ANSWER_WAIT then
        return GRAY_FONT_COLOR:WrapTextInColorCode(L["Not installed"])
    end
    return ""
end

---Asks the group's players this session hasn't asked yet for their version.
local function askGroup()
    local channel = groupChannel()
    if not channel then return end
    local me, now, ask = ns.Current.Player(), GetTime(), false
    for _, member in ipairs(ns.Current.GroupMembers()) do
        if member.guid ~= me and not askedAt[member.guid] and not ns.Versions.Of(member.guid) then
            askedAt[member.guid] = now
            ask = true
        end
    end
    if ask then hello(channel, true) end
end

-- Entries ---------------------------------------------------------------------------------------

---The guild's key in the saved data.
---@param guild Prorata.Guild
---@return string?
local function keyOf(guild)
    for key, data in pairs(ns.data.guilds) do
        if data == guild then return key end
    end
end

---Whether the entry belongs to a raid: a session's, a player's part in it and what amends or undoes it, an award, a
---loot entry. Those go to the group too, which reaches its players outside the guild.
---@param entry Prorata.Entry
---@return boolean
local function isRaidEntry(entry)
    return entry.kind == "session" or entry.session ~= nil or entry.outcome ~= nil
end

-- Payloads -------------------------------------------------------------------------------------

---Values serialized, compressed and encoded for the add-on channel.
---@return string
local function packPayload(...)
    return LibDeflate:EncodeForWoWAddonChannel(LibDeflate:CompressDeflate(LibSerialize:Serialize(...)))
end

---The values of a payload; nothing for one that doesn't decode.
---@param payload string
---@return any ...
local function unpackPayload(payload)
    local decoded = LibDeflate:DecodeForWoWAddonChannel(payload)
    local raw = decoded and LibDeflate:DecompressDeflate(decoded)
    if not raw then return end
    return select(2, LibSerialize:Deserialize(raw))
end

---The names and classes of the characters the entries name (authors and players), as known here: a receiver records
---those it doesn't know yet.
---@param guild Prorata.Guild
---@param entries Prorata.Entry[]
---@return table<string, { name: string, class: string? }>
local function charactersOf(guild, entries)
    local chars = {}
    local function add(guid)
        local character = type(guid) == "string" and guild.characters[guid]
        if character and character.name ~= guid then chars[guid] = { name = character.name, class = character.class } end
    end
    for _, entry in ipairs(entries) do
        add(entry.author)
        for _, guid in ipairs(type(entry.players) == "table" and entry.players or {}) do add(guid) end
    end
    return chars
end

---Records the characters a message named that the guild doesn't know yet.
---@param guild Prorata.Guild
---@param chars any
local function recordCharacters(guild, chars)
    if type(chars) ~= "table" then return end
    for guid, character in pairs(chars) do
        if type(guid) == "string" and not guild.characters[guid] and type(character) == "table"
            and type(character.name) == "string" then
            ns.Characters.Record(guild, guid, character.name, type(character.class) == "string" and character.class or nil)
        end
    end
end

-- Live ------------------------------------------------------------------------------------------

---Sends an entry this account signed: to the guild, and to the group for a raid's. An entry outside a guild isn't
---shared.
---@param guild Prorata.Guild
---@param id string
---@param entry Prorata.Entry
function Live.SendEntry(guild, id, entry)
    local key = keyOf(guild)
    if not key or key == "none" then return end
    local payload = packPayload(key, id, entry, charactersOf(guild, { entry }))
    if IsInGuild() and key == ns.Current.GuildKey() then send("E", payload, "GUILD") end
    local channel = isRaidEntry(entry) and groupChannel()
    if channel then send("E", payload, channel) end
end

-- Messages that change the data come in bursts (a session's start): the windows refresh once after.
local refreshing = false
local function changedSoon()
    if refreshing then return end
    refreshing = true
    C_Timer.After(0.2, function()
        refreshing = false
        ns.Changed()
    end)
end

-- Inbox -----------------------------------------------------------------------------------------

-- Received entries are checked (their hash, 1 to 2 ms each) a few milliseconds a frame, then inserted; the state is
-- replayed once when the inbox is empty. A whole ledger received at once doesn't freeze the game.
local INBOX_BUDGET_MS = 8

---@type { key: string, id: string, entry: Prorata.Entry, chars: table? }[]
local inbox = {}
---@type thread?
local inboxWorker
---@type table<Prorata.Guild, true> the guilds to settle once the inbox is empty
local touched = {}

local function work()
    while inbox[1] do
        local item = table.remove(inbox, 1)
        local guild = ns.data.guilds[item.key]
        if not guild then
            guild = ns.Store.NewGuild()
            ns.data.guilds[item.key] = guild
        end
        local id = not guild.entries[item.id] and ns.Ledger.Check(item.entry, item.id)
        if id and ns.Ledger.Insert(guild, id, item.entry) then
            recordCharacters(guild, item.chars)
            touched[guild] = true
        end
    end
end

local requestMissing

local inboxFrame = CreateFrame("Frame")
inboxFrame:Hide()
inboxFrame:SetScript("OnUpdate", function(self)
    local start = debugprofilestop()
    repeat
        inboxWorker = inboxWorker or coroutine.create(work)
        local ok, err = coroutine.resume(inboxWorker)
        if not ok then
            inboxWorker = nil
            geterrorhandler()(err)
        elseif coroutine.status(inboxWorker) == "dead" then
            inboxWorker = nil
        end
        if not inboxWorker and not inbox[1] then
            self:Hide()
            local any = next(touched) ~= nil
            for guild in pairs(touched) do ns.Ledger.Settle(guild) end
            touched = {}
            if any then changedSoon() end
            requestMissing()
            return
        end
    until debugprofilestop() - start > INBOX_BUDGET_MS
end)

---Puts received entries in the inbox.
---@param key string the guild's
---@param ids any
---@param entries any
---@param chars any
local function enqueue(key, ids, entries, chars)
    if type(ids) ~= "table" or type(entries) ~= "table" then return end
    local guild = ns.data.guilds[key]
    for i, id in ipairs(ids) do
        local entry = entries[i]
        if type(id) == "string" and type(entry) == "table" and not (guild and guild.entries[id]) then
            inbox[#inbox + 1] = { key = key, id = id, entry = entry, chars = chars }
        end
    end
    if inbox[1] then inboxFrame:Show() end
end

-- Sync ------------------------------------------------------------------------------------------

-- Entries a batch carries at most.
local BATCH_SIZE = 10
-- IDs a GET asks for at most.
local GET_SIZE = 40
-- Times a missing entry is asked for before giving up until the next login.
local GET_TRIES = 3
-- Seconds between two rounds of GETs, and before asking again for what didn't come.
local GET_DELAY, GET_RETRY = 2, 15
-- Seconds an entry seen in someone's batch isn't sent again by this player.
local SEEN_FOR = 15
-- Seconds between two heads of this player, at least.
local HEADS_INTERVAL = 30
-- Seconds before trying again what a boss fight held back.
local PAUSE_RETRY = 5

---Whether sync waits: during a boss fight. Live entries still go out. Retail has the function in C_InstanceEncounter,
---and keeps the global only as a deprecated alias.
---@return boolean
local function paused()
    local api = C_InstanceEncounter
    if api and api.IsEncounterInProgress then return api.IsEncounterInProgress() == true end
    return false
end

---@type table<string, table<string, true>> by guild key: the entries to send once the answer's delay is over
local toSend = {}
---@type table<string, true> by guild key
local sendScheduled = {}
---@type table<string, number> by entry ID: when it was last seen in a batch, anyone's (GetTime)
local seenAt = {}
---@type table<string, integer> by entry ID: the GETs sent for it
local tries = {}
local getScheduled = false
---@type number? when this player last sent their heads (GetTime)
local headsAt

---Sends the entries waiting to go for the guild, in replay order, a batch a message, but those someone else just sent.
---@param key string
local function flush(key)
    if paused() then
        C_Timer.After(PAUSE_RETRY, function() flush(key) end)
        return
    end
    sendScheduled[key] = nil
    local wanted, guild = toSend[key], ns.data.guilds[key]
    toSend[key] = nil
    if not wanted or not guild then return end
    local now, ids, entries = GetTime(), {}, {}
    local function batch()
        if not ids[1] then return end
        send("B", packPayload(key, ids, entries, charactersOf(guild, entries)), "GUILD", "BULK")
        ids, entries = {}, {}
        changedSoon()
    end
    for _, id in ipairs(ns.Ledger.Order(guild)) do
        if wanted[id] and not (seenAt[id] and now - seenAt[id] < SEEN_FOR) then
            seenAt[id] = now
            ids[#ids + 1] = id
            entries[#entries + 1] = guild.entries[id]
            if #ids >= BATCH_SIZE then batch() end
        end
    end
    batch()
end

---Sends these entries after a random delay: the answers of several players spread out, and each drops what another
---sent meanwhile.
---@param key string
---@param ids string[]
local function answer(key, ids)
    if not ids[1] then return end
    local wanted = toSend[key] or {}
    for _, id in ipairs(ids) do wanted[id] = true end
    toSend[key] = wanted
    if sendScheduled[key] then return end
    sendScheduled[key] = true
    C_Timer.After(ANSWER_DELAY_MIN + fastrandom(0, 100) / 100 * (ANSWER_DELAY_MAX - ANSWER_DELAY_MIN), function()
        flush(key)
    end)
end

---Sends this player's heads and a filter of the IDs held, to the guild: the others send what's missing.
local function sendHeads()
    if not IsInGuild() or ns.Current.GuildKey() == "none" then return end
    if paused() then
        C_Timer.After(PAUSE_RETRY, sendHeads)
        return
    end
    local guild = ns.Current.Guild()
    local filter = ns.Sync.Filter(guild)
    headsAt = GetTime()
    local payload = packPayload(ns.Current.GuildKey(), ns.Ledger.Heads(guild), ns.Sync.Pack(filter), filter.hashes)
    send("S", payload, "GUILD", "BULK")
end

---Asks for the parents the guild's entries name and it doesn't hold, a few times each.
function requestMissing()
    if getScheduled or not IsInGuild() then return end
    local key = ns.Current.GuildKey()
    local guild = ns.data.guilds[key]
    if key == "none" or not guild then return end
    local function wanted()
        local list = {}
        for _, id in ipairs(ns.Ledger.Missing(guild)) do
            if (tries[id] or 0) < GET_TRIES then list[#list + 1] = id end
        end
        return list
    end
    if not wanted()[1] then return end
    getScheduled = true
    changedSoon()
    C_Timer.After(GET_DELAY, function()
        if paused() then
            getScheduled = false
            C_Timer.After(PAUSE_RETRY, requestMissing)
            return
        end
        local list, ids = wanted(), {}
        for _, id in ipairs(list) do
            tries[id] = (tries[id] or 0) + 1
            ids[#ids + 1] = id
            if #ids >= GET_SIZE then
                send("G", packPayload(key, ids), "GUILD", "BULK")
                ids = {}
            end
        end
        if ids[1] then send("G", packPayload(key, ids), "GUILD", "BULK") end
        -- Again for what doesn't come.
        C_Timer.After(GET_RETRY, function()
            getScheduled = false
            requestMissing()
            changedSoon()
        end)
    end)
end

---What the History footer says of sync: nil when nothing is going on and nothing is missing.
---@param guild Prorata.Guild
---@return string?
function Live.SyncStatus(guild)
    if inbox[1] or getScheduled or next(sendScheduled) then return L["Syncing"] end
    local missing = #ns.Ledger.Missing(guild)
    if missing > 0 then return L["%d entries missing"]:format(missing) end
end

-- Receiving -------------------------------------------------------------------------------------

---A message for the guild's ledger: on the guild's channel, for the guild played.
---@param channel string
---@param key any
---@return boolean
local function forMyGuild(channel, key)
    return channel == "GUILD" and type(key) == "string" and key ~= "none" and key == ns.Current.GuildKey()
end

---@param prefix string
---@param text string
---@param channel string
---@param sender string
function Live:OnCommReceived(prefix, text, channel, sender)
    if prefix ~= PREFIX or not ns.data then return end
    local kind, protocol, version, fields = text:match("^(%a);(%d+);([^;]*);(.*)$")
    if not kind then return end
    protocol = tonumber(protocol)
    local guid = senderOf(sender)
    if not guid or guid == ns.Current.Player() then return end
    noteVersion(guid, version, protocol)
    if kind == "H" then
        -- Answered once for everyone asking together, unless sent from another channel (a whisper).
        if fields == "1" and (channel == "GUILD" or channel == "RAID" or channel == "PARTY") and not answering[channel] then
            answering[channel] = true
            C_Timer.After(ANSWER_DELAY_MIN + fastrandom(0, 100) / 100 * (ANSWER_DELAY_MAX - ANSWER_DELAY_MIN), function()
                answering[channel] = nil
                hello(channel, false)
            end)
        end
        return
    end
    if protocol ~= ns.Versions.PROTOCOL then return end
    if kind == "E" then
        -- Live: from its author only. The guild's channel carries only that guild's entries.
        local key, id, entry, chars = unpackPayload(fields)
        if type(key) ~= "string" or key == "none" or type(entry) ~= "table" or entry.author ~= guid then return end
        if channel == "GUILD" and key ~= ns.Current.GuildKey() then return end
        enqueue(key, { id }, { entry }, chars)
    elseif kind == "B" then
        local key, ids, entries, chars = unpackPayload(fields)
        if not forMyGuild(channel, key) or type(ids) ~= "table" then return end
        local now = GetTime()
        for _, id in ipairs(ids) do
            if type(id) == "string" then seenAt[id] = now end
        end
        enqueue(key, ids, entries, chars)
    elseif kind == "S" then
        local key, heads, filterText, hashes = unpackPayload(fields)
        local filter = ns.Sync.Unpack(filterText, hashes)
        if not forMyGuild(channel, key) or type(heads) ~= "table" or not filter then return end
        local guild = ns.Current.Guild()
        local list, behind = {}, false
        for _, id in ipairs(heads) do
            if type(id) == "string" then
                list[#list + 1] = id
                if not guild.entries[id] then behind = true end
            end
        end
        answer(key, ns.Sync.Lacks(guild, list, filter))
        -- They hold what this player doesn't: this player's heads, so that they send it.
        if behind and (not headsAt or GetTime() - headsAt >= HEADS_INTERVAL) then
            headsAt = GetTime()
            C_Timer.After(ANSWER_DELAY_MIN + fastrandom(0, 100) / 100 * (ANSWER_DELAY_MAX - ANSWER_DELAY_MIN), sendHeads)
        end
    elseif kind == "G" then
        local key, ids = unpackPayload(fields)
        if not forMyGuild(channel, key) or type(ids) ~= "table" then return end
        local guild, held = ns.Current.Guild(), {}
        for _, id in ipairs(ids) do
            if type(id) == "string" and guild.entries[id] then held[#held + 1] = id end
        end
        answer(key, held)
    end
end

---Starts listening; a few seconds after login, says hello to the guild and the group, and sends this player's heads.
function Live.Start()
    Live:RegisterComm(PREFIX)
    C_Timer.After(LOGIN_DELAY, function()
        if IsInGuild() then
            hello("GUILD", true)
            sendHeads()
        end
        askGroup()
    end)
end

---The group changed: asks the players who just came for their version.
function Live.GroupChanged()
    askGroup()
end
