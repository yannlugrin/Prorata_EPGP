local addonName, ns = ...
---@cast ns Prorata.Namespace

---@class Prorata.Store
local Store = {}
ns.Store = Store

---Account-wide saved data (ProrataDB.global).
---@class Prorata.Data
---@field guilds table<string, Prorata.Guild> each guild's data, by guild key: "club:<guild club ID>", "none" outside a guild
---@field chosenRosters table<string, string> the roster chosen for the tabs and the commands, by guild key; forgotten at
---login
---@field favoriteRosters table<string, string> by character GUID: the roster chosen at login, in place of the first
---they are a member of
---@field key { seed: string, public: string }? the account's key pair, in hexadecimal, made at the first login (Keys)
---@field seenKeys table<string, table<string, true>>? by character GUID: the other keys than this account's seen
---signing entries under their name, told once (Alerts)
---@field format integer? the data format, Store.DATA_VERSION; the guilds' data of another one is reset, with the
---keys seen, which named its entries
---@field version integer? the data format of the development builds, before `format`: dropped
---@field sandboxModes table<string, string>? by guild key: the sandbox this account plays (Sandbox)
---@field perf table[]? the sync timing of the last logins, the latest first (Perf)

---One guild's data. The ledger is what its members share; the rosters, rulesets, permissions and sessions are made
---from it, and rebuilt from it at every load (State): they are never changed otherwise.
---@class Prorata.Guild
---@field characters table<string, Prorata.Character> by GUID
---@field entries table<string, Prorata.Entry> the ledger, by entry ID: append-only
---@field sessions table<string, Prorata.Session> by session ID, its start's; made from the ledger
---@field rosters table<string, Prorata.Roster> by roster ID; made from the ledger
---@field deletedRosters table<string, { at: number, by: string }> by roster ID: when and by whom; made from the ledger
---@field rulesets table<string, Prorata.Ruleset> by ruleset ID, the default one under Rulesets.DEFAULT; made from the
---ledger: read them with Rulesets.All, which makes the default one
---@field deletedRulesets table<string, { at: number, by: string }> by ruleset ID: when and by whom; made from the ledger
---@field permissions table<Prorata.Permission, Prorata.PermissionSetting> the lowest rank allowed for each permission
---changed from Permissions.DEFAULT_RANK; made from the ledger
---@field checked table<string, true>? by entry ID: the entries whose signature checked (Ledger.Confirm), and this account's
---own once signed
---@field recipients table? dropped: who got bank and disenchant, kept here before sessions shared them
---@field sandboxEntries table<string, Prorata.Entry>? by entry ID: the sandboxes' entries, kept apart from the ledger
---(Sandbox)
---@field sandbox string? a sandbox's view (Sandbox.View): the sandbox's ID; not saved
---@field real Prorata.Guild? a sandbox's view: the real guild; not saved
---@field rejected table<string, Prorata.Removed|true>? by entry ID: entries removed for a bad signature, refused from then
---on (Ledger.Reject): their author, time, kind and roster; true from earlier builds
---@field keys table<string, table<string, Prorata.KeyRecord>> by character GUID, then public key: the keys registered by
---key entries; made from the ledger (Registry)
---@field alone table<string, { session: string, at: number }>? by character GUID: since when (server time) the player
---has been out of any group while leading that session, which ends after 30 minutes (Current); not shared
---@field endorsing table<string, { key: string, held: Prorata.Endorsement[] }>? by character GUID: the endorsements this
---account holds for that character's key, checked, until its key entry is written (Endorsing); not shared
---@field root string? the root key entry's ID: the first one, an officer's, which needs no endorsement; made from the
---ledger (Registry)

---Settings (ProrataDB.profile; one "Default" profile shared by every character).
---@class Prorata.Settings
---@field launcher { hide: boolean, showInCompartment: boolean, minimapPos: number? } LibDBIcon's own format: the minimap button and the add-on compartment entry
---@field loot { threshold: integer, answerTime: integer, fillTrades: boolean, showMasterLooter: boolean } the loot
---window: the lowest item quality it takes from the game's loot window; the seconds the players have to answer; a trade
---with a winner gets their items from your bags by itself; the master looter's loot opens by itself
---@field dateFormat Prorata.DateFormat how dates are written
---@field diagnostics boolean whether sync diagnostics are recorded (Perf, the Diagnostic page)

Store.DEFAULTS = {
    global = {
        guilds = {},
        chosenRosters = {},
        favoriteRosters = {},
    },
    profile = {
        launcher = { hide = false, showInCompartment = true },
        loot = { threshold = 4, answerTime = 30, fillTrades = true, showMasterLooter = true },
        dateFormat = "dmy",
        diagnostics = false,
    },
}

-- Dates ------------------------------------------------------------------------------------------

---Day first (31/12/2026), month first (12/31/2026) or year first (2026-12-31).
---@alias Prorata.DateFormat "dmy"|"mdy"|"ymd"
---With the year (31/12/2026), with its last two digits (31/12/26), or without (31/12).
---@alias Prorata.DateStyle "long"|"short"|"noYear"

-- In the setting's order.
Store.DATE_FORMATS = { "dmy", "mdy", "ymd" }

local DATE_PATTERNS = {
    dmy = { long = "%d/%m/%Y", short = "%d/%m/%y", noYear = "%d/%m" },
    mdy = { long = "%m/%d/%Y", short = "%m/%d/%y", noYear = "%m/%d" },
    ymd = { long = "%Y-%m-%d", short = "%y-%m-%d", noYear = "%m-%d" },
}

---The date() pattern of a date in a format, the setting's without one; the time after it, 24-hour, with `withTime`.
---@param style Prorata.DateStyle
---@param withTime boolean?
---@param format Prorata.DateFormat?
---@return string
function Store.DatePattern(style, withTime, format)
    local patterns = DATE_PATTERNS[format or (ns.settings and ns.settings.dateFormat)] or DATE_PATTERNS.dmy
    local pattern = patterns[style]
    return withTime and pattern .. " %H:%M" or pattern
end

---A time as the setting writes dates.
---@param t number
---@param style Prorata.DateStyle
---@param withTime boolean?
---@return string
function Store.FormatDate(t, style, withTime)
    return date(Store.DatePattern(style, withTime), t)
end

-- The data format, in the saved data's `format` (its earlier `version` counted the development builds'). Another one
-- is reset: the guilds' data and the rosters chosen go, the account's key stays. 1: a chain per roster and one for the
-- guild (Ledger.Scope).
Store.DATA_VERSION = 1

---The guild's key in the saved data ("club:<ID>"); nil for a guild table that isn't saved.
---@param guild Prorata.Guild
---@return string?
function Store.KeyOf(guild)
    guild = guild.real or guild
    for key, data in pairs(ns.data and ns.data.guilds or {}) do
        if data == guild then return key end
    end
end

---An empty guild data table.
---@return Prorata.Guild
function Store.NewGuild()
    local guild = { characters = {}, entries = {}, sessions = {} }
    ns.State.Rebuild(guild)
    return guild
end

---Sets ns.db, ns.data and ns.settings, and makes each guild's rosters, rulesets and permissions from its ledger. Call
---on ADDON_LOADED.
function Store.Init()
    local db = LibStub("AceDB-3.0"):New(addonName .. "DB", Store.DEFAULTS, true)
    ns.db = db
    ns.data = db.global
    ns.settings = db.profile
    if ns.data.format ~= Store.DATA_VERSION then
        ns.data.guilds, ns.data.chosenRosters, ns.data.favoriteRosters = {}, {}, {}
        -- The keys seen signing entries the reset drops: told again if those entries come back.
        ns.data.seenKeys = nil
        ns.data.version = nil
        ns.data.format = Store.DATA_VERSION
    end
    for _, guild in pairs(ns.data.guilds) do
        -- Who got bank and disenchant, kept by each loot window before sessions shared them: gone.
        guild.recipients = nil
        ns.Sandbox.Prune(guild, GetServerTime())
        ns.State.Rebuild(guild)
    end
end
