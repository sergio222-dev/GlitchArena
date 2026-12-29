-- For testing alone: F6 takes the boss's HP down to where its next phase begins,
-- and after the last one nearly to nothing. The phase then starts as in any fight.
-- Runs on the host only.

local common = require("core_common")
local frame_queue = require("coop/core/frame_queue")
local meter = require("dev_meter")

local M = {}

local F6 = 0x75
local BELOW = 0.005     -- share of its HP it goes under the start of the phase
local NEARLY_DOWN = 0.01

local down = false

local function lower(api, id, phases)
    local _, chara = common.boss_position(id)
    if not chara or chara:call("get_IsDead") then
        return
    end
    local hit = chara:call("get_Hit")
    local full, now = hit:call("get_OriginalMaxHp"), hit:call("get_Hp")
    local share = NEARLY_DOWN
    for _, phase in ipairs(phases) do    -- from the highest to the lowest
        if now > full * phase then
            share = phase - BELOW
            break
        end
    end
    local damage = now - full * share
    if damage <= 0 then
        return
    end
    local info = sdk.create_instance("app.HitController.DamageInfo")
    info.Damage = damage
    meter.skip(damage)
    info.IsDirectDamage = true
    info["<DamageHitController>k__BackingField"] = hit
    hit:call("updateDamageHp(app.HitController.DamageInfo, System.Single, System.Boolean)", info, damage, false)
    api.log.info(string.format("skip: the boss goes from %.0f to %.0f HP (%.1f%%)", now, hit:call("get_Hp"), share * 100))
end

-- `phases` are the shares of the boss's HP its phases begin at, highest first.
function M.tick(api, phases)
    local pressed = reframework:is_key_down(F6)
    if pressed and not down and api.players.count() == 1 then
        for id in api.enemies.each(common.BOSS_TAG) do
            -- late in the frame, when the game's characters are done updating
            frame_queue.post_late("bossstrat:skip", function()
                lower(api, id, phases)
            end)
        end
    end
    down = pressed
end

return M
