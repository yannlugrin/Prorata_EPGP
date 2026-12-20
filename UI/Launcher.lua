local addonName, ns = ...
---@cast ns Prorata.Namespace

local L = ns.L
local LibDBIcon = LibStub("LibDBIcon-1.0")

---The minimap button and the add-on compartment entry.
---@class Prorata.Launcher
local Launcher = {}
ns.Launcher = Launcher

local title = C_AddOns.GetAddOnMetadata(addonName, "Title")

---LibDBIcon calls the data object from the minimap button with that button, from the compartment with its menu.
---@param frame Frame?
---@return boolean
local function isMinimapButton(frame)
    return frame ~= nil and frame == LibDBIcon:GetMinimapButton(addonName)
end

local dataObject = LibStub("LibDataBroker-1.1"):NewDataObject(addonName, {
    type = "launcher",
    label = title,
    icon = C_AddOns.GetAddOnMetadata(addonName, "IconTexture"),
    OnClick = function(frame, button)
        if not isMinimapButton(frame) or button ~= "RightButton" then
            ns.Main.Toggle()
            return
        end
        -- Not owned by the clicked button: a menu closes with its owner, and EllesmereUI's minimap button bar hides
        -- on the press that picks an option, before the option's click lands.
        MenuUtil.CreateContextMenu(nil, function(_, root)
            root:CreateButton(L["Open Prorata"], function() ns.Main.Toggle() end)
            -- The loot window: in a group whose master looter is someone else, theirs, for everyone; else your own, for
            -- who awards loot, by guild rank or in a session they lead or are master looter of, and for the group's
            -- master looter. Award: for who awards loot.
            local awards = ns.data and (ns.Current.Can("epgp") or ns.Sessions.RoleOf(ns.Current.Guild(),
                ns.Current.Player()))
            local looter = ns.data and ns.Current.MasterLooter() == ns.Current.Player()
            if ns.data and (awards or looter or ns.LootView.Applies()) then
                root:CreateButton(L["Loot window"], function() ns.LootView.ToggleLootWindow() end)
            end
            if awards then root:CreateButton(L["Award"], function() ns.AwardDialog.Open() end) end
            root:CreateButton(L["Settings"], function() ns.SettingsPanel.Open() end)
            if ns.data and ns.Current.GuildKey() ~= "none" then Launcher.SandboxMenu(root) end
        end)
    end,
    OnTooltipShow = function(tooltip)
        tooltip:AddLine(title)
        tooltip:AddLine(L["Click: open or close the window"], 1, 1, 1)
        if isMinimapButton(tooltip:GetOwner()) then
            tooltip:AddLine(L["Right-click: menu"], 1, 1, 1)
        end
    end,
})

---The Sandbox submenu: back to the real data, or end the sandbox played; join one going on; start one.
---@param root table a menu description
function Launcher.SandboxMenu(root)
    local Sandbox = ns.Sandbox
    local played = Sandbox.Played()
    local list = Sandbox.List(ns.Current.RealGuild(), ns.Current.Now())
    if not played and not list[1] and not Sandbox.CanStart() then return end
    local menu = root:CreateButton(played and L["Sandbox (playing)"] or L["Sandbox"])
    if played then
        menu:CreateButton(L["Back to the real data"], function()
            Sandbox.Leave(L["You see the real data again."])
        end)
        if Sandbox.CanEnd(played) then
            menu:CreateButton(L["End this sandbox"], function()
                StaticPopup_ShowGenericConfirmation(L["End this sandbox? Its entries go away for everyone."],
                    function() Sandbox.Close() end)
            end)
        end
    end
    for _, info in ipairs(list) do
        if not played or info.id ~= played.id then
            menu:CreateButton(L["Join: %s"]:format(Sandbox.Label(info)), function()
                Sandbox.Join(info.id)
                ns.Print(L["You play %s."]:format(Sandbox.Label(info)))
            end)
        end
    end
    if not played and Sandbox.CanStart() then
        menu:CreateButton(L["Start a sandbox"], function() Sandbox.Begin() end)
    end
end

---Shows the minimap button and the add-on compartment entry as the settings say. Call once the settings are loaded.
function Launcher.Register()
    LibDBIcon:Register(addonName, dataObject, ns.settings.launcher)
end

---@param shown boolean
function Launcher.SetMinimapButtonShown(shown)
    ns.settings.launcher.hide = not shown
    if shown then LibDBIcon:Show(addonName) else LibDBIcon:Hide(addonName) end
end

---@param shown boolean
function Launcher.SetCompartmentShown(shown)
    if shown then
        LibDBIcon:AddButtonToCompartment(addonName)
    else
        LibDBIcon:RemoveButtonFromCompartment(addonName)
        -- LibDBIcon clears the field; nil would read back as the default, shown.
        ns.settings.launcher.showInCompartment = false
    end
end
