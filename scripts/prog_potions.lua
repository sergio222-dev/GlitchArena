-- The potions, of health and of stamina (settings.POTIONS): a class begins with START of each and a
-- good rank adds more, up to MAX of each. What is drunk is gone: a lost fight only gives to whoever
-- has none left of a kind. Each class has its own, kept between sessions until F9. Runs on the host
-- only.

local settings = require("core_settings")

local M = {}

local KINDS, START, MAX = settings.POTIONS.KINDS, settings.POTIONS.START, settings.POTIONS.MAX

local function kept(api, kind)
    return api.data(kind.kept)      -- { <class id> = count } by player id
end

local function count(api, pid, kind)
    local total = 0
    for _, items in pairs(api.characters.get(pid).items) do
        total = total + (items[kind.item] or 0)
    end
    return total
end

-- Gives potions of a kind up to the most a player can carry. Returns how many they got.
local function give(api, pid, kind, wanted)
    local amount = math.min(wanted, MAX - count(api, pid, kind))
    if amount <= 0 then
        return 0
    end
    local ok, reason = api.characters.give_item(pid, kind.item, amount)
    if not ok then
        api.log.info("no " .. kind.name .. ": " .. tostring(reason))
        return 0
    end
    return amount
end

-- Gives this many of each kind. Returns what they got: a list of { name, count }.
function M.reward(api, pid, wanted)
    local got = {}
    for index, kind in ipairs(KINDS) do
        got[index] = { name = kind.name, count = give(api, pid, kind, wanted) }
    end
    return got
end

local function begin(api, pid, class, kind)
    local classes = kept(api, kind):get(pid) or {}
    if not classes[class.id] then
        give(api, pid, kind, START - count(api, pid, kind))
        classes[class.id] = START
        kept(api, kind):set(pid, classes)
    end
end

-- For a player who begins with a class: only the first time.
function M.begin(api, pid, class)
    for _, kind in ipairs(KINDS) do
        begin(api, pid, class, kind)
    end
end

-- After a lost fight, for whoever has none left of a kind.
function M.console(api)
    for _, player in ipairs(api.players.all()) do
        if api.characters.ready(player.pid) then
            for _, kind in ipairs(KINDS) do
                if count(api, player.pid, kind) == 0 then
                    give(api, player.pid, kind, settings.POTIONS.AFTER_DEFEAT)
                end
            end
        end
    end
end

-- Before a player leaves a class.
function M.remember(api, pid, class)
    for _, kind in ipairs(KINDS) do
        local classes = kept(api, kind):get(pid) or {}
        classes[class.id] = count(api, pid, kind)
        kept(api, kind):set(pid, classes)
    end
end

-- After they changed to a class, once their other items are gone.
function M.restore(api, pid, class)
    for _, kind in ipairs(KINDS) do
        local left = (kept(api, kind):get(pid) or {})[class.id]
        if left then
            give(api, pid, kind, left)
        else
            begin(api, pid, class, kind)
        end
    end
end

function M.forget(api, pid)
    for _, kind in ipairs(KINDS) do
        kept(api, kind):remove(pid)
    end
end

return M
