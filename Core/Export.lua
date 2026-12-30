local _, ns = ...
---@cast ns Prorata.Namespace

-- The standings and the ledger as text to copy: one line a row, its fields between separators (a comma for a CSV file,
-- a tab to paste into a spreadsheet), quoted when needed. The columns are fixed and named in English, the values
-- plain (codes, not words), so the same ledger always gives the same text. Each roster's and player's name comes with
-- their ID, which a rename doesn't change: a roster's, a character's GUID.

---@class Prorata.Export
local Export = {}
ns.Export = Export

---How an export is made: the game hands its date format and an entry's description.
---@class Prorata.ExportOptions
---@field separator string "," or "\t"
---@field date fun(time: number): string an entry's time as text
---@field describe (fun(guild: Prorata.Guild, entry: Prorata.Entry): string)? an entry as the History tells it

Export.STANDINGS_COLUMNS = { "roster", "roster_id", "rank", "name", "player_id", "class", "member", "ep", "gp", "priority" }
Export.LEDGER_COLUMNS = {
    "roster", "roster_id", "time", "id", "author", "author_id", "kind", "change", "reason", "players", "player_ids", "ep",
    "gp", "percent", "only", "item_id",
    "item", "outcome", "use", "skip", "target", "note", "undone", "amended", "description",
}

---Text without the game's escape sequences: colours, links (their text kept), textures.
---@param text string
---@return string
function Export.Plain(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    return (text:gsub("||", "|"))
end

---A field as written: quoted when it holds the separator, a quote or a line break, its quotes doubled.
---@param value any
---@param separator string
---@return string
function Export.Field(value, separator)
    if value == nil then return "" end
    local text = Export.Plain(tostring(value))
    if text:find(separator, 1, true) or text:find('["\r\n]') then
        text = '"' .. text:gsub('"', '""') .. '"'
    end
    return text
end

---@param fields any[] by column, nil for an empty one
---@param count integer the number of columns
---@param separator string
---@return string
local function line(fields, count, separator)
    local parts = {}
    for i = 1, count do parts[i] = Export.Field(fields[i], separator) end
    return table.concat(parts, separator)
end

---@param columns string[]
---@param rows any[][]
---@param separator string
---@return string
local function lines(columns, rows, separator)
    local list = { line(columns, #columns, separator) }
    for _, row in ipairs(rows) do list[#list + 1] = line(row, #columns, separator) end
    return table.concat(list, "\n") .. "\n"
end

---@param n number
---@return string
local function twoDecimals(n)
    local shown = ("%.2f"):format(n)
    if shown == "-0.00" then return "0.00" end
    return shown
end

---The rosters' standings, in the order given, each by priority: every player in its ledger, members or not.
---@param guild Prorata.Guild
---@param rosters string[]
---@param options Prorata.ExportOptions
---@return string text
---@return integer rows
function Export.Standings(guild, rosters, options)
    local rows = {}
    for _, roster in ipairs(rosters) do
        for rank, standing in ipairs(ns.Standings.List(guild, roster, true)) do
            local character = guild.characters[standing.guid]
            rows[#rows + 1] = {
                guild.rosters[roster].name, roster, rank, standing.name, standing.guid, character and character.class,
                standing.member and "yes" or "no",
                twoDecimals(standing.ep), twoDecimals(standing.gp), twoDecimals(standing.priority),
            }
        end
    end
    return lines(Export.STANDINGS_COLUMNS, rows, options.separator), #rows
end

---The players an entry is for: an undo's or an amend's are its entry's, but an award's amend's: its winner.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return string[]?
local function playersOf(guild, entry)
    local award = entry.kind == "amend" and guild.entries[entry.target]
    if award and ns.Ledger.IsAward(award) then return { ns.Ledger.AwardValues(award, entry).player } end
    for _ = 1, 50 do
        if entry.kind ~= "revert" and entry.kind ~= "amend" then break end
        local target = guild.entries[entry.target]
        if not target then return nil end
        entry = target
    end
    return entry.players
end

---The players' names, in the entry's order, separated by "; ".
---@param guild Prorata.Guild
---@param players string[]?
---@return string?
local function names(guild, players)
    if not players then return nil end
    local list = {}
    for i, guid in ipairs(players) do list[i] = ns.Characters.Name(guild, guid) end
    return table.concat(list, "; ")
end

---The players' GUIDs, in the entry's order, separated by "; ".
---@param players string[]?
---@return string?
local function guids(players)
    return players and table.concat(players, "; ")
end

---An EP entry's or an amend's EP: the amount with the start bonus, 0 for a player skipped.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return string?
local function epOf(guild, entry)
    if entry.kind ~= "ep" and entry.kind ~= "amend" then return nil end
    local target = entry.kind == "amend" and guild.entries[entry.target]
    if target and ns.Ledger.IsAward(target) then return nil end
    if entry.skip then return "0" end
    return ns.Prices.Show((entry.amount or 0) + (entry.bonus or 0))
end

---An award's or a GP correction's GP; an award's amend's, none for an outcome without GP.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return string?
local function gpOf(guild, entry)
    if entry.kind == "gp" then return ns.Prices.Show(entry.amount) end
    local target = entry.kind == "amend" and guild.entries[entry.target]
    local amount = target and ns.Ledger.IsAward(target) and ns.Ledger.AwardValues(target, entry).amount
    return amount and ns.Prices.Show(amount) or nil
end

---The rosters' ledgers, in the order given, each in replay order (the oldest first).
---@param guild Prorata.Guild
---@param rosters string[]
---@param options Prorata.ExportOptions
---@return string text
---@return integer rows
function Export.Ledger(guild, rosters, options)
    local rows = {}
    for _, roster in ipairs(rosters) do
        local name = guild.rosters[roster].name
        local reverted = ns.Ledger.RevertedSet(guild, roster)
        local amends = ns.Ledger.Amends(guild, roster, reverted)
        for _, id in ipairs(ns.Ledger.Entries(guild, roster)) do
            local entry = guild.entries[id]
            -- An award's amend: its award's item.
            local target = entry.kind == "amend" and guild.entries[entry.target]
            local item = entry.item or (target and ns.Ledger.IsAward(target) and target.item) or nil
            local players = playersOf(guild, entry)
            rows[#rows + 1] = {
                name, roster, options.date(entry.time), id, ns.Characters.Name(guild, entry.author), entry.author,
                entry.kind, type(entry.change) == "string" and entry.change or nil, entry.reason, names(guild, players),
                guids(players), epOf(guild, entry), gpOf(guild, entry),
                entry.percent and ns.Prices.Show(entry.percent), entry.only,
                item and item:match("item:(%d+)"), item and (item:match("%[(.-)%]") or item),
                entry.outcome, entry.use, entry.skip, entry.target, entry.note,
                reverted[id] and "yes" or "no", amends[id] and "yes" or "no",
                options.describe and options.describe(guild, entry),
            }
        end
    end
    return lines(Export.LEDGER_COLUMNS, rows, options.separator), #rows
end
