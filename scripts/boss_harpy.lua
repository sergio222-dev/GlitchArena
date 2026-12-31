-- The Storm Harpy. It goes after a player with its claws and dives at them, and
-- every few seconds it blasts a cone, in front of it and behind it in turns. A stone stands in the arena: the cones wear it down, and at 75% HP
-- it is the only cover from a howl that kills. Runs on the host only.
--
-- At 50% HP it calls two smaller harpies, and each one leaves an orb (mech_orbs.lua).
-- At 25% it charges twice more, in the two colours. These rules choose every move
-- of all three (boss_harpy_flyer.lua).

local place = require("core_place")
local settings = require("core_settings")
local harpy = require("boss_harpy_settings")
local common = require("core_common")
local hits = require("mech_hits")
local howl = require("mech_howl")
local shape = require("core_cone_shape")
local Flyer = require("boss_harpy_flyer")
local orbs = require("mech_orbs")

local M = { settings = harpy }

local LAST_LATEST = 20      -- seconds the next charge waits when an explosion never comes

-- flyer: the boss (boss_harpy_flyer.lua); flock: the two it calls, by id
-- rock: the stone's { id, pos, hits }, nil before it stands and once it is gone
-- placed: whether the stone was placed in this fight
-- next_cone, next_melee: seconds until the next cone and the next plain attack
-- side: the move of the next cone
-- last: the last phase, { colors, wait }: the charges still to come and the seconds
--       until the next one, nil before it
-- alone: whether a single player is in the game
-- howled, called: whether it was told to howl, and to call the two harpies
local run = {}

-- ── the stone ───────────────────────────────────────────────────────────────

local function rock_scale(taken)
    local left = 1 - taken / (harpy.ROCK_HITS - 1)
    return harpy.ROCK_LEAST + (harpy.ROCK_SCALE - harpy.ROCK_LEAST) * left
end

local function place_rock(api, chara)
    run.placed = true
    local spot = common.floor_spot(chara, harpy.ROCK_ANGLE, harpy.ROCK_DISTANCE)
    local id, reason = nil, "no floor there"
    if spot then
        id, reason = api.gimmicks.spawn(settings.STONE, spot, { tag = common.STONE_TAG })
    end
    if not id then
        api.log.info("no stone: " .. tostring(reason))
        return
    end
    run.rock = { id = id, pos = spot, hits = 0 }
    howl.show_stones(api, rock_scale(0))
    api.log.info(string.format("stone at %.1f, %.1f, %.1f", spot.x, spot.y, spot.z))
end

local function hit_rock(api)
    local rock = run.rock
    rock.hits = rock.hits + 1
    api.log.info(string.format("the stone took hit %d of %d", rock.hits, harpy.ROCK_HITS))
    if rock.hits >= harpy.ROCK_HITS then
        run.rock = nil
        api.gimmicks.despawn(rock.id)
        common.status(api, "The stone is gone!")
    else
        howl.show_stones(api, rock_scale(rock.hits))
    end
end

-- ── what hits ───────────────────────────────────────────────────────────────

local function land_hit(api, id, name)
    local kind = harpy.HITS[name]
    local flyer = id == run.flyer.id and run.flyer or run.flock[id]
    if not flyer or (kind.single and not flyer.prey) then
        return
    end
    local at, chara = common.boss_position(id)
    if not at then
        return
    end
    local front = chara:call("get_Transform"):call("get_AxisZ")
    local length = math.sqrt(front.x * front.x + front.z * front.z)
    if length < 0.01 then
        return
    end
    local way = (kind.back and -1 or 1) / length
    local dx, dz, behind = front.x * way, front.z * way, kind.behind or 0
    local cone = {
        name = name, only = kind.single and flyer.prey or nil,
        damage = kind.damage * (run.alone and harpy.ALONE.damage or 1),
        x = at.x - dx * behind, z = at.z - dz * behind, dx = dx, dz = dz,
        length = kind.length + behind, half_angle = kind.half_angle,
        launch = kind.launch, lift = kind.lift,
    }
    hits.share(api, cone)
    if kind.breaks_stone and run.rock and shape.holds(cone, run.rock.pos, harpy.ROCK_SIZE) then
        hit_rock(api)
    end
end

-- ── the howl ────────────────────────────────────────────────────────────────

local function start_howl(api, id)
    local cover = run.rock and rock_scale(run.rock.hits) / settings.STONE_SCALE
    howl.start(api, id, { share = harpy.HOWL_SHARE, name = harpy.NAME, cover = cover }, function()
        run.rock = nil      -- the howl takes it away when it ends
    end)
end

-- ── choosing the moves ──────────────────────────────────────────────────────

local function between(range)
    return range[1] + math.random() * (range[2] - range[1])
end

-- The plain attack that reaches a player this far, nil when none does.
local function melee_move(distance)
    if not distance or distance > harpy.DIVE_RANGE then
        return nil
    elseif distance > harpy.CLAW_RANGE or math.random() < harpy.DIVE_CHANCE then
        return "dive"
    end
    return "claw"
end

-- The same, longer for a single player.
local function pause(range)
    return between(range) * (run.alone and harpy.ALONE.wait or 1)
end

local function next_move(chara, distance)
    if not run.howled and chara:call("get_Hp") <= harpy.HOWL_HP * chara:call("get_OriginalMaxHp") then
        run.howled = true
        return "storm_howl"
    elseif not run.called and chara:call("get_Hp") <= harpy.FLOCK_HP * chara:call("get_OriginalMaxHp") then
        run.called = true
        return "storm_call"
    elseif not run.last and chara:call("get_Hp") <= harpy.LAST_HP * chara:call("get_OriginalMaxHp") then
        local first = math.random(2)
        run.last = { colors = { harpy.COLORS[first], harpy.COLORS[3 - first] }, wait = 0 }
    end
    if run.last and #run.last.colors > 0 then
        if run.last.wait > 0 then
            return "chase"
        end
        run.last.wait = LAST_LATEST
        return harpy.LAST_SIGNALS[table.remove(run.last.colors, 1)]
    elseif run.next_cone <= 0 then
        local side = run.side
        run.side = side == "cone_front" and "cone_back" or "cone_front"
        run.next_cone = pause(harpy.CONE_EVERY)
        return side
    elseif run.next_melee <= 0 and not (run.alone and harpy.ALONE.flock_first and next(run.flock)) then
        local melee = melee_move(distance)
        if melee then
            run.next_melee = pause(harpy.MELEE_EVERY)
            return melee
        end
    end
    return "chase"
end

-- ── the two harpies it calls ────────────────────────────────────────────────

local function call_flock(api)
    local n = 0
    for _, color in ipairs(harpy.COLORS) do
        local enemy, spot = harpy.FLOCK[color], place.now.middle
        local at = { x = spot.x, y = spot.y + 1, z = spot.z + (n == 0 and 1 or -1) * harpy.FLOCK_DISTANCE }
        n = n + 1
        local base, reason = api.enemies.stats(enemy)
        local id
        if base then
            id, reason = api.enemies.spawn(enemy, at, {
                tag = common.MINION_TAG, aggro = true, on_authority = true,
                corpse_lifetime = common.CORPSE_SECONDS,
                stats = { hp = common.helper_hp(api, base.hp) },
            })
        end
        if id then
            local flyer = Flyer.new(id)
            flyer.color, flyer.at = color, at
            flyer.next_talon = between(harpy.TALON_EVERY)
            run.flock[id] = flyer
        else
            api.log.info("no " .. color .. " harpy: " .. tostring(reason))
            orbs.drop(api, color, at)    -- the orb must not be lost with it
        end
    end
    common.status(api, "Defeat the two harpies!")
end

-- The orb goes on the floor where the harpy died, or towards the middle when there
-- is no floor, it is outside the arena, or the other orb is too close.
local function drop_orb(api, flyer)
    local _, chara = common.boss_position(run.flyer.id)
    local middle, at = place.now.middle, flyer.at
    local dx, dz = at.x - middle.x, at.z - middle.z
    local distance = math.sqrt(dx * dx + dz * dz)
    local reach = math.min(distance, place.now.radius - harpy.ORB_GAP)
    for back = 0, reach, 1.5 do
        local share = distance > 0 and (reach - back) / distance or 0
        local x, z = middle.x + dx * share, middle.z + dz * share
        local y = chara and common.floor_height(chara, x, z)
        if y and not orbs.near({ x = x, z = z }, harpy.ORB_GAP) then
            orbs.drop(api, flyer.color, { x = x, y = y, z = z })
            return
        end
    end
    local side = orbs.near(middle, harpy.ORB_GAP) and harpy.ORB_GAP or 0
    orbs.drop(api, flyer.color, { x = middle.x + side, y = middle.y, z = middle.z })
end

local function flock_tick(api, dt)
    for id, flyer in pairs(run.flock) do
        local row = api.enemies.get(id)
        if not row or row.state == "dead" then
            run.flock[id] = nil
            drop_orb(api, flyer)
            if not next(run.flock) then
                common.status(api, "Defeat " .. harpy.NAME)
            end
        else
            flyer.at = common.boss_position(id) or flyer.at
            flyer.next_talon = flyer.next_talon - dt
            Flyer.keep_height(flyer, dt)
            Flyer.act(api, flyer, dt, function(_, distance)
                if flyer.next_talon <= 0 and distance and distance <= harpy.CLAW_RANGE then
                    flyer.next_talon = between(harpy.TALON_EVERY)
                    return "claw"
                end
                return "chase"
            end)
            Flyer.follow(api, flyer, dt)
        end
    end
end

-- ── the last phase ──────────────────────────────────────────────────────────

-- The only orbs are the ones the two harpies left: one that was used before, or
-- whose harpy still lives, is not there to save anyone.
local function start_last(api, id, color)
    howl.start(api, id, {
        share = harpy.HOWL_SHARE, name = harpy.NAME, shield = color, text = harpy.LAST_TEXT[color],
    }, function()
        run.last.wait = harpy.LAST_GAP
    end)
end

-- ── the boss's part of the rounds ───────────────────────────────────────────

M.once = {
    [harpy.HOWL_SIGNAL] = start_howl,
    [harpy.FLOCK_SIGNAL] = call_flock,
}

for color, signal in pairs(harpy.LAST_SIGNALS) do
    M.once[signal] = function(api, id)
        start_last(api, id, color)
    end
end

M.on_signal = {
    [settings.HOWL_IMPACT] = howl.impact,
}
for signal in pairs(harpy.HITS) do
    M.on_signal[signal] = function(api, id)
        land_hit(api, id, signal)
    end
end

function M.start(_, id)
    run = {
        flyer = Flyer.new(id), flock = {}, side = "cone_front",
        next_cone = between(harpy.CONE_EVERY), next_melee = between(harpy.MELEE_EVERY),
    }
end

function M.wait(id, dt)
    Flyer.keep_height({ id = id }, dt)
end

function M.tick(api, dt)
    if not run.placed then
        local _, chara = common.boss_position(run.flyer.id)
        if chara then
            place_rock(api, chara)
        end
    end
    hits.tick(api, dt)
    if howl.running() then
        howl.tick(api, dt)
    else
        Flyer.keep_height(run.flyer, dt)
    end
    run.alone = api.players.count() == 1
    run.next_cone = run.next_cone - dt
    if run.last then
        run.last.wait = run.last.wait - dt
    end
    if run.flyer.move == "chase" then
        run.next_melee = run.next_melee - dt
    end
    Flyer.act(api, run.flyer, dt, next_move)
    Flyer.follow(api, run.flyer, dt)
    flock_tick(api, dt)
    orbs.tick(api, dt)
end

function M.stop(api)
    howl.stop(api)
    orbs.stop(api)
    hits.stop(api)
    run = {}
end

return M
