-- The Alpha Wolf. Its powers, its phases and the monoliths are in boss_wolf_powers.lua. This is
-- what opens the phases: at 75% and at 25% HP it dashes to the middle and howls, and whoever
-- has no stone between them and the wolf when it ends is hurt. The stones stand from the
-- start (mech_pillars.lua) and the first howl breaks two of the four, and the last one the others. At 50% the
-- monoliths come, without a move of its own. Runs on the host only.

local place = require("core_place")
local settings = require("core_settings")
local wolf = require("boss_wolf_settings")
local common = require("core_common")
local howl = require("mech_howl")
local pillars = require("mech_pillars")
local powers = require("boss_wolf_powers")
local props = require("mech_props")
local tower = require("mech_tower")

local M = { settings = wolf }

-- id: the boss's; raised: whether the stones were placed in this fight
-- through: whether bodies go through what is fixed now
local run = {}

-- ── the howls ───────────────────────────────────────────────────────────────

local function call_pack(api, wolves)
    local count = wolves * api.players.count()
    local base = api.enemies.stats(wolf.PACK_WOLF)
    for n = 1, count do
        local at = math.rad(n * 360 / count)
        local spot = {
            x = place.now.middle.x + math.cos(at) * 4,
            y = place.now.middle.y,
            z = place.now.middle.z + math.sin(at) * 4,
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

-- ── the boss's part of the rounds ───────────────────────────────────────────

-- The signals that start something, once in a fight each.
M.once = {}
for signal, kind in pairs(wolf.HOWLS) do
    M.once[signal] = function(api, id)
        powers.opened()
        start_howl(api, id, kind)
    end
end

-- The signals that come within a howl.
M.on_signal = { [settings.HOWL_IMPACT] = howl.impact }
for signal, act in pairs(powers.on_signal) do
    M.on_signal[signal] = act
end

-- Nothing of ours that is fixed stops the wolf while it runs after a player. After a hunt the
-- stones and tents wait for the wolf to be out of them.
local function clear_way(api)
    local through = powers.hunting()
    if not through and run.through then
        local at = common.boss_position(run.id)
        local clear = wolf.PILLARS.clear
        through = at ~= nil and (pillars.is_near(at, clear) or props.is_near(at, clear))
    end
    run.through = through
    pillars.let_through(api, through)
end

function M.kept_free()
    return tower.kept_free(wolf.ROCK)
end

function M.start(api, id)
    run = { id = id }
    powers.start(api, id)
end

function M.tick(api, dt)
    if not run.raised then
        local _, chara = common.boss_position(run.id)
        if chara then
            run.raised = true
            pillars.raise(api, chara, wolf.PILLARS)
            tower.raise_at_spot(api, chara, wolf.ROCK)
        end
    end
    howl.tick(api, dt)
    powers.tick(api, dt, howl.running())
    clear_way(api)
    tower.tick(api, dt, run.id, wolf)
end

function M.stop(api)
    howl.stop(api)
    pillars.stop(api)
    tower.stop(api)
    powers.stop(api)
end

return M
