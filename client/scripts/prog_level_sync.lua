-- This game's half of the level sync (scripts/prog_level_sync.lua): while it is on, the attack
-- and defence of a piece above the boss's step are divided by STEP_RATE for every step
-- between them. Only the numbers the game computes with change, not the item or its looks.
--
-- It follows DD2gether's own hook for items' stats (coop/modes/custom_items_service),
-- so an update could break it: the gear would keep its full stats.

local custom_items = require("coop/modes/custom_items")
local hooks = require("coop/core/hook_registry")
local lane = require("coop/core/hook_lane")

local M = {}

local ABILITY = "app.ItemDefine.EquipmentAbilityParam"
local AFTER_ITEMS = 200     -- after DD2gether wrote the item's own stats
local NOTE_SECONDS = 1      -- the log tells what changed this long after a switch

-- The stats that grow with the steps (odd/tools/make_gear.py); the rest are the same in all.
local GROWING = { "physical", "magic", "shield_attack", "defence", "magic_defence" }

local rules         -- { step, above, rate } while the sync is on
local lowered = 0   -- pieces lowered since the last switch
local note          -- seconds until the log line

-- What an item's stats are multiplied by, or nil when it stays as it is.
local function share_of(item)
    local step = rules.above[item.key:match("^[^_]+")]
    return step and rules.rate ^ (rules.step - step) or nil
end

hooks.add("app.EquipParam", "applyParamter(app.ItemCommonParam, " .. ABILITY .. ")", {
    name = "bossstrat_level_sync",
    order = AFTER_ITEMS,
    pre = function(args, ctx)
        ctx.lower = nil
        if not rules or not custom_items.active() then
            return
        end
        local param = sdk.to_managed_object(args[3])
        local bonus = sdk.to_valuetype(args[4], ABILITY):get_field("Bonus")
        local item = param and bonus >= custom_items.MARKER_STEP
            and custom_items.of_row(param:get_field("_Id"), bonus)
        ctx.lower = item and share_of(item) and item or nil
        ctx.gear = ctx.lower and args[2] or nil
    end,
    post = function(retval, ctx)
        local item = ctx.lower
        ctx.lower = nil
        local share = item and rules and share_of(item)
        if share then
            local gear = sdk.to_managed_object(ctx.gear)
            for _, stat in ipairs(GROWING) do
                if item.stats[stat] then
                    gear:set_field(custom_items.STATS[stat], math.floor(item.stats[stat] * share + 0.5))
                end
            end
            lowered = lowered + 1
        end
        return retval
    end,
})

-- Makes the game compute the player's attack and defence again.
local function refresh(api)
    local posted = lane.post(function()
        local characters = sdk.get_managed_singleton("app.CharacterManager")
        local player = characters and characters:call("get_ManualPlayer")
        if player and player:call("get_Valid") then
            player:get_field("<DamageCalculator>k__BackingField"):call("updateParameters()")
        end
    end, "bossstrat:level_sync")
    if not posted then
        api.log.info("level sync: the stats could not be computed again")
    end
end

local function switch(api, new)
    rules, lowered, note = new, 0, NOTE_SECONDS
    refresh(api)
end

function M.tick(api, dt)
    local now = api.state.table("level_sync"):get("now")
    if (now and now.step) ~= (rules and rules.step) then
        switch(api, now)
    end
    if note then
        note = note - dt
        if note <= 0 then
            note = nil
            api.log.info(rules and string.format("level sync on: %d pieces lowered to step %g", lowered, rules.step)
                or "level sync off")
        end
    end
end

function M.stop(api)
    if rules then
        switch(api, nil)
        note = nil
    end
end

return M
