local addonName, ns = ...
---@cast ns Prorata.Namespace

---The main window and its tabs.
---@class Prorata.Main
---@field Window Frame
---@field NewRoster fun() defined by the Rosters tab
---@field SetNotice fun(text: string?) a line under the title bar, above every tab; nil removes it
---@field SetTabShown fun(panel: Frame, shown: boolean)
---@field WIDTH number
local Main = {}
ns.Main = Main

local WIDTH, HEIGHT = 860, 600
Main.WIDTH = WIDTH
local TAB_SPACING = 3
-- The notice's line: the tabs' content moves down by its height while it shows.
local NOTICE_HEIGHT = 22
local NOTICE_TOP, NOTICE_LEFT = -28, 64

-- Window -----------------------------------------------------------------------------------------

-- Named: the game closes the frames listed in UISpecialFrames, by name, on Escape.
local window = CreateFrame("Frame", "ProrataMainWindow", UIParent, "ButtonFrameTemplate")
window:SetSize(WIDTH, HEIGHT)
window:SetPoint("CENTER")
window:SetTitle(C_AddOns.GetAddOnMetadata(addonName, "Title"))
window:SetPortraitToAsset(C_AddOns.GetAddOnMetadata(addonName, "IconTexture"))
window:SetMovable(true)
window:SetClampedToScreen(true)
-- On the game windows' layer: whichever was clicked last comes in front.
window:SetFrameStrata("MEDIUM")
window:SetToplevel(true)
table.insert(UISpecialFrames, "ProrataMainWindow")
window:Hide()
window.TitleContainer:EnableMouse(true)
window.TitleContainer:RegisterForDrag("LeftButton")
window.TitleContainer:SetScript("OnDragStart", function() window:StartMoving() end)
window.TitleContainer:SetScript("OnDragStop", function() window:StopMovingOrSizing() end)
Main.Window = window

-- Each tab lays out its own inset.
window.Inset:Hide()

---Shows the window, or hides it when shown.
function Main.Toggle()
    window:SetShown(not window:IsShown())
end

-- Tabs -------------------------------------------------------------------------------------------

---@type { tab: Button, panel: Frame, hidden: boolean? }[] in tab order
local tabs = {}

---Anchors the shown tabs one after the other, along the window's bottom.
local function lineUpTabs()
    local previous
    for _, entry in ipairs(tabs) do
        entry.tab:ClearAllPoints()
        entry.tab:SetShown(not entry.hidden)
        if not entry.hidden then
            if previous then
                entry.tab:SetPoint("LEFT", previous, "RIGHT", TAB_SPACING, 0)
            else
                entry.tab:SetPoint("TOPLEFT", window, "BOTTOMLEFT", 12, 2)
            end
            previous = entry.tab
        end
    end
end

-- Notice -----------------------------------------------------------------------------------------

-- Something the player must do, seen whatever the tab: chat lines scroll away.
local notice = window:CreateFontString(nil, "ARTWORK", "GameFontNormal")
notice:SetPoint("TOPLEFT", NOTICE_LEFT, NOTICE_TOP)
notice:SetPoint("TOPRIGHT", -12, NOTICE_TOP)
notice:SetJustifyH("LEFT")
notice:SetWordWrap(false)
notice:Hide()

---Places a tab's content under the notice when it shows, else at the window's top.
---@param panel Frame
local function place(panel)
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", 0, notice:IsShown() and -NOTICE_HEIGHT or 0)
    panel:SetPoint("BOTTOMRIGHT")
end

-- What the notice says: something to do (Main.SetNotice) first, else that sync is catching up, else that a sandbox is
-- played.
---@type string?
local noticeText

---Shows the notice line, or hides it.
local function showNotice()
    local text, alert = noticeText, true
    local received = ns.data and ns.Live.CatchingUp()
    if not text and received then
        text, alert = ns.L["Syncing with your guild: %d entries received"]:format(received), false
    end
    if not text and ns.data and ns.Sandbox.Mode() then
        text = ns.L["Sandbox: what you do here is for testing, and goes away 3 days after its last entry."]
    end
    notice:SetText(text and alert and ("|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:16:16|t " .. text)
        or text or "")
    if notice:IsShown() == (text ~= nil) then return end
    notice:SetShown(text ~= nil)
    for _, entry in ipairs(tabs) do place(entry.panel) end
end

---Shows a line under the title bar, above every tab, with the game's alert icon; nil removes it.
---@param text string?
function Main.SetNotice(text)
    noticeText = text
    showNotice()
end

ns.OnChange(showNotice)

---Shows the panel of a tab and hides the others.
---@param panel Frame
function Main.SelectTab(panel)
    for id, entry in ipairs(tabs) do
        entry.panel:SetShown(entry.panel == panel)
        if entry.panel == panel then PanelTemplates_SetTab(window, id) end
    end
end

---Adds a tab after the others; the first one added is selected.
---@param label string
---@param panel Frame the tab's content, a child of the window
function Main.AddTab(label, panel)
    local tab = CreateFrame("Button", nil, window, "PanelTabButtonTemplate")
    tab:SetID(#tabs + 1)
    tab:SetText(label)
    PanelTemplates_TabResize(tab, 0)
    tab:SetScript("OnClick", function() Main.SelectTab(panel) end)
    tabs[#tabs + 1] = { tab = tab, panel = panel }
    lineUpTabs()
    place(panel)
    PanelTemplates_SetNumTabs(window, #tabs)
    Main.SelectTab(tabs[1].panel)
    ns.Skin.Apply(function(S) S.Tab(tab) end)
end

---Shows or hides a tab (one for officers only); hiding the tab shown shows the first one.
---@param panel Frame
---@param shown boolean
function Main.SetTabShown(panel, shown)
    for _, entry in ipairs(tabs) do
        if entry.panel == panel and entry.hidden ~= not shown then
            entry.hidden = not shown
            lineUpTabs()
            if not shown and panel:IsShown() then Main.SelectTab(tabs[1].panel) end
        end
    end
end

-- Skin -------------------------------------------------------------------------------------------

ns.Skin.Apply(function(S)
    S.Shell(window)
    S.CloseButton(window.CloseButton)
end)
