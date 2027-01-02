local addonName, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L

---The settings' page in the game's Options › AddOns.
---@class Prorata.SettingsPanel
local SettingsPanel = {}
ns.SettingsPanel = SettingsPanel

local category, layout = Settings.RegisterVerticalLayoutCategory(C_AddOns.GetAddOnMetadata(addonName, "Title"))

local function addSectionHeader(name)
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(name))
end

-- General ----------------------------------------------------------------------------------------

addSectionHeader(L["General"])
Settings.CreateCheckbox(category, Settings.RegisterProxySetting(category, "Prorata_MinimapButton",
    Settings.VarType.Boolean, L["Show minimap button"], not ns.Store.DEFAULTS.profile.launcher.hide,
    function() return not ns.settings.launcher.hide end,
    function(value) ns.Launcher.SetMinimapButtonShown(value) end),
    L["A button on the edge of the minimap: click to open these settings, right-click for a menu."])
Settings.CreateCheckbox(category, Settings.RegisterProxySetting(category, "Prorata_Compartment",
    Settings.VarType.Boolean, L["Show in the add-on compartment"],
    ns.Store.DEFAULTS.profile.launcher.showInCompartment,
    function() return ns.settings.launcher.showInCompartment == true end,
    function(value) ns.Launcher.SetCompartmentShown(value) end),
    L["Prorata in the add-on compartment next to the minimap: click to open these settings."])

local DATE_FORMAT_TEXTS = { dmy = L["Day first: %s"], mdy = L["Month first: %s"], ymd = L["Year first: %s"] }
Settings.CreateDropdown(category, Settings.RegisterProxySetting(category, "Prorata_DateFormat",
    Settings.VarType.String, L["Date format"], ns.Store.DEFAULTS.profile.dateFormat,
    function() return ns.settings.dateFormat end,
    function(value)
        ns.settings.dateFormat = value
        ns.Changed()
    end),
    function()
        local container = Settings.CreateControlTextContainer()
        -- A day after the 12th, to tell the day from the month.
        local example = time({ year = tonumber(date("%Y")), month = 12, day = 31, hour = 12 })
        for _, format in ipairs(ns.Store.DATE_FORMATS) do
            container:Add(format, DATE_FORMAT_TEXTS[format]:format(date(ns.Store.DatePattern("long", false, format),
                example)))
        end
        return container:GetData()
    end,
    L["How dates are written: in the History tab, the log, the last decay and the date a member joined a roster."])

-- One page per subject, under this one: GP formula, Loot, Permissions, Diagnostic.

-- GP formula: the guild's, a page of its own (UI/FormulaSettings.lua fills it) ------------------------------------

SettingsPanel.FormulaFrame = CreateFrame("Frame")
Settings.RegisterCanvasLayoutSubcategory(category, SettingsPanel.FormulaFrame, L["GP formula"])

-- Loot -------------------------------------------------------------------------------------------

local lootCategory = Settings.RegisterVerticalLayoutSubcategory(category, L["Loot"])
Settings.CreateDropdown(lootCategory, Settings.RegisterProxySetting(lootCategory, "Prorata_LootThreshold",
    Settings.VarType.Number, L["Loot window: items from"], ns.Store.DEFAULTS.profile.loot.threshold,
    function() return ns.settings.loot.threshold end,
    function(value) ns.settings.loot.threshold = value end),
    function()
        local container = Settings.CreateControlTextContainer()
        for quality = 2, 4 do
            container:Add(quality, _G["ITEM_QUALITY" .. quality .. "_DESC"])
        end
        return container:GetData()
    end,
    L["The lowest quality of the items the loot window takes when you loot with it open. As master looter, it follows the group's loot threshold instead: the items master loot holds."])

local answerOptions = Settings.CreateSliderOptions(10, 120, 5)
answerOptions:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value)
    return L["%d s"]:format(value)
end)
Settings.CreateSlider(lootCategory, Settings.RegisterProxySetting(lootCategory, "Prorata_LootAnswerTime",
    Settings.VarType.Number, L["Answer time"], ns.Store.DEFAULTS.profile.loot.answerTime,
    function() return ns.settings.loot.answerTime end,
    function(value) ns.settings.loot.answerTime = value end),
    answerOptions,
    L["The seconds the players have to answer for an item sent from the loot window; no answer is a pass. The loot window can change it for one loot."])

Settings.CreateCheckbox(lootCategory, Settings.RegisterProxySetting(lootCategory, "Prorata_ShowMasterLooter",
    Settings.VarType.Boolean, L["Show the master looter's loot"], ns.Store.DEFAULTS.profile.loot.showMasterLooter,
    function() return ns.settings.loot.showMasterLooter end,
    function(value) ns.settings.loot.showMasterLooter = value end),
    L["Ticked, the master looter's loot window opens by itself when they list an item: the items, who answered what, and the winners."])

-- Permissions: the guild's, shared by its officers ------------------------------------------------

local guildCategory, guildLayout = Settings.RegisterVerticalLayoutSubcategory(category, L["Permissions"])

guildLayout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L["By guild rank"],
    L["Each permission goes to a guild rank and every rank above it. The guild master always has them all. Outside a guild, everything is allowed."]))

local PERMISSION_TEXTS = {
    permissions = { L["Change the permissions"], L["The lowest guild rank that can change these permissions."] },
    config = { L["Change the GP prices"], L["The lowest guild rank that can change the GP formula and set an item's price."] },
    rosters = { L["Manage the rosters"], L["The lowest guild rank that can create, rename, archive and delete rosters, change their settings, and add or remove their members."] },
    epgp = { L["Handle EP and GP"], L["The lowest guild rank that can give EP, charge GP, award items, decay and undo. Starting a session needs no permission: the group's leader starts it."] },
}

---The guild's ranks a permission can go to, as choices, "Officer and above", by rank index; numbered when the game
---doesn't give their names. The permission to change the permissions: not above the player's own rank.
---@param key Prorata.Permission
---@return table
local function rankOptions(key)
    local container = Settings.CreateControlTextContainer()
    local count = IsInGuild() and GuildControlGetNumRanks and GuildControlGetNumRanks() or 0
    if count == 0 then count = 10 end
    for index = ns.Permissions.HighestRank(key, ns.Current.RankIndex()), count - 1 do
        local name = IsInGuild() and GuildControlGetRankName and GuildControlGetRankName(index + 1)
        if not name or name == "" then name = L["Rank %d"]:format(index) end
        container:Add(index, index == 0 and name or L["%s and above"]:format(name))
    end
    return container:GetData()
end

---Whether the player may change the permissions: in a guild, with the permission.
---@return boolean
local function canSetPermissions()
    return ns.data ~= nil and ns.Current.GuildKey() ~= "none" and ns.Current.Can("permissions")
end

for _, key in ipairs(ns.Permissions.KEYS) do
    local texts = PERMISSION_TEXTS[key]
    local initializer = Settings.CreateDropdown(guildCategory, Settings.RegisterProxySetting(guildCategory,
        "Prorata_Permission_" .. key, Settings.VarType.Number, texts[1], ns.Permissions.DEFAULT_RANK,
        function()
            if not ns.data then return ns.Permissions.DEFAULT_RANK end
            return ns.Permissions.Rank(ns.Current.Guild(), key)
        end,
        function(value)
            if not canSetPermissions() then return end
            local guild = ns.Current.Guild()
            local _, err = ns.Permissions.Set(guild, key, value, ns.Current.Now(), ns.Current.Player(),
                ns.Current.RankIndex())
            if err == "own" then ns.Print(L["You can't take the permission to change the permissions from your own rank."]) end
            ns.Changed()
        end),
        function() return rankOptions(key) end, texts[2])
    initializer:AddModifyPredicate(canSetPermissions)
end

-- Diagnostic: a page of its own (UI/DiagnosticSettings.lua fills it) ----------------------------------------------

SettingsPanel.DiagnosticFrame = CreateFrame("Frame")
Settings.RegisterCanvasLayoutSubcategory(category, SettingsPanel.DiagnosticFrame, L["Diagnostic"])

Settings.RegisterAddOnCategory(category)

---Opens the game's options on this page.
function SettingsPanel.Open()
    Settings.OpenToCategory(category:GetID())
end
