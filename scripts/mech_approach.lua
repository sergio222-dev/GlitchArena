-- The wait before a fight: the boss stands in the arena and does nothing until a player comes
-- within the arena's `start` of it, or hurts it from afar. It is kept still by its WAIT_MOVE, a move
-- of its enemy file played over and over, or without one by turning its AI off.
-- Runs on the host only.

local place = require("core_place")
local settings = require("core_settings")
local common = require("core_common")
local body = require("boss_golem_body")
local frame_queue = require("coop/core/frame_queue")
local move_runner = require("coop/forge/move_runner")
local intro = require("scene_intro")
local safe_state = require("coop/core/safe_state")

local M = {}

local WAKE_SECONDS = 12     -- how long the boss may take to appear before the fight goes on without a wait
local HURT = 0.999          -- share of its HP under which it was hit

-- id: the boss; boss: its rules; waited: seconds waited for it to appear
local run

local function set_ai(chara, on)
    local monster = chara:call("get_Valid") and chara.EnemyCtrl and chara.EnemyCtrl.Ch2
    local ai = monster and monster._ActInter
    if ai and ai:call("get_Enabled") ~= on then
        ai:call("set_Enabled", on)
    end
end

-- Turns an enemy's own mind on or off. Late in the frame, when the game's characters are done updating.
function M.set_ai(id, on)
    frame_queue.post_late("bossstrat:approach", function()
        local _, chara = common.boss_position(id)
        if chara and safe_state.safe_to_write() then
            set_ai(chara, on)
        end
    end)
end

function M.stop()
    run = nil
end

function M.start(api, id, boss)
    run = { id = id, boss = boss, waited = 0 }
    common.status(api, "Get close to " .. boss.settings.NAME .. " to start the fight")
    -- after a scene it goes from one move to the other, without a moment to act
    local _, chara = common.boss_position(id)
    if chara and boss.settings.WAIT_MOVE then
        move_runner.editor(chara, { kind = "play", move = boss.settings.WAIT_MOVE })
    end
end

-- Its own mind takes over again.
local function finish(api, chara, why)
    if chara and run.boss.settings.WAIT_MOVE then
        move_runner.editor(chara, { kind = "stop" })
    elseif chara then
        M.set_ai(run.id, true)
    end
    api.log.info("approach: the fight begins, " .. why)
    M.stop()
    return true
end

-- Whether the fight begins now.
function M.tick(api, dt)
    local at, chara = common.boss_position(run.id)
    if api.enemies.count(common.BOSS_TAG, "alive") == 0 then
        return finish(api, chara, "the boss is gone")
    end
    if not at or not body.is_awake(chara) then
        run.waited = run.waited + dt
        return run.waited >= WAKE_SECONDS and finish(api, chara, "the boss never appeared")
    end
    local pid, distance = common.nearest_player(common.standing_players(api), at)
    if pid and distance <= (place.now.start or settings.START_DISTANCE) then
        return finish(api, chara, string.format("%s is %.1f m away", pid, distance))
    elseif chara:call("get_Hp") < chara:call("get_OriginalMaxHp") * HURT then
        return finish(api, chara, "the boss was hit")
    end
    local move = run.boss.settings.WAIT_MOVE
    if not move then
        M.set_ai(run.id, false)
    elseif not move_runner.in_move(chara) then
        move_runner.editor(chara, { kind = "play", move = move })
    end
    if run.boss.settings.INTRO then
        intro.face_players(api, chara, at, dt)
    end
    if run.boss.wait then
        run.boss.wait(run.id, dt)
    end
    return false
end

return M
