-- The healing potions: every fight starts with at least POTIONS.START, a good rank
-- adds more, and nobody carries more than POTIONS.MAX. Each class has its own, kept
-- between sessions until F9. Runs on the host only.

local settings = require("core_settings")

local M = {}

local ITEM, START, MAX = settings.POTIONS.ITEM, settings.POTIONS.START, settings.POTIONS.MAX

local function kept(api)
    return api.data("potions")      -- { <class id> = count } by player id
end

local function count(api, pid)
    local total = 0
    for _, items in pairs(api.characters.get(pid).items) do
        total = total + (items[ITEM] or 0)
    end
    return total
end

-- Gives potions up to the most a player can carry. Returns how many they got.
function M.give(api, pid, wanted)
    local amount = math.min(wanted, MAX - count(api, pid))
    if amount <= 0 then
        return 0
    end
    local ok, reason = api.characters.give_item(pid, ITEM, amount)
    if not ok then
        api.log.info("no potions: " .. tostring(reason))
        return 0
    end
    return amount
end

-- For the start of a fight.
function M.top_up(api)
    for _, player in ipairs(api.players.all()) do
        if api.characters.ready(player.pid) then
            M.give(api, player.pid, START - count(api, player.pid))
        end
    end
end

-- Before a player leaves a class.
function M.remember(api, pid, class)
    local classes = kept(api):get(pid) or {}
    classes[class.id] = count(api, pid)
    kept(api):set(pid, classes)
end

-- After they changed to a class, once their other items are gone.
function M.restore(api, pid, class)
    M.give(api, pid, (kept(api):get(pid) or {})[class.id] or START)
end

function M.forget(api, pid)
    kept(api):remove(pid)
end

return M
