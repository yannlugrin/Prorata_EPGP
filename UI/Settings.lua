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

-- Loot -------------------------------------------------------------------------------------------

addSectionHeader(L["Loot"])
Settings.CreateDropdown(category, Settings.RegisterProxySetting(category, "Prorata_LootThreshold",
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
Settings.CreateSlider(category, Settings.RegisterProxySetting(category, "Prorata_LootAnswerTime",
    Settings.VarType.Number, L["Answer time"], ns.Store.DEFAULTS.profile.loot.answerTime,
    function() return ns.settings.loot.answerTime end,
    function(value) ns.settings.loot.answerTime = value end),
    answerOptions,
    L["The seconds the players have to answer for an item sent from the loot window; no answer is a pass. The loot window can change it for one loot."])

Settings.RegisterAddOnCategory(category)

---Opens the game's options on this page.
function SettingsPanel.Open()
    Settings.OpenToCategory(category:GetID())
end
