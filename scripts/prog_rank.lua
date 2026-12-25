-- The rank of a fight: the less damage the players took in all, the better. It is
-- counted in lives, so it means the same for every class: losing half your health
-- is half a life, healing doesn't give it back, and going down costs one more.
-- Every game counts its own player (client/scripts/prog_lives.lua). Runs on the host only.

local settings = require("core_settings")

local M = {}

local fight = 0     -- the number of the fight, so a late report can't count for the next
local lost = {}     -- lives lost by player id; those who left still count

local function shared(api)
    return api.state.table("rank")
end

function M.init(api)
    shared(api):remove("now")
    api.mailbox.on("lives", function(data, from)
        local lives = type(data) == "table" and data.fight == fight and tonumber(data.lives)
        if lives and lives >= (lost[from] or 0) and lives < math.huge then
            lost[from] = lives
        end
    end)
end

function M.start(api)
    fight, lost = fight + 1, {}
    for _, player in ipairs(api.players.all()) do
        lost[player.pid] = 0
    end
    shared(api):set("now", { fight = fight })
end

-- The players' games send their last count when this ends the fight.
function M.stop(api)
    shared(api):remove("now")
end

-- The score of a fight that cost each player this many lives, from 0 to 100.
function M.percent(lives)
    local over = math.max(0, lives - settings.PERFECT_LIVES)
    return math.max(0, math.floor(100 - over * settings.LIFE_PERCENT + 1e-6))
end

-- The score, its rank and the lives lost per player.
function M.result()
    local total, players = 0, 0
    for _, lives in pairs(lost) do
        total, players = total + lives, players + 1
    end
    local each = total / math.max(players, 1)
    local percent = M.percent(each)
    for _, rank in ipairs(settings.RANKS) do
        if percent >= rank.percent then
            return percent, rank, each
        end
    end
end

return M
