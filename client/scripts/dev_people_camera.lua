-- The camera of the people's menu (dev_people_menu.lua): it looks at a person from their front, near
-- the part of the body asked for, with the menu's side of the screen left free. It moves the camera
-- the way scene_intro.lua does, which tells why it is only touched just before LockScene.

local raycast = require("coop/core/raycast")
local scene = require("scene_intro")

local M = {}

local SMOOTH = 5            -- how fast it goes from one view to the next; lower is slower
local SIDE = 0.28           -- how far the person is from the screen's middle, for each metre away
local NEAREST = 1.2         -- metres from the person when a wall is in the way
local WALL = 0.3            -- metres kept from a wall
local CLEAR = 0.9           -- metres between the player and the line of sight
local ANGLES = { 0, 30, -30, 55, -55 }  -- degrees from their front, the first with nothing in between
-- joint: what it looks at; up: metres over it; distance: metres from it. Any nearer, the game may
-- fade the body out.
local VIEWS = {
    body = { joint = "Hip", up = 0, distance = 3.2 },
    head = { joint = "Head_0", up = 0, distance = 1.7 },
    chest = { joint = "Spine_2", up = 0, distance = 2 },
    legs = { joint = "Hip", up = -0.5, distance = 2.2 },
}

local film          -- { body, camera, was_at, was_facing, view, away, room, aim, distance, last } while it is ours
local ended         -- a film whose camera is still to be given back
local failed        -- the error that ended the film, for the log
local broken = false    -- after an error, until the menu is closed

local function joint_of(body, name)
    local joint = body:call("get_Transform"):call("getJointByName", name)
    return joint and joint:call("get_Position")
end

local function player_position()
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local me = characters and characters:call("get_ManualPlayer")
    return me and me:call("get_Valid") and me:call("get_Transform"):call("get_Position") or nil
end

-- Metres free from a point towards `away`, up to `wanted`.
local function room_towards(from, away, wanted)
    local hit = raycast.first_hit(from, from + Vector3f.new(away.x * wanted, 0, away.z * wanted))
    if not hit then
        return wanted
    end
    return math.max(NEAREST, math.sqrt((hit.x - from.x) ^ 2 + (hit.z - from.z) ^ 2) - WALL)
end

-- Whether the player stands in the line of sight.
local function player_between(from, away, distance)
    local at = player_position()
    if not at then
        return false
    end
    local x, z = at.x - from.x, at.z - from.z
    local along = math.max(0, math.min(distance + CLEAR, x * away.x + z * away.z))
    return (x - away.x * along) ^ 2 + (z - away.z * along) ^ 2 < CLEAR ^ 2
end

local function direction(front)
    local hip = joint_of(film.body, VIEWS.body.joint)
    local best, best_room
    for _, angle in ipairs(hip and ANGLES or {}) do
        local yaw = math.rad(front + angle)
        local away = { x = math.sin(yaw), z = math.cos(yaw) }
        local room = player_between(hip, away, VIEWS.body.distance) and 0 or room_towards(hip, away, VIEWS.body.distance)
        if not best or room > best_room + 0.01 then
            best, best_room = away, room
        end
    end
    return best or { x = math.sin(math.rad(front)), z = math.cos(math.rad(front)) }
end

local function step()
    if not film.body then
        return      -- until the next look
    end
    if not (film.body:call("get_Valid") and film.camera:call("get_Valid")) then
        M.close()
        return
    end
    local wanted = VIEWS[film.view]
    local at = joint_of(film.body, wanted.joint)
    if not at then
        error("the person has no " .. wanted.joint)
    end
    local target = Vector3f.new(at.x, at.y + wanted.up, at.z)
    local time = os.clock()
    local share = math.min(1, SMOOTH * (time - film.last))
    film.last = time
    film.aim = film.aim and film.aim + (target - film.aim) * share or target
    film.distance = film.distance + (math.min(wanted.distance, film.room) - film.distance) * share
    local away, side = film.away, SIDE * film.distance
    local aim = film.aim + Vector3f.new(away.z * side, 0, -away.x * side)
    local from = aim + Vector3f.new(away.x * film.distance, 0, away.z * film.distance)
    film.camera:call("set_Position", from)
    film.camera:call("set_Rotation", scene.facing(from, aim))
end

function M.frame()
    if ended then
        if ended.camera:call("get_Valid") then
            ended.camera:call("set_Position", ended.was_at)
            ended.camera:call("set_Rotation", ended.was_facing)
        end
        ended = nil
    end
    if not film then
        return
    end
    local ok, reason = pcall(step)
    if not ok then
        failed, broken = tostring(reason), true
        M.close()
    end
end

-- view: a name of VIEWS; front: the way the person faces, in degrees, read when it goes to them.
function M.look(body, view, front)
    if broken then
        return
    end
    if not film then
        local camera = scene.camera_transform()
        if not camera then
            return
        end
        film = { camera = camera, distance = VIEWS.body.distance, last = os.clock(),
            was_at = camera:call("get_Position"), was_facing = camera:call("get_Rotation") }
    end
    film.view = view
    if not film.body or film.body:get_address() ~= body:get_address() then
        film.body = body
        film.away = direction(front)
        local hip = joint_of(body, VIEWS.body.joint)
        film.room = hip and room_towards(hip, film.away, VIEWS.body.distance) or VIEWS.body.distance
    end
end

function M.close()
    ended, film = film or ended, nil
end

-- Looks for the best side of the person again, as they moved.
function M.again()
    if film then
        film.body = nil
    end
end

-- For the next time the menu opens.
function M.mend()
    broken = false
end

-- The error that ended the film, once.
function M.problem()
    local reason = failed
    failed = nil
    return reason
end

-- The game is watched once; F9 only swaps what runs.
local before = _G.__bossstrat_people_camera
_G.__bossstrat_people_camera = M
if before then
    before.close()
    before.frame()      -- gives the camera back
else
    re.on_pre_application_entry("LockScene", function()
        _G.__bossstrat_people_camera.frame()
    end)
end

return M
