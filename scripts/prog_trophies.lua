-- The trophies on the room's wall: one for each boss a player has beaten, kept between sessions.
-- Each player's game shows only their own (client/scripts/hub_trophies.lua), which is told here
-- what to hang and where. A boss has one with TROPHY in its settings. Runs on the host only.

local settings = require("core_settings")

local M = {}

local bosses = {}       -- the settings of each boss, by name
local told = {}         -- the players whose trophies were published, by player id

local function saved(api)
    return api.data("trophies")     -- { <boss name> = true } by player id
end

-- Not the name of the saved one: api.data and api.state share their names.
local function shared(api)
    return api.state.table("trophy_wall")
end

-- The wins from before there were trophies: prog_skills.lua keeps the STEP of each boss that
-- gave a class a prize.
local function won_a_prize(api, pid, step)
    for _, steps in pairs(api.data("beaten"):get(pid) or {}) do
        for _, other in ipairs(steps) do
            if other == step then
                return true
            end
        end
    end
    return false
end

-- Whether a player has beaten a boss, by its name.
function M.has_beaten(api, pid, name)
    return (saved(api):get(pid) or {})[name] ~= nil or won_a_prize(api, pid, bosses[name].STEP)
end

local function publish(api, pid)
    local wall = settings.ROOM.TROPHY_WALL
    local list = {}
    for name, boss in pairs(bosses) do
        local trophy = boss.TROPHY
        if trophy and M.has_beaten(api, pid, name) then
            list[name] = {
                weapon = trophy.weapon, height = trophy.height,
                x = settings.ROOM.pos.x + trophy.x, y = settings.ROOM.pos.y + trophy.y, z = settings.ROOM.pos.z + wall,
            }
        end
    end
    told[pid] = true
    shared(api):set(pid, list)
end

-- `rules`: every boss's rules, by name.
function M.start(rules)
    bosses, told = {}, {}
    for name, boss in pairs(rules) do
        bosses[name] = boss.settings
    end
end

-- Everyone who is in a won fight gets its boss's trophy, also who is down.
function M.win(api, boss)
    for name, other in pairs(bosses) do
        if other == boss then
            for _, player in ipairs(api.players.all()) do
                local beaten = saved(api):get(player.pid) or {}
                beaten[name] = true
                saved(api):set(player.pid, beaten)
                publish(api, player.pid)
            end
        end
    end
end

function M.tick(api)
    for _, player in ipairs(api.players.all()) do
        if not told[player.pid] then
            publish(api, player.pid)
        end
    end
end

function M.leave(api, pid)
    told[pid] = nil
    shared(api):remove(pid)
end

return M
