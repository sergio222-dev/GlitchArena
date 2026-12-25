-- While a mini golem holds this game's own player: keeps them in place and takes
-- their HP little by little. Each time it makes them flinch, so they can't fight.

local hurt = require("core_hurt")
local move_runner = require("coop/forge/move_runner")

local M = {}

local WINDOW = "trap"
local PULL = 20     -- metres per second at most, faster than anyone runs

local held = false
local wait = 0      -- seconds until it takes HP again

-- Nothing but the trap itself hurts a player who is held.
function M.held()
    return held
end

function M.stop(api)
    held = false
    api.ui.hide(WINDOW)
end

function M.tick(api, dt)
    local trap = api.state.table("trap"):get("now")
    local me = api.players.me()
    if not (trap and me and me.pid == trap.pid and me.alive) or me.downed then
        M.stop(api)
        return
    end
    if not held then
        held, wait = true, trap.every
        api.ui.show(WINDOW, {
            anchor = "bottom", input = "none", frame = false,
            { kind = "text", text = "TRAPPED: the others must kill the mini golem", color = api.hud.RED },
        })
    end
    local player = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
    if player then
        local at = player:call("get_Transform"):call("get_UniversalPosition")
        local dx, dz = trap.x - at.x, trap.z - at.z
        local distance = math.sqrt(dx * dx + dz * dz)
        if distance > 0.05 then
            local share = math.min(1, PULL * dt / distance)
            move_runner.push_root(player, dx * share, dz * share, 0)
        end
    end
    wait = wait - dt
    if wait <= 0 then
        wait = wait + trap.every
        hurt.amount(api, trap.damage)
    end
end

return M
