local _, ns = ...
---@cast ns Prorata.Namespace

---Importing standings: the text a standings export gives (Export.Standings, tabs or commas), pasted back. Each roster
---named is made when it doesn't exist; its members are added; then each player's EP and GP are brought to the
---values exported, by one correction each, noted "Imported" (the starting EP or a balance held already counted).
---@class Prorata.Import
local Import = {}
ns.Import = Import

---A player's line of an import.
---@class Prorata.ImportRow
---@field roster string the roster's name
---@field guid string
---@field name string
---@field class string?
---@field member boolean
---@field ep number
---@field gp number

---A line's fields, split on the separator; a field between quotes may hold it, its quotes doubled.
---@param line string
---@param separator string
---@return string[]
local function fields(line, separator)
    local list, i, n = {}, 1, #line
    while i <= n + 1 do
        if line:sub(i, i) == '"' then
            local value, j = {}, i + 1
            while j <= n do
                local c = line:sub(j, j)
                if c == '"' then
                    if line:sub(j + 1, j + 1) == '"' then
                        value[#value + 1] = '"'
                        j = j + 2
                    else
                        j = j + 1
                        break
                    end
                else
                    value[#value + 1] = c
                    j = j + 1
                end
            end
            list[#list + 1] = table.concat(value)
            local next = line:find(separator, j, true)
            i = next and next + 1 or n + 2
        else
            local next = line:find(separator, i, true)
            list[#list + 1] = line:sub(i, (next or n + 1) - 1)
            i = next and next + 1 or n + 2
        end
    end
    return list
end

---The players of a standings export, by roster. Nil with what is wrong: no header line of a standings export, or no
---player.
---@param text string
---@return Prorata.ImportRow[]? rows
---@return "header"|"empty"? error
function Import.Parse(text)
    -- An edit box shows "|" as "||".
    text = text:gsub("||", "|"):gsub("\r\n", "\n"):gsub("\r", "\n")
    local lines = {}
    for line in text:gmatch("[^\n]+") do
        if line:match("%S") then lines[#lines + 1] = line end
    end
    if not lines[1] then return nil, "empty" end
    local separator = lines[1]:find("\t", 1, true) and "\t" or ","
    local columns = {}
    for i, name in ipairs(fields(lines[1], separator)) do columns[name:match("^%s*(.-)%s*$")] = i end
    for _, name in ipairs({ "roster", "name", "player_id", "member", "ep", "gp" }) do
        if not columns[name] then return nil, "header" end
    end
    local rows = {}
    for i = 2, #lines do
        local values = fields(lines[i], separator)
        local guid = values[columns.player_id]
        local ep, gp = tonumber(values[columns.ep]), tonumber(values[columns.gp])
        local roster = values[columns.roster]
        if type(guid) == "string" and guid:match("^Player%-") and ep and gp and roster and roster ~= "" then
            rows[#rows + 1] = {
                roster = roster, guid = guid, name = values[columns.name] or guid,
                class = columns.class and values[columns.class] ~= "" and values[columns.class] or nil,
                member = values[columns.member] == "yes", ep = ep, gp = gp,
            }
        end
    end
    if not rows[1] then return nil, "empty" end
    return rows
end

---The rosters an import names, in order, each with its number of players.
---@param rows Prorata.ImportRow[]
---@return { name: string, players: integer }[]
function Import.Rosters(rows)
    local list, byName = {}, {}
    for _, row in ipairs(rows) do
        local item = byName[row.roster]
        if not item then
            item = { name = row.roster, players = 0 }
            byName[row.roster] = item
            list[#list + 1] = item
        end
        item.players = item.players + 1
    end
    return list
end

---Imports the rows: the rosters made when missing, the members added, each player's EP and GP corrected to the values
---exported. An archived roster of that name is left alone.
---@param guild Prorata.Guild
---@param rows Prorata.ImportRow[]
---@param now number
---@param author string
---@return integer players the players whose EP or GP was corrected, or who were added
---@return string[] skipped the rosters left alone: archived
function Import.Apply(guild, rows, now, author)
    local done, skipped, byRoster, order = 0, {}, {}, {}
    for _, row in ipairs(rows) do
        if not byRoster[row.roster] then
            byRoster[row.roster] = {}
            order[#order + 1] = row.roster
        end
        local list = byRoster[row.roster]
        list[#list + 1] = row
    end
    local note = { note = "Imported" }
    for _, name in ipairs(order) do
        local id = ns.Rosters.FindByName(guild, name) or ns.Rosters.Create(guild, name, now, author)
        if not id or guild.rosters[id].archived then
            skipped[#skipped + 1] = name
        else
            local members, changed = {}, {}
            for _, row in ipairs(byRoster[name]) do
                ns.Characters.Record(guild, row.guid, row.name, row.class)
                local held = guild.rosters[id].members[row.guid]
                if row.member and not (held and held.active) then
                    members[#members + 1] = row.guid
                    changed[row.guid] = true
                end
            end
            if members[1] then ns.Rosters.AddMembers(guild, id, members, now, author) end
            local balances = ns.Standings.Balances(guild, id)
            for _, row in ipairs(byRoster[name]) do
                local balance = balances[row.guid] or { ep = 0, gp = 0 }
                local ep, gp = row.ep - balance.ep, row.gp - balance.gp
                if math.abs(ep) >= 0.005 then
                    ns.Ledger.AwardEP(guild, id, { row.guid }, ep, "correction", now, author, note)
                    changed[row.guid] = true
                end
                if math.abs(gp) >= 0.005 then
                    ns.Ledger.ChargeGP(guild, id, row.guid, gp, "correction", now, author, note)
                    changed[row.guid] = true
                end
            end
            for _ in pairs(changed) do done = done + 1 end
        end
    end
    return done, skipped
end
