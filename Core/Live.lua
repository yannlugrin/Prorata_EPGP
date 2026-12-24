local _, ns = ...
---@cast ns Prorata.Namespace

---Live sending and sync: each entry this account signs goes out at once, to the guild, and to the group as well for a
---raid's entries (a session's, an award, a loot entry), so that every member online keeps the ledger up to date. At
---login, a player says hello and sends their ends, the last entries of what they hold whole (Sync); the others answer
---the hello with theirs. A player who sees ends they don't hold asks players who sent them, by whisper, for what comes
---after their own ends: one, or several sending a share each when much is missing; a player asked answers by whisper,
---or once on the guild's channel for several asking together.
---Players up to 0.4.0 send heads and a filter instead, and are answered so. Missing parents are asked for by ID once
---sync is quiet. Every entry received, live or by sync, counts at once; its signature is checked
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
--   T;2;0.5.0;<key>;<payload>    ends: the guild's key, the sender's ends, their sandboxes' ends (Sync.Ends), the
--                                entries they hold (Sync.Count); after a hello at login, and in answer to one
--   Q;2;0.5.0;<key>;<payload>    an ask, whispered to a player whose ends the sender doesn't hold: the guild's key, the
--                                sender's ends, their sandboxes' ends, entries before the ends (Sync.Landmarks); asked
--                                again after a lost batch, the IDs still missing (Sync.Gap), else nil; the entries the
--                                sender holds; for an answer shared between players, the share asked and the shares'
--                                count (Sync.Share), else nil
--   S;2;0.2.0;<key>;<payload>    heads, from players up to 0.4.0: the guild's key, the sender's heads, a Bloom filter of
--                                the IDs held and its hashes
--   B;2;0.2.0;<key>;<payload>    a batch answering an ask, heads or a GET: the guild's key, IDs, entries, the characters
--                                they name; an answer to asks ends with an empty batch whose fifth value is true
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
    if ns.Current.InRaid() then return "RAID" end
    if ns.Current.InGroup() then return "PARTY" end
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
---@param done fun(length: integer, parts: Prorata.PartsSent)? called once the whole message went to the game: its length
---in characters, and how its parts went
local function send(kind, fields, channel, priority, target, done)
    local text = ("%s;%d;%s;%s;%s"):format(kind, ns.Versions.PROTOCOL, ns.Version, ns.Keys.Public() or "", fields)
    sentKinds[kind] = (sentKinds[kind] or 0) + 1
    if target then whisperedTo = target end
    local callback = noteSent
    if done then
        -- Each part as the game takes it: when, and its result; a part refused (not 0) loses the whole message.
        ---@class Prorata.PartsSent
        ---@field count integer
        ---@field refused integer
        ---@field refusal any the last refusal's result
        ---@field after number[] seconds from the message's queuing to each part's going to the game
        local parts, queuedAt = { count = 0, refused = 0, after = {} }, GetTime()
        callback = function(arg, sent, total, result)
            noteSent(arg, sent, total, result)
            parts.count = parts.count + 1
            parts.after[parts.count] = GetTime() - queuedAt
            if result == false or (type(result) == "number" and result ~= 0) then
                parts.refused, parts.refusal = parts.refused + 1, result
            end
            if sent >= total then done(total, parts) end
        end
    end
    Live:SendCommMessage(PREFIX, text, channel, target, priority or "NORMAL", callback, channel)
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

---Tells the guild that this player, who left their raid's group, hands the raid over to that group's leader (Current):
---the guild, since they no longer know who leads the group.
---@param guildKey string
---@param session string
function Live.HandOver(guildKey, session)
    if IsInGuild() and guildKey == ns.Current.GuildKey() then send("O", packPayload(guildKey, session), "GUILD") end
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

---@type fun()
local syncStep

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
        if id and ns.Perf.Time("insert", ns.Ledger.Insert, guild, id, item.entry) then
            ns.Perf.Count("inserted")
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
        local resumed = debugprofilestop()
        local ok, err = coroutine.resume(inboxWorker)
        ns.Perf.Add("inbox", debugprofilestop() - resumed)
        if not ok then
            inboxWorker = nil
            geterrorhandler()(err)
        elseif coroutine.status(inboxWorker) == "dead" then
            inboxWorker = nil
        end
        if not inboxWorker and not inbox[1] then
            self:Hide()
            local any = next(touched) ~= nil
            for guild in pairs(touched) do ns.Perf.Time("settle", ns.Ledger.Settle, guild) end
            touched = {}
            if any then changedSoon() end
            ns.Perf.Time("sync", syncStep)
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
-- Seconds an entry seen in someone's batch isn't sent again in an answer to heads (players up to 0.4.0).
local SEEN_FOR = 15
-- Seconds before the next batch goes anyway, when the game never said the last one went out.
local BATCH_TIMEOUT = 60
-- The last version that sends heads and a filter, in place of its ends and asks.
local LAST_HEADS = "0.4.0"
-- Seconds an ask waits for its first batch, then between two batches (the game lets an add-on send about a message a
-- second, and a batch is about 10), before another player is asked; and how often it looks.
local ASK_WAIT, ASK_STALL, ASK_CHECK = 10, 30, 5
-- Times a player is asked again for entries still missing after their ask is over (a batch or the ask lost).
local GAP_TRIES = 2
-- An answer is shared between players holding the same entries (they sent the same ends), each sending a piece of it:
-- one player for each SHARE_SIZE entries lacking (about 20 s of sending each), MAX_SHARES at most.
local SHARE_SIZE, MAX_SHARES = 20, 10
-- Seconds the ends received are gathered before comparing them; at login, the hello's answers come within
-- ANSWER_DELAY_MAX.
local COMPARE_WAIT, HELLO_WAIT = 2, 5
-- Seconds an answer gathers the asks that come together, and at most from the first: one answer on the guild's channel
-- serves them all.
local GATHER_WAIT, GATHER_CAP = 2, 10
-- Seconds at most a player catching up holds back the ends a hello asked for.
local HOLD_CAP = 60
-- An answer starts this many seconds after its gathering ends.
local ANSWER_START = 0.2
-- Seconds without a batch before asking for missing entries by ID, and how often it looks meanwhile.
local QUIET_FOR, QUIET_CHECK = 15, 5
-- Seconds between two heads of this player, at least (to players up to 0.4.0).
local HEADS_INTERVAL = 30
-- Seconds before trying again what a boss fight held back.
local PAUSE_RETRY = 5
-- Seconds this player waits for answers after sending heads, and longer after each batch received: the History footer
-- says "Syncing" meanwhile.
local HEADS_WAIT, BATCH_WAIT = 8, 3
-- IDs taken from a list of ends at most.
local MAX_IDS = 2000

---Whether sync waits: during a boss fight. Live entries still go out. Retail has the function in C_InstanceEncounter,
---and keeps the global only as a deprecated alias.
---@return boolean
local function paused()
    local api = C_InstanceEncounter
    if api and api.IsEncounterInProgress then return api.IsEncounterInProgress() == true end
    return false
end

---@class Prorata.Outgoing
---@field key string the guild's
---@field ids table<string, true> the entries to send
---@field askers table<string, true> the players who asked, by GUID: their rosters go first
---@field channel string
---@field target string? a whisper's: the player's name
---@field last boolean? an answer to asks: it ends with an empty batch marked last, so that they know it's complete

---@type table<string, Prorata.Outgoing> by destination: a channel, or "W:" and a player's name
local toSend = {}
---@type table<string, true> by destination: an answer is going out, a batch at a time
local sendScheduled = {}
---@type table<string, integer> by destination: the batch going out, so that only its own end sends the next
local sending = {}
local batchCount = 0
---@type table<string, number> by entry ID: when it was last seen in a batch, anyone's (GetTime)
local seenAt = {}
---@type table<string, integer> by entry ID: the GETs sent for it
local tries = {}
local getScheduled = false
-- Whether requestMissing waits for sync to be quiet.
local quietWait = false
---@type number? when this player last sent heads, to players up to 0.4.0 (GetTime)
local headsAt
---@type number? when this player last sent their ends (GetTime)
local endsAt
---@type table<string, integer> by message type: the messages received this session (/prorata sync)
local received = {}
---@type table<string, true> by sender: the senders whose messages were ignored, found neither in the group nor in the
---guild list (/prorata sync)
local ignored = {}
-- When the wait for answers ends (GetTime).
local waitingUntil = 0
-- When the last batch bringing entries this player didn't hold came (GetTime): other players' syncs don't count.
local lastBatchAt = 0

---@class Prorata.KnownEnds
---@field name string the player's, to whisper them
---@field ends string[] the ledger's
---@field sandbox string[] the sandboxes'
---@field count integer? the entries they hold (Sync.Count)

---@type table<string, Prorata.KnownEnds> by GUID: the ends each player sent last
local endsOf = {}
---@type table<string, Prorata.KnownEnds> by GUID: the ends a player was asked for, not to ask again for them: they didn't
---answer, or answered and their ends still aren't held (an entry this player can't take)
local tried = {}
---@class Prorata.Ask
---@field guid string
---@field name string
---@field token integer
---@field lastAt number when the ask went out whole, or their last part came (GetTime)
---@field sent boolean whether the game took the whole ask: the wait for an answer starts then (asks to several players
---go one after the other, a part a second once the game's allowance is spent)
---@field got boolean whether a batch of theirs came
---@field ends Prorata.KnownEnds the ends asked for

---@type table<string, Prorata.Ask> by GUID: the players this one asks, together, each for a share of one answer
local asking = {}
---@type { sig: string, gap: boolean, finished: boolean }? the players asked together: the ends they sent, whether for a
---gap, and whether one of them answered to the end
local round
local askCount = 0
---@type table<string, true> by GUID: the players who sent an answer of theirs to the end, this session
local finished = {}
---@type table<string, true> by GUID: the players an ask of this player's is over with, this session: they answered to
---the end, stopped or never answered (a batch or the ask lost on the way); asked again for what's still missing
local answered = {}
---@type table<string, integer> by GUID: how often each was asked again for missing entries, this session
local gapAsks = {}
-- A catch-up: from the first player asked until nobody is left to ask; the new entries received meanwhile.
---@type { received: integer }?
local catchUp
local compareScheduled = false
---@type table<string, true> by channel: ends a hello asked for, held back while catching up
local endsOwed = {}
---@type table<string, { name: string, ends: string[], sandbox: string[], landmarks: string[], missing: string[] }> by
---GUID: the asks gathering; missing, an ask again for what a lost batch held
local gathering = {}
---@type number? when the gathering's answer goes, and when its first ask came (GetTime)
local gatherDue, gatherStarted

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

---Whether a player's Prorata sends heads and a filter in place of its ends and asks: a release up to 0.4.0, or a player
---not heard yet. A build without a version (a development one) is newer.
---@param guid string?
---@return boolean
local function sendsHeads(guid)
    local known = guid and ns.Versions.Of(guid)
    if not known then return true end
    return ns.Versions.Parse(known.version) ~= nil and not ns.Versions.IsNewer(known.version, LAST_HEADS)
end

---A character's name for the sync log (Perf); its GUID when unknown.
---@param guid string
---@return string
local function nameOf(guid)
    local character = ns.Current.GuildKey() ~= "none" and ns.Current.RealGuild().characters[guid]
    return character and character.name or guid
end

---The IDs of a list a message carried: strings only, MAX_IDS at most.
---@param list any
---@return string[]
local function idList(list)
    local ids = {}
    for _, id in ipairs(type(list) == "table" and list or {}) do
        if type(id) == "string" and #ids < MAX_IDS then ids[#ids + 1] = id end
    end
    return ids
end

---Sends the next batch of the entries waiting for a destination, the guild's chain first, then the rosters of the
---players who asked (Sync.SendOrder); never those not signed yet (they go out live once signed). An answer to heads
---(players up to 0.4.0) drops what someone else just sent. The next batch is packed once this one went out. An answer to
---asks ends with an empty batch marked last.
---@param dest string
local function flush(dest)
    if paused() then
        C_Timer.After(PAUSE_RETRY, function() flush(dest) end)
        return
    end
    local start = debugprofilestop()
    local wanted = toSend[dest]
    local guild = wanted and ns.data.guilds[wanted.key]
    local now, ids, entries = GetTime(), {}, {}
    if wanted and guild then
        for _, id in ipairs(ns.Sync.SendOrder(guild, wanted.askers)) do
            if #ids >= BATCH_SIZE then break end
            if wanted.ids[id] then
                wanted.ids[id] = nil
                local entry = ns.Sandbox.Held(guild, id)
                if ns.Ledger.Shareable(entry) and (wanted.last or not (seenAt[id] and now - seenAt[id] < SEEN_FOR)) then
                    seenAt[id] = now
                    ids[#ids + 1] = id
                    entries[#entries + 1] = entry
                end
            end
        end
    end
    if not wanted or not ids[1] then
        toSend[dest] = nil
        sendScheduled[dest] = nil
        if wanted and wanted.last then
            send("B", packPayload(wanted.key, {}, {}, nil, true), wanted.channel, "BULK", wanted.target)
            ns.Perf.Log(("answer done, to %s"):format(wanted.target or wanted.channel))
        end
        ns.Perf.Add("pack", debugprofilestop() - start)
        changedSoon()
        return
    end
    batchCount = batchCount + 1
    local token = batchCount
    sending[dest] = token
    local function continue()
        if sending[dest] ~= token then return end
        sending[dest] = nil
        flush(dest)
    end
    send("B", packPayload(wanted.key, ids, entries, charactersOf(guild, entries)), wanted.channel, "BULK", wanted.target,
        function(length, parts)
            if ns.Perf.Enabled() then
                local times = {}
                for i, after in ipairs(parts.after) do times[i] = ("%.1f"):format(after) end
                ns.Perf.Log(("batch of %d went out%s: %d chars, %d parts, at +%s s%s"):format(#ids,
                    wanted.target and (" to " .. wanted.target) or (" on " .. wanted.channel), length, parts.count,
                    table.concat(times, ","), parts.refused > 0
                    and (", %d refused by the game (result %s)"):format(parts.refused, tostring(parts.refusal)) or ""))
            end
            C_Timer.After(0, continue)
        end)
    C_Timer.After(BATCH_TIMEOUT, continue)
    changedSoon()
    ns.Perf.Add("pack", debugprofilestop() - start)
end

---Adds entries to what goes to a destination, a batch at a time after a delay.
---@param dest string
---@param channel string
---@param target string? a whisper's: the player's name
---@param key string the guild's
---@param ids table<string, true>
---@param askers table<string, true> by GUID
---@param last boolean an answer to asks
---@param delay number seconds
local function queue(dest, channel, target, key, ids, askers, last, delay)
    local wanted = toSend[dest]
    if not wanted or wanted.key ~= key then
        wanted = { key = key, ids = {}, askers = {}, channel = channel, target = target }
        toSend[dest] = wanted
    end
    for id in pairs(ids) do wanted.ids[id] = true end
    for guid in pairs(askers) do wanted.askers[guid] = true end
    if last then wanted.last = true end
    if sendScheduled[dest] then return end
    sendScheduled[dest] = true
    C_Timer.After(delay, function() flush(dest) end)
end

---Sends entries on the channel heads or a GET came on, after a random delay, so that the answers of several players
---spread out and each drops what another sent meanwhile.
---@param key string the guild's
---@param ids string[]
---@param channel string
---@param asker string? the GUID of the player who asked
local function answer(key, ids, channel, asker)
    if not ids[1] then return end
    local set = {}
    for _, id in ipairs(ids) do set[id] = true end
    queue(channel, channel, nil, key, set, asker and { [asker] = true } or {}, false,
        ANSWER_DELAY_MIN + fastrandom(0, 100) / 100 * (ANSWER_DELAY_MAX - ANSWER_DELAY_MIN))
end

---Sends this player's ends on a channel: the last entries of what they hold whole (Sync.Ends). Who holds an entry past
---them asks this player for nothing; who doesn't hold one of them asks this player.
---@param channel string
local function sendEnds(channel)
    local key = ns.Current.GuildKey()
    if not IsInGuild() or key == "none" then return end
    local guild = ns.Current.RealGuild()
    local ends, sandbox = ns.Perf.Time("ends", ns.Sync.Ends, guild)
    endsAt = GetTime()
    send("T", packPayload(key, ends, sandbox, ns.Sync.Count(guild)), channel)
    ns.Perf.Log(("ends sent on %s: %d"):format(channel, #ends + #sandbox))
end

---Sends this player's heads and a filter of the IDs held, on the sync channel: players up to 0.4.0 answer with what the
---filter surely lacks. Sent when only such players answered the hello, when their heads show what this player lacks,
---and through the group while the guild's channel is down.
local function sendHeads()
    local channel = syncChannel()
    if not IsInGuild() or ns.Current.GuildKey() == "none" or not channel then return end
    if paused() then
        C_Timer.After(PAUSE_RETRY, sendHeads)
        return
    end
    local start = debugprofilestop()
    local guild = ns.Current.RealGuild()
    local filter = ns.Sync.Filter(guild)
    headsAt = GetTime()
    local heads = ns.Ledger.Heads(guild)
    for _, id in ipairs(ns.Sandbox.Heads(guild)) do heads[#heads + 1] = id end
    send("S", packPayload(ns.Current.GuildKey(), heads, ns.Sync.Pack(filter), filter.hashes), channel, "BULK")
    ns.Perf.Add("heads", debugprofilestop() - start)
    ns.Perf.Log(("heads sent on %s, for players up to %s"):format(channel, LAST_HEADS))
    if channel ~= "GUILD" then groupHeadsSent = true end
    waitForAnswers(HEADS_WAIT)
end

---Whether sync is quiet: nothing asked, no batch for QUIET_FOR seconds, nothing in the inbox.
---@return boolean
local function quiet()
    return not inbox[1] and not next(asking) and not compareScheduled and GetTime() - lastBatchAt >= QUIET_FOR
end

---Asks for the parents the guild's entries name and it doesn't hold, a few times each, on the sync channel. Only once
---sync is quiet: during a catch-up, a parent comes with what follows.
function requestMissing()
    if getScheduled or not IsInGuild() then return end
    local key = ns.Current.GuildKey()
    local guild = ns.data.guilds[key]
    if key == "none" or not guild then return end
    local function wanted()
        local list = {}
        for _, id in ipairs(ns.Ledger.Missing(guild, ns.Sandbox.Mode())) do
            if (tries[id] or 0) < GET_TRIES then list[#list + 1] = id end
        end
        return list
    end
    if not wanted()[1] then return end
    if not quiet() then
        if not quietWait then
            quietWait = true
            C_Timer.After(QUIET_CHECK, function()
                quietWait = false
                requestMissing()
            end)
        end
        return
    end
    getScheduled = true
    changedSoon()
    C_Timer.After(GET_DELAY, function()
        local channel = syncChannel()
        if paused() or not channel then
            getScheduled = false
            if paused() then C_Timer.After(PAUSE_RETRY, requestMissing) end
            return
        end
        if not quiet() then
            getScheduled = false
            return requestMissing()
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
        ns.Perf.Log(("asked by ID for %d"):format(#list))
        -- Again for what doesn't come.
        C_Timer.After(GET_RETRY, function()
            getScheduled = false
            requestMissing()
            changedSoon()
        end)
    end)
end

local compare

---Players sending the same ends hold the same entries.
---@param known Prorata.KnownEnds
---@return string
local function sigOf(known)
    return table.concat(known.ends, ",") .. "|" .. table.concat(known.sandbox, ",")
end

---A number from this player's GUID and another's. Sorted by it, the players of a group come in an order of this
---player's own, always the same: players asking together mostly ask different players.
---@param guid string
---@return integer
local function rank(guid)
    local text, hash = (ns.Current.Player() or "") .. guid, 5381
    for i = 1, #text do hash = (hash * 33 + text:byte(i)) % 4294967296 end
    return hash
end

---An ask is over: the player answered to the end, stopped, or never answered. Once every player asked together is done,
---the others of their group, holding the same, aren't asked for it, unless none of them answered to the end.
---@param guid string
local function endAsk(guid)
    asking[guid] = nil
    if next(asking) or not round then return end
    local over = round
    round = nil
    if over.gap or not over.finished then return end
    for other, known in pairs(endsOf) do
        if sigOf(known) == over.sig then tried[other] = known end
    end
end

---Watches an ask: once it went out, without a first batch within ASK_WAIT seconds, or a next part within ASK_STALL, the
---player is passed over. An ask the game never says it took counts as gone after BATCH_TIMEOUT.
---@param guid string
---@param token integer
local function watch(guid, token)
    C_Timer.After(ASK_CHECK, function()
        local current = asking[guid]
        if not current or current.token ~= token then return end
        local waited = GetTime() - current.lastAt
        if not current.sent and waited < BATCH_TIMEOUT then return watch(guid, token) end
        if waited >= (current.got and ASK_STALL or ASK_WAIT) then
            tried[guid] = current.ends
            answered[guid] = true
            ns.Perf.Log(("no answer from %s (%s)"):format(current.name, current.got and "stopped" or "never answered"))
            endAsk(guid)
            compare()
        else
            watch(guid, token)
        end
    end)
end

---Asks players, by whisper, for what comes after this player's ends: they sent ends this player doesn't hold, the same
---ones. The ask carries entries before the ends too (Sync.Landmarks), which place them when the player doesn't hold
---them. Several players asked each send a share of the answer (Sync.Share).
---@param guids string[]
---@param gap string[]? what's still missing after an answer (Sync.Gap)
local function ask(guids, gap)
    local key, guild = ns.Current.GuildKey(), ns.Current.RealGuild()
    local ends, sandbox = ns.Perf.Time("ends", ns.Sync.Ends, guild)
    local landmarks = ns.Perf.Time("landmarks", ns.Sync.Landmarks, guild, ends)
    local count, shares = ns.Sync.Count(guild), #guids
    if not catchUp then
        catchUp = { received = 0 }
        ns.Changed()
    end
    for share, guid in ipairs(guids) do
        local known = endsOf[guid]
        askCount = askCount + 1
        local token = askCount
        asking[guid] = { guid = guid, name = known.name, token = token, lastAt = GetTime(), sent = false, got = false,
            ends = known }
        send("Q", packPayload(key, ends, sandbox, landmarks, gap, count, shares > 1 and share or nil,
            shares > 1 and shares or nil), "WHISPER", nil, known.name, function()
                local current = asking[guid]
                if current and current.token == token and not current.got then
                    current.lastAt, current.sent = GetTime(), true
                end
            end)
        ns.Perf.Log(("asked %s%s%s"):format(known.name, gap and (" again, for %d missing"):format(#gap) or "",
            shares > 1 and (", share %d of %d"):format(share, shares) or ""))
        watch(guid, token)
    end
    waitForAnswers(ASK_WAIT)
end

---Asks players of a group together: one for each SHARE_SIZE entries this player lacks (the entries they hold less those
---held here), MAX_SHARES at most, as many as the group has; in this player's order of them (rank), for a gap those who
---answered to the end first.
---@param group { sig: string, guids: string[] }
---@param gap string[]?
local function askPlayers(group, gap)
    local guids, ranks = group.guids, {}
    for _, guid in ipairs(guids) do ranks[guid] = rank(guid) end
    table.sort(guids, function(a, b)
        if gap and (finished[a] or false) ~= (finished[b] or false) then return finished[a] == true end
        if ranks[a] ~= ranks[b] then return ranks[a] < ranks[b] end
        return a < b
    end)
    local count = endsOf[guids[1]].count
    local lacking = type(count) == "number" and count - ns.Sync.Count(ns.Current.RealGuild()) or 0
    local chosen = {}
    for i = 1, math.max(1, math.min(#guids, MAX_SHARES, math.ceil(lacking / SHARE_SIZE))) do
        chosen[i] = guids[i]
        if gap then gapAsks[guids[i]] = (gapAsks[guids[i]] or 0) + 1 end
    end
    round = { sig = group.sig, gap = gap ~= nil, finished = false }
    ask(chosen, gap)
end

---The group of the most players, the same ends sorting it out among as many.
---@param groups table<string, { sig: string, guids: string[] }>
---@return { sig: string, guids: string[] }?
local function biggest(groups)
    local best
    for _, group in pairs(groups) do
        if group.guids[1] and (not best or #group.guids > #best.guids
            or (#group.guids == #best.guids and group.sig < best.sig)) then
            best = group
        end
    end
    return best
end

---Compares the ends the others sent with what this player holds, once the inbox is empty: asks the players whose ends it
---doesn't hold all, among the players who sent the same ends the most of them, as those hold the same entries. Each
---answer comes in before the next comparison, so the next players asked send only what's still missing. With nobody
---left to ask, this player caught up: the ends a hello asked for go, then the missing parents are asked for.
function compare()
    compareScheduled = false
    if next(asking) or inbox[1] or not IsInGuild() or ns.Current.GuildKey() == "none" then return end
    if paused() then
        compareScheduled = true
        C_Timer.After(PAUSE_RETRY, compare)
        return
    end
    local guild = ns.Current.RealGuild()
    local groups = {}
    for guid, known in pairs(endsOf) do
        if tried[guid] ~= known and ns.Sync.Unknown(guild, known.ends) + ns.Sync.Unknown(guild, known.sandbox) > 0 then
            local sig = sigOf(known)
            groups[sig] = groups[sig] or { sig = sig, guids = {} }
            table.insert(groups[sig].guids, guid)
        end
    end
    local best = biggest(groups)
    if best then return askPlayers(best) end
    -- Entries still missing once the players asked are done, a batch lost on the way: parents named and not held, or
    -- ends of a player asked still not held (their last batch, or the ask, lost). Players asked are asked again for
    -- those, and send the missing piece only (Sync.Gap).
    local missing, gaps = ns.Ledger.Missing(guild), {}
    for guid in pairs(answered) do
        local known = endsOf[guid]
        if known and (gapAsks[guid] or 0) < GAP_TRIES then
            local sig = sigOf(known)
            local group = gaps[sig]
            if not group then
                local gap = {}
                for _, id in ipairs(missing) do gap[#gap + 1] = id end
                for _, list in ipairs({ known.ends, known.sandbox }) do
                    for _, id in ipairs(list) do
                        if not ns.Sandbox.Held(guild, id) and not (guild.rejected and guild.rejected[id]) then
                            gap[#gap + 1] = id
                        end
                    end
                end
                group = { sig = sig, guids = {}, gap = gap }
                gaps[sig] = group
            end
            if group.gap[1] then table.insert(group.guids, guid) end
        end
    end
    local bestGap = biggest(gaps) --[[@as { sig: string, guids: string[], gap: string[] }?]]
    if bestGap then
        local gap = {}
        for i = 1, math.min(#bestGap.gap, MAX_IDS) do gap[i] = bestGap.gap[i] end
        return askPlayers(bestGap, gap)
    end
    if catchUp then
        catchUp = nil
        ns.Changed()
    end
    for channel in pairs(endsOwed) do
        endsOwed[channel] = nil
        sendEnds(channel)
    end
    requestMissing()
end

---Compares in a few seconds, the ends arriving together taken at once.
---@param delay number
local function compareSoon(delay)
    if compareScheduled or next(asking) then return end
    compareScheduled = true
    C_Timer.After(delay, compare)
end

---What follows an answer or a batch: compares again, unless players are still being asked.
function syncStep()
    if not next(asking) then compare() end
end

---At login, once the hello's answers came: compares the ends they sent. When nobody sent any while a player up to 0.4.0
---is online, sends heads and a filter, which those answer.
local function firstCompare()
    compareScheduled = false
    if next(endsOf) == nil then
        local me = ns.Current.Player()
        for _, member in ipairs(ns.Current.GuildMembers()) do
            if member.online and member.guid ~= me and ns.Versions.Of(member.guid) and sendsHeads(member.guid) then
                sendHeads()
                break
            end
        end
    end
    compare()
end

---Answers the asks gathered: what comes after each one's ends (Sync.After), by whisper to a single player, or once on
---the sync channel for several, each taking what's new for them.
local function answerAsks()
    if not gatherDue or GetTime() < gatherDue - 0.05 then return end
    local asks = gathering
    gathering, gatherDue, gatherStarted = {}, nil, nil
    local key = ns.Current.GuildKey()
    if not IsInGuild() or key == "none" then return end
    local guild = ns.Current.RealGuild()
    local lacks, count = {}, 0
    for guid, asked in pairs(asks) do
        lacks[guid] = ns.Perf.Time("after", ns.Sync.After, guild, asked.ends, asked.sandbox, asked.landmarks)
        if asked.missing[1] then lacks[guid] = ns.Sync.Gap(guild, lacks[guid], asked.missing) end
        count = count + 1
    end
    local channel = syncChannel()
    if count > 1 and channel then
        local ids, askers, n = {}, {}, 0
        for guid, list in pairs(lacks) do
            askers[guid] = true
            for id in pairs(list) do
                if not ids[id] then n = n + 1 end
                ids[id] = true
            end
        end
        queue(channel, channel, nil, key, ids, askers, true, ANSWER_START)
        ns.Perf.Log(("answering %d players on %s: %d entries"):format(count, channel, n))
        return
    end
    for guid, list in pairs(lacks) do
        local name, n = asks[guid].name, 0
        for _ in pairs(list) do n = n + 1 end
        queue("W:" .. name, "WHISPER", name, key, list, { [guid] = true }, true, ANSWER_START)
        ns.Perf.Log(("answering %s: %d entries"):format(name, n))
    end
end

---Takes an ask in, answered with the others coming together.
---@param guid string
---@param asked { name: string, ends: string[], sandbox: string[], landmarks: string[], missing: string[] }
local function gatherAsk(guid, asked)
    gathering[guid] = asked
    local now = GetTime()
    gatherStarted = gatherStarted or now
    gatherDue = math.min(now + GATHER_WAIT, gatherStarted + GATHER_CAP)
    C_Timer.After(gatherDue - now, answerAsks)
end

---Answers a share of an ask several players answer together (Sync.Share), by whisper, apart from the asks gathering:
---each player who asks has a list of their own to cut.
---@param guid string
---@param asked { name: string, ends: string[], sandbox: string[], landmarks: string[], missing: string[] }
---@param share integer
---@param shares integer
local function answerShare(guid, asked, share, shares)
    local key = ns.Current.GuildKey()
    if not IsInGuild() or key == "none" then return end
    local guild = ns.Current.RealGuild()
    local lacks = ns.Perf.Time("after", ns.Sync.After, guild, asked.ends, asked.sandbox, asked.landmarks)
    if asked.missing[1] then lacks = ns.Sync.Gap(guild, lacks, asked.missing) end
    local ids, total = ns.Perf.Time("share", ns.Sync.Share, guild, lacks, guid, share, shares)
    local n = 0
    for _ in pairs(ids) do n = n + 1 end
    queue("W:" .. asked.name, "WHISPER", asked.name, key, ids, { [guid] = true }, true, ANSWER_START)
    ns.Perf.Log(("answering %s: share %d of %d, %d of %d entries"):format(asked.name, share, shares, n, total))
end

---Whether sync is going on: waiting for answers, asking a player, receiving entries, asking for some by ID, or sending
---some.
---@return boolean
function Live.Syncing()
    return GetTime() < waitingUntil or next(asking) ~= nil or inbox[1] ~= nil or getScheduled
        or next(sendScheduled) ~= nil
end

---What the History footer says of sync: "Syncing" while waiting for answers, receiving entries, or sending them; else
---the entries missing; nil when nothing is going on and nothing is missing.
---@param guild Prorata.Guild
---@return string?
function Live.SyncStatus(guild)
    if Live.Syncing() then return L["Syncing"] end
    local missing = #ns.Ledger.Missing(guild, ns.Sandbox.Mode())
    if missing > 0 then return L["%d entries missing"]:format(missing) end
end

---While catching up (from the first player asked until nobody is left to ask): the new entries received so far.
---@return integer?
function Live.CatchingUp()
    return catchUp and catchUp.received
end

-- Receiving -------------------------------------------------------------------------------------

---A sync message for the guild's ledger: for the guild played, on the guild's channel or the group's (a member who
---joined the guild this session syncs through the group until they relog), or whispered (an answer to an ask).
---@param channel string
---@param key any
---@return boolean
local function forMyGuild(channel, key)
    return (channel == "GUILD" or channel == "RAID" or channel == "PARTY" or channel == "WHISPER") and type(key) == "string"
        and key ~= "none" and key == ns.Current.GuildKey()
end

---@param prefix string
---@param text string
---@param channel string
---@param sender string
local function receive(prefix, text, channel, sender)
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
        local asks = rest:sub(-2) == ";1"
        if asks and (channel == "GUILD" or channel == "RAID" or channel == "PARTY") and not answering[channel] then
            answering[channel] = true
            C_Timer.After(ANSWER_DELAY_MIN + fastrandom(0, 100) / 100 * (ANSWER_DELAY_MAX - ANSWER_DELAY_MIN), function()
                answering[channel] = nil
                hello(channel, false)
                -- On the sync channel, the ends too: held back while catching up, so that they're complete.
                if channel ~= syncChannel() then return end
                if not next(asking) and not compareScheduled and not inbox[1] then return sendEnds(channel) end
                if endsOwed[channel] then return end
                endsOwed[channel] = true
                C_Timer.After(HOLD_CAP, function()
                    if not endsOwed[channel] then return end
                    endsOwed[channel] = nil
                    sendEnds(channel)
                end)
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
        local guildKey, ids, entries, chars, last = unpackPayload(fields)
        if not forMyGuild(channel, guildKey) or type(ids) ~= "table" then return end
        local now = GetTime()
        for _, id in ipairs(ids) do
            if type(id) == "string" then seenAt[id] = now end
        end
        local fresh = 0
        local held = ns.data.guilds[guildKey]
        for _, id in ipairs(ids) do
            if type(id) == "string" and not (held and ns.Sandbox.Held(held, id)) then fresh = fresh + 1 end
        end
        -- From the player asked: they still answer, or they're done.
        if fresh > 0 then lastBatchAt = now end
        local current = guid and asking[guid]
        local asked = current ~= nil
        if current then
            current.lastAt, current.got = now, true
            if catchUp then catchUp.received = catchUp.received + fresh end
            if last == true then
                tried[current.guid] = current.ends
                answered[current.guid], finished[current.guid] = true, true
                if round then round.finished = true end
                endAsk(current.guid)
            end
        end
        ns.Perf.Count("batchEntries", #ids)
        ns.Perf.Count("batchNew", fresh)
        ns.Perf.Log(("batch from %s%s: %d, %d new%s"):format(guid and nameOf(guid) or sender, asked and " (asked)" or "",
            #ids, fresh, last == true and ", last" or ""))
        waitForAnswers(next(asking) and ASK_STALL or BATCH_WAIT)
        enqueue(guildKey, ids, entries, chars)
        if asked and last == true and not inbox[1] then syncStep() end
    elseif kind == "T" then
        local guildKey, ends, sandbox, count = unpackPayload(fields)
        if channel == "WHISPER" or not guid or not forMyGuild(channel, guildKey) or type(ends) ~= "table" then return end
        local known = { name = sender, ends = idList(ends), sandbox = idList(sandbox),
            count = type(count) == "number" and count or nil }
        endsOf[guid] = known
        local guild = ns.Current.RealGuild()
        local unknown = ns.Sync.Unknown(guild, known.ends) + ns.Sync.Unknown(guild, known.sandbox)
        ns.Perf.Log(("ends from %s: %d not held here"):format(nameOf(guid), unknown))
        if unknown > 0 then compareSoon(COMPARE_WAIT) end
    elseif kind == "Q" then
        local guildKey, ends, sandbox, landmarks, missing, count, share, shares = unpackPayload(fields)
        if channel ~= "WHISPER" or not guid or not forMyGuild(channel, guildKey) or type(ends) ~= "table" then return end
        local known = { name = sender, ends = idList(ends), sandbox = idList(sandbox),
            count = type(count) == "number" and count or nil }
        endsOf[guid] = known
        local guild = ns.Current.RealGuild()
        local unknown = ns.Sync.Unknown(guild, known.ends) + ns.Sync.Unknown(guild, known.sandbox)
        missing = idList(missing)
        local shared = type(shares) == "number" and type(share) == "number" and shares > 1 and shares <= MAX_SHARES
            and share >= 1 and share <= shares and share % 1 == 0 and shares % 1 == 0
        ns.Perf.Log(("asked by %s%s%s%s"):format(nameOf(guid),
            unknown > 0 and (", %d of their ends not held here"):format(unknown) or "",
            missing[1] and (", again for %d missing"):format(#missing) or "",
            shared and (", share %d of %d"):format(share, shares) or ""))
        local asked = { name = sender, ends = known.ends, sandbox = known.sandbox, landmarks = idList(landmarks),
            missing = missing }
        if shared then answerShare(guid, asked, share, shares) else gatherAsk(guid, asked) end
        -- They hold what this player doesn't: asked in turn.
        if unknown > 0 then compareSoon(COMPARE_WAIT) end
    elseif kind == "S" then
        -- Heads and a filter: from a player up to 0.4.0, or through the group (a player who joined the guild this
        -- session). Newer players send their ends and ask.
        local guildKey, heads, filterText, hashes = unpackPayload(fields)
        local filter = ns.Sync.Unpack(filterText, hashes)
        if not forMyGuild(channel, guildKey) or channel == "WHISPER" or type(heads) ~= "table" or not filter then return end
        if channel == "GUILD" and not sendsHeads(guid) then return end
        local guild = ns.Current.RealGuild()
        local list, behind = {}, false
        for _, id in ipairs(heads) do
            if type(id) == "string" then
                list[#list + 1] = id
                if not ns.Sandbox.Held(guild, id) and not (guild.rejected and guild.rejected[id]) then behind = true end
            end
        end
        local lacks = ns.Perf.Time("lacks", ns.Sync.Lacks, guild, list, filter)
        answer(guildKey, lacks, channel, guid)
        ns.Perf.Log(("heads from %s: %d to send"):format(guid and nameOf(guid) or sender, #lacks))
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
    elseif kind == "O" then
        if channel == "GUILD" and guid then ns.Current.OnHandOver(guid, unpackPayload(fields)) end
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

---Receives a message, its cost measured by kind (Perf).
---@param prefix string
---@param text string
---@param channel string
---@param sender string
function Live:OnCommReceived(prefix, text, channel, sender)
    local start = debugprofilestop()
    receive(prefix, text, channel, sender)
    if prefix ~= PREFIX then return end
    local kind = text:match("^(%a);") or "?"
    ns.Perf.Add("recv" .. kind, debugprofilestop() - start)
    ns.Perf.Count("bytes" .. kind, #text)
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
    headsAt, endsAt, endsOf, tried, catchUp, answered, gapAsks = nil, nil, {}, {}, nil, {}, {}
    asking, round, finished = {}, nil, {}
    hello("GUILD", true)
    if guildChannelDown then
        C_Timer.After(HELLO_WAIT, sendHeads)
        return true
    end
    sendEnds("GUILD")
    -- Once the others' hellos came, with their ends.
    compareScheduled = true
    C_Timer.After(HELLO_WAIT, firstCompare)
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

-- The parts of messages as the game hands them over, before AceComm puts them together. AceComm marks a message's first
-- part \001, the next ones \002, its last \003; a message in one part has no mark. A part of a batch from the player
-- asked shows they still answer: the wait for their answer starts again (a batch takes a part a second, or slower when
-- other add-ons send too, often longer than ASK_WAIT). Diagnostics: whispered messages' parts, to tell a message whose
-- parts never came from one lost while being put together.
---@type table<string, string> by sender: the kind of the message whose parts are coming
local kindFrom = {}
---@type table<string, { parts: integer, chars: integer, at: number, kind: string }> by sender: the message being received
local partsFrom = {}
local partsFrame = CreateFrame("Frame")
partsFrame:SetScript("OnEvent", function(_, _, prefix, text, channel, sender)
    if prefix ~= PREFIX or type(text) ~= "string" then return end
    local mark, now = text:byte(1), GetTime()
    local kind
    if mark == 1 then
        kind = text:sub(2, 2)
        kindFrom[sender] = kind
    elseif mark == 2 or mark == 3 then
        kind = kindFrom[sender]
        if mark == 3 then kindFrom[sender] = nil end
    else
        kind = text:sub(1, 1)
    end
    if kind == "B" then
        for _, current in pairs(asking) do
            if sender == current.name then current.lastAt = now end
        end
    end
    if channel ~= "WHISPER" or not ns.Perf.Enabled() then return end
    local open = partsFrom[sender]
    ns.Perf.Count("whisperParts")
    if mark == 1 then
        if open then
            ns.Perf.Log(("parts from %s: a new message began before the last one ended (%s, %d parts came)"):format(
                sender, open.kind, open.parts))
        end
        partsFrom[sender] = { parts = 1, chars = #text, at = now, kind = text:sub(2, 2) }
    elseif mark == 2 or mark == 3 then
        if not open then
            ns.Perf.Log(("parts from %s: a %s part without its message's first"):format(sender,
                mark == 2 and "middle" or "last"))
            return
        end
        open.parts, open.chars = open.parts + 1, open.chars + #text
        if mark == 3 then
            partsFrom[sender] = nil
            ns.Perf.Log(("parts from %s: %s whole, %d parts, %d chars, in %.1f s"):format(sender, open.kind, open.parts,
                open.chars, now - open.at))
        end
    end
end)
partsFrame:RegisterEvent("CHAT_MSG_ADDON")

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
        local at = endsAt or headsAt
        local heads = at and L["sent %d s ago"]:format(GetTime() - at) or L["not sent"]
        local function counts(by)
            local kinds = {}
            for _, kind in ipairs({ "H", "T", "Q", "E", "S", "B", "G", "K", "N", "W", "V", "D", "O" }) do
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
