local _, ns = ...
---@cast ns Prorata.Namespace

---Sandboxes: entries written for testing, on top of the real data, that never touch it. A sandbox entry carries its
---sandbox's ID (`sandbox`) and is kept apart from the ledger, in the guild's `sandboxEntries`: the real replay, the
---standings and every list never see it. Its parents are the newest entries of its chain, the real ones and the
---sandbox's, so it comes after the real data it was written on; a real entry never names a sandbox entry.
---
---A player in sandbox mode sees a view of the guild (Sandbox.View): the real entries and the sandbox's, replayed
---together, and what they write goes into the sandbox. Sandbox entries sync like the others. A sandbox goes away by
---itself 3 days after its last entry, on every client, by the entries' dates alone; ending it (Sandbox.End) writes a
---last entry that drops the others at once, and goes away 3 days later in turn. Its entries' signatures aren't
---checked: nothing real depends on them.
---@class Prorata.Sandbox
local Sandbox = {}
ns.Sandbox = Sandbox

-- Seconds a sandbox lasts after its last entry.
Sandbox.LIFETIME = 3 * 24 * 60 * 60

---What the guild holds of a sandbox.
---@class Prorata.SandboxInfo
---@field id string
---@field starter string? the GUID of who started it, from its start entry
---@field started number? when, from its start entry
---@field last number its newest entry's time
---@field ended boolean an end entry is held
---@field count integer its entries, the end left out

---The guild's sandbox entries, by ID.
---@param guild Prorata.Guild
---@return table<string, Prorata.Entry>
function Sandbox.Entries(guild)
    guild.sandboxEntries = guild.sandboxEntries or {}
    return guild.sandboxEntries
end

---@param entry Prorata.Entry
---@return boolean
local function isEnd(entry)
    return entry.kind == "sandbox" and entry.change == "end"
end

---The guild's sandboxes, by ID.
---@param guild Prorata.Guild
---@return table<string, Prorata.SandboxInfo>
local function infos(guild)
    local list = {}
    for _, entry in pairs(Sandbox.Entries(guild)) do
        local id = entry.sandbox
        if type(id) == "string" then
            local info = list[id]
            if not info then
                info = { id = id, last = 0, ended = false, count = 0 }
                list[id] = info
            end
            local time = tonumber(entry.time) or 0
            if time > info.last then info.last = time end
            if isEnd(entry) then
                info.ended = true
            else
                info.count = info.count + 1
            end
            if entry.kind == "sandbox" and entry.change == "start" then
                info.starter, info.started = entry.author, time
            end
        end
    end
    return list
end

---The sandboxes going on: not ended, last entry less than 3 days old; the newest first.
---@param guild Prorata.Guild
---@param now number
---@return Prorata.SandboxInfo[]
function Sandbox.List(guild, now)
    local list = {}
    for _, info in pairs(infos(guild)) do
        if not info.ended and now < info.last + Sandbox.LIFETIME then list[#list + 1] = info end
    end
    table.sort(list, function(a, b)
        if a.last ~= b.last then return a.last > b.last end
        return a.id < b.id
    end)
    return list
end

---A sandbox going on, by ID.
---@param guild Prorata.Guild
---@param id string
---@param now number
---@return Prorata.SandboxInfo?
function Sandbox.Find(guild, id, now)
    for _, info in ipairs(Sandbox.List(guild, now)) do
        if info.id == id then return info end
    end
end

-- Views ------------------------------------------------------------------------------------------

-- Each guild's sandbox views, by sandbox ID, and whether they are to make again; not saved.
---@type table<Prorata.Guild, table<string, { view: Prorata.Guild, dirty: boolean }>>
local views = setmetatable({}, { __mode = "k" })

---The real data changed, or the sandbox entries: the guild's views are made again when next needed.
---@param guild Prorata.Guild the real one
function Sandbox.Changed(guild)
    for _, held in pairs(views[guild] or {}) do held.dirty = true end
end

---Makes a view: the real entries and the sandbox's, replayed together.
---@param guild Prorata.Guild
---@param id string
---@param view Prorata.Guild? the one to fill again
---@return Prorata.Guild
local function make(guild, id, view)
    local entries = {}
    for entryId, entry in pairs(guild.entries) do entries[entryId] = entry end
    -- Its start and end aren't replayed.
    for entryId, entry in pairs(Sandbox.Entries(guild)) do
        if entry.sandbox == id and entry.kind ~= "sandbox" then entries[entryId] = entry end
    end
    view = view or {}
    for key in pairs(view) do view[key] = nil end
    view.real, view.sandbox = guild, id
    view.characters, view.entries, view.sessions = guild.characters, entries, {}
    view.checked, view.rejected = guild.checked, guild.rejected
    ns.State.Rebuild(view)
    return view
end

---The guild as a sandbox shows it: its real data and the sandbox's entries. The same table while the sandbox lasts,
---made again when either changed.
---@param guild Prorata.Guild the real one
---@param id string
---@return Prorata.Guild
function Sandbox.View(guild, id)
    local held = views[guild] and views[guild][id]
    if not held then
        views[guild] = views[guild] or {}
        held = { view = make(guild, id), dirty = false }
        views[guild][id] = held
    elseif held.dirty then
        make(guild, id, held.view)
        held.dirty = false
    end
    return held.view
end

---The real guild of a view, or the guild itself.
---@param guild Prorata.Guild
---@return Prorata.Guild
function Sandbox.Real(guild)
    return guild.real or guild
end

-- Entries ----------------------------------------------------------------------------------------

---Whether an entry of a sandbox can be taken: its sandbox not ended, and its last entry, this one counted, less than
---3 days old.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@param now number
---@return boolean
local function takes(guild, entry, now)
    local info = infos(guild)[entry.sandbox]
    if info and info.ended and not isEnd(entry) then return false end
    local last = math.max(info and info.last or 0, tonumber(entry.time) or 0)
    return now < last + Sandbox.LIFETIME
end

---Stores a sandbox entry written here (Ledger) or another client wrote (Ledger.Insert): refused for a sandbox ended or
---over. An end drops the sandbox's other entries.
---@param guild Prorata.Guild the real one
---@param id string
---@param entry Prorata.Entry
---@param now number
---@param from Prorata.Guild? the view it was written in, which takes it itself
---@return boolean taken
function Sandbox.Insert(guild, id, entry, now, from)
    local entries = Sandbox.Entries(guild)
    if entries[id] or (guild.rejected and guild.rejected[id]) then return false end
    if type(entry.sandbox) ~= "string" or not takes(guild, entry, now) then return false end
    entries[id] = entry
    if isEnd(entry) then Sandbox.Prune(guild, now) end
    for sandbox, held in pairs(views[guild] or {}) do
        if sandbox == entry.sandbox and held.view ~= from then held.dirty = true end
    end
    return true
end

---Drops what no sandbox needs anymore, the same on every client: an ended sandbox's entries but its end, and a
---sandbox's whole once its last entry is 3 days old.
---@param guild Prorata.Guild the real one
---@param now number
---@return boolean removed
function Sandbox.Prune(guild, now)
    local entries, list, removed = Sandbox.Entries(guild), infos(guild), false
    for id, entry in pairs(entries) do
        local info = list[entry.sandbox]
        if not info or now >= info.last + Sandbox.LIFETIME or (info.ended and not isEnd(entry)) then
            entries[id] = nil
            if guild.checked then guild.checked[id] = nil end
            removed = true
        end
    end
    if removed then Sandbox.Changed(guild) end
    return removed
end

---The entry held, real or of a sandbox.
---@param guild Prorata.Guild the real one
---@param id string
---@return Prorata.Entry?
function Sandbox.Held(guild, id)
    return guild.entries[id] or (guild.sandboxEntries and guild.sandboxEntries[id])
end

---The sandbox entries no other names as a parent, sorted: what sync sends beside the ledger's heads.
---@param guild Prorata.Guild the real one
---@return string[]
function Sandbox.Heads(guild)
    local entries, named = Sandbox.Entries(guild), {}
    for _, entry in pairs(entries) do
        for _, parent in ipairs(type(entry.parents) == "table" and entry.parents or {}) do named[parent] = true end
    end
    local heads = {}
    for id in pairs(entries) do
        if not named[id] then heads[#heads + 1] = id end
    end
    table.sort(heads)
    return heads
end

---The sandbox entries in the order sync sends them: by time, then ID.
---@param guild Prorata.Guild the real one
---@return string[]
function Sandbox.Order(guild)
    local entries, list = Sandbox.Entries(guild), {}
    for id in pairs(entries) do list[#list + 1] = id end
    table.sort(list, function(a, b)
        local ta, tb = tonumber(entries[a].time) or 0, tonumber(entries[b].time) or 0
        if ta ~= tb then return ta < tb end
        return a < b
    end)
    return list
end

-- Starting and ending ----------------------------------------------------------------------------

---Starts a sandbox: its first entry, in a view of it.
---@param guild Prorata.Guild the real one
---@param now number
---@param author string
---@return string id
---@return Prorata.Guild view
function Sandbox.Start(guild, now, author)
    local id = ns.Ids.New(author, now)
    local view = Sandbox.View(guild, id)
    ns.Ledger.Record(view, { kind = "sandbox", change = "start" }, now, author)
    return id, view
end

---Ends a sandbox: its last entry, which drops the others on every client.
---@param guild Prorata.Guild the real one
---@param id string
---@param now number
---@param author string
function Sandbox.End(guild, id, now, author)
    ns.Ledger.Record(Sandbox.View(guild, id), { kind = "sandbox", change = "end" }, now, author)
end

-- Mode -------------------------------------------------------------------------------------------

-- Seconds a check that the sandbox played still goes on is kept: Current.Guild asks often.
local MODE_CHECK = 1
---@type { key: string, id: string?, at: number }?
local modeChecked

---The sandbox this player plays in the guild played, while it goes on; nil for the real data. One that ended or is
---over drops the mode, said in chat.
---@return string?
function Sandbox.Mode()
    if not ns.data or not ns.Current then return nil end
    local key = ns.Current.GuildKey()
    local id = ns.data.sandboxModes and ns.data.sandboxModes[key]
    if not id then return nil end
    local now = GetTime()
    if modeChecked and modeChecked.key == key and modeChecked.id == id and now - modeChecked.at < MODE_CHECK then
        return id
    end
    local guild = ns.data.guilds[key]
    if not guild or not Sandbox.Find(guild, id, ns.Current.Now()) then
        ns.data.sandboxModes[key] = nil
        modeChecked = nil
        ns.Print(ns.L["The sandbox is over: you see the real data again."])
        ns.Changed()
        return nil
    end
    modeChecked = { key = key, id = id, at = now }
    return id
end

---Plays a sandbox: the windows show it, and what this player writes goes into it.
---@param id string
function Sandbox.Join(id)
    local key = ns.Current.GuildKey()
    ns.data.sandboxModes = ns.data.sandboxModes or {}
    ns.data.sandboxModes[key] = id
    modeChecked = nil
    ns.Changed()
end

---Back to the real data.
---@param message string? said in chat
function Sandbox.Leave(message)
    if ns.data.sandboxModes then ns.data.sandboxModes[ns.Current.GuildKey()] = nil end
    modeChecked = nil
    if message then ns.Print(message) end
    ns.Changed()
end

-- Actions ----------------------------------------------------------------------------------------

---Whether this player may start a sandbox: a rank that manages the rosters.
---@return boolean
function Sandbox.CanStart()
    return ns.Current.GuildKey() ~= "none" and ns.Current.Can("rosters")
end

---Whether this player may end a sandbox: who started it, or a rank that manages the rosters.
---@param info Prorata.SandboxInfo
---@return boolean
function Sandbox.CanEnd(info)
    return info.starter == ns.Current.Player() or ns.Current.Can("rosters")
end

---A sandbox as a menu or chat shows it: who started it, and its last entry's date.
---@param info Prorata.SandboxInfo
---@return string
function Sandbox.Label(info)
    local guild = ns.Current.RealGuild()
    local starter = info.starter and ns.Characters.Name(guild, info.starter) or "?"
    return ns.L["%s's sandbox, last entry %s"]:format(starter, ns.Store.FormatDate(info.last, "noYear", true))
end

---The sandbox played, as Sandbox.List gives it.
---@return Prorata.SandboxInfo?
function Sandbox.Played()
    local id = Sandbox.Mode()
    return id and Sandbox.Find(ns.Current.RealGuild(), id, ns.Current.Now()) or nil
end

---Starts a sandbox and plays it.
function Sandbox.Begin()
    if not Sandbox.CanStart() then return end
    local id = Sandbox.Start(ns.Current.RealGuild(), ns.Current.Now(), ns.Current.Player())
    Sandbox.Join(id)
    ns.Print(ns.L["Sandbox started: what you do now is for testing, and goes away 3 days after its last entry."])
end

---Ends the sandbox played, for everyone, and goes back to the real data.
function Sandbox.Close()
    local info = Sandbox.Played()
    if not info or not Sandbox.CanEnd(info) then return end
    Sandbox.End(ns.Current.RealGuild(), info.id, ns.Current.Now(), ns.Current.Player())
    Sandbox.Leave(ns.L["Sandbox ended: its entries go away for everyone."])
end
