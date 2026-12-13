local _, ns = ...
---@cast ns Prorata.Namespace

---Identifiers for what officers create, unique without asking each other: rosters, rulesets and loot drops. A ledger
---entry's ID is its hash (Canonical.Id), and a session's is its start's.
---@class Prorata.Ids
local Ids = {}
ns.Ids = Ids

-- Counts every ID made since the UI loaded: two IDs of one author differ even within a second, or with a time given
-- out of order, and sort in the order they were made (8 hexadecimal digits). After a reload it starts again, a second
-- later at least.
local counter = 0

---A new ID: the author's GUID without its "Player-" prefix, the time in hexadecimal, and the counter, also in
---hexadecimal on 8 digits.
---@param author string the author's GUID
---@param now number seconds, from the server's clock
---@return string
function Ids.New(author, now)
    counter = counter + 1
    return ("%s-%x-%08x"):format((author:gsub("^Player%-", "")), now, counter)
end
