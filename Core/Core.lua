local addonName, ns = ...
---@cast ns Prorata.Namespace

---The add-on's private table, shared by every file.
---@class Prorata.Namespace
---@field L table<string, string>
---@field Version string
---@field Print fun(msg: string)
---@field OnChange fun(listener: fun())
---@field Changed fun()
---@field db table AceDB object
---@field data Prorata.Data
---@field settings Prorata.Settings
---@field Store Prorata.Store
---@field Perf Prorata.Perf
---@field Crypto Prorata.Crypto
---@field Canonical Prorata.Canonical
---@field Keys Prorata.Keys
---@field Signing Prorata.Signing
---@field Checking Prorata.Checking
---@field Registry Prorata.Registry
---@field Endorsing Prorata.Endorsing
---@field Witnessing Prorata.Witnessing
---@field Alerts Prorata.Alerts
---@field Versions Prorata.Versions
---@field Live Prorata.Live
---@field Sync Prorata.Sync
---@field Ids Prorata.Ids
---@field Characters Prorata.Characters
---@field Ledger Prorata.Ledger
---@field Sandbox Prorata.Sandbox
---@field State Prorata.State
---@field Rosters Prorata.Rosters
---@field Sessions Prorata.Sessions
---@field Standings Prorata.Standings
---@field Prices Prorata.Prices
---@field Rulesets Prorata.Rulesets
---@field Permissions Prorata.Permissions
---@field Export Prorata.Export
---@field Current Prorata.Current
---@field Commands Prorata.Commands
---@field Skin Prorata.Skin
---@field SettingsPanel Prorata.SettingsPanel
---@field Launcher Prorata.Launcher
---@field Lists Prorata.Lists
---@field Dialogs Prorata.Dialogs
---@field CorrectionDialog Prorata.CorrectionDialog
---@field DecayDialog Prorata.DecayDialog
---@field AwardDialog Prorata.AwardDialog
---@field ExportDialog Prorata.ExportDialog
---@field ImportDialog Prorata.ImportDialog
---@field Import Prorata.Import
---@field PlayerCard Prorata.PlayerCard
---@field Loot Prorata.Loot
---@field LootWindow Prorata.LootWindow
---@field LootPopups Prorata.LootPopups
---@field LootView Prorata.LootView
---@field RaidPopups Prorata.RaidPopups
---@field Comm Prorata.Comm
---@field Main Prorata.Main
---@field SessionView Prorata.SessionViews
---@field StandingsTab Frame
---@field HistoryTab Prorata.HistoryTab
---@field PricesTab Prorata.PricesTab
---@field AddMembersDialog Prorata.AddMembersDialog
---@field PriceCheckDialog Prorata.PriceCheckDialog
---@field RostersTab Frame

ns.L = LibStub("AceLocale-3.0"):GetLocale(addonName)

local title = C_AddOns.GetAddOnMetadata(addonName, "Title")
-- Unpackaged builds keep the packager's version keyword.
local version = C_AddOns.GetAddOnMetadata(addonName, "Version")
ns.Version = (not version or version:find("^@")) and "Dev" or version

---Prints to the chat frame with the add-on's name in front.
---@param msg string
function ns.Print(msg)
    -- In sandbox mode, said: what it tells is the sandbox's.
    local sandbox = ns.data and ns.data.sandboxModes and ns.Current and ns.data.sandboxModes[ns.Current.GuildKey()]
    print(NORMAL_FONT_COLOR:WrapTextInColorCode(title) .. " " .. (sandbox and ns.L["[Sandbox]"] .. " " or "") .. msg)
end

-- Changes ----------------------------------------------------------------------------------------

---@type fun()[]
local listeners = {}

---Calls `listener` each time the data may have changed: a command ran, a session gave EP.
---@param listener fun()
function ns.OnChange(listener)
    listeners[#listeners + 1] = listener
end

---Tells the listeners the data may have changed.
function ns.Changed()
    local start = debugprofilestop()
    for _, listener in ipairs(listeners) do listener() end
    ns.Perf.Add("refresh", debugprofilestop() - start)
end

-- Events -----------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("GROUP_ROSTER_UPDATE")
-- A new guild rank, or the guild's ranks changed: the permissions follow.
frame:RegisterEvent("PLAYER_GUILD_UPDATE")
frame:RegisterEvent("GUILD_RANKS_UPDATE")
-- The guild list loaded or changed: after joining a guild, the game may know it only then.
frame:RegisterEvent("GUILD_ROSTER_UPDATE")

frame:SetScript("OnEvent", function(_, event, ...)
    local arg1 = ...
    if event == "ADDON_LOADED" and arg1 == addonName then
        ns.Store.Init()
    elseif event == "PLAYER_LOGIN" then
        ns.Perf.Begin()
        ns.Keys.Ensure()
        -- What was written and not signed before the last logout.
        ns.Signing.Start()
        -- What came by sync and wasn't checked before the last logout.
        ns.Checking.Start()
        ns.Live.Start()
        ns.Endorsing.Start()
        ns.Alerts.Start()
        ns.Launcher.Register()
        -- Players coming online or into the zone don't always change the group: look every few seconds.
        C_Timer.NewTicker(10, function() ns.Perf.Time("sessions", ns.Current.CheckSessions) end)
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- At login (arg1: isInitialLogin), not after a reload or a loading screen.
        if arg1 then
            ns.Current.ForgetRosters()
            ns.Current.OnLogin()
        end
    elseif event == "GROUP_ROSTER_UPDATE" then
        ns.Current.CheckSessions()
        ns.Live.GroupChanged()
    elseif event == "GUILD_ROSTER_UPDATE" then
        -- Often: no refresh, and nothing to do once the guild is greeted.
        ns.Live.GuildChanged()
    elseif event == "PLAYER_GUILD_UPDATE" then
        -- Joined a guild, or the game knows it at last: sync with it.
        ns.Live.GuildChanged()
        if ns.data then ns.Changed() end
    elseif ns.data then
        ns.Changed()
    end
end)

-- Slash commands ---------------------------------------------------------------------------------

SLASH_PRORATA1 = "/prorata"
SlashCmdList.PRORATA = function(input) ns.Commands.Run(input) end
