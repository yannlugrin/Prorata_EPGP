local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L

---The /prorata commands: every action, usable in macros.
---@class Prorata.Commands
local Commands = {}
ns.Commands = Commands

local Current = ns.Current

---@param n number
---@return string
local function whole(n)
    return ("%d"):format(math.floor(n + 0.5))
end

---@param t table
---@return integer
local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

---@param t number
---@return string
local function when(t)
    return ns.Store.FormatDate(t, "noYear", true)
end

local REASONS = {
    session = L["session"],
    bonus = L["start bonus"],
    starting = L["starting EP"],
    loot = L["loot"],
    correction = L["correction"],
}

-- Why a player got no session EP.
local SKIP_REASONS = {
    offline = L["offline"],
    zone = L["other zone"],
    today = L["already rewarded today"],
    withheld = L["held back by the leader"],
    unconfirmed = L["standby, not confirmed yet"],
}

-- An award's outcome, as the log and the commands say it.
local OUTCOMES = {
    need = L["need"],
    offSpec = L["off-spec"],
    greed = L["greed"],
    disenchant = L["disenchant"],
    bank = L["bank"],
    given = L["given"],
    random = L["random"],
}

local USES = {
    hunter = L["hunter"],
    tank = L["tank"],
    offHand = L["off-hand"],
}

---An award's outcome and use: "need, tank".
---@param entry Prorata.Entry
---@return string
local function outcomeText(entry)
    local text = OUTCOMES[entry.outcome] or ""
    if entry.use then text = ("%s, %s"):format(text, USES[entry.use] or entry.use) end
    return text
end

---Up to three names, then how many more.
---@param guild Prorata.Guild
---@param players string[]
---@return string
local function names(guild, players)
    local list = {}
    for i = 1, math.min(#players, 3) do list[i] = ns.Characters.Name(guild, players[i]) end
    local text = table.concat(list, ", ")
    if #players > 3 then text = L["%s and %d more"]:format(text, #players - 3) end
    return text
end

-- A roster setting's name, as the Rosters tab shows it.
local SETTING_LABELS = {
    startingEP = L["Starting EP"],
    baseGP = L["Base GP"],
    minEP = L["Minimum EP"],
    sessionEP = L["Session EP"],
    startBonusEP = L["Start bonus"],
    decayPercent = L["Decay %"],
    standbyPercent = L["Standby %"],
    standbyConfirm = L["Standby players confirm"],
}
Commands.SETTING_LABELS = SETTING_LABELS

-- A decay's description, by what it reduces.
local DECAY_FORMATS = {
    both = L["Decay of %s%% for %s"],
    ep = L["EP decay of %s%% for %s"],
    gp = L["GP decay of %s%% for %s"],
}

---One line telling what a ledger entry did.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return string
local function describe(guild, entry)
    if entry.kind == "ep" then
        if entry.skip then
            return L["No session EP for %s (%s)"]:format(names(guild, entry.players), SKIP_REASONS[entry.skip] or entry.skip)
        end
        local why = entry.bonus and L["session and start bonus"] or entry.standby and L["standby"]
            or REASONS[entry.reason] or ""
        return L["%s EP to %s (%s)"]:format(whole(entry.amount + (entry.bonus or 0)), names(guild, entry.players), why)
    elseif entry.kind == "gp" then
        local why = entry.outcome and outcomeText(entry) or REASONS[entry.reason] or ""
        -- At a temporary price, until its price is confirmed.
        if entry.temporary then why = L["%s, temporary price"]:format(why) end
        local text = L["%s GP to %s (%s)"]:format(ns.Prices.Show(entry.amount), names(guild, entry.players), why)
        return entry.item and (text .. " " .. entry.item) or text
    elseif entry.kind == "loot" then
        return L["%s to %s (%s)"]:format(entry.item, names(guild, entry.players), outcomeText(entry))
    elseif entry.kind == "decay" then
        local format = DECAY_FORMATS[entry.only or "both"]
        return format:format(entry.percent, entry.players and names(guild, entry.players) or L["everyone"])
    end
    if entry.kind == "roster" then
        if entry.change == "create" then return L["Roster created: %s"]:format(entry.new) end
        if entry.change == "rename" then return L["Roster renamed from %s to %s"]:format(entry.old, entry.new) end
        if entry.change == "setting" then return L["Setting %s: %s to %s"]:format(SETTING_LABELS[entry.key] or entry.key, entry.old, entry.new) end
        if entry.change == "ruleset" then
            return L["Ruleset: %s to %s"]:format(Current.RulesetName(guild, entry.old), Current.RulesetName(guild, entry.new))
        end
        if entry.change == "add" then return L["Member added: %s"]:format(names(guild, entry.players)) end
        if entry.change == "standby" then return L["Standby added: %s"]:format(names(guild, entry.players)) end
        if entry.change == "unstandby" then return L["Standby removed: %s"]:format(names(guild, entry.players)) end
        if entry.change == "remove" then return L["Member removed: %s"]:format(names(guild, entry.players)) end
        return entry.change == "archive" and L["Roster archived"] or L["Roster brought back"]
    end
    if entry.kind == "session" then
        if entry.change == "start" then
            local text = L["Session started: %s EP, start bonus %s"]:format(whole(entry.sessionEP or 0),
                whole(entry.startBonusEP or 0))
            return entry.onceADay and text or (text .. ", " .. L["no daily limit"])
        end
        if entry.change == "looter" then return L["Master looter of the session taken over"] end
        if entry.change == "recipient" then
            local bank = entry.role == "bank"
            if type(entry.player) ~= "string" then
                return bank and L["Bank of the session: nobody"] or L["Disenchanter of the session: nobody"]
            end
            return (bank and L["Bank of the session: %s"] or L["Disenchanter of the session: %s"]):format(
                ns.Characters.Name(guild, entry.player))
        end
        if entry.change == "mark" then
            local item = type(entry.link) == "string" and entry.link or L["Item %d"]:format(tonumber(entry.itemID) or 0)
            local text = entry.mark == "bank" and L["This raid, %s: to the bank"]
                or entry.mark == "disenchant" and L["This raid, %s: to disenchant"]
                or entry.mark == "roll" and L["This raid, %s: rolled as usual"]
                or entry.mark == "ignore" and L["This raid, %s: ignored"]
                or L["This raid, %s: as its ruleset says"]
            return text:format(item)
        end
        return entry.change == "lead" and L["Session taken over"] or L["Session ended"]
    end
    local target = guild.entries[entry.target]
    if entry.kind == "amend" then
        if not target then return L["Amended: %s"]:format("?") end
        -- The entry as the amend makes it.
        local amended = {}
        for key, value in pairs(target) do amended[key] = value end
        amended.amount, amended.bonus, amended.skip, amended.standby = entry.amount, entry.bonus, entry.skip,
            entry.standby
        -- An award's price confirmed: no longer temporary.
        if target.kind == "gp" then amended.temporary = not entry.confirmed or nil end
        return L["Amended: %s"]:format(describe(guild, amended))
    end
    return L["Undo: %s"]:format(target and describe(guild, target) or "?")
end
-- The History tab says entries as the log does.
Commands.Describe = describe
Commands.Names = names

-- A roster's settings, in the order the Rosters tab shows them.
local SETTING_ORDER = { "startingEP", "baseGP", "minEP", "sessionEP", "startBonusEP", "decayPercent", "standbyPercent",
    "standbyConfirm" }

---An entry as the export tells it: as the History does, a roster's creation with the settings it was made with.
---@param guild Prorata.Guild
---@param entry Prorata.Entry
---@return string
function Commands.DescribeFull(guild, entry)
    local text = describe(guild, entry)
    if entry.kind ~= "roster" or entry.change ~= "create" or type(entry.settings) ~= "table" then return text end
    local parts = {}
    for _, key in ipairs(SETTING_ORDER) do
        local value = entry.settings[key]
        if type(value) == "boolean" then
            parts[#parts + 1] = ("%s: %s"):format(SETTING_LABELS[key], value and L["yes"] or L["no"])
        elseif type(value) == "number" then
            parts[#parts + 1] = ("%s: %s"):format(SETTING_LABELS[key], ns.Prices.Show(value))
        end
    end
    if not parts[1] then return text end
    return ("%s (%s)"):format(text, table.concat(parts, ", "))
end

---The chosen roster, or a message saying how to choose one.
---@return Prorata.Guild guild
---@return string? roster
local function chosenRoster()
    local guild, roster = Current.Guild(), Current.Roster()
    if not roster then ns.Print(L["Choose a roster first: /prorata roster use <name>, or create one: /prorata roster create <name>."]) end
    return guild, roster
end

---The chosen roster when it is active: an archived roster is frozen. Else a message.
---@return Prorata.Guild guild
---@return string? roster
local function activeRoster()
    local guild, roster = chosenRoster()
    if roster and guild.rosters[roster].archived then
        local name = guild.rosters[roster].name
        ns.Print(L["%s is archived, nothing changes in it: /prorata roster archive %s brings it back."]:format(name, name))
        return guild, nil
    end
    return guild, roster
end

---The roster named, archived ones too; the chosen one without a name. Else a message.
---@param name string
---@return Prorata.Guild guild
---@return string? roster
local function namedOrChosenRoster(name)
    if name == "" then return chosenRoster() end
    local guild = Current.Guild()
    local roster = ns.Rosters.FindByName(guild, name)
    if not roster then ns.Print(L["No roster named %s."]:format(name)) end
    return guild, roster
end

local ROSTER_ERRORS = {
    name = L["A roster name has 1 to 40 characters."],
    taken = L["Another roster already has this name."],
}

-- Rosters ----------------------------------------------------------------------------------------

---@type table<string, fun(rest: string)>
local rosterCommands = {}

---Prints the rosters, the chosen one marked, and the chosen one's settings. The archived ones only with "all", but the
---chosen one always.
---@param includeArchived boolean
local function listRosters(includeArchived)
    local guild, chosen = Current.Guild(), Current.Roster()
    local all = ns.Rosters.List(guild, true)
    if #all == 0 then
        ns.Print(L["No roster yet: /prorata roster create <name>."])
        return
    end
    local hidden = 0
    for _, id in ipairs(all) do
        local roster = guild.rosters[id]
        if includeArchived or not roster.archived or id == chosen then
            local marks = {}
            if id == chosen then marks[#marks + 1] = L["chosen"] end
            if roster.archived then marks[#marks + 1] = L["archived"] end
            ns.Print(#marks > 0 and ("%s (%s)"):format(roster.name, table.concat(marks, ", ")) or roster.name)
        else
            hidden = hidden + 1
        end
    end
    if hidden > 0 then ns.Print(L["%d archived, hidden: /prorata roster all shows them."]:format(hidden)) end
    if chosen then
        local settings, parts = guild.rosters[chosen].settings, {}
        for _, key in ipairs({ "startingEP", "baseGP", "minEP", "sessionEP", "startBonusEP", "decayPercent" }) do
            parts[#parts + 1] = ("%s %s"):format(key, settings[key])
        end
        ns.Print(L["Settings: %s"]:format(table.concat(parts, ", ")))
        -- The ruleset, once there is a choice.
        if #ns.Rulesets.List(guild) > 1 then
            local _, ruleset = ns.Rulesets.OfRoster(guild, chosen)
            ns.Print(L["Ruleset: %s"]:format(Current.RulesetName(guild, ruleset)))
        end
    end
end

---Whether the player's guild rank has the permission; else says so.
---@param key Prorata.Permission
---@return boolean
local function permitted(key)
    if Current.Can(key) then return true end
    ns.Print(Current.Denied(key))
    return false
end

rosterCommands[""] = function() listRosters(false) end
rosterCommands.all = function() listRosters(true) end

rosterCommands.create = function(rest)
    if not permitted("rosters") then return end
    local guild = Current.Guild()
    local id, err = ns.Rosters.Create(guild, rest, Current.Now(), Current.Player())
    if not id then
        ns.Print(ROSTER_ERRORS[err])
        return
    end
    Current.SetRoster(id)
    ns.Print(L["Roster %s created and chosen."]:format(guild.rosters[id].name))
end

rosterCommands.use = function(rest)
    local guild = Current.Guild()
    local id = ns.Rosters.FindByName(guild, rest)
    if not id then
        ns.Print(L["No roster named %s."]:format(rest))
        return
    end
    Current.SetRoster(id)
    ns.Print(L["Roster %s chosen."]:format(guild.rosters[id].name))
end

rosterCommands.rename = function(rest)
    if not permitted("rosters") then return end
    local guild, roster = activeRoster()
    if not roster then return end
    local ok, err = ns.Rosters.Rename(guild, roster, rest, Current.Now(), Current.Player())
    ns.Print(ok and L["Roster renamed %s."]:format(guild.rosters[roster].name) or ROSTER_ERRORS[err])
end

---/prorata roster archive [name]: archives the roster named, the chosen one without a name, or brings it back.
rosterCommands.archive = function(rest)
    if not permitted("rosters") then return end
    local guild, roster = namedOrChosenRoster(rest)
    if not roster then return end
    local archived = not guild.rosters[roster].archived
    if not ns.Rosters.SetArchived(guild, roster, archived, Current.Now(), Current.Player()) then
        ns.Print(L["A session is open on %s: end it first with /prorata end."]:format(guild.rosters[roster].name))
        return
    end
    ns.Print((archived and L["Roster %s archived."] or L["Roster %s no longer archived."]):format(guild.rosters[roster].name))
end

---/prorata roster delete [name] says what deleting the roster named, the chosen one without a name, removes;
---/prorata roster delete [name] confirm deletes it. Only an archived roster.
rosterCommands.delete = function(rest)
    if not permitted("rosters") then return end
    -- "confirm" alone, or as the last word after the name.
    local lower = rest:lower()
    local confirm = lower == "confirm" or lower:sub(-8) == " confirm"
    local typed = confirm and rest:sub(1, #rest - 7):match("^(.-)%s*$") or rest
    local guild, roster = namedOrChosenRoster(typed)
    if not roster then return end
    local name = guild.rosters[roster].name
    if not guild.rosters[roster].archived then
        ns.Print(L["Archive %s first: /prorata roster archive %s."]:format(name, name))
        return
    end
    if not confirm then
        local members, entries, sessions = ns.Rosters.Contents(guild, roster)
        ns.Print(L["Deleting %s removes its %d members, %d ledger entries and %d sessions, and can't be undone. Type /prorata roster delete %s confirm to delete it."]:format(
            name, members, entries, sessions, name))
        return
    end
    local wasChosen = Current.Roster() == roster
    ns.Rosters.Delete(guild, roster, Current.Now(), Current.Player())
    if wasChosen then Current.SetRoster(nil) end
    ns.Print(L["Roster %s deleted."]:format(name))
end

rosterCommands.set = function(rest)
    if not permitted("rosters") then return end
    local guild, roster = activeRoster()
    if not roster then return end
    local typed, value = rest:match("^(%S+)%s+(%S+)$")
    local key
    for name in pairs(ns.Rosters.DEFAULT_SETTINGS) do
        if typed and name:lower() == typed:lower() then key = name end
    end
    if not key then
        ns.Print(L["Usage: /prorata roster set <setting> <number>; the settings: startingEP, baseGP, minEP, sessionEP, startBonusEP, decayPercent, standbyPercent, standbyConfirm (0 or 1)."])
        return
    end
    local ok = ns.Rosters.SetSetting(guild, roster, key, tonumber(value), Current.Now(), Current.Player())
    ns.Print(ok and L["%s set to %s."]:format(key, value) or L["Not a valid value for %s."]:format(key))
end

---/prorata roster ruleset <name>: the chosen roster uses that ruleset; without a name, lists the rulesets.
rosterCommands.ruleset = function(rest)
    local guild = Current.Guild()
    if rest == "" then
        local _, used = ns.Rulesets.OfRoster(guild, Current.Roster())
        for _, id in ipairs(ns.Rulesets.List(guild)) do
            local name = Current.RulesetName(guild, id)
            ns.Print(id == used and Current.Roster() and L["%s (active)"]:format(name) or name)
        end
        return
    end
    if not permitted("rosters") then return end
    -- "confirm" as the last word after the name.
    local confirm = rest:lower():sub(-8) == " confirm"
    local typed = confirm and rest:sub(1, #rest - 7):match("^(.-)%s*$") or rest
    local roster
    guild, roster = activeRoster()
    if not roster then return end
    local id = ns.Rulesets.FindByName(guild, typed, L["Default"])
    if not id then
        ns.Print(L["No ruleset named %s: /prorata roster ruleset lists them."]:format(typed))
        return
    end
    local _, old = ns.Rulesets.OfRoster(guild, roster)
    -- Another ruleset changes the price of every item awarded from now on: said before, to be sure.
    if id ~= old and not confirm then
        local name = Current.RulesetName(guild, id)
        ns.Print(L["Changing the ruleset of %s from %s to %s changes the GP of the items awarded from now on; past awards keep theirs. Be careful with this change. Type /prorata roster ruleset %s confirm to change it."]
            :format(guild.rosters[roster].name, Current.RulesetName(guild, old), name, name))
        return
    end
    ns.Rosters.SetRuleset(guild, roster, id, Current.Now(), Current.Player())
    ns.Print(L["%s uses the ruleset %s."]:format(guild.rosters[roster].name, Current.RulesetName(guild, id)))
    ns.Changed()
end

---Adds the player named, the target without a name, or the whole group with "raid".
rosterCommands.add = function(rest)
    if not permitted("rosters") then return end
    local guild, roster = activeRoster()
    if not roster then return end
    local players
    if rest:lower() == "raid" then
        players = Current.Record(guild, Current.GroupMembers())
    else
        local guid = Current.FindPlayer(guild, rest)
        if not guid then
            ns.Print(L["No player found: give a name, or target the player."])
            return
        end
        players = { guid }
    end
    local now, me = Current.Now(), Current.Player()
    for _, guid in ipairs(players) do
        if ns.Rosters.AddMember(guild, roster, guid, now, me) then
            ns.Print(L["%s added to %s."]:format(ns.Characters.Name(guild, guid), guild.rosters[roster].name))
        else
            ns.Print(L["%s is already a member."]:format(ns.Characters.Name(guild, guid)))
        end
    end
end

rosterCommands.remove = function(rest)
    if not permitted("rosters") then return end
    local guild, roster = activeRoster()
    if not roster then return end
    local guid = Current.FindPlayer(guild, rest)
    if not guid then
        ns.Print(L["No player found: give a name, or target the player."])
        return
    end
    if ns.Rosters.RemoveMember(guild, roster, guid, Current.Now(), Current.Player()) then
        ns.Print(L["%s removed from %s."]:format(ns.Characters.Name(guild, guid), guild.rosters[roster].name))
    else
        ns.Print(L["%s is not a member."]:format(ns.Characters.Name(guild, guid)))
    end
end

-- Sessions ---------------------------------------------------------------------------------------

---Whether this player may start or end a session: the group's leader; alone, to try it.
---@return boolean
local function leaderOnly()
    if Current.IsLeader() then return true end
    ns.Print(L["Only the group's leader starts and ends sessions."])
    return false
end

---/prorata start [nolimit]: opens a session on the chosen roster with the group, once two group members witness it.
---The session EP goes once a day to each player, unless "nolimit". The group's leader, whatever their guild rank.
local function startSession(rest)
    local guild, roster = activeRoster()
    if not roster then return end
    local onceADay = rest:lower() ~= "nolimit"
    local open = ns.Sessions.OpenBy(guild, Current.Player())
    if open then
        ns.Print(L["You already have a session open, on %s: /prorata end ends it."]:format(guild.rosters[guild.sessions[open].roster].name))
        return
    end
    -- A group, its leader, master loot, then the witnesses: the first one missing.
    local problem = Current.StartProblem()
    if problem then
        ns.Print(problem)
        return
    end
    local asked = Current.StartSession(roster, onceADay, nil, nil, function(id, skipped, members)
        if not id or type(skipped) ~= "table" then
            if skipped == "witnesses" then
                ns.Print(L["The session didn't start: two other group members with Prorata, on other accounts, must witness it."])
            end
            ns.Changed()
            return
        end
        local sessionEP, startBonusEP = ns.Sessions.Amounts(guild, id)
        ns.Print(L["Session started on %s: %d players get %s EP, and %s EP of start bonus."]:format(
            guild.rosters[roster].name, #members - count(skipped), whole(sessionEP), whole(startBonusEP)))
        local list = {}
        for _, member in ipairs(members or {}) do
            if skipped[member.guid] then list[#list + 1] = ("%s (%s)"):format(member.name, SKIP_REASONS[skipped[member.guid]]) end
        end
        if #list > 0 then
            ns.Print(L["No session EP yet for: %s. /prorata reward <name> gives it."]:format(table.concat(list, ", ")))
        end
        ns.Changed()
    end)
    if asked then
        ns.Print(L["Waiting for two group members to witness the start."])
        ns.Changed()
    end
end

---/prorata reward [name]: gives the session EP of this player's open session, on any roster, to a player it skipped.
local function rewardPlayer(rest)
    if not leaderOnly() then return end
    local guild, me = Current.Guild(), Current.Player()
    local id = ns.Sessions.OpenBy(guild, me)
    if not id then
        ns.Print(L["You have no open session."])
        return
    end
    local guid = Current.FindPlayer(guild, rest)
    if not guid then
        ns.Print(L["No player found: give a name, or target the player."])
        return
    end
    local name = ns.Characters.Name(guild, guid)
    local ok, err = ns.Sessions.Reward(guild, id, guid, Current.Now(), me, Current.DayStart())
    if ok then
        ns.Print(L["%s gets the session EP on %s."]:format(name, guild.rosters[guild.sessions[id].roster].name))
    elseif err == "rewarded" then
        ns.Print(L["%s already got this session's EP."]:format(name))
    elseif err == "today" then
        ns.Print(L["%s already got EP from another raid today."]:format(name))
    else
        ns.Print(L["%s hasn't been in your session."]:format(name))
    end
end

---/prorata end: ends this player's open session, on any roster.
local function endSession()
    if not leaderOnly() then return end
    local guild = Current.Guild()
    local id = ns.Sessions.OpenBy(guild, Current.Player())
    if not id then
        ns.Print(L["You have no open session."])
        return
    end
    if ns.Sessions.End(guild, id, Current.Now(), Current.Player()) then Current.EndedHere(id) end
    ns.Print(L["Session on %s ended."]:format(guild.rosters[guild.sessions[id].roster].name))
end

-- EP, GP, decay, undo ----------------------------------------------------------------------------

---/prorata ep <amount> [name|raid]: EP to a player, the target, or the whole group; negative to take some away.
local function giveEP(rest)
    if not permitted("epgp") then return end
    local guild, roster = activeRoster()
    if not roster then return end
    local amount, who = rest:match("^(%-?%d+)%s*(.-)%s*$")
    amount = tonumber(amount)
    if not amount or amount == 0 then
        ns.Print(L["Usage: /prorata ep <amount> [name, or raid; the target without one]"])
        return
    end
    local players
    if who:lower() == "raid" then
        players = Current.Record(guild, Current.GroupMembers())
    else
        local guid = Current.FindPlayer(guild, who)
        players = guid and { guid }
    end
    if not players then
        ns.Print(L["No player found: give a name, or target the player."])
        return
    end
    local id = ns.Ledger.AwardEP(guild, roster, players, amount, "correction", Current.Now(), Current.Player())
    if id then ns.Print(describe(guild, guild.entries[id])) end
end

---/prorata gp <amount> [name]: a GP correction for a player or the target, negative to take some away. Items are
---awarded with /prorata award.
local function chargeGP(rest)
    if not permitted("epgp") then return end
    local guild, roster = activeRoster()
    if not roster then return end
    if rest:find("|H", 1, true) then
        ns.Print(L["An item is awarded with /prorata award <item link> [outcome] [name]."])
        return
    end
    local amount, who = rest:match("^(%-?%d+)%s*(.-)%s*$")
    amount = tonumber(amount)
    if not amount or amount == 0 then
        ns.Print(L["Usage: /prorata gp <amount> [name; the target without one]"])
        return
    end
    local guid = Current.FindPlayer(guild, who)
    if not guid then
        ns.Print(L["No player found: give a name, or target the player."])
        return
    end
    local id = ns.Ledger.ChargeGP(guild, roster, guid, amount, "correction", Current.Now(), Current.Player())
    if id then ns.Print(describe(guild, guild.entries[id])) end
end

---/prorata item <item link> [GP [temp]|reset]: the item's price; with a number (2 decimals at most), sets it in place of
---the formula's, temporary with temp (confirmed by setting it again without), its awards at a temporary price brought to
---it; reset puts the formula's back. In the ruleset of your open session's roster, else of the chosen roster.
local function itemPrice(rest)
    local guild = Current.Guild()
    local ruleset, rulesetId = Current.Ruleset(guild)
    local item = rest:match("|c.-|h|r") or rest:match("|H.-|h.-|h")
    local id = Current.ItemID(item)
    local after = item and rest:gsub(item:gsub("%p", "%%%0"), "", 1):match("^%s*(.-)%s*$")
    local temporary
    if after then
        local number, word = after:match("^(%S+)%s+(%S+)$")
        if word and word:lower() == "temp" then after, temporary = number, true end
    end
    local value = after and ns.Prices.Parse(after)
    if not id or (after ~= "" and after:lower() ~= "reset" and not value) then
        ns.Print(L["Usage: /prorata item <item link> [GP, GP temp for a temporary price, or reset for the formula's]"])
        return
    end
    if after ~= "" and not permitted("config") then return end
    -- The messages name the item; with several rulesets, the one meant too.
    local link = item
    if #ns.Rulesets.List(guild) > 1 then item = ("%s (%s)"):format(item, Current.RulesetName(guild, rulesetId)) end
    if value then
        local _, fixed = Current.SetItemPrice(guild, rulesetId, id, value, temporary)
        ns.Print((temporary and L["%s: temporary price set to %s GP, whatever its use."]
            or L["%s: price set to %s GP, whatever its use."]):format(item, ns.Prices.Show(value)))
        if fixed > 0 then ns.Print(L["Awards at a temporary price brought to it: %d."]:format(fixed)) end
        return
    end
    if after ~= "" then
        Current.SetItemPrice(guild, rulesetId, id, nil)
        ns.Print(L["%s: back to the formula."]:format(item))
    end
    local price = Current.Price(ruleset, link)
    local _, record = ns.Prices.ItemPrice(ruleset, id)
    if record then
        ns.Print((record.temporary and L["%s: %s GP, temporary, set by %s on %s."] or L["%s: %s GP, set by %s on %s."])
            :format(item, price, ns.Characters.Name(guild, record.by), when(record.at)))
    elseif price then
        ns.Print(L["%s: %s, set by the formula."]:format(item, Current.FormulaPriceText(ruleset, link)))
    else
        ns.Print(L["No price for %s: /prorata item %s <GP> sets one."]:format(item, link))
    end
end

-- The words /prorata award takes for each outcome.
local OUTCOME_WORDS = { need = "need", offspec = "offSpec", greed = "greed", disenchant = "disenchant", de = "disenchant",
    bank = "bank" }

---/prorata award <item link> [need|offspec|greed|disenchant|bank] [name]: the item to a player, need by default, at its
---price for that outcome and the winner's use (hunter by class, tank by group role); in your open session's roster, else
---the chosen one. Without a name, the award window opens on the item and the outcome; without anything, empty.
local function award(rest)
    local item = rest:match("|c.-|h|r") or rest:match("|H.-|h.-|h")
    if rest ~= "" and not item then
        ns.Print(L["Usage: /prorata award [<item link> [need|offspec|greed|disenchant|bank] [name]]"])
        return
    end
    local after = item and rest:gsub(item:gsub("%p", "%%%0"), "", 1):match("^%s*(.-)%s*$") or ""
    local word, who = after:match("^(%S*)%s*(.-)$")
    local outcome = OUTCOME_WORDS[word:lower()]
    if not outcome then outcome, who = "need", after end
    local guild = Current.Guild()
    -- The session this player leads or is master looter of: there, no guild rank is needed.
    local session = ns.Sessions.RoleOf(guild, Current.Player())
    if not session and not permitted("epgp") then return end
    if who == "" then
        ns.AwardDialog.Open(item, outcome)
        return
    end
    local roster
    if session then
        roster = guild.sessions[session].roster
    else
        guild, roster = activeRoster()
        if not roster then return end
    end
    local guid = Current.FindPlayer(guild, who)
    if not guid then
        ns.Print(L["No player found with this name."])
        return
    end

    local amount, use
    if outcome ~= "disenchant" and outcome ~= "bank" then
        local ruleset = ns.Rulesets.OfRoster(guild, roster)
        local info = Current.Item(item)
        use = info and Current.Use(guild, ruleset, guid, info.slot, outcome)
        local price, set = Current.Price(ruleset, item, use)
        if not price then
            ns.Print(L["No price for %s: /prorata item %s <GP> sets one."]:format(item, item))
            return
        end
        -- A price set by hand is the same whatever the use.
        if set then use = nil end
        amount = ns.Prices.ForOutcome(ns.Prices.Settings(ruleset), price, outcome)
    end
    local opens = ns.Sessions.Open(guild, roster)
    local open = session or opens[#opens]
    local id = ns.Ledger.Award(guild, roster, guid, item, outcome, amount, Current.Now(), Current.Player(),
        { use = use, session = open,
            temporary = amount and Current.IsTemporary(ns.Rulesets.OfRoster(guild, roster), item) or nil })
    if id then ns.Print(describe(guild, guild.entries[id])) end
end

---/prorata decay shows the last decay; /prorata decay confirm runs the roster's decay.
local function decay(rest)
    local guild, roster = activeRoster()
    if not roster then return end
    local data = guild.rosters[roster]
    local percent = data.settings.decayPercent
    if percent <= 0 then
        ns.Print(L["This roster's decay is 0%: /prorata roster set decayPercent <number>."])
        return
    end
    if rest:lower() ~= "confirm" then
        local last = ns.Ledger.LastDecay(guild, roster)
        ns.Print(L["Last decay of %s: %s. Type /prorata decay confirm to reduce everyone's EP and GP by %s%%."]:format(
            data.name, last and when(last) or L["never"], percent))
        return
    end
    if not permitted("epgp") then return end
    local id = ns.Ledger.Decay(guild, roster, percent, Current.Now(), Current.Player())
    if id then ns.Print(describe(guild, guild.entries[id])) end
end

---The roster's last session that can be undone whole: its start entry's ID.
---@param guild Prorata.Guild
---@param roster string
---@return string? id
local function lastSession(guild, roster)
    local ids = ns.Ledger.Entries(guild, roster)
    local reverted = ns.Ledger.RevertedSet(guild, roster)
    local chains = ns.Ledger.Chains(guild, roster, reverted, ids)
    for i = #ids, 1, -1 do
        local entry = guild.entries[ids[i]]
        if ns.Ledger.IsSessionStart(entry) and ns.Ledger.CanRevert(guild, ids[i], reverted, chains) then return ids[i] end
    end
end

---/prorata undo session [confirm]: shows, then undoes, the chosen roster's last session whole: its EP, amends, awards
---and loot. A guild rank that handles EP and GP.
---@param guild Prorata.Guild
---@param roster string
---@param confirmed boolean
local function undoSession(guild, roster, confirmed)
    local start = lastSession(guild, roster)
    if not start then
        ns.Print(L["No session to undo in this roster."])
        return
    end
    local entry = guild.entries[start]
    local text = ("%s, %s"):format(when(entry.time), describe(guild, entry))
    if not confirmed then
        ns.Print(L["Last session of %s: %s. Type /prorata undo session confirm to undo it whole: its EP, amends, awards and loot."]
            :format(guild.rosters[roster].name, text))
        return
    end
    if not permitted("epgp") then return end
    ns.Ledger.Revert(guild, start, Current.Now(), Current.Player())
    ns.Print(L["Undone: %s"]:format(text))
end

---/prorata undo: reverts the last entry this player wrote in the chosen roster, with a guild rank that handles EP and
---GP, or in an open session they lead or are master looter of. /prorata undo session: the last session, whole.
---@param rest string
local function undo(rest)
    local guild, roster = activeRoster()
    if not roster then return end
    local word, after = (rest or ""):lower():match("^(%S*)%s*(.-)$")
    if word == "session" then
        undoSession(guild, roster, after == "confirm")
        return
    end
    local last = ns.Ledger.LastByAuthor(guild, roster, Current.Player())
    if not last then
        ns.Print(L["Nothing of yours to undo in this roster."])
        return
    end
    if not Current.CanUndo(guild, guild.entries[last]) and not permitted("epgp") then return end
    ns.Ledger.Revert(guild, last, Current.Now(), Current.Player())
    ns.Print(L["Undone: %s"]:format(describe(guild, guild.entries[last])))
end

-- Reading ----------------------------------------------------------------------------------------

---/prorata standings [all]: the chosen roster's standings in chat.
local function standings(rest)
    local guild, roster = chosenRoster()
    if not roster then return end
    local list = ns.Standings.List(guild, roster, rest:lower() == "all")
    ns.Print(L["Standings of %s:"]:format(guild.rosters[roster].name))
    if #list == 0 then
        ns.Print(L["No one in this roster yet."])
        return
    end
    local settings = ns.Prices.Settings((ns.Rulesets.OfRoster(guild, roster)))
    for i, s in ipairs(list) do
        local line = L["%d. %s: EP %s, GP %s, priority %s"]:format(i, s.name, whole(s.ep), ns.Prices.Format(settings, s.gp),
            ("%.2f"):format(s.priority))
        local marks = {}
        if not s.member then marks[#marks + 1] = s.attending and L["guest"] or L["not a member"] end
        if s.belowMinEP then marks[#marks + 1] = L["below the minimum EP"] end
        ns.Print(#marks > 0 and ("%s (%s)"):format(line, table.concat(marks, ", ")) or line)
    end
end

---/prorata log: the chosen roster's last ten entries, the newest first.
local function log()
    local guild, roster = chosenRoster()
    if not roster then return end
    local ids = ns.Ledger.Entries(guild, roster)
    if #ids == 0 then
        ns.Print(L["The ledger of this roster is empty."])
        return
    end
    local skipped = ns.Ledger.Skipped(guild, roster, ids)
    for i = #ids, math.max(1, #ids - 9), -1 do
        local entry = guild.entries[ids[i]]
        local line = ("%s %s: %s"):format(when(entry.time), ns.Characters.Name(guild, entry.author), describe(guild, entry))
        if entry.note then line = ("%s (%s)"):format(line, entry.note) end
        local skip = skipped[ids[i]]
        if skip == true then
            line = L["%s (undone)"]:format(line)
        elseif skip then
            -- Given once per player: an earlier entry already counted it for them.
            local players = {}
            for guid in pairs(skip) do players[#players + 1] = guid end
            table.sort(players)
            line = L["%s (already counted for %s)"]:format(line, names(guild, players))
        end
        ns.Print(line)
    end
end

-- Keys -------------------------------------------------------------------------------------------

---A character's name: as the guild's data last saw it, else from the guild list (an endorser who wrote nothing), else
---its GUID.
---@param guild Prorata.Guild
---@param guid string
---@return string
function Commands.CharacterName(guild, guid)
    if guild.characters[guid] then return ns.Characters.Name(guild, guid) end
    for _, member in ipairs(ns.Current.GuildMembers()) do
        if member.guid == guid then return member.name end
    end
    return guid
end

---The names of endorsements' players, each one whose rank is an officer's marked, the witness too when it is one:
---"Okrag Sorn (officer), Bank Storn"; nil for none.
---@param guild Prorata.Guild
---@param endorsements Prorata.Endorsement[]?
---@return string?
function Commands.Endorsers(guild, endorsements)
    local list = {}
    local function add(e)
        local name = Commands.CharacterName(guild, e.by)
        list[#list + 1] = ns.Registry.IsOfficer(guild, e.rank) and L["%s (officer)"]:format(name) or name
    end
    for _, e in ipairs(endorsements or {}) do
        if e.officer then add(e.officer) end
        add(e)
    end
    return list[1] and table.concat(list, ", ") or nil
end

---A registered key's state, in words, and who endorsed it: its full key entry's endorsers, else its last one's.
---@param guild Prorata.Guild
---@param record Prorata.KeyRecord
---@return string state
---@return string? endorsers
function Commands.KeyState(guild, record)
    local state = record.full and L["fully endorsed"]
        or record.root and L["the guild's first key"]
        or L["waiting for an officer's and a witness's endorsement"]
    local last = guild.entries[record.full or record.entries[#record.entries]]
    return state, Commands.Endorsers(guild, last and last.endorsements)
end

---Prints the keys registered in the guild played, with their state and who endorsed them, then this character's own
---when it isn't registered yet.
local function keys()
    local guildKey = ns.Current.GuildKey()
    if guildKey == "none" then
        ns.Print(L["Keys are registered in a guild only."])
        return
    end
    local guild = ns.Current.Guild()
    local lines = {}
    for guid, list in pairs(guild.keys or {}) do
        for key, record in pairs(list) do
            local state, endorsers = Commands.KeyState(guild, record)
            local text = L["%s, key %s: %s"]:format(Commands.CharacterName(guild, guid), key:sub(1, 8), state)
            if endorsers then text = text .. " " .. L["(endorsed by %s)"]:format(endorsers) end
            lines[#lines + 1] = text
        end
    end
    table.sort(lines)
    ns.Print(L["Keys registered in %s:"]:format(GetGuildInfo("player") or guildKey))
    if not lines[1] then ns.Print(L["none"]) end
    for _, line in ipairs(lines) do ns.Print(line) end
    local public = ns.Keys.Public()
    if public and not ns.Registry.Record(guild, ns.Current.Player(), public) then
        ns.Print(L["Your key %s isn't registered in this guild yet."]:format(public:sub(1, 8)))
    end
    local held = Commands.Endorsers(guild, ns.Endorsing.Held())
    if held then ns.Print(L["Endorsements of your key waiting for its key entry: %s."]:format(held)) end
    local given = ns.Endorsing.Given()
    if given[1] then ns.Print(L["Endorsements you gave this session: %s."]:format(table.concat(given, ", "))) end
end

-- Dispatch ---------------------------------------------------------------------------------------

local function help()
    for _, line in ipairs({
        "/prorata — " .. L["open or close the window"],
        "/prorata roster [all] — " .. L["the rosters and the chosen one's settings; all shows the archived ones too"],
        "/prorata roster create|use|rename <name> — " .. L["create, choose or rename a roster"],
        "/prorata roster archive [name] — " .. L["archive a roster, the chosen one without a name, or bring it back"],
        "/prorata roster delete [name] — " .. L["delete an archived roster, the chosen one without a name"],
        "/prorata roster set <setting> <number> — " .. L["change a setting of the chosen roster"],
        "/prorata roster ruleset [name] [confirm] — " .. L["the chosen roster uses that ruleset; without a name, the rulesets"],
        "/prorata roster add|remove [name] — " .. L["add or remove a player, the target without a name; add raid adds the group"],
        "/prorata start [nolimit] | end — " .. L["start a session with the group, or end yours; nolimit gives the session EP to players already rewarded today"],
        "/prorata reward [name] — " .. L["give the session EP to a player it skipped: offline, in another zone, or rewarded today"],
        "/prorata standby [add|remove <name>] — " .. L["the chosen roster's standby list, or add or remove a player; the target without a name"],
        "/prorata standby confirm — " .. L["confirm you are there as a standby player, for any character of your account"],
        "/prorata standby clear [confirm] — " .. L["take everyone off the chosen roster's standby list"],
        "/prorata ep <amount> [name|raid] — " .. L["give EP, or take it with a negative amount"],
        "/prorata gp <amount> [name] — " .. L["correct GP, or take some away with a negative amount; items go through award"],
        "/prorata item <item> [GP [temp]|reset] — " .. L["an item's price; with a number, set it in place of the formula's (temp: a temporary price, confirmed by setting it again without); reset puts the formula's back"],
        "/prorata award [<item> [need|offspec|greed|disenchant|bank] [name]] — " .. L["award an item to a player at its price for that outcome; disenchant and bank cost nothing; without a name, opens the award window"],
        "/prorata loot — " .. L["open or close the loot window"],
        "/prorata decay — " .. L["the last decay, and how to run one"],
        "/prorata undo — " .. L["undo your last entry in the chosen roster"],
        "/prorata undo session — " .. L["undo the chosen roster's last session whole"],
        "/prorata standings [all] — " .. L["the standings; all shows the players who aren't members too"],
        "/prorata log — " .. L["the last ten entries"],
        "/prorata settings — " .. L["open the settings"],
        "/prorata player [name] — " .. L["open a player's card, the target without a name"],
        "/prorata export [ledger] — " .. L["the chosen roster's standings, or its ledger, as text to copy into a spreadsheet"],
        "/prorata import — " .. L["paste a standings export: its rosters, members, EP and GP"],
        "/prorata sync — " .. L["what sync knows: the guild, the heads sent, the messages received"],
        "/prorata keys — " .. L["the keys registered in the guild, and who endorsed them"],
        "/prorata sandbox [start | join [n] | leave | end confirm] — " .. L["test without touching the real data"],
    }) do
        -- The chat reads "|" as the start of an escape sequence ("|r" ends a colour): "||" shows one.
        ns.Print((line:gsub("|", "||")))
    end
end

---/prorata standby: the chosen roster's standby list and the standby parts waiting for confirmation; add or remove a
---player (a rank that handles EP and GP); confirm: this account's standby players are there.
---@param rest string
local function standby(rest)
    local word, who = rest:match("^(%S*)%s*(.-)$")
    word = word:lower()
    if word == "confirm" then
        local confirmed = Current.ConfirmStandby()
        if confirmed[1] == nil then
            ns.Print(L["Nothing of yours to confirm: no open session has you on standby."])
            return
        end
        local guild = Current.Guild()
        for _, part in ipairs(confirmed) do
            ns.Print(L["%s confirmed as standby on %s."]:format(ns.Characters.Name(guild, part.guid),
                guild.rosters[guild.sessions[part.session].roster].name))
        end
        return
    end
    local guild, roster = activeRoster()
    if not roster then return end
    local dayStart = Current.DayStart()
    if word == "clear" then
        if not permitted("epgp") then return end
        local listed = #ns.Rosters.Standby(guild, roster, dayStart)
        if listed == 0 then
            ns.Print(L["No player on standby in %s."]:format(guild.rosters[roster].name))
        elseif who:lower() ~= "confirm" then
            ns.Print(L["%d players are on standby in %s. Type /prorata standby clear confirm to take them all off the list."]
                :format(listed, guild.rosters[roster].name))
        elseif ns.Rosters.ClearStandby(guild, roster, Current.Now(), Current.Player(), dayStart) then
            ns.Print(L["Standby list of %s cleared: %d players taken off."]:format(guild.rosters[roster].name, listed))
        end
        return
    end
    if word == "add" or word == "remove" then
        if not permitted("epgp") then return end
        local guid = Current.FindPlayer(guild, who)
        if not guid then
            ns.Print(L["No player found: give a name, or target the player."])
            return
        end
        local ok, err = ns.Rosters.SetStandby(guild, roster, guid, word == "add", Current.Now(), Current.Player(),
            dayStart)
        local name = ns.Characters.Name(guild, guid)
        if ok then
            ns.Print((word == "add" and L["%s is on standby in %s."] or L["%s is no longer on standby in %s."])
                :format(name, guild.rosters[roster].name))
        elseif err == "unchanged" then
            ns.Print((word == "add" and L["%s is already on standby in %s."] or L["%s isn't on standby in %s."])
                :format(name, guild.rosters[roster].name))
        end
        return
    end
    local list = ns.Rosters.Standby(guild, roster, dayStart)
    if list[1] == nil then
        ns.Print(L["No player on standby in %s."]:format(guild.rosters[roster].name))
    else
        ns.Print(L["On standby in %s: %s"]:format(guild.rosters[roster].name, names(guild, list)))
    end
end

---/prorata sandbox: the sandboxes going on and the one played; start, join (the newest, or by its number), leave, end.
---@param rest string
local function sandbox(rest)
    local Sandbox = ns.Sandbox
    if Current.GuildKey() == "none" then
        ns.Print(L["Sandboxes are for a guild."])
        return
    end
    local word, arg = rest:match("^(%S*)%s*(.-)$")
    word = word:lower()
    local list, played = Sandbox.List(Current.RealGuild(), Current.Now()), Sandbox.Played()
    if word == "start" then
        if played then
            ns.Print(L["You play a sandbox already: /prorata sandbox leave first."])
        elseif permitted("rosters") then
            Sandbox.Begin()
        end
    elseif word == "join" then
        local info = list[tonumber(arg) or 1]
        if not info then
            ns.Print(L["No sandbox going on."])
            return
        end
        Sandbox.Join(info.id)
        ns.Print(L["You play %s."]:format(Sandbox.Label(info)))
    elseif word == "leave" then
        if played then Sandbox.Leave(L["You see the real data again."]) end
    elseif word == "end" then
        if not played then
            ns.Print(L["You play no sandbox."])
        elseif not Sandbox.CanEnd(played) then
            ns.Print(L["Only who started it, or a rank that manages the rosters, ends a sandbox."])
        elseif arg:lower() ~= "confirm" then
            ns.Print(L["Type /prorata sandbox end confirm to end it: its entries go away for everyone."])
        else
            Sandbox.Close()
        end
    else
        ns.Print(played and L["You play %s."]:format(Sandbox.Label(played)) or L["You see the real data."])
        for i, info in ipairs(list) do ns.Print(("%d. %s"):format(i, Sandbox.Label(info))) end
        if not list[1] then ns.Print(L["No sandbox going on."]) end
    end
end

---@type table<string, fun(rest: string)>
local commands = {
    roster = function(rest)
        local sub, args = rest:match("^(%S*)%s*(.-)%s*$")
        local fn = rosterCommands[sub:lower()]
        if fn then fn(args) else help() end
    end,
    start = startSession,
    reward = rewardPlayer,
    standby = standby,
    ["end"] = endSession,
    ep = giveEP,
    gp = chargeGP,
    award = award,
    item = itemPrice,
    loot = function() ns.LootView.ToggleLootWindow() end,
    decay = decay,
    undo = undo,
    standings = standings,
    log = log,
    settings = function() ns.SettingsPanel.Open() end,
    player = function(rest)
        local guid = ns.Current.FindPlayer(ns.Current.Guild(), rest)
        if guid then
            ns.PlayerCard.Open(guid)
        else
            ns.Print(L["No player found: give a name, or target the player."])
        end
    end,
    export = function(rest)
        ns.ExportDialog.Open(rest:lower() == "ledger" and "ledger" or "standings", ns.Current.Roster())
    end,
    import = function() ns.ImportDialog.Open() end,
    sync = function() ns.Live.Report() end,
    keys = keys,
    sandbox = sandbox,
}

---Runs a /prorata command line.
---@param input string?
function Commands.Run(input)
    local command, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
    command = command:lower()
    if command == "" then
        ns.Main.Toggle()
        return
    end
    local fn = commands[command]
    if fn then fn(rest) else help() end
    -- The window shows the change.
    ns.Changed()
end
