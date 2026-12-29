-- Stones that stand all through a fight, until something of the mode breaks them. api.gimmicks
-- doesn't offer their object, so this only says where they stand and which are broken, and each
-- game makes its own (client/scripts/mech_objects.lua). Runs on the host only.

local settings = require("core_settings")
local common = require("core_common")

local M = {}

local passable = false  -- whether bodies go through them now
local pillars = {}      -- the row each one has in the table, by its number; none where there is no floor

local function rows(api)
    return api.state.table("pillars")
end

-- `rules`: OBJECT, ANGLES, distance and scale. `chara`: any body in the arena.
function M.raise(api, chara, rules)
    M.stop(api)
    for n, angle in ipairs(rules.ANGLES) do
        local spot = common.floor_spot(chara, angle, rules.distance)
        if spot then
            local middle = settings.HOWL_SPOT
            pillars[n] = {
                object = rules.OBJECT, scale = rules.scale, x = spot.x, y = spot.y, z = spot.z,
                yaw = math.atan(middle.x - spot.x, middle.z - spot.z), broken = false,
                fixed = true, gen = 1,
            }
            rows(api):set(tostring(n), pillars[n])
            api.log.info(string.format("pillar %d at %.1f, %.1f, %.1f", n, spot.x, spot.y, spot.z))
        else
            api.log.info(string.format("no pillar at %.1f degrees: no floor there", angle))
        end
    end
end

-- Where the ones that aren't broken stand.
function M.standing()
    local spots = {}
    for _, pillar in pairs(pillars) do
        if not pillar.broken then
            spots[#spots + 1] = { x = pillar.x, z = pillar.z }
        end
    end
    return spots
end

-- Lets bodies go through them, or not any more, in every game.
function M.let_through(api, on)
    if on == passable then
        return
    end
    passable = on
    if on then
        api.state.table("passable"):set("now", {})
    else
        api.state.table("passable"):remove("now")
    end
end

-- Whether one that stands is this near to `at`.
function M.is_near(at, distance)
    for _, spot in ipairs(M.standing()) do
        if (spot.x - at.x) ^ 2 + (spot.z - at.z) ^ 2 < distance ^ 2 then
            return true
        end
    end
    return false
end

function M.shatter(api, numbers)
    for _, n in ipairs(numbers) do
        local pillar = pillars[n]
        if pillar and not pillar.broken then
            local broken = {}
            for key, value in pairs(pillar) do
                broken[key] = value
            end
            broken.broken = true
            pillars[n] = broken
            rows(api):set(tostring(n), broken)
            api.log.info("pillar " .. n .. " breaks")
        end
    end
end

function M.stop(api)
    M.let_through(api, false)
    for n in pairs(pillars) do
        rows(api):remove(tostring(n))
    end
    pillars = {}
end

return M
