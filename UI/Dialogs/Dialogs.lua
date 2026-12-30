local _, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L

-- What the dialogs share: the frame, labelled lines, fields, dropdowns, buttons, the preview list.
---@class Prorata.Dialogs
local Dialogs = {}
ns.Dialogs = Dialogs

Dialogs.SIDE = 16
-- Where a line's control starts, right of its label.
Dialogs.CONTROL_LEFT = 100
Dialogs.ROW_HEIGHT = 20
Dialogs.BOTTOM = 14
local BUTTON_MIN_WIDTH = 96
-- The game's text field draws its border left of its frame; a skinned one draws it on the frame.
local UNSKINNED_INPUT_INSET = 6

---A dialog: the game's flat panel with its title and close button, moved by its title bar, closed by Escape, in front
---of the other dialog when opened or clicked.
---@param name string the frame's name, for UISpecialFrames
---@param title string
---@param width number
---@param height number
---@return table dialog the DefaultPanelFlatTemplate frame
function Dialogs.Create(name, title, width, height)
    local dialog = CreateFrame("Frame", name, UIParent, "DefaultPanelFlatTemplate")
    dialog:SetSize(width, height)
    dialog:SetPoint("CENTER")
    dialog:SetFrameStrata("DIALOG")
    -- Over the other dialog, whole, when opened or clicked.
    dialog:SetToplevel(true)
    dialog:HookScript("OnShow", dialog.Raise)
    dialog:SetTitle(title)
    dialog:SetMovable(true)
    dialog:SetClampedToScreen(true)
    dialog:EnableMouse(true)
    dialog:Hide()
    dialog.TitleContainer:EnableMouse(true)
    dialog.TitleContainer:RegisterForDrag("LeftButton")
    dialog.TitleContainer:SetScript("OnDragStart", function() dialog:StartMoving() end)
    dialog.TitleContainer:SetScript("OnDragStop", function() dialog:StopMovingOrSizing() end)
    dialog.CloseButton = CreateFrame("Button", nil, dialog, "UIPanelCloseButtonDefaultAnchors")
    table.insert(UISpecialFrames, name)
    ns.Skin.Apply(function(S)
        S.Shell(dialog)
        S.CloseButton(dialog.CloseButton)
    end)
    return dialog
end

---A line's label at the dialog's left, `y` below its top; the line's controls go at CONTROL_LEFT, on its middle.
---@param dialog Frame
---@param text string
---@param y number
---@return FontString
function Dialogs.AddLabel(dialog, text, y)
    local label = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("LEFT", dialog, "TOPLEFT", Dialogs.SIDE, y)
    label:SetText(text)
    return label
end

---Places a control on a line, at CONTROL_LEFT.
---@param control Region
---@param dialog Frame
---@param y number the line's middle, below the dialog's top
function Dialogs.Place(control, dialog, y)
    control:SetPoint("LEFT", dialog, "TOPLEFT", Dialogs.CONTROL_LEFT, y)
end

---Places a text field on a line, its border lined up with the dropdowns at CONTROL_LEFT, skinned or not.
---@param input EditBox
---@param dialog Frame
---@param y number the line's middle, below the dialog's top
---@param stretch boolean? up to the dialog's right side
function Dialogs.PlaceInput(input, dialog, y, stretch)
    local function place(inset)
        input:ClearAllPoints()
        input:SetPoint("LEFT", dialog, "TOPLEFT", Dialogs.CONTROL_LEFT + inset, y)
        if stretch then input:SetPoint("RIGHT", dialog, "TOPRIGHT", -Dialogs.SIDE, y) end
    end
    place(UNSKINNED_INPUT_INSET)
    ns.Skin.Apply(function() place(0) end)
end

---A text field of the game's look; Enter and Escape leave it.
---@param parent Frame
---@param width number
---@param maxLetters integer
---@param numeric boolean? digits only
---@return EditBox
function Dialogs.CreateInput(parent, width, maxLetters, numeric)
    local input = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    input:SetSize(width, Dialogs.ROW_HEIGHT)
    input:SetAutoFocus(false)
    input:SetMaxLetters(maxLetters)
    if numeric then input:SetNumeric(true) end
    input:SetScript("OnEnterPressed", input.ClearFocus)
    input:SetScript("OnEscapePressed", input.ClearFocus)
    ns.Skin.Apply(function(S) S.EditBox(input) end)
    return input
end

-- The game's field draws its border 5 pixels left of its text, but its right border on its right edge: a number
-- aligned right gets as much room as on the left.
local RIGHT_TEXT_INSET = 6

---Aligns a field's text right, a margin before the game's right border; skinned, the skin's own margins.
---@param input EditBox
function Dialogs.AlignRight(input)
    input:SetJustifyH("RIGHT")
    local skinned = false
    -- At once when the skin is already handed over, after the field's own skin otherwise.
    ns.Skin.Apply(function()
        skinned = true
        -- Left alone if the skin set margins of its own.
        local left, right, top, bottom = input:GetTextInsets()
        if left == 0 and right == RIGHT_TEXT_INSET and top == 0 and bottom == 0 then input:SetTextInsets(0, 0, 0, 0) end
    end)
    if not skinned then input:SetTextInsets(0, RIGHT_TEXT_INSET, 0, 0) end
end

local NOTE_LETTERS = 100

---The Note line, required: the dialog refreshes as it is typed, to enable its button.
---@param dialog table
---@param y number the line's middle, below the dialog's top
---@return EditBox
function Dialogs.CreateNote(dialog, y)
    Dialogs.AddLabel(dialog, L["Note"], y)
    local note = Dialogs.CreateInput(dialog, 0, NOTE_LETTERS)
    Dialogs.PlaceInput(note, dialog, y, true)
    note:SetScript("OnTextChanged", function(_, userInput)
        if userInput then dialog:Refresh() end
    end)
    return note
end

---The note typed, without spaces around it; empty when there is none.
---@param note EditBox
---@return string
function Dialogs.NoteText(note)
    return (note:GetText():match("^%s*(.-)%s*$"))
end

local CHECKBOX_SIZE, SKINNED_CHECKBOX_SIZE = 24, 16
-- The unskinned box has a margin inside its frame; the skinned one is drawn on its edge.
local CHECKBOX_MARGIN = 4
local SKINNED_CHECKBOX_LABEL_GAP = 6

---A checkbox of UICheckButtonTemplate, its label in Text.
---@class Prorata.Checkbox : CheckButton
---@field Text FontString

---A checkbox of the game's look, its box's left edge at the point given, skinned or not; its label clicks it too.
---@param parent Frame
---@param text string
---@param relativeTo Region
---@param relativePoint string
---@param x number
---@param y number
---@return Prorata.Checkbox
function Dialogs.CreateCheckbox(parent, text, relativeTo, relativePoint, x, y)
    local checkbox = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    checkbox:SetSize(CHECKBOX_SIZE, CHECKBOX_SIZE)
    checkbox:SetPoint("LEFT", relativeTo, relativePoint, x - CHECKBOX_MARGIN, y)
    checkbox.Text:SetText(text)
    checkbox.Text:SetFontObject("GameFontHighlight")
    ns.Lists.ClickableLabel(checkbox)
    ns.Skin.Apply(function(S)
        S.Checkbox(checkbox)
        checkbox:SetSize(SKINNED_CHECKBOX_SIZE, SKINNED_CHECKBOX_SIZE)
        checkbox:ClearAllPoints()
        checkbox:SetPoint("LEFT", relativeTo, relativePoint, x, y)
        checkbox.Text:SetPoint("LEFT", checkbox, "RIGHT", SKINNED_CHECKBOX_LABEL_GAP, 0)
        ns.Lists.ClickableLabel(checkbox)
    end)
    return checkbox
end

---A dropdown of the game's look.
---@param parent Frame
---@param width number
---@return table dropdown the WowStyle1DropdownTemplate
function Dialogs.CreateDropdown(parent, width)
    local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
    dropdown:SetWidth(width)
    ns.Skin.Apply(function(S) S.Dropdown(dropdown) end)
    return dropdown
end

---A button of the game's look, at least BUTTON_MIN_WIDTH wide.
---@param parent Frame
---@param text string
---@return Button
function Dialogs.CreateButton(parent, text)
    local button = ns.Lists.CreateButton(parent, text)
    Dialogs.FitButton(button)
    return button
end

---Sizes a button to its text, after SetText.
---@param button Button
function Dialogs.FitButton(button)
    button:SetWidth(math.max(BUTTON_MIN_WIDTH, button:GetTextWidth() + 40))
end

---The value after a change and the change itself: "2030 (+50)".
---@param value number after the change
---@param change number
---@param format (string|fun(n: number): string)? "%d" (rounded) by default
---@param changeFormat (string|fun(n: number): string)? the change's, the value's by default
---@return string
function Dialogs.Changed(value, change, format, changeFormat)
    local function shower(f)
        f = f or "%d"
        if type(f) == "function" then return f end
        return function(n)
            if f == "%d" then n = math.floor(n + 0.5) end
            return f:format(n)
        end
    end
    local show = shower(format)
    if math.abs(change) < 0.005 then return show(value) end
    local sign = change > 0 and "+" or "-"
    return ("%s (%s%s)"):format(show(value), sign, shower(changeFormat or format)(math.abs(change)))
end

-- Names ------------------------------------------------------------------------------------------

---Asks for a name in the game's popup, then calls back with it.
---@param text string the question, a %s for the name given
---@param name string? the name given, ready to type over
---@param accept string the button's text
---@param callback fun(name: string)
function Dialogs.AskName(text, name, accept, callback)
    local data = { text = text, text_arg1 = name, acceptText = accept, maxLetters = 40, callback = callback }
    StaticPopup_ShowCustomGenericInputBox(data)
    local dialog = name and StaticPopup_FindVisible("GENERIC_INPUT_BOX", data)
    if dialog then
        dialog:GetEditBox():SetText(name)
        dialog:GetEditBox():HighlightText()
    end
end

---A completion of a name: the name, and its priority, which sets its colour and label in the game's box.
---@class Prorata.Completion
---@field name string
---@field priority number an Enum.AutoCompletePriority

---Whether a name starts with the text typed, or one of its words does: "jo" finds "John Smith", "sm" too.
---@param name string
---@param lower string the text typed, lower case
---@return boolean
function Dialogs.NameMatches(name, lower)
    name = name:lower()
    return name:sub(1, #lower) == lower or name:find(" " .. lower, 1, true) ~= nil
end

---Gives a text field the game's name completion (as for whispers). Without it in the game, the field works as is.
---@param input EditBox
---@param source fun(text: string, max: number): Prorata.Completion[] the names for the text typed, best first
---@param onPick fun(name: string) a name picked in the completion box
---@param onEnter fun(text: string)? Enter without a name picked; the field just loses focus without it
---@param onTextChanged fun(input: EditBox)? the text changed by typing
function Dialogs.SetNameCompletion(input, source, onPick, onEnter, onTextChanged)
    local function enter(self)
        if onEnter then onEnter(self:GetText()) else self:ClearFocus() end
    end
    if not (AutoCompleteEditBox_SetAutoCompleteSource and AutoCompleteBox) then
        input:SetScript("OnEnterPressed", enter)
        if onTextChanged then
            input:SetScript("OnTextChanged", function(self, userInput)
                if userInput then onTextChanged(self) end
            end)
        end
        return
    end
    AutoCompleteEditBox_SetAutoCompleteSource(input, source)
    AutoCompleteEditBox_SetCustomAutoCompleteFunction(input, function(_, _, _, name)
        onPick(name)
        return true
    end)
    for script, handler in pairs({
        OnTabPressed = AutoCompleteEditBox_OnTabPressed,
        OnArrowPressed = AutoCompleteEditBox_OnArrowPressed,
        OnChar = AutoCompleteEditBox_OnChar,
        OnKeyDown = AutoCompleteEditBox_OnKeyDown,
        OnKeyUp = AutoCompleteEditBox_OnKeyUp,
        OnEditFocusLost = AutoCompleteEditBox_OnEditFocusLost,
    }) do
        input:SetScript(script, handler)
    end
    input:SetScript("OnTextChanged", function(self, userInput)
        AutoCompleteEditBox_OnTextChanged(self, userInput)
        if userInput and onTextChanged then onTextChanged(self) end
    end)
    input:SetScript("OnEscapePressed", function(self)
        if not AutoCompleteEditBox_OnEscapePressed(self) then self:ClearFocus() end
    end)
    input:SetScript("OnEnterPressed", function(self)
        if not AutoCompleteEditBox_OnEnterPressed(self) then enter(self) end
    end)
end

-- Items ------------------------------------------------------------------------------------------

---Loads the item whose ID is typed, then gives its link; says so in chat when no item has that ID.
---@param text string the field's text
---@param onLoad fun(link: string)
---@return boolean isID the text is an item ID
function Dialogs.LoadItemByID(text, onLoad)
    local id = tonumber(text:match("^%s*(%d+)%s*$"))
    if not id then return false end
    if C_Item.DoesItemExistByID and not C_Item.DoesItemExistByID(id) then
        ns.Print(L["No item with the ID %d."]:format(id))
        return true
    end
    local item = Item:CreateFromItemID(id)
    item:ContinueOnItemLoad(function()
        local link = item:GetItemLink()
        if link then onLoad(link) end
    end)
    return true
end

-- Awards -----------------------------------------------------------------------------------------

-- An outcome and a use as the chat lines say them.
local OUTCOME_TEXTS = {
    need = L["need"],
    offSpec = L["off-spec"],
    greed = L["greed"],
    disenchant = L["disenchant"],
    bank = L["bank"],
    given = L["given"],
    random = L["random"],
}
local USE_TEXTS = { hunter = L["hunter"], tank = L["tank"], offHand = L["off-hand"] }
Dialogs.OUTCOME_TEXTS = OUTCOME_TEXTS

---An award, written or about to be.
---@class Prorata.AwardLine
---@field item string
---@field players string[]
---@field outcome Prorata.Outcome
---@field use Prorata.Use?
---@field amount number?

---The award's outcome, use and GP: "need, tank, 273 GP".
---@param award Prorata.AwardLine|Prorata.Entry
---@return string
local function awardDetail(award)
    local detail = OUTCOME_TEXTS[award.outcome]
    if award.use then detail = ("%s, %s"):format(detail, USE_TEXTS[award.use]) end
    if award.amount then detail = L["%s, %s GP"]:format(detail, ns.Prices.Show(award.amount)) end
    return detail
end

---The award, short: "[item] to Name (need, tank, 273 GP)".
---@param guild Prorata.Guild
---@param award Prorata.AwardLine|Prorata.Entry
---@return string
function Dialogs.AwardText(guild, award)
    return L["%s to %s (%s)"]:format(award.item, ns.Characters.Name(guild, award.players[1]), awardDetail(award))
end

---The award as chat says it when made: "[item] awarded to Name (need, tank, 273 GP)".
---@param guild Prorata.Guild
---@param award Prorata.AwardLine|Prorata.Entry
---@return string
function Dialogs.AwardedText(guild, award)
    return L["%s awarded to %s (%s)"]:format(award.item, ns.Characters.Name(guild, award.players[1]), awardDetail(award))
end

---An award changed, as chat says it: "Award changed: [item], need, 84 GP to Name → off-spec, 42 GP to Other".
---@param guild Prorata.Guild
---@param before Prorata.AwardLine|Prorata.Entry
---@param after Prorata.AwardLine|Prorata.Entry
---@return string
function Dialogs.ChangedText(guild, before, after)
    local function side(award)
        return L["%s to %s"]:format(awardDetail(award), ns.Characters.Name(guild, award.players[1]))
    end
    return L["Award changed: %s, %s → %s"]:format(after.item, side(before), side(after))
end

---What undoing an award would do, for its question: the award, or its last change, back to how it was before.
---@param guild Prorata.Guild
---@param id string the award
---@param format string? the question for the award itself, "Undo the award? %s" by default
---@return string? question nil once undone
function Dialogs.UndoQuestion(guild, id, format)
    local now, _, before = ns.Ledger.AwardNow(guild, id)
    if not now then return nil end
    if before then return L["Undo the change of this award? %s"]:format(Dialogs.ChangedText(guild, now, before)) end
    return (format or L["Undo the award? %s"]):format(Dialogs.AwardText(guild, now))
end

---Whether the player may undo an award: its step in effect (Ledger.AwardNow), its last change or itself, by
---Current.CanUndo and Ledger.CanRevert.
---@param guild Prorata.Guild
---@param id string the award
---@return boolean
function Dialogs.CanUndoAward(guild, id)
    local _, step = ns.Ledger.AwardNow(guild, id)
    return step ~= nil and ns.Current.CanUndo(guild, guild.entries[step]) and (ns.Ledger.CanRevert(guild, step))
end

---Undoes an award, its last change first: the award as it was before it comes back. Says so in chat and to the
---group.
---@param guild Prorata.Guild
---@param id string the award
---@return boolean? undone the award itself was undone, not a change of it; nil when nothing was
function Dialogs.UndoAward(guild, id)
    local Current = ns.Current
    local now, step, before = ns.Ledger.AwardNow(guild, id)
    if not now or not step or not ns.Ledger.Revert(guild, step, Current.Now(), Current.Player()) then return nil end
    local text = before and Dialogs.ChangedText(guild, now, before) or L["Award undone: %s"]:format(
        Dialogs.AwardText(guild, now))
    ns.Print(text)
    Dialogs.Announce(text)
    return before == nil
end

---Undoes your last award in the roster, its last change first, and says so in chat and to the group.
---@param guild Prorata.Guild
---@param roster string?
---@param expected string? the award meant: nothing is undone when the last one is another
---@return string? id the award undone, or changed back
function Dialogs.UndoLastAward(guild, roster, expected)
    local last = roster and ns.Ledger.LastAward(guild, roster, ns.Current.Player())
    if expected and last ~= expected then return nil end
    if not last or Dialogs.UndoAward(guild, last) == nil then return nil end
    return last
end

---Your last award in a roster, on two lines left of its Undo button; hovered, the item's tooltip.
---@class Prorata.LastAward: Frame
---@field Text FontString
---@field UndoButton Button
---@field link string? the item of the award shown

---The last award's lines and their Undo button, which asks first: place the button, then the lines' left.
---@param parent Frame
---@param getRoster fun(): string? the roster whose last award it is
---@param onUndone fun(id: string)? after the undo
---@return Prorata.LastAward
function Dialogs.CreateLastAward(parent, getRoster, onUndone)
    local last = CreateFrame("Frame", nil, parent) --[[@as Prorata.LastAward]]
    last.UndoButton = Dialogs.CreateButton(parent, L["Undo last award"])
    last.UndoButton:SetScript("OnClick", function()
        local guild, roster = ns.Current.Guild(), getRoster()
        local id = roster and ns.Ledger.LastAward(guild, roster, ns.Current.Player())
        local question = id and Dialogs.UndoQuestion(guild, id, L["Undo your last award? %s"])
        if not question then return end
        -- The question is shown as a format: its % doubled.
        StaticPopup_ShowGenericConfirmation((question:gsub("%%", "%%%%")), function()
            -- The same award, still the last.
            if Dialogs.UndoLastAward(ns.Current.Guild(), roster, id) then
                if onUndone then onUndone(id) end
                ns.Changed()
            end
        end)
    end)
    last:SetPoint("RIGHT", last.UndoButton, "LEFT", -10, 0)
    last:SetHeight(28)
    last.Text = last:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    last.Text:SetAllPoints()
    last.Text:SetJustifyH("LEFT")
    last.Text:SetMaxLines(2)
    last:SetScript("OnEnter", function(self)
        if not self.link then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetHyperlink(self.link)
        GameTooltip:Show()
    end)
    last:SetScript("OnLeave", GameTooltip_Hide)
    return last
end

---Shows your last award in the roster, or that there is none, and enables its Undo button.
---@param last Prorata.LastAward
---@param guild Prorata.Guild
---@param roster string?
function Dialogs.ShowLastAward(last, guild, roster)
    local id = roster and ns.Ledger.LastAward(guild, roster, ns.Current.Player())
    -- As its last change makes it.
    local entry = id and ns.Ledger.AwardNow(guild, id)
    if entry then
        last.Text:SetText(L["Your last award, at %s:"]:format(date("%H:%M", entry.time)) .. "\n"
            .. Dialogs.AwardText(guild, entry))
    else
        last.Text:SetText(L["No award of yours in this roster yet."])
    end
    last.link = entry and entry.item or nil
    -- For a guild rank that handles EP and GP, or in an open session this player leads or is master looter of.
    last:SetShown(ns.Lists.SetAllowed(last.UndoButton, "epgp", entry ~= nil, nil,
        id ~= nil and Dialogs.CanUndoAward(guild, id)))
end

---Says it in raid or party chat, after "Prorata: ", and "[Sandbox]" in sandbox mode; nothing alone.
---@param text string
function Dialogs.Announce(text)
    if not ns.Current.InGroup() then return end
    local prefix = ns.Sandbox.Mode() and "Prorata: " .. ns.L["[Sandbox]"] .. " " or "Prorata: "
    C_ChatInfo.SendChatMessage(prefix .. text, ns.Current.InRaid() and "RAID" or "PARTY")
end

-- Players ----------------------------------------------------------------------------------------

local NAME_INPUT_WIDTH = 200
local NAME_LETTERS = 40

---Who a dialog's change goes to: the whole roster, or players chosen from the group, the target or a name, among the
---roster's players (its members and everyone in its ledger). Its lines: Apply to, Add, Name.
---@class Prorata.PlayerChoice
---@field dialog table
---@field roster string
---@field wholeRoster boolean
---@field players string[] the chosen players, in the order added
---@field ApplyTo table
---@field FromGroup table
---@field TargetButton Button
---@field GuildButton Button
---@field NameInput EditBox
---@field AddButton Button
---@field addLines Region[]
local PlayerChoice = {}

---The roster's players, with their names, by name.
---@return { guid: string, name: string }[]
function PlayerChoice:RosterPlayers()
    local list = {}
    for _, standing in ipairs(ns.Standings.List(ns.Current.Guild(), self.roster, true)) do
        list[#list + 1] = { guid = standing.guid, name = standing.name }
    end
    table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
    return list
end

---@return table<string, true> by GUID
function PlayerChoice:RosterPlayerSet()
    local set = {}
    for _, player in ipairs(self:RosterPlayers()) do set[player.guid] = true end
    return set
end

---The roster's player named: the whole name, or the first name when only one of them has it; any case.
---@param text string
---@return string? guid
function PlayerChoice:Find(text)
    local lower, found, count = text:lower(), nil, 0
    for _, player in ipairs(self:RosterPlayers()) do
        local name = player.name:lower()
        if name == lower then return player.guid end
        if name:match("^(%S+)") == lower then
            found, count = player.guid, count + 1
        end
    end
    if count == 1 then return found end
end

---@param guid string
function PlayerChoice:Add(guid)
    for _, player in ipairs(self.players) do
        if player == guid then return end
    end
    self.players[#self.players + 1] = guid
end

---@param guid string
function PlayerChoice:Remove(guid)
    for i, player in ipairs(self.players) do
        if player == guid then
            table.remove(self.players, i)
            break
        end
    end
    self.dialog:Refresh()
end

---Adds the roster's player named, or the target without a name; says why in the dialog's status when it can't.
---@param text string
function PlayerChoice:AddFound(text)
    local guild, dialog = ns.Current.Guild(), self.dialog
    local guid
    if text == "" then
        guid = ns.Current.FindPlayer(guild, "")
        if guid and not self:RosterPlayerSet()[guid] then
            dialog.Status:SetText(RED_FONT_COLOR:WrapTextInColorCode(
                L["%s isn't in %s: not a member, nor in its ledger."]:format(ns.Characters.Name(guild, guid),
                    guild.rosters[self.roster].name)))
            return
        end
    else
        guid = self:Find(text)
    end
    if not guid then
        dialog.Status:SetText(RED_FONT_COLOR:WrapTextInColorCode(L["No player of this roster found."]))
        return
    end
    self:Add(guid)
    self.NameInput:SetText("")
    dialog:Refresh()
end

---The game's name completion (as for whispers), from the roster's players: those in the group first, coloured as
---the game colours the group's names.
---@param text string
---@param max number
---@return { name: string, priority: number }[]
function PlayerChoice:Completions(text, max)
    local lower, inGroup = text:lower(), {}
    for _, member in ipairs(ns.Current.GroupMembers()) do inGroup[member.guid] = true end
    local first, others = {}, {}
    for _, player in ipairs(self:RosterPlayers()) do
        if Dialogs.NameMatches(player.name, lower) then
            local list = inGroup[player.guid] and first or others
            list[#list + 1] = {
                name = player.name,
                priority = inGroup[player.guid] and Enum.AutoCompletePriority.InGroup or Enum.AutoCompletePriority.Other,
            }
        end
    end
    local results = {}
    for _, list in ipairs({ first, others }) do
        for _, entry in ipairs(list) do
            if #results < max then results[#results + 1] = entry end
        end
    end
    return results
end

---The players the change goes to: the chosen ones, or the whole roster's as `whole` gives them.
---@param whole fun(): string[]
---@return string[]
function PlayerChoice:Targets(whole)
    if self.wholeRoster then return whole() end
    return self.players
end

---Starts over on a roster, no one chosen.
---@param roster string
---@param wholeRoster boolean
function PlayerChoice:Reset(roster, wholeRoster)
    self.roster, self.wholeRoster, self.players = roster, wholeRoster, {}
    self.NameInput:SetText("")
end

---Shows the Add and Name lines for chosen players only.
function PlayerChoice:Refresh()
    self.ApplyTo:GenerateMenu()
    for _, region in ipairs(self.addLines) do region:SetShown(not self.wholeRoster) end
end

---Makes a preview row take its chosen player off the list when clicked.
---@param row Frame|{ entry: { guid: string } }
function PlayerChoice:InitRow(row)
    row:SetScript("OnMouseUp", function()
        if not self.wholeRoster then self:Remove(row.entry.guid) end
    end)
    row:SetScript("OnEnter", function()
        if self.wholeRoster then return end
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Click: take off the list."], 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

---The status line under a preview of chosen players or of the whole roster.
---@param count integer
---@return string
function PlayerChoice:Status(count)
    if self.wholeRoster then return L["%d players"]:format(count) end
    if count > 0 then return L["%d players. Click a player to take them off the list."]:format(count) end
    return ""
end

---Adds the Apply to, Add and Name lines to a dialog, which has Refresh and, once built, Status.
---@param dialog table
---@param applyY number the lines' middles, below the dialog's top
---@param addY number
---@param nameY number
---@param wholeRosterLabel fun(): string the Apply to choice for the whole roster, with its count
---@return Prorata.PlayerChoice
function Dialogs.CreatePlayerChoice(dialog, applyY, addY, nameY, wholeRosterLabel)
    local choice = Mixin({ dialog = dialog, roster = "", wholeRoster = false, players = {} }, PlayerChoice)
    ---@cast choice Prorata.PlayerChoice

    Dialogs.AddLabel(dialog, L["Apply to"], applyY)
    choice.ApplyTo = Dialogs.CreateDropdown(dialog, 220)
    Dialogs.Place(choice.ApplyTo, dialog, applyY)
    choice.ApplyTo:SetupMenu(function(_, root)
        -- SetupMenu builds the menu at once, before ADDON_LOADED; opening it builds it again.
        if not ns.data then return end
        root:CreateRadio(L["Chosen players"], function() return not choice.wholeRoster end, function()
            choice.wholeRoster = false
            dialog:Refresh()
        end)
        root:CreateRadio(wholeRosterLabel(), function() return choice.wholeRoster end, function()
            choice.wholeRoster = true
            dialog:Refresh()
        end)
    end)

    local addLabel = Dialogs.AddLabel(dialog, L["Add"], addY)
    choice.FromGroup = Dialogs.CreateDropdown(dialog, 170)
    Dialogs.Place(choice.FromGroup, dialog, addY)
    choice.FromGroup:SetDefaultText(L["From the group"])
    -- The group's players who are the roster's.
    choice.FromGroup:SetupMenu(function(_, root)
        if not ns.data then return end
        local guild = ns.Current.Guild()
        local inRoster, players = {}, choice:RosterPlayerSet()
        for _, member in ipairs(ns.Current.GroupMembers()) do
            if players[member.guid] then inRoster[#inRoster + 1] = member end
        end
        if not inRoster[1] then
            root:CreateTitle(L["No player of this roster in the group."])
            return
        end
        root:CreateButton(L["Everyone in the group"], function()
            ns.Current.Record(guild, inRoster)
            for _, member in ipairs(inRoster) do choice:Add(member.guid) end
            dialog:Refresh()
        end)
        for _, member in ipairs(inRoster) do
            root:CreateButton(ns.Lists.ClassColoredName(member.name, member.class), function()
                ns.Current.Record(guild, { member })
                choice:Add(member.guid)
                dialog:Refresh()
            end)
        end
    end)

    choice.TargetButton = ns.Lists.CreateButton(dialog, L["Target"])
    choice.TargetButton:SetPoint("LEFT", choice.FromGroup, "RIGHT", 8, 0)
    choice.TargetButton:SetScript("OnClick", function() choice:AddFound("") end)

    -- The roster's players among the guild's members, ticked in a list.
    choice.GuildButton = ns.Lists.CreateButton(dialog, L["From the guild"])
    choice.GuildButton:SetPoint("LEFT", choice.TargetButton, "RIGHT", 8, 0)
    choice.GuildButton:SetScript("OnClick", function() ns.AddMembersDialog.OpenPick(choice) end)
    dialog:HookScript("OnHide", function() ns.AddMembersDialog.ClosePick(choice) end)

    local nameLabel = Dialogs.AddLabel(dialog, L["Name"], nameY)
    local input = Dialogs.CreateInput(dialog, NAME_INPUT_WIDTH, NAME_LETTERS)
    choice.NameInput = input
    Dialogs.PlaceInput(input, dialog, nameY)

    choice.AddButton = ns.Lists.CreateButton(dialog, L["Add"])
    choice.AddButton:SetPoint("LEFT", input, "RIGHT", 6, 0)
    choice.AddButton:SetScript("OnClick", function()
        if input:GetText() ~= "" then choice:AddFound(input:GetText()) end
    end)

    -- Picking a name in the game's completion box adds them.
    Dialogs.SetNameCompletion(input, function(text, max) return choice:Completions(text, max) end,
        function(name) choice:AddFound(name) end,
        function(text) if text ~= "" then choice:AddFound(text) end end)

    choice.addLines = { addLabel, choice.FromGroup, choice.TargetButton, choice.GuildButton, nameLabel, input,
        choice.AddButton }
    return choice
end
