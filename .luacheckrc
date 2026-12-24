std = "lua51"
max_line_length = false
codes = true
exclude_files = { "Libs/", ".release/", ".vscode/" }

ignore = {
    "212/self", -- unused self argument
}

globals = {
    "SlashCmdList", "SLASH_PRORATA1", "StaticPopupDialogs",
}

read_globals = {
    "LibStub", "CreateFrame", "C_AddOns", "EllesmereUI", "MenuUtil", "NORMAL_FONT_COLOR",
    "Settings", "CreateSettingsListSectionHeaderInitializer",
    "issecretvalue", "WOW_PROJECT_ID", "WOW_PROJECT_CAMELOT",
    "date", "GetServerTime", "C_Club", "C_GuildInfo", "C_CreatureInfo", "IsInGuild", "IsInRaid", "GetNumGroupMembers", "GetNumSubgroupMembers",
    "UnitGUID", "UnitFullName", "UnitClass", "UnitIsPlayer", "UnitIsUnit", "UnitIsConnected", "UnitIsGroupLeader", "IsInGroup", "IsInInstance",
    "GetNumLootItems", "GetLootSlotInfo", "GetLootSlotLink", "GetCursorInfo", "ClearCursor", "ChatFrameUtil",
    "ChatEdit_InsertLink", "C_ChatInfo", "hooksecurefunc", "GetLootSourceInfo", "C_PartyInfo", "GetTime",
    "GREEN_FONT_COLOR", "Item", "Ambiguate", "time", "MinimalSliderWithSteppersMixin", "StaticPopup_ShowGenericConfirmation", "StaticPopup_ShowCustomGenericInputBox", "StaticPopup_ShowCustomGenericConfirmation", "MenuResponse", "StaticPopup_FindVisible", "GiveMasterLoot", "GetMasterLootCandidate", "UnitName", "GetLootThreshold", "GetGuildInfo", "GuildControlGetNumRanks", "GuildControlGetRankName",
    "GetRaidRosterInfo", "C_Map", "C_DateAndTime", "C_Timer",
    "C_Container", "CursorHasItem", "ClickTradeButton", "GetTradePlayerItemLink",
    "StaticPopup_Show", "StaticPopup_StandardNonEmptyTextHandler", "StaticPopup_StandardEditBoxOnEscapePressed", "MAX_TRADE_ITEMS", "NUM_BAG_SLOTS",
    "TradeFrame", "ERR_TRADE_COMPLETE", "ERR_TRADE_CANCELLED",
    "bit", "GetCursorPosition", "debugprofilestop", "fastrandom", "InCombatLockdown", "geterrorhandler", "C_InstanceEncounter",
    "UIParent", "UISpecialFrames", "Mixin", "C_ClassColor", "GameTooltip", "GameTooltip_Hide", "GRAY_FONT_COLOR",
    "PanelTemplates_TabResize", "PanelTemplates_SetNumTabs", "PanelTemplates_SetTab",
    "CreateScrollBoxListLinearView", "CreateScrollBoxLinearView", "ScrollUtil", "CreateDataProvider", "ScrollBoxConstants",
    "CANCEL", "YES", "NO", "CLOSE", "OKAY", "StaticPopup_Hide", "UnitAffectingCombat", "HandleModifiedItemClick", "C_TooltipInfo", "ITEM_CLASSES_ALLOWED", "LIST_DELIMITER", "LOCALIZED_CLASS_NAMES_MALE", "LOCALIZED_CLASS_NAMES_FEMALE", "CreateColor", "RED_FONT_COLOR", "Enum", "C_Item", "TooltipDataProcessor", "HIGHLIGHT_FONT_COLOR", "UnitGroupRolesAssigned", "AutoCompleteBox", "AutoCompleteEditBox_SetAutoCompleteSource",
    "AutoCompleteEditBox_SetCustomAutoCompleteFunction", "AutoCompleteEditBox_OnTabPressed",
    "AutoCompleteEditBox_OnArrowPressed", "AutoCompleteEditBox_OnTextChanged", "AutoCompleteEditBox_OnChar",
    "AutoCompleteEditBox_OnKeyDown", "AutoCompleteEditBox_OnKeyUp", "AutoCompleteEditBox_OnEditFocusLost",
    "AutoCompleteEditBox_OnEscapePressed", "AutoCompleteEditBox_OnEnterPressed",
}

-- The offline stand-in for the game's bit library sets it.
files["Tests/Support/Bit.lua"] = {
    globals = { "bit" },
}
