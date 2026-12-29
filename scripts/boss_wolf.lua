-- The Alpha Wolf. Its powers, its phases and the monoliths are in boss_wolf_powers.lua. This is
-- what opens the phases: at 75% and at 25% HP it dashes to the middle and howls, and whoever
-- has no stone between them and the wolf when it ends is hurt. The stones stand from the
-- start (mech_pillars.lua) and the first howl breaks two of the four. At 50% it leaps away and
-- copies of it charge across the arena, one by one. Runs on the host only.

local settings = require("core_settings")
local wolf = require("boss_wolf_settings")
local common = require("core_common")
local howl = require("mech_howl")
local pillars = require("mech_pillars")
local powers = require("boss_wolf_powers")
local props = require("mech_props")

local M = { settings = wolf }

local CHARGE_TAG = "charge"

-- stampede: seconds since the stampede began, nil outside it
-- charging: whether the first copy has set off
-- copies: where each copy started, by id
-- raised: whether the stones were placed in this fight
-- leaving: the copies that finished their charge: seconds until they go, by id
local run = {}

-- ── the howls ───────────────────────────────────────────────────────────────

local function call_pack(api, wolves)
    local count = wolves * api.players.count()
    local base = api.enemies.stats(wolf.PACK_WOLF)
    for n = 1, count do
        local at = math.rad(n * 360 / count)
        local spot = {
            x = settings.HOWL_SPOT.x + math.cos(at) * 4,
            y = settings.HOWL_SPOT.y,
            z = settings.HOWL_SPOT.z + math.sin(at) * 4,
        }
        local id, reason = api.enemies.spawn(wolf.PACK_WOLF, spot, {
            tag = common.MINION_TAG, aggro = true, corpse_lifetime = common.CORPSE_SECONDS,
            stats = base and base.hp and { hp = math.floor(base.hp * settings.HELPER_HP + 0.5) } or nil,
        })
        if not id then
            api.log.info("a pack wolf did not appear: " .. tostring(reason))
        end
    end
end

local function start_howl(api, boss_id, kind)
    howl.start(api, boss_id, {
        damage = kind.damage, name = wolf.NAME, seconds = kind.seconds,
        covers = pillars.standing(), cover = wolf.PILLARS.cover / settings.STONE_RADIUS,
    }, function()
        pillars.shatter(api, kind.breaks)
        call_pack(api, kind.wolves)
    end)
end

-- ── the stampede ────────────────────────────────────────────────────────────

local function place_copies(api)
    local _, chara = common.boss_position(run.boss_id)
    for n, angle in ipairs(wolf.CHARGE_ANGLES) do
        local id, reason, spot = nil, "the boss's body was not found", nil
        if chara then
            -- they run through the air over gaps, so the floor only sets their height
            local at, distance = math.rad(angle), common.open_distance(chara, angle, wolf.CHARGE_DISTANCE)
            local x = settings.HOWL_SPOT.x + math.cos(at) * distance
            local z = settings.HOWL_SPOT.z + math.sin(at) * distance
            spot = { x = x, y = common.floor_height(chara, x, z) or settings.HOWL_SPOT.y, z = z }
            id, reason = api.enemies.spawn(wolf.CHARGE_WOLF, spot, {
                tag = CHARGE_TAG,
                yaw = math.atan(settings.HOWL_SPOT.x - spot.x, settings.HOWL_SPOT.z - spot.z),
                opening = "charge_" .. n,
                bounty = 0,
            })
        end
        if id then
            run.copies[id] = spot
            api.log.info(string.format("copy %d at %.1f, %.1f, %.1f", n, spot.x, spot.y, spot.z))
        else
            api.log.info("no copy at " .. angle .. " degrees: " .. tostring(reason))
        end
    end
end

-- A copy that got as far past the middle as it started from it is done, even if
-- its charge goes on: the arena is not the same size on every side.
local function check_copies()
    local middle = settings.HOWL_SPOT
    for id, start in pairs(run.copies) do
        local at = common.boss_position(id)
        if at then
            local sx, sz = start.x - middle.x, start.z - middle.z
            if (at.x - middle.x) * sx + (at.z - middle.z) * sz <= -(sx * sx + sz * sz) then
                run.copies[id] = nil
                run.leaving[id] = run.leaving[id] or 0.1
            end
        end
    end
end

local function end_stampede(api)
    run.stampede = nil
    run.copies = {}
    run.leaving = {}
    common.despawn_all(api.enemies, CHARGE_TAG)
end

local function start_stampede(api, boss_id)
    howl.stop(api)    -- the last howl may still be on
    run.boss_id = boss_id
    run.stampede = 0
    run.charging = false
    run.copies = {}
    run.leaving = {}
    common.status(api, wolf.NAME .. " is gone...")
    api.log.info("stampede")
end

local function stampede_tick(api, dt)
    if not run.stampede then
        return
    end
    local before = run.stampede
    run.stampede = before + dt
    if before < wolf.LEAP_SECONDS and run.stampede >= wolf.LEAP_SECONDS then
        place_copies(api)
    end
    local since_leap = run.stampede - wolf.LEAP_SECONDS
    if since_leap >= 0 and since_leap < 1 then
        common.push_to_middle(run.boss_id, dt, 1 - since_leap, 0)    -- high above, out of sight
    end
    check_copies()
    for id, left in pairs(run.leaving) do
        run.leaving[id] = left - dt
        if run.leaving[id] <= 0 then
            run.leaving[id] = nil
            run.copies[id] = nil
            api.enemies.despawn(id)
        end
    end
    if run.stampede >= wolf.STAMPEDE_SECONDS + settings.SIGNAL_GRACE then
        api.log.info("the boss's return never came: ending the stampede")
        end_stampede(api)
        common.status(api, "Defeat " .. wolf.NAME)
    elseif run.charging then
        common.status(api, "Dodge the charges!")
    elseif since_leap >= 0 then
        common.status(api, "They are about to charge! " .. math.max(1, math.ceil(wolf.CHARGE_WAIT - since_leap)))
    end
end

-- ── the boss's part of the rounds ───────────────────────────────────────────

-- The signals that start something, once in a fight each.
M.once = {
    [wolf.STAMPEDE_SIGNAL] = function(api, id)
        powers.opened()
        start_stampede(api, id)
    end,
}
for signal, kind in pairs(wolf.HOWLS) do
    M.once[signal] = function(api, id)
        powers.opened()
        start_howl(api, id, kind)
    end
end

-- The signals that come within a howl or a stampede.
M.on_signal = {
    [settings.HOWL_IMPACT] = howl.impact,
    [wolf.CHARGE_START] = function(api)
        if run.stampede then
            run.charging = true
            api.log.info(string.format("a copy charges at %.1fs", run.stampede))
        end
    end,
    [wolf.CHARGE_DONE] = function(_, id)
        if run.stampede then
            run.leaving[id] = 0.3    -- its flash covers it
        end
    end,
    [wolf.BOSS_BACK] = function(api)
        if run.stampede then
            api.log.info(string.format("the boss is back at %.1fs", run.stampede))
            end_stampede(api)
            common.status(api, "Defeat " .. wolf.NAME)
        end
    end,
}

for signal, act in pairs(powers.on_signal) do
    M.on_signal[signal] = act
end

-- Nothing of ours stops the wolf nor its copies while they run a player over. After a hunt the
-- stones and tents wait for the wolf to be out of them.
local function clear_way(api)
    local through = run.stampede ~= nil or powers.hunting()
    if not through and run.through then
        local at = common.boss_position(run.id)
        local clear = wolf.PILLARS.clear
        through = at ~= nil and (pillars.is_near(at, clear) or props.is_near(at, clear))
    end
    run.through = through
    pillars.let_through(api, through)
end

function M.start(api, id)
    run = { id = id, copies = {}, leaving = {} }
    powers.start(api, id)
end

function M.tick(api, dt)
    if not run.raised then
        local _, chara = common.boss_position(run.id)
        if chara then
            run.raised = true
            pillars.raise(api, chara, wolf.PILLARS)
        end
    end
    howl.tick(api, dt)
    stampede_tick(api, dt)
    powers.tick(api, dt, howl.running() or run.stampede ~= nil)
    clear_way(api)
end

function M.stop(api)
    howl.stop(api)
    end_stampede(api)
    pillars.stop(api)
    powers.stop(api)
end

return M
