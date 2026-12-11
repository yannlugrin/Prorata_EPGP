std = "lua51"
max_line_length = false
codes = true
exclude_files = { "Libs/", ".release/", ".vscode/" }

ignore = {
    "212/self", -- unused self argument
}

globals = {
    "SlashCmdList", "SLASH_PRORATA1",
}

read_globals = {
    "LibStub", "CreateFrame", "C_AddOns", "EllesmereUI", "MenuUtil", "NORMAL_FONT_COLOR",
    "Settings", "CreateSettingsListSectionHeaderInitializer",
    "issecretvalue", "WOW_PROJECT_ID", "WOW_PROJECT_CAMELOT",
    "date", "GetServerTime", "C_Club", "IsInGuild", "IsInRaid", "GetNumGroupMembers", "GetNumSubgroupMembers",
    "UnitGUID", "UnitFullName", "UnitClass", "UnitIsPlayer", "UnitIsUnit", "UnitIsConnected", "UnitIsGroupLeader", "IsInGroup",
    "GetRaidRosterInfo", "C_Map", "C_DateAndTime", "C_Timer",
}
