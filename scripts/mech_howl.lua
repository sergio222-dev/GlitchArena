-- A charge that ends in an explosion over the whole arena: the boss goes to the
-- middle, counts down, and whoever has no stone between them and the boss is
-- hurt. Each player's game checks its own cover and takes the damage, in
-- client/scripts/init.lua. Runs on the host only.

local place = require("core_place")
local settings = require("core_settings")
local common = require("core_common")
local move_runner = require("coop/forge/move_runner")

local M = {}

-- The howl that runs, or nil: { step, left, from, boss, kind, on_land, cut }
--   step  "dash", "charge" and "blast"; left  seconds left in it
--   kind  what this howl does: { name, damage in HP or share of a player's
--         full HP }, and maybe
--         cover   how much wider or narrower than usual a stone covers
--         covers  where the stones that cover stand, when they aren't objects with STONE_TAG
--         shield  the colour of the only shield that holds it back, instead of stones
--         seconds the countdown, if it isn't HOWL_SECONDS
--         text    what the countdown says
local howl

-- One value, so every game gets the step and the position together.
local function share(api, step)
    howl.step = step
    api.state.table("howl"):set("now", {
        step = step, x = howl.from.x, z = howl.from.z, radius = settings.STONE_RADIUS * (howl.kind.cover or 1),
        damage = howl.kind.damage, share = howl.kind.share, shield = howl.kind.shield, covers = howl.kind.covers, launch = settings.LAUNCH_SPEED, lift = settings.LAUNCH_LIFT,
    })
end

-- The stones' size, for every game.
function M.show_stones(api, scale)
    api.state.table("stones"):set("now", { scale = scale })
end

-- Ends the howl and takes the stones away.
function M.stop(api)
    howl = nil
    api.state.table("howl"):remove("now")
    api.state.table("stones"):remove("now")
    common.despawn_all(api.gimmicks, common.STONE_TAG)
end

function M.running()
    return howl ~= nil
end

-- `on_land` is called when it explodes.
function M.start(api, boss, kind, on_land)
    howl = { left = settings.DASH_SECONDS, from = place.now.middle, boss = boss, kind = kind, on_land = on_land }
    share(api, "dash")
end

local function land(api)
    howl.left = settings.HOWL_RESULT_SECONDS
    share(api, "blast")
    common.status(api, "HOWL!")
    if howl.on_land then
        howl.on_land()
    end
end

-- The animation reached the explosion.
function M.impact(api)
    if howl and howl.step ~= "blast" then
        api.log.info(string.format("howl impact with %.2fs left on the count", howl.left))
        land(api)
    end
end

-- Logs once what took over when the boss stops howling early.
local function check_still_howling(api)
    local _, chara = common.boss_position(howl.boss)
    if howl.cut or not chara or move_runner.in_move(chara) then
        return
    end
    howl.cut = true
    local action = chara:call("get_ActionManager").CurrentActionList[0]
    api.log.info(string.format("howl cut short with %.1fs left by %s", howl.left,
        tostring(action and action.Name)))
end

function M.tick(api, dt)
    if not howl then
        return
    end
    if howl.step == "dash" then
        local rising = howl.left > settings.DASH_SECONDS / 2
        local lift = settings.DASH_HEIGHT * dt / (settings.DASH_SECONDS / 2)
        common.push_to_middle(howl.boss, dt, howl.left, rising and lift or -lift)
    end
    howl.left = howl.left - dt
    -- the count can run out a moment before the animation gets to the impact
    if howl.left > (howl.step == "charge" and -settings.SIGNAL_GRACE or 0) then
        if howl.step == "charge" then
            common.status(api, (howl.kind.text or "Take cover behind a stone!") .. " " .. math.max(1, math.ceil(howl.left)))
            if howl.left > 1 then    -- the animation may end a moment before the count
                check_still_howling(api)
            end
        end
    elseif howl.step == "dash" then
        howl.left = howl.kind.seconds or settings.HOWL_SECONDS
        howl.from = common.boss_position(howl.boss) or howl.from
        share(api, "charge")
        api.log.info(string.format("howl from %.1f, %.1f", howl.from.x, howl.from.z))
    elseif howl.step == "charge" then
        api.log.info("the howl's impact never came: landing it now")
        land(api)
    else
        local name = howl.kind.name
        M.stop(api)
        common.status(api, "Defeat " .. name)
    end
end

return M
