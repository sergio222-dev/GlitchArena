-- The trap: a mini golem that holds a player in place until it is killed. The player
-- it holds loses HP all the while and nothing the golem does hurts them (their own
-- game sees to it, client/scripts/mech_trapped.lua). A single player has nobody to free
-- them, so for them the mini golem only hunts. Runs on the host only.

local place = require("core_place")
local settings = require("core_settings")
local golem = require("boss_golem_settings")
local common = require("core_common")
local body = require("boss_golem_body")
local move_runner = require("coop/forge/move_runner")

local M = {}

local MARKER = "mini_golem"     -- shows where it comes
local MARKER_SECONDS = 5
local NOTE_SECONDS = 3

-- The mini golem that is out, or nil:
--   id       the enemy's
--   pid      the player it holds, nil when it only hunts
--   awake    whether the game has finished building it
--   age      seconds since it came; next_note: when it is next told to the log
local trap

function M.running()
    return trap ~= nil
end

-- The player who is held, or nil.
function M.held()
    return trap and trap.pid
end

function M.stop(api)
    if trap then
        api.state.table("trap"):remove("now")
        api.markers.hide(MARKER)
        trap = nil
    end
end

-- The place `distance` metres around the player that is farthest from the golem,
-- with a floor and inside the arena; where the player stands when there is none.
local function place_near(pos, distance, boss_id)
    local boss, chara = common.boss_position(boss_id)
    local middle = place.now.middle
    local best, most
    for angle = 0, 345, 15 do
        local x = pos.x + math.cos(math.rad(angle)) * distance
        local z = pos.z + math.sin(math.rad(angle)) * distance
        local inside = (x - middle.x) ^ 2 + (z - middle.z) ^ 2 <= (place.now.radius - 3) ^ 2
        local y = boss and inside and common.floor_height(chara, x, z)
        local away = y and (x - boss.x) ^ 2 + (z - boss.z) ^ 2
        if away and (not most or away > most) then
            best, most = { x = x, y = y, z = z }, away
        end
    end
    return best or { x = pos.x, y = pos.y, z = pos.z }
end

function M.start(api, boss_id)
    local players = common.standing_players(api)
    if #players == 0 then
        return
    end
    local rules = golem.TRAP
    local alone = api.players.count() == 1
    local target = players[math.random(#players)]
    local spot = place_near(target.pos, alone and rules.hunt_distance or rules.distance, boss_id)
    local base, reason = api.enemies.stats(rules.ENEMY)
    local id
    if base then
        id, reason = api.enemies.spawn(rules.ENEMY, spot, {
            tag = common.MINION_TAG, aggro = true, on_authority = true,
            corpse_lifetime = common.CORPSE_SECONDS,
            stats = { hp = common.helper_hp(api, base.hp) },
        })
    end
    if not id then
        api.log.info("no mini golem: " .. tostring(reason))
        return
    end
    trap = { id = id, age = 0, next_note = 0 }
    api.markers.show(MARKER, { pos = spot, radius = 2, color = settings.WARNING_COLOR, label = "Mini golem" })
    if alone then
        common.status(api, "A mini golem is after you!")
    else
        trap.pid = target.pid
        api.state.table("trap"):set("now", {
            pid = target.pid, x = target.pos.x, z = target.pos.z, damage = rules.damage, every = rules.every,
        })
        common.status(api, (target.name or target.steam_name or "A player")
            .. " is trapped! Kill the mini golem")
    end
    api.log.info(string.format("mini golem %s %s, at %.1f, %.1f, %.1f", alone and "hunts" or "traps", target.pid,
        spot.x, spot.y, spot.z))
end

local function finish(api, why)
    api.log.info("the mini golem is gone: " .. why)
    M.stop(api)
    common.status(api, "Defeat " .. golem.NAME)
end

function M.tick(api, dt)
    if not trap then
        return
    end
    local row = api.enemies.get(trap.id)
    if not row or row.state == "dead" then
        finish(api, "killed")
        return
    end
    local at, chara = common.boss_position(trap.id)
    if trap.age < MARKER_SECONDS and trap.age + dt >= MARKER_SECONDS then
        api.markers.hide(MARKER)
    end
    trap.age = trap.age + dt
    if trap.age >= trap.next_note then
        trap.next_note = trap.age + NOTE_SECONDS
        api.log.info("mini golem: " .. (chara and body.describe(chara) or "no body"))
    end
    if chara and not trap.awake then
        trap.awake = body.is_awake(chara)
        if trap.awake then
            api.log.info("mini golem: awake")
        end
    end
    if not trap.pid then
        return
    end
    local player = api.players.get(trap.pid)
    if not (player and player.alive) or player.downed then
        api.enemies.despawn(trap.id)
        finish(api, "nobody left to hold")
        return
    end
    if not chara then
        return
    end
    if not move_runner.in_move(chara) then
        move_runner.editor(chara, { kind = "play", move = "hold" })
    elseif player.pos then
        common.turn_to(chara, at, player.pos, golem.TURN_SPEED * dt)
    end
end

return M
