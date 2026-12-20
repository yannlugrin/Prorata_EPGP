local _, ns = ...
---@cast ns Prorata.Namespace

---Witnesses for a session's start, a new leader and a new master looter (Sessions): asked for by whisper, checked, then
---handed to the entry's writer; and given to the other group members who ask.
---
---Asking: two group members online, in the guild, with Prorata on this protocol, their key registered in the ledger and
---shared with neither this account nor each other (an account's characters share one), are whispered the claim: the
---one preferred first (the previous leader for a lead change, the leader for a master looter change), then the others.
---An ask without an answer after a few seconds goes to the next one; with too few left, the claim fails. One claim at a
---time.
---
---Giving: a group member who asks gets this character's signature on the claim when its own group list shows the same:
---the asker leads the group (a start, a lead), or is its master looter (a looter change); the master looter named (a
---start); the session open in its ledger, or new. Only with this character's key registered in the ledger: otherwise its
---signature wouldn't count. Signed in the background, in turn with the entries (Signing.Run).
---@class Prorata.Witnessing
local Witnessing = {}
ns.Witnessing = Witnessing

-- Seconds an ask waits for its answer before the next player is asked.
local ASK_WAIT = 10
-- Seconds a claim waits for its witnesses in all.
local CLAIM_WAIT = 60
-- Seconds a claim's time may be off the witness's clock.
local MAX_SKEW = 120
-- Seconds before answering the same player's ask again.
local ANSWER_AGAIN = 2

---A claim being witnessed, by this client.
---@class Prorata.WitnessRequest
---@field claim Prorata.SessionClaim
---@field guildKey string
---@field preferred string? GUID: the witness asked first
---@field required string? GUID: the witness whose signature the claim can't do without
---@field asked table<string, number> by GUID: when they were asked (GetTime)
---@field held table<string, Prorata.SessionWitness> by GUID: the signatures received and checked
---@field checking table<string, true> by GUID: a signature being checked
---@field started number GetTime
---@field done fun(witnesses: Prorata.SessionWitness[]?)

---@type Prorata.WitnessRequest?
local request
local ticker
---@type table<string, Prorata.SessionWitness|true> by asker and claim: the signature given, or true while it is signed
local given = {}
---@type table<string, number> by GUID: when their last ask was answered (GetTime)
local answeredAt = {}

---@param t table
---@return integer
local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

---The guild list's online members, by GUID.
---@return table<string, Prorata.GuildMember>
local function guildOnline()
    local byGuid = {}
    for _, member in ipairs(ns.Current.GuildMembers()) do
        if member.online then byGuid[member.guid] = member end
    end
    return byGuid
end

---The group members who can witness for this account: online, in the guild list, on this protocol, with a key
---registered in the ledger that isn't this account's. The preferred one first.
---@param guild Prorata.Guild
---@param preferred string?
---@return Prorata.GuildMember[]
local function candidates(guild, preferred)
    local me, public, inGuild = ns.Current.Player(), ns.Keys.Public(), guildOnline()
    local list = {}
    for _, member in ipairs(ns.Current.GroupMembers()) do
        local listed = inGuild[member.guid]
        local version = ns.Versions.Of(member.guid)
        local keys = guild.keys and guild.keys[member.guid]
        if member.online and member.guid ~= me and listed and version and version.protocol >= ns.Versions.PROTOCOL
            and keys and next(keys) and not ns.Registry.SharesKey(guild, member.guid, public) then
            if member.guid == preferred then
                table.insert(list, 1, listed)
            else
                list[#list + 1] = listed
            end
        end
    end
    return list
end

---Whether enough group members can witness a claim now (the Raid tab's Start).
---@return boolean
function Witnessing.Available()
    if ns.Current.GuildKey() == "none" or not ns.Keys.Public() then return false end
    return #candidates(ns.Current.Guild()) >= ns.Sessions.WITNESSES
end

---Whether a claim is being witnessed.
---@return boolean
function Witnessing.Busy()
    return request ~= nil
end

---The claim being witnessed, if any.
---@return Prorata.SessionClaim?
function Witnessing.Claim()
    return request and request.claim
end

---@param witnesses Prorata.SessionWitness[]?
local function finish(witnesses)
    local done = request and request.done
    request = nil
    if ticker then ticker:Cancel() end
    ticker = nil
    if done then done(witnesses) end
end

---Asks more players while fewer are held or waited for than needed; fails once nobody is left to ask.
local function step()
    local r = request
    if not r then return end
    local now = GetTime()
    if count(r.held) >= ns.Sessions.WITNESSES and (not r.required or r.held[r.required]) then
        local list = {}
        for _, w in pairs(r.held) do list[#list + 1] = w end
        table.sort(list, function(a, b) return a.by < b.by end)
        finish(list)
        return
    end
    if now - r.started > CLAIM_WAIT or ns.Current.GuildKey() ~= r.guildKey then
        finish(nil)
        return
    end
    -- The witness required: asked first; without their signature, there's no claim.
    local required = r.required
    if required and not r.held[required] and not r.checking[required]
        and (r.asked[required] and now - r.asked[required] >= ASK_WAIT or next(r.asked) and not r.asked[required]) then
        finish(nil)
        return
    end
    local waiting = count(r.checking)
    for guid, at in pairs(r.asked) do
        if not r.held[guid] and not r.checking[guid] and now - at < ASK_WAIT then waiting = waiting + 1 end
    end
    local needed = ns.Sessions.WITNESSES - count(r.held) - waiting
    if needed <= 0 then return end
    local left = false
    for _, member in ipairs(candidates(ns.Current.Guild(), r.preferred)) do
        if not r.asked[member.guid] then
            left = true
            if needed > 0 then
                needed = needed - 1
                r.asked[member.guid] = now
                ns.Live.Whisper("W", member.name, r.guildKey, r.claim)
            end
        end
    end
    if not left and waiting == 0 then finish(nil) end
end

---Asks two group members to witness a claim, then calls `done` with their signatures, checked, or nil when too few
---signed. With `required`, the preferred one must be among them: nil without their signature. Refused (false) while
---another claim is witnessed, outside a guild, or without a key.
---@param claim Prorata.SessionClaim
---@param preferred string? GUID: the witness asked first
---@param done fun(witnesses: Prorata.SessionWitness[]?)
---@param required boolean? the preferred witness must sign
---@return boolean asked
function Witnessing.Ask(claim, preferred, done, required)
    local guildKey = ns.Current.GuildKey()
    if request or guildKey == "none" or not ns.Keys.Public() then return false end
    request = { claim = claim, guildKey = guildKey, preferred = preferred, asked = {}, held = {}, checking = {},
        started = GetTime(), done = done, required = required and preferred or nil }
    step()
    if request then ticker = C_Timer.NewTicker(1, step) end
    return true
end

---A witness's signature came back: held once it checks, for a key the ledger registers for that player and that no
---other witness held shares.
---@param guid string the witness, whom the game guarantees
---@param guildKey any
---@param session any
---@param change any
---@param time any
---@param w any
function Witnessing.OnWitness(guid, guildKey, session, change, time, w)
    local r = request
    if not r or guildKey ~= r.guildKey or session ~= r.claim.session or change ~= r.claim.change or time ~= r.claim.time
        or not r.asked[guid] or r.held[guid] or r.checking[guid] or not ns.Sessions.ValidWitness(w) or w.by ~= guid then
        return
    end
    ---@cast w Prorata.SessionWitness
    local guild = ns.Current.Guild()
    if not ns.Registry.Record(guild, guid, w.pubkey) or ns.Registry.SharesKey(guild, guid, ns.Keys.Public()) then return end
    for by, held in pairs(r.held) do
        if held.pubkey == w.pubkey or ns.Registry.SharesKey(guild, by, w.pubkey) then return end
    end
    r.checking[guid] = true
    local good = false
    ns.Signing.Run(function()
        good = ns.Sessions.Checks(r.guildKey, r.claim, w)
    end, function()
        r.checking[guid] = nil
        if request ~= r then return end
        if good then r.held[guid] = w end
        step()
    end)
end

---The group member with that GUID, as the group list shows them.
---@param guid string
---@return Prorata.GroupMember?
local function groupMember(guid)
    for _, member in ipairs(ns.Current.GroupMembers()) do
        if member.guid == guid then return member end
    end
end

---@param value any
---@return boolean
local function isGuidOrNil(value)
    return value == nil or type(value) == "string"
end

---Whether this character's group list and ledger show what a claim says, the asker being who the game says.
---@param guild Prorata.Guild
---@param guid string the asker
---@param claim table
---@return boolean
local function holds(guild, guid, claim)
    local member = groupMember(guid)
    if not member or not member.unit then return false end
    local leads = UnitIsGroupLeader(member.unit) == true
    local session = guild.sessions[claim.session]
    if claim.change == "start" then
        local roster = guild.rosters[claim.roster]
        return claim.leader == guid and leads and claim.looter == ns.Current.MasterLooter() and session == nil
            and roster ~= nil and not roster.archived
    elseif claim.change == "lead" then
        -- The raid's leader signs only for a raid they still run: not one they left, nor one they came back to too late.
        return claim.leader == guid and claim.looter == nil and leads and session ~= nil and not session.ended
            and session.roster == claim.roster and session.leader ~= guid
            and not ns.Current.Refuses(guild, claim.session)
    elseif claim.change == "looter" then
        return claim.looter == guid and claim.leader == nil and ns.Current.MasterLooter() == guid and session ~= nil
            and not session.ended and session.roster == claim.roster and session.looter ~= guid
    end
    return false
end

---A group member asks this character to witness a claim.
---@param guid string the asker, whom the game guarantees
---@param senderKey string? the public key their message carries
---@param guildKey any
---@param claim any
function Witnessing.OnAsk(guid, senderKey, guildKey, claim)
    local me, public = ns.Current.Player(), ns.Keys.Public()
    -- Another character of this account shares its key: its signature wouldn't count.
    if guildKey ~= ns.Current.GuildKey() or guildKey == "none" or not public or guid == me or senderKey == public
        or type(claim) ~= "table" or type(claim.session) ~= "string" or type(claim.roster) ~= "string"
        or type(claim.time) ~= "number" or not isGuidOrNil(claim.leader) or not isGuidOrNil(claim.looter)
        or not isGuidOrNil(claim.sandbox) then
        return
    end
    ---@cast guildKey string
    local guild = ns.Current.RealGuild()
    -- A sandbox's claim is checked against that sandbox, held and going on, whatever this player plays.
    if claim.sandbox then
        if not ns.Sandbox.Find(guild, claim.sandbox, ns.Current.Now()) then return end
        guild = ns.Sandbox.View(guild, claim.sandbox)
    end
    -- Without its key registered, this character's signature wouldn't count.
    if not ns.Registry.Record(guild, me, public) then return end
    if math.abs(claim.time - ns.Current.Now()) > MAX_SKEW or not holds(guild, guid, claim) then return end
    local now = GetTime()
    if now - (answeredAt[guid] or -ANSWER_AGAIN) < ANSWER_AGAIN then return end
    answeredAt[guid] = now
    local asker = guildOnline()[guid] or groupMember(guid)
    if not asker then return end
    local name = asker.name
    claim = { session = claim.session, roster = claim.roster, change = claim.change, leader = claim.leader,
        looter = claim.looter, time = claim.time, sandbox = claim.sandbox }
    local id = table.concat({ guid, claim.session, claim.change, claim.time }, " ")
    local done = given[id]
    if done == true then return end
    if done then
        ns.Live.Whisper("V", name, guildKey, claim.session, claim.change, claim.time, done)
        return
    end
    given[id] = true
    local w
    ns.Signing.Run(function()
        w = ns.Sessions.Witness(guildKey, claim, me)
    end, function()
        given[id] = w
        ns.Live.Whisper("V", name, guildKey, claim.session, claim.change, claim.time, w)
    end)
end
