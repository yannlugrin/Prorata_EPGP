local addonName, ns = ...
---@cast ns Prorata.Namespace

---The add-on's private table, shared by every file.
---@class Prorata.Namespace
---@field L table<string, string>
---@field Version string
---@field Print fun(msg: string)
---@field db table AceDB object
---@field data Prorata.Data
---@field settings Prorata.Settings
---@field Store Prorata.Store
---@field Skin Prorata.Skin
---@field SettingsPanel Prorata.SettingsPanel
---@field Launcher Prorata.Launcher

ns.L = LibStub("AceLocale-3.0"):GetLocale(addonName)
local L = ns.L

local title = C_AddOns.GetAddOnMetadata(addonName, "Title")
-- Unpackaged builds keep the packager's version keyword.
local version = C_AddOns.GetAddOnMetadata(addonName, "Version")
ns.Version = (not version or version:find("^@")) and "Dev" or version

---Prints to the chat frame with the add-on's name in front.
---@param msg string
function ns.Print(msg)
    print(NORMAL_FONT_COLOR:WrapTextInColorCode(title) .. " " .. msg)
end

-- Events -----------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")

frame:SetScript("OnEvent", function(_, event, ...)
    local arg1 = ...
    if event == "ADDON_LOADED" and arg1 == addonName then
        ns.Store.Init()
    elseif event == "PLAYER_LOGIN" then
        ns.Launcher.Register()
    end
end)

-- Slash commands ---------------------------------------------------------------------------------

---@type table<string, fun()>
local commands = {
    settings = function() ns.SettingsPanel.Open() end,
}

local function help()
    ns.Print(L["Commands: /prorata settings"])
end

SLASH_PRORATA1 = "/prorata"
SlashCmdList.PRORATA = function(input)
    local command = (input or ""):match("^%s*(%S*)"):lower()
    local fn = commands[command]
    if fn then fn() else help() end
end
