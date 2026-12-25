-- The golem's body. Only its medallions take damage: the game gives none to the
-- stone (part 0). In the game it also falls when they are all broken, which would
-- skip phases, so in enemies/golem.json every part has so much HP of its own that
-- no medallion ever breaks, and passes the whole hit on to the golem's HP (share 1).
-- This file tells the log how the hits go, to tune the fight.

local hooks = require("coop/core/hook_registry")
local unit_scales = require("coop/sync/enemies/unit_scales")

local M = {}

local watched   -- the address of the golem whose hits are logged
local notes = {}

function M.watch(chara)
    watched = chara and chara:get_address() or nil
end

-- Whether the game has finished building an enemy: until then it is neither drawn
-- nor moves.
function M.is_awake(chara)
    return chara:call("get_GameObject"):call("get_DrawSelf") == true
        and chara:call("get_ActionManager").CurrentActionList[0] ~= nil
end

-- Where an enemy is and what it is doing, as a line for the log.
function M.describe(chara)
    local at = chara:call("get_Transform"):call("get_UniversalPosition")
    local action = chara:call("get_ActionManager").CurrentActionList[0]
    return string.format("at %.1f, %.1f, %.1f, size %.2f, HP %.0f, awake %s, action %s", at.x, at.y, at.z,
        chara:call("get_Transform"):call("get_LocalScale").x, chara:call("get_Hp"),
        tostring(M.is_awake(chara)), action and tostring(action.Name) or "none")
end

-- The hits since the last call, as lines for the log.
function M.take_notes()
    local taken = notes
    notes = {}
    return taken
end

-- What the game itself passes on from each part, as one line; nil before it is known.
function M.game_shares(chara)
    local parts = unit_scales.body_parts(chara)
    if not parts then
        return nil
    end
    local list = {}
    for index, part in pairs(parts) do
        list[#list + 1] = { index = index, text = string.format("%d=%.2f", index, part.share) }
    end
    table.sort(list, function(a, b)
        return a.index < b.index
    end)
    for n, part in ipairs(list) do
        list[n] = part.text
    end
    return table.concat(list, " ")
end

hooks.add("app.HitController", "calcDamageValue(app.HitController.DamageInfo)", {
    name = "bossstrat_golem_hits",
    order = 200,    -- after everything that changes the damage
    pre = function(args, ctx)
        ctx.hit = watched and args[2] or nil
        ctx.info = watched and args[3] or nil
    end,
    post = function(retval, ctx)
        local hit = ctx.hit and sdk.to_managed_object(ctx.hit)
        local info = ctx.info and sdk.to_managed_object(ctx.info)
        ctx.hit, ctx.info = nil, nil
        local chara = hit and hit:get_field("<CachedCharacter>k__BackingField")
        if info and chara and chara:get_address() == watched then
            notes[#notes + 1] = string.format("part %s took %.0f", tostring(info.RegionStatusNo), info.Damage)
        end
        return retval
    end,
})

return M
