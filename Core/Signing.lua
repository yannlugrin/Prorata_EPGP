local _, ns = ...
---@cast ns Prorata.Namespace

---The signing queue: each entry this account writes is signed in the background, a few milliseconds a frame, never in
---combat, then sent (Live). A signature takes about 120 ms in game. An entry not signed yet at logout is saved without
---its signature and signed at the next login.
---@class Prorata.Signing
local Signing = {}
ns.Signing = Signing

-- Milliseconds of signing a frame, at most a slice more (Crypto.Slice: about 2 ms).
local BUDGET_MS = 8

---@class Prorata.SigningItem
---@field guild Prorata.Guild?
---@field id string?
---@field entry Prorata.Entry? an entry to sign
---@field task fun()? else a task to run in the coroutine (an endorsement to sign or check, Endorsing)
---@field done fun()? and to call once out of it

---@type Prorata.SigningItem[] in the order written
local queue = {}
---@type Prorata.SigningItem[] signed or run, to send or finish once out of the coroutine
local signed = {}
---@type table<Prorata.Entry, true>
local queued = {}
---@type thread?
local worker

---Whether the entry is this account's and still to sign.
---@param entry Prorata.Entry
---@return boolean
local function toSign(entry)
    local public = ns.Keys.Public()
    return public ~= nil and entry.pubkey == public and entry.sig == nil
end

local function work()
    while queue[1] do
        local item = table.remove(queue, 1)
        if item.task then
            item.task()
            signed[#signed + 1] = item
        else
            queued[item.entry] = nil
        end
        if item.entry and toSign(item.entry) then
            ns.Keys.SignEntry(item.entry)
            -- Signed here: nothing to check.
            ns.Ledger.MarkChecked(item.guild, item.id)
            signed[#signed + 1] = item
        end
    end
end

---Sends what was signed, and finishes the tasks run.
local function send()
    while signed[1] do
        local item = table.remove(signed, 1)
        if item.task then
            if item.done then item.done() end
        else
            ns.Live.SendEntry(item.guild, item.id, item.entry)
        end
    end
end

local frame = CreateFrame("Frame")
frame:Hide()
frame:SetScript("OnUpdate", function(self)
    if InCombatLockdown() then return end
    local start = debugprofilestop()
    repeat
        worker = worker or coroutine.create(work)
        local resumed = debugprofilestop()
        local ok, err = coroutine.resume(worker)
        ns.Perf.Add("signing", debugprofilestop() - resumed)
        if not ok then
            -- The entry it was signing is out of the queue: it stays unsigned until the next login.
            worker = nil
            geterrorhandler()(err)
        elseif coroutine.status(worker) == "dead" then
            worker = nil
        end
        send()
        if not worker and not queue[1] then
            self:Hide()
            ns.Changed()
            return
        end
    until debugprofilestop() - start > BUDGET_MS
end)

---Puts an entry in the queue, when it's this account's and not signed yet.
---@param guild Prorata.Guild
---@param id string
---@param entry Prorata.Entry
function Signing.Add(guild, id, entry)
    if queued[entry] or not toSign(entry) then return end
    queued[entry] = true
    queue[#queue + 1] = { guild = guild, id = id, entry = entry }
    frame:Show()
end

---Queues a task that signs or checks something else than an entry: about 120 or 250 ms, in turn with the entries,
---never in combat. `done` runs after, out of the coroutine (to send a message).
---@param task fun()
---@param done fun()?
function Signing.Run(task, done)
    queue[#queue + 1] = { task = task, done = done }
    frame:Show()
end

---Queues what this account wrote and didn't sign, in every guild, in replay order, its sandboxes' entries after.
---Call once the key is made.
function Signing.Start()
    for _, guild in pairs(ns.data.guilds) do
        for _, id in ipairs(ns.Ledger.Order(guild)) do Signing.Add(guild, id, guild.entries[id]) end
        for _, id in ipairs(ns.Sandbox.Order(guild)) do Signing.Add(guild, id, guild.sandboxEntries[id]) end
    end
end

---Whether entries wait to be signed: the checking queue (Checking) waits until none do.
---@return boolean
function Signing.Busy()
    return worker ~= nil or queue[1] ~= nil
end

---The guild's entries this account wrote and hasn't signed yet.
---@param guild Prorata.Guild
---@return integer
function Signing.Pending(guild)
    local n = 0
    for _, entry in pairs(guild.entries) do
        if toSign(entry) then n = n + 1 end
    end
    return n
end
