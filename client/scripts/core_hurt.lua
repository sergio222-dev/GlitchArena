-- Damages this game's own player and sends them flying. The api has no call for
-- it, so this hands the game a hit of its own, the way DD2gether does
-- (coop/sync/wipe.lua and coop/sync/ragdoll).

local frame_queue = require("coop/core/frame_queue")
local safe_state = require("coop/core/safe_state")
local hooks = require("coop/core/hook_registry")
local immune = require("dev_immune")

local M = {}

local FLIGHT = "DmgRagdollBlown"
local FLINCH = "DmgShrinkS"
local PRIORITY = 10
local WAIT_SECONDS = 0.5    -- a flight that has not begun by then is given up

local launch    -- { player, velocity, till } for the flight just asked for

-- The game works out a flight's speed from the hit behind it. Ours has none, so
-- the speed is written here.
hooks.add("app.DamageRagdollBlow", "calcVelocity", {
    name = "bossstrat_launch",
    pre = function(args, ctx)
        ctx.act = launch and sdk.to_managed_object(args[2]) or nil
    end,
    post = function(retval, ctx)
        local act, flight = ctx.act, launch
        ctx.act = nil
        if not (act and flight) then
            return retval
        end
        local chara = act:get_field("<CompoChara>k__BackingField")
        if chara and chara:get_address() == flight.player and os.clock() < flight.till then
            launch = nil
            local velocity = act:get_field("RagdollVelocity")
            velocity:set_field("_HasValue", true)
            velocity:set_field("_Value", flight.velocity)
            act:set_field("RagdollVelocity", velocity)
            act:set_field("RagdollVelocityJointName", sdk.create_managed_string("Spine_2"))
            if act:get_field("RagdollVelocityCommonFactor") <= 0 then
                act:set_field("RagdollVelocityCommonFactor", 1.0)
            end
        end
        return retval
    end,
})

-- `amount_of` gives the HP to take from the player's full HP. With `quiet` they
-- don't even flinch.
local function player(api, amount_of, push, quiet)
    -- late in the frame, when the game's characters are done updating
    frame_queue.post_late("bossstrat:hurt", function()
        local characters = sdk.get_managed_singleton("app.CharacterManager")
        local player = characters and characters:call("get_ManualPlayer")
        if not (player and player:call("get_Valid") and safe_state.safe_to_write()) or player:call("get_IsDead") then
            api.log.info("damage skipped: the player is not ready")
            return
        end
        local hit = player:call("get_Hit")
        local before = hit:call("get_Hp")
        local damage = amount_of(hit:call("get_OriginalMaxHp"))
        if immune.on() then
            immune.held_back(api, damage, before)
            return
        end
        local info = sdk.create_instance("app.HitController.DamageInfo")
        info.Damage = damage
        info.IsDirectDamage = true
        info["<DamageHitController>k__BackingField"] = hit
        hit:call("updateDamageHp(app.HitController.DamageInfo, System.Single, System.Boolean)", info, damage, false)
        api.log.info(string.format("damage taken %.0f: HP %.0f -> %.0f", damage, before, hit:call("get_Hp")))
        if damage < before and not quiet then    -- otherwise DD2gether puts them down itself
            if push then
                launch = { player = player:get_address(), velocity = Vector3f.new(push.x, push.y, push.z),
                    till = os.clock() + WAIT_SECONDS }
            end
            player:call("get_ActionManager"):call("requestActionCore", PRIORITY, push and FLIGHT or FLINCH, 0)
        end
    end)
end

-- Takes a part of the player's full HP, from 0 to 1. `push` is the speed they fly
-- off with: { x, y, z } in metres per second. Without it they only flinch.
function M.share(api, share, push)
    player(api, function(full)
        return full * share
    end, push)
end

-- Takes this many HP, whoever the player is.
function M.amount(api, amount, push)
    player(api, function()
        return amount
    end, push)
end

-- Takes this many HP, or this share of the full HP, without stopping what the player is doing.
function M.burn(api, amount, share)
    player(api, function(full)
        return share and full * share or amount
    end, nil, true)
end

return M
