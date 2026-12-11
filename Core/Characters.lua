local _, ns = ...
---@cast ns Prorata.Namespace

---The characters a guild's data names, by GUID: the GUID is the key, the name only what was last seen.
---@class Prorata.Characters
local Characters = {}
ns.Characters = Characters

---@class Prorata.Character
---@field name string "First Surname", as last seen
---@field class string? the class file name, "MAGE"

---Records a character, or updates its name and class: the game can rename a character, its GUID stays.
---@param guild Prorata.Guild
---@param guid string
---@param name string?
---@param class string?
---@return Prorata.Character
function Characters.Record(guild, guid, name, class)
    local character = guild.characters[guid]
    if not character then
        character = { name = name or guid }
        guild.characters[guid] = character
    end
    if name then character.name = name end
    if class then character.class = class end
    return character
end

---The character's last seen name, else its GUID.
---@param guild Prorata.Guild
---@param guid string
---@return string
function Characters.Name(guild, guid)
    local character = guild.characters[guid]
    return character and character.name or guid
end
