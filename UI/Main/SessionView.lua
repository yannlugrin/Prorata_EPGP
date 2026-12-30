local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local Lists = ns.Lists
local Current = ns.Current
local Sessions = ns.Sessions

-- A raid shown in a tab: its players with the EP they got, or why not, and its items. The Raid tab shows the group's
-- open session with it, its leader clicking an amount to give the EP; the Raids tab, any raid.
---@class Prorata.SessionViews
local SessionView = {}
ns.SessionView = SessionView

local ROW_HEIGHT = 22
local ICON_LEFT = 4
-- The raid's items: their header and five rows before they scroll, under their label.
local ITEMS_HEIGHT = 4 + 18 + 2 + 5 * ROW_HEIGHT + 4
local ITEMS_LABEL_SPACE = 24
local TIME_WIDTH = 44
local DIMMED = 0.45

local OUTCOMES = {
    need = L["Need"],
    offSpec = L["Off-spec"],
    greed = L["Greed"],
    disenchant = L["Disenchant"],
    bank = L["Bank"],
    given = L["Given"],
    random = L["Random"],
}
local USES = { hunter = L["Hunter"], tank = L["Tank"], offHand = L["Off-hand"] }

-- Short tags, so that a state stays on one line.
SessionView.SKIP_REASONS = {
    offline = L["Offline"],
    zone = L["Other zone"],
    today = L["Rewarded today"],
    withheld = L["Held back"],
    unconfirmed = L["Not confirmed"],
}
local SKIP_REASONS = SessionView.SKIP_REASONS

---@param n number
---@return string
function SessionView.Whole(n)
    return ("%d"):format(math.floor(n + 0.5))
end
local whole = SessionView.Whole

---A player's tags: "Guest" for one who isn't a member, then the reasons.
---@param guild Prorata.Guild
---@param roster string
---@param guid string
---@param ... string?
---@return string
function SessionView.State(guild, roster, guid, ...)
    local parts = {}
    if not ns.Rosters.IsMember(guild, roster, guid) then parts[1] = L["Guest"] end
    for i = 1, select("#", ...) do
        local part = select(i, ...)
        if part then parts[#parts + 1] = part end
    end
    return table.concat(parts, ", ")
end
local state = SessionView.State

---An amount of EP in a row's column, which the leader clicks to give or hold back that EP: white when given, grey
---when not, gold under the mouse while it can be clicked.
---@class Prorata.Amount: Button
---@field tooltip string? what a click does

---@param row Frame
---@param column Prorata.Column
---@param onClick fun(row: Prorata.NamedRow)
---@return Prorata.Amount
function SessionView.CreateAmount(row, column, onClick)
    local amount = CreateFrame("Button", nil, row)
    ---@cast amount Prorata.Amount
    amount:SetPoint("TOPLEFT", row, "TOPRIGHT", column.right - column.width, 0)
    amount:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", column.right, 0)
    local text = amount:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("RIGHT")
    amount:SetFontString(text)
    amount:SetHighlightFontObject("GameFontNormal")
    amount:SetScript("OnClick", function(self) onClick(self:GetParent()) end)
    amount:SetScript("OnEnter", function(self)
        if not self:IsEnabled() or not self.tooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.tooltip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    amount:SetScript("OnLeave", GameTooltip_Hide)
    return amount
end
local createAmount = SessionView.CreateAmount

---@param amount Prorata.Amount
---@param value number
---@param given boolean
---@param tooltip string? what a click does; nil when it can't be clicked
function SessionView.SetAmount(amount, value, given, tooltip)
    local font = given and "GameFontHighlight" or "GameFontDisable"
    amount:SetNormalFontObject(font)
    amount:SetDisabledFontObject(font)
    amount:SetText("+" .. whole(value))
    amount.tooltip = tooltip
    amount:SetEnabled(tooltip ~= nil)
end
local setAmount = SessionView.SetAmount

---What the session gives, in one line: "Session EP 1000, start bonus 100, standby EP 1000".
---@param guild Prorata.Guild
---@param id string
---@return string
function SessionView.AmountsText(guild, id)
    local session = guild.sessions[id]
    local sessionEP, startBonusEP = Sessions.Amounts(guild, id)
    local text = session.standbyEP
        and L["Session EP %s, start bonus %s, standby EP %s"]:format(whole(sessionEP), whole(startBonusEP),
            whole(session.standbyEP))
        or L["Session EP %s, start bonus %s"]:format(whole(sessionEP), whole(startBonusEP))
    return text .. (session.onceADay and "" or (", " .. L["no daily limit"]))
end

---Whether the session's start was undone, which undoes it whole.
---@param guild Prorata.Guild
---@param id string
---@return boolean
function SessionView.Undone(guild, id)
    local session = guild.sessions[id]
    return session.start ~= nil and ns.Ledger.RevertedSet(guild, session.roster)[session.start] == true
end

---Who started the session and when, who leads it, its master looter, and whether it ended or was undone.
---@param guild Prorata.Guild
---@param id string
---@param today boolean the time only, for the raid being played
---@return string
function SessionView.InfoText(guild, id, today)
    local session = guild.sessions[id]
    local starter = ns.Characters.Name(guild, session.startedBy)
    local info = today and L["Started by %s at %s"]:format(starter, date("%H:%M", session.started))
        or L["Started by %s on %s"]:format(starter, ns.Store.FormatDate(session.started, "noYear", true))
    if session.leader ~= session.startedBy then
        info = L["%s, led by %s"]:format(info, ns.Characters.Name(guild, session.leader))
    end
    if session.looter then
        info = L["%s, master looter %s"]:format(info, ns.Characters.Name(guild, session.looter))
    end
    if SessionView.Undone(guild, id) then
        info = L["%s, undone"]:format(info)
    elseif session.ended then
        info = L["%s, ended at %s"]:format(info, date("%H:%M", session.ended))
    end
    return info
end

-- Bank and disenchant: who gets those items, set by a right-click on a player.
local ROLES = { "bank", "disenchant" }
local ROLE_LABELS = { bank = L["Bank"], disenchant = L["Disenchant"] }

---The roles the player has, in the session or, without one, chosen ahead: "Bank", "Disenchant", or nil.
---@param guild Prorata.Guild
---@param session string?
---@param guid string
---@return string? bank
---@return string? disenchant
function SessionView.RoleTags(guild, session, guid)
    return Current.Recipient(guild, session, "bank") == guid and ROLE_LABELS.bank or nil,
        Current.Recipient(guild, session, "disenchant") == guid and ROLE_LABELS.disenchant or nil
end

---Who gets the bank's items and those to disenchant: "Bank: X · Disenchant: Y"; nil with neither.
---@param guild Prorata.Guild
---@param session string?
---@return string?
function SessionView.RecipientsText(guild, session)
    local parts = {}
    for _, role in ipairs(ROLES) do
        local guid = Current.Recipient(guild, session, role --[[@as Prorata.RecipientRole]])
        if guid then parts[#parts + 1] = L["%s: %s"]:format(ROLE_LABELS[role], ns.Characters.Name(guild, guid)) end
    end
    return parts[1] and table.concat(parts, " · ") or nil
end

---A right-click on a player's row: Bank and Disenchant, ticked when they are it; ticking gives them the role,
---unticking takes it off. Only for whoever may set them.
---@param row Frame
---@param memberOf fun(row: Frame): string?, Prorata.GroupMember? their GUID, and the group member to record
---@param sessionOf fun(): string?, boolean the session, nil to choose ahead; whether the player may set them
function SessionView.AddRoleMenu(row, memberOf, sessionOf)
    row:HookScript("OnMouseUp", function(self, button)
        if button ~= "RightButton" or not self:IsMouseOver() then return end
        local guid, member = memberOf(self)
        local session, allowed = sessionOf()
        if not guid or not allowed then return end
        local guild = Current.Guild()
        MenuUtil.CreateContextMenu(self, function(_, root)
            root:CreateTitle(member and member.name or ns.Characters.Name(guild, guid))
            for _, role in ipairs(ROLES) do
                ---@cast role Prorata.RecipientRole
                root:CreateCheckbox(ROLE_LABELS[role], function()
                    return Current.Recipient(guild, session, role) == guid
                end, function()
                    if member then Current.Record(guild, { member }) end
                    local taken = Current.Recipient(guild, session, role) == guid
                    Current.SetRecipient(guild, session, role, (not taken) and guid or nil)
                    ns.Changed()
                end)
            end
        end)
    end)
end

---Whether the player may end the session: still open (not ended, not undone), and they are an officer (Handle EP
---and GP) or its leader. For a raid nobody ended before going to bed.
---@param guild Prorata.Guild
---@param id string?
---@return boolean
function SessionView.CanEnd(guild, id)
    local session = id and guild.sessions[id]
    if not session or session.ended or SessionView.Undone(guild, id) then return false end
    return session.leader == Current.Player() or Current.Can("epgp")
end

---Ends the session after a confirmation; its players keep their EP.
---@param id string
function SessionView.ConfirmEnd(id)
    local guild = Current.Guild()
    if not SessionView.CanEnd(guild, id) then return end
    local session = guild.sessions[id]
    local text = L["End the session on %s led by %s, started %s? Its players keep their EP."]:format(
        guild.rosters[session.roster].name, ns.Characters.Name(guild, session.leader),
        ns.Store.FormatDate(session.started, "long", true))
    StaticPopup_ShowGenericConfirmation((text:gsub("%%", "%%%%")), function()
        if not SessionView.CanEnd(guild, id) then return end
        if Sessions.End(guild, id, Current.Now(), Current.Player()) then
            Current.EndedHere(id)
            ns.Print(L["Session on %s ended."]:format(guild.rosters[session.roster].name))
        end
        ns.Changed()
    end)
end

-- Players -----------------------------------------------------------------------------------------

---A player of the session shown.
---@class Prorata.AttendeeEntry
---@field guid string
---@field name string
---@field class string?
---@field joined number when first seen
---@field atStart boolean
---@field rewarded boolean
---@field undone boolean their entry was undone
---@field earned number the EP got from the session
---@field reason Prorata.SkipReason? why they wait for the EP, while in the group
---@field inGroup boolean
---@field standby boolean? on standby, outside the group
---@field today boolean? on standby, already rewarded by another session that day: nothing to give
---@field skip Prorata.SkipReason? why their part is 0

-- From right to left.
local PLAYER_COLUMNS = {
    { key = "ep", width = 60, label = L["EP"], justify = "RIGHT" },
    { key = "joined", width = 70, label = L["Joined"] },
    { key = "version", width = 130, label = L["Version"] },
    { key = "state", width = 150, label = L["State"] },
}
local playerColumnsWidth = Lists.LayOut(PLAYER_COLUMNS)
local playerColumns = {}
for _, column in ipairs(PLAYER_COLUMNS) do playerColumns[column.key] = column end

-- Items ------------------------------------------------------------------------------------------

-- From right to left.
local ITEM_COLUMNS = {
    { key = "gp", width = 64, label = L["GP"], justify = "RIGHT" },
    { key = "response", width = 170, label = L["Response"], gap = 12 },
    { key = "player", width = 170, label = L["Player"], gap = 12 },
}
local itemColumnsWidth = Lists.LayOut(ITEM_COLUMNS)
local itemColumns = {}
for _, column in ipairs(ITEM_COLUMNS) do itemColumns[column.key] = column end
local ITEM_LEFT = 4 + TIME_WIDTH + 6

---@class Prorata.RaidItemRow: Frame
---@field Time FontString
---@field Name FontString the item
---@field player FontString
---@field response FontString
---@field gp FontString
---@field line Prorata.SessionItem

---The item's tooltip, and when its award was undone, or changed since.
---@param row Prorata.RaidItemRow
local function showItemTooltip(row)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(row.line.entry.item)
    if row.line.undone then GameTooltip:AddLine(L["This award was undone."], GRAY_FONT_COLOR:GetRGB()) end
    if row.line.changed then GameTooltip:AddLine(L["This award was changed since."], GRAY_FONT_COLOR:GetRGB()) end
    GameTooltip:Show()
end

---@param row Prorata.RaidItemRow
---@param line Prorata.SessionItem
local function initItemRow(row, line)
    if not row.Time then
        row.Time = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.Time:SetPoint("LEFT", 4, 0)
        row.Time:SetWidth(TIME_WIDTH)
        row.Time:SetJustifyH("LEFT")
        row.Name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.Name:SetPoint("LEFT", ITEM_LEFT, 0)
        row.Name:SetPoint("RIGHT", row, "RIGHT", -itemColumnsWidth - 4, 0)
        row.Name:SetJustifyH("LEFT")
        row.Name:SetWordWrap(false)
        for _, key in ipairs({ "player", "response", "gp" }) do
            row[key] = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            Lists.Place(row[key], row, itemColumns[key])
            row[key]:SetWordWrap(false)
        end
        row:EnableMouse(true)
        row:SetScript("OnEnter", showItemTooltip)
        row:SetScript("OnLeave", GameTooltip_Hide)
        Lists.OpenCardOnClick(row, function(self) return self.line.entry.players[1] end)
        -- Right-click: the award edited (its winner, outcome, GP and use), by whoever may undo it; on its line as it
        -- stands, not on a version changed since.
        row:HookScript("OnMouseUp", function(self, button)
            if button ~= "RightButton" or not self:IsMouseOver() then return end
            local guild, id = Current.Guild(), self.line.id
            local award = guild.entries[id]
            local roster = award and guild.rosters[award.roster]
            if self.line.undone or self.line.changed or not roster or roster.archived
                or not Current.CanUndo(guild, award) then
                return
            end
            MenuUtil.CreateContextMenu(self, function(_, root)
                root:CreateButton(L["Edit the award"], function() ns.AwardDialog.Edit(id) end)
            end)
        end)
    end
    row.line = line
    local guild, entry = Current.Guild(), line.entry
    local guid = entry.players[1]
    row.Time:SetText(date("%H:%M", entry.time))
    row.Name:SetText(entry.item)
    row.player:SetText(Lists.ClassColoredName(ns.Characters.Name(guild, guid), Lists.ClassOf(guild, guid)))
    local response = OUTCOMES[entry.outcome] or entry.outcome or ""
    if entry.use then response = ("%s, %s"):format(response, USES[entry.use] or entry.use) end
    if line.changed then response = L["%s, changed"]:format(response) end
    if line.undone then response = L["%s, award undone"]:format(response) end
    row.response:SetText(response)
    row.gp:SetText(line.amount and ns.Prices.Show(line.amount) or "")
    for _, region in ipairs({ row.Time, row.Name, row.player, row.response, row.gp }) do
        region:SetAlpha((line.undone or line.changed) and DIMMED or 1)
    end
end

-- A view -----------------------------------------------------------------------------------------

---A session's players and items in a tab.
---@class Prorata.SessionView
---@field id string? the session shown
---@field canManage boolean the player clicks an amount to give the EP: the group's leader, who leads the open session
---@field live boolean the session is open and played by the player's group: who is here and waiting is shown
---@field Players Frame the players' inset
---@field Items Frame the items' inset
---@field ItemsLabel FontString
---@field Recipients FontString who gets the bank's items and those to disenchant, over the players
---@field NoItems FontString
---@field playersBox table
---@field itemsBox table
---@field interactive boolean? the leader may give the EP from it
local View = {}
View.__index = View

---The players' list and the items' list in a panel: the players from `top` down, the items above the footer.
---@param panel Frame
---@param top number the players' top, from the panel's top
---@param interactive boolean? the session's leader gives the EP by clicking an amount
---@return Prorata.SessionView
function SessionView.Create(panel, top, interactive)
    local view = setmetatable({ canManage = false, live = false, interactive = interactive }, View)
    ---@cast view Prorata.SessionView

    ---A click on a waiting player's amount gives them the session's EP.
    ---@param row Prorata.NamedRow
    local function giveEP(row)
        local guid, guild = row.entry.guid, Current.Guild()
        local session = view.id and guild.sessions[view.id]
        if not session or not view.canManage then return end
        if Sessions.Reward(guild, view.id, guid, Current.Now(), Current.Player(), Current.DayStart()) then
            ns.Print((row.entry.standby and L["%s confirmed as standby on %s."] or L["%s gets the session EP on %s."])
                :format(ns.Characters.Name(guild, guid), guild.rosters[session.roster].name))
        end
        ns.Changed()
    end

    local function initPlayerRow(row, entry)
        ---@cast entry Prorata.AttendeeEntry
        if not row.Name then
            Lists.CreateNameRegions(row, ICON_LEFT, playerColumnsWidth)
            row.State = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Lists.Place(row.State, row, playerColumns.state)
            row.State:SetWordWrap(false)
            row.Joined = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Lists.Place(row.Joined, row, playerColumns.joined)
            row.Version = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Lists.Place(row.Version, row, playerColumns.version)
            row.Version:SetWordWrap(false)
            row.Amount = createAmount(row, playerColumns.ep, giveEP)
            Lists.AddHoverHighlight(row, { row.Amount })
            row.Me = Lists.CreateRowMark(row)
            Lists.OpenCardOnClick(row, function(self) return self.entry.guid end)
            SessionView.AddRoleMenu(row, function(self) return self.entry.guid end, function()
                return view.id, view.id ~= nil and Current.CanSetRecipients(Current.Guild(), view.id)
            end)
        end
        row.entry = entry
        local guild = Current.Guild()
        local session = guild.sessions[view.id]
        local live, canManage = view.live, view.canManage
        row.Me:SetShown(entry.guid == Current.Player())
        Lists.SetClassIcon(row.ClassIcon, entry.class)
        row.Name:SetText(Lists.ClassColoredName(entry.name, entry.class))
        local waiting
        if entry.undone then
            waiting = L["Undone"]
        elseif not live then
            -- A raid over, or another group's: why they got nothing.
            waiting = not entry.rewarded and entry.skip and SKIP_REASONS[entry.skip] or nil
        elseif entry.standby and not entry.inGroup then
            -- On call outside the group: confirmed, or why not yet; another raid gave them EP that day.
            waiting = entry.today and SKIP_REASONS.today or entry.skip and SKIP_REASONS[entry.skip] or nil
        elseif not entry.rewarded then
            waiting = entry.inGroup and (entry.reason and SKIP_REASONS[entry.reason] or L["Waiting"]) or L["Absent"]
        end
        row.State:SetText(state(guild, session.roster, entry.guid, entry.standby and L["Standby"] or nil, waiting,
            SessionView.RoleTags(guild, view.id, entry.guid)))
        row.Version:SetText(live and entry.inGroup and ns.Live.VersionText(entry.guid) or "")
        if entry.atStart then
            row.Joined:SetText(L["At start"])
        else
            row.Joined:SetText(date("%H:%M", entry.joined))
        end
        if entry.rewarded then
            setAmount(row.Amount, entry.earned, true, nil)
        elseif not live then
            setAmount(row.Amount, 0, false, nil)
        elseif entry.standby then
            -- What a click gives a standby player: the standby EP.
            setAmount(row.Amount, session.standbyEP or 0, false,
                canManage and not entry.today and L["Click: confirm this standby player."] or nil)
        else
            -- What a click gives: the session EP; the start bonus is given at the start only.
            setAmount(row.Amount, (Sessions.Amounts(guild, view.id)), false,
                canManage and L["Click: give the EP to this player."] or nil)
        end
    end

    local players, _, playersBox = Lists.CreateList(panel, ICON_LEFT + Lists.CLASS_ICON_SIZE + 6, PLAYER_COLUMNS,
        ROW_HEIGHT, "Frame", initPlayerRow)
    players:SetPoint("TOPLEFT", 8, top)
    players:SetPoint("BOTTOMRIGHT", -6, Lists.FOOTER_SPACE + 8 + ITEMS_HEIGHT + ITEMS_LABEL_SPACE)

    local items, itemsHeader, itemsBox = Lists.CreateList(panel, ITEM_LEFT, ITEM_COLUMNS, ROW_HEIGHT, "Frame",
        initItemRow, L["Item"])
    items:SetPoint("BOTTOMLEFT", 8, Lists.FOOTER_SPACE + 8)
    items:SetPoint("BOTTOMRIGHT", -6, Lists.FOOTER_SPACE + 8)
    items:SetHeight(ITEMS_HEIGHT)
    local timeLabel = itemsHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    timeLabel:SetPoint("LEFT", 4, 0)
    timeLabel:SetText(L["Time"])

    -- On the line over the players' list.
    view.Recipients = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    view.Recipients:SetPoint("TOPLEFT", 16, top + 16)
    view.Recipients:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
    view.Recipients:SetJustifyH("LEFT")
    view.Recipients:SetWordWrap(false)

    view.ItemsLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    view.ItemsLabel:SetPoint("BOTTOMLEFT", items, "TOPLEFT", 6, 6)
    view.NoItems = items:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    view.NoItems:SetPoint("CENTER", 0, -10)
    view.NoItems:SetText(L["No item yet."])
    view.Players, view.Items, view.playersBox, view.itemsBox = players, items, playersBox, itemsBox
    return view
end

---@param shown boolean
function View:SetShown(shown)
    for _, region in ipairs({ self.Players, self.Items, self.ItemsLabel }) do region:SetShown(shown) end
    self.Recipients:SetShown(shown and self.Recipients:GetText() ~= nil and self.Recipients:GetText() ~= "")
end

---Shows the session's players and items.
---@param guild Prorata.Guild
---@param id string
---@return number players
---@return number rewarded the players who got EP
function View:Show(guild, id)
    self.id = id
    local session = guild.sessions[id]
    local open = not session.ended and not SessionView.Undone(guild, id)
    local presences = {}
    for _, member in ipairs(Current.GroupMembers()) do presences[member.guid] = member end
    self.live = open and (session.leader == Current.Player() or presences[session.leader] ~= nil)
    self.canManage = self.interactive == true and open and Current.IsLeader() and session.leader == Current.Player()
    local dayStart = Current.DayStart()
    local entries, rewarded = {}, 0
    for guid, player in pairs(Sessions.Players(guild, id)) do
        local presence = presences[guid]
        local entry = {
            guid = guid,
            name = ns.Characters.Name(guild, guid),
            class = Lists.ClassOf(guild, guid),
            joined = player.joined,
            atStart = player.atStart,
            rewarded = not player.skip and not player.undone,
            undone = player.undone,
            earned = player.earned,
            inGroup = presence ~= nil,
            reason = Sessions.Waiting(guild, id, player, presence, dayStart),
            standby = player.standby,
            skip = player.skip,
            -- Once a day: another session gave them EP that day, so a click would be refused.
            today = player.standby and player.skip ~= nil and session.onceADay
                and Sessions.RewardedSince(guild, session.roster, guid, dayStart, player.entry),
        }
        if entry.rewarded then rewarded = rewarded + 1 end
        entries[#entries + 1] = entry
    end
    table.sort(entries, function(a, b) return a.name < b.name end)
    local recipients = SessionView.RecipientsText(guild, id)
    self.Recipients:SetText(recipients or "")
    self.Recipients:SetShown(recipients ~= nil and self.Players:IsShown())
    self.playersBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)

    local loot, given = Sessions.Loot(guild, id), 0
    for _, line in ipairs(loot) do
        if not line.undone and not line.changed then given = given + 1 end
    end
    self.itemsBox:SetDataProvider(CreateDataProvider(loot), ScrollBoxConstants.RetainScrollPosition)
    self.ItemsLabel:SetText(L["Items (%d)"]:format(given))
    self.NoItems:SetShown(loot[1] == nil)
    return #entries, rewarded
end
