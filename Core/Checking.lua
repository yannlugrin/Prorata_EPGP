local _, ns = ...
---@cast ns Prorata.Namespace

---The checking queue: every entry received counts at once, and its signature is checked afterwards, in the background,
---a few milliseconds a frame, never in combat, and only once this account's own entries are signed (Signing). A check
---takes about 250 ms in game. A good signature marks the entry checked; a bad one means a forged or altered entry,
---removed and refused from then on (Ledger.Confirm), the same on every client.
---@class Prorata.Checking
local Checking = {}
ns.Checking = Checking

local L = ns.L

-- Milliseconds of checking a frame, at most a slice more (Crypto.Slice: about 2 ms).
local BUDGET_MS = 4

---@type { guild: Prorata.Guild, id: string }[]
local queue = {}
---@type table<string, true> by entry ID
local queued = {}
---@type table<Prorata.Guild, true> the guilds that rejected an entry since the last replay
local touched = {}
---@type { guild: Prorata.Guild, entry: Prorata.Entry }[] rejected, to tell once out of the coroutine
local rejected = {}
---@type thread?
local worker

local function work()
    while queue[1] do
        local item = table.remove(queue, 1)
        queued[item.id] = nil
        local entry = item.guild.entries[item.id]
        if ns.Ledger.Confirm(item.guild, item.id) == false then
            touched[item.guild] = true
            rejected[#rejected + 1] = { guild = item.guild, entry = entry }
        end
    end
end

---Replays the state of the guilds that rejected an entry, says what was removed, and refreshes the windows.
local function settle()
    for guild in pairs(touched) do ns.Ledger.Settle(guild) end
    touched = {}
    while rejected[1] do
        local item = table.remove(rejected, 1)
        local author = item.guild.characters[item.entry.author]
        ns.Print(L["An entry by %s had a bad signature: it was forged or altered, and is removed."]:format(
            author and author.name or tostring(item.entry.author)))
    end
    ns.Changed()
end

local frame = CreateFrame("Frame")
frame:Hide()
frame:SetScript("OnUpdate", function(self)
    if InCombatLockdown() or ns.Signing.Busy() then return end
    local start = debugprofilestop()
    repeat
        worker = worker or coroutine.create(work)
        local resumed = debugprofilestop()
        local ok, err = coroutine.resume(worker)
        ns.Perf.Add("signatures", debugprofilestop() - resumed)
        if not ok then
            -- The entry it was checking stays unchecked: checked again at the next login.
            worker = nil
            geterrorhandler()(err)
        elseif coroutine.status(worker) == "dead" then
            worker = nil
        end
        if next(touched) then ns.Perf.Time("checkSettle", settle) end
        if not worker and not queue[1] then
            self:Hide()
            ns.Changed()
            return
        end
    until debugprofilestop() - start > BUDGET_MS
end)

---Puts an entry held in the queue, when its signature is still to check.
---@param guild Prorata.Guild
---@param id string
function Checking.Add(guild, id)
    if queued[id] or not ns.Ledger.ToCheck(guild, id) then return end
    queued[id] = true
    queue[#queue + 1] = { guild = guild, id = id }
    frame:Show()
end

---Queues the entries whose signature is still to check, in every guild, in replay order. Call at login.
function Checking.Start()
    for _, guild in pairs(ns.data.guilds) do
        for _, id in ipairs(ns.Ledger.Order(guild)) do Checking.Add(guild, id) end
    end
end

---The guild's entries whose signature is still to check.
---@param guild Prorata.Guild
---@return integer
function Checking.Pending(guild)
    local n = 0
    for id in pairs(guild.entries) do
        if ns.Ledger.ToCheck(guild, id) then n = n + 1 end
    end
    return n
end
