-- Whether the tools for making the mode are there: the keys from F2 to F11 of the other dev_ files.
-- They are hidden unless reframework/data/bossstrat_dev.json says { "tools": true }, a file that is
-- not part of the package, so players never have them. Read when the mode starts.
--
-- The same file is in scripts/ and in client/scripts/, as neither can require the other's.

local M = {}

local FILE = "bossstrat_dev.json"

local settings = json.load_file(FILE)
local shown = type(settings) == "table" and settings.tools == true

function M.shown()
    return shown
end

return M
