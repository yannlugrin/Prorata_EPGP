-- Sync diagnostics, recorded only while the Diagnostic page's box is ticked (ns.settings.diagnostics), kept in the saved
-- data (ProrataDB.global.perf, the last 3 logins): what Prorata's work costs, by phase, and the sync's steps, from login
-- or from the moment it's ticked. Local only: nothing is sent, nothing goes into the ledger.
local _, ns = ...
---@cast ns Prorata.Namespace

---@class Prorata.Perf
local Perf = {}
ns.Perf = Perf

local RUNS_KEPT = 3
local TIMELINE_MAX = 900
local LOG_MAX = 1000
-- The first seconds after login are loading: their frames say nothing about Prorata.
local SETTLE_SECONDS = 15

---@class Prorata.PerfPhase
---@field ms number total
---@field n integer calls
---@field worst number the longest call
---@field frameWorst number the most in one frame

---@type table?
local run
local loginAt = 0
-- The work done since the last frame, in all and by phase.
local frameOurs, framePhases, frameInserted = 0, {}, 0
local lastFrame
---@type table? the timeline's row for the current second
local second
local wasSyncing = false

local function round(x)
    return math.floor(x * 10 + 0.5) / 10
end

---Adds a measured duration to a phase.
---@param name string
---@param ms number
function Perf.Add(name, ms)
    if not run then return end
    local phase = run.phases[name]
    if not phase then
        phase = { ms = 0, n = 0, worst = 0, frameWorst = 0 }
        run.phases[name] = phase
    end
    phase.ms = phase.ms + ms
    phase.n = phase.n + 1
    if ms > phase.worst then phase.worst = ms end
    framePhases[name] = (framePhases[name] or 0) + ms
    frameOurs = frameOurs + ms
end

---Runs `f` and adds its duration to a phase; `f` must not yield.
---@param name string
---@param f fun(...): ...
---@return ...
function Perf.Time(name, f, ...)
    local start = debugprofilestop()
    local a, b, c = f(...)
    Perf.Add(name, debugprofilestop() - start)
    return a, b, c
end

---Notes a sync step (Live): heads sent, players named, batches received and sent, rounds done.
---@param text string
function Perf.Log(text)
    if not run or #run.log >= LOG_MAX then return end
    run.log[#run.log + 1] = ("%.1f %s"):format(GetTime() - loginAt, text)
end

---Counts something: entries inserted, bytes received.
---@param name string
---@param n integer?
function Perf.Count(name, n)
    if not run then return end
    run.counts[name] = (run.counts[name] or 0) + (n or 1)
    if name == "inserted" then frameInserted = frameInserted + (n or 1) end
end

-- The guild's key once known: at logout, the game may no longer tell the guild.
local guildKey

local function guildEntries()
    if not ns.data then return nil end
    local key = ns.Current.GuildKey()
    if key ~= "none" then guildKey = key end
    local guild = guildKey and ns.data.guilds[guildKey]
    if not guild then return nil end
    local n = 0
    for _ in pairs(guild.entries) do n = n + 1 end
    return n
end

---Whether diagnostics are recorded (the Diagnostic page).
---@return boolean
function Perf.Enabled()
    return ns.settings ~= nil and ns.settings.diagnostics == true
end

---Starts a new run: at login, or when diagnostics are turned on.
function Perf.Begin()
    if not ns.data or not Perf.Enabled() then return end
    loginAt = GetTime()
    run = {
        login = time(),
        character = ns.Current.UnitName("player"),
        version = ns.Version,
        phases = {},
        counts = {},
        frames = { withWork = 0, worst = 0, oursWorst = 0, over50 = 0, over100 = 0, over250 = 0,
            all = 0, allWorst = 0, allOver100 = 0 },
        timeline = {},
        log = {},
    }
    ns.data.perf = ns.data.perf or {}
    table.insert(ns.data.perf, 1, run)
    while #ns.data.perf > RUNS_KEPT do table.remove(ns.data.perf) end
end

---Turns diagnostics on, starting a run at once, or off, keeping what was recorded.
---@param on boolean
function Perf.SetEnabled(on)
    ns.settings.diagnostics = on
    if on then
        Perf.Begin()
    else
        Perf.Finish()
        run = nil
    end
end

---Forgets what was recorded; a new run starts while diagnostics are on.
function Perf.Clear()
    if ns.data then ns.data.perf = nil end
    run = nil
    Perf.Begin()
end

---Rounds the run's numbers before the game saves it.
function Perf.Finish()
    if not run then return end
    run.entriesAtLogout = guildEntries()
    run.seconds = round(GetTime() - loginAt)
    for _, phase in pairs(run.phases) do
        phase.ms, phase.worst, phase.frameWorst = round(phase.ms), round(phase.worst), round(phase.frameWorst)
    end
    local frames = run.frames
    frames.worst, frames.oursWorst, frames.allWorst = round(frames.worst), round(frames.oursWorst), round(frames.allWorst)
end

-- Each frame: the last frame's duration, and Prorata's work in it.
local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGOUT")
frame:SetScript("OnEvent", Perf.Finish)
frame:SetScript("OnUpdate", function()
    local now = debugprofilestop()
    local duration = lastFrame and now - lastFrame or 0
    lastFrame = now
    if not run then return end
    local elapsed = GetTime() - loginAt
    if run.entriesAtLogin == nil and elapsed > 1 then run.entriesAtLogin = guildEntries() or false end
    local frames = run.frames
    if elapsed > SETTLE_SECONDS then
        frames.all = frames.all + 1
        if duration > frames.allWorst then frames.allWorst = duration end
        if duration > 100 then frames.allOver100 = frames.allOver100 + 1 end
    end
    local syncing = ns.Live and ns.Live.Syncing and ns.Live.Syncing() or false
    if syncing ~= wasSyncing then
        wasSyncing = syncing
        local list = run.syncs or {}
        run.syncs = list
        if #list < 40 then list[#list + 1] = (syncing and "start " or "end ") .. round(elapsed) end
    end
    if frameOurs <= 0 then return end
    frames.withWork = frames.withWork + 1
    if duration > frames.worst then frames.worst = duration end
    if frameOurs > frames.oursWorst then frames.oursWorst = frameOurs end
    if duration > 50 then frames.over50 = frames.over50 + 1 end
    if duration > 100 then frames.over100 = frames.over100 + 1 end
    if duration > 250 then frames.over250 = frames.over250 + 1 end
    for name, ms in pairs(framePhases) do
        local phase = run.phases[name]
        if phase and ms > phase.frameWorst then phase.frameWorst = ms end
    end
    local t = math.floor(elapsed)
    if not second or second.t ~= t then
        if #run.timeline < TIMELINE_MAX then
            second = { t = t, ms = 0, frames = 0, worst = 0, inserted = 0 }
            run.timeline[#run.timeline + 1] = second
        else
            second = nil
        end
    end
    if second then
        second.ms = round(second.ms + frameOurs)
        second.frames = second.frames + 1
        if duration > second.worst then second.worst = round(duration) end
        second.inserted = second.inserted + frameInserted
    end
    frameOurs, frameInserted = 0, 0
    for name in pairs(framePhases) do framePhases[name] = nil end
end)

-- Report ---------------------------------------------------------------------------------------------------------

local function number(x)
    return ("%.1f"):format(x or 0)
end

---The Diagnostic page's text: the current run, else the last one saved; a summary, the cost by phase, then the steps.
---@return string
function Perf.Report()
    local L = ns.L
    local shown = run or (ns.data and ns.data.perf and ns.data.perf[1])
    if not shown then return L["Nothing recorded yet."] end
    local lines = {}
    local seconds = shown == run and GetTime() - loginAt or shown.seconds or 0
    lines[#lines + 1] = L["%s, logged in %s, Prorata %s, %d s recorded"]:format(tostring(shown.character),
        ns.Store.FormatDate(shown.login, "short", true), tostring(shown.version), seconds)
    local now = shown == run and guildEntries() or shown.entriesAtLogout
    lines[#lines + 1] = L["Entries held: %s at login, %s now"]:format(tostring(shown.entriesAtLogin or "?"),
        tostring(now or "?"))
    local first, last
    for _, row in ipairs(shown.timeline) do
        if row.inserted > 0 then
            first = first or row.t
            last = row.t
        end
    end
    local counts = shown.counts
    lines[#lines + 1] = L["Entries received: %d, from %s s to %s s after login"]:format(counts.inserted or 0,
        tostring(first or "-"), tostring(last or "-"))
    local batches = shown.phases.recvB
    lines[#lines + 1] = L["Batches received: %d (%s KB), %d entries, %d of them new"]:format(batches and batches.n or 0,
        number((counts.bytesB or 0) / 1024), counts.batchEntries or 0, counts.batchNew or 0)
    local frames = shown.frames
    lines[#lines + 1] = L["Frames with Prorata work: %d; over 50 ms: %d; over 100 ms: %d; slowest: %s ms; most Prorata work in one frame: %s ms"]
        :format(frames.withWork, frames.over50, frames.over100, number(frames.worst), number(frames.oursWorst))
    lines[#lines + 1] = ""
    lines[#lines + 1] = L["Cost by phase (ms in all, calls, slowest call):"]
    local names = {}
    for name in pairs(shown.phases) do names[#names + 1] = name end
    table.sort(names, function(a, b) return shown.phases[a].ms > shown.phases[b].ms end)
    for _, name in ipairs(names) do
        local phase = shown.phases[name]
        lines[#lines + 1] = ("  %s: %s, %d, %s"):format(name, number(phase.ms), phase.n, number(phase.worst))
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = L["Sync steps (seconds after login):"]
    for _, line in ipairs(shown.log or {}) do lines[#lines + 1] = "  " .. line end
    return table.concat(lines, "\n")
end
