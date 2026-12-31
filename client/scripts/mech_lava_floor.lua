-- The pools of lava and the wolf's fires: hurts this game's own player every little while they stand in
-- one. It doesn't make them flinch, so they can always walk out.

local debuff = require("mech_debuff")
local hurt = require("core_hurt")
local trapped = require("mech_trapped")

local M = {}

local wait = 0      -- seconds until it hurts again

function M.tick(api, dt)
    wait = math.max(0, wait - dt)
    local me = api.players.me()
    if wait > 0 or trapped.held() or not (me and me.pos and me.alive and me.grounded) or me.downed then
        return
    end
    for _, pool in api.state.table("lava"):each() do
        local dx, dz = me.pos.x - pool.x, me.pos.z - pool.z
        if dx * dx + dz * dz <= pool.radius * pool.radius then
            wait = pool.every
            hurt.burn(api, pool.damage * debuff.fury())
            return
        end
    end
end

return M
