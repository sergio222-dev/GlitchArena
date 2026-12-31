-- The Alpha Wolf's powers. The game's own AI moves it and chooses its plain attacks;
-- every few seconds these rules make it use the next power of its phase's rotation. A
-- power's move (enemies/alpha_wolf.json) sends one signal when its aim is set, which shows
-- where it will land, and another when it lands. Runs on the host only.

local place = require("core_place")
local settings = require("core_settings")
local wolf = require("boss_wolf_settings")
local common = require("core_common")
local enmity = require("mech_enmity")
local fires = require("mech_fires")
local hits = require("mech_hits")
local monoliths = require("mech_monoliths")
local move_runner = require("coop/forge/move_runner")

local M = {}

local RETRY = 1         -- seconds between two tries at the move that opens a phase

-- id: the enemy's
-- stage: the phase it is in, one of wolf.STAGES
-- opening: the move that opens the phase, until it begins; retry: seconds until the next try
-- due: whether the monoliths come once the opening is over
-- step: which power of the rotation is next; wait: seconds until it
-- busy: seconds something has waited for the end of what the wolf is doing
-- far: seconds the breath has waited for its target to be near; held: for the end of a grab
-- power, time, begun: the one it is using, for how long, and whether its move was seen
-- prey: the player that power is after
-- hits: what the warning on the floor stands for, or nil; marks: its circles; warned: seconds left
-- hunt: { trail, leapt } while it hunts, trail being the metres since its last fire
-- raging, fury: seconds the last phase has gone on since its opening, and the stacks they gave
local run = {}

local spits = 0         -- how many it spat, never starting again, so each game can tell them apart

-- ── warnings on the floor ───────────────────────────────────────────────────

local function clear_warning(api)
    for n = 1, run.marks or 0 do
        api.markers.hide("wolf_" .. n)
    end
    common.hide_area(api, "wolf_heat")
    common.hide_area(api, "wolf_safe")
    run.hits, run.marks, run.warned = nil, nil, nil
end

local function begin_warning(api, ...)
    clear_warning(api)
    run.hits, run.marks, run.warned = { ... }, 0, wolf.WARNING_SECONDS
end

local function warn(api, pos, radius)
    run.marks = run.marks + 1
    api.markers.show("wolf_" .. run.marks, { pos = pos, radius = radius, color = settings.WARNING_COLOR })
end

-- ── the powers ──────────────────────────────────────────────────────────────

-- The HP a power takes.
local function damage_of(api, power)
    return power.damage * (api.players.count() == 1 and power.alone or 1)
end

-- What the warning stood for lands now. Returns its hits.
local function land(api)
    local landed = run.hits or {}
    if #landed > 0 then
        for _, hit in ipairs(landed) do
            hits.share(api, hit)
        end
        clear_warning(api)
    end
    return landed
end

local function breathe(api, id)
    local at, chara = common.boss_position(id)
    if not at then
        return
    end
    local dx, dz = common.front(chara)
    local power = wolf.BREATH
    api.log.info(string.format("wolf: breathes %.2f s after it began", run.time or 0))
    hits.share(api, {
        name = "breath", damage = damage_of(api, power), slow = power.slow, quiet = true,
        x = at.x, z = at.z, dx = dx, dz = dz, length = power.length, half_angle = power.half_angle,
    })
end

local function lock_heat(api, id)
    local at, chara = common.boss_position(id)
    if not at then
        return
    end
    local power, y = wolf.HEAT, common.floor_height(chara, at.x, at.z) or place.now.middle.y
    begin_warning(api, {
        name = "heat", damage = damage_of(api, power), near = power.near, full = power.full,
        x = at.x, y = y, z = at.z, dx = 0, dz = 1, length = power.radius, half_angle = 180, blast = 4,
    })
    local pos = { x = at.x, y = y, z = at.z }
    common.show_area(api, "wolf_heat", pos, power.radius, settings.WARNING_COLOR, nil, chara)
    common.show_area(api, "wolf_safe", pos, power.near, settings.SAFE_COLOR, "SAFE", chara)
end

-- Where the spit goes: its prey, which the wolf looks at, and then the farthest of the others
-- still standing.
local function spit_places(api, at)
    local places, others = {}, {}
    local prey = run.prey and api.players.get(run.prey)
    if prey and prey.pos then
        places[1] = prey.pos
    end
    for _, player in ipairs(common.standing_players(api)) do
        if player.pid ~= run.prey then
            others[#others + 1] = { pos = player.pos, far = (player.pos.x - at.x) ^ 2 + (player.pos.z - at.z) ^ 2 }
        end
    end
    table.sort(others, function(a, b) return a.far > b.far end)
    for _, other in ipairs(others) do
        if #places >= wolf.SPIT.targets then
            break
        end
        places[#places + 1] = other.pos
    end
    return places
end

-- All of its hits are one wave, so someone where two of them meet is hurt once.
local function lock_spit(api, id)
    local at, chara = common.boss_position(id)
    local places = at and spit_places(api, at) or {}
    if #places == 0 then
        return
    end
    spits = spits + 1
    local power, landing = wolf.SPIT, {}
    for n, pos in ipairs(places) do
        landing[n] = {
            name = "spit", wave = "spit_" .. spits, damage = damage_of(api, power),
            x = pos.x, y = pos.y, z = pos.z, dx = 0, dz = 1, length = power.fire.radius, half_angle = 180, blast = 2,
        }
    end
    begin_warning(api, table.unpack(landing))
    for _, pos in ipairs(places) do
        warn(api, { x = pos.x, y = common.floor_height(chara, pos.x, pos.z) or pos.y, z = pos.z }, power.fire.radius)
    end
end

local function land_spit(api, id)
    local landed = land(api)
    local _, chara = common.boss_position(id)
    if chara then
        for _, hit in ipairs(landed) do
            fires.light(api, chara, hit.x, hit.z, wolf.SPIT.fire)
        end
    end
end

-- Fills the cone with circles, up to the arena's edge.
local function lock_crimson(api, id)
    local at, chara = common.boss_position(id)
    if not at then
        return
    end
    local dx, dz = common.front(chara)
    local power = wolf.CRIMSON
    begin_warning(api, {
        name = "crimson breath", damage = damage_of(api, power),
        x = at.x, y = common.floor_height(chara, at.x, at.z) or place.now.middle.y, z = at.z, dx = dx, dz = dz,
        length = 2 * place.now.radius, half_angle = power.half_angle, blast = 3,
    })
    local aim, half = math.atan(dz, dx), math.rad(power.half_angle)
    for along = power.step, 2 * place.now.radius, power.step do
        local sides = math.ceil(along * half / power.step)
        for side = -sides, sides do
            local angle = aim + half * side / sides
            local ux, uz = math.cos(angle), math.sin(angle)
            if along <= common.to_edge(at, ux, uz) then
                local x, z = at.x + ux * along, at.z + uz * along
                local y = common.floor_height(chara, x, z)
                if y then
                    warn(api, { x = x, y = y, z = z }, power.step / 2)
                end
            end
        end
    end
end

M.on_signal = {
    breath = breathe,
    heat_lock = lock_heat,
    heat_fire = land,
    spit_lock = lock_spit,
    spit_fire = land_spit,
    crimson_lock = lock_crimson,
    crimson_fire = land,
}

-- ── the hunt ────────────────────────────────────────────────────────────────

-- Runs at its prey, leaving fire behind, and leaps when it is near, when it has run
-- too long or when the floor ends in front of it.
local function hunt_tick(api, dt, at, chara)
    local hunt, power = run.hunt, wolf.HUNT
    local target = api.players.get(run.prey)
    local pos = target and target.alive and not target.downed and target.pos
    if pos and (not hunt.leapt or run.time - hunt.leapt < power.leap_aim) then
        common.turn_to(chara, at, pos, power.turn * dt)
    end
    if hunt.leapt or not run.begun then
        return
    end
    local dx, dz = common.front(chara)
    local distance = pos and math.sqrt((pos.x - at.x) ^ 2 + (pos.z - at.z) ^ 2) or 0
    if distance <= power.leap_from or run.time >= power.seconds
            or not common.floor_height(chara, at.x + dx * 3, at.z + dz * 3) then
        if move_runner.editor(chara, { kind = "play", move = "hunt_leap" }) then
            hunt.leapt = run.time
            api.log.info(string.format("wolf: leaps from %.1f m after %.1f s", distance, run.time))
        end
        return
    end
    move_runner.push_root(chara, dx * power.speed * dt, dz * power.speed * dt, 0)
    hunt.trail = hunt.trail + power.speed * dt
    if hunt.trail >= power.fire_every then
        hunt.trail = 0
        fires.light(api, chara, at.x, at.z, power.fire)
    end
end

-- ── the phases and the rotation ─────────────────────────────────────────────

local function pause()
    local range = wolf.POWER_EVERY
    return range[1] + math.random() * (range[2] - range[1])
end

-- The last phase whose HP it is below.
local function enter_stage(api, chara)
    local share = chara:call("get_Hp") / chara:call("get_OriginalMaxHp")
    local stage = wolf.STAGES[1]
    for _, other in ipairs(wolf.STAGES) do
        if share <= other.hp then
            stage = other
        end
    end
    if stage == run.stage then
        return
    end
    run.stage, run.step = stage, 1
    run.opening, run.retry, run.due = stage.opening, 0, stage.monoliths
    if not stage.monoliths then
        monoliths.stop(api)
    end
    api.log.info(string.format("wolf: phase below %.0f%%", stage.hp * 100))
end

-- The move that opens the phase has begun.
function M.opened()
    run.opening = nil
end

-- Whether it runs after a player now.
function M.hunting()
    return run.hunt ~= nil
end

local function end_power(api)
    if run.hunt then
        enmity.force(nil)
    end
    run.power, run.hunt = nil, nil
    run.wait = pause()
end

local function farthest(players, at)
    local best, most
    for _, player in ipairs(players) do
        local distance = (player.pos.x - at.x) ^ 2 + (player.pos.z - at.z) ^ 2
        if not most or distance > most then
            best, most = player.pid, distance
        end
    end
    return best
end

-- The buff of the last phase: as time goes by everything it does hurts more.
local function grow_fury(api, dt)
    local fury = run.stage.fury
    if not fury then
        return
    end
    run.raging = run.raging + dt
    local stacks = math.floor(run.raging / fury.seconds)
    if stacks > run.fury then
        run.fury = stacks
        api.state.table("fury"):set("now", { factor = 1 + fury.more * stacks })
        common.status(api, string.format("Defeat %s (Fury x%d: +%.0f%% damage)", wolf.NAME, stacks,
            fury.more * stacks * 100))
        api.log.info(string.format("wolf: fury x%d", stacks))
    end
end

local function next_step()
    run.step = run.step % #run.stage.rotation + 1
end

-- The breath never cuts a grab: its fire would only come out once the game lets the player
-- go, seconds after its target was near. After a grab that never ends the next power goes.
local function wait_for_grab(api, dt, doing)
    run.busy = 0
    run.held = run.held + dt
    if run.held >= wolf.BUSY_SECONDS then
        run.held = 0
        api.log.info("wolf: no breath, it is still in " .. doing)
        next_step()
    end
end

-- Whether it can begin a move without cutting what it is doing. One that never ends, or has a
-- name nobody knows, doesn't hold it for ever.
local function can_begin(api, chara, dt)
    if common.is_reeling(chara) then
        return false
    end
    local free, doing = common.is_free(chara)
    if run.stage.rotation[run.step] == "breath" and doing:find("Catch") then
        wait_for_grab(api, dt, doing)
        return false
    end
    run.held = 0
    if not free then
        run.busy = run.busy + dt
        if run.busy < wolf.BUSY_SECONDS then
            return false
        end
        api.log.info("wolf: cuts " .. doing)
    end
    run.busy = 0
    return true
end

-- Whether its next power has to wait for its target to come near.
local function too_far(api, at, chara, dt)
    local rules = wolf.BREATH
    if run.stage.rotation[run.step] ~= "breath" then
        return false
    end
    local _, distance = enmity.prey(api, chara, common.standing_players(api), at)
    if not distance or distance <= rules.from then
        run.far = 0
        return false
    end
    run.far = run.far + dt
    if run.far >= rules.patience then
        run.far = 0
        api.log.info(string.format("wolf: no breath, its target is %.0f m away", distance))
        next_step()
    end
    return true
end

local function begin_power(api, at, chara)
    local players = common.standing_players(api)
    if #players == 0 then
        return
    end
    local power = run.stage.rotation[run.step]
    if not move_runner.editor(chara, { kind = "play", move = power }) then
        return
    end
    if wolf.FAR[power] then
        run.prey = farthest(players, at)
    else
        run.prey = enmity.prey(api, chara, players, at)
    end
    run.power, run.time, run.begun = power, 0, false
    if power == "hunt" then
        run.hunt = { trail = 0 }
        enmity.force(run.prey)
    end
    api.log.info("wolf: " .. power .. " after " .. tostring(run.prey))
    next_step()
end

local function during_power(api, dt, at, chara)
    run.time = run.time + dt
    if not move_runner.in_move(chara) then
        -- a move takes a moment to begin, the hunt's leap too
        local since = run.time - (run.hunt and run.hunt.leapt or 0)
        if (run.begun and not run.hunt) or since > 1 then
            end_power(api)
        end
        return
    end
    run.begun = true
    if run.hunt then
        hunt_tick(api, dt, at, chara)
        return
    end
    local target = run.prey and api.players.get(run.prey)
    if run.time <= (wolf.AIM_SECONDS[run.power] or 0) and target and target.pos then
        common.turn_to(chara, at, target.pos, wolf.TURN_SPEED * dt)
    end
end

function M.start(api, id)
    M.stop(api)
    run = { id = id, wait = pause(), raging = 0, fury = 0, busy = 0, far = 0, held = 0 }
end

-- `busy` while a howl runs: no powers then.
function M.tick(api, dt, busy)
    hits.tick(api, dt)
    fires.tick(api, dt)
    monoliths.tick(api, dt)
    if run.warned then
        run.warned = run.warned - dt
        if run.warned <= 0 then
            clear_warning(api)      -- its power was cut short
        end
    end
    local at, chara = common.boss_position(run.id)
    if not at or chara:call("get_IsDead") then
        return
    end
    enter_stage(api, chara)
    if busy then
        if run.power then
            end_power(api)
        end
        run.wait = math.max(run.wait, wolf.POWER_EVERY[1])
        return
    end
    if not run.opening then
        grow_fury(api, dt)
    end
    if run.power then
        during_power(api, dt, at, chara)
        return
    end
    if run.opening then
        run.retry = run.retry - dt
        if run.retry <= 0 and can_begin(api, chara, dt) then
            run.retry = RETRY
            move_runner.editor(chara, { kind = "play", move = run.opening })
        end
        return
    end
    if run.due then
        run.due = nil
        monoliths.start(api, run.id)
    end
    run.wait = run.wait - dt
    if run.wait <= 0 and not too_far(api, at, chara, dt) and can_begin(api, chara, dt) then
        begin_power(api, at, chara)
    end
end

function M.stop(api)
    clear_warning(api)
    enmity.force(nil)
    hits.stop(api)
    fires.stop(api)
    monoliths.stop(api)
    api.state.table("fury"):remove("now")
    run = {}
end

return M
