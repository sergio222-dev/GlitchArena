-- A harpy whose every move these rules choose: the boss and the two it calls.
-- Left to itself the game's harpy flies to a point of its own, and when the
-- arena's edge keeps it from getting there it never stops trying, so nothing else
-- would start. The rules also choose the player it goes after: its own AI often
-- has none, and a move towards nobody flies straight on.

local harpy = require("boss_harpy_settings")
local settings = require("core_settings")
local common = require("core_common")
local enmity = require("mech_enmity")
local move_runner = require("coop/forge/move_runner")

local M = {}

-- id: the enemy's
-- move: the move it was told to do last; move_time: seconds since then
-- prey: the player that move is after
-- reeling: seconds it has been reacting to a hit
function M.new(id)
    return { id = id, move_time = 0, reeling = 0 }
end

-- Keeps it low enough to be hit from the ground.
function M.keep_height(flyer, dt)
    local at, chara = common.boss_position(flyer.id)
    if not at then
        return
    end
    local height = chara:call("get_Transform"):call("get_UniversalPosition").y
        - (common.floor_height(chara, at.x, at.z) or settings.HOWL_SPOT.y)
    local off = math.max(harpy.MIN_HEIGHT, math.min(harpy.MAX_HEIGHT, height)) - height
    if off ~= 0 then
        local most = harpy.SINK_SPEED * dt
        move_runner.push_root(chara, 0, 0, math.max(-most, math.min(most, off)))
    end
end

-- Turns it to its player, and while it chases or claws also takes it there.
function M.follow(api, flyer, dt)
    flyer.move_time = flyer.move_time + dt
    local aim = harpy.AIM_SECONDS[flyer.move] or 0
    if flyer.move ~= "chase" and flyer.move_time > aim then
        return
    end
    local at, chara = common.boss_position(flyer.id)
    local player = flyer.prey and api.players.get(flyer.prey)
    if not (at and player and player.pos and move_runner.in_move(chara)) then
        return
    end
    local dx, dz = player.pos.x - at.x, player.pos.z - at.z
    local distance = math.sqrt(dx * dx + dz * dz)
    if distance < 0.5 then
        return
    end
    common.turn_to(chara, at, player.pos, harpy.TURN_SPEED * dt)
    if (flyer.move == "chase" or flyer.move == "claw") and distance > harpy.CHASE_STOP then
        local step = math.min(distance - harpy.CHASE_STOP, harpy.CHASE_SPEED * dt) / distance
        move_runner.push_root(chara, dx * step, dz * step, 0)
    end
end

-- Starts its next move when the last one is over. `choose` gets its body and how
-- far the player it goes for is (nil with nobody standing), and gives the move.
function M.act(api, flyer, dt, choose)
    local at, chara = common.boss_position(flyer.id)
    if not chara or chara:call("get_IsDead") then
        return
    end
    if move_runner.in_move(chara) then
        flyer.reeling = 0
        return
    end
    if common.is_reeling(chara) and flyer.reeling < harpy.REEL_SECONDS then
        flyer.reeling = flyer.reeling + dt
        return
    end
    local prey, distance = enmity.prey(api, chara, common.standing_players(api), at)
    local move = choose(chara, distance)
    if move_runner.editor(chara, { kind = "play", move = move }) then
        flyer.move, flyer.move_time, flyer.prey = move, 0, prey
        if move ~= "chase" then
            api.log.info(string.format("harpy: %s at %.0f, %.0f, after %s", move, at.x, at.z, tostring(prey)))
        end
    end
end

return M
