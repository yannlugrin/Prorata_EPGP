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

Settings.RegisterAddOnCategory(category)

---Opens the game's options on this page.
function SettingsPanel.Open()
    Settings.OpenToCategory(category:GetID())
end
