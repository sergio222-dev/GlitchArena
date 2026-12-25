-- The shields the orbs give, on every player's game: keeps this game's own player
-- from taking damage while they stand in one. The host draws them as markers.

local hooks = require("coop/core/hook_registry")
local immune = require("dev_immune")    -- F7, for testing
local trapped = require("mech_trapped")

local M = {}

local inside = {}       -- the colours of the shields this player stands in

function M.tick(api)
    inside = {}
    local me = api.players.me()
    if not (me and me.pos) then
        return
    end
    for color, shield in api.state.table("shield"):each() do
        local dx, dz = me.pos.x - shield.x, me.pos.z - shield.z
        if dx * dx + dz * dz <= shield.radius * shield.radius then
            inside[color] = true
        end
    end
end

-- Whether this player is in a shield; with `color`, in one of that colour.
function M.protects(color)
    if color then
        return inside[color] == true
    end
    return next(inside) ~= nil
end

function M.stop()
    inside = {}
end

-- The hits of the game's own enemies; the boss's attacks ask M.protects.
hooks.add("app.HitController", "calcDamageValue(app.HitController.DamageInfo)", {
    name = "bossstrat_shield",
    pre = function(args, ctx)
        ctx.info = (next(inside) or immune.on() or trapped.held()) and sdk.to_managed_object(args[3]) or nil
    end,
    post = function(retval, ctx)
        local info = ctx.info
        ctx.info = nil
        local characters = info and sdk.get_managed_singleton("app.CharacterManager")
        local player = characters and characters:call("get_ManualPlayer")
        local hit = info and info["<DamageHitController>k__BackingField"]
        if player and hit and hit:get_address() == player:call("get_Hit"):get_address() then
            info.Damage = 0.0
        end
        return retval
    end,
})

return M
