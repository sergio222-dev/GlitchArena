-- Plays the music of a fight (scripts/scene_music.lua) on this player's game. A song is two files
-- of the package with the same music, one muffled and one full. Both start at once and only one is
-- heard; when the fight begins they change places, so the song goes on from where it was.
--
-- DD2gether's own sounds come from a place and get quieter with distance (coop/modes/sounds_view.lua,
-- which this follows). Here each file has its own place straight ahead of the camera, and how far
-- that is makes its volume. Meanwhile the game's own music is off (scene_game_music.lua). The files have to be converted on the launcher's Sounds card first.

local game_clock = require("coop/core/game_clock")
local game_music = require("scene_game_music")
local lane = require("coop/core/hook_lane")
local safe_state = require("coop/core/safe_state")
local scene = require("scene_intro")
local sound_files = require("coop/forge/sound_files")
local sounds = require("coop/modes/sounds")

local M = {}

local PACKAGE = "sergiodev/bossstrat"
local LISTENER = 1
local EMITTERS = 0x4253530000000000     -- the first of our emitters' ids, away from DD2gether's
-- Metres at which a sound has each share of its volume, as the launcher's Convert makes them:
-- whole up to 7.5 m, nothing from 30 m on (the curve in the package's music_es.sbnk).
local CURVE = { { share = 1, at = 7.5 }, { share = 0.375, at = 11.7 }, { share = 0, at = 30 } }
local HEARD, SILENT = 1, 300
-- How much further the whole one carries: in the scene before a fight the camera is read in one
-- place and the game listens from another, tens of metres away. Only for it: with everything 60
-- times further away as well, nothing was heard.
local CARRY = 60
local OPEN_SECONDS = 0.8                -- from muffled to full
local END_SECONDS = 4
local VOICES = { "muffled", "full" }

-- Each: { round, fight, ending, started, voices = { [name] = { sound, list, emitter, loud } } };
-- loud: 0 to 1
local songs = {}
local given = {}            -- the player's sound container and what sound_files gave it
local busy = false
local last                  -- os.clock() of the last frame
local missing = {}          -- songs the log told are not there, by name
local broken = false

local methods = {}
local function send(name, ...)
    if not methods[name] then
        for _, method in ipairs(sdk.find_type_definition("via.simplewwise.SendRequest"):get_methods()) do
            if method:get_name() == name then
                methods[name] = method
            end
        end
    end
    return methods[name]:call(nil, ...)
end

local function new_emitter()
    _G.__bossstrat_music_emitters = (_G.__bossstrat_music_emitters or 0) + 1
    return EMITTERS + _G.__bossstrat_music_emitters
end

local function distance_for(loud)
    if loud >= 1 then
        return HEARD
    elseif loud <= 0 then
        return SILENT
    end
    for index = 2, #CURVE do
        local near, far = CURVE[index - 1], CURVE[index]
        if loud >= far.share then
            return far.at + (near.at - far.at) * (loud - far.share) / (near.share - far.share)
        end
    end
end

local function place(camera, loud)
    local at, turn = camera:call("get_Position"), camera:call("get_AxisZ")
    local distance = distance_for(loud)
    -- a camera looks along its -Z
    return Vector3f.new(at.x - turn.x * distance, at.y - turn.y * distance, at.z - turn.z * distance)
end

local function put(voice, camera)
    send("set3dPosition", voice.emitter, place(camera, voice.loud), Vector3f.new(0, 0, 1), Vector3f.new(0, 1, 0))
    send("setSetAttenuationScalingFactor", voice.emitter, voice.loud >= 1 and CARRY or 1)
end

-- Whether the game has loaded the files of a song.
local function is_loaded(song)
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local player = characters and characters:call("get_ManualPlayer")
    local container = player and player:call("get_Valid")
        and player:call("get_GameObject"):call("getComponent(System.Type)", sdk.typeof("soundlib.SoundContainer"))
    if not container then
        return false
    end
    local address = tostring(container:get_address())
    if given.container ~= address then
        given = { container = address, asked = {} }
    end
    local lists = {}
    for _, name in ipairs(VOICES) do
        lists[#lists + 1] = song.voices[name].list
    end
    return not sound_files.give(container, lists, given.asked)
end

local function start(song, camera)
    if not is_loaded(song) then
        return
    end
    for _, name in ipairs(VOICES) do
        local voice = song.voices[name]
        if not voice.emitter then
            voice.emitter = new_emitter()
            send("registerGameObject", voice.emitter, LISTENER)
            send("setActiveListeners", voice.emitter, LISTENER)
        end
        put(voice, camera)
    end
    for _, name in ipairs(VOICES) do    -- together, so that they stay in time
        send("postEvent", song.voices[name].emitter, song.voices[name].sound.event, 0, 0, false, 0, 0)
    end
    if not song.started then
        log.info("[bossstrat] music: starts")
    end
    song.started = game_clock.now()
end

local function has_ended(song)
    local sound = song.voices.full.sound
    return not sound.loop and game_clock.now() >= song.started + sound.seconds
end

local function silence(song)
    for _, voice in pairs(song.voices) do
        if voice.emitter then
            send("stopAll", voice.emitter)
            send("unregisterGameObject", voice.emitter)
            voice.emitter = nil
        end
    end
end

local function update()
    local camera = scene.camera_transform()
    for index = #songs, 1, -1 do
        local song = songs[index]
        if song.ending and (not song.started or song.voices.muffled.loud + song.voices.full.loud == 0) then
            silence(song)
            table.remove(songs, index)
        elseif camera and (not song.started or has_ended(song)) then
            start(song, camera)
        elseif camera then
            for _, voice in pairs(song.voices) do
                put(voice, camera)
            end
        end
    end
end

local function approach(value, goal, step)
    return value < goal and math.min(goal, value + step) or math.max(goal, value - step)
end

local function fade(song, dt)
    for name, voice in pairs(song.voices) do
        local goal = not song.ending and (name == "full") == song.fight and 1 or 0
        voice.loud = approach(voice.loud, goal, dt / (song.ending and END_SECONDS or OPEN_SECONDS))
    end
end

local function add(now)
    local voices = {}
    for _, name in ipairs(VOICES) do
        local sound, bank = sounds.find(PACKAGE, now[name])
        if not sound then
            if not missing[now[name]] then
                missing[now[name]] = true
                log.info("[bossstrat] music: no " .. now[name] .. ", it has to be converted on the launcher's Sounds card")
            end
            return
        end
        voices[name] = { sound = sound, list = bank.list, loud = (name == "full") == now.fight and 1 or 0 }
    end
    songs[#songs + 1] = { round = now.round, fight = now.fight, voices = voices }
end

local function follow(now)
    local playing = false
    for _, song in ipairs(songs) do
        if now and song.round == now.round and not song.ending then
            song.fight, playing = now.fight, true
        else
            song.ending = true
        end
    end
    if now and not playing then
        add(now)
    end
end

local function post(work)
    busy = true
    local posted = lane.post(function()
        busy = false
        local ok, reason = pcall(work)
        if not ok and not broken then
            broken = true
            log.info("[bossstrat] music: stopped by an error: " .. tostring(reason))
            pcall(function()
                for _, song in ipairs(songs) do
                    silence(song)
                end
            end)
        end
    end, "bossstrat:music")
    if posted == false then
        busy = false
    end
end

function M.tick(api)
    local time = os.clock()
    local dt = math.min(0.1, time - (last or time))
    last = time
    if broken then
        game_music.tick(false)
        return
    end
    follow(api.state.table("music"):get("now"))
    for _, song in ipairs(songs) do
        if song.started then
            fade(song, dt)
        end
    end
    local playing = false
    for _, song in ipairs(songs) do
        playing = playing or song.started ~= nil
    end
    game_music.tick(playing)
    if #songs > 0 and not busy and safe_state.safe_to_write() then
        post(update)
    end
end

function M.stop()
    game_music.stop()
    local left = songs
    songs, last = {}, nil
    if #left > 0 then
        lane.post(function()
            for _, song in ipairs(left) do
                silence(song)
            end
        end, "bossstrat:music end")
    end
end

return M