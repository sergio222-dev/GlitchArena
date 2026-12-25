-- The arena's edge during a fight. The posts only show where it is: what holds
-- this game's own player is a push back inside, because the game's collision of
-- an object made bigger can't be relied on. The host holds the enemies.

local move_runner = require("coop/forge/move_runner")
local stone_size = require("mech_stone_size")

local M = {}

local PULL = 20    -- metres per second at most, faster than anyone runs

function M.tick(api, dt)
    local ring = api.state.table("arena"):get("now")
    if not ring then
        return
    end
    stone_size.apply(api, "arena_post", ring.scale)
    local me = api.players.me()
    if not (me and me.alive and not me.downed) then
        return
    end
    local player = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
    if not player then
        return
    end
    local at = player:call("get_Transform"):call("get_UniversalPosition")
    local dx, dz = at.x - ring.x, at.z - ring.z
    local distance = math.sqrt(dx * dx + dz * dz)
    if distance > ring.radius then
        local back = math.min(distance - ring.radius, PULL * dt) / distance
        move_runner.push_root(player, -dx * back, -dz * back, 0)
    end
end

return M
