-- The dogs that stand around the monoliths (scripts/mech_monoliths.lua): nothing hurts them, and
-- they stop what would hit their monolith when they are in its way. mech_shield_side.lua asks
-- here about every hit. Every game works out its own player's hits, so this runs on all.

local cover = require("mech_cover")
local look = require("coop/forge/look")

local M = {}

local MONOLITH, DOG = "monolith", "monolith_dog"
local REACH = 1         -- metres a dog covers to each side of its middle
local EVERY = 0.5       -- seconds between two looks for the dogs

local dogs = {}
local next_look = 0

function M.tick(api)
    if not api.state.table("monoliths"):get("now") then
        dogs = {}
        return
    end
    if os.clock() < next_look then
        return
    end
    next_look = os.clock() + EVERY
    dogs = {}
    local manager = sdk.get_managed_singleton("app.EnemyManager")
    local list = manager and manager:call("getAllEnemies")
    for index = 0, (list and list:get_Count() or 0) - 1 do
        local controller = list:call("GetValue(System.Int32)", index)
        local body = controller and controller:call("get_Chara")
        local definition = body and body:call("get_Valid") and look.definition(body)
        if definition and definition.id == DOG then
            dogs[#dogs + 1] = body
        end
    end
end

-- Whether a hit from `from` on the enemy `id`, which stands at `at`, does nothing.
function M.stops(id, from, at)
    if id == DOG then
        return true
    end
    if id ~= MONOLITH then
        return false
    end
    local spots = {}
    for _, dog in ipairs(dogs) do
        if dog:call("get_Valid") then
            spots[#spots + 1] = dog:call("get_Transform"):call("get_Position")
        end
    end
    return cover.behind(from, at, spots, REACH)
end

function M.stop()
    dogs = {}
end

return M
