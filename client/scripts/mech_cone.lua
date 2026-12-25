-- A boss's attack: this game checks whether it reaches its own player and hurts
-- them. The host shares each one once, when it lands. One with `only` is meant for
-- that player and goes past everyone else.

local blast = require("mech_blast")
local debuff = require("mech_debuff")
local hurt = require("core_hurt")
local shape = require("core_cone_shape")
local shield = require("mech_shield")
local slow = require("mech_slow")
local trapped = require("mech_trapped")

local M = {}

local last_wave       -- the last wave that hurt this player
local handled = {}    -- the hits already looked at, by key

-- How much of a hit reaches someone at `pos`, from 0 to 1.
function M.strength(cone, pos)
    if not cone.near then
        return 1
    end
    local distance = math.sqrt((pos.x - cone.x) ^ 2 + (pos.z - cone.z) ^ 2)
    return math.max(0, math.min(1, (distance - cone.near) / (cone.full - cone.near)))
end

local function look_at(api, cone)
    local me = api.players.me()
    if cone.only and not (me and me.pid == cone.only) then
        return
    end
    if not (me and me.pos and me.alive and not me.downed) or not shape.holds(cone, me.pos, 0) then
        return
    end
    if trapped.held() or (cone.wave and cone.wave == last_wave) then
        return
    end
    local strength = M.strength(cone, me.pos)
    if strength == 0 then
        return
    end
    last_wave = cone.wave or last_wave
    if shield.protects() then
        api.log.info(cone.name .. " held back by a shield")
        return
    end
    api.log.info(cone.name .. " hit")
    local push = cone.launch and { x = cone.dx * cone.launch, y = cone.lift, z = cone.dz * cone.launch }
    if cone.share then
        hurt.share(api, cone.share * strength * debuff.factor(), push)
    else
        hurt.amount(api, cone.damage * strength * debuff.factor(), push)
    end
    if cone.slow then
        slow.add(cone.slow)
    end
    if cone.debuff then
        debuff.add()
    end
end

function M.tick(api)
    local seen = {}
    for key, cone in api.state.table("cone"):each() do
        seen[key] = true
        if not handled[key] then
            if cone.blast then
                blast.show(cone)
            end
            look_at(api, cone)
        end
    end
    handled = seen
end

return M
