-- What a boss says during its fight and when it ends, without stopping anything. The lines are
-- SPEECH in the boss's settings; client/scripts/speech.lua shows them under its health bar, in
-- each player's language. Runs on the host only.

local common = require("common")

local M = {}

-- script: the boss's SPEECH, id: the boss, phase: the one it is in
-- queue: the lines still to say; left: seconds the current one stays, or nil; wait: seconds of silence before the next
local run

local function shared(api)
    return api.state.table("speech")
end

function M.stop(api)
    run = nil
    shared(api):remove("now")
end

local function say_next(lines)
    run.queue = { table.unpack(lines) }
    run.wait = lines[1] and lines[1].wait or 0
end

function M.start(api, id, script)
    M.stop(api)
    if script then
        run = { script = script, id = id, queue = {}, wait = 0 }
    end
end

-- The last words of a fight, by `ending`: "defeated" or "wins". Returns how many seconds they last.
function M.finish(api, ending)
    local lines = run and run.script[ending]
    if not lines then
        M.stop(api)
        return 0
    end
    run.over, run.left = true, nil     -- what it was saying is cut
    shared(api):remove("now")
    say_next(lines)
    local total = 0
    for _, line in ipairs(lines) do
        total = total + (line.wait or 0) + line.seconds
    end
    return total
end

-- A new phase drops what was still to say in the one before, so lines never pile up when the
-- boss loses its HP fast.
local function enter_phase()
    local _, chara = common.boss_position(run.id)
    if run.over or not chara then
        return
    end
    local share, phase = chara:call("get_Hp") / chara:call("get_OriginalMaxHp"), nil
    for _, other in ipairs(run.script.phases) do
        if share <= other.hp then
            phase = other
        end
    end
    if phase and phase ~= run.phase then
        run.phase = phase
        say_next(phase.lines)
    end
end

function M.tick(api, dt)
    if not run then
        return
    end
    enter_phase()
    if run.left then
        run.left = run.left - dt
        if run.left > 0 then
            return
        end
        run.left = nil
        shared(api):remove("now")
    else
        run.wait = run.wait - dt
    end
    local line = run.queue[1]
    if line and run.wait <= 0 then
        table.remove(run.queue, 1)
        run.left = line.seconds
        run.wait = run.queue[1] and run.queue[1].wait or 0
        shared(api):set("now", { text = line.text })
    end
end

return M
