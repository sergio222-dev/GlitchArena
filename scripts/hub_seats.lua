-- Who is sitting, and where: client/scripts/hub_seat.lua tells when each player sits down and
-- stands up. The skill trainer and the boss picker open for whoever sits at them. Runs on
-- the host only.

local settings = require("core_settings")

local M = {}

local seated = {}       -- by player id

function M.start(api)
    seated = {}
    api.mailbox.on("seat", function(data, from)
        seated[from] = data.seated or nil
    end)
end

-- Whether a player sits within reach of `seat`.
function M.at(api, pid, seat)
    local player = seated[pid] and api.players.get(pid)
    local pos = player and player.pos
    return pos ~= nil and math.sqrt((pos.x - seat.x) ^ 2 + (pos.z - seat.z) ^ 2) <= settings.SEAT_REACH
end

function M.leave(pid)
    seated[pid] = nil
end

return M
