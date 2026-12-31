-- The lava: two mini golems that hunt the players and leave a pool of lava where
-- they die. The pools stay until the fight ends, and each game hurts its own player
-- in them (client/scripts/mech_lava_floor.lua). Runs on the host only.

local place = require("core_place")
local settings = require("core_settings")
local golem = require("boss_golem_settings")
local common = require("core_common")

local M = {}

local MARKER_SECONDS = 5

local carriers = {}     -- { id, at } each: the enemy's and where it was last seen
local pools = 0         -- how many there are
local shown             -- seconds until the marks of where they came go, or nil

local function hide_marks(api)
    for n = 1, golem.LAVA.count do
        api.markers.hide("lava_carrier_" .. n)
    end
    shown = nil
end

function M.stop(api)
    hide_marks(api)
    for n = 1, pools do
        api.state.table("lava"):remove(tostring(n))
        common.hide_area(api, "lava_" .. n)
    end
    carriers, pools = {}, 0
end

function M.start(api, boss_id)
    local rules = golem.LAVA
    local _, chara = common.boss_position(boss_id)
    local base, reason = api.enemies.stats(rules.ENEMY)
    if not chara or not base then
        api.log.info("no lava: " .. tostring(reason or "no boss"))
        return
    end
    for n = 1, rules.count do
        local spot = common.floor_spot(chara, 90 + 360 / rules.count * n, rules.distance)
        local id
        if spot then
            id, reason = api.enemies.spawn(rules.ENEMY, spot, {
                tag = common.MINION_TAG, aggro = true, on_authority = true,
                corpse_lifetime = common.CORPSE_SECONDS,
                stats = { hp = common.helper_hp(api, base.hp * rules.toughness) },
            })
        end
        if id then
            carriers[#carriers + 1] = { id = id, at = spot }
            api.markers.show("lava_carrier_" .. n, { pos = spot, radius = 2, color = settings.WARNING_COLOR, label = "Lava" })
        else
            api.log.info("a lava golem is missing: " .. tostring(reason))
        end
    end
    shown = MARKER_SECONDS
    common.status(api, "They leave lava where they die!")
    api.log.info(#carriers .. " lava golems")
end

local function pour(api, at, boss_id)
    local rules = golem.LAVA
    local _, chara = common.boss_position(boss_id)
    local y = chara and common.floor_height(chara, at.x, at.z) or place.now.middle.y
    pools = pools + 1
    api.state.table("lava"):set(tostring(pools), {
        x = at.x, z = at.z, radius = rules.radius, every = rules.every,
        damage = rules.damage * (api.players.count() == 1 and golem.ALONE.damage or 1),
    })
    common.show_area(api, "lava_" .. pools, { x = at.x, y = y, z = at.z }, rules.radius, settings.HARM_COLOR, nil, chara)
    api.log.info(string.format("lava at %.1f, %.1f", at.x, at.z))
end

function M.tick(api, dt, boss_id)
    if shown then
        shown = shown - dt
        if shown <= 0 then
            hide_marks(api)
        end
    end
    for n = #carriers, 1, -1 do
        local carrier = carriers[n]
        carrier.at = common.boss_position(carrier.id) or carrier.at
        local row = api.enemies.get(carrier.id)
        if not row or row.state == "dead" then
            table.remove(carriers, n)
            pour(api, carrier.at, boss_id)
            if #carriers == 0 then
                common.status(api, "Defeat " .. golem.NAME)
            end
        end
    end
end

return M
