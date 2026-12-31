-- For testing alone: F11 takes everyone from the room into the arena, a few steps from its
-- landing (core_arenas.lua, home) towards the middle: there is floor all along, and
-- the circle's way back to the room (ROOM.DOOR) is out of reach. That is the north edge of
-- the rows of objects client/scripts/dev_gimmick_browser.lua lays out there with the same
-- key. Whoever is already near the arena stays where they are, so pressing F11 again
-- only changes the objects. Runs on the host only. To take it out, delete this file
-- and its two lines in authority.lua.

local place = require("core_place")
local settings = require("core_settings")

local M = {}

local F11 = 0x7A
local NEAR = 60         -- metres from the middle of the arena that count as being there
local CLEAR = 2         -- metres kept between the player and the way back to the room

local down = false

-- On the line from the circle to the middle, just past the reach of the door.
function M.landing()
    local from, to = place.home.landing, place.home.middle
    local dx, dy, dz = to.x - from.x, to.y - from.y, to.z - from.z
    local share = (settings.ROOM.DOOR.radius + CLEAR) / math.sqrt(dx * dx + dz * dz)
    return { x = from.x + dx * share, y = from.y + dy * share, z = from.z + dz * share }
end

local function to_ring(api)
    local middle = place.home.middle
    for _, player in ipairs(api.players.all()) do
        local at = player.pos
        local dx, dz = at and at.x - middle.x, at and at.z - middle.z
        if not at or dx * dx + dz * dz > NEAR * NEAR then
            api.players.warp(player.pid, M.landing())
        end
    end
end

function M.tick(api)
    local pressed = reframework:is_key_down(F11)
    if pressed and not down then
        to_ring(api)
    end
    down = pressed
end

return M
