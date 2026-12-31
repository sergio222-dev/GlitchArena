-- Which arena is in use (core_arenas.lua). It is the one by the room until a round takes the players
-- to another, and again once everyone is back in the room. Runs on the host only.

local arenas = require("core_arenas")
local safe_state = require("coop/core/safe_state")

local M = {}

local HOME = "home"
local AT = 25       -- metres from an arena's landing that count as having arrived there

M.now = arenas[HOME]
M.home = arenas[HOME]
M.visit = 0         -- one more each time an arena is entered, for what is measured there

-- Every game learns where the ring is (client/scripts/mech_arrival.lua).
function M.enter(api, name)
    M.now = arenas[name or HOME] or error("no arena " .. tostring(name))
    M.visit = M.visit + 1
    local middle = M.now.middle
    api.state.table("place"):set("now", { x = middle.x, z = middle.z, radius = M.now.radius })
    api.world.set_time(M.now.hour)
    api.log.info("arena: " .. (name or HOME))
end

function M.is_home()
    return M.now == M.home
end

-- Whether a player landed in this arena. Of the messages that can hold a trip back, only the
-- host's own can be seen here.
function M.has_landed(player, arena)
    local pos, landing = player.pos, arena.landing
    return pos ~= nil and (pos.x - landing.x) ^ 2 + (pos.z - landing.z) ^ 2 <= AT ^ 2
        and (not player.me or safe_state.safe_to_write() == true)
end

return M
