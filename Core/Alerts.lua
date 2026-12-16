local _, ns = ...
---@cast ns Prorata.Namespace

---What the ledger's standing calls for telling (Registry.Status), in chat, every few seconds once the guild is greeted
---and sync is quiet:
---
---- Entries in conflict, not undone: on every client that holds them, once a session per author, after they stayed in
---  conflict a minute (a player's second computer registers its key a few seconds after writing with it).
---- Entries under this character's name signed with another key than this computer's that the ledger doesn't vouch
---  for (neither the root nor endorsed by other players), key entries included: once per key, ever (another computer
---  of theirs, or someone writing as them).
---@class Prorata.Alerts
local Alerts = {}
ns.Alerts = Alerts

local L = ns.L

-- Seconds between two looks, and how long a conflict lasts before it is told: a second computer's key needs an officer
-- and another player to endorse it.
local CHECK_EVERY, LASTING = 30, 600

---@type table<string, number> by author: since when their entries are in conflict (GetTime)
local conflictSince = {}
---@type table<string, true> by author: told this session
local told = {}

---@param text string
local function alert(text)
    ns.Print(RED_FONT_COLOR:WrapTextInColorCode(text))
end

---Tells what the ledger's standing calls for.
function Alerts.Check()
    local guildKey, public = ns.Current.GuildKey(), ns.Keys.Public()
    if guildKey == "none" or not public or not ns.Live.Greeted() or ns.Live.Syncing() then return end
    local guild, me, now = ns.Current.RealGuild(), ns.Current.Player(), GetTime()

    local conflicts = ns.Registry.Conflicts(guild)
    for author in pairs(conflictSince) do
        if not conflicts[author] then conflictSince[author] = nil end
    end
    for author, keys in pairs(conflicts) do
        conflictSince[author] = conflictSince[author] or now
        if not told[author] and author ~= me and now - conflictSince[author] >= LASTING then
            told[author] = true
            local count = 0
            for _, n in pairs(keys) do count = count + n end
            alert(L["Entries under %s's name (%d) are signed with a key not endorsed for them: an officer should check them."]
                :format(ns.Characters.Name(guild, author), count))
        end
    end

    ns.data.seenKeys = ns.data.seenKeys or {}
    local seen = ns.data.seenKeys[me] or {}
    ns.data.seenKeys[me] = seen
    for key, count in pairs(ns.Registry.OtherKeys(guild, me, public)) do
        if not seen[key] then
            seen[key] = true
            alert(L["Entries under your name (%d) were signed with another key than this computer's: if you didn't write them from another computer, tell an officer."]
                :format(count))
        end
    end
end

---Looks every few seconds from now on.
function Alerts.Start()
    C_Timer.NewTicker(CHECK_EVERY, Alerts.Check)
end
