-- The scene before a fight: the boss walks into the arena and talks while the camera cuts
-- around it. What it says and how each
-- line is filmed is INTRO in the boss's settings. This leads: it moves the boss and tells every
-- player's game which line it is; client/scripts/scene_intro.lua films it. Runs on the host only.

local place = require("core_place")
local settings = require("core_settings")
local common = require("core_common")
local body = require("boss_golem_body")
local move_runner = require("coop/forge/move_runner")

local M = {}

local WAKE_SECONDS = 12     -- how long the boss may take to appear before the round goes on without a scene
local STEP = 1.5            -- metres between two looks at the floor of its way
local MAX_RISE = 0.7        -- metres the floor may go up or down in one of them
local TURN_SPEED = 120      -- degrees per second

-- script: the boss's INTRO; id: the boss
-- n, left: the current line, 0 until the boss is there, and the seconds it has left
-- waited: seconds waited for the boss; walking: whether it is still on its way
-- votes: who asked to skip, by player id; told: the last thing sent
local run

local function shared(api)
    return api.state.table("scene")
end

function M.init(api)
    api.mailbox.on("skip_scene", function(data, from)
        if run and type(data) == "table" and data.scene == run.id then
            run.votes[from] = true
        end
    end)
end

function M.stop(api)
    run = nil
    shared(api):remove("now")
end

-- How far from the middle the floor goes on at `angle`, up to `wanted`.
local function clear_way(chara, angle, wanted)
    local at, open = math.rad(angle), common.open_distance(chara, angle, wanted)
    local last, reach = place.now.middle.y, 0
    for distance = STEP, open, STEP do
        local height = common.floor_height(chara, place.now.middle.x + math.cos(at) * distance,
            place.now.middle.z + math.sin(at) * distance)
        if not height or math.abs(height - last) > MAX_RISE then
            break
        end
        last, reach = height, distance
    end
    return reach, last
end

-- Where the boss comes in, as the spot and the way it looks: across the middle from the
-- players, or as near to that as the floor allows.
function M.entrance(api, script)
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local player = characters and characters:call("get_ManualPlayer")
    local middle, players = place.now.middle, place.now.landing
    if not (player and player:call("get_Valid")) then
        return place.now.boss
    end
    local across = math.deg(math.atan(middle.z - players.z, middle.x - players.x))
    local best, angle, height = 0, nil, nil
    for turn = 0, 90, 15 do
        for _, side in ipairs(turn == 0 and { 1 } or { 1, -1 }) do
            if best < script.distance - STEP then
                local reach, y = clear_way(player, across + side * turn, script.distance)
                if reach > best then
                    best, angle, height = reach, across + side * turn, y
                end
            end
        end
    end
    if not angle then
        api.log.info("scene: no clear way to the middle")
        return place.now.boss
    end
    api.log.info(string.format("scene: the boss comes from %.0f m at %.0f degrees", best, angle))
    local at = math.rad(angle)
    return { x = middle.x + math.cos(at) * best, y = height, z = middle.z + math.sin(at) * best },
        math.atan(-math.cos(at), -math.sin(at))
end

function M.start(api, id, script)
    run = { script = script, id = id, n = 0, left = 0, waited = 0, walking = true, votes = {} }
    common.hide_status(api)
end

-- Whether the fight still has to wait.
function M.talking()
    return run ~= nil
end

local function tell(api, votes, players)
    local told = run.n .. "/" .. votes .. "/" .. players
    if told == run.told then
        return
    end
    run.told = told
    local line = run.script.lines[run.n]
    shared(api):set("now", {
        scene = run.id, enemy = run.script.enemy, n = run.n, text = line.text, shot = line.shot, seconds = line.seconds,
        votes = votes, players = players,
    })
end

-- The boss's own mind takes over again.
local function finish(api)
    local _, chara = common.boss_position(run.id)
    if chara then
        move_runner.editor(chara, { kind = "stop" })
    end
    api.log.info("scene: over")
    M.stop(api)
end

local function go_to(api, n)
    if not run.script.lines[n] then
        finish(api)
        return
    end
    run.n, run.left = n, run.script.lines[n].seconds
end

-- Turns it to the players, once it stands. Also for the wait after the scene (mech_approach.lua).
function M.face_players(api, chara, at, dt)
    local players = common.standing_players(api)
    local pid = common.nearest_player(players, at)
    for _, player in ipairs(players) do
        if player.pid == pid then
            common.turn_to(chara, at, player.pos, TURN_SPEED * dt)
        end
    end
end

-- Walks it towards the middle, up to the arena's `halt`, and then keeps it there: a body in a move doesn't act on its own.
local function act(api, chara, at, dt)
    local dx, dz = place.now.middle.x - at.x, place.now.middle.z - at.z
    local away, step = math.sqrt(dx * dx + dz * dz), run.script.speed * dt
    local arrived = away <= math.max(step, 0.2, place.now.halt or 0)
    if run.walking and (arrived or not run.script.lines[run.n].walk) then
        run.walking = false
        local layer = chara:get_Motion():getLayer(0)
        api.log.info(string.format("scene: the walk ends; its clip loops: %s, %.0f frames", tostring(layer:get_Loop()),
            layer:get_EndFrame()))
        move_runner.editor(chara, { kind = "play", move = run.script.stand })
    elseif not move_runner.in_move(chara) then
        move_runner.editor(chara, { kind = "play", move = run.walking and run.script.walk or run.script.stand })
    end
    if run.walking then
        move_runner.push_root(chara, dx / away * step, dz / away * step, 0)
        common.turn_to(chara, at, place.now.middle, TURN_SPEED * dt)
    else
        M.face_players(api, chara, at, dt)
    end
end

local function count_votes(api)
    local votes, players = 0, api.players.all()
    for _, player in ipairs(players) do
        votes = votes + (run.votes[player.pid] and 1 or 0)
    end
    return votes, #players
end

function M.tick(api, dt)
    if not run then
        return
    end
    local at, chara = common.boss_position(run.id)
    if run.n == 0 then
        run.waited = run.waited + dt
        if at and body.is_awake(chara) then
            go_to(api, 1)
        elseif run.waited >= WAKE_SECONDS then
            api.log.info("scene: the boss never came")
            finish(api)
            return
        else
            return
        end
    else
        run.left = run.left - dt
        if run.left <= 0 then
            go_to(api, run.n + 1)
        end
    end
    if not run then
        return
    end
    local votes, players = count_votes(api)
    if players > 0 and votes >= players then
        api.log.info("scene: skipped")
        finish(api)
        return
    end
    if at then
        act(api, chara, at, dt)
    end
    tell(api, votes, players)
end

return M
