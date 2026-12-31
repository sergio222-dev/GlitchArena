-- Films the scene before a fight (scripts/scene_intro.lua) on this player's game: its camera, the
-- subtitles in the language of this game, and no controls nor game interface until the
-- fight. Meanwhile this player is turned to the boss, so that they have it in front when the scene ends.
-- Every game films it on its own, from the line the host says it is.
--
-- The camera is only touched just before LockScene. Later in the frame (BeginRendering) the
-- game marks it as changed but never updates it again: the view freezes, even after the scene
-- (REFramework's own FreeCam.cpp tells of the same).

local language = require("core_language")
local look = require("coop/forge/look")
local owner = require("coop/gui/input_owner")
local raycast = require("coop/core/raycast")
local arrival = require("mech_arrival")
local landing_jump = require("skill_landing_jump")

local M = {}

local SUBTITLES, HINT = "scene_subtitles", "scene_hint"
local CLAIM = "bossstrat_scene"
local FOLLOW = 4            -- how fast the camera turns after the head; lower is smoother
-- Metres from the head. The wolf's materials fade from 3 m (CameraFade_Start) to nothing at
-- 1 m (CameraFade_End), and its snout is nearer than the head's joint.
local NEAREST = 4
local TURNS = { 0, 20, -20, 40, -40, 65, -65, 90, -90, 130, -130, 180 }    -- degrees a shot turns to find room
local WALL_GAP = 0.5        -- metres between the camera and what is behind it
local SKIP_SECONDS = 1      -- how long the jump button is held to ask for the end
local SKIP_TEXT = {
    en = "Hold Space or A to skip",
    es = "Mantén Espacio o A para saltar",
}

local now           -- the host's line, or nil
local film          -- { enemy, body, root, head, camera, was_at, was_facing, last, n, ... } while the camera is ours
local ended         -- a film whose camera is still to be given back
local failed        -- the error that ended this scene's film
local pressed, asked = 0, false     -- seconds the button is held, and whether the host knows
local hiding = false
local boss_at       -- where the boss was last seen in the scene, { x, z }
local look_left = 0 -- frames in which the player is still turned to it once the scene is over
local LOOK_FRAMES = 3   -- the game's camera is given back in the first

local function find_body(enemy)
    local manager = sdk.get_managed_singleton("app.EnemyManager")
    local list = manager and manager:call("getAllEnemies")
    for index = 0, (list and list:get_Count() or 0) - 1 do
        local controller = list:call("GetValue(System.Int32)", index)
        local body = controller and controller:call("get_Chara")
        local definition = body and body:call("get_Valid") and look.definition(body)
        if definition and definition.id == enemy then
            return body
        end
    end
end

local function camera_transform()
    local camera = sdk.get_primary_camera()
    if camera and camera:call("get_Valid") then
        return camera:call("get_GameObject"):call("get_Transform")
    end
end

-- The turn that makes a camera at `from` look at `to`: a camera looks along its -Z.
local function facing(from, to)
    local dx, dy, dz = to.x - from.x, to.y - from.y, to.z - from.z
    local yaw = math.atan(-dx, -dz) / 2
    local pitch = math.atan(dy, math.sqrt(dx * dx + dz * dz)) / 2
    local cy, sy, cp, sp = math.cos(yaw), math.sin(yaw), math.cos(pitch), math.sin(pitch)
    return Quaternion.new(cy * cp, cy * sp, sy * cp, -sy * sp)
end

-- The body can take a moment to get to this game: until then the view stays as it is.
local function open_film()
    local body, camera = find_body(now.enemy), camera_transform()
    local root = body and body:call("get_Transform")
    local head = root and root:call("getJointByName", "Head_0")
    if head and camera then
        film = { body = body, root = root, head = head, camera = camera, last = os.clock(),
            was_at = camera:call("get_Position"), was_facing = camera:call("get_Rotation") }
    end
end

-- How far the camera can be from `centre` that way, up to `wanted`: the ground and the rocks of an
-- arena would be between it and the boss, or around it.
local function room_for(head, centre, away, wanted)
    local to = centre + away * wanted
    local wall = raycast.first_hit(head, to)
    if not wall then
        return wanted
    end
    return math.max(0, wanted * (wall - head):length() / (to - head):length() - WALL_GAP)
end

-- The turn, in degrees, that leaves this line's shot the most room, and how much that is.
local function plan(line)
    local at, front = film.head:call("get_Position"), film.root:call("get_AxisZ")
    local head = Vector3f.new(at.x, at.y, at.z)
    local centre = Vector3f.new(at.x, at.y + line.shot.height, at.z)
    local best, most = 0, -1
    for _, turn in ipairs(TURNS) do
        local angle = math.atan(front.x, front.z) + math.rad(line.shot.angle + turn)
        local room = room_for(head, centre, Vector3f.new(math.sin(angle), 0, math.cos(angle)), line.shot.distance)
        if room > most then
            best, most = turn, room
        end
        if room >= line.shot.distance then
            break
        end
    end
    return best, most
end

-- Looks for room before the cut, out of the moment the camera is moved in.
local function prepare(api)
    if not film or film.planned == now.n then
        return
    end
    local ok, turn, room = pcall(plan, now)
    film.turn, film.room = ok and turn or 0, ok and room or now.shot.distance
    film.planned = now.n
    if not ok then
        api.log.info("scene: no look at the room for the camera: " .. tostring(turn))
    elseif turn ~= 0 or room < now.shot.distance then
        api.log.info(string.format("scene: line %d turns %d degrees, %.1f of %.1f m", now.n, turn, room, now.shot.distance))
    end
end

local function cut()
    local shot, head, front = now.shot, film.head:call("get_Position"), film.root:call("get_AxisZ")
    local angle = math.atan(front.x, front.z) + math.rad(shot.angle + film.turn)
    film.n, film.since, film.shot, film.seconds = now.n, 0, shot, now.seconds
    film.aim = Vector3f.new(head.x, head.y, head.z)
    film.centre = Vector3f.new(head.x, head.y + shot.height, head.z)
    film.away = Vector3f.new(math.sin(angle), 0, math.cos(angle))
end

local function step()
    if not (film.body:call("get_Valid") and film.camera:call("get_Valid")) then
        error("the boss or the camera is gone")
    end
    if film.n ~= now.n and film.planned == now.n then
        cut()
    elseif not film.n then
        return
    end
    local time = os.clock()
    local dt = time - film.last
    film.last, film.since = time, film.since + dt
    film.aim = film.aim + (film.head:call("get_Position") - film.aim) * math.min(1, FOLLOW * dt)
    local closer = (film.shot.closer or 0) * math.min(1, film.since / film.seconds)
    local at = film.centre + film.away * math.max(NEAREST, math.min(film.room, film.shot.distance) - closer)
    film.camera:call("set_Position", at)
    film.camera:call("set_Rotation", facing(at, film.aim))
end

local function close_film()
    ended, film = film or ended, nil
end

local function release()
    close_film()
    hiding = false
    owner.claim(CLAIM, nil)
end

function M.frame()
    if ended then
        local camera = ended.camera
        if camera:call("get_Valid") then
            camera:call("set_Position", ended.was_at)
            camera:call("set_Rotation", ended.was_facing)
        end
        ended = nil
    end
    if not now or failed then
        return
    end
    local ok, reason = pcall(function()
        if not film then
            open_film()
        end
        if film then
            step()
        end
    end)
    if not ok then
        failed = tostring(reason)
    end
end

M.camera_transform = camera_transform    -- dev_dresser_camera.lua uses both too
M.facing = facing

function M.hides_interface()
    return hiding
end

local function show_subtitle(api)
    local window = { anchor = "bottom", input = "none", frame = false }
    for _, text in ipairs(language.pick(now.text)) do
        window[#window + 1] = { kind = "text", text = text, big = true }
    end
    api.ui.show(SUBTITLES, window)
end

local function show_hint(api)
    local text = language.pick(SKIP_TEXT)
    if now.players > 1 or now.votes > 0 then
        text = string.format("%s (%d/%d)", text, now.votes, now.players)
    end
    api.ui.show(HINT, { anchor = "top_right", input = "none", frame = false, { kind = "text", text = text } })
end

local function read_skip(api, dt)
    pressed = owner.focused() and landing_jump.button_down(api) and pressed + dt or 0
    if pressed >= SKIP_SECONDS and not asked then
        asked = true
        api.mailbox.send(api.authority.pid(), "skip_scene", { scene = now.scene })
    end
end

local function look_at_boss()
    local body = film and film.body or not boss_at and find_body(now.enemy)
    if body and body:call("get_Valid") then
        local at = body:call("get_Transform"):call("get_UniversalPosition")
        boss_at = { x = at.x, z = at.z }
    end
    if boss_at then
        arrival.look_at(boss_at.x, boss_at.z)
    end
end

-- With the camera behind the player.
local function look_after(api)
    if look_left > 0 and boss_at then
        look_left = look_left - 1
        arrival.look_at(boss_at.x, boss_at.z)
        if look_left == 0 then
            arrival.camera_behind(api)
            boss_at = nil
            api.log.info("scene: the player looks at the boss")
        end
    end
end

function M.stop(api)
    look_left = 0
    now, failed, pressed, asked = nil, nil, 0, false
    release()
    if api then
        api.ui.hide(SUBTITLES)
        api.ui.hide(HINT)
    end
end

function M.tick(api, dt)
    local line = api.state.table("scene"):get("now")
    if not line then
        if now then
            M.stop(api)
            look_left = LOOK_FRAMES
        end
        look_after(api)
        return
    end
    if not now or now.scene ~= line.scene then
        failed, pressed, asked = nil, 0, false
    end
    now = line
    show_subtitle(api)
    if failed and film then
        api.log.info("scene: the camera stays with the player: " .. failed)
        close_film()
    end
    prepare(api)
    look_at_boss()
    hiding = true
    owner.claim(CLAIM, { camera = true, menu = true, character = "hold" })
    show_hint(api)
    read_skip(api, dt)
end

-- The game is watched once; F9 only swaps what runs.
local before = _G.__bossstrat_scene
_G.__bossstrat_scene = M
if before then
    before.stop()
    before.frame()      -- gives the camera back
else
    re.on_pre_application_entry("LockScene", function()
        _G.__bossstrat_scene.frame()
    end)
    re.on_pre_gui_draw_element(function()
        if _G.__bossstrat_scene.hides_interface() then
            return false
        end
    end)
end

return M
