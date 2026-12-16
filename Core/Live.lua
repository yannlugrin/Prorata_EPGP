local _, ns = ...
---@cast ns Prorata.Namespace

---Live sending and sync: each entry this account signs goes out at once, to the guild, and to the group as well for a
---raid's entries (a session's, an award, a loot entry), so that every member online keeps the ledger up to date. At
---login, and on joining a guild, a player's heads and filter bring what was written while they were offline (Sync), and
---missing parents are asked for by ID. Every entry received, live or by sync, counts at once; its signature is checked
---afterwards (Checking). An entry not signed yet is never sent. Every message carries the sender's add-on version and
---public key; a hello asks the others for their version, at login and when the group changes.
---@class Prorata.Live
---@field SendCommMessage fun(self, prefix: string, text: string, channel: string, target: string?, prio: string?, callback: function?, arg: any?) AceComm's
---@field RegisterComm fun(self, prefix: string, method: string|function?) AceComm's
local Live = {}
ns.Live = Live

local L = ns.L
local LibSerialize, LibDeflate = LibStub("LibSerialize"), LibStub("LibDeflate")
LibStub("AceComm-3.0"):Embed(Live)

-- Apart from the loot's messages (Comm): AceComm cuts long messages in parts on its own prefix.
local PREFIX = "ProrataS"

-- Message text: "<type>;<protocol>;<version>;<public key>;<fields>". The public key is the sender's, in hexadecimal. A
-- payload is values serialized, compressed and encoded for the channel (packPayload). Whatever its protocol, a message
-- starts with its type, protocol and version, and a hello ends with its ask: those are read from any.
--   H;2;0.2.0;<key>;1            a hello; the last field asks for the others' hellos (1) or not (0)
--   E;2;0.2.0;<key>;<payload>    an entry sent live by its author: the guild's key, its ID, the entry, the characters it
--                                names
--   S;2;0.2.0;<key>;<payload>    heads: the guild's key, the sender's heads, a Bloom filter of the IDs held and its hashes
--   B;2;0.2.0;<key>;<payload>    a batch answering heads or a GET: the guild's key, IDs, entries, the characters they name
--   G;2;0.2.0;<key>;<payload>    a GET: the guild's key, the IDs asked for
--   K;3;0.2.0;<key>;<payload>    a key ask, whispered: the guild's key, and an officer's endorsement to witness or nil;
--                                the sender asks for an endorsement of the key in front (Endorsing)
--   N;3;0.2.0;<key>;<payload>    an endorsement, whispered to who asked: the guild's key, their GUID, their key, the
--                                endorsement
--   W;8;0.2.0;<key>;<payload>    a witness ask, whispered to a group member: the guild's key, the claim (a session's
--                                start, lead or master looter) to sign (Witnessing)
--   V;8;0.2.0;<key>;<payload>    a witness's signature, whispered to who asked: the guild's key, the session, the
--                                change and the time it claims, the signature

-- Seconds a hello waits before answering one that asks: the answers of a whole guild spread out, and one answer serves
-- several players arriving together.
local ANSWER_DELAY_MIN, ANSWER_DELAY_MAX = 1, 4
-- Seconds after asking a player's version before taking them as without Prorata.
local ANSWER_WAIT = 10
-- Seconds after login before the first hello: the guild list and the group are known by then, most of the time.
local LOGIN_DELAY = 5
-- Seconds between two tries while the game doesn't know the guild yet after login, and the tries.
local GUILD_RETRY, GUILD_TRIES = 10, 12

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

---@type table<string, { ok: boolean, at: number }> by channel: whether the game took the last message part sent there
---(/prorata sync)
local sendResults = {}

---@type table<string, integer> by message type: the messages sent this session (/prorata sync)
local sentKinds = {}
-- The player the last whisper went to (/prorata sync).
---@type string?
local whisperedTo

---Notes whether the game took a message part. ChatThrottleLib's result is a boolean or, on some versions, the game's
---Enum.SendAddonMessageResult (0 when sent).
---@param channel string
---@param result any
local function noteSent(channel, _, _, result)
    sendResults[channel] = { ok = not (result == false or (type(result) == "number" and result ~= 0)), at = GetTime() }
end

---@param kind string
---@param fields string
---@param channel string
---@param priority "NORMAL"|"BULK"? ChatThrottleLib's: live entries and hellos before sync
---@param target string? a whisper's: the player's name
local function send(kind, fields, channel, priority, target)
    local text = ("%s;%d;%s;%s;%s"):format(kind, ns.Versions.PROTOCOL, ns.Version, ns.Keys.Public() or "", fields)
    sentKinds[kind] = (sentKinds[kind] or 0) + 1
    if target then whisperedTo = target end
    Live:SendCommMessage(PREFIX, text, channel, target, priority or "NORMAL", noteSent, channel)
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

---Whispers a key ask or an endorsement (Endorsing), a witness ask or a witness's signature (Witnessing), or a group of
---two gone to its session's leader (Current): its values, packed.
---@param kind "K"|"N"|"W"|"V"|"D"
---@param target string the player's name, as the guild list gives it
---@param ... any
function Live.Whisper(kind, target, ...)
    send(kind, packPayload(...), "WHISPER", nil, target)
end

---Sends an entry this account signed: to the guild, and to the group for a raid's. An entry outside a guild isn't
---shared.
---@param guild Prorata.Guild
---@param id string
---@param entry Prorata.Entry
function Live.SendEntry(guild, id, entry)
    local key = ns.Store.KeyOf(guild)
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

-- Received entries are checked (their hash, 1 to 2 ms each) a few milliseconds a frame and go into the ledger, the
-- state replayed once when the inbox is empty; their signature is checked afterwards (Checking). A whole ledger received
-- at once doesn't freeze the game.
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
        -- Nothing for an entry held already or rejected, not signed, or not the one its ID names.
        local id = ns.Ledger.Shareable(item.entry) and ns.Ledger.Check(item.entry, item.id)
        if id and ns.Ledger.Insert(guild, id, item.entry) then
            recordCharacters(guild, item.chars)
            touched[guild] = true
            ns.Checking.Add(guild, id)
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
        local held = guild and (ns.Sandbox.Held(guild, id) or (guild.rejected and guild.rejected[id]))
        if type(id) == "string" and type(entry) == "table" and not held then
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
-- Seconds this player waits for answers after sending their heads (the longest answer delay and some), and longer after
-- each batch received: the History footer says "Syncing" meanwhile.
local HEADS_WAIT, BATCH_WAIT = 8, 3

---Whether sync waits: during a boss fight. Live entries still go out. Retail has the function in C_InstanceEncounter,
---and keeps the global only as a deprecated alias.
---@return boolean
local function paused()
    local api = C_InstanceEncounter
    if api and api.IsEncounterInProgress then return api.IsEncounterInProgress() == true end
    return false
end

---@type table<string, { key: string, ids: table<string, true>, askers: table<string, true> }> by channel: the guild, the
---entries to send there once the answer's delay is over, and the players who asked (their rosters go first)
local toSend = {}
---@type table<string, true> by channel
local sendScheduled = {}
---@type table<string, number> by entry ID: when it was last seen in a batch, anyone's (GetTime)
local seenAt = {}
---@type table<string, integer> by entry ID: the GETs sent for it
local tries = {}
local getScheduled = false
---@type number? when this player last sent their heads (GetTime)
local headsAt
---@type table<string, integer> by message type: the messages received this session (/prorata sync)
local received = {}
---@type table<string, true> by sender: the senders whose messages were ignored, found neither in the group nor in the
---guild list (/prorata sync)
local ignored = {}
-- When the wait for answers ends (GetTime).
local waitingUntil = 0

---Waits for answers for a few seconds more, unless already waiting longer; the windows refresh when the wait starts and
---when it ends.
---@param seconds number
local function waitForAnswers(seconds)
    local now = GetTime()
    if now + seconds <= waitingUntil then return end
    local waiting = waitingUntil > now
    waitingUntil = now + seconds
    if not waiting then changedSoon() end
    C_Timer.After(seconds + 0.1, function()
        if GetTime() >= waitingUntil then changedSoon() end
    end)
end

-- True once this character joined a guild during this session: the game carries a new guild's add-on messages only
-- after a relog (Forever), so sync goes through the group until then.
local guildChannelDown = false
-- Whether this player's heads went to the group they are in (while the guild's channel is down).
local groupHeadsSent = false

---The channel sync uses: the guild's, or the group's while the guild's is down; nil when neither works.
---@return string?
local function syncChannel()
    if not guildChannelDown then return "GUILD" end
    return groupChannel()
end

---Sends the entries waiting to go on a channel, a batch a message, the guild's chain first, then the rosters of the
---players who asked (Sync.SendOrder); but not those someone else just sent, nor those not signed yet (they go out live
---once signed).
---@param channel string
local function flush(channel)
    if paused() then
        C_Timer.After(PAUSE_RETRY, function() flush(channel) end)
        return
    end
    sendScheduled[channel] = nil
    local wanted = toSend[channel]
    toSend[channel] = nil
    local guild = wanted and ns.data.guilds[wanted.key]
    if not guild then return end
    local now, ids, entries = GetTime(), {}, {}
    local function batch()
        if not ids[1] then return end
        send("B", packPayload(wanted.key, ids, entries, charactersOf(guild, entries)), channel, "BULK")
        ids, entries = {}, {}
        changedSoon()
    end
    for _, id in ipairs(ns.Sync.SendOrder(guild, wanted.askers)) do
        local entry = ns.Sandbox.Held(guild, id)
        if wanted.ids[id] and ns.Ledger.Shareable(entry) and not (seenAt[id] and now - seenAt[id] < SEEN_FOR) then
            seenAt[id] = now
            ids[#ids + 1] = id
            entries[#entries + 1] = entry
            if #ids >= BATCH_SIZE then batch() end
        end
    end
    batch()
end

---Sends these entries on the channel they were asked on, after a random delay: the answers of several players spread
---out, and each drops what another sent meanwhile.
---@param key string the guild's
---@param ids string[]
---@param channel string
---@param asker string? the GUID of the player who asked
local function answer(key, ids, channel, asker)
    if not ids[1] then return end
    local wanted = toSend[channel]
    if not wanted or wanted.key ~= key then
        wanted = { key = key, ids = {}, askers = {} }
        toSend[channel] = wanted
    end
    for _, id in ipairs(ids) do wanted.ids[id] = true end
    if asker then wanted.askers[asker] = true end
    if sendScheduled[channel] then return end
    sendScheduled[channel] = true
    C_Timer.After(ANSWER_DELAY_MIN + fastrandom(0, 100) / 100 * (ANSWER_DELAY_MAX - ANSWER_DELAY_MIN), function()
        flush(channel)
    end)
end

---Sends this player's heads and a filter of the IDs held, on the sync channel: the others send what's missing.
local function sendHeads()
    local channel = syncChannel()
    if not IsInGuild() or ns.Current.GuildKey() == "none" or not channel then return end
    if paused() then
        C_Timer.After(PAUSE_RETRY, sendHeads)
        return
    end
    local guild = ns.Current.RealGuild()
    local filter = ns.Sync.Filter(guild)
    headsAt = GetTime()
    local heads = ns.Ledger.Heads(guild)
    for _, id in ipairs(ns.Sandbox.Heads(guild)) do heads[#heads + 1] = id end
    local payload = packPayload(ns.Current.GuildKey(), heads, ns.Sync.Pack(filter), filter.hashes)
    send("S", payload, channel, "BULK")
    if channel ~= "GUILD" then groupHeadsSent = true end
    waitForAnswers(HEADS_WAIT)
end

---Asks for the parents the guild's entries name and it doesn't hold, a few times each, on the sync channel.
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
        local channel = syncChannel()
        if paused() or not channel then
            getScheduled = false
            if paused() then C_Timer.After(PAUSE_RETRY, requestMissing) end
            return
        end
        local list, ids = wanted(), {}
        for _, id in ipairs(list) do
            tries[id] = (tries[id] or 0) + 1
            ids[#ids + 1] = id
            if #ids >= GET_SIZE then
                send("G", packPayload(key, ids), channel, "BULK")
                ids = {}
            end
        end
        if ids[1] then send("G", packPayload(key, ids), channel, "BULK") end
        -- Again for what doesn't come.
        C_Timer.After(GET_RETRY, function()
            getScheduled = false
            requestMissing()
            changedSoon()
        end)
    end)
end

---Whether sync is going on: waiting for answers, receiving entries, asking for some, or sending some.
---@return boolean
function Live.Syncing()
    return GetTime() < waitingUntil or inbox[1] ~= nil or getScheduled or next(sendScheduled) ~= nil
end

---What the History footer says of sync: "Syncing" while waiting for answers, receiving entries, or sending them; else
---the entries missing; nil when nothing is going on and nothing is missing.
---@param guild Prorata.Guild
---@return string?
function Live.SyncStatus(guild)
    if Live.Syncing() then return L["Syncing"] end
    local missing = #ns.Ledger.Missing(guild)
    if missing > 0 then return L["%d entries missing"]:format(missing) end
end

-- Receiving -------------------------------------------------------------------------------------

---A sync message for the guild's ledger: for the guild played, on the guild's channel or the group's (a member who
---joined the guild this session syncs through the group until they relog).
---@param channel string
---@param key any
---@return boolean
local function forMyGuild(channel, key)
    return (channel == "GUILD" or channel == "RAID" or channel == "PARTY") and type(key) == "string" and key ~= "none"
        and key == ns.Current.GuildKey()
end

---@param prefix string
---@param text string
---@param channel string
---@param sender string
function Live:OnCommReceived(prefix, text, channel, sender)
    if prefix ~= PREFIX or not ns.data then return end
    local kind, protocol, rest = text:match("^(%a);(%d+);(.*)$")
    if not kind then return end
    protocol = tonumber(protocol)
    -- The game echoes this player's own guild and group messages.
    if Ambiguate(sender, "none") == ns.Current.UnitName("player") then return end
    local guid = senderOf(sender)
    if guid == ns.Current.Player() then return end
    received[kind] = (received[kind] or 0) + 1
    if guid then
        noteVersion(guid, rest:match("^[^;]*"), protocol)
    elseif not (channel == "GUILD" and (kind == "S" or kind == "B" or kind == "G")) then
        -- Neither in the group nor in the guild list. A member who just joined may not be in the guild list yet: their
        -- sync messages still count, the guild's channel being the guild's, and need no character.
        ignored[sender] = true
        return
    end
    -- Past the version, the sender's public key, then the fields.
    local senderKey, fields
    if protocol == ns.Versions.PROTOCOL then senderKey, fields = rest:match("^[^;]*;(%x*);(.*)$") end
    if kind == "H" then
        -- Answered once for everyone asking together, unless sent from another channel (a whisper).
        local ask = rest:sub(-2) == ";1"
        if ask and (channel == "GUILD" or channel == "RAID" or channel == "PARTY") and not answering[channel] then
            answering[channel] = true
            C_Timer.After(ANSWER_DELAY_MIN + fastrandom(0, 100) / 100 * (ANSWER_DELAY_MAX - ANSWER_DELAY_MIN), function()
                answering[channel] = nil
                hello(channel, false)
            end)
        end
        return
    end
    if not fields then return end
    if kind == "E" then
        -- Live: from its author only. The guild's channel carries only that guild's entries.
        local guildKey, id, entry, chars = unpackPayload(fields)
        if type(guildKey) ~= "string" or guildKey == "none" or type(entry) ~= "table" or entry.author ~= guid then return end
        if channel == "GUILD" and guildKey ~= ns.Current.GuildKey() then return end
        enqueue(guildKey, { id }, { entry }, chars)
    elseif kind == "B" then
        local guildKey, ids, entries, chars = unpackPayload(fields)
        if not forMyGuild(channel, guildKey) or type(ids) ~= "table" then return end
        local now = GetTime()
        for _, id in ipairs(ids) do
            if type(id) == "string" then seenAt[id] = now end
        end
        -- More may follow: answers to this player's heads, or to another's.
        waitForAnswers(BATCH_WAIT)
        enqueue(guildKey, ids, entries, chars)
    elseif kind == "S" then
        local guildKey, heads, filterText, hashes = unpackPayload(fields)
        local filter = ns.Sync.Unpack(filterText, hashes)
        if not forMyGuild(channel, guildKey) or type(heads) ~= "table" or not filter then return end
        local guild = ns.Current.RealGuild()
        local list, behind = {}, false
        for _, id in ipairs(heads) do
            if type(id) == "string" then
                list[#list + 1] = id
                if not ns.Sandbox.Held(guild, id) and not (guild.rejected and guild.rejected[id]) then behind = true end
            end
        end
        answer(guildKey, ns.Sync.Lacks(guild, list, filter), channel, guid)
        -- They hold what this player doesn't: this player's heads, so that they send it.
        if behind and (not headsAt or GetTime() - headsAt >= HEADS_INTERVAL) then
            headsAt = GetTime()
            C_Timer.After(ANSWER_DELAY_MIN + fastrandom(0, 100) / 100 * (ANSWER_DELAY_MAX - ANSWER_DELAY_MIN), sendHeads)
        end
    elseif kind == "K" then
        -- Whispered: the game guarantees who sent it, and they ask for their own key.
        if channel == "WHISPER" and guid then ns.Endorsing.OnAsk(guid, sender, senderKey, unpackPayload(fields)) end
    elseif kind == "N" then
        if channel == "WHISPER" and guid then ns.Endorsing.OnEndorsement(guid, unpackPayload(fields)) end
    elseif kind == "W" then
        if channel == "WHISPER" and guid then ns.Witnessing.OnAsk(guid, senderKey, unpackPayload(fields)) end
    elseif kind == "V" then
        if channel == "WHISPER" and guid then ns.Witnessing.OnWitness(guid, unpackPayload(fields)) end
    elseif kind == "D" then
        if channel == "WHISPER" and guid then ns.Current.OnGroupGone(guid, unpackPayload(fields)) end
    elseif kind == "G" then
        local guildKey, ids = unpackPayload(fields)
        if not forMyGuild(channel, guildKey) or type(ids) ~= "table" then return end
        local guild, held = ns.Current.RealGuild(), {}
        for _, id in ipairs(ids) do
            local entry = type(id) == "string" and ns.Sandbox.Held(guild, id)
            if entry and ns.Ledger.Shareable(entry) then
                held[#held + 1] = id
            end
        end
        answer(guildKey, held, channel, guid)
    end
end

-- The guild this session said hello to and sent its heads to; nil before, or out of a guild.
---@type string?
local greeted
-- False until the login's delay is over.
local started = false
-- Whether the character was in a guild a few seconds after login.
local inGuildAtLogin = true

---Tells a player who joined their guild this session that its sync waits for a relog: in chat, and in the window until
---then.
local function tellRelog()
    local text = L["You joined %s: log out and back in so that Prorata syncs with your guild."]
        :format(GetGuildInfo("player") or ns.Current.GuildKey())
    ns.Print(text)
    ns.Main.SetNotice(text)
end

---Says hello to the guild played and sends this player's heads, once per guild: at login, on joining one, or when the
---game knows it at last.
---@return boolean done false while the game doesn't know the guild
local function greetGuild()
    local key = ns.Current.GuildKey()
    if not IsInGuild() or key == "none" then
        if guildChannelDown then ns.Main.SetNotice(nil) end
        greeted, guildChannelDown, groupHeadsSent = nil, false, false
        return false
    end
    if key == greeted then return true end
    greeted = key
    -- Out of a guild at login, in one now: joined this session. (Forever doesn't tell the player who joins; a character
    -- in its guild at login that leaves and comes back keeps the channel.)
    guildChannelDown = not inGuildAtLogin
    if guildChannelDown then tellRelog() end
    headsAt = nil
    hello("GUILD", true)
    sendHeads()
    return true
end

-- Whether greetGuild is being tried again.
local retrying = false

---Greets the guild, or tries again every few seconds for a while when the game doesn't know it yet: right after login
---or after joining, the game may not know the guild's ID for a few seconds (and on Forever, a new member sometimes isn't
---in their guild for the game until they log in again).
local function greetSoon()
    if greetGuild() or retrying then return end
    retrying = true
    local attempts = 0
    C_Timer.NewTicker(GUILD_RETRY, function(ticker)
        attempts = attempts + 1
        if greetGuild() or attempts >= GUILD_TRIES then
            retrying = false
            ticker:Cancel()
        end
    end)
end

---Starts listening; a few seconds after login, says hello to the guild and the group, and sends this player's heads.
---Joining a guild later greets it then (Live.GuildChanged).
function Live.Start()
    Live:RegisterComm(PREFIX)
    C_Timer.After(LOGIN_DELAY, function()
        started = true
        inGuildAtLogin = IsInGuild()
        askGroup()
        greetSoon()
    end)
end

---Whether this session greeted the guild played: said hello and sent its heads.
---@return boolean
function Live.Greeted()
    return greeted ~= nil and greeted == ns.Current.GuildKey()
end

---The player's guild may have changed: joined, left, or known at last. Greets a new one.
function Live.GuildChanged()
    if started then greetSoon() end
end

---Prints what sync knows, to find why it doesn't happen: the guild as the game shows it, the heads sent, the messages
---received, whether the game took the last guild message, the senders ignored.
function Live.Report()
    local key = ns.Current.GuildKey()
    if not IsInGuild() or key == "none" then
        ns.Print(L["Sync: the game doesn't show a guild yet."])
    else
        local heads = headsAt and L["sent %d s ago"]:format(GetTime() - headsAt) or L["not sent"]
        local function counts(by)
            local kinds = {}
            for _, kind in ipairs({ "H", "E", "S", "B", "G", "K", "N", "W", "V", "D" }) do
                if by[kind] then kinds[#kinds + 1] = ("%s %d"):format(kind, by[kind]) end
            end
            return kinds[1] and table.concat(kinds, ", ") or L["none"]
        end
        ns.Print(L["Sync with %s: heads %s; messages received: %s."]:format(key, heads, counts(received)))
        ns.Print(L["Messages sent: %s."]:format(counts(sentKinds)))
    end
    if guildChannelDown then tellRelog() end
    local sent = sendResults.GUILD
    if sent then
        local ago = GetTime() - sent.at
        ns.Print(sent.ok and L["Last message to the guild: sent %d s ago."]:format(ago)
            or L["Last message to the guild: refused by the game %d s ago."]:format(ago))
    end
    local whispered = sendResults.WHISPER
    if whispered then
        local ago = GetTime() - whispered.at
        ns.Print(whispered.ok and L["Last whisper, to %s: sent %d s ago."]:format(whisperedTo or "?", ago)
            or L["Last whisper, to %s: refused by the game %d s ago."]:format(whisperedTo or "?", ago))
    end
    local names = {}
    for name in pairs(ignored) do names[#names + 1] = name end
    if names[1] then
        table.sort(names)
        ns.Print(L["Messages ignored, their sender found neither in the group nor in the guild list: %s."]:format(
            table.concat(names, ", ")))
    end
end

---The group changed: asks the players who just came for their version, and, while the guild's channel is down (joined
---this session), sends this player's heads to a group they just joined.
function Live.GroupChanged()
    askGroup()
    if not groupChannel() then
        groupHeadsSent = false
    elseif guildChannelDown and not groupHeadsSent then
        sendHeads()
    end
end
