-- The arena's edge during a fight. Each game holds its own player
-- (client/scripts/mech_ring.lua); the rest is held here. Runs on the host only.

local place = require("core_place")
local settings = require("core_settings")
local common = require("core_common")
local move_runner = require("coop/forge/move_runner")
local props = require("mech_props")

local M = {}

local POST_TAG = "arena_post"

local up = false      -- whether the posts stand
local chest_spot      -- where a chest can stand, once a fight has begun
local strays = {}     -- seconds until a player far outside may be brought back again, by player id

function M.stop(api)
    up, strays = false, {}
    api.state.table("arena"):remove("now")
    common.despawn_all(api.gimmicks, POST_TAG)
    props.stop(api)
end

function M.chest_spot()
    return chest_spot or place.now.middle
end

-- Closes the arena in use and puts out what lies in it. `chara`: any body there. `free`: as in mech_props.lua.
function M.raise(api, chara, free)
    up = true
    chest_spot = common.floor_spot(chara, place.now.chest.angle, place.now.chest.distance)
    local middle, wanted = place.now.middle, place.now.radius + settings.ARENA_POST_GAP
    local placed = 0
    for n = 1, settings.ARENA_POSTS do
        local angle = n * 360 / settings.ARENA_POSTS
        local at = math.rad(angle)
        local x, z = middle.x + math.cos(at) * wanted, middle.z + math.sin(at) * wanted
        local y = common.open_distance(chara, angle, wanted) == wanted and common.floor_height(chara, x, z)
        if y and api.gimmicks.spawn(settings.ARENA_POST, { x = x, y = y, z = z },
                { tag = POST_TAG, yaw = math.atan(middle.x - x, middle.z - z) }) then
            placed = placed + 1
        end
    end
    api.state.table("arena"):set("now", {
        x = middle.x, z = middle.z, radius = place.now.radius, scale = settings.ARENA_POST_SCALE,
    })
    props.raise(api, chara, free)
    api.log.info(string.format("arena closed with %d of %d posts", placed, settings.ARENA_POSTS))
end

-- Holds the enemies, and brings back players who are too far away to be pushed. `free`: as in M.raise.
function M.tick(api, dt, free)
    props.tick(api, dt)
    local middle = place.now.middle
    for _, tag in ipairs({ common.BOSS_TAG, common.MINION_TAG }) do
        for id in api.enemies.each(tag) do
            local at, chara = common.boss_position(id)
            if at then
                if not up then
                    M.raise(api, chara, free)
                end
                local dx, dz = at.x - middle.x, at.z - middle.z
                local distance = math.sqrt(dx * dx + dz * dz)
                if distance > place.now.radius then
                    local back = math.min(distance - place.now.radius, settings.ARENA_PULL * dt) / distance
                    move_runner.push_root(chara, -dx * back, -dz * back, 0)
                end
            end
        end
    end
    for _, player in ipairs(api.players.all()) do
        local wait = (strays[player.pid] or 0) - dt
        strays[player.pid] = wait
        if wait <= 0 and player.pos and player.alive and not player.downed then
            local dx, dz = player.pos.x - middle.x, player.pos.z - middle.z
            if math.sqrt(dx * dx + dz * dz) > place.now.radius + settings.STRAY_DISTANCE then
                strays[player.pid] = settings.STRAY_SECONDS
                api.players.warp(player.pid, place.now.landing)
                api.log.info("a player far outside the arena is brought back")
            end
        end
    end
end

return M
