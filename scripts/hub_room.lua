-- The room where players get ready between fights, hidden away from the arena: the trainer,
-- the circle to choose a boss and the one that takes everyone to the fight. It is made of
-- DD2gether's objects made bigger, so client/scripts/hub_room.lua gives them their size and the
-- lights on every player's game. An object's solid part stays where it was created and
-- grows evenly, so each piece is created with its top where it is needed. Runs on the host only.

local settings = require("core_settings")
local common = require("core_common")
local raycast = require("coop/core/raycast")
local shared = require("coop/sync/shells/shared")

local M = {}

local ROOM = settings.ROOM
local TAGS = { "room_table", "room_slab", "room_flame", "room_bench", "room_closet" }
local DOOR = "room_door"    -- the arena's circle that takes players to the room
local SETTLE = 2            -- seconds for the objects to get their size
local TRIP_WAIT = 8         -- seconds before the same player can be moved again
local FALLEN = 1.5          -- metres under the floor that count as having fallen through
local UP = 2.5              -- metres over the floor its height is looked for from, under the walls' tops
local BUMP = 0.2            -- metres; anything further from the floor's height is not the floor
local SPREAD = 0.8          -- metres between the middle and each player who arrives

local pieces = {}           -- the ids of the floor and the walls
local settled = 0           -- seconds since every piece is placed
local waits = {}            -- seconds until each player can be moved again, by player id
local arrived = {}          -- the players who already started in the room, by player id
local door = false          -- whether the door is shown
local stood = {}            -- who was already there when the door came: it takes them once they step out and in

local function warp(api, pid, to)
    local angle = 0
    for n, player in ipairs(api.players.all()) do
        if player.pid == pid then
            angle = n * math.pi / 2
        end
    end
    waits[pid] = TRIP_WAIT
    api.players.warp(pid, { x = to.x + math.cos(angle) * SPREAD, y = to.y, z = to.z + math.sin(angle) * SPREAD })
end

-- The height the floor has at a place, the mean of a cross of points
-- as wide as a bench. Only for before anything is put there.
function M.floor_height(api, pos)
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local player = characters and characters:call("get_ManualPlayer")
    if not (player and player:call("get_Valid")) then
        return ROOM.pos.y
    end
    local sum, count = 0, 0
    for _, step in ipairs({ { 0, 0 }, { 0.8, 0 }, { -0.8, 0 }, { 0, 0.3 }, { 0, -0.3 } }) do
        local x, y, z = shared.world_to_local(player, pos.x + step[1], ROOM.pos.y + UP, pos.z + step[2])
        local height = ROOM.pos.y + UP - raycast.ground_distance(Vector3f.new(x, y, z))
        if math.abs(height - ROOM.pos.y) <= BUMP then
            sum, count = sum + height, count + 1
        end
    end
    local height = count > 0 and sum / count or ROOM.pos.y
    api.log.info(string.format("room: the floor at %.1f, %.1f is %+.2f m", pos.x - ROOM.pos.x, pos.z - ROOM.pos.z,
        height - ROOM.pos.y))
    return height
end

-- The floor can only be measured once the host is there.
local function host_arrived(api)
    for _, player in ipairs(api.players.all()) do
        if player.me then
            return common.has_arrived(player)
        end
    end
    return false
end

local function all_placed()
    local view = _G.__mode_gimmicks_view
    local placed = {}
    for _, copy in pairs(view and view.copies or {}) do
        placed[copy.id] = copy.state == "placed"
    end
    for _, id in ipairs(pieces) do
        if not placed[id] then
            return false
        end
    end
    return #pieces > 0
end

local function spawn(api, part, y)
    local pos = { x = ROOM.pos.x + part.x, y = y, z = ROOM.pos.z + part.z }
    local id, reason = api.gimmicks.spawn(part.object, pos, { tag = part.tag, yaw = part.yaw })
    if not id then
        api.log.info("room: no " .. part.object .. ": " .. tostring(reason))
    end
    return id
end

function M.start(api)
    pieces, settled, waits, arrived, door, stood = {}, 0, {}, {}, false, {}
    common.hide_circle(api, DOOR)
    for _, tag in ipairs(TAGS) do
        common.despawn_all(api.gimmicks, tag)
    end
    for _, part in ipairs(ROOM.PIECES) do
        pieces[#pieces + 1] = spawn(api, part, ROOM.pos.y + part.y)
    end
end

-- Whether its floor can be stood on, on the host's game.
function M.ready()
    return settled >= SETTLE
end

local function furnish(api)
    for _, part in ipairs(ROOM.FURNITURE) do
        spawn(api, part, M.floor_height(api, { x = ROOM.pos.x + part.x, z = ROOM.pos.z + part.z }))
    end
end

local function is_over(at)
    local x, z = at.x - ROOM.pos.x, at.z - ROOM.pos.z
    return x > ROOM.FROM.x - 1 and x < ROOM.TO.x + 1 and z > ROOM.FROM.z - 1 and z < ROOM.TO.z + 1
end

-- Players start in the room, when the mode starts and when they join between fights.
local function bring_new(api, between_fights)
    for _, player in ipairs(api.players.all()) do
        local pid = player.pid
        if not arrived[pid] and api.characters.ready(pid) and common.has_arrived(player) then
            arrived[pid] = true
            if between_fights and not is_over(player.pos) then
                warp(api, pid, ROOM.LAND)
            end
        end
    end
end

-- Whoever falls through the floor is brought back onto it.
local function rescue(api)
    for _, player in ipairs(api.players.all()) do
        local at = player.pos
        if at and (waits[player.pid] or 0) <= 0 and at.y < ROOM.pos.y - FALLEN and is_over(at) then
            api.log.info(string.format("room: %s fell through at %.1f, %.1f of the middle", player.pid,
                at.x - ROOM.pos.x, at.z - ROOM.pos.z))
            warp(api, player.pid, ROOM.LAND)
        end
    end
end

local function at_door(player)
    local at, pos = player.pos, ROOM.DOOR.pos
    return at ~= nil and (at.x - pos.x) ^ 2 + (at.z - pos.z) ^ 2 <= (ROOM.DOOR.radius + 0.5) ^ 2
end

-- between_fights: when the door is there.
function M.tick(api, dt, between_fights)
    if not M.ready() then
        settled = all_placed() and host_arrived(api) and settled + dt or 0
        if M.ready() then
            api.log.info("room: ready")
            furnish(api)
        end
        return
    end
    for pid, wait in pairs(waits) do
        waits[pid] = wait - dt
    end
    if between_fights ~= door then
        door = between_fights
        if door then
            common.show_circle(api, DOOR, ROOM.DOOR, false)
            for _, player in ipairs(api.players.all()) do
                stood[player.pid] = at_door(player) or nil
            end
        else
            common.hide_circle(api, DOOR)
        end
    end
    bring_new(api, between_fights)
    if door then
        for _, player in ipairs(api.players.all()) do
            stood[player.pid] = stood[player.pid] and at_door(player) or nil
        end
        for _, pid in ipairs(api.markers.inside(DOOR)) do
            if (waits[pid] or 0) <= 0 and not stood[pid] then
                warp(api, pid, ROOM.LAND)
            end
        end
    end
    rescue(api)
end

function M.everyone_to_arena(api)
    for _, player in ipairs(api.players.all()) do
        warp(api, player.pid, settings.CIRCLE.pos)
    end
end

function M.leave(pid)
    waits[pid], arrived[pid], stood[pid] = nil, nil, nil
end

return M