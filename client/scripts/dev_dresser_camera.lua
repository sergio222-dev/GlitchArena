-- The dresser's camera (dev_dresser.lua): it looks at this player from the room's side, near the part
-- of the body asked for, with the menu's side of the screen left free. The player is what turns, as
-- the wall is behind them. It moves the camera the way scene_intro.lua does, which tells why it is
-- only touched just before LockScene.

local landing_jump = require("skill_landing_jump")
local scene = require("scene_intro")

local M = {}

local AWAY = { x = 1, z = 0 }       -- from the player to the camera: away from the west wall
local SMOOTH = 5                    -- how fast it goes from one view to the next; lower is slower
local SIDE = 0.28                   -- how far the player is from the screen's middle, for each metre away
local TURN = 45                     -- degrees
-- joint: what it looks at; up: metres over it; distance: metres from it. Any nearer, the game may
-- fade the body out. back: the player shows their back, where weapons are carried.
local VIEWS = {
    body = { joint = "Hip", up = 0, distance = 3.2 },
    head = { joint = "Head_0", up = 0, distance = 1.7 },
    chest = { joint = "Spine_2", up = 0, distance = 2 },
    legs = { joint = "Hip", up = -0.5, distance = 2.2 },
    weapon = { joint = "Spine_1", up = 0, distance = 2.8, back = true },
}

local film          -- { player, camera, was_at, was_facing, aim, distance, last } while the camera is ours
local ended         -- a film whose camera is still to be given back
local view = "body"
local yaw = 0
local failed        -- the error that ended the film, for the log

-- The degrees that make the player face the camera.
local function front()
    return math.deg(math.atan(AWAY.x, AWAY.z))
end

local function step()
    if not (film.player:call("get_Valid") and film.camera:call("get_Valid")) then
        error("the player or the camera is gone")
    end
    local wanted = VIEWS[view]
    local joint = film.player:call("get_Transform"):call("getJointByName", wanted.joint)
    if not joint then
        error("the player has no " .. wanted.joint)
    end
    local at = joint:call("get_Position")
    local target = Vector3f.new(at.x, at.y + wanted.up, at.z)
    local time = os.clock()
    local share = math.min(1, SMOOTH * (time - film.last))
    film.last = time
    film.aim = film.aim and film.aim + (target - film.aim) * share or target
    film.distance = film.distance + (wanted.distance - film.distance) * share
    local side = SIDE * film.distance
    local aim = film.aim + Vector3f.new(AWAY.z * side, 0, -AWAY.x * side)
    local from = aim + Vector3f.new(AWAY.x * film.distance, 0, AWAY.z * film.distance)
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
        failed = tostring(reason)
        M.close()
    end
end

function M.look(name)
    local turns = VIEWS[name].back ~= VIEWS[view].back
    view = name
    if film and turns then
        yaw = front() + (VIEWS[name].back and 180 or 0)
        landing_jump.face(film.player, yaw)
    end
end

-- `way`: 1 or -1.
function M.turn(way)
    if film then
        yaw = yaw + way * TURN
        landing_jump.face(film.player, yaw)
    end
end

function M.open(player)
    local camera = scene.camera_transform()
    if film or not camera then
        return
    end
    view, yaw, failed = "body", front(), nil
    landing_jump.face(player, yaw)
    film = { player = player, camera = camera, distance = VIEWS.body.distance, last = os.clock(),
        was_at = camera:call("get_Position"), was_facing = camera:call("get_Rotation") }
end

function M.close()
    ended, film = film or ended, nil
end

-- The error that ended the film, once.
function M.problem()
    local reason = failed
    failed = nil
    return reason
end

-- The game is watched once; F9 only swaps what runs.
local before = _G.__bossstrat_dresser_camera
_G.__bossstrat_dresser_camera = M
if before then
    before.close()
    before.frame()      -- gives the camera back
else
    re.on_pre_application_entry("LockScene", function()
        _G.__bossstrat_dresser_camera.frame()
    end)
end

return M
