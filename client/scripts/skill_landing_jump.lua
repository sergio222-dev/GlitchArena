-- A leap out of a skill: pressing the jump button as the skill comes down makes the
-- character leap on touching the ground, the way the stick points, or ahead without
-- it. Runs for this game's own player (skill_rekka.lua).
--
-- The leap is a skill of its own, made in the Forge Studio like any other: how far it
-- goes is there. If it cannot be played, the game's own jump is asked for instead,
-- which ends the skill as anything else that interrupts it. The button is read from the keyboard
-- and the pad themselves: Space and A (Cross), whatever the game's settings say.

local runner = require("coop/modes/skill_runner")
local studio = require("coop/forge/studio/studio")

local M = {}

-- For each skill level, as { step, frame of that step's clip }:
--   from   a press counts from here on
--   to     up to here it counts, and the ground can be waited for
--   leap   the skill it goes on to
local JUMPS = {
    ["hs1/level_2"] = { from = { 2, 60 }, to = { 3, 30 }, leap = "skill_quik_fot/level_1" },
}

local JUMP = "ForwardJump"
local GROUND = { 3, 0 }     -- the ground is looked for from here on
-- The game's jump waits a little more: DD2gether needs a few frames to take a step's
-- clip as its own, and before that it would take the jump's.
local JUMP_FROM = { 3, 8 }
local SPACE = 0x20
local STILL = 0.005        -- metres of height in a frame below which it no longer falls
local STILL_FRAMES = 3
local END_SECONDS = 0.3     -- how long the skill may go on once the jump was asked for

local PAD = sdk.find_type_definition("via.hid.GamePad")
local PAD_BUTTON = sdk.find_type_definition("via.hid.GamePadButton")

local held = false      -- whether the button was down in the last frame
local pressed = false   -- whether it was pressed in time
local height, still = nil, 0    -- the last frame's height, and for how many it has not changed
local asked             -- seconds since the jump was asked for, or nil

local function pad_down()
    local pad = PAD and sdk.get_native_singleton("via.hid.GamePad")
    local device = pad and sdk.call_native_func(pad, PAD, "get_MergedDevice")
    local button = device and PAD_BUTTON and PAD_BUTTON:get_field("RDown")
    return button ~= nil and device:call("get_Button") & button:get_data(nil) ~= 0
end

local pad_works = true
local function button_down(api)
    if reframework:is_key_down(SPACE) then
        return true
    end
    if not pad_works then
        return false
    end
    local ok, down = pcall(pad_down)
    if not ok then
        pad_works = false
        api.log.info("landing jump: the pad cannot be read: " .. tostring(down))
    end
    return ok and down
end

-- Whether it is down. The game may still say it is in the air as a leap's clip ends,
-- so a height that no longer changes counts too.
local function landed(chara)
    local now = chara:get_GameObject():get_Transform():get_Position().y
    still = height and math.abs(now - height) < STILL and still + 1 or 0
    height = now
    return chara:call("get_IsGround") or still >= STILL_FRAMES
end

local function reached(state, point)
    return state.node > point[1] or (state.node == point[1] and state.frame >= point[2])
end

-- Where the stick points, in degrees around the world's up axis, or nil.
local function stick_yaw(chara)
    local detail = chara["<InputProcessor>k__BackingField"].Detail
    if not detail:call("get_Input"):call("isLeverInputL") then
        return nil
    end
    return math.deg(detail:call("calcInputAngleRad()"))
end

local function face(chara, yaw)
    local half = math.rad(yaw) / 2
    chara:get_GameObject():get_Transform():set_Rotation(Quaternion.new(math.cos(half), 0.0, math.sin(half), 0.0))
    local angles = chara["<TargetAngleCtrl>k__BackingField"]
    if angles then
        angles.Front["<AngleDeg>k__BackingField"] = yaw
        angles.Move["<AngleDeg>k__BackingField"] = yaw
    end
end

-- Whether it left the ground, by the leap or by the game's jump.
local function jump(api, chara, state, leap)
    local yaw = stick_yaw(chara)
    if yaw then
        face(chara, yaw)
    end
    local ok, reason = runner.start(leap)
    if ok then
        api.log.info("landing jump: " .. leap .. (yaw and string.format(" towards %.0f degrees", yaw) or " ahead"))
        return true
    elseif not reached(state, JUMP_FROM) then
        return false
    end
    chara:get_ActionManager():requestActionCore(0, JUMP, 0)
    asked = 0
    api.log.info("landing jump: the game's jump, " .. leap .. " cannot be played: " .. tostring(reason))
    return true
end

M.button_down = button_down     -- scene_intro.lua reads it too
M.face = face                   -- mech_arrival.lua turns the player with it too

function M.tick(api, dt)
    local key = runner.running()
    local times = key and not studio.is_open() and JUMPS[key:gsub("^skill_", "")]
    local state = times and runner.editor_state()
    if not state then
        held, pressed, asked = true, false, nil     -- a button already held is no press
        height, still = nil, 0
        return
    end
    if asked then
        asked = asked + dt
        if asked >= END_SECONDS then
            api.log.info("landing jump: the game did not take it, the skill ends")
            runner.stop()
        end
        return
    end
    local down = button_down(api)
    local fresh = down and not held
    held = down
    if not reached(state, times.from) or reached(state, times.to) then
        pressed = false
        return
    end
    if fresh then
        pressed = true
        api.log.info(string.format("landing jump: pressed at frame %d of step %d", math.floor(state.frame), state.node))
    end
    if pressed and reached(state, GROUND) then
        local chara = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
        if chara and landed(chara) then
            pressed = not jump(api, chara, state, times.leap)
        end
    end
end

return M
