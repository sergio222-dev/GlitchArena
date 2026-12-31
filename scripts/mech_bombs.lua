-- The bombs: mini golems that stand still around the arena and blow up all at once.
-- Together they reach all of it, so the players have to kill some to make room; a
-- green circle shows the room each dead one leaves. Runs on the host only.

local place = require("core_place")
local settings = require("core_settings")
local golem = require("boss_golem_settings")
local common = require("core_common")
local body = require("boss_golem_body")
local hits = require("mech_hits")
local move_runner = require("coop/forge/move_runner")

local M = {}

-- What is going on, or nil:
--   boss    the boss's id
--   list    every bomb, { id, spot, dead, awake }
--   radius  how far each one's explosion reaches
--   age     seconds since they came
--   left    seconds until they blow up, nil until they are all awake
local bombs

local function distance(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

local function marker(n)
    return "bomb_" .. n
end

local function safe_area(n)
    return "safe_" .. n
end

function M.running()
    return bombs ~= nil
end

function M.stop(api)
    for n in ipairs(bombs and bombs.list or {}) do
        api.markers.hide(marker(n))
        common.hide_area(api, safe_area(n))
    end
    bombs = nil
end

-- The least radius with which these spots reach every place one can stand on.
local function radius_for(chara, spots)
    local radius = golem.BOMBS.radius
    local middle = place.now.middle
    for angle = 0, 345, 15 do
        local open = common.open_distance(chara, angle, place.now.radius)
        for along = 10, open, 10 do
            local at = math.rad(angle)
            local pos = { x = middle.x + math.cos(at) * along, z = middle.z + math.sin(at) * along }
            if common.floor_height(chara, pos.x, pos.z) then
                local nearest = math.huge
                for _, spot in ipairs(spots) do
                    nearest = math.min(nearest, distance(spot, pos))
                end
                radius = math.max(radius, nearest + 1)
            end
        end
    end
    return radius
end

function M.start(api, boss_id)
    local rules = golem.BOMBS
    local _, chara = common.boss_position(boss_id)
    local base, reason = api.enemies.stats(rules.ENEMY)
    if not chara or not base then
        api.log.info("no bombs: " .. tostring(reason or "no boss"))
        return
    end
    -- the ones of the phase before may still be there
    for _, bomb in ipairs(bombs and bombs.list or {}) do
        if not bomb.dead then
            api.enemies.despawn(bomb.id)
        end
    end
    M.stop(api)
    local spots = { common.floor_spot(chara, 0, 0) }
    for n = 1, rules.around do
        spots[#spots + 1] = common.floor_spot(chara, 360 / rules.around * n, rules.distance)
    end
    bombs = { list = {}, boss = boss_id, radius = radius_for(chara, spots), age = 0 }
    for _, spot in ipairs(spots) do
        local id
        id, reason = api.enemies.spawn(rules.ENEMY, spot, {
            tag = common.MINION_TAG, aggro = false, on_authority = true,
            corpse_lifetime = common.CORPSE_SECONDS,
            stats = { hp = common.helper_hp(api, base.hp) },
        })
        if id then
            bombs.list[#bombs.list + 1] = { id = id, spot = spot }
            api.markers.show(marker(#bombs.list), { pos = spot, radius = 2, color = settings.WARNING_COLOR, label = "Bomb" })
        else
            api.log.info("a bomb is missing: " .. tostring(reason))
        end
    end
    common.status(api, "Kill bombs to make room!")
    api.log.info(string.format("%d bombs, each reaches %.1f m", #bombs.list, bombs.radius))
end

-- Marks the room around each dead bomb that no living one reaches.
local function show_room(api)
    local _, chara = common.boss_position(bombs.boss)
    for n, bomb in ipairs(bombs.list) do
        if bomb.dead then
            api.markers.hide(marker(n))
            local room = golem.BOMBS.most_room
            for _, other in ipairs(bombs.list) do
                if not other.dead then
                    room = math.min(room, distance(bomb.spot, other.spot) - bombs.radius)
                end
            end
            if room >= 1 then
                common.show_area(api, safe_area(n), bomb.spot, room, settings.SAFE_COLOR, "SAFE", chara)
            end
        end
    end
end

local function blow_up(api)
    local rules = golem.BOMBS
    local wave = api.state.table("arena"):get("bomb_wave") or 0
    api.state.table("arena"):set("bomb_wave", wave + 1)
    local count = 0
    for _, bomb in ipairs(bombs.list) do
        if not bomb.dead then
            count = count + 1
            hits.share(api, {
                name = "bomb", wave = wave + 1,
                damage = rules.damage * (api.players.count() == 1 and golem.ALONE.damage or 1),
                x = bomb.spot.x, y = bomb.spot.y, z = bomb.spot.z, dx = 0, dz = 1,
                length = bombs.radius, half_angle = 180, launch = rules.launch, lift = rules.lift, blast = rules.blast,
            })
            api.enemies.despawn(bomb.id)
        end
    end
    api.log.info(count .. " bombs blew up")
end

function M.tick(api, dt)
    if not bombs then
        return
    end
    bombs.age = bombs.age + dt
    local alive, asleep, died = 0, 0, false
    for _, bomb in ipairs(bombs.list) do
        if not bomb.dead then
            local row = api.enemies.get(bomb.id)
            if not row or row.state == "dead" then
                bomb.dead, died = true, true
            else
                alive = alive + 1
                local _, chara = common.boss_position(bomb.id)
                bomb.awake = bomb.awake or (chara ~= nil and body.is_awake(chara))
                if not bomb.awake then
                    asleep = asleep + 1
                elseif chara and not move_runner.in_move(chara) then
                    move_runner.editor(chara, { kind = "play", move = "hold" })
                end
            end
        end
    end
    if died then
        show_room(api)
    end
    if not bombs.left and (asleep == 0 or bombs.age >= golem.BOMBS.wake) then
        bombs.left = golem.BOMBS.seconds
        api.log.info(string.format("bombs lit after %.1f s, %d still asleep", bombs.age, asleep))
    end
    if bombs.left then
        bombs.left = bombs.left - dt
        if alive > 0 and bombs.left > 0 then
            common.status(api, "Kill bombs to make room! " .. math.ceil(bombs.left))
            return
        end
        if alive > 0 then
            blow_up(api)
        end
        M.stop(api)
        common.status(api, "Defeat " .. golem.NAME)
    end
end

return M
