local _, ns = ...
---@cast ns Prorata.Namespace

---Identifiers for what officers create, unique without asking each other: rosters, sessions and ledger entries.
---@class Prorata.Ids
local Ids = {}
ns.Ids = Ids

-- Counts every ID made since the UI loaded: two IDs of one author differ even within a second, or with a time given
-- out of order. After a reload it starts again, a second later at least.
local counter = 0

---A new ID: the author's GUID without its "Player-" prefix, the time in hexadecimal, and a counter.
---@param author string the author's GUID
---@param now number seconds, from the server's clock
---@return string
function Ids.New(author, now)
    counter = counter + 1
    return ("%s-%x-%d"):format((author:gsub("^Player%-", "")), now, counter)
end
