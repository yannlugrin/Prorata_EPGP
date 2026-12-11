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

---A checkbox of the game's look, its box's left edge at the point given, skinned or not; its label clicks it too.
---@param parent Frame
---@param text string
---@param relativeTo Region
---@param relativePoint string
---@param x number
---@param y number
---@return CheckButton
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
---@param format string? "%d" by default
---@return string
function Dialogs.Changed(value, change, format)
    format = format or "%d"
    local function show(n)
        if format == "%d" then n = math.floor(n + 0.5) end
        return format:format(n)
    end
    if math.abs(change) < 0.005 then return show(value) end
    local sign = change > 0 and "+" or "-"
    return ("%s (%s%s)"):format(show(value), sign, show(math.abs(change)))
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
        local name = player.name:lower()
        if name:sub(1, #lower) == lower or name:find(" " .. lower, 1, true) then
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
    if AutoCompleteEditBox_SetAutoCompleteSource and AutoCompleteBox then
        AutoCompleteEditBox_SetAutoCompleteSource(input, function(text, max) return choice:Completions(text, max) end)
        AutoCompleteEditBox_SetCustomAutoCompleteFunction(input, function(_, _, _, name)
            choice:AddFound(name)
            return true
        end)
        for script, handler in pairs({
            OnTabPressed = AutoCompleteEditBox_OnTabPressed,
            OnArrowPressed = AutoCompleteEditBox_OnArrowPressed,
            OnTextChanged = AutoCompleteEditBox_OnTextChanged,
            OnChar = AutoCompleteEditBox_OnChar,
            OnKeyDown = AutoCompleteEditBox_OnKeyDown,
            OnKeyUp = AutoCompleteEditBox_OnKeyUp,
            OnEditFocusLost = AutoCompleteEditBox_OnEditFocusLost,
        }) do
            input:SetScript(script, handler)
        end
        input:SetScript("OnEscapePressed", function(self)
            if not AutoCompleteEditBox_OnEscapePressed(self) then self:ClearFocus() end
        end)
        input:SetScript("OnEnterPressed", function(self)
            if not AutoCompleteEditBox_OnEnterPressed(self) and self:GetText() ~= "" then choice:AddFound(self:GetText()) end
        end)
    else
        input:SetScript("OnEnterPressed", function(self)
            if self:GetText() ~= "" then choice:AddFound(self:GetText()) end
        end)
    end

    choice.addLines = { addLabel, choice.FromGroup, choice.TargetButton, nameLabel, input, choice.AddButton }
    return choice
end
