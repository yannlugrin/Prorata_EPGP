local _, ns = ...
---@cast ns Prorata.Namespace

---Live sending: each entry this account signs goes out at once, to the guild, and to the group as well for a raid's
---entries (a session's, an award, a loot entry), so that every member online keeps the ledger up to date. Every message
---carries the sender's add-on version; a hello asks the others for theirs, at login and when the group changes.
---Catching up on what was written while offline is sync's (not built yet).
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

-- Message text: "<type>;<protocol>;<version>;<fields>".
--   H;1;0.2.0;1            a hello; the last field asks for the others' hellos (1) or not (0)
--   E;1;0.2.0;<payload>    an entry: the guild's key, its ID and the entry, serialized, compressed, encoded for the
--                          channel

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
local function send(kind, fields, channel)
    Live:SendCommMessage(PREFIX, ("%s;%d;%s;%s"):format(kind, ns.Versions.PROTOCOL, ns.Version, fields), channel, nil,
        "NORMAL")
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

---Sends an entry this account signed: to the guild, and to the group for a raid's. An entry outside a guild isn't
---shared.
---@param guild Prorata.Guild
---@param id string
---@param entry Prorata.Entry
function Live.SendEntry(guild, id, entry)
    local key = keyOf(guild)
    if not key or key == "none" then return end
    local payload = LibDeflate:EncodeForWoWAddonChannel(LibDeflate:CompressDeflate(LibSerialize:Serialize(key, id, entry)))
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

---An entry sent live: its sender must be its author, and its content must hash to the ID it came with
---(Ledger.Receive). The author's right to write it is checked with trust (not built yet).
---@param payload string
---@param channel string
---@param guid string the sender's
---@param name string
---@param class string?
local function receiveEntry(payload, channel, guid, name, class)
    local decoded = LibDeflate:DecodeForWoWAddonChannel(payload)
    local raw = decoded and LibDeflate:DecompressDeflate(decoded)
    if not raw then return end
    local ok, key, id, entry = LibSerialize:Deserialize(raw)
    if not ok or type(key) ~= "string" or key == "none" or type(id) ~= "string" or type(entry) ~= "table" then return end
    if entry.author ~= guid then return end
    -- The guild's channel carries only that guild's entries.
    if channel == "GUILD" and key ~= ns.Current.GuildKey() then return end
    local guild = ns.data.guilds[key]
    if not guild then
        guild = ns.Store.NewGuild()
        ns.data.guilds[key] = guild
    end
    local received, new = ns.Ledger.Receive(guild, entry, id)
    if received and new then
        ns.Characters.Record(guild, guid, name, class)
        changedSoon()
    end
end

-- Receiving -------------------------------------------------------------------------------------

---@param prefix string
---@param text string
---@param channel string
---@param sender string
function Live:OnCommReceived(prefix, text, channel, sender)
    if prefix ~= PREFIX or not ns.data then return end
    local kind, protocol, version, fields = text:match("^(%a);(%d+);([^;]*);(.*)$")
    if not kind then return end
    protocol = tonumber(protocol)
    local guid, class = senderOf(sender)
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
    elseif kind == "E" and protocol == ns.Versions.PROTOCOL then
        receiveEntry(fields, channel, guid, sender, class)
    end
end

---Starts listening, and says hello to the guild and the group a few seconds after login.
function Live.Start()
    Live:RegisterComm(PREFIX)
    C_Timer.After(LOGIN_DELAY, function()
        if IsInGuild() then hello("GUILD", true) end
        askGroup()
    end)
end

---The group changed: asks the players who just came for their version.
function Live.GroupChanged()
    askGroup()
end
