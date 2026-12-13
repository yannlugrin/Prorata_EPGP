local addonName, ns = ...
---@cast ns Prorata.Namespace

---@class Prorata.Store
local Store = {}
ns.Store = Store

---Account-wide saved data (ProrataDB.global).
---@class Prorata.Data
---@field guilds table<string, Prorata.Guild> each guild's data, by guild key: "club:<guild club ID>", "none" outside a guild
---@field chosenRosters table<string, string> the roster chosen for the commands, by guild key
---@field key { seed: string, public: string }? the account's key pair, in hexadecimal, made at the first login (Keys)

---One guild's data: what its officers share.
---@class Prorata.Guild
---@field characters table<string, Prorata.Character> by GUID
---@field rosters table<string, Prorata.Roster> by roster ID
---@field entries table<string, Prorata.Entry> the ledger, by entry ID: append-only
---@field sessions table<string, Prorata.Session> by session ID
---@field deletedRosters table<string, { at: number, by: string }> by roster ID: when and by whom, so a deletion can be shared
---@field rulesets table<string, Prorata.Ruleset>? by ruleset ID, the default one under Rulesets.DEFAULT: read them with
---Rulesets.All, which makes it
---@field deletedRulesets table<string, { at: number, by: string }>? by ruleset ID: when and by whom, so a deletion can be
---shared
---@field priceSettings table? before rulesets: moved to the default ruleset
---@field itemPrices table<number, Prorata.ItemPrice>? before rulesets: moved to the default ruleset
---@field permissions table<Prorata.Permission, Prorata.PermissionSetting>? the lowest rank allowed for each permission
---changed from Permissions.DEFAULT_RANK

---Settings (ProrataDB.profile; one "Default" profile shared by every character).
---@class Prorata.Settings
---@field launcher { hide: boolean, showInCompartment: boolean, minimapPos: number? } LibDBIcon's own format: the minimap button and the add-on compartment entry
---@field loot { threshold: integer, answerTime: integer } the loot window: the lowest item quality it takes from the
---game's loot window; the seconds the players have to answer
---@field dateFormat Prorata.DateFormat how dates are written

Store.DEFAULTS = {
    global = {
        guilds = {},
        chosenRosters = {},
    },
    profile = {
        launcher = { hide = false, showInCompartment = true },
        loot = { threshold = 4, answerTime = 30 },
        dateFormat = "dmy",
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

---An empty guild data table.
---@return Prorata.Guild
function Store.NewGuild()
    return { characters = {}, rosters = {}, entries = {}, sessions = {}, deletedRosters = {} }
end

---Sets ns.db, ns.data and ns.settings. Call on ADDON_LOADED.
function Store.Init()
    local db = LibStub("AceDB-3.0"):New(addonName .. "DB", Store.DEFAULTS, true)
    ns.db = db
    ns.data = db.global
    ns.settings = db.profile
end
