-- The Golem. The game's own AI walks it and chooses its plain attacks; every few
-- seconds these rules make it use the next power of its rotation. A power's move
-- sends one signal when its aim is set, which shows where it will land, and another
-- when it lands. Runs on the host only.

local settings = require("core_settings")
local golem = require("boss_golem_settings")
local body = require("boss_golem_body")
local common = require("core_common")
local enmity = require("mech_enmity")
local hits = require("mech_hits")
local trap = require("mech_trap")
local bombs = require("mech_bombs")
local lava = require("mech_lava")
local move_runner = require("coop/forge/move_runner")

local M = { settings = golem }

-- id: the enemy's
-- stage: the phase it is in, one of golem.STAGES
-- step: which power of the rotation is next
-- next_trap: seconds until the next mini golem
-- wait: seconds until it
-- lava_due: whether the lava comes once the bombs are over
-- power: the one it is using, nil between them; power_time: seconds since it began
-- prey: the player that power is after; targets: everyone a laser is after
-- set: what the warnings on the floor stand for, { shapes, markers, left }, or nil
-- watched: whether its hits are being logged
local run = {}

-- ── warnings on the floor ───────────────────────────────────────────────────

local function clear_warning(api)
    for n = 1, run.set and run.set.markers or 0 do
        api.markers.hide("golem_" .. n)
    end
    run.set = nil
end

local function begin_warning(api)
    clear_warning(api)
    run.set = { shapes = {}, markers = 0, left = golem.WARNING_SECONDS }
end

local function warn(api, pos, radius)
    run.set.markers = run.set.markers + 1
    api.markers.show("golem_" .. run.set.markers, { pos = pos, radius = radius, color = settings.WARNING_COLOR })
end

-- ── the powers ──────────────────────────────────────────────────────────────

local function damage_of(api, power)
    return power.damage * (api.players.count() == 1 and golem.ALONE.damage or 1)
end

-- Every shape of the warning hurts now.
local function burst(api, name, power)
    if not run.set then
        return
    end
    for _, shape in ipairs(run.set.shapes) do
        shape.name, shape.damage = name, damage_of(api, power)
        shape.launch, shape.lift = power.launch, power.lift
        hits.share(api, shape)
    end
    clear_warning(api)
end

-- The players the powers go for: not one who is held, whom they can't hurt.
local function targets_of(api)
    local list = {}
    for _, player in ipairs(common.standing_players(api)) do
        if player.pid ~= trap.held() then
            list[#list + 1] = player
        end
    end
    return list
end

-- A line from the golem through `target`, up to the arena's edge.
local function aim_line(api, at, chara, target)
    local dx, dz = target.x - at.x, target.z - at.z
    local distance = math.sqrt(dx * dx + dz * dz)
    if distance < 0.01 then
        return
    end
    dx, dz = dx / distance, dz / distance
    local power = golem.LASER
    local length = math.min(power.length, common.to_edge(at, dx, dz))
    for along = power.step, length, power.step do
        local x, z = at.x + dx * along, at.z + dz * along
        local y = common.floor_height(chara, x, z)
        if y then
            warn(api, { x = x, y = y, z = z }, power.half_width)
        end
    end
    run.set.shapes[#run.set.shapes + 1] = {
        x = at.x, y = target.y, z = at.z, dx = dx, dz = dz,
        length = length, half_width = power.half_width, blast = 1,
    }
end

local function lock_laser(api, id)
    local at, chara = common.boss_position(id)
    if not at then
        return
    end
    begin_warning(api)
    for _, pid in ipairs(run.targets or {}) do
        local target = api.players.get(pid)
        if target and target.pos then
            aim_line(api, at, chara, target.pos)
        end
    end
end

local function lock_explosion(api)
    local power = golem.EXPLOSION
    begin_warning(api)
    for _, player in ipairs(targets_of(api)) do
        local pos = { x = player.pos.x, y = player.pos.y, z = player.pos.z }
        warn(api, pos, power.radius)
        run.set.shapes[#run.set.shapes + 1] = {
            x = pos.x, y = pos.y, z = pos.z, dx = 0, dz = 1,
            length = power.radius, half_angle = 180, blast = 2,
        }
    end
end

local function land_tumult(api, id)
    local at, chara = common.boss_position(id)
    if not at then
        return
    end
    local dx, dz = common.front(chara)
    local power = golem.TUMULT
    hits.share(api, {
        name = "tumult", damage = damage_of(api, power), debuff = true,
        x = at.x, z = at.z, dx = dx, dz = dz, length = power.length, half_angle = power.half_angle,
    })
end

M.once = {}
M.on_signal = {
    laser_lock = lock_laser,
    laser_fire = function(api)
        burst(api, "laser", golem.LASER)
    end,
    explosion_lock = lock_explosion,
    explosion_fire = function(api)
        burst(api, "explosion", golem.EXPLOSION)
    end,
    tumult = land_tumult,
}

-- ── the rotation ────────────────────────────────────────────────────────────

local function between(range)
    return range[1] + math.random() * (range[2] - range[1])
end

local function pause(api)
    return between(golem.POWER_EVERY) * (api.players.count() == 1 and golem.ALONE.wait or 1)
end

-- The last phase whose HP it is below.
local function enter_stage(api, chara)
    local share = chara:call("get_Hp") / chara:call("get_OriginalMaxHp")
    local stage = golem.STAGES[1]
    for _, other in ipairs(golem.STAGES) do
        if share <= other.hp then
            stage = other
        end
    end
    if stage ~= run.stage then
        run.stage, run.step, run.next_trap = stage, 1, golem.FIRST_TRAP
        api.log.info(string.format("golem: phase below %.0f%%", stage.hp * 100))
        if stage.bombs then
            bombs.start(api, run.id)
        end
        run.lava_due = stage.lava
    end
end

local function trap_tick(api, dt)
    if trap.running() then
        trap.tick(api, dt)
        if not trap.running() and run.stage.trap_every then
            run.next_trap = between(run.stage.trap_every)
        end
    elseif run.stage.trap_every then
        run.next_trap = run.next_trap - dt
        if run.next_trap <= 0 then
            run.next_trap = between(run.stage.trap_every)
            trap.start(api, run.id)
        end
    end
end

-- Up to `most` different ones, by chance.
local function pick_players(players, most)
    local picked = {}
    while #picked < most and #players > 0 do
        picked[#picked + 1] = table.remove(players, math.random(#players)).pid
    end
    return picked
end

local function begin_power(api, at, chara)
    if run.stage.rotation[run.step] == "trap" then
        run.step = run.step % #run.stage.rotation + 1
        run.wait = pause(api)
        if not trap.running() then
            trap.start(api, run.id)
        end
        return
    end
    local players = targets_of(api)
    if #players == 0 then
        return
    end
    local power = run.stage.rotation[run.step]
    -- both lasers are the same move
    if not move_runner.editor(chara, { kind = "play", move = power == "laser_triple" and "laser" or power }) then
        return
    end
    if power == "laser_triple" then
        run.targets = pick_players(players, golem.TRIPLE)
    else
        run.targets = { (enmity.prey(api, chara, players, at)) }
    end
    run.prey = run.targets[1]
    run.power, run.power_time, run.begun = power, 0, false
    run.step = run.step % #run.stage.rotation + 1
    api.log.info("golem: " .. power .. " after " .. table.concat(run.targets, ", "))
end

local function during_power(api, dt, at, chara)
    run.power_time = run.power_time + dt
    if not move_runner.in_move(chara) then
        -- the move takes a moment to begin
        if run.begun or run.power_time > 1 then
            run.power = nil
            run.wait = pause(api)
        end
        return
    end
    run.begun = true
    local target = run.prey and api.players.get(run.prey)
    if run.power_time <= (golem.AIM_SECONDS[run.power] or 0) and target and target.pos then
        common.turn_to(chara, at, target.pos, golem.TURN_SPEED * dt)
    end
end

-- Every hit on it goes to the log, to tune the fight.
local function report(api, dt, chara)
    if not run.watched then
        local shares = body.game_shares(chara)
        if not shares then
            return
        end
        run.watched = true
        run.control = 5
        body.watch(chara)
        api.log.info("golem: the game's own shares by part: " .. shares)
    end
    if run.control then
        run.control = run.control - dt
        if run.control <= 0 then
            run.control = nil
            api.log.info("golem: " .. body.describe(chara))
        end
    end
    for _, note in ipairs(body.take_notes()) do
        api.log.info(string.format("golem: %s, HP %.0f", note, chara:call("get_Hp")))
    end
end

-- ── the boss's part of the rounds ───────────────────────────────────────────

function M.start(api, id)
    run = { id = id, wait = pause(api) }
    api.state.table("debuff"):set("now", golem.DEBUFF)
end

function M.tick(api, dt)
    hits.tick(api, dt)
    if run.set then
        run.set.left = run.set.left - dt
        if run.set.left <= 0 then
            clear_warning(api)
        end
    end
    local at, chara = common.boss_position(run.id)
    if not at or chara:call("get_IsDead") then
        return
    end
    report(api, dt, chara)
    enter_stage(api, chara)
    trap_tick(api, dt)
    bombs.tick(api, dt)
    if run.lava_due and not bombs.running() then
        run.lava_due = nil
        lava.start(api, run.id)
    end
    lava.tick(api, dt, run.id)
    if run.power then
        during_power(api, dt, at, chara)
        return
    end
    run.wait = run.wait - dt
    if run.wait <= 0 and not common.is_reeling(chara) then
        begin_power(api, at, chara)
    end
end

function M.stop(api)
    clear_warning(api)
    hits.stop(api)
    trap.stop(api)
    bombs.stop(api)
    lava.stop(api)
    body.watch(nil)
    api.state.table("debuff"):remove("now")
    run = {}
end

return M
