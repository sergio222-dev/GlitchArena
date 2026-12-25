-- Picks a text in the language of this player's game.

local items = require("coop/modes/custom_items_service")

local M = {}

local FALLBACK = "en"

-- `texts` is by language code. Latin American Spanish is es-419, and takes es.
function M.pick(texts)
    local ok, code = pcall(items.language_code)
    code = ok and type(code) == "string" and code or FALLBACK
    return texts[code] or texts[code:match("^%a+")] or texts[FALLBACK]
end

return M
