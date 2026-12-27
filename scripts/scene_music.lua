-- The music of a fight: which song sounds and whether the fight has begun, for every player's game.
-- client/scripts/scene_music.lua plays it. Runs on the host only.

local settings = require("core_settings")

local M = {}

local rounds = 0

local function shared(api)
    return api.state.table("music")
end

-- From the countdown on, muffled. enemy: the boss's ENEMY; one without a song has no music.
function M.wait(api, enemy)
    local song = settings.MUSIC[enemy]
    if not song then
        M.stop(api)
        return
    end
    rounds = rounds + 1
    shared(api):set("now", { round = rounds, muffled = song.muffled, full = song.full, fight = false })
end

-- The fight begins: the song opens up where it is.
function M.fight(api)
    local now = shared(api):get("now")
    if now then
        now.fight = true
        shared(api):set("now", now)
    end
end

function M.stop(api)
    shared(api):remove("now")
end

return M
