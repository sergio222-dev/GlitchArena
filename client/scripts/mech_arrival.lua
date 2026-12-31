-- Turns this game's own player towards the middle of the arena when a trip of the mode
-- leaves them there: api.players.warp only takes a position, and the game's trip ends with
-- their back to the ring. The camera goes behind them too. Trips to the room are left alone.

local connect_warp = require("coop/sync/connect_warp")
local landing_jump = require("skill_landing_jump")

local M = {}

local ARRIVED = 5       -- metres from the trip's end that count as being there
local STOOD = 0.5       -- metres; whoever moved more than this since they were turned looks where they want
-- app.CameraManager's ResetOption: ImmediateTerrainCorrection (2) and ForceApply (4)
local CAMERA_RESET = 6

local handled = 0       -- the last trip that needs nothing more
local turning           -- the trip whose player is being turned, or nil
local left              -- once turned, until the game is done with the trip: { id, x, z }, where they stood
local camera_works = true

local function is_near(a_x, a_z, b_x, b_z, metres)
    return (a_x - b_x) ^ 2 + (a_z - b_z) ^ 2 <= metres ^ 2
end

local function is_over(trip)
    return trip.state ~= "queued" and trip.state ~= "running"
end

local function own_player()
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local player = characters and characters:call("get_ManualPlayer")
    return player and player:call("get_Valid") and player or nil
end

function M.camera_behind(api)
    if not camera_works then
        return
    end
    local ok, reason = pcall(function()
        sdk.get_managed_singleton("app.CameraManager"):call("setCurrentCameraReset", CAMERA_RESET)
    end)
    if not ok then
        camera_works = false
        api.log.info("arrival: the camera cannot be reset: " .. tostring(reason))
    end
end

-- Whether the player is there and was turned.
local function turn(trip, ring)
    local player = own_player()
    if not player then
        return false
    end
    local at = player:call("get_Transform"):call("get_UniversalPosition")
    if not is_near(at.x, at.z, trip.p[1], trip.p[3], ARRIVED) then
        return false
    end
    landing_jump.face(player, math.deg(math.atan(ring.x - at.x, ring.z - at.z)))
    return true
end

-- Turns this game's own player towards a place of the world.
function M.look_at(x, z)
    local player = own_player()
    if player then
        local at = player:call("get_Transform"):call("get_UniversalPosition")
        landing_jump.face(player, math.deg(math.atan(x - at.x, z - at.z)))
    end
end

-- The game ends the trip some 2 seconds after it lets go of the player, and can turn them back then.
local function turn_again(api, trip, ring)
    if not left or trip.id == left.id and not is_over(trip) then
        return
    end
    local stood, player = left, own_player()
    left = nil
    if trip.id == stood.id and ring and player then
        local at = player:call("get_Transform"):call("get_UniversalPosition")
        if is_near(at.x, at.z, stood.x, stood.z, STOOD) then
            M.look_at(ring.x, ring.z)
            M.camera_behind(api)
            api.log.info("arrival: still facing the ring once the trip is over")
        end
    end
end

-- The player is held turned from the moment they are there until the game's trip ends,
-- because the trip can still turn them back.
function M.tick(api)
    local trip = connect_warp.status()
    local ring = api.state.table("place"):get("now")    -- scripts/core_place.lua
    if trip then
        turn_again(api, trip, ring)
    end
    if not trip or trip.id <= handled then
        return
    end
    if not ring or trip.owner ~= "mode" or not is_near(trip.p[1], trip.p[3], ring.x, ring.z, ring.radius) then
        handled = trip.id
        return
    end
    local turned = trip.teleported and turn(trip, ring)
    local last = turned and trip.ended or is_over(trip)
    if turned and (last or turning ~= trip.id) then
        turning = trip.id
        M.camera_behind(api)
    end
    if last then
        handled = trip.id
        local player = turned and not is_over(trip) and own_player()
        if player then
            local at = player:call("get_Transform"):call("get_UniversalPosition")
            left = { id = trip.id, x = at.x, z = at.z }
        end
        api.log.info("arrival: " .. (turned and "facing the ring" or "not turned, the trip " .. trip.state))
    end
end

-- A trip that was already over when this file was read, as with F9, is not this one's.
local before = connect_warp.status()
if before and is_over(before) then
    handled = before.id
end

return M
