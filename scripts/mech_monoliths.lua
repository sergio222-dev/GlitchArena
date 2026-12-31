-- The monoliths: the players have some seconds to destroy them, while dogs that nothing
-- hurts stand around each one and stop what hits them (client/scripts/mech_monolith.lua). Then
-- what is left of the monoliths blows up. Runs on the host only.

local wolf = require("boss_wolf_settings")
local common = require("core_common")
local body = require("boss_golem_body")
local hits = require("mech_hits")
local move_runner = require("coop/forge/move_runner")

local M = {}

-- To the game a monolith is an ogre, a boss, and its death plays the music of a won fight. So it
-- is kept from dying: with this HP or less left it is broken, and taken away with a blast.
local BROKEN_HP = 1.5

-- What is going on, or nil:
--   list   every monolith, { id, spot, dead, awake, dogs }, dogs being their ids
--   age    seconds since they came
--   left   seconds the players still have, nil until every monolith is awake
--   blast  { left, damage }: seconds until the explosion and what it takes
local now

local function hide_marks(api)
    for n in ipairs(now and now.list or {}) do
        api.markers.hide("monolith_" .. n)
    end
end

function M.running()
    return now ~= nil
end

local function send_away(api, monolith)
    for _, dog in ipairs(monolith.dogs) do
        api.enemies.despawn(dog)
    end
    monolith.dogs = {}
end

function M.stop(api)
    if not now then
        return
    end
    hide_marks(api)
    for _, monolith in ipairs(now.list) do
        send_away(api, monolith)
        if not monolith.dead then
            api.enemies.despawn(monolith.id)
        end
    end
    now = nil
    api.state.table("monoliths"):remove("now")
end

local function call_dogs(api, spot)
    local rules, dogs = wolf.MONOLITHS, {}
    for n = 1, rules.dogs do
        local at = 2 * math.pi / rules.dogs * n
        local id, reason = api.enemies.spawn(rules.DOG, {
            x = spot.x + math.cos(at) * rules.circle, y = spot.y, z = spot.z + math.sin(at) * rules.circle,
        }, {
            tag = common.MINION_TAG, aggro = false, on_authority = true, bounty = 0,
            yaw = -at, opening = "stand",     -- side on, with the shield on its left flank outwards
        })
        if id then
            dogs[#dogs + 1] = id
        else
            api.log.info("a monolith's dog is missing: " .. tostring(reason))
        end
    end
    return dogs
end

function M.start(api, boss_id)
    M.stop(api)
    local rules = wolf.MONOLITHS
    local _, chara = common.boss_position(boss_id)
    local base, reason = api.enemies.stats(rules.ENEMY)
    if not chara or not base then
        api.log.info("no monoliths: " .. tostring(reason or "no boss"))
        return
    end
    now = { list = {}, age = 0 }
    for _, angle in ipairs(rules.ANGLES) do
        local spot = common.floor_spot(chara, angle, rules.distance)
        local id
        if spot then
            id, reason = api.enemies.spawn(rules.ENEMY, spot, {
                tag = common.MINION_TAG, aggro = false, on_authority = true,
                corpse_lifetime = common.CORPSE_SECONDS,    -- for one that dies all the same
                stats = { hp = common.helper_hp(api, base.hp) },
            })
        end
        if id then
            now.list[#now.list + 1] = { id = id, spot = spot, dogs = call_dogs(api, spot) }
            api.markers.show("monolith_" .. #now.list, { pos = spot, radius = 2, color = rules.color, label = "Monolith" })
        else
            api.log.info("a monolith is missing: " .. tostring(reason))
        end
    end
    api.state.table("monoliths"):set("now", true)
    api.log.info(#now.list .. " monoliths")
end

-- A dog in a move stands where it is and doesn't fight.
local function hold_dogs(monolith)
    for _, id in ipairs(monolith.dogs) do
        local _, chara = common.boss_position(id)
        if chara and body.is_awake(chara) and not move_runner.in_move(chara) then
            move_runner.editor(chara, { kind = "play", move = "stand" })
        end
    end
end

local function is_broken(chara)
    chara:call("get_Hit")["<IsNoDie>k__BackingField"] = true
    return chara:call("get_Hp") <= BROKEN_HP
end

local function break_up(api, monolith)
    local spot = monolith.spot
    api.log.info("a monolith is broken")
    hits.share(api, {
        name = "a monolith's end", only = "",    -- it hurts nobody
        x = spot.x, y = spot.y, z = spot.z, dx = 0, dz = 1, length = 3, half_angle = 180, blast = 2,
    })
    api.enemies.despawn(monolith.id)
end

-- What is left of all of them together, from 0 to 1.
local function health()
    local sum = 0
    for _, monolith in ipairs(now.list) do
        if not monolith.dead then
            local _, chara = common.boss_position(monolith.id)
            sum = sum + (chara and chara:call("get_Hp") / chara:call("get_OriginalMaxHp") or 1)
        end
    end
    return #now.list > 0 and sum / #now.list or 0
end

-- The HP the explosion takes with this much of the monoliths left, from 0 to 1.
local function blast_damage(left)
    local before
    for _, point in ipairs(wolf.MONOLITHS.BLAST) do
        if left <= point.left then
            if not before then
                return point.damage * left / point.left
            end
            local along = (left - before.left) / (point.left - before.left)
            return before.damage * (point.damage / before.damage) ^ along
        end
        before = point
    end
    return before.damage
end

local function settle(api)
    local left = health()
    local damage = blast_damage(left)
    now.blast = { left = wolf.MONOLITHS.blast_seconds, damage = damage }
    common.status(api, damage > 0 and string.format("The monoliths explode with %.0f%% health left!", left * 100)
        or "The monoliths are gone!")
    api.log.info(string.format("the monoliths' explosion takes %.0f HP, with %.0f%% of them left", damage, left * 100))
end

local function explode(api)
    if now.blast.damage > 0 then
        for _, monolith in ipairs(now.list) do
            if not monolith.dead then
                hits.share(api, {
                    name = "monoliths", wave = "monoliths_" .. tostring(now.list[1].id), damage = now.blast.damage,
                    x = monolith.spot.x, y = monolith.spot.y, z = monolith.spot.z, dx = 0, dz = 1,
                    length = 200, half_angle = 180, blast = 5,
                })
            end
        end
    end
    M.stop(api)
    common.status(api, "Defeat " .. wolf.NAME)
end

function M.alive()
    local alive = 0
    for _, monolith in ipairs(now and now.list or {}) do
        alive = alive + (monolith.dead and 0 or 1)
    end
    return alive
end

function M.tick(api, dt)
    if not now then
        return
    end
    now.age = now.age + dt
    local asleep = 0
    for n, monolith in ipairs(now.list) do
        if not monolith.dead then
            local row = api.enemies.get(monolith.id)
            local _, chara = common.boss_position(monolith.id)
            monolith.awake = monolith.awake or (chara ~= nil and body.is_awake(chara))
            local broken = monolith.awake and chara and is_broken(chara)
            if broken then
                break_up(api, monolith)
            end
            if broken or not row or row.state == "dead" then
                monolith.dead = true
                api.markers.hide("monolith_" .. n)
                send_away(api, monolith)
            else
                if not monolith.awake then
                    asleep = asleep + 1
                elseif chara and not move_runner.in_move(chara) then
                    move_runner.editor(chara, { kind = "play", move = "hold" })
                end
                hold_dogs(monolith)
            end
        end
    end
    if now.blast then
        now.blast.left = now.blast.left - dt
        if now.blast.left <= 0 then
            explode(api)
        end
        return
    end
    if not now.left and (asleep == 0 or now.age >= wolf.MONOLITHS.wake) then
        now.left = wolf.MONOLITHS.seconds
    end
    if now.left then
        now.left = now.left - dt
        if now.left <= 0 or M.alive() == 0 then
            settle(api)
        else
            common.status(api, "Destroy the monoliths! " .. math.ceil(now.left))
        end
    end
end

return M
