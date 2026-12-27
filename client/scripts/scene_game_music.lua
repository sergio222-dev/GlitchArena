-- Turns the game's own music down while the mode plays its own (scene_music.lua), and back up after.
--
-- It is the volume behind the music's slider in the options, set in the sound engine only: the
-- options and the save keep what the player chose. Nothing is turned down before it is known what
-- that was, or it could not be given back.

local hooks = require("coop/core/hook_registry")
local lane = require("coop/core/hook_lane")

local M = {}

local SENDER = "via.simplewwise.SendRequest"
local SET = "setRtpcValue(System.UInt64, System.UInt32, System.Single, System.Boolean, System.Single, System.Boolean)"
local VOLUME = 1016446504       -- "option_volume_bgm"
local EVERYTHING = -1           -- no object: the volume of all of it
local FADE_SECONDS = 1.5
local AGAIN_SECONDS = 0.5       -- it is sent again meanwhile, in case the game sets it
local AFTER_SECONDS = 10        -- and for this long once it is back

local level = 1                 -- the share of the player's volume there is now
local sent_at, last = 0, nil    -- os.clock()
local back_at                   -- when it was back, for AFTER_SECONDS
local told = false

-- What the player chose, 0 to 1. The game sets it when the options change; it outlives F9.
local function chosen()
    return _G.__bossstrat_music_volume
end

hooks.add(SENDER, SET, {
    name = "bossstrat_game_music",
    pre = function(args)
        -- ours is marked for every version of this file, as F9 may leave one of the last to be sent
        if _G.__bossstrat_music_sending or sdk.to_int64(args[3]) & 0xFFFFFFFF ~= VOLUME then
            return
        end
        local value = sdk.to_float(args[4])
        _G.__bossstrat_music_volume = value
        if level < 1 then
            args[4] = sdk.float_to_ptr(value * level)
        end
    end,
})

-- From the options, when the game has not set it since the mode was loaded.
local function read_option()
    local manager = sdk.get_managed_singleton("app.OptionManager")
    local items = manager and manager:get_field("_OptionItems")
    local id = sdk.find_type_definition("app.OptionID"):get_field("MusicVolume"):get_data(nil)
    local item = items and items:call("get_Item", id)
    local value = item and item:get_field("_ApplyValueModel"):call("get_Value")
    if type(value) ~= "number" then
        error("the option holds a " .. type(value))
    end
    -- the slider has ten steps
    _G.__bossstrat_music_volume = math.max(0, math.min(1, value / 10))
    log.info(string.format("[bossstrat] music: the option says %s", tostring(value)))
end

local function send()
    local value = chosen() * level
    sent_at = os.clock()
    lane.post(function()
        _G.__bossstrat_music_sending = true
        local ok, reason = pcall(function()
            sdk.find_type_definition(SENDER):get_method(SET):call(nil, EVERYTHING, VOLUME, value, false, 0.0, false)
        end)
        _G.__bossstrat_music_sending = false
        if not ok and not told then
            told = true
            log.info("[bossstrat] music: the game's own can't be turned down: " .. tostring(reason))
        end
    end, "bossstrat:game music")
end

function M.tick(off)
    local time = os.clock()
    local dt = math.min(0.1, time - (last or time))
    last = time
    if off and not chosen() then
        local ok, reason = pcall(read_option)
        if not ok then
            if not told then
                told = true
                log.info("[bossstrat] music: the game's own stays, its volume is not known: " .. tostring(reason))
            end
            return
        end
    end
    local goal = off and 0 or 1
    if level ~= goal then
        local step = dt / FADE_SECONDS
        level = off and math.max(0, level - step) or math.min(1, level + step)
        send()
        if level == goal then
            back_at = not off and time or nil
            log.info(string.format("[bossstrat] music: the game's own is %s", off and "off" or "back at " .. chosen()))
        end
    elseif (off or back_at and time - back_at < AFTER_SECONDS) and time - sent_at > AGAIN_SECONDS then
        send()
    end
end

function M.stop()
    if level < 1 then
        level = 1
        send()
    end
end

return M