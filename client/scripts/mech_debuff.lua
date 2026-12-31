-- What makes the boss hurt this game's own player more. The golem's tumult leaves a
-- debuff on them: every stack makes what it does hurt more, and they all go together when
-- the time is up. The wolf's fury (scripts/boss_wolf_powers.lua) counts for everyone.

local hooks = require("coop/core/hook_registry")

local M = {}

local WINDOW = "debuff"

local stacks, left = 0, 0
local fury = 1  -- what the wolf's fury multiplies damage by
local rules     -- { more, seconds } while the fight that uses it lasts

-- What a hit's damage is multiplied by.
function M.factor()
    return fury * (rules and 1 + rules.more * stacks or 1)
end

-- The part of it that is the wolf's fury, for its fires.
function M.fury()
    return fury
end

function M.add()
    if rules then
        stacks, left = stacks + 1, rules.seconds
    end
end

function M.stop(api)
    stacks, rules, fury = 0, nil, 1
    api.ui.hide(WINDOW)
end

function M.tick(api, dt)
    rules = api.state.table("debuff"):get("now")
    local wild = api.state.table("fury"):get("now")
    fury = wild and wild.factor or 1
    local me = api.players.me()
    left = left - dt
    if stacks == 0 or left <= 0 or not rules or not (me and me.alive) or me.downed then
        stacks = 0
        api.ui.hide(WINDOW)
        return
    end
    api.ui.show(WINDOW, {
        anchor = "right", input = "none", frame = false,
        { kind = "text", color = api.hud.RED, text = string.format("Cracked x%d: +%.0f%% damage (%d s)",
            stacks, rules.more * stacks * 100, math.ceil(left)) },
    })
end

-- The boss's own attacks; its powers ask M.factor.
hooks.add("app.HitController", "calcDamageValue(app.HitController.DamageInfo)", {
    name = "bossstrat_debuff",
    pre = function(args, ctx)
        ctx.info = M.factor() > 1 and sdk.to_managed_object(args[3]) or nil
    end,
    post = function(retval, ctx)
        local info = ctx.info
        ctx.info = nil
        local characters = info and sdk.get_managed_singleton("app.CharacterManager")
        local player = characters and characters:call("get_ManualPlayer")
        local hit = info and info["<DamageHitController>k__BackingField"]
        if player and hit and hit:get_address() == player:call("get_Hit"):get_address() then
            info.Damage = info.Damage * M.factor()
        end
        return retval
    end,
})

return M
