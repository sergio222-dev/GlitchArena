-- Fire on the floor that goes out by itself. Each game burns its own player in it
-- (client/scripts/mech_lava_floor.lua). Runs on the host only.

local settings = require("core_settings")
local common = require("core_common")

local M = {}

local count = 0     -- how many were lit, to tell them apart
local lit = {}      -- seconds left of each one, by its number

local function put_out(api, n)
    lit[n] = nil
    api.state.table("lava"):remove("fire_" .. n)
    common.hide_area(api, "fire_" .. n)
end

-- `fire` is { radius, seconds, every, damage }: it takes `damage` HP from whoever stands
-- in it every `every` seconds. Nothing is lit over a gap.
function M.light(api, chara, x, z, fire)
    local y = common.floor_height(chara, x, z)
    if not y then
        return
    end
    count = count + 1
    lit[count] = fire.seconds
    api.state.table("lava"):set("fire_" .. count, {
        x = x, z = z, radius = fire.radius, every = fire.every, damage = fire.damage,
    })
    common.show_area(api, "fire_" .. count, { x = x, y = y, z = z }, fire.radius, settings.HARM_COLOR, nil, chara)
end

function M.tick(api, dt)
    for n, left in pairs(lit) do
        lit[n] = left - dt
        if lit[n] <= 0 then
            put_out(api, n)
        end
    end
end

function M.stop(api)
    for n in pairs(lit) do
        put_out(api, n)
    end
end

return M
