-- The room where players get ready between fights, hidden away from the arena: the trainer,
-- the circle to choose a boss and the one that takes everyone to the fight. It is made of
-- DD2gether's objects made bigger, so client/scripts/hub_room.lua gives them their size and the
-- lights on every player's game. An object's solid part stays where it was created and
-- grows evenly, so each piece is created with its top where it is needed. Runs on the host only.

local place = require("core_place")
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
local FAR_TRIP_WAIT = 30    -- the same, between two arenas: the game loads the other place
local LANDED_WAIT = 2       -- the same, once they are in the room from another arena: the floor may fail them
local FLOOR_WAIT = 12       -- seconds for the room to be there again, if the game took it away meanwhile
local FALLEN = 1.5          -- metres under the floor that count as having fallen through
local UP = 2.5              -- metres over the floor its height is looked for from, under the walls' tops
local BUMP = 0.2            -- metres; anything further from the floor's height is not the floor
local SPREAD = 0.8          -- metres between the middle and each player who arrives

local pieces = {}           -- the ids of the floor and the walls
local settled = 0           -- seconds since every piece is placed
local waits = {}            -- seconds until each player can be moved again, by player id
local arrived = {}          -- the players who already started in the room, by player id
local door = false          -- whether the door is shown
local door_at               -- the arena it is shown in
local door_pos              -- where it is
-- whoever comes back from another arena: seconds since they landed by the room, by player id
local homeward = {}
local straight = {}         -- who is on the way from another arena straight to the room, by player id
local lost = false          -- whether F9 may have left the host in another arena
local stood = {}            -- who was already there when the door came: it takes them once they step out and in

local function warp(api, pid, to, wait)
    local angle = 0
    for n, player in ipairs(api.players.all()) do
        if player.pid == pid then
            angle = n * math.pi / 2
        end
    end
    waits[pid] = wait or TRIP_WAIT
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

-- `again`: F9 started the mode again, wherever the host was.
function M.start(api, again)
    pieces, settled, waits, arrived, door, stood = {}, 0, {}, {}, false, {}
    homeward, straight, lost = {}, {}, again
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
        if straight[player.pid] and at and is_over(at) then
            straight[player.pid], waits[player.pid] = nil, LANDED_WAIT
        end
        if at and (waits[player.pid] or 0) <= 0 and at.y < ROOM.pos.y - FALLEN and is_over(at) then
            api.log.info(string.format("room: %s fell through at %.1f, %.1f of the middle", player.pid,
                at.x - ROOM.pos.x, at.z - ROOM.pos.z))
            warp(api, player.pid, ROOM.LAND)
        end
    end
end

-- The way to the room. The game keeps it while the players are in another arena; if it did not,
-- they go by the ground of the home one and wait there for the floor.
local function to_room(api, pid)
    if place.is_home() then
        warp(api, pid, ROOM.LAND)
    elseif all_placed() then
        straight[pid] = true
        warp(api, pid, ROOM.LAND, FAR_TRIP_WAIT)
    else
        homeward[pid] = 0
        warp(api, pid, place.home.landing, FAR_TRIP_WAIT)
    end
end

local function bring_home(api, dt)
    for pid, waited in pairs(homeward) do
        local player = api.players.get(pid)
        if not player then
            homeward[pid] = nil
        elseif place.has_landed(player, place.home) then
            homeward[pid] = waited + dt
            if waited >= SETTLE and all_placed() or waited >= FLOOR_WAIT then
                homeward[pid] = nil
                warp(api, pid, ROOM.LAND)
            end
        elseif (waits[pid] or 0) <= 0 then
            warp(api, pid, place.home.landing, FAR_TRIP_WAIT)
        end
    end
end

-- Once everyone is in the room, the arena by it is the one in use again.
local function leave_arena(api)
    if place.is_home() or next(homeward) then
        return
    end
    for _, player in ipairs(api.players.all()) do
        if not player.pos or not is_over(player.pos) then
            return
        end
    end
    place.enter(api)
end

-- Without this the room would wait for a host who is far away.
local function find_host(api, dt)
    local me = api.players.me()
    if not (lost and me and api.characters.ready(me.pid)) then
        return
    end
    waits[me.pid] = (waits[me.pid] or 0) - dt
    if common.has_arrived(me) then
        lost = false
    elseif me.pos and waits[me.pid] <= 0 then
        api.log.info("room: the host is brought back from far away")
        warp(api, me.pid, place.home.landing, FAR_TRIP_WAIT)
    end
end

-- The floor is measured with the host's body, which is there when a fight ends.
local function find_door(api)
    local wanted = place.now.door
    if not wanted then
        return place.now.landing
    end
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local player = characters and characters:call("get_ManualPlayer")
    local spot = player and player:call("get_Valid") and common.floor_spot(player, wanted.angle, wanted.distance)
    api.log.info(spot and string.format("room: the way back is at %.1f, %.1f, %.1f", spot.x, spot.y, spot.z)
        or "room: no floor for the way back, it goes where the players landed")
    return spot or place.now.landing
end

local function at_door(player)
    local at, pos = player.pos, door_pos
    return at ~= nil and (at.x - pos.x) ^ 2 + (at.z - pos.z) ^ 2 <= (ROOM.DOOR.radius + 0.5) ^ 2
end

-- between_fights: when the door is there.
function M.tick(api, dt, between_fights)
    if not M.ready() then
        find_host(api, dt)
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
    if between_fights ~= door or door and door_at ~= place.now then
        door, door_at = between_fights, place.now
        if door then
            door_pos = find_door(api)
            common.show_circle(api, DOOR, {
                pos = door_pos, radius = ROOM.DOOR.radius, color = ROOM.DOOR.color, label = ROOM.DOOR.label,
            }, false)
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
                to_room(api, pid)
            end
        end
    end
    rescue(api)
    bring_home(api, dt)
    if between_fights then
        leave_arena(api)
    end
end

-- Before a round: nobody has to wait for an earlier trip.
function M.begin_trip()
    waits, homeward, straight = {}, {}, {}
end

-- Takes whoever isn't there yet to the arena in use. Returns whether everyone is.
function M.bring_to_arena(api)
    local all = true
    for _, player in ipairs(api.players.all()) do
        if not place.has_landed(player, place.now) then
            all = false
            if (waits[player.pid] or 0) <= 0 then
                warp(api, player.pid, place.now.landing, FAR_TRIP_WAIT)
            end
        end
    end
    return all
end

function M.leave(pid)
    waits[pid], arrived[pid], stood[pid], homeward[pid], straight[pid] = nil, nil, nil, nil, nil
end

return M