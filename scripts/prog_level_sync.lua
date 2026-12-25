-- Level sync: when a group of mixed levels fights a boss that someone has outgrown,
-- every piece of gear above the boss's step counts as one of that step, for the level
-- (scripts/prog_gear.lua) and for its stats (client/scripts/prog_level_sync.lua). What anyone
-- wears, and how it looks, stays. Runs on the host only.

local gear = require("prog_gear")
local settings = require("core_settings")

local M = {}

local on = false

local function shared(api)
    return api.state.table("level_sync")
end

function M.stop(api)
    on = false
    gear.cap(nil)
    shared(api):remove("now")
end

-- `step` is the boss's.
function M.start(api, step)
    local low, high = math.huge, 0
    for _, player in ipairs(api.players.all()) do
        if api.characters.ready(player.pid) then
            local level = gear.level(api.characters.get(player.pid))
            low, high = math.min(low, level), math.max(high, level)
        end
    end
    if low == high or high <= gear.set_level(step) then
        return
    end
    on = true
    gear.cap(step)
    local above = {}    -- the step of each set above the boss's, by id
    for _, set in ipairs(settings.SETS) do
        if set.level > step then
            above[set.id] = set.level
        end
    end
    shared(api):set("now", { step = step, above = above, rate = settings.STEP_RATE })
    api.log.info(string.format("level sync: down to level %d (the group has %d to %d)", gear.set_level(step), low, high))
end

function M.active()
    return on
end

return M
