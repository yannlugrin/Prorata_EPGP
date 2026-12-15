local _, ns = ...
---@cast ns Prorata.Namespace

-- The lists of the main window's tabs: columns, sortable headers, class names, footer.
---@class Prorata.Lists
local Lists = {}
ns.Lists = Lists

local HEADER_HEIGHT = 18
local HIGHLIGHT_TEXTURE = "Interface\\QuestFrame\\UI-QuestTitleHighlight"
local SORT_ARROW_TEXTURE = "Interface\\Buttons\\UI-SortArrow"
local SORT_ARROW_WIDTH, SORT_ARROW_HEIGHT = 9, 8

-- Classes ----------------------------------------------------------------------------------------

---The name in its class colour; white while the class is unknown.
---@param name string
---@param class string? the class file name, "MAGE"
---@return string
function Lists.ClassColoredName(name, class)
    local color = class and C_ClassColor.GetClassColor(class)
    return color and color:WrapTextInColorCode(name) or name
end

---Shows the class icon, or nothing while the class is unknown.
---@param texture Texture
---@param class string? the class file name, "MAGE"
function Lists.SetClassIcon(texture, class)
    if class then
        texture:SetAtlas("classicon-" .. class:lower())
        texture:Show()
    else
        texture:Hide()
    end
end

---The gold bar behind a selected or current row, hidden until shown.
---@param row Frame
---@return Texture
function Lists.CreateRowHighlight(row)
    local highlight = row:CreateTexture(nil, "BACKGROUND")
    highlight:SetTexture(HIGHLIGHT_TEXTURE)
    highlight:SetBlendMode("ADD")
    highlight:SetAllPoints()
    highlight:Hide()
    return highlight
end

---A thin gold bar along a row's left edge, hidden until shown: the player's own row, a line that can be undone.
---@param row Frame
---@return Texture
function Lists.CreateRowMark(row)
    local mark = row:CreateTexture(nil, "ARTWORK")
    mark:SetColorTexture(NORMAL_FONT_COLOR:GetRGB())
    mark:SetPoint("TOPLEFT", 0, -1)
    mark:SetPoint("BOTTOMLEFT", 0, 1)
    mark:SetWidth(2)
    mark:Hide()
    return mark
end

-- The row mark in a line of text: a thin gold bar, 2 pixels by 12 (a height of 0 would make the width a ratio of the
-- text's height), drawn in the gap before it.
local TEXT_MARK = ("|TInterface\\Buttons\\WHITE8X8:12:2:-3:0:8:8:0:8:0:8:%d:%d:%d|t"):format(
    math.floor(NORMAL_FONT_COLOR.r * 255), math.floor(NORMAL_FONT_COLOR.g * 255), math.floor(NORMAL_FONT_COLOR.b * 255))

---A roster's name in a roster dropdown: "(archived)" after it when it is; the row mark before it when the player is a
---member.
---@param guild Prorata.Guild
---@param id string
---@return string
function Lists.RosterName(guild, id)
    local roster = guild.rosters[id]
    local name = roster.archived and ns.L["%s (archived)"]:format(roster.name) or roster.name
    return ns.Rosters.IsMember(guild, id, ns.Current.Player()) and TEXT_MARK .. name or name
end

---Lights a row up while the mouse is over it, as the game's lists do: a button row by its highlight texture; another
---row by hand, which stays lit over its own buttons.
---@param row Frame
---@param children Frame[]? the buttons in the row
function Lists.AddHoverHighlight(row, children)
    if row:IsObjectType("Button") and not children then
        ---@cast row Button
        row:SetHighlightTexture(HIGHLIGHT_TEXTURE, "ADD")
        return
    end
    local hover = row:CreateTexture(nil, "BACKGROUND")
    hover:SetTexture(HIGHLIGHT_TEXTURE)
    hover:SetBlendMode("ADD")
    hover:SetAllPoints()
    hover:Hide()
    local function update() hover:SetShown(row:IsMouseOver()) end
    row:EnableMouse(true)
    row:HookScript("OnEnter", update)
    row:HookScript("OnLeave", update)
    for _, child in ipairs(children or {}) do
        child:HookScript("OnEnter", update)
        child:HookScript("OnLeave", update)
    end
end

---Makes a row open its player's card when left-clicked, and says so in its tooltip under the name.
---@param row Frame|{ Name: FontString } a row with the player's name
---@param guidOf fun(row: any): string? the row's player
---@param extra fun(row: any)? adds the row's own tooltip lines, before the hint
function Lists.OpenCardOnClick(row, guidOf, extra)
    local function open(self, button)
        local guid = button == "LeftButton" and guidOf(self)
        if guid then ns.PlayerCard.Open(guid) end
    end
    if row:IsObjectType("Button") then
        ---@cast row Button
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:HookScript("OnClick", open)
    else
        row:EnableMouse(true)
        row:HookScript("OnMouseUp", function(self, button)
            if self:IsMouseOver() then open(self, button) end
        end)
    end
    row:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(row.Name:GetText() or "", 1, 1, 1, 1)
        if extra then extra(self) end
        GameTooltip:AddLine(ns.L["Click: open the player's card."], GREEN_FONT_COLOR:GetRGB())
        GameTooltip:Show()
    end)
    row:HookScript("OnLeave", GameTooltip_Hide)
end

-- Checkboxes -------------------------------------------------------------------------------------

-- Between the box and its label, and a little past the label.
local LABEL_CLICK_MARGIN = 8

---Makes a checkbox's label clickable too: its clickable area goes on over the label. Call it again when the label's
---text, font or place changes.
---@param checkbox CheckButton|{ Text: FontString } the UICheckButtonTemplate, with its Text
function Lists.ClickableLabel(checkbox)
    checkbox:SetHitRectInsets(0, -(checkbox.Text:GetStringWidth() + LABEL_CLICK_MARGIN), 0, 0)
end

-- Roster dropdown -------------------------------------------------------------------------------

-- Right of the window's portrait.
Lists.TOP_BAR_LEFT = 70
local ROSTER_DROPDOWN_WIDTH = 200

---The roster label and dropdown at the top of a tab, listing the active rosters. Call GenerateMenu on it when the
---rosters change.
---@param panel Frame the tab
---@param chosen fun(): string? the roster shown as chosen; listed even when archived
---@param choose fun(id: string)
---@return table dropdown the WowStyle1DropdownTemplate
---@return FontString label
function Lists.CreateRosterDropdown(panel, chosen, choose)
    local L, Current = ns.L, ns.Current
    local label = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("TOPLEFT", Lists.TOP_BAR_LEFT + 6, -38)
    label:SetText(L["Roster"])

    local dropdown = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    dropdown:SetWidth(ROSTER_DROPDOWN_WIDTH)
    dropdown:SetPoint("LEFT", label, "RIGHT", 8, 0)
    dropdown:SetDefaultText(L["No roster chosen"])
    dropdown:SetupMenu(function(_, root)
        if not ns.data then return end
        local guild, current = Current.Guild(), chosen()
        for _, id in ipairs(ns.Rosters.List(guild, true)) do
            local roster = guild.rosters[id]
            if not roster.archived or id == current then
                root:CreateRadio(Lists.RosterName(guild, id), function() return chosen() == id end,
                    function() choose(id) end)
            end
        end
    end)
    ns.Skin.Apply(function(S) S.Dropdown(dropdown) end)
    return dropdown, label
end

---A button of the game's look, as wide as its text.
---@param parent Frame
---@param text string
---@return Button
function Lists.CreateButton(parent, text)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetText(text)
    button:SetSize(button:GetTextWidth() + 40, 22)
    ns.Skin.Apply(function(S) S.Button(button) end)
    return button
end

---Shows a control that changes the guild's data only to a guild rank with the permission, or when `granted` (a
---session's leader or master looter, Current.CanAward), and only when `shown` (true when not given); enables it when
---`enabled`.
---@param control table a Button, a CheckButton, a dropdown, an edit box
---@param key Prorata.Permission
---@param enabled boolean?
---@param shown boolean?
---@param granted boolean?
---@return boolean shown
function Lists.SetAllowed(control, key, enabled, shown, granted)
    local visible = shown ~= false and (granted == true or ns.Current.Can(key))
    control:SetShown(visible)
    if enabled ~= nil then control:SetEnabled(enabled) end
    return visible
end

-- Columns ----------------------------------------------------------------------------------------

---A column right of a list's name, which takes the space left of them.
---@class Prorata.Column
---@field key string
---@field width number
---@field label string
---@field justify "LEFT"|"CENTER"|"RIGHT"|nil where its text sits (default LEFT)
---@field sortable boolean?
---@field right number? offset of its right edge from the row's right edge, set by Lists.LayOut
---@field gap number? empty space left of it, so a right-aligned column before it doesn't touch it

---Sets each column's right offset, the first column against the row's right edge.
---@param columns Prorata.Column[] from right to left
---@return number width of all the columns
function Lists.LayOut(columns)
    local width = 0
    for _, column in ipairs(columns) do
        column.right = -width
        width = width + column.width + (column.gap or 0)
    end
    return width
end

---Places a text in a column of a row.
---@param text FontString
---@param row Frame
---@param column Prorata.Column
function Lists.Place(text, row, column)
    text:SetPoint("LEFT", row, "RIGHT", column.right - column.width, 0)
    text:SetPoint("RIGHT", row, "RIGHT", column.right, 0)
    text:SetJustifyH(column.justify or "LEFT")
end

-- Scrolling lists -------------------------------------------------------------------------------

local SCROLL_BAR_WIDTH = 16

---A scrolling list in an inset, its header above the rows; the caller places the inset.
---@param parent Frame
---@param nameLeft number where the name column starts
---@param columns Prorata.Column[] from right to left
---@param rowHeight number
---@param frameType string the rows' frame type
---@param init fun(row: Frame, entry: table)
---@param nameLabel string? the name column's label, "Name" by default
---@return Frame inset
---@return Prorata.ListHeader header
---@return table box the WowScrollBoxList: SetDataProvider
function Lists.CreateList(parent, nameLeft, columns, rowHeight, frameType, init, nameLabel)
    local columnsWidth = Lists.LayOut(columns)
    local inset = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")

    local header = Lists.CreateHeader(inset, { key = "name", label = nameLabel or ns.L["Name"], left = nameLeft }, columns, columnsWidth)
    header:SetPoint("TOPLEFT", 4, -4)
    header:SetPoint("TOPRIGHT", -4 - SCROLL_BAR_WIDTH, -4)

    local box = CreateFrame("Frame", nil, inset, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
    box:SetPoint("BOTTOMRIGHT", -4 - SCROLL_BAR_WIDTH, 4)

    local bar = CreateFrame("EventFrame", nil, inset, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)

    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(rowHeight)
    view:SetElementInitializer(frameType, init)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)

    ns.Skin.Apply(function(S)
        S.Inset(inset)
        S.ScrollBar(bar)
    end)
    return inset, header, box
end

---A row with a class icon and a name.
---@class Prorata.NamedRow: Frame
---@field ClassIcon Texture
---@field Name FontString
---@field entry table the row's entry

Lists.CLASS_ICON_SIZE = 16

---The class icon and the class-coloured name of a row, the name ending where the columns begin.
---@param row Prorata.NamedRow
---@param iconLeft number
---@param columnsWidth number
function Lists.CreateNameRegions(row, iconLeft, columnsWidth)
    row.ClassIcon = row:CreateTexture(nil, "ARTWORK")
    row.ClassIcon:SetSize(Lists.CLASS_ICON_SIZE, Lists.CLASS_ICON_SIZE)
    row.ClassIcon:SetPoint("LEFT", iconLeft, 0)
    row.Name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.Name:SetPoint("LEFT", iconLeft + Lists.CLASS_ICON_SIZE + 6, 0)
    row.Name:SetPoint("RIGHT", row, "RIGHT", -columnsWidth - 4, 0)
    row.Name:SetJustifyH("LEFT")
    row.Name:SetWordWrap(false)
end

---What a session is in a list: its start's date and time, its leader, and whether it is open or undone.
---@param guild Prorata.Guild
---@param id string
---@return string
function Lists.SessionLabel(guild, id)
    local L, session = ns.L, guild.sessions[id]
    local text = L["%s, led by %s"]:format(ns.Store.FormatDate(session.started, "noYear", true),
        ns.Characters.Name(guild, session.leader))
    if session.start and ns.Ledger.RevertedSet(guild, session.roster)[session.start] then
        return L["%s, undone"]:format(text)
    end
    if not session.ended then return L["%s, open"]:format(text) end
    return text
end

---@param guild Prorata.Guild
---@param guid string
---@return string? class file name
function Lists.ClassOf(guild, guid)
    local character = guild.characters[guid]
    return character and character.class
end

-- Footer -----------------------------------------------------------------------------------------

Lists.FOOTER_HEIGHT = 30
-- What a tab keeps under its content for the footer, the divider above it included.
Lists.FOOTER_SPACE = Lists.FOOTER_HEIGHT + 10

---A tab's footer: a box along its bottom, under a divider.
---@class Prorata.Footer: Frame
---@field Content Frame where the footer's regions go: a frame of its own, which the skin leaves as it is
---@field Divider Texture

---@param panel Frame the tab
---@return Prorata.Footer
function Lists.CreateFooter(panel)
    local footer = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
    ---@cast footer Prorata.Footer
    footer:SetPoint("BOTTOMLEFT", 8, 8)
    footer:SetPoint("BOTTOMRIGHT", -6, 8)
    footer:SetHeight(Lists.FOOTER_HEIGHT)

    footer.Divider = panel:CreateTexture(nil, "ARTWORK")
    footer.Divider:SetAtlas("Options_HorizontalDivider")
    footer.Divider:SetHeight(1)
    footer.Divider:SetPoint("BOTTOMLEFT", footer, "TOPLEFT", 0, 4)
    footer.Divider:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 0, 4)

    footer.Content = CreateFrame("Frame", nil, footer)
    footer.Content:SetAllPoints()

    ns.Skin.Apply(function(S) S.Inset(footer) end)
    return footer
end

-- Headers ----------------------------------------------------------------------------------------

---A sortable column's label: white on hover, with the sort arrow when it is the active sort.
---@class Prorata.SortLabel: Button
---@field Arrow Texture

---@param header Frame
---@param text string
---@return FontString
local function createLabel(header, text)
    local label = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetText(text)
    return label
end

---@param header Frame
---@param text string
---@return Prorata.SortLabel
local function createSortLabel(header, text)
    local button = CreateFrame("Button", nil, header)
    ---@cast button Prorata.SortLabel
    button:SetNormalFontObject("GameFontNormalSmall")
    button:SetHighlightFontObject("GameFontHighlightSmall")
    button:SetText(text)
    button:SetHeight(HEADER_HEIGHT)
    button:SetWidth(button:GetTextWidth())
    button.Arrow = button:CreateTexture(nil, "OVERLAY")
    button.Arrow:SetTexture(SORT_ARROW_TEXTURE)
    button.Arrow:SetSize(SORT_ARROW_WIDTH, SORT_ARROW_HEIGHT)
    button.Arrow:SetPoint("LEFT", button:GetFontString(), "RIGHT", 3, 0)
    button.Arrow:Hide()
    return button
end

---A list's header row.
---@class Prorata.ListHeader: Frame
---@field SortLabels table<string, Prorata.SortLabel> by column key
local Header = {}

---Shows the sort arrow on a column, or none.
---@param key string?
---@param ascending boolean?
function Header:SetSort(key, ascending)
    for labelKey, label in pairs(self.SortLabels) do
        label.Arrow:SetShown(labelKey == key)
        if ascending then
            label.Arrow:SetTexCoord(0, 0.5625, 1, 0)
        else
            label.Arrow:SetTexCoord(0, 0.5625, 0, 1)
        end
    end
end

---Calls `onSort` with a sortable column's key when its label is clicked.
---@param onSort fun(key: string)
function Header:SetOnSort(onSort)
    for key, label in pairs(self.SortLabels) do
        label:SetScript("OnClick", function() onSort(key) end)
    end
end

---@param parent Frame
---@param nameColumn { key: string, label: string, left: number, sortable: boolean? } the name, left of the columns
---@param columns Prorata.Column[] laid out by Lists.LayOut
---@param columnsWidth number
---@return Prorata.ListHeader
function Lists.CreateHeader(parent, nameColumn, columns, columnsWidth)
    local header = CreateFrame("Frame", nil, parent)
    Mixin(header, Header)
    ---@cast header Prorata.ListHeader
    header:SetHeight(HEADER_HEIGHT)
    header.SortLabels = {}

    if nameColumn.sortable then
        local nameLabel = createSortLabel(header, nameColumn.label)
        nameLabel:SetPoint("LEFT", nameColumn.left, 0)
        header.SortLabels[nameColumn.key] = nameLabel
    else
        local nameLabel = createLabel(header, nameColumn.label)
        nameLabel:SetPoint("LEFT", nameColumn.left, 0)
        nameLabel:SetPoint("RIGHT", header, "RIGHT", -columnsWidth, 0)
        nameLabel:SetJustifyH("LEFT")
    end

    for _, column in ipairs(columns) do
        if column.sortable then
            -- The button fits its text, at the column's side; the arrow follows the text.
            local label = createSortLabel(header, column.label)
            local justify = column.justify or "LEFT"
            local x = justify == "LEFT" and column.right - column.width
                or justify == "RIGHT" and column.right - SORT_ARROW_WIDTH - 3
                or column.right - column.width / 2
            label:SetPoint(justify, header, "RIGHT", x, 0)
            header.SortLabels[column.key] = label
        else
            Lists.Place(createLabel(header, column.label), header, column)
        end
    end
    return header
end
