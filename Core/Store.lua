local addonName, ns = ...
---@cast ns Prorata.Namespace

---@class Prorata.Store
local Store = {}
ns.Store = Store

---Account-wide saved data (ProrataDB.global).
---@class Prorata.Data
---@field guilds table<string, Prorata.Guild> each guild's data, by guild key: "club:<guild club ID>", "none" outside a guild
---@field chosenRosters table<string, string> the roster chosen for the commands, by guild key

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

Store.DEFAULTS = {
    global = {
        guilds = {},
        chosenRosters = {},
    },
    profile = {
        launcher = { hide = false, showInCompartment = true },
        loot = { threshold = 4, answerTime = 30 },
    },
}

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
